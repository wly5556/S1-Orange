import { CacheStrategy, ImageKnife, ImageKnifeOption } from '@ohos/imageknife'
import { PreferenceState } from '../../pages/NavProvider/NavigationPage'
import {
  deleteSmilyImageCache,
  getSmilyImageCache,
  putSmilyImageCache,
  SmilyImageCacheRow,
  SmilyImageType
} from '../dataStore/SmilyCache'
import { FontSizeEnum } from '../fontSize/FontSizeEnum'
import { arrayToString, stringToArray } from '../TextUtil'
import { image } from '@kit.ImageKit'
import { smilyPathOf, URL } from '../../api/base'
import { imageRequestHeaders } from '../net/ImageHeader'

const localSmilyCache: Map<string, PixelMap | string> = new Map()

/** 缓存 key 统一成无 host 的相对路径；后两个是旧版本按完整地址存的 key，用于兜底查找和迁移 */
function smilyCacheKeys(src: string): string[] {
  const path = smilyPathOf(src)
  if (path == undefined) {
    return [src]
  }
  return [path, URL.SMILY_HOST_B + 'smiley/' + path, URL.SMILY_HOST_A + path]
}

/** 表情的旧静态域名已停用，取图时换到主站同路径 */
function smilyFetchUrl(src: string): string {
  const path = smilyPathOf(src)
  if (path != undefined) {
    return URL.SMILY_HOST_B + 'smiley/' + path
  }
  if (src.startsWith(URL.SMILY_HOST_A)) {
    return URL.SMILY_HOST_B + 'smiley/' + src.slice(URL.SMILY_HOST_A.length)
  }
  return src
}

async function findSmilyCache(keys: string[]): Promise<SmilyImageCacheRow | undefined> {
  for (const key of keys) {
    const row = await getSmilyImageCache(key)
    if (row != undefined) {
      return row
    }
  }
  return undefined
}

/** 删除表情的文件缓存，用于清掉被当成图片存下的 WAF 挑战页 */
function dropSmilyFileCache(loadSrc: string): void {
  const knife = ImageKnife.getInstance()
  if (!knife.isFileCacheInit()) {
    return
  }
  knife.getFileCache().remove(knife.getEngineKeyImpl().generateFileKey(loadSrc))
}

function smilyRequestOption(src: string): ImageKnifeOption {
  const option = new ImageKnifeOption()
  option.loadSrc = src
  option.headerOption = imageRequestHeaders(src)
  return option
}

@Component
export struct ImageSmily {
  src: string = ''
  @State imageData: PixelMap | ResourceStr | undefined = undefined
  @Consume appState: PreferenceState

  aboutToAppear(): void {
    this.loadImage()
  }

  async loadImage() {
    if (this.src == '') {
      return
    }
    const cacheKeys = smilyCacheKeys(this.src)
    const cacheKey = cacheKeys[0]
    const memoryCache = localSmilyCache.get(cacheKey)
    let dbCache: SmilyImageCacheRow | undefined
    if (memoryCache != undefined) {
      let source = memoryCache
      setTimeout(() => this.imageData = source) // 如果不延迟设置imageData，会导致布局错误、显示不全
    } else if ((dbCache = await findSmilyCache(cacheKeys)) != undefined) {
      if (dbCache.type == SmilyImageType.PNG) {
        const imageSource = image.createImageSource(dbCache.data.buffer) // 传入data(Uint8Array)会创建失败返回undefined;需要传入data.buffer(ArrayBuffer)
        this.imageData = await imageSource.createPixelMap()
      } else if (dbCache.type == SmilyImageType.GIF) {
        const source = arrayToString(dbCache.data)
        if (!source.startsWith('data:image/')) {
          // 早期版本可能把 WAF 挑战页当成 GIF 存了进来，删掉重新取
          await deleteSmilyImageCache([dbCache.key])
          await this.loadFromFile(cacheKeys, cacheKey)
          return
        }
        this.imageData = source
      }
      localSmilyCache.set(cacheKey, this.imageData as (PixelMap | string))
      if (dbCache.key != cacheKey) {
        // 旧地址的缓存迁到无 host 的 key，之后可直接命中
        putSmilyImageCache({
          key: cacheKey,
          data: dbCache.data,
          type: dbCache.type
        })
        deleteSmilyImageCache(cacheKeys.slice(1))
      }
    } else {
      await this.loadFromFile(cacheKeys, cacheKey)
    }
  }

  private async loadFromFile(cacheKeys: string[], cacheKey: string): Promise<void> {
    const imageKnife = ImageKnife.getInstance()
    const fetchUrl = smilyFetchUrl(this.src)
    await imageKnife.preLoadCache(smilyRequestOption(fetchUrl))
    const fileCache = await imageKnife.getCacheImage(fetchUrl, CacheStrategy.File)
    const source = fileCache == undefined ? undefined : fileCache.source
    if (typeof source == 'string' && !source.startsWith('data:image/')) {
      dropSmilyFileCache(fetchUrl)
      await deleteSmilyImageCache(cacheKeys)
      return
    }
    if (source == undefined) {
      dropSmilyFileCache(fetchUrl)
      return
    }
    if (typeof source == 'object') {
      this.imageData = source
      const imagePackerApi: image.ImagePacker = image.createImagePacker()
      imagePackerApi.packing(source, { format: 'image/png', quality: 100 })
        .then(buf => {
          putSmilyImageCache({
            key: cacheKey,
            data: new Uint8Array(buf),
            type: SmilyImageType.PNG
          })
        })
    } else {
      this.imageData = source
      putSmilyImageCache({
        key: cacheKey,
        data: stringToArray(source),
        type: SmilyImageType.GIF
      })
    }
    localSmilyCache.set(cacheKey, source)
    // imageKnife.putCacheImage(this.src, fileCache.source as PixelMap, CacheStrategy.Memory) 用imageKnife管理内存缓存会使得载入时要和其它帖子图片、头像的加载队列竞争
  }

  build() {
    ImageSpan(this.imageData)
      .objectFit(ImageFit.Contain)
      .constraintSize({
        minWidth: FontSizeEnum[this.appState.fontSize].vp36
      })
      .height(FontSizeEnum[this.appState.fontSize].vp36)
  }
}