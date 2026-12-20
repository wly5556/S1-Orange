import { minuteClock } from '../../common/MinuteClock'
import { BottomSafeArea } from '../../common/component/BottomSafeArea'
import { OuterScroller } from '../../common/component/OuterScroller'
import { TitleBar } from '../../common/component/TitleBar'
import { AppThemeColor } from '../../common/theme/basic/basic'
import { PageNameEnum } from '../PageNameEnum'
import { openOrJumpTo } from '../SingletonPage'
import request from '../../api/request'
import { common } from '@kit.AbilityKit'
import { PageIndexDataSource, SwipePageLoadingIcon, SwipePageViewer } from '../../common/component/SwipePageViewer'
import { PageSlider } from '../../common/component/PageSlider'
import wrapper from '../../api/wrapper'
import { URL } from '../../api/base'
import { PreferenceManager } from '../../config/UserConfig'
import { ErrorTips } from '../../common/component/ErrorTips'
import { SpringCurve } from '../../common/Animation'
import { MyNote, Note } from '../../api/model/note'
import { formatRelativeTime } from '../../common/TimeFormat'
import { Avatar } from '../../common/component/Avatar'
import { unescapeXml } from '../../common/XmlParser'
import { openThreadPostByLink } from './ThreadPostList'
import { PreferenceState } from '../NavProvider/NavigationPage'
import { FontSizeEnum } from '../../common/fontSize/FontSizeEnum'
import { ReloadController } from '../../common/BasicDataSource'
import { PropKey } from '../../common/Constants'

@Component
export struct NoteList {
  pathStack: NavPathStack = new NavPathStack()
  @Consume appTheme: AppThemeColor
  @Consume appState: PreferenceState
  dataSource: PageIndexDataSource = new PageIndexDataSource(0)
  context = getContext(this) as common.UIAbilityContext
  reloadCtrl: ReloadController = new ReloadController()
  @Provide('postTotalPage') postTotalPage: number = 1
  @State jumpToPage: number = -1
  @State currentPage: number = 1
  @Provide('rateTotalPage') rateTotalPage: number = 1
  @State rateJumpToPage: number = -1
  @State ratePage: number = 1
  @State showRate: boolean = false
  @State pullToRefreshEnabled: boolean = true
  @StorageProp(PropKey.userId) @Watch('onAccountUpdate') uid?: string = undefined

  onAccountUpdate() {
    this.reloadCtrl.reload()
  }

  popBack() {
    this.pathStack.pop()
  }

  aboutToAppear(): void {
    PreferenceManager.readonly(conf => {
      this.uid = conf.user_uid
    })
  }

  @Builder
  postContentBuilder(page: number, index: number, loadingIcon: SwipePageLoadingIcon) {
    SingleNotePage({
      pageToLoad: page,
      loadingIcon,
      url: URL.NOTELIST,
      isRate: false
    })
  }

  @Builder
  rateContentBuilder(page: number, index: number, loadingIcon: SwipePageLoadingIcon) {
    SingleNotePage({
      pageToLoad: page,
      loadingIcon,
      url: URL.NOTELIST_RATE,
      isRate: true
    })
  }

  build() {
    NavDestination() {
      OuterScroller({
        onEnterAndLeaveTop: atTop => this.pullToRefreshEnabled = atTop
      }) {
        TitleBar({
          clickLeftButton: () => {
            this.popBack()
          },
          menu: [{
            value: '刷新',
            action: () => this.reloadCtrl.reload()
          }]
        }) {
          Select([{ value: '回复提醒' }, { value: '评分提醒' }])
            .selected(this.showRate ? 1 : 0)
            .value(this.showRate ? '评分提醒' : '回复提醒')
            .height(50)
            .font({ size: FontSizeEnum[this.appState.fontSize].vp18, weight: FontWeight.Medium })
            .fontColor(this.appTheme.titleBarFont)
            .onSelect((index: number) => {
              this.showRate = index == 1
            })

          Blank()

          PageSlider({
            pageIndex: this.showRate ? this.ratePage : this.currentPage,
            totalPage: this.showRate ? this.rateTotalPage : this.postTotalPage,
            doJump: page => {
              if (this.showRate) {
                this.rateJumpToPage = page
              } else {
                this.jumpToPage = page
              }
            }
          })
        }

        if (this.uid) {
          if (this.showRate) {
            SwipePageViewer({
              enablePullToRefresh: this.pullToRefreshEnabled,
              currentPage: $ratePage,
              contentBuilder: this.rateContentBuilder,
              reloadCtrl: this.reloadCtrl,
              jumpToPage: $rateJumpToPage,
              maxPage: this.rateTotalPage,
              cacheCount: 0
            }).backgroundColor(this.appTheme.backgroundSecondary)
          } else {
            SwipePageViewer({
              enablePullToRefresh: this.pullToRefreshEnabled,
              currentPage: $currentPage,
              contentBuilder: this.postContentBuilder,
              reloadCtrl: this.reloadCtrl,
              jumpToPage: $jumpToPage,
              maxPage: this.postTotalPage,
              cacheCount: 0
            }).backgroundColor(this.appTheme.backgroundSecondary)
          }
        } else {
          Column() {
            ErrorTips('请先登录')
          }.backgroundColor(this.appTheme.backgroundSecondary)
          .width('100%')
          .height('100%')
        }
      }
    }.hideTitleBar(true)
    .onReady((context: NavDestinationContext) => {
      this.pathStack = context.pathStack
    }).onBackPressed(() => {
      this.popBack()
      return true
    })
  }
}

