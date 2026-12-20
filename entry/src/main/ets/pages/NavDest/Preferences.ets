import { OuterScroller } from '../../common/component/OuterScroller'
import { TitleBar } from '../../common/component/TitleBar'
import { ImageLoadDesc, ImageLoadPref } from '../../common/component/preference/ImageLoadPref'
import { ImageCachePref } from '../../common/component/preference/ImageCachePref'
import { ImageKnife } from '@ohos/imageknife'
import { clearAvatarCache } from '../../common/component/Avatar'
import { AvatarCachePref } from '../../common/component/preference/AvatarCachePref'
import { ThemeSelectPanel } from '../../common/component/preference/ThemeSelect'
import { AppThemeColor } from '../../common/theme/basic/basic'
import { PreferenceManager } from '../../config/UserConfig'
import { common, ConfigurationConstant } from '@kit.AbilityKit'
import { promptAction } from '@kit.ArkUI'
import { PreferenceState } from '../NavProvider/NavigationPage'
import { FontSize, FontSizeEnum, FontSizeSetup } from '../../common/fontSize/FontSizeEnum'
import {
  ContentFontSizeOverridePref,
  FontOverrideModeDesc
} from '../../common/component/preference/ContentFontSizeOverridePref'
import { openOrJumpTo } from '../SingletonPage'
import { PageNameEnum } from '../PageNameEnum'
import { defaultApplicationConfig, FollowHandDialogDesc, FontSizeIndex } from '../../config/v1/default'
import { HiddenPostDisplayModeDesc, HiddenPostPref } from '../../common/component/preference/HiddenPostPref'
import { PostImageWaterfallPref } from '../../common/component/preference/PostImageWaterfallPref'
import { FollowHandDialogPref } from '../../common/component/preference/FollowHandDialogPref'
import { openSplitModeShortcut } from './SplitModeShortcut'
import { splitDisplayActive } from '../../common/SplitModeHelper'
import { PropKey } from '../../common/Constants'
import {
  ApiCacheState,
  CLEAN_UP_CACHE_THRESHOLD,
  clearApiCache,
  getApiCacheState
} from '../../common/dataStore/ApiCacheData'
import { PostSignature } from '../../common/PostSignature'
import { AnimationSetUp, AniSpeed, OpacityTransition } from '../../common/Animation'
import { FoldMenu } from '../../common/component/FoldMenu'
import { TextColorPanel } from '../../common/component/preference/TextColorPref'
import BuildProfile from 'BuildProfile'
import { LengthUnit } from '@ohos.arkui.node'
import { clearSmilyImageCache } from '../../common/dataStore/SmilyCache'
import { SliderReset } from '../../common/component/SliderReset'
import {
  exportPersonalData,
  formatPersonalDataTime,
  importPersonalDataBundle,
  PersonalDataBundle,
  selectPersonalDataBundle
} from '../../common/dataStore/PersonalDataBackup'
import { collectCrashLogs, CrashLogMode, exportCrashLogs } from '../../common/dataStore/CrashLogData'
import { CopyText } from '../../common/ShareKit'
import { Event } from '../../common/Events'
import { waitFor } from '../../common/AwaitUtil'
import {
  Recommend, RecommendState, RecommendStatus
} from '../../common/recommend/RecommendManager'
import { RecommendPrefDesc } from '../../config/v1/default'
import {
  hasCustomLoadingIcon,
  pickAndSetCustomLoadingIcon,
  resetCustomLoadingIcon
} from '../../common/dataStore/CustomLoadingIcon'

export interface PreferenceParam {}

const SettingColumnSpace = 8

@Component
export struct PreferencePage {
  context = getContext(this) as common.UIAbilityContext
  @Consume(PropKey.pathStack) pathStack: NavPathStack
  @Consume appTheme: AppThemeColor
  @State pageParam: PreferenceParam = {}
  @State imageCacheUsage: number = 0
  @Consume @Watch('appStateChanged') appState: PreferenceState
  @State settingRow: SettingRow = new SettingRow(FontSizeEnum[this.appState.fontSize])
  @StorageProp(PropKey.currentColorMode) currentColorMode: number = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
  @State textSecondary: TextSecondary = new TextSecondary(this.appState.fontSize)
  @State darkModeFollowSys: boolean = defaultApplicationConfig.dark_mode_follow_system
  @State showTopThread: boolean = defaultApplicationConfig.show_top_thread
  @State postSignature: boolean = defaultApplicationConfig.post_signature
  @State postSignatureDeviceInfo: boolean = defaultApplicationConfig.post_signature_device_info
  @State apiCacheUsage?: ApiCacheState = undefined
  @State postSignatureDisplayText: string = PostSignature.displayText()
  @State aniSpeedRatio: number = AniSpeed.ratio
  @State personalDataWorking: boolean = false
  @State personalDataExportPath: string = ''
  @State crashLogModeSelected: number = 0
  @State recommendTopK: number = defaultApplicationConfig.recommend_top_k
  @State recommendPref: number = defaultApplicationConfig.recommend_pref
  @State recommendStatus?: RecommendStatus = undefined
  @State customLoadingIconEnabled: boolean = false
  @State customLoadingIconRotate: boolean = true
  @State customLoadingIconScaleTop: number = defaultApplicationConfig.custom_loading_icon_scale_top
  @State customLoadingIconScaleOther: number = defaultApplicationConfig.custom_loading_icon_scale_other
  @State postImageWaterfallMinCount: number = defaultApplicationConfig.post_image_waterfall_min_count
  @StorageProp(PropKey.windowIsLandscape) isLandscape: boolean = false

