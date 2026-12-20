import { ConfigurationConstant } from '@kit.AbilityKit'

export enum ImageCacheSizeLevel {
  mb64 = 0,
  mb128 = 1,
  mb256 = 2,
  mb512 = 3
}

export enum ImageLoadMode {
  manual = 0,
  wifi = 1,
  always = 2
}

export enum AvatarTtlLevel {
  perDay = 0,
  perWeek = 1,
  perMonth = 2
}

export enum ThemeIndex {
  light = 0,
  tea = 1,
  amber = 2,
  blue = 3,
  green = 4,
  purple = 5,
  custom = 6
}

/**
 * @deprecated 换成按倍率缩放
 */
export enum FontSizeIndex {
  xs = 0,
  small = 1,
  medium = 2,
  large = 3,
  xl = 4
}

export enum FontSizeOverride {
  none = 0,
  ignoreSmall = 1,
  ignoreAll = 2
}

export enum HiddenPostDisplay {
  hidden = 0,
  visible = 1,
  visibleWithoutHiddenReason = 2
}

export enum ForumSortMode {
  byReplyCount = 0,
  custom = 1
}

/**
 * 应用版本检查的间隔
 */
export enum UpdateCheckInterval {
  monthly = 0,
  weekly = 1,
  never = 2,
  everyStart = 3
}

/**
 * 跟手弹窗的启用范围：从不 / 仅双栏显示时 / 总是
 */
export enum FollowHandDialogMode {
  never = 0,
  splitOnly = 1,
  always = 2
}

/**
 * 当帖文指定了文本颜色时的处理方式
 */
export enum PostColorMode {
  showPostColor = 0,
  ignorePostColor = 1
}

/**
 * 帖内图片以瀑布流呈现的列数：不使用 / 2 列 / 3 列 / 4 列
 */
export enum PostImageWaterfall {
  off = 0,
  twoColumns = 1,
  threeColumns = 2,
  fourColumns = 3
}

export const WaterfallColumnCount: number[] = []
WaterfallColumnCount[PostImageWaterfall.off] = 0
WaterfallColumnCount[PostImageWaterfall.twoColumns] = 2
WaterfallColumnCount[PostImageWaterfall.threeColumns] = 3
WaterfallColumnCount[PostImageWaterfall.fourColumns] = 4

export const DEFAULT_TEXT_COLOR_LIGHT = '#CE000000'
export const DEFAULT_TEXT_COLOR_DARK = '#BDFDFDFD'

export const FollowHandDialogDesc: string[] = []
FollowHandDialogDesc[FollowHandDialogMode.never] = '弹窗位置总是固定，符合肌肉记忆'
FollowHandDialogDesc[FollowHandDialogMode.splitOnly] = '双栏模式下，部分弹窗会在更接近操作位置的地方出现'
FollowHandDialogDesc[FollowHandDialogMode.always] = '部分弹窗会在更接近操作位置的地方出现'

export interface UserAccount {
  name: string
  lastSign: number
}

/**
 * 推荐偏好：0 仅新帖子 … 4 完全看过的帖子，2 为居中（不调整后处理）
 */
export const RecommendPrefDesc: string[] = [
  '仅推荐新帖子',
  '偏向推荐新帖子',
  '根据你的浏览行为确定',
  '偏向推荐看过的帖子',
  '完全推荐看过的帖子'
]

export class ApplicationConfig {
  version = '4'
  account_list: Record<string, UserAccount> = {}
  user_name: string = ''
  user_uid: string = ''
  image_cache_size: ImageCacheSizeLevel = ImageCacheSizeLevel.mb256
  image_load_mode: ImageLoadMode = ImageLoadMode.always
  avatar_cache_ttl: AvatarTtlLevel = AvatarTtlLevel.perWeek
  theme: ThemeIndex = ThemeIndex.tea
  dark_mode_follow_system: boolean = true
  light_dark_mode_prefer: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
  post_copyable: boolean = true
  post_alphabet_indexer: boolean = true
  show_top_thread: boolean = true
  readaccess: number = 0
  show_credit: boolean = false
  font_size: number = 16
  font_size_override: FontSizeOverride = FontSizeOverride.none
  dark_mode_content_color_adjust: boolean = true
  text_color_light: string = DEFAULT_TEXT_COLOR_LIGHT
  text_color_dark: string = DEFAULT_TEXT_COLOR_DARK
  post_color_mode: PostColorMode = PostColorMode.showPostColor
  post_image_waterfall_portrait: PostImageWaterfall = PostImageWaterfall.off
  post_image_waterfall_landscape: PostImageWaterfall = PostImageWaterfall.off
  post_image_waterfall_min_count: number = 2
  hidden_post_display: HiddenPostDisplay = HiddenPostDisplay.hidden
  image_upload_service: number = 0
  split_mode_portrait: boolean = true
  split_mode_landscape: boolean = true
  follow_hand_dialog: FollowHandDialogMode = FollowHandDialogMode.splitOnly
  first_run: boolean = true
  post_signature: boolean = false
  post_signature_device_info: boolean = false
  thread_item_gap: number = 9
  content_line_space: number = 8
  view_history_show_date: boolean = true
  ani_speed_ratio: number = 1
  update_check_interval: UpdateCheckInterval = UpdateCheckInterval.monthly
  update_last_check: number = 0
  update_latest_version_info: string = ''
  update_show_new_version: boolean = false
  long_screenshot_expand_rating: boolean = false
  forum_sort_mode: ForumSortMode = ForumSortMode.byReplyCount
  forum_display_order: string[] = []
  forum_hidden: string[] = []
  custom_theme_colours: Record<string, string> = {}
  ask_ai_include_quoted: boolean = true
  ask_ai_include_main: boolean = true
  rating_notify_author: boolean = false
  ask_ai_include_previous: boolean = false
  recommend_enabled: boolean = false
  recommend_top_k: number = 5
  recommend_pref: number = 2
  custom_loading_icon_rotate: boolean = true
  custom_loading_icon_scale_top: number = 0.85
  custom_loading_icon_scale_other: number = 1
}

export const defaultApplicationConfig = new ApplicationConfig()