interface NoteItemVM {
  id: string
  new: string
  author: string
  authorid: string
  reason: string
  subject: string
  url: string
  datetime: Date
}

@Component
struct SingleNotePage {
  @Consume(PropKey.pathStack) pathStack: NavPathStack
  @Consume @Watch('requestPostData') dataControlCounter: number
  pageToLoad: number = 1
  loadingIcon?: SwipePageLoadingIcon
  @Consume('postTotalPage') postTotalPage: number
  @Consume('rateTotalPage') rateTotalPage: number
  url: string = URL.NOTELIST
  isRate: boolean = false
  @Consume appState: PreferenceState
  @State noteItem: NoteItemVM[] = []
  @State datetime: Record<string, string> = {}
  private refreshDate = (): void => this.updateDatetime()

  aboutToAppear(): void {
    this.requestPostData()
    minuteClock.subscribe(this.refreshDate)
  }

  aboutToDisappear(): void {
    minuteClock.unsubscribe(this.refreshDate)
  }

  updateDatetime() {
    this.datetime = {}
    const now = new Date()
    this.noteItem.forEach(note => {
      this.datetime[note.id] = formatRelativeTime(now, note.datetime)
    })
  }

  requestPostData() {
    this.loadingIcon?.show(this.pageToLoad)
    new request<wrapper<MyNote>>(this.url)
      .param('page', this.pageToLoad.toString())
      .get()
      .then(v => {
        if (v.Variables && v.Variables.list != null && v.Variables.count != null && v.Variables.perpage != null) {
          animateTo(SpringCurve, () => {
            const total = Math.ceil(parseInt(v.Variables.count!) / parseInt(v.Variables.perpage!))
            if (this.isRate) {
              this.rateTotalPage = total
            } else {
              this.postTotalPage = total
            }
            this.noteItem = v.Variables.list!.map(note => {
              const item = extractNoteItem(note)

              const itemVM: NoteItemVM = {
                id: note.id,
                authorid: note.notevar?.actoruid ?? note.authorid,
                author: note.notevar?.actorusername ?? note.author ?? '',
                new: note.new,
                reason: item.reason,
                subject: item.subject,
                url: item.url,
                datetime: new Date(parseInt(note.dateline) * 1000)
              }
              return itemVM
            })
            this.updateDatetime()
          })
        } else {
          this.noteItem = []
          if (this.isRate) {
            this.rateTotalPage = 1
          } else {
            this.postTotalPage = 1
          }
        }
        this.loadingIcon?.hide(this.pageToLoad)
      })
  }

  @Builder
  noteHeader(item: NoteItemVM) {
    Row({ space: 6 }) {
      Avatar({
        avatarSize: 24,
        uid: item.authorid
      })
      Text(item.author)
        .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
      Text(item.reason).opacity(.6)
        .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }.alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      ForEach(this.noteItem, (item: NoteItemVM, compIndex: number) => {
        Column() {
          if (item.new != '0') {
            Badge({
              style: {},
              value: 'New',
            }) {
              this.noteHeader(item)
            }.width('90%')
          } else {
            this.noteHeader(item)
          }

          Text(item.subject)
            .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
            .padding(12)
          Text(this.datetime[item.id])
            .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
            .alignSelf(ItemAlign.End)
            .opacity(.6)
        }.alignItems(HorizontalAlign.Start)
        .width("100%")
        .padding(12)
        .onClick(() => {
          openThreadPostByLink(URL.WEB_BASE + item.url, this.pathStack, () => {
          }, item.subject)
        })

        if (compIndex != this.noteItem.length - 1) {
          Divider()
        }

      }, (item: NoteItemVM, compIndex: number) => item.id)
      BottomSafeArea()
    }.constraintSize({
      minHeight: '100%'
    })
    .alignItems(HorizontalAlign.Start)
  }
}


@Builder
export function RegisterBuilder() {
  NoteList()
}

export function openNoteList(pathStack: NavPathStack) {
  openOrJumpTo(pathStack, PageNameEnum.NoteList)
}

interface NoteItem {
  reason: string,
  subject: string,
  url: string
}

function extractNoteItem(note: Note): NoteItem {
  if (note.notevar != undefined) {
    // 回复：<a>回复人</a> 回复了您的帖子 <a href="...">标题</a>
    const match = /<a.*?>.*?<\/a>\s*([^<]+)\s*<a href="([^"]*)".*?>(.*?)<\/a>.*/.exec(note.note)
    if (match && match.length >= 4) {
      return {
        reason: match[1],
        url: match[2],
        subject: unescapeXml(match[3])
      }
    }
    return {
      reason: '',
      url: '',
      subject: ''
    }
  }
  // 评分：您在主题 <a href="...">标题</a> 的帖子被 <a href="...">评分人</a> 评分 … <blockquote>理由</blockquote>
  // 与回复相反，第一个链接是帖子，第二个才是评分人
  const anchorRegex = /<a href="([^"]*)"[^>]*>(.*?)<\/a>/g
  const thread = anchorRegex.exec(note.note)
  if (thread == null) {
    return {
      reason: '',
      url: '',
      subject: ''
    }
  }
  const actor = anchorRegex.exec(note.note)
  const tail = note.note.substring(actor != null ? actor.index + actor[0].length : thread.index + thread[0].length)
  const reason = unescapeXml(tail
    .replace('<div class="quote"><blockquote>', ' · ')
    .replace('</blockquote></div>', '')
    .replace(/<[^>]+>/g, ''))
    .trim()
    .replace(/\s+/g, ' ')
  return {
    reason: reason,
    url: thread[1],
    subject: unescapeXml(thread[2])
  }
}