  aboutToAppear(): void {
    this.imageCacheUsage = ImageKnife.getInstance().getFileCache().currentMemory
    getApiCacheState().then(v => this.apiCacheUsage = v)
    this.reloadConfigState()
    this.refreshRecommendStatus()
    this.customLoadingIconEnabled = hasCustomLoadingIcon()
  }

  reloadConfigState() {
    PreferenceManager.readonly(conf => {
      this.darkModeFollowSys = conf.dark_mode_follow_system
      this.showTopThread = conf.show_top_thread
      this.postSignature = conf.post_signature
      this.postSignatureDeviceInfo = conf.post_signature_device_info
      this.aniSpeedRatio = conf.ani_speed_ratio
      this.customLoadingIconRotate = conf.custom_loading_icon_rotate
      this.customLoadingIconScaleTop = conf.custom_loading_icon_scale_top
      this.customLoadingIconScaleOther = conf.custom_loading_icon_scale_other
      this.recommendTopK = Math.min(Math.max(conf.recommend_top_k, 3), 10)
      this.recommendPref = Math.min(Math.max(conf.recommend_pref, 0), 4)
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
      this.appState.postImageWaterfall = this.isLandscape
        ? conf.post_image_waterfall_landscape : conf.post_image_waterfall_portrait
      this.postImageWaterfallMinCount = conf.post_image_waterfall_min_count
      this.appState.postImageWaterfallMinCount = conf.post_image_waterfall_min_count
      this.appState.hiddenPostDisplay = conf.hidden_post_display
      this.appState.splitModePortrait = conf.split_mode_portrait
      this.appState.splitModeLandscape = conf.split_mode_landscape
      this.appState.followHandDialog = conf.follow_hand_dialog
      this.appState.threadItemGap = conf.thread_item_gap
      this.appState.contentLineSpace = conf.content_line_space
      this.appState.updateCheckInterval = conf.update_check_interval
      AnimationSetUp(conf.ani_speed_ratio)
      PostSignature.init(conf.post_signature,
        this.context.resourceManager.getStringSync($r('app.string.app_name').id),
        conf.post_signature_device_info)
      this.postSignatureDisplayText = PostSignature.displayText()
      if (conf.dark_mode_follow_system) {
        this.context.getApplicationContext()
          .setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET)
      } else {
        this.context.getApplicationContext().setColorMode(conf.light_dark_mode_prefer)
      }
    })
  }

  async exportPersonalDataAction() {
    if (this.personalDataWorking) {
      return
    }
    this.personalDataWorking = true
    try {
      const path = await exportPersonalData(this.context)
      if (path) {
        this.personalDataExportPath = decodeURI(path)
        this.getUIContext().getPromptAction().showToast({
          message: '个人数据已导出',
          duration: 3000
        })
      }
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({
        message: '个人数据导出失败'
      })
    } finally {
      this.personalDataWorking = false
    }
  }

  async importPersonalDataAction() {
    if (this.personalDataWorking) {
      return
    }
    this.personalDataWorking = true
    try {
      const bundle: PersonalDataBundle | undefined = await selectPersonalDataBundle(this.context)
      if (bundle == undefined) {
        return
      }
      const result = await promptAction.showDialog({
        title: '导入个人数据',
        message: `数据导出时间：${formatPersonalDataTime(
          bundle.exportedAt)}\n导入后会覆盖现有的用户账户、历史记录、设置项、草稿和关键词屏蔽。\n\n导入后需要重新进入应用。`,
        buttons: [
          {
            text: '取消',
            color: $r('sys.color.font_secondary')
          },
          {
            text: '确认导入',
            color: $r('sys.color.alert')
          }
        ]
      })
      if (result.index == 1) {
        await importPersonalDataBundle(bundle)
        this.reloadConfigState()
        this.context.eventHub.emit(Event.LightModeThemeSwitched)
        this.getUIContext().getPromptAction().showToast({
          message: '导入成功，即将退出应用，请重新启动它',
          duration: 3000
        })
        await waitFor(1000)
        try {
          await this.context.terminateSelf()
        } catch (e) {
          console.error(`Terminate self failed: ${JSON.stringify(e)}`)
        }
      }
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({
        message: '个人数据导入失败'
      })
    } finally {
      this.personalDataWorking = false
    }
  }

  appStateChanged() {
    this.settingRow = new SettingRow(FontSizeEnum[this.appState.fontSize])
    this.textSecondary = new TextSecondary(this.appState.fontSize)
  }

  refreshRecommendStatus() {
    Recommend.getStatus().then(s => this.recommendStatus = s)
  }

  async selectCustomLoadingIconAction() {
    try {
      const selected = await pickAndSetCustomLoadingIcon(this.context)
      if (selected) {
        this.customLoadingIconEnabled = true
        this.getUIContext().getPromptAction().showToast({
          message: '自定义“加载中”图标已启用'
        })
      }
    } catch (e) {
      this.getUIContext().getPromptAction().showToast({
        message: '设置自定义“加载中”图标失败'
      })
    }
  }

  recommendStatusText(): string {
    if (!this.recommendStatus) {
      return ''
    }
    if (this.recommendStatus.state == RecommendState.active) {
      return ''
    }
    if (this.recommendStatus.state == RecommendState.degraded) {
      return '预测准确率下降，推荐暂时停用，继续观察浏览行为中'
    }
    const percent = Math.floor(this.recommendStatus.progress * 100)
    return `模型正在训练中，进度（${percent}%），需要约 30 分钟的正常浏览数据。训练完成后将出现推荐`
  }

  @LocalBuilder
  TextPrimary(text: string) {
    Text(text).fontColor($r('sys.color.font_primary'))
      .fontWeight(FontWeight.Medium)
      .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
  }

  @LocalBuilder
  TestColumn() {
    Column()
  }

  build() {
    NavDestination() {
      OuterScroller() {
        TitleBar({
          titleContent: '设置',
          useRightMenu: false,
          clickLeftButton: () => {
            this.pathStack.pop()
          }
        }).backgroundColor(this.appTheme.backgroundSecondary)
        Scroll() {
          Column() {
            SettingGroupHeader({
              text: '主题',
              fontSizeIndex: this.appState.fontSize
            })
            Column() {
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('深浅色模式跟随系统切换')
                }.SettingColumn()

                Toggle({ type: ToggleType.Switch, isOn: this.darkModeFollowSys }).onChange(isOn => {
                  PreferenceManager.modify(conf => {
                    this.darkModeFollowSys = isOn
                    conf.dark_mode_follow_system = isOn
                    if (isOn) {
                      this.context.getApplicationContext()
                        .setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET)
                    } else {
                      this.context.getApplicationContext().setColorMode(conf.light_dark_mode_prefer)
                    }
                  })
                })
              }.attributeModifier(this.settingRow)

              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('深色模式')
                }.SettingColumn()

                Toggle({
                  type: ToggleType.Switch,
                  isOn: this.currentColorMode == ConfigurationConstant.ColorMode.COLOR_MODE_DARK
                })
                  .onClick(() => {
                    PreferenceManager.modify(conf => {
                      if (this.currentColorMode == ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
                        conf.light_dark_mode_prefer = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
                      } else {
                        conf.light_dark_mode_prefer = ConfigurationConstant.ColorMode.COLOR_MODE_DARK
                      }
                      this.context.getApplicationContext().setColorMode(conf.light_dark_mode_prefer)
                    })
                  })
              }.attributeModifier(this.settingRow)
              .enabled(!this.darkModeFollowSys)
              .opacity(this.darkModeFollowSys ? 0.6 : 1)
              .animation({ duration: AniSpeed.ms120 })

              SettingDivider()
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('浅色模式下的主题配色')
                }.SettingColumn()
              }.attributeModifier(this.settingRow)

              Row() {
                ThemeSelectPanel()
              }.attributeModifier(this.settingRow)

              SettingDivider()
              if (this.customLoadingIconEnabled) {
                FoldMenu({ title: '自定义“加载中”图标' }) {
                  Column() {
                    Text('支持动态图片，建议使用透明背景的图片')
                      .attributeModifier(this.textSecondary)
                      .width('100%')
                    Row({ space: 8 }) {
                      Blank()
                      Button('还原默认')
                        .buttonStyle(ButtonStyleMode.NORMAL)
                        .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                        .onClick(() => {
                          resetCustomLoadingIcon()
                          this.customLoadingIconEnabled = false
                        })
                      Button('选择另一张')
                        .buttonStyle(ButtonStyleMode.NORMAL)
                        .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                        .onClick(() => this.selectCustomLoadingIconAction())
                    }.attributeModifier(this.settingRow)

                    Row() {
                      Column({ space: SettingColumnSpace }) {
                        this.TextPrimary('静态图标开启自动旋转')
                        Text('来制造加载中效果')
                          .attributeModifier(this.textSecondary)
                      }.SettingColumn()

                      Toggle({ type: ToggleType.Switch, isOn: this.customLoadingIconRotate }).onChange(isOn => {
                        this.customLoadingIconRotate = isOn
                        PreferenceManager.modify(conf => {
                          conf.custom_loading_icon_rotate = isOn
                        })
                        this.context.eventHub.emit(Event.CustomLoadingIconChanged)
                      })
                    }.attributeModifier(this.settingRow)

                    Row() {
                      Column({ space: SettingColumnSpace }) {
                        this.TextPrimary('缩放顶部加载的图标')
                        Text(
                          `调整下拉刷新时顶部显示的加载图标大小。\n当前: ${this.customLoadingIconScaleTop.toFixed(2)}x`)
                          .attributeModifier(this.textSecondary)
                      }.SettingColumn()
                    }.attributeModifier(this.settingRow)

                    SliderReset({
                      value: this.customLoadingIconScaleTop,
                      min: 0.5,
                      max: 2,
                      step: 0.05,
                      resetValue: defaultApplicationConfig.custom_loading_icon_scale_top,
                      onChange: v => {
                        const ratio = Math.round(v * 100) / 100
                        PreferenceManager.modify(conf => {
                          conf.custom_loading_icon_scale_top = ratio
                        })
                        this.customLoadingIconScaleTop = ratio
                        this.context.eventHub.emit(Event.CustomLoadingIconChanged)
                      }
                    })

                    Row() {
                      Column({ space: SettingColumnSpace }) {
                        this.TextPrimary('缩放其余位置的图标')
                        Text(`调整其余位置显示的加载图标大小。\n当前: ${this.customLoadingIconScaleOther.toFixed(2)}x`)
                          .attributeModifier(this.textSecondary)
                      }.SettingColumn()
                    }.attributeModifier(this.settingRow)

                    SliderReset({
                      value: this.customLoadingIconScaleOther,
                      min: 0.5,
                      max: 2,
                      step: 0.05,
                      resetValue: defaultApplicationConfig.custom_loading_icon_scale_other,
                      onChange: v => {
                        const ratio = Math.round(v * 100) / 100
                        PreferenceManager.modify(conf => {
                          conf.custom_loading_icon_scale_other = ratio
                        })
                        this.customLoadingIconScaleOther = ratio
                        this.context.eventHub.emit(Event.CustomLoadingIconChanged)
                      }
                    })
                  }
                }
              } else {
                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('自定义“加载中”图标')
                    Text('支持动态图片，建议使用透明背景的图片')
                      .attributeModifier(this.textSecondary)
                  }.SettingColumn()

                  Button('选择')
                    .buttonStyle(ButtonStyleMode.NORMAL)
                    .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                    .onClick(() => this.selectCustomLoadingIconAction())
                }.attributeModifier(this.settingRow)
              }
            }.attributeModifier(new RoundPanel(this.appTheme.backgroundPrimary))

            SettingGroupHeader({
              text: '浏览体验',
              fontSizeIndex: this.appState.fontSize
            })
            Column() {
              FoldMenu({
                title: '文字颜色',
                subtitle: '系统默认的文字颜色带有一定透明度，可以在此处调整、加深文字颜色，获得更舒服的阅读体验'
              }) {
                TextColorPanel()

                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('深色模式下，调整带颜色帖文的色彩')
                    Text('来获得跟浅色模式下接近的阅读体验，例如白底白字变为黑底黑字。仅对没有设置背景颜色的文字有效')
                      .attributeModifier(this.textSecondary)
                  }.SettingColumn()

                  Toggle({ type: ToggleType.Switch, isOn: this.appState.darkModeContentColorAdjust }).onChange(isOn => {
                    PreferenceManager.modify(conf => {
                      conf.dark_mode_content_color_adjust = isOn
                      this.appState.darkModeContentColorAdjust = isOn
                    })
                  })
                }.attributeModifier(this.settingRow)

                SettingDivider()
              }

              FoldMenu({
                title: '字体大小',
                subtitle: '阅读时的字体尺寸、是否跟随贴文样式进行字体缩放'
              }) {
                Column() {
                  Text(`当前：${this.appState.fontSize}单位`).attributeModifier(this.textSecondary)
                  SliderReset({
                    value: this.appState.fontSize,
                    resetValue: defaultApplicationConfig.font_size,
                    min: 8,
                    max: 24,
                    step: 1,
                    onChange: fontSize => {
                      FontSizeSetup(fontSize)
                      PreferenceManager.modify(conf => {
                        conf.font_size = fontSize
                        this.appState.fontSize = fontSize
                      })
                    }
                  })
                }.alignItems(HorizontalAlign.Start)

                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('当帖文指定了字体大小')
                    ContentFontSizeOverridePref()
                    Text(FontOverrideModeDesc[this.appState.fontSizeOverride]).attributeModifier(this.textSecondary)
                  }.SettingColumn()

                }.attributeModifier(this.settingRow)


                SettingDivider()
              }

              FoldMenu({
                title: '宽屏体验',
                subtitle: '双栏模式、跟手弹窗'
              }) {
                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('使用双栏界面')
                    Row() {
                      Row({ space: SettingColumnSpace }) {
                        this.TextPrimary('竖屏时')
                        Toggle({ type: ToggleType.Switch, isOn: this.appState.splitModePortrait }).onChange(isOn => {
                          PreferenceManager.modify(conf => {
                            conf.split_mode_portrait = isOn
                            this.appState.splitModePortrait = isOn
                            this.appState.splitModeTempOff = false
                          })
                          if (isOn && splitDisplayActive(this.appState.splitModePortrait,
                            this.appState.splitModeLandscape, this.appState.splitModeTempOff)) {
                            openSplitModeShortcut(this.pathStack)
                          }
                        })
                      }.layoutWeight(1)
                      .justifyContent(FlexAlign.Center)

                      Row({ space: SettingColumnSpace }) {
                        this.TextPrimary('横屏时')
                        Toggle({ type: ToggleType.Switch, isOn: this.appState.splitModeLandscape }).onChange(isOn => {
                          PreferenceManager.modify(conf => {
                            conf.split_mode_landscape = isOn
                            this.appState.splitModeLandscape = isOn
                            this.appState.splitModeTempOff = false
                          })
                          if (isOn && splitDisplayActive(this.appState.splitModePortrait,
                            this.appState.splitModeLandscape, this.appState.splitModeTempOff)) {
                            openSplitModeShortcut(this.pathStack)
                          }
                        })
                      }.layoutWeight(1)
                      .justifyContent(FlexAlign.Center)
                    }.width('100%')

                    Text('开启后，窗口宽度足够宽时将使用左右分栏界面，可分别设置竖屏与横屏下的行为。中心分界线可拖动，以调整界面宽度')
                      .attributeModifier(this.textSecondary)
                  }.SettingColumn()
                }.attributeModifier(this.settingRow)

                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('使用跟手弹窗')
                    FollowHandDialogPref()
                    Text(FollowHandDialogDesc[this.appState.followHandDialog]).attributeModifier(this.textSecondary)
                  }.SettingColumn()
                }.attributeModifier(this.settingRow)

                SettingDivider()
              }

              FoldMenu({
                title: '瀑布流看图',
                subtitle: '帖子内的图片以瀑布流样式排列查看'
              }) {
                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('何时使用瀑布流')
                    PostImageWaterfallPref()
                  }.SettingColumn()
                }.attributeModifier(this.settingRow)

                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('使用瀑布流的最小图片数量')
                    Text(`例如为 2 张时，则帖子内的单独一张图片，就会像以前一样占满帖子宽度。设为 1 张，则总是用瀑布流看图。\n当前：${this.postImageWaterfallMinCount} 张`)
                      .attributeModifier(this.textSecondary)
                  }.SettingColumn()
                }.attributeModifier(this.settingRow)

                SliderReset({
                  value: this.postImageWaterfallMinCount,
                  min: 1,
                  max: 6,
                  step: 1,
                  resetValue: defaultApplicationConfig.post_image_waterfall_min_count,
                  onChange: v => {
                    const count = Math.round(v)
                    PreferenceManager.modify(conf => {
                      conf.post_image_waterfall_min_count = count
                    })
                    this.postImageWaterfallMinCount = count
                    this.appState.postImageWaterfallMinCount = count
                  }
                })

                SettingDivider()
              }

              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('帖子可长按复制')
                  Text('调整在帖子正文上长按的行为。关闭后，仍然可通过楼层菜单的“自由复制”功能，进入专用复制页面来选取、复制')
                    .attributeModifier(this.textSecondary)
                }.SettingColumn()

                Toggle({ type: ToggleType.Switch, isOn: this.appState.textCopyable }).onChange(isOn => {
                  PreferenceManager.modify(conf => {
                    conf.post_copyable = isOn
                    this.appState.textCopyable = isOn
                  })
                })
              }.attributeModifier(this.settingRow)

              FoldMenu({
                title: '动画时长调整'
              }) {
                Row() {
                  Column({ space: SettingColumnSpace }) {
                    Text(
                      `调节部分动画的过渡时长，越高倍数则动画越缓慢。设为0倍将同时关闭系统默认提供的页面转场动画。需要重新进入使得配置完全生效\n当前：${this.aniSpeedRatio >
                        0 ? this.aniSpeedRatio.toPrecision(3) + 'x' : '关闭动画'}`)
                      .attributeModifier(this.textSecondary)
                  }.SettingColumn()
                }.attributeModifier(this.settingRow)

                SliderReset({
                  value: this.aniSpeedRatio,
                  min: 0,
                  step: 0.05,
                  max: 3,
                  resetValue: 1,
                  onChange: ratio => {
                    PreferenceManager.modify(conf => {
                      conf.ani_speed_ratio = ratio
                      this.aniSpeedRatio = ratio
                      AnimationSetUp(ratio)
                    })
                  }
                })
              }

              FoldMenu({
                title: '调整间距'
              }) {
                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('主题帖间距')
                    Text(
                      `调整主题帖页、收藏页、历史页，每条主题帖之间的空白大小。\n当前: ${this.appState.threadItemGap}单位`)
                      .attributeModifier(this.textSecondary)
                  }.SettingColumn()
                }.attributeModifier(this.settingRow)

                SliderReset({
                  value: this.appState.threadItemGap,
                  min: 0,
                  max: defaultApplicationConfig.thread_item_gap * 2,
                  resetValue: defaultApplicationConfig.thread_item_gap,
                  onChange: v => {
                    PreferenceManager.modify(conf => {
                      conf.thread_item_gap = v
                      this.appState.threadItemGap = v
                    })
                  }
                })
                Divider()
                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('内容文字间距')
                    Text(`调整主题帖标题、内容的两行之间空白大小。\n当前: ${this.appState.contentLineSpace}单位`)
                      .attributeModifier(this.textSecondary)
                  }.SettingColumn()
                }.attributeModifier(this.settingRow)

                SliderReset({
                  value: this.appState.contentLineSpace,
                  min: 0,
                  max: defaultApplicationConfig.content_line_space * 3,
                  resetValue: defaultApplicationConfig.content_line_space,
                  onChange: v => {
                    PreferenceManager.modify(conf => {
                      conf.content_line_space = v
                      this.appState.contentLineSpace = v
                    })
                  }
                })
                Text(`内容文字间距示例文本：欢迎使用${this.context.resourceManager.getStringSync($r(
                  'app.string.app_name'))} ${BuildProfile.VERSION_NAME}\n调整内容文本间距\n来获得更符合个人习惯的浏览体验`)
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                  .lineSpacing({
                    value: this.appState.contentLineSpace,
                    unit: LengthUnit.VP
                  })
                  .width('100%')
                  .margin({
                    bottom: 12
                  })
              }
            }.attributeModifier(new RoundPanel(this.appTheme.backgroundPrimary))

            SettingGroupHeader({
              text: '论坛相关',
              fontSizeIndex: this.appState.fontSize
            })
            Column() {
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('尝试查看不可见内容')
                  HiddenPostPref()
                  Text(HiddenPostDisplayModeDesc[this.appState.hiddenPostDisplay]).attributeModifier(this.textSecondary)
                }.SettingColumn()

              }.attributeModifier(this.settingRow)

              SettingDivider()
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('显示坛友战斗力')
                }.SettingColumn()

                Toggle({ type: ToggleType.Switch, isOn: this.appState.showCredit }).onChange(isOn => {
                  PreferenceManager.modify(conf => {
                    conf.show_credit = isOn
                    this.appState.showCredit = isOn
                  })
                })
              }.attributeModifier(this.settingRow)

              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('楼层快速导航')
                  Text('浏览回帖时，点击屏幕右侧的楼层号，进行快速跳转').attributeModifier(this.textSecondary)
                }.SettingColumn()

                Toggle({ type: ToggleType.Switch, isOn: this.appState.postAlphabetIndexer }).onChange(isOn => {
                  PreferenceManager.modify(conf => {
                    conf.post_alphabet_indexer = isOn
                    this.appState.postAlphabetIndexer = isOn
                  })
                })
              }.attributeModifier(this.settingRow)

              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('显示论坛置顶帖')
                }.SettingColumn()

                Toggle({ type: ToggleType.Switch, isOn: this.showTopThread }).onChange(isOn => {
                  PreferenceManager.modify(conf => {
                    conf.show_top_thread = isOn
                    this.showTopThread = isOn
                  })
                })
              }.attributeModifier(this.settingRow)

              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('回帖尾巴')
                  Text(this.postSignatureDisplayText)
                    .attributeModifier(this.textSecondary)
                    .wordBreak(WordBreak.BREAK_ALL)
                }.SettingColumn()

                Toggle({ type: ToggleType.Switch, isOn: this.postSignature }).onChange(isOn => {
                  PreferenceManager.modify(conf => {
                    conf.post_signature = isOn
                    this.postSignature = isOn
                    PostSignature.enable = isOn
                  })
                })
              }.attributeModifier(this.settingRow)

              if (this.postSignature) {
                Row() {
                  Column({ space: SettingColumnSpace }) {
                    this.TextPrimary('尾巴机型显示')
                  }.SettingColumn()

                  Toggle({ type: ToggleType.Switch, isOn: this.postSignatureDeviceInfo }).onChange(isOn => {
                    PreferenceManager.modify(conf => {
                      conf.post_signature_device_info = isOn
                      this.postSignatureDeviceInfo = isOn
                      PostSignature.device = isOn
                      this.postSignatureDisplayText = PostSignature.displayText()
                    })
                  })
                }.attributeModifier(this.settingRow).transition(OpacityTransition)
              }
            }.attributeModifier(new RoundPanel(this.appTheme.backgroundPrimary))

            SettingGroupHeader({
              text: '缓存',
              fontSizeIndex: this.appState.fontSize
            })
            Column() {
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('图片缓存已使用')
                  Text(`${(this.imageCacheUsage / (1000 * 1000)).toFixed(2)}MB`).attributeModifier(this.textSecondary)
                }.SettingColumn()

                Button('清空')
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                  .enabled(this.imageCacheUsage > 0)
                  .opacity(this.imageCacheUsage > 0 ? 1 : 0.7)
                  .onClick(() => {
                    clearAvatarCache()
                    clearSmilyImageCache()
                    ImageKnife.getInstance()
                      .removeAllFileCache()
                      .then(() => {
                        this.imageCacheUsage =
                          ImageKnife.getInstance().getFileCache().currentMemory
                        this.getUIContext().getPromptAction().showToast({
                          message: '图片缓存已清空'
                        })
                      })
                  })
              }.attributeModifier(this.settingRow)

              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('允许图片缓存占用的存储空间')
                  ImageCachePref()
                }.SettingColumn()
              }.attributeModifier(this.settingRow)

              SettingDivider()
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('何时加载图片')
                  ImageLoadPref()
                  Text(ImageLoadDesc[this.appState.imageLoadMode]).attributeModifier(this.textSecondary)
                }.SettingColumn()
              }.attributeModifier(this.settingRow)

              SettingDivider()
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('头像缓存有效期')
                  Text('初次加载头像后，在缓存有效期间，不会再次通过网络更新头像').attributeModifier(this.textSecondary)
                  AvatarCachePref()
                }.SettingColumn()
              }.attributeModifier(this.settingRow)

              SettingDivider()
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('网络数据缓存已使用')
                  if (this.apiCacheUsage) {
                    Text(`${this.apiCacheUsage.count}/${CLEAN_UP_CACHE_THRESHOLD}项`)
                      .attributeModifier(this.textSecondary)
                  }
                }.SettingColumn()

                if (this.apiCacheUsage) {
                  Button('清空')
                    .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                    .buttonStyle(ButtonStyleMode.NORMAL)
                    .enabled(this.apiCacheUsage.count > 0)
                    .opacity(this.apiCacheUsage.count > 0 ? 1 : 0.7)
                    .onClick(() => {
                      clearApiCache()
                        .then(async () => {
                          this.apiCacheUsage = await getApiCacheState()
                          this.getUIContext().getPromptAction().showToast({
                            message: '网络数据缓存已清空'
                          })
                        })
                    })
                }
              }.attributeModifier(this.settingRow)
            }.attributeModifier(new RoundPanel(this.appTheme.backgroundPrimary))

            SettingGroupHeader({
              text: '个人数据',
              fontSizeIndex: this.appState.fontSize
            })
            Column() {
              Row() {
                Text('包括账户、应用设置、浏览历史、草稿、关键词黑名单等数据的导入与导出')
                  .attributeModifier(this.textSecondary)
                  .width('100%')
              }.attributeModifier(this.settingRow)

              Row({ space: 12 }) {
                Button('导出')
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                  .enabled(!this.personalDataWorking)
                  .opacity(this.personalDataWorking ? 0.7 : 1)
                  .layoutWeight(1)
                  .onClick(() => this.exportPersonalDataAction())
                Button('导入')
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                  .enabled(!this.personalDataWorking)
                  .opacity(this.personalDataWorking ? 0.7 : 1)
                  .layoutWeight(1)
                  .onClick(() => this.importPersonalDataAction())
              }.attributeModifier(this.settingRow)

              if (this.personalDataExportPath.length > 0) {
                Row() {
                  Text(`已导出到：${this.personalDataExportPath}`)
                    .attributeModifier(this.textSecondary)
                    .width('100%')
                }.attributeModifier(this.settingRow)
              }
            }.attributeModifier(new RoundPanel(this.appTheme.backgroundPrimary))

            SettingGroupHeader({
              text: '日志导出',
              fontSizeIndex: this.appState.fontSize
            })
            Column() {
              Row({ space: 12 }) {
                Select([
                  { value: '仅崩溃' } as SelectOption,
                  { value: '完整日志' } as SelectOption
                ])
                  .value(this.crashLogModeSelected == 0 ? '仅崩溃' : '完整日志')
                  .selected($$this.crashLogModeSelected)
                  .layoutWeight(1)
                Button('复制')
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                  .layoutWeight(1)
                  .onClick(() => {
                    const mode: CrashLogMode =
                      this.crashLogModeSelected == 1 ? CrashLogMode.full : CrashLogMode.crashOnly
                    collectCrashLogs(mode)
                      .then((text): void => CopyText(text, '崩溃日志已复制'))
                      .catch(() => promptAction.showToast({ message: '崩溃日志复制失败' }))
                  })
                Button('保存')
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                  .layoutWeight(1)
                  .onClick(() => {
                    const mode: CrashLogMode =
                      this.crashLogModeSelected == 1 ? CrashLogMode.full : CrashLogMode.crashOnly
                    exportCrashLogs(this.context, mode)
                      .then(path => {
                        if (path) {
                          promptAction.showToast({ message: '崩溃日志已导出' })
                        }
                      })
                      .catch(() => promptAction.showToast({ message: '崩溃日志导出失败' }))
                  })
              }.attributeModifier(this.settingRow)
            }.attributeModifier(new RoundPanel(this.appTheme.backgroundPrimary))

            SettingGroupHeader({
              text: '实验性功能：帖子高亮',
              fontSizeIndex: this.appState.fontSize
            })
            Column() {
              Row() {
                Column({ space: SettingColumnSpace }) {
                  this.TextPrimary('高亮可能感兴趣的帖子')
                  Text('基于轻量的机器学习算法').attributeModifier(this.textSecondary)
                }.SettingColumn()

                Toggle({ type: ToggleType.Switch, isOn: this.appState.recommendEnabled }).onChange(isOn => {
                  PreferenceManager.modify(conf => {
                    conf.recommend_enabled = isOn
                    this.appState.recommendEnabled = isOn
                  })
                  Recommend.refreshConfig()
                  this.refreshRecommendStatus()
                })
              }.attributeModifier(this.settingRow)

              if (this.appState.recommendEnabled) {
                Column({ space: SettingColumnSpace }) {
                  Row() {
                    Text(
                      '帖子列表内，会有一批“你可能感兴趣的帖子”自动升到顶部，方便你快速查看有新回复的专楼、或者发现新鲜的内容。\n\n标注成实验性功能，是因为实际体验下来，各方面都很鸡肋')
                      .attributeModifier(this.textSecondary)
                      .width('100%')
                  }.attributeModifier(this.settingRow).transition(OpacityTransition)

                  if (this.recommendStatusText().length > 0) {
                    Row() {
                      Text(this.recommendStatusText())
                        .attributeModifier(this.textSecondary)
                        .width('100%')
                    }.attributeModifier(this.settingRow).transition(OpacityTransition)
                  }

                  SettingDivider()
                  Row() {
                    Column({ space: SettingColumnSpace }) {
                      this.TextPrimary('最大推荐数量')
                      Text(`当前：${this.recommendTopK} 个`).attributeModifier(this.textSecondary)
                    }.SettingColumn()
                  }.attributeModifier(this.settingRow)

                  SliderReset({
                    value: this.recommendTopK,
                    min: 3,
                    max: 10,
                    step: 1,
                    resetValue: defaultApplicationConfig.recommend_top_k,
                    onChange: v => {
                      PreferenceManager.modify(conf => {
                        conf.recommend_top_k = v
                        this.recommendTopK = v
                      })
                      Recommend.refreshConfig()
                    }
                  })

                  SettingDivider()
                  Row() {
                    Column({ space: SettingColumnSpace }) {
                      this.TextPrimary('推荐偏好')
                      Text('调整被置顶的帖子类型')
                        .attributeModifier(this.textSecondary)
                      Text(`当前：${RecommendPrefDesc[this.recommendPref]}`)
                        .attributeModifier(this.textSecondary)
                    }.SettingColumn()
                  }.attributeModifier(this.settingRow)

                  Row({ space: 8 }) {
                    Text('新帖子').attributeModifier(this.textSecondary)
                    Slider({
                      value: this.recommendPref,
                      min: 0,
                      max: 4,
                      step: 1
                    })
                      .layoutWeight(1)
                      .onChange(v => {
                        PreferenceManager.modify(conf => {
                          conf.recommend_pref = v
                          this.recommendPref = v
                        })
                        Recommend.refreshConfig()
                      })
                    Text('看过的帖子').attributeModifier(this.textSecondary)
                  }.attributeModifier(this.settingRow)
                }.transition(OpacityTransition)
              }
            }.attributeModifier(new RoundPanel(this.appTheme.backgroundPrimary))

          }
          .padding({
            top: 0,
            bottom: 56,
            left: 16,
            right: 16
          })
          .constraintSize({
            minHeight: '100%'
          })
        }.width('100%')
        .scrollBar(BarState.Off)
        .height('100%')
        .nestedScroll({
          scrollForward: NestedScrollMode.PARENT_FIRST,
          scrollBackward: NestedScrollMode.PARENT_FIRST
        })
      }
    }.hideTitleBar(true)
    .backgroundColor(this.appTheme.backgroundSecondary)
    .onReady((context: NavDestinationContext) => {
      this.pathStack = context.pathStack
      this.pageParam = context.pathInfo.param as PreferenceParam
    })
    .onShown(() => {
      this.refreshRecommendStatus()
    })
  }
}

