/**
 * NavigationPage.ets
 * 应用的Entry组件。Navigation作为基础页面容器，其中：
 * 导航内容（Navigation的子组件）包含“论坛列表页”“主题帖列表页”，位于pages/NavProvider下
 * 非首页显示（NavDestination的子组件）的子页面位于pages/NavDest下
 * 另有侧边栏内容，位于pages/NavProvider/SideMenu.ets
 */
import { ForumInfo } from '../../api/model/forumGroup'
import { AnimationSetUp, AniSpeed, AppearDisappearAni } from '../../common/Animation'
import { ForumGroupView } from './ForumGroup'
import { ThreadListView } from './ThreadList'
import { common, ConfigurationConstant } from '@kit.AbilityKit'
import { Event } from '../../common/Events'
import { SideMenu } from './SideMenu'
import { LoginDialog } from '../../common/account/LoginDialog'
import { PreferenceManager } from '../../config/UserConfig'
import { ImageKnife } from '@ohos/imageknife'
import { removeExpiredAvatar } from '../../common/component/Avatar'
import { ImageCacheSize } from '../../common/component/preference/ImageCachePref'
import { themeFromIndex } from '../../common/theme/ThemeEnum'
import { AppThemeColor } from '../../common/theme/basic/basic'
import { themeColorDark } from '../../common/theme/basic/dark'
import { ThemeColorLight } from '../../common/theme/basic/light'
import { SetStatusBarColor } from '../../common/theme/SetStatusBarColor'
import { openS1LinkLike } from '../../common/WantUitl'
import {
  defaultApplicationConfig,
  FollowHandDialogMode,
  FontSizeIndex,
  FontSizeOverride,
  HiddenPostDisplay,
  ImageLoadMode,
  PostColorMode,
  PostImageWaterfall,
  UpdateCheckInterval
} from '../../config/v1/default'
import { ImageLoadPolicy } from '../../common/net/ImageLoadPolicy'
import { PropKey, SafeArea } from '../../common/Constants'
import { openSplitModeShortcut } from '../NavDest/SplitModeShortcut'
import { splitDisplayActive } from '../../common/SplitModeHelper'
import { PageNameEnum } from '../PageNameEnum'
import { GotoThreadDialog } from '../../common/component/GotoThreadDialog'
import { openUserGuide } from '../NavDest/UserGuide'
import { promptAction } from '@kit.ArkUI'
import { PostSignature } from '../../common/PostSignature'
import { checkVersionOnStartup } from '../../common/VersionCheck'
import { FontSizeSetup } from '../../common/fontSize/FontSizeEnum'
import { WafVerifyOverlay } from '../../common/component/WafVerifyOverlay'
import { wafGate } from '../../common/net/WafGate'

enum NavigationProvider {
  ForumGroupView = 'ForumGroupView',
  ThreadList = 'ThreadList'
}

export enum SideBarLayout {
  width = 280
}

/**
 * 要挂载到NavigationPage中的@Provide appState的配置项
 * 必须在NavigationPage的aboutToAppear中将初始化为实际存储的配置项的值
 * 对其的修改也需要用PreferenceManager.modify来同步到持久化首选项
 */
export interface PreferenceState {
  textCopyable: boolean
  postAlphabetIndexer: boolean
  showCredit: boolean
  fontSize: number
  fontSizeOverride: FontSizeOverride
  darkModeContentColorAdjust: boolean
  textColorLight: string
  textColorDark: string
  postColorMode: PostColorMode
  imageLoadMode: ImageLoadMode
  postImageWaterfall: PostImageWaterfall
  postImageWaterfallMinCount: number
  hiddenPostDisplay: HiddenPostDisplay
  splitModePortrait: boolean
  splitModeLandscape: boolean
  splitModeTempOff: boolean
  followHandDialog: FollowHandDialogMode
  threadItemGap: number
  contentLineSpace: number
  updateCheckInterval: UpdateCheckInterval
  recommendEnabled: boolean
}

