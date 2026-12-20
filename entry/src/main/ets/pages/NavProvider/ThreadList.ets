import request from '../../api/request'
import { URL } from '../../api/base'
import { ThreadList, ThreadtypeRecord } from '../../api/model/threadList'
import wrapper from '../../api/wrapper'
import { ForumInfo } from '../../api/model/forumGroup'
import { SwipePageLoadingIcon, SwipePageViewer } from '../../common/component/SwipePageViewer'
import { OuterScroller } from '../../common/component/OuterScroller'
import { TitleBar } from '../../common/component/TitleBar'
import { common } from '@kit.AbilityKit'
import {
  AniSpeed,
  AppearDisappearAni,
  ClickDarkenEffect,
  HeavyClickEffect,
  OpacityTransition
} from '../../common/Animation'
import { openThreadPost, ThreadOpenMotive, ThreadPostParam } from '../NavDest/ThreadPostList'
import { Event } from '../../common/Events'
import { unescapeAll } from '../../common/XmlParser'
import { BottomSafeArea } from '../../common/component/BottomSafeArea'
import { contentTextColor } from '../../common/component/preference/TextColorPref'
import { AppThemeColor } from '../../common/theme/basic/basic'
import { PageSlider } from '../../common/component/PageSlider'
import { PreferenceManager } from '../../config/UserConfig'
import { ForumThreadDisplayOrder } from '../../api/model/thread'
import { QueryThreadReplyCount } from '../../common/dataStore/HistoryData'
import { openWriteReply, WriteReplyMode, WriteReplyParam } from '../NavDest/WriteReply'
import { BLOCK_USER_LIST_STATE } from '../../common/dataStore/BlockUser'
import { PreferenceState } from './NavigationPage'
import { FontSizeEnum } from '../../common/fontSize/FontSizeEnum'
import { openInBrowser } from '../../common/WantUitl'
import { ReloadController } from '../../common/BasicDataSource'
import { CacheWaitHint, PageLoadGuard } from '../../common/PageLoad'
import { PropKey } from '../../common/Constants'
import { TabBarSelector } from '../../common/component/TabBarSelector'
import { LengthUnit } from '@ohos.arkui.node'
import { setThreadTypeNameMap } from '../../common/ForumUtil'
import { Recommend, RecommendExposureItem } from '../../common/recommend/RecommendManager'

export const THREAD_PER_PAGE = 50

const CACHE_HINT_EDGE_WIDTH = 28

function cacheHintGradient(bgColor: ResourceColor | undefined): Array<[ResourceColor, number]> {
  const opaque: ResourceColor = bgColor ?? Color.Transparent
  let faded: ResourceColor = Color.Transparent
  if (typeof opaque == 'string' && opaque.charAt(0) == '#') {
    if (opaque.length == 9) {
      faded = '#00' + opaque.substring(3)
    } else if (opaque.length == 7) {
      faded = '#00' + opaque.substring(1)
    }
  }
  return [[faded, 0], [opaque, 1]]
}

interface ThreadTypeItemViewData {
  typeid: string,
  name: string
}

interface ThreadListItemViewData {
  subject: string,
  replies: string,
  typeName: string,
  fid: string,
  typeid: string,
  tid: string,
  uid: string,
  readperm: number
}

@Component
export struct ThreadListView {
  context = getContext(this) as common.UIAbilityContext
  @Consume @Watch('onForumInfoUpdate') forumInfo?: ForumInfo
  @Consume(PropKey.pathStack) pathStack: NavPathStack
  @Consume appTheme: AppThemeColor
  @Consume appState: PreferenceState
  @State threadTypes: ThreadTypeItemViewData[] = [{
    typeid: "",
    name: "全部"
  }]
  @Provide threadTypeFilter: string = ""
  @Provide threadReadAccess: number = 0
  @Provide forumId: string = ""
  @Provide sublist: ForumInfo[] = []
  @Provide recommendPinned: RecommendExposureItem[] = []
  @State currentPage: number = 1
  @State displayPage: number = 1
  @State totalPage: number = 1
  @State jumpToPage: number = -1
  @State pullToRefreshEnabled: boolean = true
  @Provide cacheWaitingPages: Set<number> = new Set
  @StorageProp(PropKey.userId) @Watch('onAccountUpdate') uid?: string = undefined
  loadingIcon?: SwipePageLoadingIcon
  reloadCtrl: ReloadController = new ReloadController()

