import { BusinessError } from '@kit.BasicServicesKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { DomainRegex, URL } from './base';
import { Queue, url } from '@kit.ArkTS';
import Account, { Notice } from './model/account';
import { promptAction } from '@kit.ArkUI';
import wrapper, { wrapperApp } from './wrapper';
import { getCache, putCache, removeCache } from '../common/dataStore/ApiCacheData';
import { PreferenceManager } from '../config/UserConfig';
import { accountInvalid } from '../common/account/AccountManager';
import { PropKey } from '../common/Constants';
import {
  AntiBotSignal,
  antiBotChallenge,
  isAntiBotChallengeBody,
  isAntiBotChallengeResponse
} from '../common/antiBot/AntiBotChallenge';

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

export const BROWSER_USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36'

let requestUserAgent: string = BROWSER_USER_AGENT

let userCookies: rcp.RequestCookies = {}
let userFormHash: string = ''
let userAppToken: string | undefined = undefined

interface reqError {
  type: 'Response' | 'BusinessError' | 'FromCacheOnly',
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

function showAntiBotRetryFailedToast() {
  promptAction.showToast({
    message: '安全验证未通过，请稍后重试',
    duration: 3000
  })
}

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

export type RequestError = respError | businessError

export default class request<T> {
  private base: string
  private path: string
  private paramString = new url.URLParams
  sessionConfig: rcp.SessionConfiguration
  private responseCookie: rcp.ResponseCookie[] | undefined;