@Entry
@Component
@Preview
struct NavigationPage {
  context = getContext(this) as common.UIAbilityContext
  @Provide(PropKey.pathStack) pathStack: NavPathStack = new NavPathStack()
  @State navProvider: NavigationProvider = NavigationProvider.ForumGroupView
  @Provide @Watch('onForumInfoUpdate') forumInfo?: ForumInfo = undefined
  @Provide sideMenuShow: number = 0
  private imageLoadPolicy: ImageLoadPolicy = new ImageLoadPolicy()
  private imageModeReady: boolean = false
  @StorageProp(PropKey.appForeground) @Watch('syncImageLoading') foreground: boolean = true
  @Provide @Watch('syncImageLoading') appState: PreferenceState = {
    imageLoadMode: defaultApplicationConfig.image_load_mode,
    textCopyable: defaultApplicationConfig.post_copyable,
    postAlphabetIndexer: defaultApplicationConfig.post_alphabet_indexer,
    showCredit: defaultApplicationConfig.show_credit,
    fontSize: defaultApplicationConfig.font_size,
    fontSizeOverride: defaultApplicationConfig.font_size_override,
    darkModeContentColorAdjust: defaultApplicationConfig.dark_mode_content_color_adjust,
    textColorLight: defaultApplicationConfig.text_color_light,
    textColorDark: defaultApplicationConfig.text_color_dark,
    postColorMode: defaultApplicationConfig.post_color_mode,
    postImageWaterfall: defaultApplicationConfig.post_image_waterfall_portrait,
    postImageWaterfallMinCount: defaultApplicationConfig.post_image_waterfall_min_count,
    hiddenPostDisplay: defaultApplicationConfig.hidden_post_display,
    splitModePortrait: defaultApplicationConfig.split_mode_portrait,
    splitModeLandscape: defaultApplicationConfig.split_mode_landscape,
    splitModeTempOff: false,
    followHandDialog: defaultApplicationConfig.follow_hand_dialog,
    threadItemGap: defaultApplicationConfig.thread_item_gap,
    contentLineSpace: defaultApplicationConfig.content_line_space,
    updateCheckInterval: defaultApplicationConfig.update_check_interval,
    recommendEnabled: defaultApplicationConfig.recommend_enabled
  }
  @Provide appThemeWhenLightMode: AppThemeColor = new ThemeColorLight()
  @Provide @Watch('updateStatesBarColor') appTheme: AppThemeColor = new ThemeColorLight()
  @StorageProp(PropKey.currentColorMode) @Watch('onColorModeChange') currentMode: number =
    ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
  @StorageLink(PropKey.wafVerifyUrl) wafVerifyUrl: string = ''
  @StorageProp(PropKey.windowIsLandscape) @Watch('onOrientationChange') windowIsLandscape: boolean = false
  @StorageProp(SafeArea.top) topRectHeight: number = 0
  loginDialog: CustomDialogController = new CustomDialogController({
    autoCancel: false,
    alignment: DialogAlignment.Top,
    offset: {
      dx: 0,
      dy: 72
    },
    builder: LoginDialog(),
  })
  gotoThreadDialog: CustomDialogController = new CustomDialogController({
    builder: GotoThreadDialog({ getPathStack: () => this.pathStack }),
  })

  updateStatesBarColor() {
    SetStatusBarColor(this.context, this.appTheme)
  }

  onColorModeChange() {
    if (this.currentMode == ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      this.appTheme = themeColorDark
    } else {
      this.appTheme = this.appThemeWhenLightMode
    }
  }

  splitModeEnabled(): boolean {
    return !this.appState.splitModeTempOff
      && (this.windowIsLandscape ? this.appState.splitModeLandscape : this.appState.splitModePortrait)
  }

  syncImageLoading(): void {
    if (this.imageModeReady) {
      this.imageLoadPolicy.update(this.appState.imageLoadMode, this.foreground)
    }
  }

  aboutToDisappear(): void {
    this.imageModeReady = false
    this.imageLoadPolicy.update(ImageLoadMode.manual, false)
  }

  onOrientationChange() {
    PreferenceManager.readonly(conf => {
      this.appState.postImageWaterfall = this.windowIsLandscape
        ? conf.post_image_waterfall_landscape : conf.post_image_waterfall_portrait
    })
  }

