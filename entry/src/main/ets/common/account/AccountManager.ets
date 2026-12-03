import { URL } from '../../api/base'
import { LoginResult as LoginResponse } from '../../api/model/login'
import request, {
  clearAppToken,
  clearFormHash,
  clearUserCookie,
  clearUserNotice,
  setAppToken,
  setFormHash,
  setUserCookie
} from '../../api/request'
import wrapper, { wrapperApp } from '../../api/wrapper'
import { PreferenceManager } from '../../config/UserConfig'
import { createOrUpdateAsset, queryAsset, removeAsset } from '../AssetStore'
import { clearThreadViewHistory, HistoryDbSetUser } from '../dataStore/HistoryData'
import Account from '../../api/model/account'
import { rcp } from '@kit.RemoteCommunicationKit'
import { LoginResultApp } from '../../api/model/app/login'
import { BlockListSetUser, clearBlockList } from '../dataStore/BlockUser'
import { promptAction } from '@kit.ArkUI'
import { clearDraft, DraftDbSetUser } from '../dataStore/DraftData'
import { waitFor } from '../AwaitUtil'
import { Event } from '../Events'
import { PropKey } from '../Constants'
import { ApiCacheSetUser, clearApiCache } from '../dataStore/ApiCacheData'
import { Recommend } from '../recommend/RecommendManager'
// import json from '@ohos.util.json'

export enum LoginResult {
  SUCCEED,
  INVALID,
  STRIKE
}

class AssetAlias {
  prefix: string
  static list: AssetAlias[] = []

  constructor(prefix: string) {
    this.prefix = prefix
    AssetAlias.list.push(this)
  }

  get(str: string) {
    return this.prefix + ',' + str
  }
}

const cookieAssetAlias = new AssetAlias('userTokenAsset')
const appTokenAssetAlias = new AssetAlias('userAppTokenAsset')
const formhashAssetAlias = new AssetAlias('userFormhashAsset')

export interface AccountAssetSnapshot {
  cookie?: string
  appToken?: string
  formhash?: string
}

export type AccountAssetsSnapshot = Record<string, AccountAssetSnapshot>

export async function login(username: string, password: string, questionid?: number,
  answer?: string): Promise<LoginResult> {
  let loginData: rcp.RequestContent
  if (questionid != undefined) {
    loginData = {
      username,
      password,
      questionid,
      answer
    }
  } else {
    loginData = {
      username,
      password,
    }
  }
  const req: request<wrapper<LoginResponse>> = new request(URL.LOGIN)
  const v: wrapper<LoginResponse> = await req.withoutCookie().post(loginData)
  const webLoginResult = await handleLoginResponse(v, JSON.stringify(req.getCookie()))
  if (webLoginResult != LoginResult.SUCCEED) {
    return webLoginResult
  }
  const appLoginResult = await new request<wrapperApp<LoginResultApp>>(URL.LOGIN_APP, URL.APP_BASE)
    .ensureJSON()
    .post(loginData)
    .then(handleAppLoginResponse)
  if (appLoginResult == LoginResult.SUCCEED) {
    PreferenceManager.modify(conf => {
      if (conf.account_list[v.Variables.member_uid] == undefined) {
        conf.account_list[v.Variables.member_uid] = {
          name: v.Variables.member_username,
          lastSign: 0
        }
      }
    }).then(async (): Promise<void> => {
      switchAccount(v.Variables.member_uid)
    })
    return LoginResult.SUCCEED
  }
  return appLoginResult
}

export async function exportAccountAssets(uidList: string[]): Promise<AccountAssetsSnapshot> {
  const result: AccountAssetsSnapshot = {}
  for (const uid of uidList) {
    const item: AccountAssetSnapshot = {}
    const cookie = await queryAsset(cookieAssetAlias.get(uid))
    const appToken = await queryAsset(appTokenAssetAlias.get(uid))
    const formhash = await queryAsset(formhashAssetAlias.get(uid))
    if (cookie && cookie.length > 0) {
      item.cookie = cookie[0]
    }
    if (appToken && appToken.length > 0) {
      item.appToken = appToken[0]
    }
    if (formhash && formhash.length > 0) {
      item.formhash = formhash[0]
    }
    if (item.cookie != undefined || item.appToken != undefined || item.formhash != undefined) {
      result[uid] = item
    }
  }
  return result
}

export async function restoreAccountAssets(uidListToClear: string[], assets: AccountAssetsSnapshot) {
  for (const uid of uidListToClear) {
    for (const alias of AssetAlias.list) {
      await removeAsset(alias.get(uid))
    }
  }
  const uidList = Object.keys(assets)
  for (const uid of uidList) {
    const item = assets[uid]
    if (item.cookie != undefined) {
      await createOrUpdateAsset(cookieAssetAlias.get(uid), item.cookie)
    }
    if (item.appToken != undefined) {
      await createOrUpdateAsset(appTokenAssetAlias.get(uid), item.appToken)
    }
    if (item.formhash != undefined) {
      await createOrUpdateAsset(formhashAssetAlias.get(uid), item.formhash)
    }
  }
}

