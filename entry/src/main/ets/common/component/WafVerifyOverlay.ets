import { webview } from '@kit.ArkWeb'
import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { wafCookieStore } from '../net/WafCookieStore'
import { wafGate, wafVerifyStats } from '../net/WafGate'
import { PropKey } from '../Constants'
import { AppThemeColor } from '../theme/basic/basic'
import { userCookieString, setUserCookie } from '../../api/request'
import { persistCurrentCookie } from '../account/AccountManager'
import { SpringCurve } from '../Animation'

const SITE_URL = 'https://stage1st.com/2b/'

const DEFAULT_SCALE = 75
const WEB_WIDTH = 328
const WEB_HEIGHT = 272
const CONTROLS_HEIGHT = 68
const AUTO_MOVE_INTERVAL_MS = 300
const HANDLE_HEIGHT = 20
const OPTIONS_HEIGHT = 50
const OPTIONS_GAP = 20

class WafOverlayPosition {
  private store: preferences.Preferences | undefined = undefined
  private loaded: boolean = false
  xRatio: number = 0
  yRatio: number = 0
  scale: number = DEFAULT_SCALE
  autoMove?: boolean

  init(ctx: common.UIAbilityContext): void {
    if (this.loaded) {
      return
    }
    try {
      this.store = preferences.getPreferencesSync(ctx, { name: 'waf_overlay_position' })
      this.xRatio = this.store.getSync('xRatio', 0) as number
      this.yRatio = this.store.getSync('yRatio', 0) as number
      this.scale = this.store.getSync('scale', DEFAULT_SCALE) as number
      if (this.store.hasSync('autoMove')) {
        this.autoMove = this.store.getSync('autoMove', true) as boolean
      }
    } catch (e) {
      console.info(`[WAF] overlay position load failed: ${JSON.stringify(e)}`)
    }
    this.loaded = true
  }

  setAutoMove(enabled: boolean): void {
    this.autoMove = enabled
    try {
      this.store?.putSync('autoMove', enabled)
      this.store?.flush()
    } catch (e) {
      console.info(`[WAF] auto move preference save failed: ${JSON.stringify(e)}`)
    }
  }

