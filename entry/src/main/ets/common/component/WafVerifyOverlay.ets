import { webview } from '@kit.ArkWeb'
import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { BusinessError } from '@kit.BasicServicesKit'
import { wafCookieStore } from '../net/WafCookieStore'
import { wafGate, wafVerifyStats } from '../net/WafGate'
import { PropKey } from '../Constants'
import { AppThemeColor } from '../theme/basic/basic'
import { userCookieString, setUserCookie } from '../../api/request'
import { persistCurrentCookie } from '../account/AccountManager'

const SITE_URL = 'https://stage1st.com/2b/'

class WafOverlayPosition {
  private store: preferences.Preferences | undefined = undefined
  private loaded: boolean = false
  xRatio: number = 0
  yRatio: number = 0

  init(ctx: common.UIAbilityContext): void {
    if (this.loaded) {
      return
    }
    try {
      this.store = preferences.getPreferencesSync(ctx, { name: 'waf_overlay_position' })
      this.xRatio = this.store.getSync('xRatio', 0) as number
      this.yRatio = this.store.getSync('yRatio', 0) as number
    } catch (e) {
      console.info(`[WAF] overlay position load failed: ${JSON.stringify(e)}`)
    }
    this.loaded = true
  }

  update(xRatio: number, yRatio: number): void {
    if (this.xRatio == xRatio && this.yRatio == yRatio) {
      return
    }
    this.xRatio = xRatio
    this.yRatio = yRatio
    if (this.store == undefined) {
      return
    }
    try {
      this.store.putSync('xRatio', xRatio)
      this.store.putSync('yRatio', yRatio)
      this.store.flush()
    } catch (e) {
      console.info(`[WAF] overlay position save failed: ${JSON.stringify(e)}`)
    }
  }
}

