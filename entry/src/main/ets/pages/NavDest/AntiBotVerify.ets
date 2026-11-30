import { webview } from '@kit.ArkWeb'
import { URL } from '../../api/base'
import {
  BROWSER_USER_AGENT,
  getUserCookies,
  mergeAntiBotCookies,
  setRequestUserAgent
} from '../../api/request'
import { antiBotChallenge } from '../../common/antiBot/AntiBotChallenge'
import { BottomSafeArea } from '../../common/component/BottomSafeArea'
import { TitleBar } from '../../common/component/TitleBar'
import { FontSizeEnum } from '../../common/fontSize/FontSizeEnum'
import { AppThemeColor } from '../../common/theme/basic/basic'
import { PropKey } from '../../common/Constants'
import { PreferenceState } from '../NavProvider/NavigationPage'

const PAGE_CHALLENGE_PATTERN: RegExp =
  /安全验证|滑动验证|拖动滑块|人机验证|请完成以下操作|请完成验证|访问验证|阿里云ESA|Alibaba Cloud ESA|captcha|slider/i

const PAGE_SOLVED_PATTERN: RegExp = /验证通过|验证成功/i

function parseCookieString(cookieString: string): Record<string, string> {
  const result: Record<string, string> = {}
  if (cookieString.length == 0) {
    return result
  }
  cookieString.split(';').forEach(item => {
    const trimmed = item.trim()
    const index = trimmed.indexOf('=')
    if (index > 0) {
      const name = trimmed.substring(0, index).trim()
      const value = trimmed.substring(index + 1).trim()
      if (name.length > 0) {
        result[name] = value
      }
    }
  })
  return result
}

@Component
export struct AntiBotVerifyPage {
  @Consume(PropKey.pathStack) pathStack: NavPathStack
  @Consume appTheme: AppThemeColor
  @Consume appState: PreferenceState
  controller: webview.WebviewController = new webview.WebviewController()
  @State pageUrl: string = ''
  @State loading: boolean = true
  private finished: boolean = false
  private finishing: boolean = false
  private cookiesPrepared: boolean = false
  private mainPageLoads: number = 0
  private stableNoChallenge: number = 0
  private pollTimer: number = -1

  aboutToAppear(): void {
    this.prepare()
  }

  aboutToDisappear(): void {
    this.stopPolling()
    if (!this.finished) {
      antiBotChallenge.cancel('安全验证未完成')
    }
  }

  private prepare(): void {
    const target = antiBotChallenge.getChallengeUrl()
    this.pageUrl = target.length > 0 ? target : URL.WEB_BASE
  }

  private prepareCookies(): void {
    if (this.cookiesPrepared) {
      return
    }
    this.cookiesPrepared = true
    try {
      webview.WebCookieManager.clearAllCookiesSync()
    } catch (error) {
    }
    const cookies = getUserCookies()
    const names = Object.keys(cookies)
    for (let i = 0; i < names.length; i++) {
      const name = names[i]
      const value = cookies[name]
      if (value != undefined && value.length > 0) {
        try {
          webview.WebCookieManager.configCookieSync(URL.WEB_BASE, `${name}=${value}`)
        } catch (error) {
        }
      }
    }
  }

  private fetchClearanceCookie(): string {
    const urls: string[] = [URL.WEB_BASE]
    if (this.pageUrl.length > 0 && this.pageUrl != URL.WEB_BASE) {
      urls.push(this.pageUrl)
    }
    for (let i = 0; i < urls.length; i++) {
      try {
        const cookieString = webview.WebCookieManager.fetchCookieSync(urls[i])
        const match = cookieString.match(/(?:^|; )(?:acw_sc__[^=]*|aliyungf_tc|__esa[^=]*)=([^;]*)/)
        if (match && match.length > 1 && match[1].length > 0) {
          return match[1]
        }
      } catch (error) {
      }
    }
    return ''
  }

  private syncCookiesFromWeb(): void {
    const merged: Record<string, string> = {}
    const urls: string[] = [URL.WEB_BASE]
    if (this.pageUrl.length > 0 && this.pageUrl != URL.WEB_BASE) {
      urls.push(this.pageUrl)
    }
    urls.forEach(item => {
      try {
        const parsed = parseCookieString(webview.WebCookieManager.fetchCookieSync(item))
        Object.keys(parsed).forEach(name => {
          merged[name] = parsed[name]
        })
      } catch (error) {
      }
    })
    mergeAntiBotCookies(merged)
  }

  private finish(): void {
    if (this.finished) {
      return
    }
    this.finished = true
    this.stopPolling()
    this.syncCookiesFromWeb()
    antiBotChallenge.complete()
    this.pathStack.pop()
  }

