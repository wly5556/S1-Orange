import { BusinessError } from '@kit.BasicServicesKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { URL } from './base';
import { Queue, url } from '@kit.ArkTS';
import Account, { Notice } from './model/account';
import { promptAction } from '@kit.ArkUI';
import wrapper, { wrapperApp } from './wrapper';
import { getCache, putCache, removeCache } from '../common/dataStore/ApiCacheData';
import { PreferenceManager } from '../config/UserConfig';
import { accountInvalid } from '../common/account/AccountManager';
import { PropKey } from '../common/Constants';
import { wafCookieStore } from '../common/net/WafCookieStore';
import { WAF_ACCEPT_LANGUAGE, wafGate } from '../common/net/WafGate';

const waitQueue: Queue<VoidCallback> = new Queue

const inFlightRequests: Map<string, Promise<object>> = new Map()

/**
 * 网络请求在途去重：key 相同且仍有未完成的请求时复用同一 Promise，settle 后从表中移除。
 */
function joinInFlight<T>(key: string, issue: () => Promise<T>): Promise<T> {
  const existing = inFlightRequests.get(key)
  if (existing !== undefined) {
    return existing as Promise<T>
  }
  const pending = issue()
  const stored = pending as Promise<object>
  inFlightRequests.set(key, stored)
  const cleanup = (): void => {
    if (inFlightRequests.get(key) === stored) {
      inFlightRequests.delete(key)
    }
  }
  pending.then(cleanup, cleanup)
  return pending
}

function enqueueWait() {
  return new Promise<void>((res) => waitQueue.add(res))
}

async function createSession(sessionConfig: rcp.SessionConfiguration) {
  let session: rcp.Session | undefined = undefined
  while (session === undefined) {
    try {
      session = rcp.createSession(sessionConfig)
    } catch (e) {
      await enqueueWait()
      // 1007900994 会话数达到限制，当前最多可创建16个session实例。
    }
  }
  return session
}

export let userCookieString: string = ''

let userCookies: rcp.RequestCookies = {}

/**
 * 图片等不经过 rcp 的请求使用的 cookie：游客 cookie（含 WAF 凭据）打底，账号 cookie 覆盖。
 * 只带账号 cookie 时，WAF 会把图片请求当未验证流量拦掉。
 */
export function imageCookieString(): string {
  const merged: rcp.RequestCookies = {}
  const guest = wafCookieStore.guestHeader()
  Object.keys(guest).forEach((name: string) => {
    merged[name] = guest[name]
  })
  Object.keys(userCookies).forEach((name: string) => {
    const value = userCookies[name]
    if (value != undefined) {
      merged[name] = value
    }
  })
  return Object.keys(merged).map((name: string) => `${name}=${merged[name]}`).join('; ')
}
let userFormHash: string = ''
let userAppToken: string | undefined = undefined

interface reqError {
  type: 'Response' | 'BusinessError' | 'FromCacheOnly' | 'Challenge',
  data: rcp.Response | BusinessError | null
}

interface respError extends reqError {
  type: 'Response',
  data: rcp.Response
}

interface businessError extends reqError {
  type: 'BusinessError',
  data: BusinessError
}

interface fromCacheError extends reqError {
  type: 'FromCacheOnly',
  data: null
}

/** 命中 WAF 人机验证（阿里云 ESA 滑块页），已尝试自动验证仍无法放行 */
interface challengeError extends reqError {
  type: 'Challenge',
  data: null
}

interface ForumMaintenanceResp {
  error: string
}

function rejectByCache() {
  const err: fromCacheError = {
    type: 'FromCacheOnly',
    data: null
  }
  return Promise.reject(err)
}

let forumMaintenanceDialogShown = false

function showForumMaintenanceDialog(message: string) {
  if (forumMaintenanceDialogShown) {
    return
  }
  forumMaintenanceDialogShown = true
  promptAction.showDialog({
    message: message,
    buttons: [
      { text: '知道了', color: $r('sys.color.ohos_id_color_emphasize') }
    ]
  }).catch(() => {
  })
}

