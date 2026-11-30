import { webview } from '@kit.ArkWeb'
import { common } from '@kit.AbilityKit'
import { wafCookieStore } from '../net/WafCookieStore'
import { wafGate, wafVerifyStats } from '../net/WafGate'
import { PropKey } from '../Constants'
import { AppThemeColor } from '../theme/basic/basic'
import { userCookieString, setUserCookie } from '../../api/request'
import { persistCurrentCookie } from '../account/AccountManager'

const SITE_URL = 'https://stage1st.com/2b/'

/**
 * 验证通过标记：acw_sc__v2 由 JS 校验通过后植入，acw_sc__v3 由滑块验证通过后植入
 */
function clearanceOf(raw: string): string {
  let jsChallenge = ''
  for (const pair of raw.split(';')) {
    const text = pair.trim()
    const index = text.indexOf('=')
    if (index <= 0) {
      continue
    }
    const name = text.slice(0, index)
    const value = text.slice(index + 1)
    if (value.length == 0) {
      continue
    }
    if (name == 'acw_sc__v3') {
      return value
    }
    if (name == 'acw_sc__v2') {
      jsChallenge = value
    }
  }
  return jsChallenge
}

@Component
export struct WafVerifyOverlay {
  @StorageLink(PropKey.wafVerifyUrl) verifyUrl: string = ''
  @Consume appTheme: AppThemeColor
  @State todayCount: number = 0
  controller: webview.WebviewController = new webview.WebviewController()
  private initialClearance: string = ''

  aboutToAppear(): void {
    wafVerifyStats.init(getContext(this) as common.UIAbilityContext)
    this.todayCount = wafVerifyStats.todayCount()
    try {
      webview.WebCookieManager.clearAllCookiesSync()
    } catch (e) {
      console.info(`[WAF] clear webview cookie failed: ${JSON.stringify(e)}`)
    }
    if (userCookieString.length > 0) {
      try {
        for (const pair of userCookieString.split(';')) {
          const text = pair.trim()
          if (text.length > 0) {
            webview.WebCookieManager.configCookieSync(SITE_URL, `${text}; path=/`)
          }
        }
      } catch (e) {
        console.info(`[WAF] write cookie failed: ${JSON.stringify(e)}`)
      }
    }
    this.initialClearance = clearanceOf(this.readCookie())
  }

  private readCookie(): string {
    try {
      return webview.WebCookieManager.fetchCookieSync(SITE_URL)
    } catch (e) {
      console.info(`[WAF] read cookie failed: ${JSON.stringify(e)}`)
      return ''
    }
  }

  /** WebView 的整组 cookie 回写：账号 cookie 给当前账号，游客 cookie 给 WAF 组 */
  private syncCookies(raw: string): void {
    if (raw.length == 0) {
      return
    }
    wafCookieStore.captureFromString(raw)
    const jar: Record<string, string> = {}
    for (const pair of raw.split(';')) {
      const text = pair.trim()
      const index = text.indexOf('=')
      if (index > 0) {
        const name = text.slice(0, index)
        const value = text.slice(index + 1)
        if (value.length > 0) {
          jar[name] = value
        }
      }
    }
    if (Object.keys(jar).length == 0) {
      return
    }
    setUserCookie(jar)
    persistCurrentCookie(jar)
  }

  /**
   * 页面加载完成：只有出现“新的”验证标记才自动关闭。
   * 打开时带进来的旧标记可能已失效，不能用它判定通过。
   */
  private onPageLoaded(): void {
    const raw = this.readCookie()
    const clearance = clearanceOf(raw)
    this.syncCookies(raw)
    if (clearance.length == 0 || clearance == this.initialClearance) {
      return
    }
    this.initialClearance = clearance
    wafVerifyStats.markDone()
    this.todayCount = wafVerifyStats.todayCount()
    wafGate.finish(true)
  }

  /** 用户主动关闭：回收当前 cookie，不再判断验证结果 */
  private onDone(): void {
    this.syncCookies(this.readCookie())
    wafGate.finish(true)
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .hitTestBehavior(HitTestMode.Block)

      Column() {
        Web({ src: this.verifyUrl, controller: this.controller })
          .onPageEnd(() => {
            this.onPageLoaded()
          })
          .width('100%')
          .layoutWeight(1)

        Button('已完成')
          .height(44)
          .fontSize(16)
          .fontColor(this.appTheme.fontEmphasize)
          .buttonStyle(ButtonStyleMode.NORMAL)
          .margin({ top: 8 })
          .onClick(() => {
            this.onDone()
          })

        Text(`今日已完成 ${this.todayCount} 次验证`)
          .fontSize(14)
          .fontColor(this.appTheme.fontSecondary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: 12, bottom: 16 })
      }
      .width('88%')
      .height('68%')
      .constraintSize({ maxWidth: 420, maxHeight: 500, minHeight: 380 })
      .backgroundColor(this.appTheme.backgroundPrimary)
      .borderRadius(16)
      .clip(true)
      .shadow({ radius: 24, color: '#33000000' })
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.Center)
  }
}
