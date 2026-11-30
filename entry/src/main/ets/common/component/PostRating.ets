import { URL } from '../../api/base'
import request from '../../api/request'
import { openPostRatingDetail, PostRatingDetailParam, PostRatingPopData } from '../../pages/NavDest/PostRatingDetail'
import { openUserSpace, UserSpaceParam } from '../../pages/NavDest/UserSpace'
import { PreferenceState } from '../../pages/NavProvider/NavigationPage'
import { AniSpeed } from '../Animation'
import { PropKey } from '../Constants'
import { blockUserList } from '../dataStore/BlockUser'
import { FontSizeEnum } from '../fontSize/FontSizeEnum'
import { AppThemeColor } from '../theme/basic/basic'
import { Avatar } from './Avatar'

export const POST_RATING_SLICE_SIZE = 10

@Component
export struct PostRating {
  @Consume(PropKey.pathStack) pathStack: NavPathStack
  pid: string = ''
  tid: string = ''
  @State rating: Rating[] = []
  @State totalRating: number = 0
  @State userCount: number = 0
  @Consume appTheme: AppThemeColor
  @Consume appState: PreferenceState
  compTransitionId = 'PostRating'

  aboutToAppear(): void {
    this.reload()
  }

  async reload(force = false) {
    const apply = (rating: ThreadRatingInfo): void => {
      this.rating = rating.rating
      this.totalRating = rating.totalRating
      this.userCount = rating.userCount
    }
    apply(await requestRating(this.pid, this.tid, force, apply))
  }

  build() {
    if (this.userCount > 0) {
      PostRatingPanel({
        appTheme: this.appTheme,
        appState: this.appState,
        userCount: this.userCount,
        totalRating: this.totalRating,
        rating: this.rating,
        transitionIndex: this.compTransitionId,
        maxItem: POST_RATING_SLICE_SIZE,
        seeMoreButton: true,
        context: this.getUIContext(),
        pathStack: this.pathStack,
        seeMore: () => {
          const param: PostRatingDetailParam = {
            rating: this.rating,
            pid: this.pid,
            tid: this.tid,
            userCount: this.userCount,
            totalRating: this.totalRating,
            transitionId: this.compTransitionId
          }
          openPostRatingDetail(this.pathStack, param, (data: PopInfo) => {
            if ((data.result as PostRatingPopData).ratingChanged) {
              this.reload(true)
            }
          })
        }
      })
    }
  }
}


export interface PostRatingPanelData {
  appTheme: AppThemeColor,
  appState: PreferenceState,
  userCount: number,
  totalRating: number,
  rating: Rating[],
  maxItem?: number,
  seeMoreButton?: boolean,
  seeMore?: () => void,
  transitionIndex: string,
  avatarTransitionPrefix?: string,
  context: UIContext,
  pathStack: NavPathStack
}

function ratingAvatarTransitionKey(index: number, data: PostRatingPanelData): string {
  return 'avatar' + index + (data.avatarTransitionPrefix ?? data.transitionIndex)
}