export type RequestError = respError | businessError | challengeError

export default class request<T> {
  private base: string
  private path: string
  private paramString = new url.URLParams
  sessionConfig: rcp.SessionConfiguration
  private responseCookie: rcp.ResponseCookie[] | undefined;

  constructor(path: URL | string, base: URL | '' = URL.BASE) {
    this.base = base
    this.path = path
    this.sessionConfig = {
      baseAddress: base,
      cookies: userCookies,
      headers: {
        'accept-language': WAF_ACCEPT_LANGUAGE
      },
      requestConfiguration: {
        transfer: {
          autoRedirect: true,
          timeout: {
            connectMs: 3000
          }
        }
      }
    }
  }

  /**
   * 按请求身份组合 cookie：游客 cookie 打底，请求自带的账号 cookie 覆盖。
   * withoutCookie 的请求只带游客 cookie，不会混入任何账号登录态。
   */
  private composeCookies(): void {
    const guest = wafCookieStore.guestHeader()
    // 普通请求用最新的账号 cookie：请求实例可能创建于验证之前，session 里的是旧快照
    const current: rcp.RequestCookies | undefined =
      (this.cookieOverride || this.guestOnly) ? this.sessionConfig.cookies : userCookies
    if (current == undefined) {
      if (Object.keys(guest).length > 0) {
        this.sessionConfig.cookies = guest
      }
      return
    }
    const merged: rcp.RequestCookies = {}
    Object.keys(guest).forEach((name: string) => {
      merged[name] = guest[name]
    })
    Object.keys(current).forEach((name: string) => {
      const value = current[name]
      if (value != undefined) {
        merged[name] = value
      }
    })
    this.sessionConfig.cookies = merged
  }

  private absoluteUrl(): string {
    const path = this.addParams(this.path)
    if (path.startsWith('http')) {
      return path
    }
    return `${this.base}${path}`
  }

  private headerText(resp: rcp.Response, name: string): string {
    const raw: string | string[] | undefined = resp.headers[name]
    if (raw == undefined) {
      return ''
    }
    return typeof raw === 'string' ? raw : raw.join(',')
  }

  private isChallengeResponse(resp: rcp.Response): boolean {
    return this.headerText(resp, 'x-tengine-error').toLowerCase().includes('http_security_level')
  }

  /**
   * 执行一次请求；命中挑战时等待（或触发）人机验证，成功后再重试。
   */
  private attempt(issue: () => Promise<T>): Promise<T> {
    this.composeCookies()
    return issue().catch((err: RequestError): Promise<T> => {
      if (err == undefined || err.type != 'Challenge') {
        return Promise.reject(err)
      }
      return this.silentRetry(issue)
    })
  }

  private silentRetry(issue: () => Promise<T>): Promise<T> {
    this.composeCookies()
    return issue().catch((retryErr: RequestError): Promise<T> => {
      if (retryErr == undefined || retryErr.type != 'Challenge') {
        return Promise.reject(retryErr)
      }
      return wafGate.ensureVerified().then((verified: boolean): Promise<T> => {
        if (!verified) {
          return Promise.reject(retryErr)
        }
        return this.retryIssue(issue, 1)
      })
    })
  }

  private retryIssue(issue: () => Promise<T>, round: number): Promise<T> {
    this.composeCookies()
    return issue().catch((retryErr: RequestError): Promise<T> => {
      if (retryErr == undefined || retryErr.type != 'Challenge') {
        return Promise.reject(retryErr)
      }
      if (round >= 5) {
        return Promise.reject(retryErr)
      }
      const delay = round == 1 ? 800 : (round == 2 ? 1500 : (round == 3 ? 3000 : 4000))
      return new Promise<T>((resolve: (value: T) => void, reject: (reason: Object) => void) => {
        setTimeout(() => {
          this.retryIssue(issue, round + 1).then(resolve).catch(reject)
        }, delay)
      })
    })
  }

  timeout(ms: number) {
    this.sessionConfig.requestConfiguration!.transfer!.timeout!.connectMs = ms
    return this
  }

