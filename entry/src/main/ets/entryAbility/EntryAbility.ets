import { minuteClock } from '../common/MinuteClock'
import { AbilityConstant, Configuration, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { isLandscapeOrientation } from '../common/SplitModeHelper';
import { HistoryDbInit, FlushThreadViewHistory } from '../common/dataStore/HistoryData';
import { saveAvatarCacheState } from '../common/component/Avatar'
import { imageBackgroundGuard } from '../common/component/ImageContainer';
import { BusinessError } from '@kit.BasicServicesKit';
import { PreferenceManager } from '../config/UserConfig';
import { dailySign, initAccountManager } from '../common/account/AccountManager';
import { DraftDbInit } from '../common/dataStore/DraftData';
import { initJsonStorage } from '../common/dataStore/JsonPersist';
import { Event } from '../common/Events';
import { PropKey, SafeArea } from '../common/Constants';
import { CacheDbInit } from '../common/dataStore/ApiCacheData';
import { SmilyImageCacheInit } from '../common/dataStore/SmilyCache';
import { loadUserTags } from '../common/dataStore/UserTag';
import { loadPostLocationData } from '../common/dataStore/PostLocationData';
import { loadImageSizeData } from '../common/dataStore/ImageSizeData';
import { flushAllPersistMaps } from '../common/dataStore/PersistMap';
import { ShowSystemBars, HideSystemBars } from '../common/theme/SetStatusBarColor';
import { wafCookieStore } from '../common/net/WafCookieStore';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    PreferenceManager.init(this.context)
    HistoryDbInit(this.context)
    DraftDbInit(this.context)
    CacheDbInit(this.context)
    SmilyImageCacheInit(this.context)
    initAccountManager()
    wafCookieStore.init(this.context)
    initJsonStorage(this.context.filesDir)
    loadUserTags()
    loadPostLocationData()
    loadImageSizeData()
    AppStorage.setOrCreate(PropKey.currentColorMode, this.context.config.colorMode)
    if (want.uri) {
      this.wantWithUri(want.uri)
    }
  }

  wantWithUri(uri: string) {
    this.context.eventHub.emit(Event.WantWithUri, uri)
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam) {
    if (want.uri) {
      this.wantWithUri(want.uri)
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.context.eventHub.on(Event.ShowSystemBars, (): void => ShowSystemBars(this.context))
    this.context.eventHub.on(Event.HideSystemBars, (): void => HideSystemBars(this.context))
    windowStage.loadContent('pages/NavProvider/NavigationPage', (err) => {
      if (err.code) {
        hilog.error(0x0000, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err) ?? '');
        return;
      }
      let windowClass: window.Window = windowStage.getMainWindowSync()
      // 记录窗口宽度与设备朝向，供双栏显示、跟手弹窗等运行时判定使用
      AppStorage.setOrCreate(PropKey.windowWidth, windowClass.getWindowProperties().windowRect.width)
      AppStorage.setOrCreate(PropKey.windowIsLandscape, isLandscapeOrientation())
      windowClass.on('windowSizeChange', (size: window.Size) => {
        AppStorage.setOrCreate(PropKey.windowWidth, size.width)
        AppStorage.setOrCreate(PropKey.windowIsLandscape, isLandscapeOrientation())
      })
      let isLayoutFullScreen = true
      windowClass.setWindowLayoutFullScreen(isLayoutFullScreen).then(() => {
        // 把安全区大小挂到状态上
        let type = window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR
        let avoidArea = windowClass.getWindowAvoidArea(type)
        let bottomRectHeight = avoidArea.bottomRect.height
        AppStorage.setOrCreate(SafeArea.bottom, bottomRectHeight)

        type = window.AvoidAreaType.TYPE_SYSTEM
        avoidArea = windowClass.getWindowAvoidArea(type);
        let topRectHeight = avoidArea.topRect.height
        AppStorage.setOrCreate(SafeArea.top, topRectHeight)

        windowClass.on('avoidAreaChange', (data) => {
          if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
            // 应用主动隐藏状态栏期间冻结顶部安全区，避免下层页面与查看器按钮布局跳动
            if (data.area.topRect.height > 0) {
              AppStorage.setOrCreate(PropKey.statusBarHiddenByApp, false)
              AppStorage.setOrCreate(SafeArea.top, data.area.topRect.height)
            } else if (AppStorage.get<boolean>(PropKey.statusBarHiddenByApp) != true) {
              AppStorage.setOrCreate(SafeArea.top, data.area.topRect.height)
            }
          } else if (data.type == window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
            AppStorage.setOrCreate(SafeArea.bottom, data.area.bottomRect.height)
          } else if (data.type == window.AvoidAreaType.TYPE_KEYBOARD) {
            AppStorage.setOrCreate(SafeArea.keyboard, data.area.bottomRect.height)
          }
        })
      }).catch((err: BusinessError) => {
        console.error('Failed to set the window layout to full-screen mode. Cause:' + JSON.stringify(err));
      })
    })
  }

  onDestroy(): void | Promise<void> {
    minuteClock.setActive(false)
    return FlushThreadViewHistory()
  }

  onBackground(): void {
    // 需早于可见区域归零事件：登记此刻还处于激活态的图片容器，使其不因切后台而销毁
    imageBackgroundGuard.onAppBackground()
    minuteClock.setActive(false)
    AppStorage.setOrCreate(PropKey.appForeground, false)
    FlushThreadViewHistory()
    saveAvatarCacheState()
    flushAllPersistMaps()
  }

  onForeground(): void {
    AppStorage.setOrCreate(PropKey.appForeground, true)
    minuteClock.setActive(true)
    dailySign()
  }

  onConfigurationUpdate(newConfig: Configuration) {
    AppStorage.setOrCreate(PropKey.currentColorMode, newConfig.colorMode)
  }
}
