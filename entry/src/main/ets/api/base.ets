export enum URL {
  DOMAIN = 'stage1st.com',
  DOMAIN_APP = 'app.stage1st.com',
  DOMAIN_WEB = 'stage1st.com',
  WEB_BASE = 'https://stage1st.com/2b/',
  APP_BASE = 'https://stage1st.com/2b/api/app/',
  BASE = 'https://stage1st.com/2b/api/mobile/',
  FORUM_GROUP = 'index.php?module=forumindex&version=1',
  FORUM_THREAD_LIST = 'index.php?module=forumdisplay&version=4&filter=typeid',
  THREAD_POST_LIST = 'index.php?module=viewthread&version=1&ppp=40',
  THREAD_POST_LIST_V4 = 'index.php?module=viewthread&version=4&ppp=40',
  USER_SPACE = 'index.php?module=profile&version=1',
  USER_SPACE_LINK = 'home.php?mod=space&uid=',
  USER_FORUM_WEB = 'home.php?mod=space&do=thread&from=space&view=me',
  LOGIN = 'index.php?module=login&loginsubmit=yes&loginfield=auto&cookietime=2592000&version=1',
  SMILY_HOST_A = 'https://static.stage1st.com/image/smiley/',
  SMILY_HOST_B = 'https://stage1st.com/2b/static/image/',
  AVATAR_BASE = 'https://avatar.stage1st.com/',
  LOGIN_IN_WEB = 'member.php?mod=logging&action=login&mobile=2',
  PROFILE_WEB = 'home.php',
  REDIRECT_TO_POST = 'forum.php?mod=redirect&goto=findpost',
  FAVLIST = 'index.php?module=myfavthread&version=1',
  FAV_ADD = 'index.php?module=favthread&favoritesubmit=yes&version=1',
  FAV_REMOVE = 'index.php?module=favthread&deletesubmit=true&op=delete',
  RATING_GET = 'forum.php?mod=misc&action=viewratings&inajax=1',
  RATING_QUOTA = 'forum.php?mod=misc&action=rate&infloat=yes&handlekey=rate&inajax=1&ajaxtarget=fwin_content_rate',
  RATING_ACTION = 'forum.php?mod=misc&action=rate&ratesubmit=yes&infloat=yes&inajax=1',
  VOTE_ACTION = 'forum.php?mod=misc&action=votepoll&pollsubmit=yes&quickforward=yes&inajax=1',
  VOTE_VIEW_USER = 'forum.php?mod=misc&action=viewvote&infloat=yes&handlekey=viewvote&inajax=1&ajaxtarget=fwin_content_viewvote',
  POST_EDIT_WEB = 'forum.php?mod=post&action=edit',
  POST_EDIT_ACTION = 'forum.php?mod=post&action=edit&editsubmit=yes&inajax=yes&wysiwyg=1&delete=0',
  VOTE_INFO_APP = 'poll/poll',
  LOGIN_APP = 'user/login',
  THREAD_POST_APP = 'thread/page',
  // USER_SIGN_APP = 'user/sign',
  SMILY_LIST = 'data/cache/common_smilies_var.js?PT0',
  ATTACHMENT_UPLOAD = 'misc.php?mod=swfupload&action=swfupload&operation=upload',
  IMAGELIST_VIEW = 'forum.php?mod=ajax&action=imagelist&inajax=1&type=single',
  ATTACHMENT_DELETE = 'forum.php?mod=ajax&action=deleteattach&inajax=yes',
  REPLY_WEB = 'forum.php?mod=post&action=reply&inajax=yes',
  REPLY_ACTION = 'index.php?module=sendreply&replysubmit=yes',
  SEARCH_WEB = 'search.php?searchsubmit=yes&version=1',
  FRIEND_WEB = 'home.php?mod=space&do=friend&from=space&view=me',
  NEW_THREAD_WEB = 'forum.php?mod=post&action=newthread',
  NEW_THREAD_ACTION = 'index.php?module=newthread&extra=&topicsubmit=yes',
  PM_LIST = 'index.php?module=mypm&filter=privatepm&version=1',
  PM_DETAIL = 'index.php?module=mypm&subop=view&version=1',
  NEW_PM_ACTION = 'index.php?module=sendpm&pmsubmit=true',
  NOTELIST = 'index.php?module=mynotelist&view=mypost&type=post&version=3',
  NOTELIST_RATE = 'index.php?module=mynotelist&view=mypost&type=rate&version=3',
  BLOCKLIST_WEB = 'home.php?mod=space&do=friend&view=blacklist',
  BLOCK_ACTION = 'home.php?mod=spacecp&ac=friend&op=blacklist',
  DARKROOM = 'forum.php?mod=misc&action=showdarkroom&ajaxdata=json',
  ATTENDANCE_WEB = 'study_daily_attendance-daily_attendance.html?inajax=1&version=1',
  CHECKIN_PAGE = 'muanyun_053-muanyun_053.html?mobile=no',
  CHECKIN_ACTION = 'plugin.php?id=muanyun_053&op=checkin',
  ATTACHMENT_DOWNLOAD = 'forum.php?mod=attachment&aid=',
  REPORT_POST = 'misc.php?mod=report&inajax=1'
}

export const APP_RELEASE_INFO = 'https://gitee.com/api/v5/repos/rI6tL9/S1-Orange/contents/latest_version'
export const GITHUB_RELEASE_PAGE = 'https://github.com/wly5556/S1-Orange/releases'

export const DomainRegex = new RegExp(`^https:\/\/(?:[^\/]*\.)?${URL.DOMAIN.replaceAll('.','\.')}(?:\/.*)?$`)

export const SMILY_RELATIVE_PREFIX = 'static/image/smiley/'

/** 表情相对路径：static/image/smiley/face2017/253.png → face2017/253.png */
export function smilyPathOf(src: string): string | undefined {
  const url = src.trim()
  if (!url.startsWith(SMILY_RELATIVE_PREFIX)) {
    return undefined
  }
  let path = url.slice(SMILY_RELATIVE_PREFIX.length)
  const end = path.search(/[?#]/)
  if (end >= 0) {
    path = path.slice(0, end)
  }
  return path.length > 0 ? path : undefined
}

export function smilyAbsoluteUrl(src: string): string {
  const path = smilyPathOf(src)
  return path != undefined ? URL.SMILY_HOST_B + 'smiley/' + path : src
}