@Builder
function SettingDivider() {
  Divider().margin({ top: 6, bottom: 6 })
}

@Extend(Column)
function SettingColumn() {
  .flexGrow(1)
  .flexShrink(1)
  .alignItems(HorizontalAlign.Start)
}

@Builder
export function RegisterBuilder() {
  PreferencePage()
}

export class SettingRow implements AttributeModifier<CommonAttribute> {
  fontSize: FontSize

  constructor(fontSize: FontSize) {
    this.fontSize = fontSize
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    instance.constraintSize({
      minHeight: this.fontSize.vp48
    })
      .padding({ top: this.fontSize.vp12, bottom: this.fontSize.vp12 })
      .width('100%')
  }
}

export class RoundPanel implements AttributeModifier<CommonAttribute> {
  color?: ResourceColor

  constructor(color?: ResourceColor) {
    this.color = color
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    instance.width('100%')
      .borderRadius(20)
      .backgroundColor(this.color)
      .padding({
        left: 12,
        right: 12,
        top: 6,
        bottom: 6
      })
  }
}

export interface SettingGroupHeaderParam {
  text: string,
  fontSizeIndex: FontSizeIndex
}

@Builder
export function SettingGroupHeader(param: SettingGroupHeaderParam) {
  Column() {
    Text(param.text)
      .fontSize(FontSizeEnum[param.fontSizeIndex].vp14)
      .fontColor($r('sys.color.font_secondary'))
      .width('100%')
      .fontWeight(FontWeight.Medium)
  }.height(56)
  .padding({ right: 12, bottom: 8, left: 12 })
  .justifyContent(FlexAlign.End)
}

export function openPreferences(pathStack: NavPathStack) {
  openOrJumpTo(pathStack, PageNameEnum.Preferences)
}

class TextSecondary implements AttributeModifier<TextAttribute> {
  private fontSize: FontSizeIndex

  constructor(fontSize: FontSizeIndex) {
    this.fontSize = fontSize
  }

  applyNormalAttribute(instance: TextAttribute): void {
    instance.fontColor($r('sys.color.font_secondary'))
      .fontSize(FontSizeEnum[this.fontSize].vp14)
  }
}