  onForumInfoUpdate() {
    this.forumId = this.forumInfo?.fid || ""
    let threadCount: number
    if (this.forumInfo?.threadcount) {
      threadCount = parseInt(this.forumInfo?.threadcount || '0')
    } else {
      threadCount = parseInt(this.forumInfo?.threads || '0')
    }
    this.totalPage = Math.ceil(threadCount / THREAD_PER_PAGE)
  }

  processThreadTypes(threadTypesData: ThreadtypeRecord) {
    let types = Object.keys(threadTypesData)
    if (types.length + 1 == this.threadTypes.length) {
      return
    }
    types.forEach(tid => {
      this.threadTypes.push({
        typeid: tid,
        name: threadTypesData[tid]
      })
    })
  }

  onAccountUpdate() {
    this.reloadCtrl.reload()
    this.loadReadAccess()
  }

  loadReadAccess() {
    PreferenceManager.readonly(conf => {
      this.threadReadAccess = conf.readaccess
    })
  }

  aboutToAppear(): void {
    this.onForumInfoUpdate()
    this.context.eventHub.on(Event.ThreadTypesInit, (v: ThreadtypeRecord): void => this.processThreadTypes(v))
    this.loadReadAccess()
  }

  aboutToDisappear(): void {
    Recommend.closeBatch()
    this.recommendPinned = []
  }

  @Builder
  threadPageContent(page: number, index: number, loadingIcon: SwipePageLoadingIcon) {
    ThreadListPage({
      pageToLoad: page,
      loadingIcon
    })
  }

  @Builder
  sublistMenu() {
    Menu() {
      MenuItemGroup({ header: '前往子板块' }) {
        ForEach(this.sublist, (item: ForumInfo) => {
          MenuItem({
            content: item.name
          }).onClick(e => {
            this.forumInfo = item
            setTimeout(() => this.reloadCtrl.reload())
          })
        })
      }
    }
  }

  build() {
    OuterScroller({
      onEnterAndLeaveTop: atTop => this.pullToRefreshEnabled = atTop
    }) {
      TitleBar({
        titleContent: `${this.forumInfo?.name || ""}`,
        clickLeftButton: () => {
          this.forumInfo = undefined
        },
        menu: [{
          value: '从浏览器中打开',
          action: () => {
            openInBrowser(this.context, URL.WEB_BASE + `forum-${this.forumId}-${this.currentPage}.html`)
          }
        }, {
          value: '前往指定帖子',
          action: () => {
            this.context.eventHub.emit(Event.OpenGotoThreadDialog)
          }
        }]
      }) {
        if (this.sublist.length > 0) {
          Stack() {
            Image($r('app.media.satellite_map')).width(28).height(28)
              .fillColor(this.appTheme.titleBarFont)
          }
          .width(50)
          .height(50)
          .clickEffect(HeavyClickEffect)
          .bindMenu(this.sublistMenu)
          .transition(TransitionEffect.OPACITY.animation({ duration: 100 }))
        }
        Stack() {
          Image($r('app.media.square_and_pencil')).width(24).height(24)
            .fillColor(this.appTheme.titleBarFont)
        }
        .width(50)
        .height(50)
        .clickEffect(HeavyClickEffect)
        .transition(TransitionEffect.OPACITY.animation({ duration: 100 }))
        .onClick(() => {
          const param: WriteReplyParam = {
            defaultTransition: true,
            tid: '',
            subjectToReply: '',
            fid: this.forumInfo?.fid || '0',
            mode: WriteReplyMode.NEW_THREAD
          }
          openWriteReply(this.pathStack, param, () => {
          })
        })

        PageSlider({
          pageIndex: this.currentPage,
          totalPage: this.totalPage,
          doJump: page => {
            this.jumpToPage = page
          },
          hideTotal: true
        })
      }

      if (this.threadTypes.length > 1) {
        Stack({ alignContent: Alignment.End }) {
          Column() {
            TabBarSelector({
              names: this.threadTypes.map(v => v.name),
              showIndicator: true,
              bgColor: this.appTheme.backgroundSecondary,
              onAnimationStart: (index, target) => {
                if (this.threadTypes[target]) {
                  this.threadTypeFilter = this.threadTypes[target].typeid
                  this.reloadCtrl.reload()
                }
                return true
              }
            })
          }
          .width('100%')

          if (this.cacheWaitingPages.has(this.currentPage)) {
            Row() {
              Column()
                .width(CACHE_HINT_EDGE_WIDTH)
                .height('100%')
                .linearGradient({
                  angle: 90,
                  colors: cacheHintGradient(this.appTheme.backgroundSecondary)
                })
              Row() {
                Text('仍在等待数据\n当前内容来自缓存')
                  .fontSize(FontSizeEnum[this.appState.fontSize].vp12)
                  .fontColor(this.appTheme.fontSecondary)
                  .textAlign(TextAlign.End)
              }
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ left: 6, right: 12 })
              .backgroundColor(this.appTheme.backgroundSecondary)
            }
            .height('100%')
            .hitTestBehavior(HitTestMode.None)
            .transition(TransitionEffect.OPACITY.animation({ duration: 100 }))
          }
        }
        .width('100%')
        .height(Math.max(56, FontSizeEnum[this.appState.fontSize].vp56))
      }
      SwipePageViewer({
        enablePullToRefresh: this.pullToRefreshEnabled,
        currentPage: this.currentPage,
        contentBuilder: this.threadPageContent,
        jumpToPage: this.jumpToPage,
        reloadCtrl: this.reloadCtrl,
        maxPage: this.totalPage
      })
    }
  }
}