  header(key: string, value: string) {
    if (this.sessionConfig.headers == undefined) {
      this.sessionConfig.headers = {}
    }
    this.sessionConfig.headers[key] = value
    return this
  }

  private cookieOverride = false
  private ignoreResponseCookie = false
  private guestOnly = false

  withoutCookie() {
    this.sessionConfig.cookies = undefined
    this.ignoreResponseCookie = true
    this.guestOnly = true
    return this
  }

  overrideCookie(cookie: Object | null) {
    this.sessionConfig.cookies = cookie as rcp.RequestCookies
    this.cookieOverride = true
    return this
  }

  private updateCookie() {
    if (this.responseCookie && !this.cookieOverride && !this.ignoreResponseCookie) {
      this.responseCookie.forEach(c => c.value && (userCookies[c.name] = c.value))
      setUserCookieString(userCookies)
    }
  }

  resetCookie() {
    if (this.responseCookie) {
      const newUserCookies: rcp.RequestCookies = {}
      this.responseCookie.forEach(c => c.value && (newUserCookies[c.name] = c.value))
      setUserCookie(newUserCookies)
    }
    return userCookies
  }

  getCookie() {
    let cookieRecord: Record<string, string> = {}
    if (this.responseCookie) {
      this.responseCookie.forEach(c => c.value && (cookieRecord[c.name] = c.value))
      return cookieRecord
    }
    return cookieRecord
  }

  redirectLocation() {
    this.sessionConfig.requestConfiguration!.transfer!.autoRedirect = false
    return this
  }

  private respToText: boolean = false

  toText() {
    this.respToText = true
    return this
  }

  private respToJSON: boolean = false

  toJSON() {
    this.respToJSON = true
    return this
  }

  private processDirtyJson: boolean = false

  ensureJSON() {
    this.processDirtyJson = true
    return this
  }

  private withFormHash: boolean = false

  formHash() {
    this.withFormHash = true
    return this
  }

  private withAppToken: boolean = false

  appToken() {
    this.withAppToken = true
    return this
  }

  private cacheCallback?: (data: T) => void
  private cacheKey?: string
  private putCacheOnly = false
  private fromCacheOnly = false

  /**
   * 从本地文件中提前获取响应。不会立即查找缓存，而是直到get()或post()被调用时再查找。
   * 使用本方法的请求视为可缓存的读请求：其网络调用会自动在途去重。
   * @param callback 回调，data与从get()或post()方法获得的响应类型一致
   * @param updateCacheOnly 仅更新缓存， callback不会被调用
   * @param fromCacheOnly 仅从本地缓存中获取，仍需调用get()或post()来开始请求缓存，但将返回Promise.reject(fromCacheError)
   */
  cache(callback: (data: T) => void, updateCacheOnly = false, fromCacheOnly = false) {
    this.putCacheOnly = updateCacheOnly
    this.cacheCallback = callback
    this.fromCacheOnly = fromCacheOnly
    return this
  }

  private shouldClearCacheOn503 = false

  /**
   * 线上请求返回 HTTP 503 时删除本次请求对应的本地缓存，避免之后继续使用失效的旧数据
   */
  clearCacheOn503() {
    this.shouldClearCacheOn503 = true
    return this
  }

  private executeWithCacheClear(execute: () => Promise<T>): Promise<T> {
    if (!this.shouldClearCacheOn503) {
      return execute()
    }
    return execute().catch((err: RequestError): Promise<T> => {
      if (err.type == 'Response' && err.data.statusCode == 503 && this.cacheKey) {
        removeCache(this.cacheKey)
      }
      return Promise.reject(err)
    })
  }

  private dedupKey(pathAndPayload: string): string {
    const identity = this.guestOnly ? 'guest' : userCookieString
    return `${this.base}${pathAndPayload}|${identity}|${userAppToken ?? ''}`
  }

  private cacheKeyFor(pathAndPayload: string): string {
    const guestSuffix = this.guestOnly ? '|guest' : ''
    return this.base + pathAndPayload + guestSuffix
  }

