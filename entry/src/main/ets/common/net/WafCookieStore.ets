import { rcp } from '@kit.RemoteCommunicationKit'
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'

const STORE_NAME = 'waf_cookies'
const STORE_KEY = 'cookies'
const PREFIX_KEY = 'cookiePrefix'

/**
 * 游客 cookie：只保存不属于任何 Discuz 账号的 cookie（WAF、统计等）。
 * 账号 cookie 由各账号的资产单独保存，发请求时按需组合。
 */
class WafCookieStore {
  private values: Map<string, string> = new Map()
  private prefix: string = ''
  private store: preferences.Preferences | undefined = undefined

  /** 读取上次会话留下的游客 cookie，是否仍有效交给服务端判断 */
  init(ctx: common.UIAbilityContext): void {
    if (this.store != undefined) {
      return
    }
    try {
      this.store = preferences.getPreferencesSync(ctx, { name: STORE_NAME })
    } catch (e) {
      console.info(`[WAF] cookie store open failed: ${JSON.stringify(e)}`)
      return
    }
    const storedPrefix = this.store.getSync(PREFIX_KEY, '') as string
    if (this.prefix.length == 0) {
      this.prefix = storedPrefix
    }
    this.captureFromString(this.store.getSync(STORE_KEY, '') as string)
    this.dropAccountCookies()
    this.persist()
  }

  /** Discuz 的 cookie 前缀（Variables.cookiepre），用于区分账号 cookie 与游客 cookie */
  setCookiePrefix(prefix: string | undefined): void {
    if (prefix == undefined || prefix.length == 0 || prefix == this.prefix) {
      return
    }
    this.prefix = prefix
    this.dropAccountCookies()
    this.persist()
  }

  /** 从一组 cookie 名推断前缀：Discuz 的 {cookiepre}auth 与 {cookiepre}saltkey 成对出现 */
  observeNames(names: string[]): void {
    if (this.prefix.length > 0) {
      return
    }
    for (const name of names) {
      if (!name.endsWith('auth')) {
        continue
      }
      const candidate = name.slice(0, name.length - 4)
      if (candidate.length == 0) {
        continue
      }
      for (const other of names) {
        if (other == `${candidate}saltkey`) {
          this.setCookiePrefix(candidate)
          return
        }
      }
    }
  }

  private dropAccountCookies(): void {
    if (this.prefix.length == 0 || this.values.size == 0) {
      return
    }
    const names: string[] = []
    this.values.forEach((value: string, name: string) => {
      if (name.startsWith(this.prefix)) {
        names.push(name)
      }
    })
    names.forEach((name: string) => {
      this.values.delete(name)
    })
  }

  private accept(name: string, value: string): boolean {
    return name.length > 0 && value.length > 0 && !(this.prefix.length > 0 && name.startsWith(this.prefix))
  }

  /** 从响应 Set-Cookie 中收集游客 cookie */
  capture(cookies: rcp.ResponseCookie[] | undefined): void {
    if (!cookies) {
      return
    }
    const names: string[] = []
    cookies.forEach((cookie: rcp.ResponseCookie) => {
      if (cookie.name) {
        names.push(cookie.name)
      }
    })
    this.observeNames(names)
    let changed = false
    for (const cookie of cookies) {
      if (cookie.name && cookie.value && this.accept(cookie.name, cookie.value) &&
        this.values.get(cookie.name) != cookie.value) {
        this.values.set(cookie.name, cookie.value)
        changed = true
      }
    }
    if (changed) {
      this.persist()
    }
  }

  /** 从 WebView 导出的整组 cookie 中收集游客 cookie */
  captureFromString(raw: string): void {
    if (raw.length == 0) {
      return
    }
    const pairs: [string, string][] = []
    const names: string[] = []
    for (const part of raw.split(';')) {
      const text = part.trim()
      const index = text.indexOf('=')
      if (index > 0) {
        const name = text.slice(0, index)
        const value = text.slice(index + 1)
        pairs.push([name, value])
        names.push(name)
      }
    }
    this.observeNames(names)
    let changed = false
    for (const pair of pairs) {
      if (this.accept(pair[0], pair[1]) && this.values.get(pair[0]) != pair[1]) {
        this.values.set(pair[0], pair[1])
        changed = true
      }
    }
    if (changed) {
      this.persist()
    }
  }

  private persist(): void {
    if (this.store == undefined) {
      return
    }
    const parts: string[] = []
    this.values.forEach((value: string, name: string) => {
      parts.push(`${name}=${value}`)
    })
    try {
      this.store.putSync(STORE_KEY, parts.join('; '))
      this.store.putSync(PREFIX_KEY, this.prefix)
      this.store.flush()
    } catch (e) {
      console.info(`[WAF] cookie store save failed: ${JSON.stringify(e)}`)
    }
  }

  /** 游客请求使用的 cookie：账号 cookie 一律不进入 */
  guestHeader(): rcp.RequestCookies {
    const result: rcp.RequestCookies = {}
    this.values.forEach((value: string, name: string) => {
      if (!(this.prefix.length > 0 && name.startsWith(this.prefix))) {
        result[name] = value
      }
    })
    return result
  }
}

export const wafCookieStore = new WafCookieStore()