@Component({ freezeWhenInactive: true })
@Reusable
struct ThreadListPage {
  @Consume appTheme: AppThemeColor
  @Consume @Watch('onAppStateChange') appState: PreferenceState
  @Consume forumInfo?: ForumInfo
  context = getContext(this) as common.UIAbilityContext
  clickEffectModifier: AttributeModifier<CommonAttribute> = new ClickDarkenEffect()
  loadGuard: PageLoadGuard = new PageLoadGuard()
  @Consume cacheWaitingPages: Set<number>
  waitHint: CacheWaitHint = new CacheWaitHint((waiting: boolean): void => {
    if (waiting) {
      this.cacheWaitingPages.add(this.pageToLoad)
    } else {
      this.cacheWaitingPages.delete(this.pageToLoad)
    }
  })
  @Prop @Watch('requestPageData') pageToLoad: number
  @Consume @Watch('requestPageData') dataControlCounter: number
  @Consume threadTypeFilter: string
  @Consume forumId: string
  @Consume sublist: ForumInfo[]
  @Consume threadReadAccess: number
  @State threadList: ThreadListItemViewData[] = []
  @State displayList: ThreadListItemViewData[] = []
  @State dataLoading: boolean = false
  @State threadNewReplyCount: Map<string, string> = new Map
  @Consume @Watch('onRecommendPinnedUpdate') recommendPinned: RecommendExposureItem[]
  threadTypeNames: Map<string, string> = new Map()
  @Consume(PropKey.pathStack) pathStack: NavPathStack
  loadingIcon?: SwipePageLoadingIcon
  @StorageProp(BLOCK_USER_LIST_STATE) blockList: Set<string> = new Set

  onAppStateChange() {
    if (!this.appState.recommendEnabled && this.recommendPinned.length > 0) {
      this.recommendPinned = []
    }
  }

  private onThreadViewed = (tid: string, total: number): void => {
    const item = this.displayList.find(thread => thread.tid == tid)
    if (item) {
      this.updateNewCount(tid, Number(item.replies), total)
    }
  }

  private updateNewCount(tid: string, replies: number, viewed: number): void {
    const count = Math.max(0, replies + 1 - viewed)
    if (Number.isFinite(count) && this.threadNewReplyCount.get(tid) !== String(count)) {
      this.threadNewReplyCount.set(tid, String(count))
    }
  }