  private wrapper(request: (session: rcp.Session) => Promise<rcp.Response>) {
    return new Promise<T>(async (fulfill, reject) => {
      const session = await createSession(this.sessionConfig)
      request(session).then(resp => {
        if (resp === undefined) {
          throw new Error('network error')
        }
        this.responseCookie = resp.cookies
        this.updateCookie()
        wafCookieStore.capture(resp.cookies)
        if (this.isChallengeResponse(resp)) {
          const challengeErr: challengeError = {
            type: 'Challenge',
            data: null
          }
          reject(challengeErr)
          return
        }
        if (resp.statusCode == 200) {
          if (this.respToText) {
            const text = resp.toString()
            if (this.cacheKey) {
              putCache(this.cacheKey, text as Object)
            }
            fulfill(text as T)
          } else if (resp.headers['content-type']?.includes('application/json') || this.respToJSON ||
            this.processDirtyJson) {
            let data: T
            if (this.processDirtyJson) {
              const jsonRegex = /\{.*\}/s
              const respString = resp.toString()
              if (respString === null) {
                const err: reqError = {
                  type: 'Response',
                  data: resp
                }
                reject(err)
                return
              }
              const match = respString.match(jsonRegex)
              if (match && match.length == 1) {
                data = JSON.parse(match[0]) as T
              } else {
                const err: reqError = {
                  type: 'Response',
                  data: resp
                }
                reject(err)
                return
              }
            } else {
              data = resp.toJSON() as T
            }

            if (this.base == URL.BASE) {
              const webApiData = data as wrapper<Account>
              const maintenanceData = data as ForumMaintenanceResp
              wafCookieStore.setCookiePrefix(webApiData?.Variables?.cookiepre)
              if (maintenanceData?.error && !webApiData?.Variables) {
                showForumMaintenanceDialog(maintenanceData.error)
                const err: reqError = {
                  type: 'Response',
                  data: resp
                }
                reject(err)
                return
              }
              if (webApiData?.Variables?.notice) {
                setUserNotice(webApiData.Variables.notice)
              }
              if (webApiData?.Variables?.error) {
                showForumMaintenanceDialog(webApiData.Variables.error)
              }
              PreferenceManager.readonly(conf => {
                if (!this.guestOnly && this.sessionConfig.cookies != undefined && webApiData?.Variables &&
                  webApiData.Variables.member_uid != conf.user_uid) {
                  accountInvalid()
                }
              })
            } else if (this.base == URL.APP_BASE) {
              const appApiData = data as wrapperApp<null>
              if (!this.guestOnly && appApiData?.code === 501) {
                accountInvalid()
              }
            }

            if (this.cacheKey) {
              putCache(this.cacheKey, data as Object)
            }
            fulfill(data)
          } else {
            fulfill(resp.body as T)
          }
        } else if (this.sessionConfig.requestConfiguration!.transfer!.autoRedirect == false
          && resp.statusCode && (resp.statusCode == 301 || resp.statusCode == 302)) {
          fulfill(resp.headers.location as T)
        } else {
          const err: reqError = {
            type: 'Response',
            data: resp
          }
          reject(err)
        }
      }).catch((errObj: BusinessError) => {
        const err: reqError = {
          type: 'BusinessError',
          data: errObj as BusinessError
        }
        reject(err)
      }).finally(() => {
        session.close()
        if (waitQueue.length > 0) {
          waitQueue.getFirst()()
          waitQueue.pop()
        }
      })
    })
  }

  param(key: string, value: string) {
    this.paramString.append(key, value)
    return this
  }

  private addParams(url: string) {
    const query = this.paramString.toString()
    if (query) {
      if (!url.includes('?')) {
        url += '?'
      }
      if (!url.endsWith('?')) {
        url += '&'
      }
      url += query
    }
    return url
  }

