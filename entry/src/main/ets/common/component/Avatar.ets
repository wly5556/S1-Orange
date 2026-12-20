import { PropKey } from '../Constants'
import { ImageKnife, ImageKnifeComponent, ImageKnifeOption } from '@ohos/imageknife'
import { URL } from '../../api/base'
import { taskpool } from '@kit.ArkTS'
import { AvatarTtlDay } from './preference/AvatarCachePref'
import { PreferenceManager } from '../../config/UserConfig'
import { readJson, writeJson } from '../dataStore/JsonPersist'
import { ReloadController } from '../BasicDataSource'
import { waitFor } from '../AwaitUtil'
import { AniSpeed, SpringCurve } from '../Animation'

let cacheMap: Map<string, CacheInfo> = new Map()
const expiredUid: string[] = []

enum AvatarType {
  NO_AVATAR = '0',
  CACHED = '1'
}

interface CacheInfo {
  date: number,
  type: AvatarType
}

function putCacheInfo(uid: string, type: AvatarType) {
  if (!cacheMap.has(uid)) {
    cacheMap.set(uid, {
      date: Date.now(),
      type: type
    })
  }
}

export function avatarPath(uid: string): string {
  const uidStr = uid.padStart(9, '0');
  return `${URL.AVATAR_BASE}${uidStr.slice(0, 3)}/${uidStr.slice(3, 5)}/${uidStr.slice(5,
    7)}/${uidStr.slice(7)}_avatar_big.jpg`;
}


export async function saveAvatarCacheState() {
  const record: Record<string, CacheInfo> = {}
  cacheMap.forEach((v, k) => {
    record[k] = v
  })
  writeJson<Record<string, CacheInfo>>('avatar', 'avatarCache', record)
}

export function initAvatarCacheState() {
  readJson<Record<string, CacheInfo>>('avatar', 'avatarCache').then(file => {
    try {
      if (file == null) {
        return
      }
      const data = Object.entries<CacheInfo>(file)
      PreferenceManager.readonly(conf => {
        const cacheTTL = AvatarTtlDay[conf.avatar_cache_ttl]
        const expireDate = Date.now() - cacheTTL * 24 * 60 * 60 * 1000
        const map = new Map<string, CacheInfo>(
          data
            .filter(v => {
              const alive = v[1].date > expireDate
              if (!alive) {
                expiredUid.push(v[0])
              }
              return alive
            })
        )
        cacheMap = map
      })
    } catch (e) {
    }
  })
}

@Component
export struct Avatar {
  @StorageProp(PropKey.autoLoadImages) @Watch('policyChanged') autoLoadImages: boolean = false
  @State option?: ImageKnifeOption = undefined
  private visible: boolean = false
  @State hideDefaultAvatar: boolean = false
  @Prop @Watch('uidChanged') uid: string = ''
  avatarSize: number = 40
  @Prop square: boolean = false
  transitionIndex: string = ''
  reloadCtrl: ReloadController = new ReloadController()
  onMissingChanged?: (missing: boolean) => void
  avatarLoaded: (url: string) => void = () => {
  }

  aboutToAppear(): void {
    this.reloadCtrl.reload = (): void => {
      this.reloadAvatar()
    }
  }

  uidChanged(): void {
    this.hideDefaultAvatar = false
    this.option = undefined
    if (this.visible) {
      this.loadAvatar()
    }
  }

  policyChanged(): void {
    if (this.visible && !this.hideDefaultAvatar) {
      this.loadAvatar()
    }
  }

  private async reloadAvatar(): Promise<void> {
    const uid = this.uid
    if (!uid) {
      return
    }
    this.option = undefined
    this.hideDefaultAvatar = false
    if (cacheMap.get(uid)?.type == AvatarType.CACHED) {
      const knife = ImageKnife.getInstance()
      const url = avatarPath(uid)
      knife.removeMemoryCache(url)
      knife.removeFileCache(url)
    }
    cacheMap.delete(uid)
    await waitFor(50)
    if (uid == this.uid) {
      this.loadAvatar(true)
    }
  }

  private loadAvatar(requested: boolean = false): void {
    const uid = this.uid
    if (!uid || cacheMap.get(uid)?.type == AvatarType.NO_AVATAR) {
      return
    }
    const url = avatarPath(uid)
    const option = new ImageKnifeOption()
    option.loadSrc = url
    option.objectFit = ImageFit.Cover
    option.priority = taskpool.Priority.LOW
    option.onlyRetrieveFromCache = !this.autoLoadImages && !requested
    option.onLoadListener = {
      onLoadSuccess: () => {
        if (this.option === option) {
          this.hideDefaultAvatar = true
          this.avatarLoaded(url)
          putCacheInfo(uid, AvatarType.CACHED)
        }
      },
      onLoadFailed: (err: string) => {
        if (this.option !== option) {
          return
        }
        if (!option.onlyRetrieveFromCache && err.includes('404')) {
          putCacheInfo(uid, AvatarType.NO_AVATAR)
          this.onMissingChanged?.(false)
        } else if (!this.autoLoadImages) {
          this.onMissingChanged?.(true)
        }
      }
    }
    this.option = option
  }

  build() {
    Stack() {
      if (this.option) {
        ImageKnifeComponent({ imageKnifeOption: this.option })
          .height(this.avatarSize)
          .width(this.avatarSize)
          .opacity(this.hideDefaultAvatar ? 1 : 0)
          .animation({ duration: AniSpeed.ms120 })
          .draggable(false)
      }
      if (!this.hideDefaultAvatar) {
        Image($r("app.media.avatar_base"))
          .height(this.avatarSize)
          .width(this.avatarSize)
          .transition(TransitionEffect.OPACITY.animation({ duration: AniSpeed.ms120 }))
          .draggable(false)
      }
    }
    .onVisibleAreaChange([0.02, 1], (_, ratio) => {
      this.visible = ratio > 0
      if (this.visible && !this.option) {
        this.loadAvatar()
      } else if (!this.visible && !this.hideDefaultAvatar && this.option?.onlyRetrieveFromCache) {
        this.option = undefined
      }
    })
    .borderRadius(this.square ? 4 : this.avatarSize / 2)
    .animation(SpringCurve)
    .clip(true)
    .geometryTransition(this.transitionIndex ? 'avatar_component' + this.uid + this.transitionIndex : undefined,
      { follow: true })
  }
}

export function removeExpiredAvatar() {
  const knife: ImageKnife = ImageKnife.getInstance()
  expiredUid.forEach((uid): void => knife.removeFileCache(avatarPath(uid)))
  expiredUid.splice(0, expiredUid.length)
}

export function clearAvatarCache() {
  for (let k of cacheMap.keys()) {
    if (cacheMap.get(k)?.type == AvatarType.CACHED) {
      cacheMap.delete(k)
    }
  }
}