  update(xRatio: number, yRatio: number, scale: number): void {
    if (this.xRatio == xRatio && this.yRatio == yRatio && this.scale == scale) {
      return
    }
    this.xRatio = xRatio
    this.yRatio = yRatio
    this.scale = scale
    if (this.store == undefined) {
      return
    }
    try {
      this.store.putSync('xRatio', xRatio)
      this.store.putSync('yRatio', yRatio)
      this.store.putSync('scale', scale)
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
  @State showOptions: boolean = false
  @State autoMove: boolean = true
  @State positionReady: boolean = false
  @State offsetX: number = 0
  @State offsetY: number = 0
  @State resizing: boolean = false
  @State webScale: number = DEFAULT_SCALE
  private controller: webview.WebviewController = new webview.WebviewController()
  private resizeX: number = 0
  private resizeY: number = 0
  private startScale: number = DEFAULT_SCALE
  private closed: boolean = false
  private initialClearance: string = ''
  @State areaWidth: number = 0
  @State areaHeight: number = 0
  private dialogWidth: number = 0
  @State dialogHeight: number = 0
  private lastAutoMove: number = 0
  private dragStartX: number = 0
  private dragStartY: number = 0

  aboutToAppear(): void {
    wafVerifyStats.init(getContext(this) as common.UIAbilityContext)
    wafOverlayPosition.init(getContext(this) as common.UIAbilityContext)
    this.webScale = wafOverlayPosition.scale
    this.autoMove = wafOverlayPosition.autoMove ?? true
    this.showOptions = wafOverlayPosition.autoMove === undefined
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

  aboutToDisappear(): void {
    this.closed = true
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

  private onPageLoaded(controller: webview.WebviewController): void {
    if (this.closed || this.resizing || this.controller !== controller || !wafGate.isVerifying()) {
      return
    }
    if (this.checkClearance()) {
      return
    }
    this.checkImageLoaded()
  }

  private checkClearance(): boolean {
    const raw = this.readCookie()
    const clearance = clearanceOf(raw)
    this.syncCookies(raw)
    if (clearance.length == 0 || clearance == this.initialClearance) {
      return false
    }
    this.initialClearance = clearance
    wafVerifyStats.markDone()
    this.todayCount = wafVerifyStats.todayCount()
    wafGate.finish(true)
    return true
  }

  private checkImageLoaded(): void {
    const controller = this.controller
    try {
      controller.runJavaScript(
        'document.contentType.indexOf("image/") == 0 && document.images.length > 0 && document.images[0].naturalWidth > 0')
        .then((result: string) => {
          if (!this.closed && !this.resizing && this.controller === controller && result.indexOf('true') >= 0) {
            wafGate.finish(true)
          }
        })
        .catch(() => {
        })
    } catch (e) {
      // WebView 已回收
    }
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

  private onBackdropClick(event: ClickEvent): void {
    this.showOptions = false
    const now = Date.now()
    if (!this.autoMove || this.dragging || this.resizing || this.dialogWidth <= 0 || this.dialogHeight <= 0 ||
      now - this.lastAutoMove < AUTO_MOVE_INTERVAL_MS) {
      return
    }
    const x = event.x - this.areaWidth / 2
    const y = event.y - this.areaHeight / 2
    if (Math.abs(x - this.offsetX) <= this.dialogWidth / 2 && Math.abs(y - this.offsetY) <= this.dialogHeight / 2) {
      return
    }
    this.lastAutoMove = now
    this.getUIContext().animateTo({ duration: 260, curve: Curve.FastOutSlowIn }, () => {
      this.moveTo(x + (0.5 - 0.18) * this.dialogWidth, y + (0.5 - 0.48) * this.dialogHeight)
    })
    this.saveGeometry()
  }

  private restorePosition(): void {
    if (this.areaWidth <= 0 || this.areaHeight <= 0) {
      return
    }
    this.webScale = this.fitScale(wafOverlayPosition.scale)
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

  private fitScale(value: number): number {
    const max = Math.floor(DEFAULT_SCALE * Math.min(this.areaWidth / WEB_WIDTH,
      (this.areaHeight * 0.8 - CONTROLS_HEIGHT) / WEB_HEIGHT))
    return Math.max(55, Math.min(125, max, Math.round(value)))
  }

  private saveGeometry(): void {
    if (this.areaWidth > 0 && this.areaHeight > 0) {
      wafOverlayPosition.update(this.offsetX / this.areaWidth, this.offsetY / this.areaHeight, this.webScale)
    }
  }

  private resize(event: TouchEvent): void {
    event.stopPropagation()
    if (event.type == TouchType.Down) {
      this.showOptions = false
      this.resizeX = event.touches[0].windowX
      this.resizeY = event.touches[0].windowY
      this.dragStartX = this.offsetX
      this.dragStartY = this.offsetY
      this.startScale = this.webScale
      this.resizing = true
    } else if (this.resizing && event.type == TouchType.Move) {
      const dx = event.touches[0].windowX - this.resizeX
      const dy = event.touches[0].windowY - this.resizeY
      const delta = (dx * WEB_WIDTH + dy * WEB_HEIGHT) / (WEB_WIDTH * WEB_WIDTH + WEB_HEIGHT * WEB_HEIGHT)
      this.webScale = this.fitScale(this.startScale + delta * DEFAULT_SCALE)
      const change = (this.webScale - this.startScale) / DEFAULT_SCALE
      this.dialogWidth = WEB_WIDTH * this.webScale / DEFAULT_SCALE
      this.dialogHeight = CONTROLS_HEIGHT + WEB_HEIGHT * this.webScale / DEFAULT_SCALE
      this.moveTo(this.dragStartX + WEB_WIDTH * change / 2, this.dragStartY + WEB_HEIGHT * change / 2)
    } else if (this.resizing && (event.type == TouchType.Up || event.type == TouchType.Cancel)) {
      this.saveGeometry()
      this.controller = new webview.WebviewController()
      this.resizing = false
    }
  }

  private handleY(): number {
    return this.offsetY - (this.dialogHeight - HANDLE_HEIGHT) / 2
  }

  private optionsBelow(): boolean {
    return this.areaHeight / 2 + this.handleY() < OPTIONS_HEIGHT + OPTIONS_GAP + 8
  }

  private optionsWidth(): number {
    return Math.min(272, this.areaWidth - 16)
  }

  private optionsX(): number {
    const limit = (this.areaWidth - this.optionsWidth()) / 2 - 8
    return Math.max(-limit, Math.min(this.offsetX, limit))
  }

  @Builder
  moveOptions() {
    Stack() {
      Row({ space: 12 }) {
        Text('弹窗自动移动到点击位置')
          .fontSize(15)
          .fontColor(this.appTheme.fontPrimary)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.autoMove })
          .accessibilityText('弹窗自动移动到点击位置')
          .onChange((enabled: boolean) => {
            this.autoMove = enabled
            wafOverlayPosition.setAutoMove(enabled)
          })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 12 })
      .backgroundColor(this.appTheme.backgroundPrimary)
      .borderRadius(16)
    }
    .width(this.optionsWidth())
    .height(OPTIONS_HEIGHT)
    .borderRadius(16)
    .shadow(ShadowStyle.OUTER_FLOATING_MD)
    .translate({
      x: this.optionsX(),
      y: this.handleY() + (this.optionsBelow() ? 1 : -1) * (OPTIONS_HEIGHT / 2 + OPTIONS_GAP)
    })
    // 以三点在气泡内的相对坐标为缩放中心，贴边让位后仍从三点展开。
    .transition(TransitionEffect.scale({
      x: 0.15, y: 0.15,
      centerX: this.optionsWidth() / 2 + this.offsetX - this.optionsX(),
      centerY: this.optionsBelow() ? -OPTIONS_GAP : OPTIONS_HEIGHT + OPTIONS_GAP
    }).combine(TransitionEffect.OPACITY).animation(SpringCurve))
    .onAppear(() => {
      if (wafOverlayPosition.autoMove === undefined) {
        wafOverlayPosition.setAutoMove(true)
      }
    })
  }

  @Builder
  verificationWeb(controller: webview.WebviewController) {
    Web({ src: this.verifyUrl, controller: controller })
      .metaViewport(true)
      .overviewModeAccess(false)
      // ArkWeb 会依据网页 viewport 调整初始缩放。固定排版尺寸，交给 ArkUI 等比缩放。
      .initialScale(100)
      .zoomAccess(false)
      .darkMode(this.appTheme.isDark ? WebDarkMode.On : WebDarkMode.Off)
      .forceDarkAccess(this.appTheme.isDark)
      .overScrollMode(OverScrollMode.NEVER)
      .horizontalScrollBarAccess(false)
      .verticalScrollBarAccess(false)
      .onPageEnd(() => {
        this.onPageLoaded(controller)
      })
      .width(WEB_WIDTH * 100 / DEFAULT_SCALE)
      .height(WEB_HEIGHT * 100 / DEFAULT_SCALE)
      .scale({ x: this.webScale / 100, y: this.webScale / 100 })
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .hitTestBehavior(HitTestMode.Block)
        .onClick((event: ClickEvent) => this.onBackdropClick(event))

      Column() {
        Row() {
          Stack() {
            ForEach([-1, 0, 1], (index: number) => {
              Row()
                .width(this.dragging ? 16 : 4)
                .height(4)
                .borderRadius(2)
                .backgroundColor(this.appTheme.fontPrimary)
                .translate({ x: index * (this.dragging ? 12 : 8) })
            })
          }
          .width(40)
          .opacity(this.dragging ? 1 : 0.35)
        }
        .width('100%')
        .height(HANDLE_HEIGHT)
        .justifyContent(FlexAlign.Center)
        .accessibilityText('验证窗口设置，拖动可移动窗口')
        .onClick(() => {
          this.showOptions = !this.showOptions
        })
        .gesture(
          PanGesture()
            .onActionStart(() => {
              this.showOptions = false
              this.dragStartX = this.offsetX
              this.dragStartY = this.offsetY
              this.setDragging(true)
            })
            .onActionUpdate((event: GestureEvent) => {
              this.moveTo(this.dragStartX + event.offsetX, this.dragStartY + event.offsetY)
            })
            .onActionEnd(() => {
              this.setDragging(false)
              this.saveGeometry()
            })
            .onActionCancel(() => {
              this.setDragging(false)
            })
        )

        Stack() {
          if (this.resizing) {
            Text(`拖拽以调整窗口大小\n当前比例 ${this.webScale}%`)
              .fontColor(this.appTheme.fontPrimary)
              .fontSize(16)
              .textAlign(TextAlign.Center)
          } else {
            this.verificationWeb(this.controller)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .clip(true)

        Row() {
          Text(`今日已完成 ${this.todayCount} 次验证`)
            .fontSize(14)
            .maxLines(1)
            .minFontSize(10)
            .maxFontSize(14)
            .fontColor(this.appTheme.fontSecondary)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)

          Button('已完成')
            .height(36)
            .fontSize(15)
            .fontColor(this.appTheme.fontEmphasize)
            .buttonStyle(ButtonStyleMode.NORMAL)
            .margin({ left: 6 })
            .onClick(() => {
              this.onDone()
            })

          Stack({ alignContent: Alignment.BottomEnd }) {
            Row()
              .width(20)
              .height(20)
              .borderWidth({ right: 4, bottom: 4 })
              .borderRadius({ bottomRight: 16 })
              .borderColor(this.appTheme.fontPrimary)
              .opacity(this.resizing ? 1 : 0.35)
              .margin({ right: 4, bottom: 4 })
          }
          .width(40)
          .height(48)
          .hitTestBehavior(HitTestMode.Block)
          .onTouch((event: TouchEvent) => this.resize(event))
          .accessibilityText('调整验证窗口大小')
        }
        .width('100%')
        .height(48)
        .padding({ left: 12 })
      }
      .width(WEB_WIDTH * this.webScale / DEFAULT_SCALE)
      .height(CONTROLS_HEIGHT + WEB_HEIGHT * this.webScale / DEFAULT_SCALE)
      .constraintSize({ maxWidth: '100%', maxHeight: '80%' })
      .backgroundColor(this.appTheme.backgroundPrimary)
      .borderRadius(16)
      .clip(true)
      .shadow(this.dragging ? ShadowStyle.OUTER_FLOATING_MD : ShadowStyle.OUTER_DEFAULT_MD)
      .translate({ x: this.offsetX, y: this.offsetY })
      .onTouch((event: TouchEvent) => {
        if (event.type == TouchType.Down && event.touches[0].y > HANDLE_HEIGHT) {
          this.showOptions = false
        }
      })
      .visibility(this.positionReady ? Visibility.Visible : Visibility.Hidden)
      .onSizeChange((oldValue, newValue) => {
        this.dialogWidth = newValue.width as number
        this.dialogHeight = newValue.height as number
        this.moveTo(this.offsetX, this.offsetY)
      })
      if (this.showOptions && this.positionReady && this.areaWidth > 0 && this.dialogHeight > 0) {
        this.moveOptions()
      }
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
