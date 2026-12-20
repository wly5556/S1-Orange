import { minuteClock } from '../../common/MinuteClock'
import { DomainRegex, URL } from '../../api/base'
import request, { RequestError } from '../../api/request'
import {
  Attachment,
  Post,
  PostList,
  PostListV4,
  SpecialPollAllowVote,
  SpecialPollResultVisible
} from '../../api/model/postList'
import wrapper, { wrapperApp } from '../../api/wrapper'
import { OuterScroller } from '../../common/component/OuterScroller'
import { PullToRefreshStage } from '../../common/component/PullToRefresh'
import { TitleBar } from '../../common/component/TitleBar'
import { LoadingIcon } from '../../common/component/LoadingIcon'
import { unescapeAll } from '../../common/XmlParser'
import { ImageContainer } from '../../common/component/ImageContainer'
import { Avatar } from '../../common/component/Avatar'
import { common } from '@kit.AbilityKit'
import { openUserSpace, UserSpaceParam } from './UserSpace'
import { AniSpeed, HeavyClickEffect, SpringCurve } from '../../common/Animation'
import { formatRelativeTime } from '../../common/TimeFormat'
import { setLongScreenshotThreadInfo } from '../../common/LongScreenshotInfo'
import { PageNameEnum } from '../PageNameEnum'
import { AppThemeColor } from '../../common/theme/basic/basic'
import { ImageViewer, ImageViewerParam, requestImageViewerExit } from '../../common/component/ImageViewer'
import { openOrJumpTo, pushPage } from '../SingletonPage'
import { PageLoadingSpot, SwipePageLoadingIcon, SwipePageViewer } from '../../common/component/SwipePageViewer'
import { Event } from '../../common/Events'
import { PageSlider } from '../../common/component/PageSlider'
import {
  FlushThreadViewHistory,
  QuerySingleViewHistory,
  RecordThreadViewHistory
} from '../../common/dataStore/HistoryData'
import { ArrayDataSource, ReloadController } from '../../common/BasicDataSource'
import { CacheWaitHint as CacheHintTimer, PageLoadGuard } from '../../common/PageLoad'
import { generateS1WebPostLink, openInBrowser, openS1LinkLike } from '../../common/WantUitl'
import { PreferenceState } from '../NavProvider/NavigationPage'
import Account from '../../api/model/account'
import { CopyHyperLink, ShareText } from '../../common/ShareKit'
import { ErrorTips } from '../../common/component/ErrorTips'
import { PostRating, requestRating, ThreadRatingInfo } from '../../common/component/PostRating'
import { openPostRatingDetail, PostRatingDetailParam } from './PostRatingDetail'
import { PollInfoVM, PollOptionVM, PollPanel } from '../../common/component/PollPanel'
import { getPollInfo, getPollList } from './PollDetail'
import { resolveS1WebLink } from '../../common/component/GotoThreadDialog'
import {
  openWriteReply,
  TOOL_BAR_HEIGHT,
  WriteReplyMode,
  WriteReplyPageTitle,
  WriteReplyParam,
  WriteReplyPopData
} from './WriteReply'
import {
  groupPostNodes,
  LONG_POST_TEXT_LENGTH,
  splitPostText,
  parseXML,
  PostContentParser,
  PostRenderItem,
  ThreadPostUINodeRender,
  UIRootNode
} from '../../common/component/ThreadPostContent'
import { BLOCK_USER_LIST_STATE, BlockUser, UnblockUser } from '../../common/dataStore/BlockUser'
import { ThreadDataApp } from '../../api/model/app/thread'
import { FontSizeEnum } from '../../common/fontSize/FontSizeEnum'
import { HiddenPostDisplay, PostColorMode, WaterfallColumnCount } from '../../config/v1/default'
import { contentTextColor } from '../../common/component/preference/TextColorPref'
import { PreferenceManager } from '../../config/UserConfig'
import { LengthUnit, promptAction } from '@kit.ArkUI'
import { PropKey, SafeArea } from '../../common/Constants'
import { openReportPost } from './ReportPost'
import { AskAiDialog, AskAiDialogContent } from '../../common/component/AskAiDialog'
import { plainTextSerializer, tryParseMarkdown } from '../../common/ThreadPostContentSerializer'
import { openPageSearch, PageSearchParam, PostSearchItem } from './ThreadPostSearch'
import { UserTagDialog, UserTagDialogContent } from '../../common/component/UserTagDialog'
import { getUserTagsCopy } from '../../common/dataStore/UserTag'
import { LongScreenshotPageParam, openLongScreenshot } from './LongScreenshot'
import { deviceInfo } from '@kit.BasicServicesKit';
import { ThreadPostAttachmentItem } from '../../common/component/ThreadPostAttachmentItem'
import { UserCreditText } from '../../common/component/UserCredit'
import { openFreeCopy } from './FreeCopy'
import { Recommend } from '../../common/recommend/RecommendManager'
import { ObsoleteDomain } from '../../api/ObsoleteDomain'
import { isS1RedirectPostLink, openThreadRedirect, ThreadRedirectParam } from './ThreadRedirect'
import { reportPostLocation } from '../../common/dataStore/PostLocationData'
import { followHandDialogActive } from '../../common/FollowHandDialogHelper'

export interface PostViewModel {
  parts?: ArrayDataSource<UIRootNode[]>
  node: UIRootNode[]
  uid: string,
  username: string,
  pid: string,
  timestamp: Date,
  userCredit: number
}

export interface LongScreenshotPostViewModel extends PostViewModel {
  attachments?: Record<string, Attachment>
}

export interface LongScreenshotPost {
  post: LongScreenshotPostViewModel
  floorNumber: string
  ratingInfo?: ThreadRatingInfo
}

export interface LongScreenshotPollForShot {
  pollList: PollOptionVM[]
  pollInfo: PollInfoVM
}

// 打开帖子内容的动机。仅用于"帖子列表打开帖子内容"这类入口的页面栈去重，
// 带楼层目标的跳转（引用链接、跨帖链接、@某人、提醒跳楼等）不传动机，永远新开页
export enum ThreadOpenMotive {
  Content = 'content',
  LastPage = 'lastPage'
}

export interface ThreadPostParam {
  tid: string // 仅tid是打开本页面的必须参数
  fid?: string
  typeid?: string
  jumpToPage?: number
  authorid?: string
  subject?: string // 若传入，则将用作初始值，直到从api获取到真实值
  replies?: string // 含主楼，初始值仅用于导航
  historyUid?: string
  resumeIndex?: number
  resumePart?: number
  previousReply?: number
  resumeOffset?: number
  resumeOuterOffset?: number
  jumpToPid?: string
  jumpToPidWithHighlight?: boolean
  openMotive?: ThreadOpenMotive
  pageInstanceId?: number
}

interface LongScreenshotOptionButtonParam {
  label: string
  checkboxName: string
  selected: boolean
  onToggle: (checked: boolean) => void
}

const PostContentVerticalPadding = 12
const PostContentHorizontalPadding = 16
export const POST_PER_PAGE = 40

let threadPostPageInstanceSeq = 0

function genThreadPostViewKey(pageParam: ThreadPostParam) {
  return `${pageParam.tid},${pageParam.openMotive}`
}

function openImgViewerEventName(pageParam: ThreadPostParam) {
  return Event.OpenImageViewer + String(pageParam.pageInstanceId)
}

function attachmentImageUrl(attach: Attachment): string {
  return attach.url && attach.url.length > 0 ? attach.url + attach.attachment
    : URL.WEB_BASE + URL.ATTACHMENT_DOWNLOAD + attach.aidencode
}