  aboutToAppear(): void {
    this.context.eventHub.on(Event.ThreadViewed, this.onThreadViewed)
    this.requestPageData()
  }

  aboutToReuse(): void {
    if (this.loadGuard.shouldLoad(this.generatePageKey())) {
      this.threadList = []
      this.displayList = []
    }
    this.requestPageData()
  }

  aboutToDisappear(): void {
    this.context.eventHub.off(Event.ThreadViewed, this.onThreadViewed)
    this.waitHint.end()
  }

  generatePageKey() {
    return `${this.pageToLoad},${this.dataControlCounter},${this.threadTypeFilter}`
  }

  recommendContextKey() {
    return `${this.forumId},${this.dataControlCounter},${this.threadTypeFilter}`
  }

  onRecommendPinnedUpdate() {
    this.recommendPinned.forEach(p => {
      if (p.viewedReply !== undefined) {
        this.updateNewCount(p.tid, p.replies, p.viewedReply)
      }
    })
    this.rebuildDisplayList()
  }

  rebuildDisplayList() {
    if (this.pageToLoad != 1 || this.recommendPinned.length == 0) {
      this.displayList = this.threadList
      return
    }
    const pinnedTids: Set<string> = new Set()
    this.recommendPinned.forEach(p => pinnedTids.add(p.tid))
    const pinnedItems: ThreadListItemViewData[] = this.recommendPinned.map(p => {
      const view: ThreadListItemViewData = {
        subject: p.subject,
        replies: p.replies.toString(),
        typeName: this.threadTypeNames.get(p.typeid) || '',
        fid: p.fid,
        typeid: p.typeid,
        tid: p.tid,
        uid: p.uid,
        readperm: p.readperm
      }
      return view
    })
    this.displayList = pinnedItems.concat(this.threadList.filter(t => !pinnedTids.has(t.tid)))
  }

  isRecommended(tid: string): boolean {
    for (let i = 0; i < this.recommendPinned.length; i++) {
      if (this.recommendPinned[i].tid == tid) {
        return true
      }
    }
    return false
  }