  private finishAfterPageSettled(): void {
    if (this.finished || this.finishing) {
      return
    }
    this.finishing = true
    setTimeout((): void => {
      this.finishing = false
      this.finish()
    }, 300)
  }

  private cancelAndPop(): void {
    if (this.finished) {
      return
    }
    this.finished = true
    this.stopPolling()
    antiBotChallenge.cancel('安全验证未完成')
    this.pathStack.pop()
  }

  private startPolling(): void {
    if (this.pollTimer >= 0) {
      return
    }
    this.pollTimer = setInterval(() => this.checkPage(), 800)
  }

  private stopPolling(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer)
      this.pollTimer = -1
    }
  }

  private checkPage(): void {
    if (this.finished || this.pageUrl.length == 0) {
      return
    }
    const script =
      '(function(){var b=document.body;var h=document.documentElement;var t=document.title||"";var s=b?b.innerText:"";if(s&&s.length>800){s=s.substring(0,800);}return (document.contentType||"")+"\\n"+t+"\\n"+s;})()'
    try {
      this.controller.runJavaScript(script).then((text: string) => {
        if (this.finished) {
          return
        }
        const contentTypeEnd = text.indexOf('\n')
        const contentType = contentTypeEnd > 0 ? text.substring(0, contentTypeEnd).toLowerCase() : ''
        const bodyStart = contentTypeEnd > 0 ? text.indexOf('\n', contentTypeEnd + 1) : -1
        const body = bodyStart >= 0 ? text.substring(bodyStart + 1) : text
        const bodyTrimmed = body.trim()
        const challengeVisible = PAGE_CHALLENGE_PATTERN.test(text)
        if (contentType.includes('application/json') || contentType.includes('text/plain') ||
          bodyTrimmed.startsWith('{') || bodyTrimmed.startsWith('[')) {
          this.finishAfterPageSettled()
        } else {
          const clearance = this.fetchClearanceCookie()
          const solvedVisible = PAGE_SOLVED_PATTERN.test(text)
          this.stableNoChallenge = clearance.length > 0 && !challengeVisible ? this.stableNoChallenge + 1 : 0
          if (clearance.length > 0 &&
            ((!challengeVisible && (this.mainPageLoads >= 2 || this.stableNoChallenge >= 3)) || solvedVisible)) {
            this.finishAfterPageSettled()
          }
        }
      }).catch(() => {
      })
    } catch (error) {
    }
  }

  build() {
    NavDestination() {
      Column() {
        TitleBar({
          titleContent: '安全验证',
          useRightMenu: false,
          clickLeftButton: () => {
            this.cancelAndPop()
          }
        }) {
          Text('我已完成')
            .fontSize(FontSizeEnum[this.appState.fontSize].vp14)
            .fontColor(this.appTheme.fontEmphasize)
            .padding({ left: 8, right: 16, top: 14, bottom: 14 })
            .onClick(() => this.finish())
        }
        Row() {
          Text('论坛触发了安全验证，请拖动滑块完成；若未自动返回，请点击右上角“我已完成”。')
            .fontSize(FontSizeEnum[this.appState.fontSize].vp13)
            .fontColor(this.appTheme.fontSecondary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .backgroundColor(this.appTheme.backgroundSecondary)

        Stack({ alignContent: Alignment.TopStart }) {
          if (this.pageUrl.length > 0) {
            Web({ src: '', controller: this.controller })
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .fileAccess(false)
              .cacheMode(CacheMode.Online)
              .onControllerAttached(() => {
                this.prepareCookies()
                setRequestUserAgent(BROWSER_USER_AGENT)
                try {
                  this.controller.setCustomUserAgent(BROWSER_USER_AGENT)
                } catch (error) {
                }
                try {
                  this.controller.loadUrl(this.pageUrl)
                } catch (error) {
                }
              })
              .onPageBegin(() => {
                this.loading = true
              })
              .onPageEnd(() => {
                this.mainPageLoads += 1
                this.loading = false
                this.startPolling()
                this.checkPage()
              })
              .onErrorReceive(() => {
                this.loading = false
              })
              .width('100%')
              .height('100%')
          }

          if (this.loading) {
            Row() {
              LoadingProgress()
                .width(40)
                .height(40)
                .color(this.appTheme.fontEmphasize)
            }
            .width('100%')
            .height(56)
            .justifyContent(FlexAlign.Center)
          }
        }
        .layoutWeight(1)

        BottomSafeArea()
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor(this.appTheme.backgroundSecondary)
    .onReady((context: NavDestinationContext) => {
      this.pathStack = context.pathStack
    })
    .onBackPressed(() => {
      this.cancelAndPop()
      return true
    })
  }
}

@Builder
export function RegisterBuilder() {
  AntiBotVerifyPage()
}