  constructor(path: URL | string, base: URL | '' = URL.BASE) {
    this.base = base
    this.path = path
    const headers: rcp.RequestHeaders = {}
    if (requestUserAgent.length > 0) {
      headers['user-agent'] = requestUserAgent
    }
    this.sessionConfig = {
      baseAddress: base,
      cookies: userCookies,
      headers,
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

  timeout(ms: number) {
    this.sessionConfig.requestConfiguration!.transfer!.timeout!.connectMs = ms
    return this
  }

  private cookieOverride = false
  private ignoreResponseCookie = false

  withoutCookie() {
    this.sessionConfig.cookies = undefined
    this.ignoreResponseCookie = true
    return this
  }

  private antiBotEnabled: boolean = true

  /**
   * 辅助/兜底请求不弹安全验证页，避免主请求失败时反复弹出空验证。
   */
  noAntiBot() {
    this.antiBotEnabled = false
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
    const identity = this.sessionConfig.cookies === undefined ? 'guest' : userCookieString
    return `${this.base}${pathAndPayload}|${identity}|${userAppToken ?? ''}`
  }

  private challengeTarget: string = ''

  private fullUrl(path: string): string {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path
    }
    return this.base + path
  }

  private isForumTarget(): boolean {
    return DomainRegex.test(this.challengeTarget)
  }

  private async executeWithAntiBot(execute: () => Promise<T>): Promise<T> {
    if (!this.antiBotEnabled) {
      return execute()
    }
    let challengeRounds = 0
    while (true) {
      try {
        return await execute()
      } catch (error) {
        if (!(error instanceof AntiBotSignal)) {
          return Promise.reject(error)
        }
        if (challengeRounds >= 2) {
          const err: reqError = {
            type: 'Response',
            data: error.response
          }
          showAntiBotRetryFailedToast()
          return Promise.reject(err)
        }
        challengeRounds += 1
        const cookieSnapshot = snapshotCookies()
        await antiBotChallenge.wait(this.challengeTarget)
        if (this.sessionConfig.headers) {
          if (requestUserAgent.length > 0) {
            this.sessionConfig.headers['user-agent'] = requestUserAgent
          }
          this.sessionConfig.headers['referer'] = URL.WEB_BASE
          if (this.sessionConfig.headers['accept-language'] == undefined) {
            this.sessionConfig.headers['accept-language'] = 'zh-CN,zh;q=0.9,en;q=0.8'
          }
        }
        const changedCookies = changedCookiesSince(cookieSnapshot)
        const existingCookies = this.sessionConfig.cookies
        if (this.ignoreResponseCookie) {
          const guestCookies = filterGuestCookies(userCookies)
          this.sessionConfig.cookies = Object.keys(guestCookies).length > 0 ? guestCookies : undefined
        } else if (this.cookieOverride && existingCookies) {
          Object.keys(changedCookies).forEach(name => {
            existingCookies[name] = changedCookies[name]
          })
        } else {
          this.sessionConfig.cookies = userCookies
        }
      }
    }
  }

  private cacheKeyFor(pathAndPayload: string): string {
    const guestSuffix = this.sessionConfig.cookies === undefined ? '|guest' : ''
    return this.base + pathAndPayload + guestSuffix
  }

  private wrapper(request: (session: rcp.Session) => Promise<rcp.Response>) {
    return new Promise<T>(async (fulfill, reject) => {
      const session = await createSession(this.sessionConfig)
      request(session).then(resp => {
        if (resp === undefined) {
          throw new Error('network error')
        }
        if (this.antiBotEnabled && this.isForumTarget() && isAntiBotChallengeResponse(resp)) {
          console.error(`AntiBot challenge: ${this.path} status=${resp.statusCode}`)
          reject(new AntiBotSignal(resp))
          return
        }
        this.responseCookie = resp.cookies
        this.updateCookie()
        if (resp.statusCode == 200) {
          if (this.respToText) {
            const text = resp.toString()
            if (this.cacheKey) {
              putCache(this.cacheKey, text as Object)
            }
            fulfill(text as T)
          } else if (resp.headers['content-type']?.includes('application/json') || this.respToJSON ||
            this.processDirtyJson) {
            try {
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
                  if (!this.ignoreResponseCookie && hasAuthCookie() && webApiData?.Variables &&
                    webApiData.Variables.member_uid != conf.user_uid) {
                    accountInvalid()
                  }
                })
              } else if (this.base == URL.APP_BASE) {
                const appApiData = data as wrapperApp<null>
                if (appApiData?.code === 501) {
                  accountInvalid()
                }
              }

              if (this.cacheKey) {
                putCache(this.cacheKey, data as Object)
              }
              fulfill(data)
            } catch (parseError) {
              if (this.antiBotEnabled && this.isForumTarget() && isAntiBotChallengeBody(resp)) {
                reject(new AntiBotSignal(resp))
              } else {
                const err: reqError = {
                  type: 'BusinessError',
                  data: parseError as BusinessError
                }
                reject(err)
              }
            }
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
    this.challengeTarget = this.fullUrl(path)
    const execute = (): Promise<T> => this.executeWithAntiBot(
      (): Promise<T> => this.executeWithCacheClear(
        (): Promise<T> => this.wrapper((session: rcp.Session) => session.get(path))))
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
    this.challengeTarget = this.fullUrl(reqPath)
    const execute = (): Promise<T> => this.executeWithAntiBot(
      (): Promise<T> => this.executeWithCacheClear(
        (): Promise<T> => this.wrapper((session: rcp.Session) => session.post(reqPath, payload))))
    return this.cacheCallback ? joinInFlight(this.dedupKey(reqPath + payloadString), execute) : execute()
  }
}

function setUserCookieString(cookie: rcp.RequestCookies) {
  userCookieString = Object.entries(cookie)
    .filter(v => v[1] !== undefined)
    .map(v => `${v[0]}=${v[1]}`)
    .join('; ')
}

function hasAuthCookie(): boolean {
  const names = Object.keys(userCookies)
  for (let i = 0; i < names.length; i++) {
    if (names[i] == 'auth' || names[i].endsWith('_auth')) {
      return true
    }
  }
  return false
}

function snapshotCookies(): Record<string, string> {
  const snapshot: Record<string, string> = {}
  Object.keys(userCookies).forEach(name => {
    const value = userCookies[name]
    if (value != undefined) {
      snapshot[name] = value
    }
  })
  return snapshot
}

function changedCookiesSince(snapshot: Record<string, string>): rcp.RequestCookies {
  const changed: rcp.RequestCookies = {}
  Object.keys(userCookies).forEach(name => {
    const value = userCookies[name]
    if (value != undefined && snapshot[name] !== value) {
      changed[name] = value
    }
  })
  return changed
}

function filterGuestCookies(cookies: rcp.RequestCookies): rcp.RequestCookies {
  const filtered: rcp.RequestCookies = {}
  Object.keys(cookies).forEach(name => {
    if (!isDiscuzAuthCookie(name)) {
      const value = cookies[name]
      if (value != undefined) {
        filtered[name] = value
      }
    }
  })
  return filtered
}

export function clearUserCookie() {
  userCookies = {}
}

export function setUserCookie(cookie: object) {
  userCookies = cookie as rcp.RequestCookies
  setUserCookieString(userCookies)
}

export function getUserCookies(): rcp.RequestCookies {
  return userCookies
}

function isDiscuzAuthCookie(name: string): boolean {
  if (name == 'PHPSESSID' || name == 'auth' || name == 'saltkey' || name == 'cookietime') {
    return true
  }
  return name.endsWith('_auth') || name.endsWith('_saltkey') || name.endsWith('_sid') ||
    name.endsWith('_lastvisit') || name.endsWith('_lastact') || name.endsWith('_lastcheck') ||
    name.endsWith('_cookietime')
}

export function mergeUserCookies(extra: Record<string, string>) {
  Object.keys(extra).forEach(name => {
    const value = extra[name]
    if (value != undefined) {
      userCookies[name] = value
    }
  })
  setUserCookieString(userCookies)
}

/**
 * 只合并验证过程产生的 Cookie，保留 App 已有的登录态 Cookie。
 * 验证页可能以游客身份加载，直接覆盖 PHPSESSID/auth 会导致账号被登出。
 */
export function mergeAntiBotCookies(extra: Record<string, string>) {
  Object.keys(extra).forEach(name => {
    if (isDiscuzAuthCookie(name)) {
      return
    }
    const value = extra[name]
    if (value != undefined) {
      userCookies[name] = value
    }
  })
  setUserCookieString(userCookies)
}

export function setRequestUserAgent(agent: string) {
  requestUserAgent = agent
}

export function getRequestUserAgent(): string {
  return requestUserAgent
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