  async processThreadList(v: wrapper<ThreadList>) {
    const forumFid = v.Variables.forum.fid
    if (this.forumInfo && v.Variables.forum.threadcount != this.forumInfo?.threadcount) {
      this.forumInfo.threadcount = v.Variables.forum.threadcount
    }
    if (this.sublist.length != v.Variables.sublist.length) {
      this.sublist = v.Variables.sublist
    }
    if (this.pageToLoad == 1) {
      let showTopList: boolean = true
      await PreferenceManager.readonly(conf => showTopList = conf.show_top_thread)
      if (!showTopList) {
        v.Variables.forum_threadlist =
          v.Variables.forum_threadlist.filter(v => v.displayorder != ForumThreadDisplayOrder.top)
      }
    }
    let threadTypeNameMap = v.Variables.threadtypes.types
    this.context.eventHub.emit(Event.ThreadTypesInit, threadTypeNameMap)
    const threadTypeMap: Map<string, string> = new Map()
    Object.keys(threadTypeNameMap).forEach(typeid => {
      threadTypeMap.set(typeid, threadTypeNameMap[typeid])
    })
    this.threadTypeNames = threadTypeMap
    const threadTypeForumMap: Map<string, Map<string, string>> = new Map()
    threadTypeForumMap.set(v.Variables.forum.fid, threadTypeMap)
    setThreadTypeNameMap(threadTypeForumMap)
    let viewData = v.Variables.forum_threadlist.map(v => {
      let readAccess = parseInt(v.readperm)
      readAccess = isNaN(readAccess) ? 0 : readAccess
      let t: ThreadListItemViewData = {
        subject: unescapeAll(v.subject),
        replies: v.replies,
        typeName: threadTypeNameMap[v.typeid] || '',
        fid: v.fid || forumFid,
        typeid: v.typeid,
        tid: v.tid,
        uid: v.authorid,
        readperm: readAccess
      }
      return t
    })
    if (this.threadList.length > 0) {
      const tidSet: Set<string> = new Set()
      this.threadList.forEach(t => tidSet.add(t.tid))
      if (viewData.filter(t => tidSet.has(t.tid)).length > THREAD_PER_PAGE * 0.1) {
        animateTo({ duration: AniSpeed.ms200, curve: Curve.EaseInOut }, () => {
          this.threadList = viewData
          this.rebuildDisplayList()
        })
      } else {
        this.threadList = viewData
        this.rebuildDisplayList()
      }
    } else {
      this.threadList = viewData
      this.rebuildDisplayList()
    }
    this.loadingIcon?.hide(this.pageToLoad)
    this.dataLoading = false
    QueryThreadReplyCount(v.Variables.forum_threadlist.map(v => parseInt(v.tid))).then(viewedThread => {
      const threadWithReplyCount = new Set<string>()
      v.Variables.forum_threadlist.forEach(v => {
        if (viewedThread[v.tid]) {
          this.updateNewCount(v.tid, Number(v.replies), viewedThread[v.tid])
          threadWithReplyCount.add(v.tid)
        }
      })
      for (const tid of this.threadNewReplyCount.keys()) {
        if (!threadWithReplyCount.has(tid) && !this.isRecommended(tid)) {
          this.threadNewReplyCount.delete(tid)
        }
      }
      if (this.forumId != '27') {
        const exposureItems: RecommendExposureItem[] = v.Variables.forum_threadlist.map(v => {
          let readperm = parseInt(v.readperm)
          readperm = isNaN(readperm) ? 0 : readperm
          const item: RecommendExposureItem = {
            tid: v.tid,
            fid: v.fid || forumFid,
            typeid: v.typeid,
            subject: unescapeAll(v.subject),
            message: v.message ? unescapeAll(v.message) : '',
            replyMessages: v.reply ? v.reply.slice(0, 3).map(r => r.message ? unescapeAll(r.message) : '') : [],
            replies: parseInt(v.replies) || 0,
            displayOrder: v.displayorder,
            viewedReply: viewedThread[v.tid],
            uid: v.authorid,
            readperm: readperm
          }
          return item
        })
        if (this.pageToLoad <= 2) {
          Recommend.onThreadListExposure(this.pageToLoad, this.recommendContextKey(), exposureItems)
            .then(pinned => {
              this.recommendPinned = pinned
            })
        }
      }
    })
    return v
  }

  requestPageData() {
    const session = this.loadGuard.begin(this.generatePageKey())
    if (session === undefined) {
      this.loadingIcon?.hide(this.pageToLoad)
      return
    }
    this.loadingIcon?.show(this.pageToLoad)
    if (this.pageToLoad == 1 && this.recommendPinned.length > 0) {
      this.recommendPinned = []
    }
    this.dataLoading = true
    let requestPageIndex = this.pageToLoad.toString()
    const pageAtRequest = this.pageToLoad
    session.join(
      (): Promise<wrapper<ThreadList>> =>
        new request<wrapper<ThreadList>>(URL.FORUM_THREAD_LIST)
          .param('fid', this.forumId)
          .param('page', requestPageIndex)
          .param('typeid', this.threadTypeFilter)
          .param('tpp', THREAD_PER_PAGE.toString())
          .cache((v): void => {
            this.waitHint.begin()
            this.processThreadList(v)
          }, this.threadList.length > 0)
          .get())
      .then((v): Promise<wrapper<ThreadList>> => {
        if (this.pageToLoad == pageAtRequest) {
          return this.processThreadList(v)
        }
        return Promise.resolve(v)
      })
      .catch(() => {
        this.dataLoading = false
        this.loadingIcon?.hide(this.pageToLoad)
      })
      .finally((): void => this.waitHint.end())
  }

