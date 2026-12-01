import { PropKey } from '../Constants'
import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'

export const WAF_ACCEPT_LANGUAGE = 'zh-CN,zh;q=0.9,en;q=0.8'

export const WAF_VERIFY_URL = 'https://stage1st.com/2b/static/image/smiley/face2017/184.png'

/** 每日验证次数统计，以每天凌晨 4:00 为分界 */
class WafVerifyStats {
  private store: preferences.Preferences | undefined = undefined
  private dayStart: number = 0
  private count: number = 0
  private loaded: boolean = false

  init(ctx: common.UIAbilityContext): void {
    if (this.loaded) {
      return
    }
    try {
      this.store = preferences.getPreferencesSync(ctx, { name: 'waf_verify_stats' })
      this.dayStart = this.store.getSync('dayStart', 0) as number
      this.count = this.store.getSync('count', 0) as number
    } catch (e) {
      console.info(`[WAF] stats load failed: ${JSON.stringify(e)}`)
    }
    this.loaded = true
    this.rollIfNeeded()
  }

  private dayStartOf(now: number): number {
    const d = new Date(now)
    const today = new Date(d.getFullYear(), d.getMonth(), d.getDate(), 4, 0, 0, 0).getTime()
    return now < today ? today - 24 * 60 * 60 * 1000 : today
  }

  private rollIfNeeded(): void {
    const start = this.dayStartOf(Date.now())
    if (this.dayStart != start) {
      this.dayStart = start
      this.count = 0
      this.persist()
    }
  }

  todayCount(): number {
    this.rollIfNeeded()
    return this.count
  }

  markDone(): void {
    this.rollIfNeeded()
    this.count++
    this.persist()
  }

  private persist(): void {
    try {
      if (this.store == undefined) {
        return
      }
      this.store.putSync('dayStart', this.dayStart)
      this.store.putSync('count', this.count)
      this.store.flush()
    } catch (e) {
      console.info(`[WAF] stats save failed: ${JSON.stringify(e)}`)
    }
  }
}

export const wafVerifyStats = new WafVerifyStats()

const VERIFY_TIMEOUT_MS = 5 * 60 * 1000

/** 请求命中挑战时的验证闸门：同一时刻只允许一个验证浮层 */
class WafGate {
  private uiReady = false
  private pending: Promise<boolean> | undefined = undefined
  private resolver: ((success: boolean) => void) | undefined = undefined
  private timer: number = -1

  setUiReady(ready: boolean): void {
    this.uiReady = ready
  }

  isVerifying(): boolean {
    return this.pending != undefined
  }

  ensureVerified(): Promise<boolean> {
    if (this.pending != undefined) {
      return this.pending
    }
    if (!this.uiReady) {
      return Promise.resolve(false)
    }
    this.pending = new Promise<boolean>((resolve: (success: boolean) => void) => {
      this.resolver = resolve
      this.timer = setTimeout(() => this.finish(false), VERIFY_TIMEOUT_MS)
      // 带随机参数，避免 WebView 命中缓存后不再发起请求、拿不到新的验证结果
      AppStorage.setOrCreate<string>(PropKey.wafVerifyUrl, `${WAF_VERIFY_URL}?_=${Date.now()}`)
    })
    return this.pending
  }

  /** 验证浮层调用：页面加载完成后关闭 */
  finish(success: boolean): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer)
      this.timer = -1
    }
    AppStorage.setOrCreate<string>(PropKey.wafVerifyUrl, '')
    const resolver = this.resolver
    this.resolver = undefined
    this.pending = undefined
    if (resolver != undefined) {
      resolver(success)
    }
  }
}

export const wafGate = new WafGate()