@Builder
export function PostRatingPanel(data: PostRatingPanelData) {
  Column({ space: 8 }) {
    Row({ space: 12 }) {
      Image($r('app.media.message_on_message'))
        .width(FontSizeEnum[data.appState.fontSize].vp24)
        .height(FontSizeEnum[data.appState.fontSize].vp24)
        .fillColor(data.appTheme.themeColorDarken)
      Blank()
      Row({ space: 4 }) {
        Image($r('app.media.person_2'))
          .width(FontSizeEnum[data.appState.fontSize].vp16)
          .height(FontSizeEnum[data.appState.fontSize].vp16)
          .fillColor(data.appTheme.fontPrimary)
        Text(`${data.userCount}`).fontSize(FontSizeEnum[data.appState.fontSize].vp16)
      }.opacity(0.6).margin({ left: 8, right: 8 })
      Row({ space: 4 }) {
        Image($r('app.media.goose'))
          .width(FontSizeEnum[data.appState.fontSize].vp16)
          .height(FontSizeEnum[data.appState.fontSize].vp16)
          .fillColor(data.appTheme.fontPrimary)
        Text(`${data.totalRating >= 0 ? '+' : ''}${data.totalRating}`)
          .fontSize(FontSizeEnum[data.appState.fontSize].vp16)
      }.opacity(0.6).margin({ left: 8, right: 8 })
      if (data.seeMoreButton) {
        Text('查看全部')
          .opacity(0.7)
          .fontColor(data.appTheme.fontEmphasize)
          .onClick(data.seeMore)
          .fontSize(FontSizeEnum[data.appState.fontSize].vp16)
      }
    }.width('100%')

    ForEach(data.rating, (item: Rating, index: number) => {
      if (!data.maxItem || index < data.maxItem) {
        Row() {
          Row({ space: 12 }) {
            Avatar({
              uid: item.uid,
              avatarSize: FontSizeEnum[data.appState.fontSize].vp22,
              transitionIndex: ratingAvatarTransitionKey(index, data)
            })
            Text(item.username).width('25%').ratingText(FontSizeEnum[data.appState.fontSize].vp13).maxLines(1)
            Text(item.count).width('10%').ratingText(FontSizeEnum[data.appState.fontSize].vp13).maxLines(1)
          }.onClick(e => {
            const userSpaceParam: UserSpaceParam = {
              uid: item.uid,
              username: item.username,
              avatarTransitionIndex: ratingAvatarTransitionKey(index, data)
            }
            openUserSpace(userSpaceParam, data.pathStack)
          }).constraintSize({
            minHeight: FontSizeEnum[data.appState.fontSize].vp22
          })

          Text(blockUserList[item.uid] ? '[已被屏蔽]' : item.comment)
            .layoutWeight(1)
            .ratingText(FontSizeEnum[data.appState.fontSize].vp13)
            .constraintSize({
              minHeight: FontSizeEnum[data.appState.fontSize].vp22
            })
        }.width('100%').alignItems(VerticalAlign.Top)
      }
    }, (item: Rating) => item.uid)
  }.margin({ top: 12 })
  .geometryTransition(data.transitionIndex, { follow: true })
  .alignSelf(ItemAlign.End)
  .transition(TransitionEffect.OPACITY.animation({ duration: AniSpeed.ms120 }))
}

@Extend(Text)
function ratingText(fontSize: number) {
  .fontSize(fontSize).opacity(0.7)
}

export interface Rating {
  count: string,
  uid: string,
  username: string,
  datetime: string,
  comment: string
}

const regex =
  /<tr>\s*<td>战斗力 (\+\d+|-\d+) 鹅<\/td>\s*<td><a href="space-uid-(\d+)\.html">([^<]+)<\/a><\/td>\s*<td>([^<]+)<\/td>\s*<td>([^<]*)<\/td>\s*<\/tr>/g

function extractRating(str: string) {
  let match: RegExpExecArray | null
  const result: Rating[] = []
  while ((match = regex.exec(str)) !== null) {
    result.push({
      count: match[1],
      uid: match[2],
      username: match[3],
      datetime: match[4],
      comment: match[5] || ''
    })
  }
  return result
}

export interface ThreadRatingInfo {
  rating: Rating[],
  totalRating: number,
  userCount: number
}

function parseRating(htmlStr: string): ThreadRatingInfo {
  const result: ThreadRatingInfo = {
    rating: extractRating(htmlStr),
    totalRating: 0,
    userCount: 0
  }

  result.rating.forEach(r => {
    if (!isNaN(parseInt(r.count))) {
      result.totalRating += parseInt(r.count)
    }
  })
  result.userCount = result.rating.length
  return result
}

/**
 * @param force 跳过本地缓存读取（不做缓存预渲染），仅用网络结果并覆盖缓存
 * @param onCached 命中本地缓存时的回调，用于先渲染缓存、再由网络结果刷新
 */
export async function requestRating(pid: string, tid: string, force = false,
  onCached?: (rating: ThreadRatingInfo) => void): Promise<ThreadRatingInfo> {
  const htmlStr = await new request<string>(URL.RATING_GET, URL.WEB_BASE)
    .param('pid', pid)
    .param('tid', tid)
    .toText()
    .cache((v): void => {
      const preview = parseRating(v)
      if (onCached && preview.userCount > 0) {
        onCached(preview)
      }
    }, force)
    .get()
  return parseRating(htmlStr)
}