  get(): Promise<T> {
    if (this.sessionConfig.headers && this.sessionConfig.headers['content-type'] == undefined) {
      this.sessionConfig.headers['content-type'] = 'application/json'
    }
    const path = this.addParams(this.path)
    if (this.cacheCallback) {
      this.cacheKey = this.cacheKeyFor(path)
      if (!this.putCacheOnly) {
        getCache(this.cacheKey).then(cached => this.cacheCallback && cached && this.cacheCallback(cached as T))
      }
    }
    if (this.fromCacheOnly) {
      return rejectByCache()
    }
    const execute = (): Promise<T> => this.executeWithCacheClear(
      (): Promise<T> => this.attempt(
        (): Promise<T> => this.wrapper((session: rcp.Session) => session.get(path)))
    )
    return this.cacheCallback ? joinInFlight(this.dedupKey(path), execute) : execute()
  }

  private isFormData: boolean = false

  formData() {
    this.isFormData = true
    return this
  }

  post(content: rcp.RequestContent | string = ''): Promise<T> {
    if (this.sessionConfig.headers && this.sessionConfig.headers['content-type'] == undefined) {
      this.sessionConfig.headers['content-type'] = 'application/x-www-form-urlencoded'
    }
    if (this.withFormHash) {
      if (typeof content == 'string') {
        content += `&formhash=${userFormHash}`
      } else {
        (content as Record<string, string>)['formhash'] = userFormHash
      }
    }
    if (this.withAppToken) {
      if (typeof content == 'string') {
        content += `&sid=${userAppToken}`
      } else {
        (content as Record<string, string>)['sid'] = userAppToken || ''
      }
    }
    let payload: rcp.RequestContent | string
    if (typeof content == 'string') {
      payload = content
    } else if (this.isFormData) {
      payload = content
    } else {
      payload = new url.URLParams(content as Record<string, string>).toString()
    }
    const reqPath = this.addParams(this.path)
    let payloadString: string
    if (typeof content == 'string') {
      payloadString = content
    } else if (this.isFormData) {
      payloadString = JSON.stringify(payload)
    } else {
      payloadString = new url.URLParams(content as Record<string, string>).toString()
    }
    if (this.cacheCallback) {
      this.cacheKey = this.cacheKeyFor(reqPath + payloadString)
      if (!this.putCacheOnly) {
        getCache(this.cacheKey).then(cached => this.cacheCallback && cached && this.cacheCallback(cached as T))
      }
    }
    if (this.fromCacheOnly) {
      return rejectByCache()
    }
    const execute = (): Promise<T> => this.executeWithCacheClear(
      (): Promise<T> => this.attempt(
        (): Promise<T> => this.wrapper((session: rcp.Session) => session.post(reqPath, payload)))
    )
    return this.cacheCallback ? joinInFlight(this.dedupKey(reqPath + payloadString), execute) : execute()
  }
}

function setUserCookieString(cookie: rcp.RequestCookies) {
  userCookieString = Object.entries(cookie)
    .filter(v => v[1] !== undefined)
    .map(v => `${v[0]}=${v[1]}`)
    .join('; ')
}

export function clearUserCookie() {
  userCookies = {}
}

export function setUserCookie(cookie: object) {
  userCookies = cookie as rcp.RequestCookies
  wafCookieStore.observeNames(Object.keys(userCookies))
  setUserCookieString(userCookies)
}

export function setFormHash(formhash: string) {
  userFormHash = formhash
}

export function clearFormHash() {
  userFormHash = ''
}

export function setAppToken(token: string) {
  userAppToken = token
}

export function clearAppToken() {
  userAppToken = undefined
}

function emptyNotice(): Notice {
  return {
    newpush: '0',
    newpm: '0',
    newprompt: '0',
    newmypost: '0'
  }
}

let userNotice: Notice = emptyNotice()

function syncNoticeToStorage() {
  AppStorage.setOrCreate<number>(PropKey.noticeNewReply, parseInt(userNotice.newmypost) || 0)
}

export function setUserNotice(notice: Notice) {
  userNotice = notice
  syncNoticeToStorage()
}

export function getUserNotice() {
  return userNotice
}

export function clearUserNotice() {
  userNotice = emptyNotice()
  syncNoticeToStorage()
}