@Component
export struct ThreadPostList {
  context = getContext(this) as common.UIAbilityContext
  @Consume(PropKey.pathStack) pathStack: NavPathStack
  @Consume appTheme: AppThemeColor
  @Consume appState: PreferenceState
  @Provide @Watch('onPageParamUpdate') pageParam: ThreadPostParam = {
    tid: ''
  }
  @State imgViewer: ImageViewerParam = { urls: [], startAt: 0 }
  @State imgViewerShow: boolean = false
  @Provide('visiblePage') currentPage: number = 1
  @Provide totalRequest: number = 0
  @Provide threadShown: boolean = false
  @Provide @Watch('updateEntryUnread') appTotal: number = 0
  @Provide totalPage: number = 1
  @Provide @Watch('emptyPagesChanged') emptyPages: Set<number> = new Set
  @State jumpToPage: number = -1
  jumpToPageDone: boolean = false
  @Provide @Watch('onJumpToPostConsumed') jumpToPost?: string = undefined
  @Provide allowPullDownRefresh: boolean = true
  @Provide allowPullUpRefresh: boolean = false
  @Provide pageScrollOffset: Map<number, number> = new Map
  @Provide searchItemsByPage: Map<number, PostSearchItem[]> = new Map
  @Provide outerOffset: number = 0
  outerScroller: Scroller = new Scroller()
  @State replyButtonExpand: boolean = false
  @Provide longScreenshotMode: boolean = false
  @Provide @Watch('selectedPostsChanged') selectedPostsForShot: Map<string, LongScreenshotPost> = new Map
  @Provide @Watch('consumePostForShot') mainPostForShot?: LongScreenshotPost = undefined
  @Provide pollForShot?: LongScreenshotPollForShot = undefined
  mainPostReturnPage: number = -1
  @State selectedCount: number = 0
  @State expandRatingForLongScreenshot: boolean = false
  @Provide contentVisible: boolean = true
  @StorageProp(SafeArea.bottom) bottomRectHeight: number = 0
  reloadCtrl: ReloadController = new ReloadController()
  lastReadFloorOnEntry: number = 0
  @State entryUnreadFloors: number = 0
  @State summarizeDialogFloorNumber: string = ''
  @State summarizeDialogUnreadCount: number = 0
  summarizeDialogController: CustomDialogController = new CustomDialogController({
    builder: AskAiDialog({
      postTid: this.pageParam.tid,
      postSubject: this.pageParam.subject || '',
      postFloorNumber: this.summarizeDialogFloorNumber,
      summarizeUnreadCount: this.summarizeDialogUnreadCount,
      appTheme: this.appTheme,
      fontSize: this.appState.fontSize
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center
  })

  // 跳转已定位的收尾：目标楼层若为本页最后一层，把外层滚动器一并拉到底
  onJumpToPostConsumed() {
    const target = this.pageParam.jumpToPid ?? ''
    if (this.jumpToPost != '' || target.length == 0 || target == '0') {
      return
    }
    if (this.pageParam.resumeIndex !== undefined) {
      const offset = this.pageParam.resumeOuterOffset ?? 0
      if (offset > 0 && this.currentPage == this.pageParam.jumpToPage) {
        // 非边缘的程序化滚动可能不触发外层滚动结束事件。
        this.outerOffset = offset
        this.outerScroller.scrollTo({ xOffset: 0, yOffset: offset })
      }
      return
    }
    this.searchItemsByPage.forEach((items: PostSearchItem[]) => {
      if (items.length > 0 && items[items.length - 1].pid == target) {
        setTimeout(() => {
          this.outerScroller.scrollEdge(Edge.Bottom)
        }, 100)  // 等待图片和评分的layout完成
      }
    })
  }

  onPageParamUpdate() {
    if (this.pageParam.replies == undefined) {
      return // 页面参数只有tid时的初始化情形，等待子页面回传正确的回帖数量
    }
    // 此时认为真正打开了帖子
    this.recomputeTotalPage()
    if (this.pageParam.jumpToPage && !this.jumpToPageDone) {
      let jumpToPage = this.pageParam.jumpToPage!
      if (jumpToPage < 0) {
        jumpToPage = this.totalPage + 1 + jumpToPage
      }
      // 历史页码可能因回帖数变化而超出总页数，落到最后一页而不是退回第一页
      this.jumpToPage = Math.max(1, Math.min(this.totalPage, jumpToPage))
      this.jumpToPageDone = true
    }
    this.updateEntryUnread()
  }

  recomputeTotalPage() {
    const replies = parseInt(this.pageParam?.replies || '0')
    let lastPage = replies > 1 ? Math.ceil(replies / POST_PER_PAGE) : 1
    this.emptyPages.forEach((page: number) => {
      if (page > 1 && page - 1 < lastPage) {
        lastPage = page - 1
      }
    })
    this.totalPage = lastPage
  }

  emptyPagesChanged() {
    this.recomputeTotalPage()
    if (this.currentPage > this.totalPage) {
      this.jumpToPage = this.totalPage
    }
  }

  updateEntryUnread(): void {
    let unread = 0
    if (this.lastReadFloorOnEntry > 0) {
      const latest = this.appTotal
      unread = latest > this.lastReadFloorOnEntry ? latest - this.lastReadFloorOnEntry : 0
    }
    if (this.entryUnreadFloors != unread) {
      this.entryUnreadFloors = unread
    }
  }

  getUrlForPage() {
    return `${URL.WEB_BASE}thread-${this.pageParam.tid}-${this.currentPage}-1.html`
  }

  selectedPostsChanged() {
    this.selectedCount = this.selectedPostsForShot.size
  }

  exitLongScreenshotMode() {
    this.longScreenshotMode = false
    this.selectedPostsForShot = new Map
  }

  consumePostForShot() {
    if (!this.longScreenshotMode || this.mainPostReturnPage < 0) {
      return
    }
    if (this.mainPostForShot === undefined) {
      return
    }
    if (this.isMainPostSelected()) {
      return
    }
    const pageToReturn = this.mainPostReturnPage
    const newMap = new Map(this.selectedPostsForShot)
    newMap.set(this.mainPostKey(), this.mainPostForShot)
    this.selectedPostsForShot = newMap
    this.mainPostReturnPage = -1
    this.jumpToPage = pageToReturn
  }

  private mainPostKey(): string {
    return '1-0'
  }

  private isMainPostSelected(): boolean {
    return this.selectedPostsForShot.has(this.mainPostKey())
  }

  async generateLongScreenshot() {
    if (this.selectedPostsForShot.size == 0) {
      return
    }
    const posts = Array.from(this.selectedPostsForShot.values())
    const ratingInfoMap = new Map<string, ThreadRatingInfo>()
    posts.forEach(p => {
      if (p.ratingInfo) {
        ratingInfoMap.set(p.post.pid, p.ratingInfo)
      }
    })
    const param: LongScreenshotPageParam = {
      subject: this.pageParam.subject || '',
      tid: this.pageParam.tid,
      fid: this.pageParam.fid,
      typeid: this.pageParam.typeid,
      posts,
      ratingInfoMap,
      expandRating: this.expandRatingForLongScreenshot
    }
    if (this.pollForShot !== undefined) {
      param.poll = this.pollForShot
    }
    openLongScreenshot(this.pathStack, param)
    this.exitLongScreenshotMode()
  }

  @Builder
  longScreenshotOptionButton(param: LongScreenshotOptionButtonParam) {
    Row({ space: 8 }) {
      Text(param.label)
        .fontSize(FontSizeEnum[this.appState.fontSize].vp14)
        .fontWeight(FontWeight.Medium)
      Checkbox({ name: param.checkboxName })
        .select(param.selected)
        .selectedColor(this.appTheme.fontEmphasize)
        .width(20)
        .height(20)
        .borderRadius(10)
        .hitTestBehavior(HitTestMode.None)
    }
    .height(40)
    .padding({ left: 14, right: 10 })
    .borderRadius(20)
    .backgroundColor(this.appTheme.backgroundTertiary)
    .opacity(param.selected ? 1 : 0.8)
    .clickEffect(HeavyClickEffect)
    .shadow(ShadowStyle.OUTER_DEFAULT_SM)
    .onClick(() => {
      param.onToggle(!param.selected)
    })
  }

  @Builder
  threadPostPageBuilder(page: number, index: number, loadingIcon: SwipePageLoadingIcon, scroller?: Scroller) {
    SinglePostPage({
      pageToLoad: page,
      loadingIcon,
      scroller: scroller as ListScroller
    })
  }

  build() {
    NavDestination() {
      Stack() {
        OuterScroller({
          scroller: this.outerScroller,
          onEnterAndLeaveTop: atTop => this.allowPullDownRefresh = atTop,
          onEnterAndLeaveBottom: atBottom => {
            this.allowPullUpRefresh = atBottom
            this.outerOffset = Math.max(0, this.outerScroller.currentOffset().yOffset)
          }
        }) {
          TitleBar({
            titleContent: `${this.pageParam.subject || ""}`,
            titleCopyable: true,
            clickLeftButton: () => {
              if (this.longScreenshotMode) {
                this.exitLongScreenshotMode()
              } else {
                this.pathStack.pop()
              }
            },
            useRightMenu: !this.longScreenshotMode,
            menu: [{
              value: '刷新',
              action: () => {
                this.reloadCtrl.reload()
              }
            }, {
              value: '收藏',
              action: () => {
                new request<wrapper<Account>>(URL.FAV_ADD)
                  .formHash()
                  .post({
                    'id': this.pageParam.tid
                  }).then(v => {
                  if (v.Message.messageval.includes('success')) {
                    this.getUIContext().getPromptAction().showToast({
                      message: '收藏成功'
                    })
                  } else if (v.Message.messageval.includes('repeat')) {
                    this.getUIContext().getPromptAction().showToast({
                      message: '已收藏过本贴，收藏操作重复'
                    })
                  }
                }).catch((e: RequestError) => {
                  this.getUIContext().getPromptAction().showToast({
                    message: '收藏出错',
                  })
                })
              }
            }, {
              value: '分享链接',
              action: () => {
                ShareText(this.pageParam.subject + ' ' + generateS1WebPostLink(this.pageParam.tid, this.currentPage),
                  this.context)
              }
            }, {
              value: '长截图',
              action: () => {
                this.longScreenshotMode = true
              }
            }, {
              value: '复制链接',
              action: () => {
                CopyHyperLink(generateS1WebPostLink(this.pageParam.tid, this.currentPage), this.pageParam.subject)
              }
            }, {
              value: '从浏览器打开',
              action: () => {
                openInBrowser(this.context, this.getUrlForPage())
              }
            }, {
              value: '搜索本页',
              action: () => {
                const items = this.searchItemsByPage.get(this.currentPage)
                if (!items || items.length == 0) {
                  this.getUIContext().getPromptAction().showToast({
                    message: '本页内容尚未加载完成'
                  })
                  return
                }
                const param: PageSearchParam = {
                  tid: this.pageParam.tid,
                  fid: this.pageParam.fid,
                  subject: this.pageParam.subject,
                  replies: this.pageParam.replies,
                  page: this.currentPage,
                  posts: items
                }
                openPageSearch(this.pathStack, param)
              }
            }, ...(this.entryUnreadFloors > 5 ? [{
              value: `总结未读(${this.entryUnreadFloors})`,
              action: () => {
                const latestFloor = parseInt(this.pageParam.replies ?? '0')
                if (latestFloor <= 0) {
                  this.getUIContext().getPromptAction().showToast({
                    message: '帖子尚未加载完成'
                  })
                  return
                }
                this.summarizeDialogFloorNumber = String(latestFloor)
                this.summarizeDialogUnreadCount = this.entryUnreadFloors
                this.summarizeDialogController.open()
              }
            }] as MenuElement[] : [] as MenuElement[])]
          }) {
            PageSlider({
              pageIndex: this.currentPage,
              totalPage: this.totalPage,
              doJump: page => {
                this.jumpToPage = page
              }
            })
          }

          if (this.pageParam && this.pageParam.tid) {
            SwipePageViewer({
              enablePullToRefresh: this.allowPullDownRefresh,
              currentPage: this.currentPage,
              contentBuilder: this.threadPostPageBuilder,
              jumpToPage: this.jumpToPage,
              reloadCtrl: this.reloadCtrl,
              useList: true,
              trackSettledPage: true,
              maxPage: this.totalPage
            }).backgroundColor(this.appTheme.backgroundTertiary)
          }
        }

        if (this.longScreenshotMode) {
          Column({ space: 8 }) {
            Row() {
              this.longScreenshotOptionButton({
                label: '展开评分',
                checkboxName: 'longScreenshotExpandRating',
                selected: this.expandRatingForLongScreenshot,
                onToggle: (checked: boolean) => {
                  this.expandRatingForLongScreenshot = checked
                  PreferenceManager.modify(conf => {
                    conf.long_screenshot_expand_rating = checked
                  })
                }
              })

              Blank()

              this.longScreenshotOptionButton({
                label: '主楼',
                checkboxName: 'longScreenshotMainPost',
                selected: this.isMainPostSelected(),
                onToggle: (checked: boolean) => {
                  const newMap = new Map(this.selectedPostsForShot)
                  if (checked) {
                    if (this.mainPostForShot !== undefined) {
                      newMap.set(this.mainPostKey(), this.mainPostForShot)
                    } else {
                      promptAction.showToast({
                        message: '正在选中主楼，请等待自动返回'
                      })
                      this.mainPostReturnPage = this.currentPage
                      this.jumpToPage = 1
                    }
                  } else {
                    newMap.delete(this.mainPostKey())
                  }
                  this.selectedPostsForShot = newMap
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              Text(`已选 ${this.selectedCount} 楼`)
                .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                .fontColor(Color.White)
                .fontWeight(FontWeight.Medium)
              Image($r('app.media.share')).width(24).height(24)
                .fillColor(Color.White)
            }
            .height(56)
            .padding({ left: 20, right: 20 })
            .borderRadius(28)
            .backgroundColor(this.appTheme.fontEmphasize)
            .clickEffect(HeavyClickEffect)
            .shadow(ShadowStyle.OUTER_DEFAULT_MD)
            .enabled(this.selectedCount > 0)
            .opacity(this.selectedCount > 0 ? 1 : 0.5)
            .onClick(() => this.generateLongScreenshot())
          }
          .width('100%')
          .padding({ left: 30, right: 30 })
          .alignItems(HorizontalAlign.End)
          .position({ bottom: 40 })
        } else if (this.allowPullDownRefresh || this.replyButtonExpand) {
          Stack() {
            Image($r('app.media.ellipsis_message_fill')).width(30).height(30)
              .fillColor(Color.White)
            if (this.replyButtonExpand) {
              Row() {
                TitleBar({
                  titleContent: WriteReplyPageTitle[WriteReplyMode.NEW_POST],
                  useRightMenu: false,
                })
              }.width('100%')
              .position({ top: 0 })
              .clip(true)
            }
            Row() {

            }.width('100%')
            .height(this.replyButtonExpand ? TOOL_BAR_HEIGHT + px2vp(this.bottomRectHeight) : 0)
            .position({ bottom: 0 })
            .backgroundColor(this.appTheme.backgroundTertiary)
          }
          .clip(true)
          .width(this.replyButtonExpand ? '100%' : 60)
          .height(this.replyButtonExpand ? '100%' : 60)
          .borderRadius(this.replyButtonExpand ? 0 : 30)
          .backgroundColor(this.replyButtonExpand ? this.appTheme.backgroundSecondary : this.appTheme.fontEmphasize)
          .position(this.replyButtonExpand ? { bottom: 0 } : { bottom: 40, right: 30 })
          .clickEffect(HeavyClickEffect)
          .shadow(ShadowStyle.OUTER_DEFAULT_MD)
          .transition(TransitionEffect.scale({
            x: 0, y: 0
          }).combine(TransitionEffect.OPACITY).animation(SpringCurve))
          .onClick(() => {
            animateTo({
              duration: AniSpeed.ms300,
              curve: Curve.Friction,
              onFinish: () => {
                if (this.replyButtonExpand) {
                  const param: WriteReplyParam = {
                    defaultTransition: false,
                    tid: this.pageParam.tid,
                    mode: WriteReplyMode.NEW_POST,
                    subjectToReply: this.pageParam.subject
                  }
                  openWriteReply(this.pathStack, param, (data): void => this.onBackFromReply(data))
                }
              }
            }, () => {
              this.replyButtonExpand = true
            })
          })
        }
      }
    }
    .hideTitleBar(true)
    .backgroundColor(this.appTheme.backgroundTertiary)
    .onReady(async (context: NavDestinationContext) => {
      this.pathStack = context.pathStack
      await PreferenceManager.readonly(conf => {
        this.expandRatingForLongScreenshot = conf.long_screenshot_expand_rating
      })
      const param = context.pathInfo.param as ThreadPostParam
      const pageParam: ThreadPostParam = {
        tid: param.tid, fid: param.fid, typeid: param.typeid, subject: param.subject,
        jumpToPage: param.jumpToPage, jumpToPid: param.jumpToPid, replies: param.replies,
        jumpToPidWithHighlight: param.jumpToPidWithHighlight, authorid: param.authorid, openMotive: param.openMotive
      }
      pageParam.historyUid = AppStorage.get<string>(PropKey.userId) ?? ''
      pageParam.pageInstanceId = ++threadPostPageInstanceSeq
      this.lastReadFloorOnEntry = 0
      if (pageParam.authorid === undefined) {
        const history = await QuerySingleViewHistory(pageParam.tid)
        if (history) {
          pageParam.previousReply = history.reply
          this.lastReadFloorOnEntry = history.reply
          if (pageParam.jumpToPage == undefined && pageParam.jumpToPid == undefined) {
            const historyPage = history.page > 0 ? history.page : 1
            pageParam.jumpToPage = historyPage
            pageParam.jumpToPid = String(history.pid)
            pageParam.resumeIndex = history.item_index ?? 0
            pageParam.resumePart = history.part_index ?? -1
            pageParam.resumeOffset = history.item_offset ?? 0
            pageParam.resumeOuterOffset = history.outer_offset ?? 0
            pageParam.replies = estimatedRepliesForPage(historyPage, pageParam.replies ?? String(history.reply))
          }
        }
      }
      this.pageParam = pageParam
      this.updateEntryUnread()
      Recommend.onThreadPostShown(this.pageParam.tid)
      if (this.pageParam.jumpToPid && this.pageParam.jumpToPid != '0') {
        this.jumpToPost = this.pageParam.jumpToPid
        this.contentVisible = false
        setTimeout(() => {
          this.contentVisible = true
        }, 1000) // 跳转完成前先隐藏帖文内容，减少闪烁
      }
      this.context.eventHub.on(openImgViewerEventName(this.pageParam),
        (imgUrl: string[], index: number) => {
          this.imgViewer = {
            urls: imgUrl,
            startAt: index
          }
          this.getUIContext().animateTo(SpringCurve, () => {
            this.imgViewerShow = true
          })
        },)
    })
    .onShown(() => {
      this.threadShown = true
      Recommend.onThreadPostShown(this.pageParam.tid)
      if (this.replyButtonExpand) {
        this.getUIContext().animateTo(SpringCurve, () => {
          this.replyButtonExpand = false
        })
      }
    })
    .onWillHide(() => {
      Recommend.onThreadPostHidden(this.pageParam.tid)
      this.threadShown = false
      FlushThreadViewHistory()
    })
    .onBackPressed(() => {
      if (this.longScreenshotMode) {
        this.exitLongScreenshotMode()
        return true
      }
      if (this.replyButtonExpand) {
        this.getUIContext().animateTo(SpringCurve, () => {
          this.replyButtonExpand = false
        })
        return true
      }
      return false
    })
    .onWillDisappear(() => {
      Recommend.onThreadPostHidden(this.pageParam.tid)
      this.threadShown = false
      FlushThreadViewHistory()
      this.context.eventHub.off(openImgViewerEventName(this.pageParam))
    })
    .bindContentCover($$this.imgViewerShow, this.ImageViewerBuilder, {
      modalTransition: ModalTransition.NONE,
      transition: TransitionEffect.IDENTITY,
      onWillDismiss: (() => {
        if (!requestImageViewerExit()) {
          this.getUIContext().animateTo({ duration: AniSpeed.ms300 }, () => {
            this.imgViewerShow = false
          })
        }
      }),
    })
  }

  onBackFromReply(data: PopInfo): void {
    if ((data.result as WriteReplyPopData)?.replied) {
      this.reloadCtrl.reload()
    }
  }

  @Builder
  ImageViewerBuilder() {
    Stack() {
      ImageViewer({
        param: this.imgViewer,
        showUp: this.imgViewerShow
      })
    }
  }
}

const BOTTOM_LOADING_AREA = 80
const LONG_SCREENSHOT_PICKER_BOTTOM_SPACER = 148
const PULL_UP_LOADING_INTERVAL = 500 // ms

interface floorParam {
  menu: MenuElement[]
  floorNumber: string
  pid: string
}

const PinnedPostFloorIndex = -1

@Component
struct SinglePostPage {
  @Consume totalPage: number
  @Consume('visiblePage') @Watch('visibilityChanged') visiblePage: number
  @Consume @Watch('visibilityChanged') threadShown: boolean
  @StorageProp(PropKey.appForeground) @Watch('visibilityChanged') foreground: boolean = true
  @Consume totalRequest: number
  @Consume @Watch('scheduleSample') outerOffset: number
  @Consume appTotal: number
  @State threadNotExist: boolean = false
  @Consume @Watch('requestPostData') dataControlCounter: number
  context = getContext(this) as common.UIAbilityContext
  @Consume @Watch('scheduleSample') pageParam: ThreadPostParam
  @StorageProp(SafeArea.bottom) @Watch('bottomRectHeightChanged') bottomRectHeight: number = 0
  @StorageProp(BLOCK_USER_LIST_STATE) blockList: Set<string> = new Set
  pageToLoad: number = 1
  transitionInstanceId: number = ++threadPostPageInstanceSeq
  imgUrl: string[] = []
  @State inlineAttachmentAid: Set<string> = new Set // 已插入正文的图片附件，帖尾不再重复渲染

  openImageViewer(imgUrl: string[], index: number) {
    this.context.eventHub.emit(openImgViewerEventName(this.pageParam), imgUrl, index)
  }

  openAttachmentImageViewer(pid: string, url: string) {
    const tailUrls = Object.values(this.postAttachment.get(pid) || {})
      .filter(a => a.isimage !== '0' && !this.consumedAttachmentAid.has(a.aid) &&
        !this.inlineAttachmentAid.has(a.aid))
      .map(a => attachmentImageUrl(a))
    const urls = this.imgUrl.concat(tailUrls)
    this.openImageViewer(urls, Math.max(0, urls.indexOf(url)))
  }

  loadingIcon?: SwipePageLoadingIcon
  @Consume emptyPages: Set<number>
  @State threadAuthorUid: string = ''
  @StorageProp(PropKey.userId) currentUserUid?: string = undefined
  @Consume appTheme: AppThemeColor
  @Consume appState: PreferenceState
  @Consume jumpToPost: string
  @Consume allowPullUpRefresh: boolean
  @Consume allowPullDownRefresh: boolean
  @Consume pageScrollOffset: Map<number, number>
  @Consume searchItemsByPage: Map<number, PostSearchItem[]>
  @Consume @Watch('scheduleSample') longScreenshotMode: boolean
  @Consume selectedPostsForShot: Map<string, LongScreenshotPost>
  @Consume mainPostForShot?: LongScreenshotPost
  @Consume pollForShot?: LongScreenshotPollForShot
  @State isLoading: boolean = true
  postDataSource: ArrayDataSource<PostViewModel> = new ArrayDataSource()
  postStringify: Map<string, string> = new Map
  @State postHidden: Map<string, UIRootNode[]> = new Map
  @State postHiddenExpand: Set<string> = new Set
  @State mdRenderShow: Map<string, boolean> = new Map
  mdRendered: Map<string, UIRootNode[]> = new Map
  @Consume(PropKey.pathStack) pathStack: NavPathStack
  scroller: ListScroller = new ListScroller()
  @Consume refreshStage: PullToRefreshStage
  @State postFloorNumber: Map<number, string> = new Map
  private appPositions: number[] = []
  floorNumberByPid: Map<string, string> = new Map // pid -> 楼层号，用于跨接口按 pid 对齐楼层号
  @State indexerFloorNum: string[] = []
  @State selectedFloorIndex: number = 0
  private postHeights: Map<string, number> = new Map()
  pidMap: string[] = [] // 列表组件索引 -> pid，用于记录浏览历史
  indexerFloorCompIndex: number[] = [] // indexer的索引 -> 列表组件索引， 用于快速跳转
  @State indexerFontSize: number = 10
  @State nowDate: Date = new Date()
  @State showBottomLoading: number = 0
  @State showCacheWaitHint: boolean = false
  @State bottomSafeHeight: number = 0
  cacheHintTimer: CacheHintTimer = new CacheHintTimer(
    (waiting: boolean): void => {
      this.showCacheWaitHint = waiting
      this.updateBottomSafeHeight(true)
    })
  @State pollList: PollOptionVM[] = []
  @State pollInfo: PollInfoVM = {
    expirations: 0,
    maxchoices: 1,
    voterscount: '',
    visiblepoll: SpecialPollResultVisible.VISIBLE,
    allowvote: SpecialPollAllowVote.ALLOW
  }
  @State ratingPids: Set<string> = new Set
  @State postAttachment: Map<string, Record<string, Attachment>> = new Map
  consumedAttachmentAid: Set<string> = new Set
  @Consume @Watch('scheduleSample') contentVisible: boolean
  @State pinnedPost: PostViewModel | undefined = undefined
  pullUpStartOffset: number = 0
  pullUpLoadingTs: number = 0
  @State tagDialogPost: PostViewModel | undefined = undefined
  @State userTagPopupUid: string = ''
  @State tagMap: Map<string, string[]> = new Map
  userTagDialogController: CustomDialogController = new CustomDialogController({
    builder: UserTagDialog({
      uid: this.tagDialogPost ? this.tagDialogPost.uid : '',
      username: this.tagDialogPost ? this.tagDialogPost.username : '',
      userCredit: this.tagDialogPost ? this.tagDialogPost.userCredit : 0,
      appTheme: this.appTheme,
      fontSize: this.appState.fontSize,
      onTagChanged: (uid: string) => {
        this.tagMap.set(uid, getUserTagsCopy(uid))
      }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center
  })
  @State askAiDialogPost: PostViewModel | undefined = undefined
  @State askAiDialogFloorNumber: string = ''
  @State askAiPopupPid: string = ''
  askAiDialogController: CustomDialogController = new CustomDialogController({
    builder: AskAiDialog({
      postNodes: this.askAiDialogPost ? this.askAiDialogPost.node : [],
      postAuthor: this.askAiDialogPost ? this.askAiDialogPost.username : '',
      postDateline: this.askAiDialogPost ? Math.floor(this.askAiDialogPost.timestamp.getTime() / 1000) : 0,
      postTid: this.pageParam.tid,
      postPid: this.askAiDialogPost ? this.askAiDialogPost.pid : '',
      postSubject: this.pageParam.subject || '',
      postFloorNumber: this.askAiDialogFloorNumber,
      appTheme: this.appTheme,
      fontSize: this.appState.fontSize
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center
  })

  @Builder
  userTagPopupContent() {
    Column() {
      UserTagDialogContent({
        uid: this.tagDialogPost ? this.tagDialogPost.uid : '',
        username: this.tagDialogPost ? this.tagDialogPost.username : '',
        userCredit: this.tagDialogPost ? this.tagDialogPost.userCredit : 0,
        appTheme: this.appTheme,
        fontSize: this.appState.fontSize,
        onTagChanged: (uid: string) => {
          this.tagMap.set(uid, getUserTagsCopy(uid))
        },
        close: () => {
          this.userTagPopupUid = ''
        }
      })
    }.width(320)
  }

  @Builder
  askAiPopupContent() {
    Column() {
      AskAiDialogContent({
        postNodes: this.askAiDialogPost ? this.askAiDialogPost.node : [],
        postAuthor: this.askAiDialogPost ? this.askAiDialogPost.username : '',
        postDateline: this.askAiDialogPost ? Math.floor(this.askAiDialogPost.timestamp.getTime() / 1000) : 0,
        postTid: this.pageParam.tid,
        postPid: this.askAiDialogPost ? this.askAiDialogPost.pid : '',
        postSubject: this.pageParam.subject || '',
        postFloorNumber: this.askAiDialogFloorNumber,
        appTheme: this.appTheme,
        fontSize: this.appState.fontSize,
        close: () => {
          this.askAiPopupPid = ''
        }
      })
    }.width(360)
  }

  generateDataFetchKey() {
    return `${this.pageToLoad},${this.dataControlCounter}`
  }

  generateUniquePageKey() {
    return `${this.transitionInstanceId},${this.pageToLoad},${this.dataControlCounter},${this.pageParam.jumpToPid},${this.pageParam.authorid}`
  }

  generateAvatarTransKey(compIndex: number) {
    return compIndex.toString() + ',' + this.generateUniquePageKey()
  }

  generatePostRatingTransitionId(pid: string) {
    return `PostRating${pid},${this.generateUniquePageKey()}`
  }

  loadGuard: PageLoadGuard = new PageLoadGuard()

  loadingBegin() {
    this.loadingIcon?.show(this.pageToLoad,
      this.showBottomLoading > 0 ? PageLoadingSpot.bottom : PageLoadingSpot.center)
    this.isLoading = true
  }

  loadingFinish() {
    this.isLoading = false
    this.loadingIcon?.hide(this.pageToLoad)
    const savedScrollOffset = this.pageScrollOffset.get(this.pageToLoad)
    if (savedScrollOffset) {
      this.scroller.scrollTo({
        yOffset: savedScrollOffset,
        xOffset: 0
      })
      this.pageScrollOffset.delete(this.pageToLoad)
    }
  }

  bottomSafeTargetHeight(): number {
    const safeHeight = px2vp(this.bottomRectHeight)
    const cacheHintRowHeight = 8 + Math.ceil(FontSizeEnum[this.appState.fontSize].vp12 * 1.3)
    return this.showCacheWaitHint && this.postDataSource.totalCount() > 0 ?
      Math.max(safeHeight, cacheHintRowHeight) : safeHeight
  }

  updateBottomSafeHeight(animated: boolean): number {
    const target = this.bottomSafeTargetHeight()
    const delta = this.bottomSafeHeight - target
    if (delta == 0) {
      return 0
    }
    if (animated) {
      this.getUIContext().animateTo({ duration: AniSpeed.ms200, curve: Curve.EaseInOut }, () => {
        this.bottomSafeHeight = target
      })
    } else {
      this.bottomSafeHeight = target
    }
    return delta
  }

  bottomRectHeightChanged() {
    this.updateBottomSafeHeight(false)
  }

  syncTagMap(posts: PostViewModel[]) {
    posts.forEach(p => {
      const tags = getUserTagsCopy(p.uid)
      if (tags.length > 0) {
        this.tagMap.set(p.uid, tags)
      } else {
        this.tagMap.delete(p.uid)
      }
    })
  }

  async pushMainPostForShot(posts: PostViewModel[]) {
    if (this.pageToLoad != 1 || this.pageParam.authorid !== undefined || posts.length == 0) {
      return
    }
    const mainPost = await this.makePostForShot(posts[0], 0)
    mainPost.floorNumber = '1'
    this.mainPostForShot = mainPost
  }

  refreshInlineAttachmentAid() {
    this.postAttachment.forEach((atts: Record<string, Attachment>) => {
      Object.values(atts).forEach((attach: Attachment) => {
        if (attach.isimage !== '0' && !this.inlineAttachmentAid.has(attach.aid) &&
          this.imgUrl.some((u: string) => u.includes(attach.attachment))) {
          this.inlineAttachmentAid.add(attach.aid)
        }
      })
    })
  }

  processPostListV4(v: wrapper<PostListV4>) {
    const rawPostList = v.Variables.postlist ?? []
    if (!this.mounted || !v.Variables.thread) {
      return
    }
    if (rawPostList.length > 0) {
      this.postHidden.clear()
      this.postHiddenExpand.clear()
      this.postAttachment.clear()
      this.consumedAttachmentAid.clear()
      this.inlineAttachmentAid.clear()
      this.floorNumberByPid.clear()
      this.pinnedPost = undefined
      this.postFloorNumber.delete(PinnedPostFloorIndex)
      rawPostList.forEach(p => {
        if (p.attachments) {
          this.postAttachment.set(p.pid, p.attachments)
        }
        if (p.groupid === '4') {
          parseXML([p]).forEach((root) => {
            const post = PostContentParser(root, [])
            this.postHidden.set(p.pid, post.node)
          })
        }

        this.floorNumberByPid.set(p.pid, p.number || '')
        const floorNum = parseInt(p.number || '')
        if (this.pageToLoad == 1 && floorNum === 2 && p.number != p.position &&
          this.pageParam.authorid === undefined) {
          this.postFloorNumber.set(PinnedPostFloorIndex, p.position + '(置顶)')
          const parsed = parseXML([p])
          if (parsed.length > 0) {
            this.pinnedPost = {
              node: PostContentParser(parsed[0], []).node,
              uid: p.authorid,
              username: p.author,
              pid: p.pid,
              timestamp: new Date(parseInt(p.dbdateline) * 1000),
              userCredit: 0
            }
          }
        }
      })
      this.rebuildFloorIndex()
      this.refreshInlineAttachmentAid()
    }
    const latestTitle = unescapeAll(v.Variables.thread.subject)
    if (this.pageParam.subject != latestTitle) {
      this.pageParam.subject = latestTitle
    }
    if (this.pageParam.fid === undefined) {
      this.pageParam.fid = v.Variables.thread.fid
    }
    if (this.pageParam.typeid === undefined) {
      this.pageParam.typeid = v.Variables.thread.typeid
    }
    this.threadAuthorUid = v.Variables.thread.authorid
    const threadDateline = parseInt(v.Variables.thread.dateline)
    const threadReplies = parseInt(v.Variables.thread.replies)
    setLongScreenshotThreadInfo(this.pageParam.tid,
      !isNaN(threadDateline) && threadDateline > 0 ? threadDateline * 1000 : 0,
      !isNaN(threadReplies) && threadReplies > 0 ? threadReplies : 0)
    this.ratingPids = new Set(Object.keys(v.Variables.comments))
    if (this.pageToLoad == 1) {
      if (v.Variables.special_poll) {
        const pollData = v.Variables.special_poll
        this.pollInfo = getPollInfo(pollData)
        this.pollList = getPollList(pollData)
        this.pollForShot = {
          pollList: this.pollList,
          pollInfo: this.pollInfo
        }
      } else {
        this.pollList = []
        this.pollForShot = undefined
      }
    }
  }

  processThreadDataApp(v: wrapperApp<ThreadDataApp>, cached: boolean = false): void {
    if (!this.mounted || (cached && this.liveTotal > 0)) {
      return
    }
    const total = Number(v.data.totalCount)
    if (!cached && total > 0) {
      this.liveTotal = total
      this.liveRequest = this.requestId
      if (this.visiblePage == this.pageToLoad) {
        this.applyTotal()
      }
    } else if (cached && total > 0) {
      this.cachedTotal = total
      if (!this.pageParam.replies) {
        this.pageParam.replies = String(total)
      }
    }
    let postArray: PostViewModel[] = []
    const searchItems: PostSearchItem[] = []
    let rawPostList = v.data.list
    if (rawPostList.length == 0) {
      if (!cached) {
        this.loadingFinish()
        if (this.pageToLoad > 1) {
          this.emptyPages.add(this.pageToLoad)
        } else {
          this.getUIContext().getPromptAction().showToast({ message: v.message || '未获取到帖文内容' })
        }
      }
      return
    }
    this.threadNotExist = false
    this.pidMap = rawPostList.map(post => String(post.pid))
    this.appPositions = rawPostList.map(post => Number(post.position) || 0)
    this.rebuildFloorIndex()
    this.imgUrl = []
    this.postStringify.clear()
    this.mdRendered.clear()
    this.mdRenderShow.clear()
    parseXML(rawPostList).forEach((root, index) => {
      const post = PostContentParser(root, this.imgUrl)
      const vm: PostViewModel = {
        node: post.node,
        uid: rawPostList[index].authorid.toString(),
        username: rawPostList[index].author,
        pid: rawPostList[index].pid.toString(),
        timestamp: new Date(rawPostList[index].dateline * 1000),
        userCredit: rawPostList[index].e
      }
      this.postStringify.set(vm.pid, JSON.stringify(vm.node)) // 完整数据作为foreach key，刷新页面数据时没变动的楼层就不会闪烁
      const plaintextPost = plainTextSerializer.convert(vm.node)
      const floor = this.getFloorNumber(index) || String((this.pageToLoad - 1) * POST_PER_PAGE + index + 1)
      searchItems.push({
        pid: vm.pid,
        uid: vm.uid,
        username: vm.username,
        floor,
        dateline: vm.timestamp.getTime(),
        plainText: plaintextPost
      })
      const mdNode = tryParseMarkdown(post.node, plaintextPost)
      if (mdNode) {
        this.mdRendered.set(vm.pid, mdNode)
        this.mdRenderShow.set(vm.pid, true)
      }
      // 旧记录的偏移量相对整楼。恢复该条时沿用整楼布局，避免把偏移截断在第一段。
      const legacyOffset = vm.pid == this.pageParam.jumpToPid && this.pageParam.resumePart == -1 &&
        (this.pageParam.resumeOffset ?? 0) > 0
      if (!mdNode && !legacyOffset && plaintextPost.length >= LONG_POST_TEXT_LENGTH &&
        !(index == 0 && this.pageToLoad == 1)) {
        const parts = splitPostText(post.node)
        if (parts.length > 0) {
          vm.parts = new ArrayDataSource<UIRootNode[]>().reload(parts)
        }
      }
      postArray.push(vm)
    })
    this.refreshInlineAttachmentAid()
    this.emptyPages.delete(this.pageToLoad)

    this.searchItemsByPage.set(this.pageToLoad, searchItems)
    if (this.pageParam.authorid === undefined) {
      // 只看某作者的视图分页与完整帖分页不一致，不上报其位置
      reportPostLocation(searchItems.map((item: PostSearchItem) => item.pid), this.pageParam.tid, this.pageToLoad)
    }

    this.updatePostDatetime()
    this.syncTagMap(postArray)
    this.pushMainPostForShot(postArray)

    const lastUpdatePostCount = this.postDataSource.totalCount()
    if (this.postDataSource.totalCount() == 0) {
      animateTo({ duration: 150, curve: Curve.ExtremeDeceleration }, () => this.postDataSource.reload(postArray))
    } else {
      this.postDataSource.reload(postArray)
    }
    this.loadingFinish()
    this.restoreOrSample(!cached || this.requestFailed)
    if (lastUpdatePostCount > 0 && postArray.length > lastUpdatePostCount) {
      this.showCacheWaitHint = false
      this.cacheHintTimer.end()
      const barDelta = this.updateBottomSafeHeight(false)
      const loadingDelta = this.showBottomLoading * BOTTOM_LOADING_AREA
      setTimeout(() => {
        this.scroller.scrollBy(0, loadingDelta + barDelta)
        this.showBottomLoading = 0
      }, 20)
    } else {
      // 没有新内容，只需让提示条和底部 loading 归位，高度用动画过渡，不涉及滚动补偿
      this.cacheHintTimer.end()
      setTimeout(() => {
        animateTo(SpringCurve, () => {
          this.showBottomLoading = 0
        })
      }, Math.max(0, PULL_UP_LOADING_INTERVAL - Date.now() + this.pullUpLoadingTs))
    }
  }

  // v4 接口遇到被删除或审核中的楼层时会返回 503（仅登录态触发），游客态不受影响，因此先用游客态重试 v4，
  // 可一并拿到楼层号、评分列表、附件等信息；游客态也失败（如需要登录才能浏览的版块）时再用 v1 补齐楼层号
  requestFallback(): Promise<void> {
    return new request<wrapper<PostListV4>>(URL.THREAD_POST_LIST_V4)
      .param('tid', this.pageParam.tid)
      .param('page', this.pageToLoad.toString())
      .param('authorid', this.pageParam.authorid || '')
      .withoutCookie()
      .cache((v): void => {
        if ((v.Variables.postlist ?? []).length > 0) {
          this.processPostListV4(v)
        }
      })
      .get()
      .then(async (v): Promise<void> => {
        if ((v.Variables.postlist ?? []).length == 0) {
          await this.requestFallbackV1()
        } else {
          this.processPostListV4(v)
        }
      })
      .catch((): Promise<void> => this.requestFallbackV1())
  }

  requestFallbackV1(): Promise<void> {
    return new request<wrapper<PostList>>(URL.THREAD_POST_LIST)
      .param('tid', this.pageParam.tid)
      .param('page', this.pageToLoad.toString())
      .param('authorid', this.pageParam.authorid || '')
      .get()
      .then((v): void => this.processFloorFallback(v))
      .catch((): void => {
      })
  }

  // app 接口可能已先行渲染完成，而列表的 LazyForEach 以正文内容为 key，不会因楼层号、评分等补充数据而重建
  refreshRenderedPosts() {
    const renderedCount = this.postDataSource.totalCount()
    for (let i = 0; i < renderedCount; i++) {
      this.postDataSource.notifyDataChange(i)
    }
  }

  processFloorFallback(v: wrapper<PostList>) {
    const latestTitle = unescapeAll(v.Variables.thread.subject)
    if (this.pageParam.subject != latestTitle) {
      this.pageParam.subject = latestTitle
    }
    const rawPostList = v.Variables.postlist
    if (rawPostList.length == 0) {
      return
    }
    this.floorNumberByPid.clear()
    rawPostList.forEach(post => this.floorNumberByPid.set(post.pid, post.number || ''))
    this.rebuildFloorIndex()
  }

  // mobile 与 APP 同页的起始 PID 可能不同。索引始终按正文顺序生成。
  private rebuildFloorIndex(): void {
    const start = POST_PER_PAGE * (this.pageToLoad - 1)
    const labels: string[] = []
    this.indexerFloorCompIndex = []
    this.indexerFontSize = start >= 10000 ? 8 : start >= 1000 ? 9 : 10
    const items = this.searchItemsByPage.get(this.pageToLoad)
    this.pidMap.forEach((pid, index) => {
      const floor = this.floorNumberByPid.get(pid) || String(this.appPositions[index] || start + index + 1)
      this.postFloorNumber.set(index, floor)
      if (items && items[index]?.pid == pid) {
        items[index].floor = floor
      }
      if (index < 9 || Number(floor) % 2 == 0) {
        labels.push(floor)
        this.indexerFloorCompIndex.push(index)
      }
    })
    this.indexerFloorNum = labels
    this.selectedFloorIndex = Math.min(this.selectedFloorIndex, Math.max(0, labels.length - 1))
    this.scheduleSample()
  }

  requestPostData() {
    const session = this.loadGuard.begin(this.generateDataFetchKey())
    if (session === undefined) {
      return
    }
    this.loadingBegin()
    const requestId = ++threadPostPageInstanceSeq
    this.requestId = requestId
    this.requestFailed = false

    session.join(
      (): Promise<wrapper<PostListV4>> =>
      new request<wrapper<PostListV4>>(URL.THREAD_POST_LIST_V4)
        .param('tid', this.pageParam.tid)
        .param('page', this.pageToLoad.toString())
        .param('authorid', this.pageParam.authorid || '')
        .cache((v): void => this.processPostListV4(v), this.postDataSource.totalCount() > 0)
        .clearCacheOn503()
        .get())
      .then((v): void => this.processPostListV4(v))
      .catch(async (res: RequestError): Promise<void> => {
        if (res.type == 'Response') {
          if (res.data.statusCode == 404 && this.pidMap.length == 0) {
            this.threadNotExist = true
          }
        }
        if (!this.threadNotExist) {
          await this.requestFallback()
          if (this.floorNumberByPid.size > 0) {
            this.refreshRenderedPosts()
          }
        }
      })
    session.join(
      (): Promise<wrapperApp<ThreadDataApp>> =>
      new request<wrapperApp<ThreadDataApp>>(URL.THREAD_POST_APP, URL.APP_BASE)
        .ensureJSON()
        .appToken()
        .cache((v): void => {
          if (requestId == this.requestId && this.mounted && !this.networkDone) {
            this.processThreadDataApp(v, true)
            if (!this.requestFailed) {
              this.cacheHintTimer.begin()
            }
          }
        }, this.postDataSource.totalCount() > 0)
        .post({
          tid: this.pageParam.tid,
          pageNo: this.pageToLoad,
          uid: this.pageParam.authorid || ''
        }))
      .then((v): void => {
        if (requestId == this.requestId && this.mounted) {
          this.networkDone = true
          this.processThreadDataApp(v)
        }
      })
      .catch(() => {
        if (requestId == this.requestId && this.mounted) {
          this.requestFailed = true
          this.loadingFinish()
          this.restoreOrSample(true)
        }
      })
      .finally((): void => {
        if (requestId == this.requestId) {
          this.cacheHintTimer.end()
        }
      })
  }

  private mounted: boolean = false
  private requestId: number = 0
  private liveRequest: number = 0
  private networkDone: boolean = false
  private requestFailed: boolean = false
  private cachedTotal: number = 0
  private liveTotal: number = 0
  private reportedTotal: number = 0
  private visibleStart: number = 0
  private sampleTimer?: number
  private restoreTimer?: number
  private refreshDate = (): void => this.updatePostDatetime()

  private active(): boolean {
    return this.mounted && this.threadShown && this.foreground && this.visiblePage == this.pageToLoad
  }

  private applyTotal(): void {
    if (this.liveTotal > 0 && this.liveRequest > this.totalRequest) {
      this.totalRequest = this.liveRequest
      this.appTotal = this.liveTotal
      this.pageParam.replies = String(this.liveTotal)
    }
  }

  visibilityChanged(): void {
    if (this.active()) {
      this.applyTotal()
      minuteClock.subscribe(this.refreshDate)
      this.updatePostDatetime()
      this.restoreOrSample(this.networkDone || this.requestFailed)
    } else {
      if (this.sampleTimer !== undefined && this.mounted && this.visiblePage == this.pageToLoad) {
        this.recordViewport(true)
        FlushThreadViewHistory()
      }
      minuteClock.unsubscribe(this.refreshDate)
      clearTimeout(this.sampleTimer)
      clearTimeout(this.restoreTimer)
      this.sampleTimer = undefined
      this.restoreTimer = undefined
    }
  }

  private restoreOrSample(finalData: boolean): void {
    if (!this.active() || this.pidMap.length == 0) {
      return
    }
    const target = this.jumpToPost
    if (!target) {
      this.scheduleSample()
      return
    }
    if (this.pageParam.jumpToPage && this.pageParam.jumpToPage > 0 &&
      this.pageToLoad != Math.min(this.pageParam.jumpToPage, this.totalPage)) {
      this.jumpToPost = ''
      this.contentVisible = true
      this.scheduleSample()
      return
    }
    const found = this.pidMap.indexOf(target)
    if (found < 0 && !finalData) {
      return
    }
    const index = found >= 0 ? found : Math.min(this.pageParam.resumeIndex ?? 0, this.pidMap.length - 1)
    const post = this.postDataSource.getData(index)
    const parts = post && this.useParts(post) ? post.parts!.totalCount() : 0
    const requested = found >= 0 ? Math.max(0, this.pageParam.resumePart ?? 0) : 0
    const part = Math.min(requested, Math.max(0, parts - 1))
    const offset = found >= 0 && part == requested ? this.pageParam.resumeOffset ?? 0 : 0
    const align = (): void => {
      if (parts > 0) {
        this.scroller.scrollToItemInGroup(index, part, false, ScrollAlign.START)
      } else {
        this.scroller.scrollToIndex(index, false, ScrollAlign.START)
      }
    }
    clearTimeout(this.restoreTimer)
    this.restoreTimer = setTimeout(() => {
      if (!this.active() || this.jumpToPost != target) {
        return
      }
      align()
      this.restoreTimer = setTimeout(() => {
        this.restoreTimer = undefined
        if (!this.active() || this.jumpToPost != target) {
          return
        }
        const rect = parts > 0 ? this.scroller.getItemRectInGroup(index, part) : this.scroller.getItemRect(index)
        if (rect.height > 0 && offset > 0) {
          this.scroller.scrollBy(0, rect.y + Math.min(offset, Math.max(0, rect.height - 1)))
        } else {
          align()
        }
        this.jumpToPost = ''
        this.contentVisible = true
        this.pageParam.jumpToPidWithHighlight = false
        this.scheduleSample()
      }, 60)
    }, 16)
  }

  updatePostDatetime() {
    this.nowDate = new Date()
  }

  aboutToAppear(): void {
    this.mounted = true
    this.bottomSafeHeight = this.bottomSafeTargetHeight()
    this.requestPostData()
    this.visibilityChanged()
  }

  aboutToDisappear(): void {
    this.mounted = false
    this.visibilityChanged()
    this.cacheHintTimer.end()
    const offset = this.scroller.currentOffset()
    if (offset) {
      this.pageScrollOffset.set(this.pageToLoad, offset.yOffset)
    }
  }

  onBackFromReply(data: PopInfo) {
    if ((data.result as WriteReplyPopData)?.replied) {
      this.dataControlCounter += 1
      this.updatePostDatetime()
    }
  }

  scheduleSample(): void {
    if (this.active() && this.sampleTimer === undefined && !this.jumpToPost &&
      (this.appState.postAlphabetIndexer || this.pageParam.authorid === undefined)) {
      this.sampleTimer = setTimeout(() => {
        this.sampleTimer = undefined
        this.recordViewport()
      }, 80)
    }
  }

  // 右侧索引会跳过部分楼层，按相邻跳转目标到视口顶部的实际距离选择。
  private updateFloorSelection(top: number, topY: number, topHeight: number): void {
    const targets = this.indexerFloorCompIndex
    if (!this.appState.postAlphabetIndexer || targets.length == 0) {
      return
    }
    const next = targets.findIndex(index => index > top)
    let selected = next < 0 ? targets.length - 1 : Math.max(0, next - 1)
    if (next > 0) {
      let above = -topY
      let below = topY + topHeight
      for (let i = top - 1; i >= targets[next - 1]; i--) {
        above += this.postHeights.get(this.pidMap[i]) ?? topHeight
      }
      for (let i = top + 1; i < targets[next]; i++) {
        below += this.postHeights.get(this.pidMap[i]) ?? topHeight
      }
      if (below < above || (above > 0 && this.scroller.isAtEnd())) {
        selected = next
      }
    }
    if (this.selectedFloorIndex != selected) {
      this.selectedFloorIndex = selected
    }
  }

  private recordViewport(leaving: boolean = false): void {
    if ((!leaving && !this.active()) || !this.contentVisible || this.jumpToPost || this.pidMap.length == 0) {
      return
    }
    let index = this.visibleStart
    try {
      const visible = this.scroller.getVisibleListContentInfo(1, 0.5)
      const top = visible.index
      if (top >= 0) {
        index = top
      }
      const post = this.postDataSource.getData(index)
      if (!post || index < 0 || post.pid != this.pidMap[index]) {
        return
      }
      const grouped = this.useParts(post)
      const part = grouped ? visible.itemIndexInGroup ?? -1 : 0
      if (part < 0) {
        return
      }
      const rect = grouped ? this.scroller.getItemRectInGroup(index, part) : this.scroller.getItemRect(index)
      if (rect.height <= 0 || rect.y + rect.height <= 0 || rect.y > 1) {
        return
      }
      if (!leaving) {
        // 分组只测量视口附近的段，不能把分组当前高度当作整楼高度。
        const count = grouped ? post.parts!.totalCount() : 1
        this.updateFloorSelection(index, rect.y - part * rect.height, count * rect.height)
      }
      if (this.longScreenshotMode || this.pageParam.authorid !== undefined || !this.pageParam.subject) {
        return
      }
      const total = this.appTotal || this.pageParam.previousReply || this.cachedTotal
      RecordThreadViewHistory({
        thread_id: Number(this.pageParam.tid),
        title: this.pageParam.subject,
        page: this.pageToLoad,
        pid: Number(post.pid),
        item_index: index,
        part_index: grouped ? part : -1,
        item_offset: Math.max(0, -rect.y),
        outer_offset: this.outerOffset,
        reply: total,
        date: Date.now()
      }, this.pageParam.historyUid ?? '')
      if (total > 0 && this.reportedTotal != total && this.currentUserUid == this.pageParam.historyUid) {
        this.reportedTotal = total
        this.context.eventHub.emit(Event.ThreadViewed, this.pageParam.tid, total)
      }
    } catch (err) {
      console.warn(`Thread viewport unavailable: ${err.code}`)
    }
  }

  @Builder
  avatarLongPressMenu(post: PostViewModel) {
    Menu() {
      MenuItem({
        content: this.blockList.has(post.uid) ? '取消屏蔽' : '屏蔽'
      }).contentFont({ weight: FontWeight.Normal }).onClick(() => {
        if (this.blockList.has(post.uid)) {
          UnblockUser(post.uid)
        } else {
          BlockUser(post.uid, post.username)
        }
      })
      MenuItem({
        content: '编辑标签'
      }).contentFont({ weight: FontWeight.Normal }).onClick(() => {
        this.tagDialogPost = post
        if (followHandDialogActive(this.appState)) {
          this.userTagPopupUid = post.uid
        } else {
          this.userTagDialogController.open()
        }
      })
    }
  }

  @Builder
  buildFloorNumber(param: floorParam) {
    Row() {
      if (this.mdRendered.has(param.pid)) {
        Stack() {
          Image($r('app.media.markdown'))
            .width(24)
            .height(24)
            .fillColor((this.mdRenderShow.get(param.pid) ?? true) ?
              this.appTheme.fontEmphasize : this.appTheme.fontSecondary)
        }
        .backgroundColor(this.mdRenderShow.get(param.pid) ? this.appTheme.backgroundTertiary : undefined)
        .borderRadius(18)
        .padding({
          bottom: 4
        })
        .width(36)
        .height(36)
        .margin({ right: 6 })
        .clickEffect(HeavyClickEffect)
        .onClick(() => {
          this.mdRenderShow.set(param.pid, !(this.mdRenderShow.get(param.pid) ?? true))
        })
      }
      Text() {
        Span('#')
        Span(param.floorNumber)
          .fontSize(FontSizeEnum[this.appState.fontSize].vp18)
          .fontWeight(FontWeight.Medium)
      }
      .fontColor(this.appTheme.fontEmphasize)
      .fontFeature('"ss01" on')
      .opacity(0.7)
      .fontWeight(FontWeight.Normal)
      .constraintSize({ minWidth: 35 })
      .textAlign(TextAlign.End)
      .clickEffect(HeavyClickEffect)
      .bindMenu(param.menu)
      .bindPopup(this.askAiPopupPid == param.pid, {
        builder: (): void => {
          this.askAiPopupContent()
        },
        placement: Placement.Bottom,
        enableArrow: false,
        radius: 16,
        keyboardAvoidMode: KeyboardAvoidMode.DEFAULT,
        onStateChange: (e) => {
          if (!e.isVisible) {
            this.askAiPopupPid = ''
          }
        }
      })
    }
  }

  getFloorNumber(compIndex: number) {
    return this.postFloorNumber.get(compIndex) ?? ''
  }

  buildPostMenu(post: PostViewModel, compIndex: number): MenuElement[] {
    let menu: MenuElement[] = []
    menu.push({
      value: '回复',
      action: () => {
        if (!this.pageParam.subject) {
          return
        }
        const param: WriteReplyParam = {
          defaultTransition: true,
          tid: this.pageParam.tid,
          quotePid: post.pid,
          mode: WriteReplyMode.NEW_POST_QUOTE,
          subjectToReply: this.pageParam.subject
        }
        openWriteReply(this.pathStack, param, (data): void => this.onBackFromReply(data))
      }
    })
    if (post.uid == this.currentUserUid) {
      menu.push({
        value: '编辑',
        action: () => {
          if (!this.pageParam.subject) {
            return
          }
          const param: WriteReplyParam = {
            defaultTransition: true,
            tid: this.pageParam.tid,
            fid: this.pageParam.fid,
            editPid: post.pid,
            mode: WriteReplyMode.EDIT,
            subjectToReply: this.pageParam.subject
          }
          openWriteReply(this.pathStack, param, (data): void => this.onBackFromReply(data))
        }
      })
    } else {
      menu.push({
        value: '评分',
        action: () => {
          const param: PostRatingDetailParam = {
            rating: [],
            pid: post.pid,
            tid: this.pageParam.tid,
            userCount: 0,
            totalRating: 0,
            showPanel: true,
            transitionId: this.generatePostRatingTransitionId(post.pid),
            reload: true
          }
          openPostRatingDetail(this.pathStack, param, () => {
          })
        }
      })
    }
    menu.push({
      value: '自由复制',
      action: () => {
        openFreeCopy(this.pathStack, {
          node: post.node
        })
      }
    })
    menu.push({
      value: '问AI',
      action: () => {
        this.askAiDialogPost = post
        this.askAiDialogFloorNumber = this.getFloorNumber(compIndex) ||
          String((this.pageToLoad - 1) * POST_PER_PAGE + compIndex + 1)
        if (followHandDialogActive(this.appState)) {
          this.askAiPopupPid = post.pid
        } else {
          this.askAiDialogController.open()
        }
      }
    })
    menu.push({
      value: '举报',
      action: () => {
        openReportPost({
          tid: this.pageParam.tid,
          fid: this.pageParam.fid ?? '',
          rid: post.pid,
          page: this.pageToLoad
        }, this.pathStack)
      }
    })
    return menu
  }

  selectedPostKeyForShot(compIndex: number) {
    return `${this.pageToLoad}-${compIndex}`
  }

  isPostSelectedForShot(compIndex: number) {
    return this.selectedPostsForShot.has(this.selectedPostKeyForShot(compIndex))
  }

  async makePostForShot(post: PostViewModel, compIndex: number): Promise<LongScreenshotPost> {
    let ratingInfo: ThreadRatingInfo | undefined = undefined
    if (this.ratingPids.has(post.pid)) {
      ratingInfo = await requestRating(post.pid, this.pageParam.tid)
    }
    return {
      post: {
        node: post.node,
        uid: post.uid,
        username: post.username,
        pid: post.pid,
        timestamp: post.timestamp,
        userCredit: post.userCredit,
        attachments: this.postAttachment.get(post.pid)
      },
      floorNumber: this.getFloorNumber(compIndex),
      ratingInfo,
    }
  }

  async togglePostSelectForShot(post: PostViewModel, compIndex: number, checked: boolean) {
    const key = this.selectedPostKeyForShot(compIndex)
    const newMap = new Map(this.selectedPostsForShot)
    if (checked) {
      newMap.set(key, await this.makePostForShot(post, compIndex))
    } else {
      newMap.delete(key)
    }
    this.selectedPostsForShot = newMap
  }

  getAttachInfo(pid: string, aid: string): Attachment | undefined {
    const attach = this.postAttachment.get(pid)?.[aid]
    if (attach !== undefined) {
      this.consumedAttachmentAid.add(aid)
    }
    return attach
  }

  @LocalBuilder
  buildPostContent(nodes: UIRootNode[], pid: string) {
    ForEach(groupPostNodes(nodes, WaterfallColumnCount[this.appState.postImageWaterfall],
      this.appState.postImageWaterfallMinCount), (renderItem: PostRenderItem) => {
      ThreadPostUINodeRender({
        uiRoot: renderItem.root!,
        imageRun: renderItem.images,
        appTheme: this.appTheme,
        fontSize: this.appState.fontSize,
        lineSpace: this.appState.contentLineSpace,
        fontSizeOverride: this.appState.fontSizeOverride,
        copyOption: this.appState ? CopyOptions.LocalDevice : CopyOptions.None,
        onLinkClick: (href: string): void => {
          openS1LinkLike(href, this.pathStack, this.context, this.pageParam.subject,
            this.pageParam.replies, true, this.pageParam.tid)
        },
        onImgClick: (url: string, index: number): void => {
          this.openImageViewer(this.imgUrl, index)
        },
        getAttachInfo: (aid: string): Attachment | undefined => this.getAttachInfo(pid, aid),
        lazyLoadImage: true,
        imageWaterfallColumns: WaterfallColumnCount[this.appState.postImageWaterfall],
        adjustColorForDarkMode: this.appTheme.isDark && this.appState.darkModeContentColorAdjust,
        contentTextColor: contentTextColor(this.appState, this.appTheme.isDark),
        ignorePostColor: this.appState.postColorMode == PostColorMode.ignorePostColor
      })
    },
      (renderItem: PostRenderItem, index: number) => index.toString() + this.appState.fontSize +
        this.appState.fontSizeOverride + this.appState.darkModeContentColorAdjust + this.appTheme.isDark +
        this.appState.textColorLight + this.appState.textColorDark + this.appState.postColorMode +
        this.appState.postImageWaterfall + this.appState.postImageWaterfallMinCount)
  }

  @LocalBuilder
  buildPost(post: PostViewModel, compIndex: number, part?: UIRootNode[], first: boolean = true,
    last: boolean = true) {
    Column() {
      if (this.blockList.has(post.uid)) {
        Row({ space: 12 }) {
          Row({ space: 12 }) {
            Avatar({
              uid: post.uid,
              transitionIndex: this.generateAvatarTransKey(compIndex),
              avatarSize: 20
            })
            Text(post.username)
              .opacity(.7)
          }.onClick(() => {
            const userSpaceParam: UserSpaceParam = {
              uid: post.uid,
              username: post.username,
              avatarTransitionIndex: this.generateAvatarTransKey(compIndex)
            }
            openUserSpace(userSpaceParam, this.pathStack)
          })

          Text('[已被屏蔽]').opacity(.7)
          Blank()
          this.buildFloorNumber({
            pid: post.pid,
            floorNumber: this.getFloorNumber(compIndex),
            menu: [{
              value: '解除屏蔽',
              action: () => {
                UnblockUser(post.uid)
              }
            }]
          })
        }.width('100%')
      } else {
        if (first) {
          Row() {
            Avatar({
              uid: post.uid,
              avatarSize: FontSizeEnum[this.appState.fontSize].vp40,
              transitionIndex: this.generateAvatarTransKey(compIndex)
            }).onClick(() => {
              const userSpaceParam: UserSpaceParam = {
                uid: post.uid,
                username: post.username,
                avatarTransitionIndex: this.generateAvatarTransKey(compIndex)
              }
              openUserSpace(userSpaceParam, this.pathStack)
            }).bindContextMenu(this.avatarLongPressMenu(post), ResponseType.LongPress)
              .draggable(false)
              .clickEffect(HeavyClickEffect)
              .bindPopup(this.userTagPopupUid == post.uid, {
                builder: (): void => {
                  this.userTagPopupContent()
                },
                placement: Placement.Bottom,
                enableArrow: false,
                radius: 16,
                keyboardAvoidMode: KeyboardAvoidMode.DEFAULT,
                onStateChange: (e) => {
                  if (!e.isVisible) {
                    this.userTagPopupUid = ''
                  }
                }
              })
            Column() {
              Row({ space: 12 }) {
                Text(post.username)
                  .fontWeight(FontWeight.Medium)
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                  .copyOption(this.appState.textCopyable ? CopyOptions.LocalDevice : CopyOptions.None)
                if (this.appState.showCredit) {
                  UserCreditText(post.userCredit, this.appTheme, this.appState.fontSize)
                }
                if (post.uid == this.threadAuthorUid) {
                  Text('楼')
                    .fontSize(FontSizeEnum[this.appState.fontSize].vp13)
                    .opacity(0.7)
                    .fontColor(this.appTheme.fontEmphasize)
                }
                Text('只看他').fontSize(FontSizeEnum[this.appState.fontSize].vp13).opacity(0.7)
                  .onClick(() => {
                    const param: ThreadPostParam = {
                      tid: this.pageParam.tid,
                      fid: this.pageParam.fid,
                      typeid: this.pageParam.typeid,
                      subject: this.pageParam.subject,
                      authorid: post.uid
                    }
                    openThreadPost(param, this.pathStack)
                  })
              }.layoutWeight(1)
              .alignSelf(ItemAlign.Stretch)
              .alignItems(VerticalAlign.Center)

              Text(formatRelativeTime(this.nowDate, post.timestamp))
                .layoutWeight(1)
                .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                .alignSelf(ItemAlign.Stretch)
                .fontColor($r('sys.color.font_tertiary'))
            }.flexGrow(1)
            .flexShrink(1)
            .padding({ left: 12 })

            Column() {
              if (this.longScreenshotMode) {
                Checkbox({ name: this.selectedPostKeyForShot(compIndex) })
                  .select(this.isPostSelectedForShot(compIndex))
                  .selectedColor(this.appTheme.fontEmphasize)
                  .width(28)
                  .height(28)
                  .onChange((checked: boolean) => {
                    this.togglePostSelectForShot(post, compIndex, checked)
                  })
              } else {
                this.buildFloorNumber({
                  pid: post.pid,
                  floorNumber: this.getFloorNumber(compIndex),
                  menu: this.buildPostMenu(post, compIndex)
                })
              }
            }.alignItems(HorizontalAlign.Start)
            .height('100%')
          }.width('100%')
          .height(50)
          .margin({ bottom: 10 })

          if ((this.tagMap.get(post.uid) ?? []).length > 0) {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.tagMap.get(post.uid), (tag: string) => {
                Text(tag)
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp14)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .padding({
                    left: 8,
                    right: 8,
                    top: 3,
                    bottom: 3
                  })
                  .borderRadius(11)
                  .backgroundColor(this.appTheme.backgroundTertiary)
                  .margin({ right: 6, bottom: 6 })
              })
            }.width('100%')
            .margin({ bottom: 6 })
          }

        }
        if (!this.postHidden.has(post.pid) ||
          this.appState.hiddenPostDisplay == HiddenPostDisplay.visibleWithoutHiddenReason) {
          if (post.node.length > 0) {
            if (this.mdRenderShow.get(post.pid)) {
              this.buildPostContent(this.mdRendered.get(post.pid) ?? post.node, post.pid)
            } else {
              this.buildPostContent(part ?? post.node, post.pid)
            }
          } else if (this.postHidden.has(post.pid)) {
            this.buildPostContent(this.postHidden.get(post.pid) || [], post.pid)
          }
        } else {
          this.buildPostContent(this.postHidden.get(post.pid) || [], post.pid)
          if (this.appState.hiddenPostDisplay == HiddenPostDisplay.visible ||
            this.postHiddenExpand.has(post.pid)) {
            Column() {
              if (post.node.length > 0) {
                this.buildPostContent(post.node, post.pid)
              } else {
                Text() {
                  ImageSpan($r('app.media.face_253_akarin'))
                    .width(FontSizeEnum[this.appState.fontSize].vp32)
                    .height(FontSizeEnum[this.appState.fontSize].vp32)
                  Span('(黑魔法的回应是空白)')
                }.fontSize(FontSizeEnum[this.appState.fontSize].vp16)
              }
            }.border({
              width: 2,
              dashGap: {
                value: 6,
                unit: LengthUnit.VP
              },
              color: this.appTheme.fontEmphasize,
              style: BorderStyle.Dashed,
              radius: 12
            }).padding(12)
            .margin({ top: 8 })
          } else {
            Button('查看不可见内容')
              .onClick(() => this.postHiddenExpand.add(post.pid))
              .buttonStyle(ButtonStyleMode.NORMAL)
              .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
              .margin({ top: 8 })
          }
        }

        if (last) {
          if (this.pageToLoad == 1 && compIndex == 0 && this.pollList.length > 0 &&
            this.pageParam.authorid === undefined) {
            PollPanel({
              pollList: this.pollList,
              pollInfo: this.pollInfo,
              tid: this.pageParam.tid,
              compTransitionId: 'Vote' + this.generateUniquePageKey(),
              onPollRefreshed: (pollInfo: PollInfoVM, pollList: PollOptionVM[]) => {
                this.pollInfo = pollInfo
                this.pollList = pollList
                this.pollForShot = {
                  pollInfo: pollInfo,
                  pollList: pollList
                }
              }
            })
          }

          if (this.postAttachment.has(post.pid)) {
            ForEach(Object.values(this.postAttachment.get(post.pid) || {}), (attach: Attachment) => {
              if (!this.consumedAttachmentAid.has(attach.aid)) {
                if (attach.isimage !== '0') {
                  if (!this.inlineAttachmentAid.has(attach.aid)) { // 已插入正文的图片附件不再于帖尾重复渲染
                    Column() {
                      ImageContainer({
                        src: attachmentImageUrl(attach),
                        lazyLoad: true,
                        onImgClick: () => {
                          this.openAttachmentImageViewer(post.pid, attachmentImageUrl(attach))
                        }
                      })
                    }.width('100%')
                    .margin({ top: 8 })
                  }
                } else {
                  ThreadPostAttachmentItem({
                    attach,
                    appTheme: this.appTheme,
                    fontSize: this.appState.fontSize
                  })
                }
              }
            }, (attach: Attachment) => attach.aid)
          }

          if (this.ratingPids.has(post.pid)) {
            Divider().margin({ top: 20 })
            PostRating({
              pid: post.pid,
              tid: this.pageParam.tid,
              compTransitionId: this.generatePostRatingTransitionId(post.pid)
            })
          }
        }
      }
    }
    .brightness(this.pageParam.jumpToPid == post.pid && this.pageParam.jumpToPidWithHighlight ?
      (this.appTheme.isDark ? 1.1 : 0.9) : 1)
    .animation({ duration: AniSpeed.ratio * 400, iterations: 2 })
    .backgroundColor(this.isPostSelectedForShot(compIndex) ?
      (this.appTheme.isDark ? 'rgba(90,142,137,0.16)' : 'rgba(10,89,247,0.07)') :
      this.appTheme.backgroundSecondary)
    .padding({
      left: PostContentHorizontalPadding,
      top: first ? PostContentVerticalPadding : 0,
      bottom: last ? PostContentVerticalPadding : 0,
      right: PostContentHorizontalPadding + (this.appState.postAlphabetIndexer ? 10 : 0)
    })
    .hitTestBehavior(
      (deviceInfo.sdkApiVersion >= 20 && this.longScreenshotMode) ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
  }

  private useParts(post: PostViewModel): boolean {
    return post.parts !== undefined && !this.blockList.has(post.uid) && !this.postHidden.has(post.pid)
  }

  @LocalBuilder
  buildPostRow(post: PostViewModel, compIndex: number, part?: UIRootNode[], i: number = 0) {
    Column() {
      this.buildPost(post, compIndex, part, i == 0, !part || i == post.parts!.totalCount() - 1)
      if (!part || i == post.parts!.totalCount() - 1) {
        this.buildPostDivider()
        if (this.pageToLoad == 1 && compIndex == 0 && this.pinnedPost !== undefined) {
          this.buildPost(this.pinnedPost, PinnedPostFloorIndex)
          this.buildPostDivider()
        }
      }
    }.onClick(deviceInfo.sdkApiVersion >= 20 ? (() => {
      // 长截图模式下 buildPost 阻止子节点命中，点击任一段都选择整楼。
      if (this.longScreenshotMode) {
        this.togglePostSelectForShot(post, compIndex, !this.isPostSelectedForShot(compIndex))
      }
    }) : undefined)
  }

  @LocalBuilder
  buildPostDivider() {
    Column() {

    }.height(8)
  }

  build() {
    Stack() {
      List({ scroller: this.scroller }) {
        LazyForEach(this.postDataSource, (post: PostViewModel, compIndex: number) => {
          if (this.useParts(post)) {
            ListItemGroup() {
              LazyForEach(post.parts!, (part: UIRootNode[], i: number) => {
                ListItem() {
                  this.buildPostRow(post, compIndex, part, i)
                }
              }, (part: UIRootNode[], i: number) => i.toString())
            }
            .onSizeChange((_, size) => {
              this.postHeights.set(post.pid, Number(size.height))
            })
          } else {
            ListItem() {
              this.buildPostRow(post, compIndex)
            }
            .onSizeChange((_, size) => {
              this.postHeights.set(post.pid, Number(size.height))
            })
          }
        }, (post: PostViewModel, index: number) => this.postStringify.get(post.pid) + index.toString())
        ListItem() {
          Stack({ alignContent: Alignment.Top }) {
            if (this.showCacheWaitHint && this.postDataSource.totalCount() > 0) {
              Row() {
                Text('仍在等待数据')
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp12)
                  .fontColor(this.appTheme.fontSecondary)
                Blank()
                Text('当前内容来自缓存')
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp12)
                  .fontColor(this.appTheme.fontSecondary)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({
                left: 24,
                right: 24,
                top: 4,
                bottom: 4
              })
              .transition(TransitionEffect.OPACITY.animation({ duration: 100 }))
            }
          }
          .width('100%')
          .height(this.bottomSafeHeight)
        }

        if (this.longScreenshotMode) {
          ListItem() {
            Row()
              .width('100%')
              .height(LONG_SCREENSHOT_PICKER_BOTTOM_SPACER)
          }
        }
      }
      .opacity(this.contentVisible ? (this.isLoading ? 0.8 : 1) : 0)
      .animation({ duration: 70 })
      .enableScrollInteraction(this.refreshStage != PullToRefreshStage.pullDownBegin)
      .cachedCount(2)
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .backgroundColor(this.appTheme.backgroundTertiary)
      .nestedScroll({
        scrollForward: NestedScrollMode.PARENT_FIRST,
        scrollBackward: NestedScrollMode.PARENT_FIRST
      })
      .edgeEffect(EdgeEffect.None)
      .onScrollVisibleContentChange((start: VisibleListContentInfo, end: VisibleListContentInfo) => {
        this.visibleStart = start.index
        this.scheduleSample()
      })
      .onDidScroll(() => {
        this.scheduleSample()
      })
      .onScrollStop(() => {
        if (this.active()) {
          clearTimeout(this.sampleTimer)
          this.sampleTimer = undefined
          this.recordViewport()
          FlushThreadViewHistory()
        }
      })
      .onTouch(this.pageToLoad == this.totalPage ? (event => {
        let newLoadingState = 0
        if (!this.scroller.isAtEnd() || !this.allowPullUpRefresh ||
          this.refreshStage == PullToRefreshStage.doLoading) {
          newLoadingState = 0
        } else {
          switch (event.type) {
            case TouchType.Down:
              this.pullUpStartOffset = event.touches[0].y
              break
            case TouchType.Move:
              newLoadingState =
                Math.min(1, Math.max(0, (event.touches[0].y - this.pullUpStartOffset) / -BOTTOM_LOADING_AREA))
              break
            case TouchType.Cancel:
              newLoadingState = 0
              break
            case TouchType.Up:
              if (this.showBottomLoading > 0.5) {
                newLoadingState = 1
                if (!this.isLoading && (Date.now() - this.pullUpLoadingTs) > PULL_UP_LOADING_INTERVAL) {
                  this.pullUpLoadingTs = Date.now()
                  this.dataControlCounter += 1
                }
              } else {
                newLoadingState = 0
              }
              break
            default:
              break
          }
        }
        animateTo(SpringCurve, () => this.showBottomLoading = newLoadingState)
      }) : () => {
      })
      .translate({ y: this.showBottomLoading * -BOTTOM_LOADING_AREA })

      if (this.threadNotExist) {
        ErrorTips('404：帖子不存在')
      }
      if (this.appState.postAlphabetIndexer) {
        AlphabetIndexer({
          arrayValue: this.indexerFloorNum,
          selected: this.selectedFloorIndex
        })
          .padding(6)
          .selectedBackgroundColor($r('sys.color.interactive_hover'))
          .color(this.appTheme.fontSecondary)
          .font({
            size: this.indexerFontSize,
            weight: FontWeight.Normal
          })
          .selectedFont({
            size: this.indexerFontSize,
            weight: FontWeight.Normal
          })
          .selectedColor(this.appTheme.fontPrimary)
          .offset({
            x: '50%'
          })
          .markAnchor({ x: 13 })
          .width(38)
          .itemSize(24)
          .onSelect(index => {
            const target = this.indexerFloorCompIndex[index]
            if (target !== undefined) {
              this.selectedFloorIndex = index
              this.scroller.scrollToIndex(target, false, ScrollAlign.START)
              this.scheduleSample()
            }
          })
          .onTouch(e => {
            e.stopPropagation()
          })
      }
      if (this.showBottomLoading != 0) {
        Row() {
          LoadingIcon({ iconSize: 64 })
        }
        .alignItems(VerticalAlign.Top)
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .position({ top: '100%' })
        .transition(TransitionEffect.OPACITY.animation({ duration: AniSpeed.ms120 }))
        .translate({ y: this.showBottomLoading * -BOTTOM_LOADING_AREA })
      }
    }.width('100%')
    .height('100%')
  }
}

@Builder
export function RegisterBuilder() {
  ThreadPostList()
}

export function openThreadPost(param: ThreadPostParam, pathStack: NavPathStack,
  motive?: ThreadOpenMotive, animated: boolean = true) {
  if (motive === undefined) {
    pushPage(pathStack, PageNameEnum.ThreadPostList, param, animated)
    return
  }
  param.openMotive = motive
  openOrJumpTo(pathStack, PageNameEnum.ThreadPostList, param, animated, (u: object) => {
    return genThreadPostViewKey(u as ThreadPostParam) == genThreadPostViewKey(param)
  })
}

// 已知目标页但不知道回帖数时，预估一个至少覆盖到目标页的回帖数，
// 使落地页能立即计算出不小于目标页的总页数并直接跳转，而无需先落在第1页等待接口回填
export function estimatedRepliesForPage(page: number, replies?: string): string {
  const known = parseInt(replies ?? '0') || 0
  const minForPage = (Math.max(page, 1) - 1) * POST_PER_PAGE + 1
  return String(Math.max(known, minForPage))
}

export function openThreadPostByLink(href: string,
  pathStack: NavPathStack, onFailed: () => void, subject = '', replies?: string, sourceTid?: string,
  fallbackToBrowser = false, failedMessage = '') {
  href = ObsoleteDomain.replace(href)
  if (isS1RedirectPostLink(href)) {
    const param: ThreadRedirectParam = {
      href: href,
      subject: subject,
      replies: replies,
      sourceTid: sourceTid,
      fallbackToBrowser: fallbackToBrowser,
      failedMessage: failedMessage
    }
    openThreadRedirect(pathStack, param)
    return
  }
  if (DomainRegex.test(href)) {
    const weblink = resolveS1WebLink(href)
    if (weblink) {
      const sameThread = sourceTid == undefined || sourceTid == weblink.tid
      const param: ThreadPostParam = {
        tid: weblink.tid,
        jumpToPage: weblink.page,
        subject: sameThread ? subject : undefined,
        replies: estimatedRepliesForPage(weblink.page, sameThread ? replies : undefined),
        jumpToPidWithHighlight: true,
        authorid: weblink.authorId
      }
      openThreadPost(param, pathStack)
      return
    }
  }
  onFailed()
}