  aboutToAppear(): void {
    wafGate.setUiReady(true)
    PreferenceManager.readonly(conf => {
      this.appState.imageLoadMode = conf.image_load_mode
      this.imageModeReady = true
      this.syncImageLoading()
      this.appThemeWhenLightMode = themeFromIndex(conf.theme, conf.custom_theme_colours)
      this.appState.textCopyable = conf.post_copyable
      this.appState.postAlphabetIndexer = conf.post_alphabet_indexer
      this.appState.showCredit = conf.show_credit
      FontSizeSetup(conf.font_size)
      this.appState.fontSize = conf.font_size
      this.appState.fontSizeOverride = conf.font_size_override
      this.appState.darkModeContentColorAdjust = conf.dark_mode_content_color_adjust
      this.appState.textColorLight = conf.text_color_light
      this.appState.textColorDark = conf.text_color_dark
      this.appState.postColorMode = conf.post_color_mode
      this.appState.postImageWaterfall = this.windowIsLandscape
        ? conf.post_image_waterfall_landscape : conf.post_image_waterfall_portrait
      this.appState.postImageWaterfallMinCount = conf.post_image_waterfall_min_count
      this.appState.hiddenPostDisplay = conf.hidden_post_display
      this.appState.splitModePortrait = conf.split_mode_portrait
      this.appState.splitModeLandscape = conf.split_mode_landscape
      this.appState.followHandDialog = conf.follow_hand_dialog
      this.appState.threadItemGap = conf.thread_item_gap
      this.appState.contentLineSpace = conf.content_line_space
      this.appState.updateCheckInterval = conf.update_check_interval
      this.appState.recommendEnabled = conf.recommend_enabled
      AnimationSetUp(conf.ani_speed_ratio)
      PostSignature.init(conf.post_signature,
        this.context.resourceManager.getStringSync($r('app.string.app_name').id),
        conf.post_signature_device_info)
      if (conf.dark_mode_follow_system) {
        this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET)
      } else {
        this.context.getApplicationContext().setColorMode(conf.light_dark_mode_prefer)
      }
      if (conf.first_run) {
        PreferenceManager.modify(conf => {
          conf.first_run = false
          openUserGuide(this.pathStack)
          promptAction.showToast({
            message: '初次启动，为您打开使用手册',
            duration: 3000
          })
        })
      }
      this.onColorModeChange()
      ImageKnife.getInstance()
        .initFileCache(this.context, 65536, ImageCacheSize[conf.image_cache_size] * 1024 * 1024)
        .then((): void => removeExpiredAvatar())
      checkVersionOnStartup(this.context)
    })
    this.context.eventHub.on(Event.OpenLoginDialog, () => {
      this.loginDialog.open()
    })
    this.context.eventHub.on(Event.OpenGotoThreadDialog, () => {
      this.gotoThreadDialog.open()
    })
    this.context.eventHub.on(Event.ReturnToHomePage, () => {
      this.forumInfo = undefined
      this.pathStack.clear()
    })
    this.context.eventHub.on(Event.LightModeThemeSwitched, () => {
      PreferenceManager.readonly(conf => {
        this.appThemeWhenLightMode = themeFromIndex(conf.theme, conf.custom_theme_colours)
        this.onColorModeChange()
      })
    })
    this.context.eventHub.on(Event.WantWithUri, (uri: string) => {
      openS1LinkLike(uri, this.pathStack, this.context, '', undefined, false)
    })
  }

  build() {
    Stack() {
      Column() {
        Navigation(this.pathStack) {
          if (this.navProvider == NavigationProvider.ForumGroupView) {
            ForumGroupView().transition(AppearDisappearAni)
          } else if (this.navProvider == NavigationProvider.ThreadList) {
            ThreadListView().transition(AppearDisappearAni)
          }
        }
        .onNavigationModeChange(mode => {
          if (mode == NavigationMode.Split) {
            openSplitModeShortcut(this.pathStack)
          } else {
            this.pathStack.removeByName(PageNameEnum.SplitModeShortcut)
          }
        })
        .backgroundColor(this.appTheme.backgroundSecondary)
        .titleMode(NavigationTitleMode.Mini)
        .hideTitleBar(true)
        .hideBackButton(true)
        .navBarWidthRange(['35%', '50%'])
        .navBarWidth(400)
        .mode(this.splitModeEnabled() ? NavigationMode.Auto : NavigationMode.Stack)
      }
      .offset({ top: 0 })
      .height('100%')
      .width('100%')

      Column() {

      }
      .height('100%')
      .width('100%')
      .backgroundColor(Color.Black)
      .opacity(this.sideMenuShow * 0.4)
      .animation({ duration: AniSpeed.ms150, curve: Curve.EaseIn })
      .onClick(() => this.sideMenuShow = 0)
      .enabled(this.sideMenuShow == 1)

      Column() {
        SideMenu()
      }
      .height('100%')
      .width(SideBarLayout.width)
      .backgroundColor(this.appTheme.backgroundSecondary)
      .offset({ top: 0, left: (this.sideMenuShow - 1) * SideBarLayout.width })
      .animation({ duration: AniSpeed.ms150 })
      .gesture(PanGesture({ direction: PanDirection.Left, distance: 1 })
        .onActionUpdate(e => {
          this.sideMenuShow = Math.min(1, Math.max(1 - (-e.offsetX / SideBarLayout.width), 0))
        })
        .onActionEnd(e => {
          if (this.sideMenuShow < 0.5 || e.velocity > 400) {
            this.sideMenuShow = 0
          } else {
            this.sideMenuShow = 1
          }
        })
        .onActionCancel(() => {
          this.sideMenuShow = 1
        })
      )
      if (this.wafVerifyUrl.length > 0) {
        WafVerifyOverlay()
      }
    }.alignContent(Alignment.TopStart)
    .margin({ top: px2vp(this.topRectHeight) })
  }

  onForumInfoUpdate() {
    if (this.forumInfo == null) {
      this.navProvider = NavigationProvider.ForumGroupView
    } else {
      this.navProvider = NavigationProvider.ThreadList
    }
  }

  onBackPress(): boolean | void {
    if (this.wafVerifyUrl.length > 0) {
      wafGate.finish(false)
      return true
    }
    if (this.pathStack.size() > 0 && !(splitDisplayActive(this.appState.splitModePortrait,
      this.appState.splitModeLandscape, this.appState.splitModeTempOff)
      && this.pathStack.size() == 1
      && this.pathStack.getAllPathName()[0] == PageNameEnum.SplitModeShortcut)) { // 分栏时有1个垫底的页面
      this.pathStack.pop()
      return true
    } else if (this.navProvider == NavigationProvider.ThreadList) {
      this.forumInfo = undefined
      return true
    }
    return false
  }
}