const wafOverlayPosition = new WafOverlayPosition()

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
  @State dragging: boolean = false
  @State positionReady: boolean = false
  @State offsetX: number = 0
  @State offsetY: number = 0
  controller: webview.WebviewController = new webview.WebviewController()
  private initialClearance: string = ''
  private areaWidth: number = 0
  private areaHeight: number = 0
  private dialogWidth: number = 0
  private dialogHeight: number = 0
  private dragStartX: number = 0
  private dragStartY: number = 0

  aboutToAppear(): void {
    wafVerifyStats.init(getContext(this) as common.UIAbilityContext)
    wafOverlayPosition.init(getContext(this) as common.UIAbilityContext)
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
    // 兜底：若 onAreaChange 没有在首帧触发，也要把弹窗显示出来
    setTimeout(() => {
      if (!this.positionReady) {
        this.positionReady = true
      }
    }, 400)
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
   * 另外，若这次加载到的不是验证页（例如静态图被打通、接口直接返回 JSON），
   * 说明 WAF 已放行本次请求，直接关闭浮层让请求重试，避免停在无验证码的空框。
   */
  private onPageLoaded(pageKind: string): void {
    if (!wafGate.isVerifying()) {
      return
    }
    const raw = this.readCookie()
    const clearance = clearanceOf(raw)
    this.syncCookies(raw)
    if (clearance.length > 0 && clearance != this.initialClearance) {
      this.initialClearance = clearance
      wafVerifyStats.markDone()
      this.todayCount = wafVerifyStats.todayCount()
      wafGate.finish(true)
      return
    }
    if (pageKind == 'resource') {
      wafGate.finish(true)
    }
  }

  /** 判断加载到的是验证页还是已被放行的资源；判断失败时按验证页处理 */
  private probePage(): void {
    this.controller.runJavaScript(
      '(function(){var t=document.contentType||"";return t.indexOf("text/html")>=0?"html":"resource"})()',
      (err: BusinessError, result: string) => {
        const allowed = err == undefined && result != undefined && result.indexOf('resource') >= 0
        this.onPageLoaded(allowed ? 'resource' : 'html')
      })
  }

  /** 用户主动关闭：回收当前 cookie，不再判断验证结果 */
  private onDone(): void {
    this.syncCookies(this.readCookie())
    wafGate.finish(true)
  }

  private moveTo(x: number, y: number): void {
    const maxX = Math.max(0, (this.areaWidth - this.dialogWidth) / 2)
    const maxY = Math.max(0, (this.areaHeight - this.dialogHeight) / 2)
    this.offsetX = Math.min(maxX, Math.max(-maxX, x))
    this.offsetY = Math.min(maxY, Math.max(-maxY, y))
  }

  private restorePosition(): void {
    if (this.areaWidth <= 0 || this.areaHeight <= 0) {
      return
    }
    this.moveTo(wafOverlayPosition.xRatio * this.areaWidth, wafOverlayPosition.yRatio * this.areaHeight)
  }

  private setDragging(dragging: boolean): void {
    if (this.dragging == dragging) {
      return
    }
    this.getUIContext().animateTo({ duration: 180, curve: Curve.FastOutSlowIn }, () => {
      this.dragging = dragging
    })
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .hitTestBehavior(HitTestMode.Block)

      Column() {
        Row() {
          Row()
            .width(40)
            .height(4)
            .borderRadius(2)
            .backgroundColor(this.appTheme.fontPrimary)
            .opacity(this.dragging ? 1 : 0.35)
        }
        .width('100%')
        .height(20)
        .justifyContent(FlexAlign.Center)
        .gesture(
          PanGesture()
            .onActionStart(() => {
              this.dragStartX = this.offsetX
              this.dragStartY = this.offsetY
              this.setDragging(true)
            })
            .onActionUpdate((event: GestureEvent) => {
              this.moveTo(this.dragStartX + event.offsetX, this.dragStartY + event.offsetY)
            })
            .onActionEnd(() => {
              this.setDragging(false)
              if (this.areaWidth > 0 && this.areaHeight > 0) {
                wafOverlayPosition.update(this.offsetX / this.areaWidth, this.offsetY / this.areaHeight)
              }
            })
            .onActionCancel(() => {
              this.setDragging(false)
            })
        )

        Web({ src: this.verifyUrl, controller: this.controller })
          .metaViewport(true)
          .zoomAccess(false)
          .darkMode(this.appTheme.isDark ? WebDarkMode.On : WebDarkMode.Off)
          .forceDarkAccess(this.appTheme.isDark)
          .overScrollMode(OverScrollMode.NEVER)
          .horizontalScrollBarAccess(false)
          .verticalScrollBarAccess(false)
          .onPageEnd(() => {
            this.probePage()
          })
          .width('100%')
          .layoutWeight(1)

        Row() {
          Text(`今日已完成 ${this.todayCount} 次验证`)
            .fontSize(14)
            .fontColor(this.appTheme.fontSecondary)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)

          Button('已完成')
            .height(36)
            .fontSize(15)
            .fontColor(this.appTheme.fontEmphasize)
            .buttonStyle(ButtonStyleMode.NORMAL)
            .margin({ left: 12 })
            .onClick(() => {
              this.onDone()
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 8 })
      }
      // 尺寸按挑战页内容定：移动端卡片 368x220，另需容纳底部提示
      .width(368)
      .height(340)
      .constraintSize({ maxWidth: '100%', maxHeight: '80%' })
      .backgroundColor(this.appTheme.backgroundPrimary)
      .borderRadius(16)
      .clip(true)
      .shadow(this.dragging ? ShadowStyle.OUTER_FLOATING_MD : ShadowStyle.OUTER_DEFAULT_MD)
      .translate({ x: this.offsetX, y: this.offsetY })
      .visibility(this.positionReady ? Visibility.Visible : Visibility.Hidden)
      .onSizeChange((oldValue, newValue) => {
        this.dialogWidth = newValue.width as number
        this.dialogHeight = newValue.height as number
        this.moveTo(this.offsetX, this.offsetY)
      })
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.Center)
    .onAreaChange((oldValue, newValue) => {
      const width = newValue.width as number
      const height = newValue.height as number
      if (width == this.areaWidth && height == this.areaHeight) {
        return
      }
      this.areaWidth = width
      this.areaHeight = height
      this.restorePosition()
      // 先按记忆位置摆好再显示，避免出现“先居中再移动”的一帧
      if (!this.positionReady) {
        this.positionReady = true
      }
    })
  }
}