  build() {
    Stack() {
      Column() {
        Repeat(this.displayList)
          .each(threadInfo => {
            Stack({ alignContent: Alignment.BottomEnd }) {
              Row() {
                Column() {
                  if (this.isRecommended(threadInfo.item.tid)) {
                    Column()
                      .width(3)
                      .height(14)
                      .borderRadius(2)
                      .backgroundColor(this.appTheme.fontEmphasize)
                      .transition(OpacityTransition)
                  }
                }
                .width(6)

                Text() {
                  if (threadInfo.item.typeName.length > 0) {
                    Span(`[${threadInfo.item.typeName}] `)
                      .fontSize(FontSizeEnum[this.appState.fontSize].vp14)
                  }
                  Span(threadInfo.item.subject)
                  if (threadInfo.item.readperm) {
                    Span(` [阅读权限${threadInfo.item.readperm}] `)
                      .fontSize(FontSizeEnum[this.appState.fontSize].vp13)
                  }
                  if (this.blockList.has(threadInfo.item.uid)) {
                    Span(` [在黑名单中] `)
                      .fontSize(FontSizeEnum[this.appState.fontSize].vp13)
                  }
                  Span('   ' + threadInfo.item.replies)
                    .fontColor(this.appTheme.fontEmphasize)
                  if (this.threadNewReplyCount.has(threadInfo.item.tid)) {
                    Span(` (+${this.threadNewReplyCount.get(threadInfo.item.tid)})`)
                      .fontColor(this.appTheme.fontEmphasize).transition(OpacityTransition)
                  }
                }.fontSize(FontSizeEnum[this.appState.fontSize].vp16)
                .fontColor(contentTextColor(this.appState, this.appTheme.isDark))
                .lineSpacing({
                  value: this.appState.contentLineSpace,
                  unit: LengthUnit.VP
                })
                .layoutWeight(1)
                .padding({
                  left: 12,
                  right: 18,
                  top: this.appState.threadItemGap,
                  bottom: this.appState.threadItemGap
                })
              }
              .enabled(this.threadReadAccess >= threadInfo.item.readperm)
              .opacity(this.threadReadAccess >= threadInfo.item.readperm && !this.blockList.has(threadInfo.item.uid) ?
                1 : 0.6)
              .height('auto')
              .width('100%')
              .geometryTransition('thread_item' + this.pageToLoad + '_' + threadInfo.item.tid, { follow: true })
              .transition(AppearDisappearAni)
              .attributeModifier(this.clickEffectModifier)
              .clickEffect({
                level: ClickEffectLevel.MIDDLE,
                scale: 0.9
              })
              .gesture(LongPressGesture().onAction(e => {
                Recommend.onThreadClick(threadInfo.item.tid)
                const param: ThreadPostParam = {
                  tid: threadInfo.item.tid,
                  fid: threadInfo.item.fid,
                  typeid: threadInfo.item.typeid,
                  jumpToPage: -1,
                  subject: threadInfo.item.subject,
                  replies: String(Number(threadInfo.item.replies) + 1),
                }
                openThreadPost(param, this.pathStack, ThreadOpenMotive.LastPage)
              }))
              .onClick(e => {
                Recommend.onThreadClick(threadInfo.item.tid)
                const param: ThreadPostParam = {
                  tid: threadInfo.item.tid,
                  fid: threadInfo.item.fid,
                  typeid: threadInfo.item.typeid,
                  subject: threadInfo.item.subject,
                  replies: String(Number(threadInfo.item.replies) + 1),
                }
                openThreadPost(param, this.pathStack, ThreadOpenMotive.Content)
              })
            }
            .height('auto')
            .width('100%')

            if (this.pageToLoad == 1 && threadInfo.index == this.recommendPinned.length - 1) {
              Text('∧  你可能感兴趣')
                .fontSize(FontSizeEnum[this.appState.fontSize].vp13)
                .fontColor(this.appTheme.fontSecondary)
                .width('90%')
                .padding({ bottom: 2 })
                .transition(OpacityTransition)
                .textAlign(TextAlign.End)
              Divider()
                .opacity(0.4)
                .transition(OpacityTransition)
            }
          })
          .key(item => item.tid + item.replies)
        BottomSafeArea()
      }.opacity(this.dataLoading ? 0.6 : 1)
      .animation({ duration: AniSpeed.ms120 })
      .constraintSize({
        minHeight: '100%'
      })
    }
  }
}