async function handleAppLoginResponse(v: wrapperApp<LoginResultApp>) {
  if (v.success) {
    await createOrUpdateAsset(appTokenAssetAlias.get(v.data.uid), v.data.sid)
    return LoginResult.SUCCEED
  }
  return LoginResult.INVALID
}

async function handleLoginResponse(v: wrapper<LoginResponse>, cookie: string) {
  if (v.Variables.auth && v.Variables.member_uid && v.Variables.member_uid.length > 0) {
    await createOrUpdateAsset(cookieAssetAlias.get(v.Variables.member_uid), cookie)
    await createOrUpdateAsset(formhashAssetAlias.get(v.Variables.member_uid), v.Variables.formhash)
    return LoginResult.SUCCEED
  } else if (v.Message.messageval == 'login_strike') {
    return LoginResult.STRIKE
  }
  return LoginResult.INVALID
}

/** 人机验证刷新后的整组 cookie 写回当前账号资产 */
export async function persistCurrentCookie(cookie: object) {
  let uid: string = ''
  await PreferenceManager.readonly(conf => {
    uid = conf.user_uid
  })
  if (uid.length == 0) {
    return
  }
  await createOrUpdateAsset(cookieAssetAlias.get(uid), JSON.stringify(cookie))
}

function clearAccountState() {
  clearUserCookie()
  clearFormHash()
  clearAppToken()
  clearUserNotice()
}

export async function removeAccount(uidToRemove: string) {
  await PreferenceManager.modify(conf => {
    if (conf.account_list[uidToRemove] != undefined) {
      const accountList = conf.account_list
      conf.account_list = {}
      Object.keys(accountList).forEach(u => {
        if (u != uidToRemove) {
          conf.account_list[u] = accountList[u]
        }
      })
    }
  })
  clearThreadViewHistory(uidToRemove)
  clearDraft(uidToRemove)
  clearBlockList(uidToRemove)
  clearApiCache(uidToRemove)
  AssetAlias.list.forEach((v): Promise<void> => removeAsset(v.get(uidToRemove)))
}

export async function logout() {
  clearAccountState()
  await PreferenceManager.modify(conf => {
    conf.user_name = ''
    conf.user_uid = ''
  })
  AppStorage.setOrCreate<string>(PropKey.userId, '')
  initAccountManager()
}

export async function accountInvalid() {
  PreferenceManager.readonly(conf => {
    if (conf.user_uid) {
      promptAction.showToast({
        message: '当前登陆状态失效，请重新登录'
      })
      logout()
      getContext().eventHub.emit(Event.OpenLoginDialog)
    }
  })
}

export async function switchAccount(uid: string) {
  let switched: boolean = false
  clearAccountState()
  await PreferenceManager.modify(conf => {
    if (conf.account_list[uid] != undefined) {
      conf.user_name = conf.account_list[uid].name
      conf.user_uid = uid
      switched = true
    }
  })
  if (switched) {
    initAccountManager()
    await restoreAccountPromise
  }
}

let restoreAccountFinished: () => void = () => {
}
let restoreAccountPromise: Promise<void>

function accountPromiseReset() {
  restoreAccountPromise = new Promise(resolve => restoreAccountFinished = async () => {
    await PreferenceManager.readonly(async conf => {
      await HistoryDbSetUser(conf.user_uid)
      await DraftDbSetUser(conf.user_uid)
      await BlockListSetUser(conf.user_uid)
      await ApiCacheSetUser(conf.user_uid)
      Recommend.setUser(conf.user_uid)
      AppStorage.setOrCreate<string>(PropKey.userId, conf.user_uid)
    })
    resolve()
  })
}

accountPromiseReset()

export function initAccountManager() {
  accountPromiseReset()
  PreferenceManager.readonly((conf): Promise<void> => (async () => {
    if (conf.user_uid && conf.user_uid.length > 0) {
      const cookie = await queryAsset(cookieAssetAlias.get(conf.user_uid))
      const appToken = await queryAsset(appTokenAssetAlias.get(conf.user_uid))
      const formhash = await queryAsset(formhashAssetAlias.get(conf.user_uid))
      if (cookie && cookie.length > 0 && appToken && appToken.length > 0 && formhash && formhash.length > 0) {
        setUserCookie(JSON.parse(cookie[0]))
        setAppToken(appToken[0])
        setFormHash(formhash[0])
        try {
          const account = await new request<wrapper<Account>>(URL.FORUM_GROUP).timeout(3000).get()
          setFormHash(account.Variables.formhash)
          await createOrUpdateAsset(formhashAssetAlias.get(conf.user_uid), account.Variables.formhash)
          await PreferenceManager.modify(conf => {
            const readaccess = parseInt(account.Variables.readaccess)
            conf.readaccess = isNaN(readaccess) ? 0 : readaccess
          })
        } catch (e) {
          promptAction.showToast({
            message: '连接网络超时'
          })
        }
      }
    }
  })().finally(() => restoreAccountFinished()))
}

// 插件页对无 UA 的 plugin.php 请求会返回 503，签到相关请求统一带上桌面 UA
const CHECKIN_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
const CHECKIN_FORMHASH_PATTERN = /name="formhash" value="([^"]+)"/
const CHECKIN_MESSAGE_PATTERN = /muanyun-053-message-text">([\s\S]*?)<\/div>/
const CHECKIN_DUPLICATE_PATTERN = /已经签到/
const CHECKIN_TOAST_DURATION = 2500

interface CheckinResult {
  done: boolean
  duplicated: boolean
  message: string
}

function emptyCheckinResult(): CheckinResult {
  return { done: false, duplicated: false, message: '' }
}

async function queryCheckinFormhash(cookie: Object): Promise<string> {
  const html = await new request<string>(URL.CHECKIN_PAGE, URL.WEB_BASE)
    .header('User-Agent', CHECKIN_UA)
    .overrideCookie(cookie)
    .timeout(8000)
    .toText()
    .get()
  const matched = html.match(CHECKIN_FORMHASH_PATTERN)
  return matched ? matched[1] : ''
}

async function checkinAccount(uid: string): Promise<CheckinResult> {
  const cookieAsset = await queryAsset(cookieAssetAlias.get(uid))
  if (!cookieAsset || cookieAsset.length == 0 || cookieAsset[0].length == 0) {
    return emptyCheckinResult()
  }
  const cookie = JSON.parse(cookieAsset[0]) as Object
  try {
    let formhash = await queryCheckinFormhash(cookie)
    if (formhash.length == 0) {
      return emptyCheckinResult()
    }
    let html = await new request<string>(URL.CHECKIN_ACTION, URL.WEB_BASE)
      .header('User-Agent', CHECKIN_UA)
      .overrideCookie(cookie)
      .timeout(8000)
      .toText()
      .post({ 'formhash': formhash, 'checkinsubmit': '1' })
    if (html.includes('invalid_request')) {
      // formhash 失效时重新取一次再试
      formhash = await queryCheckinFormhash(cookie)
      if (formhash.length == 0) {
        return emptyCheckinResult()
      }
      html = await new request<string>(URL.CHECKIN_ACTION, URL.WEB_BASE)
        .header('User-Agent', CHECKIN_UA)
        .overrideCookie(cookie)
        .timeout(8000)
        .toText()
        .post({ 'formhash': formhash, 'checkinsubmit': '1' })
    }
    const matched = html.match(CHECKIN_MESSAGE_PATTERN)
    if (matched) {
      const message = matched[1].replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim()
      const duplicated = CHECKIN_DUPLICATE_PATTERN.test(message)
      const done = duplicated || message.includes('签到成功')
      return { done, duplicated, message }
    }
    return emptyCheckinResult()
  } catch (e) {
    return emptyCheckinResult()
  }
}

let dailySigning = false

export async function dailySign() {
  if (dailySigning) {
    return
  }
  dailySigning = true
  try {
    const now = new Date()
    const todayAtMidnight = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 0, 0, 0, 0)
    let uid: string = ''
    let accountName: string = ''
    let signedToday: boolean = true
    await PreferenceManager.readonly(conf => {
      uid = conf.user_uid
      const user = conf.account_list[uid]
      if (user == undefined) {
        return
      }
      accountName = user.name
      signedToday = user.lastSign != undefined && user.lastSign >= todayAtMidnight.getTime()
    })
    if (uid.length == 0 || signedToday) {
      return
    }
    const result = await checkinAccount(uid)
    // 重复签到（如已在其他设备签过）静默处理，不提示
    if (result.message.length > 0 && !result.duplicated) {
      promptAction.showToast({
        message: `${accountName}: ${result.message}`,
        duration: CHECKIN_TOAST_DURATION
      })
    }
    if (result.done) {
      // 记录本次签到所在自然日，保证每个自然日只签到一次
      await PreferenceManager.modify(conf => {
        if (conf.account_list[uid] != undefined) {
          conf.account_list[uid].lastSign = todayAtMidnight.getTime()
        }
      })
    }
  } finally {
    dailySigning = false
  }
}
