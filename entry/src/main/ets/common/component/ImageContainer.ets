import { DownsampleStrategy, ImageKnife, ImageKnifeComponent, ImageKnifeOption, ImageKnifeRequest } from '@ohos/imageknife'
import { openInBrowser } from '../WantUitl'
import { common } from '@kit.AbilityKit'
import { PreferenceState } from '../../pages/NavProvider/NavigationPage'
import { FontSizeEnum } from '../fontSize/FontSizeEnum'
import { markImageViewerTransitionFromClick } from './ImageViewer'
import { LoadingIcon } from './LoadingIcon'
import { ImageDownloadIndicator } from './ImageDownloadIndicator'
import { downloadImage } from '../net/ImageDownload'
import { imageRequestHeaders } from '../net/ImageHeader'
import { rcp } from '@kit.RemoteCommunicationKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { queryImageHash, queryImageSize, reportImageHash, reportImageSize } from '../dataStore/ImageSizeData'
import { encodeThumbHashFromFile, getPlaceholderPixelMap } from '../ThumbHash'
import { encodeThumbHashTask } from '../ThumbHashTask'
import { taskpool } from '@kit.ArkTS'
import { image } from '@kit.ImageKit'
import { Event } from '../Events'
import { themeColorDark } from '../theme/basic/dark'
import { PropKey } from '../Constants'
import { AniSpeed } from '../Animation'

export interface RectSize {
  w: number,
  h: number
}

const MAX_RETRY = 2
const NO_PROXY_FROM_RETRY = 2

/**
 * 切后台时组件的可见比例会归零，若照此释放图片组件，回前台需要重建才能恢复，
 * 而窗口尚不可见时重建的组件，其加载完成回调并不可靠（偶发残留占位图）
 * 故切后台时先记录活跃的图片，由于后台事件早于可见区域归零事件，
 * 可以使其紧接着的那次可见比例归零不生效，避免图片被意外释放
 */
class ImageBackgroundGuard {
  // id 到「该容器是否处于图片已加载/加载中激活态」的查询
  private activeChecks: Map<number, () => boolean> = new Map()
  private heldIds: Set<number> = new Set()
  private nextId: number = 1

  register(isActive: () => boolean): number {
    const id = this.nextId
    this.nextId += 1
    this.activeChecks.set(id, isActive)
    return id
  }

  unregister(id: number): void {
    this.activeChecks.delete(id)
    this.heldIds.delete(id)
  }

  isHeld(id: number): boolean {
    return this.heldIds.has(id)
  }

  release(id: number): void {
    this.heldIds.delete(id)
  }

  onAppBackground(): void {
    this.heldIds.clear()
    this.activeChecks.forEach((isActive: () => boolean, id: number) => {
      if (isActive()) {
        this.heldIds.add(id)
      }
    })
  }
}

export const imageBackgroundGuard = new ImageBackgroundGuard()

@Component
export struct ImageContainer {
  @Consume appState: PreferenceState
  @StorageProp(PropKey.autoLoadImages) @Watch('policyChanged') autoLoadImages: boolean = false
  @State requested: boolean = false
  @State cacheMiss: boolean = false
  private waitingHub?: common.EventHub
  private readonly onViewerImageLoaded = (src: string): void => {
    if (this.src == src && this.cacheOnly() && this.cacheMiss) {
      this.updateOption()
    }
  }
  @State imageUrl: string = ''
  @State option?: ImageKnifeOption = undefined
  @State loadComplete: boolean = false
  @State loadFailed: boolean = false
  @State retryHint: string = ''
  @State placeholderPixelMap: image.PixelMap | undefined = undefined
  guardId: number = -1
  @State teardownFading: boolean = false
  @State imageFadeOpacity: number = 1
  teardownFadeKey: number = 0
  hashRequested: boolean = false
  imgSize?: RectSize
  @Prop @Watch('resize') constrainSize: RectSize | undefined = undefined
  @Prop @Watch('resize') fitWidth: number | undefined = undefined
  lastConstrainSizeWidth: number | undefined = undefined
  src: string = ''
  retry: number = 0
  usedByImageViewer: boolean = false
  // 仅查看器：入场转场动画结束后才按原图（不降采样）解码，动画期间与普通预览一样按显示区域尺寸降采样
  @Prop @Watch('fullResolutionChanged') fullResolution: boolean = false
  @Prop imgHeight: number | string = 100 * FontSizeEnum[this.appState.fontSize].ratio
  @Prop imgWidth: number | string = '100%'
  lazyLoad: boolean = true
  // 由父级限定宽度并按列宽铺满（瀑布流单元），此时显示尺寸随列宽变化，不能套用缓存的显示尺寸
  fitCellWidth: boolean = false
  lastAreaWidth: number = -1
  afterResize: (imgDisplaySize: RectSize) => void = () => {
  }
  onFailed: () => void = () => {
  }
  onImgClick?: () => void

  aboutToAppear(): void {
    if (!this.lazyLoad) {
      this.setSource(this.src)
    }
    if (!this.usedByImageViewer) {
      const cached = queryImageSize(this.src)
      if (cached) {
        this.imgSize = { w: cached.w, h: cached.h }
      }
      if (!this.cacheOnly() && cached?.hash !== undefined) {
        this.placeholderPixelMap = getPlaceholderPixelMap(this.src, cached.hash)
      }
    }
    // 瀑布流列宽已知时先按列宽定好尺寸，使首次请求即按真实比例降采样，同时避免按占位框比例解码过小
    if (this.imgSize !== undefined && this.fitWidth !== undefined && this.fitWidth > 0) {
      this.resize(vp2px(this.fitWidth))
    }
    this.guardId = imageBackgroundGuard.register((): boolean => this.imageUrl.length > 0)
  }

  aboutToDisappear(): void {
    this.teardownFadeKey += 1
    this.stopWaiting()
    imageBackgroundGuard.unregister(this.guardId)
    this.guardId = -1
  }

  // 非瀑布流/非查看器：首次测量到父级可用宽度时就按缓存尺寸定好占位大小，避免加载后宽高跳变
  resizeOnAreaChange(width: number): void {
    if (width <= 0 || this.usedByImageViewer || this.fitCellWidth || this.imgSize === undefined) {
      return
    }
    const pxWidth = vp2px(width)
    if (Math.abs(pxWidth - this.lastAreaWidth) < 1) {
      return
    }
    this.lastAreaWidth = pxWidth
    this.resize(pxWidth)
  }

  /**
   *
   * @param componentWidth 单位px
   */
  resize(componentWidth: number) {
    if (!this.imgSize) {
      return
    }
    let resizeTo: RectSize
    const limitWidth = this.fitWidth
    if (limitWidth !== undefined && limitWidth > 0) { // 限定宽度的情况下按宽度铺满，如瀑布流单元
      resizeTo = resizeImgFitWidth(this.imgSize, vp2px(limitWidth))
      this.afterResize(resizeTo)
    } else if (this.constrainSize) { // 限制高度的情况下contain fit
      if (this.lastConstrainSizeWidth == this.constrainSize.w) {
        return
      }
      this.lastConstrainSizeWidth = this.constrainSize.w
      const containerRatio = this.constrainSize.w / this.constrainSize.h
      const imageRatio = this.imgSize.w / this.imgSize.h
      if (imageRatio > containerRatio) {
        resizeTo = resizeImgFitWidth(this.imgSize, this.constrainSize.w)
      } else {
        resizeTo = resizeImgFitHeight(this.imgSize, this.constrainSize.h)
      }
      this.afterResize(resizeTo)
    } else { // 其他情况占满横边适应：只依赖图片比例，解码尺寸变化不会引起布局跳变
      resizeTo = resizeImgFitWidth(this.imgSize, componentWidth)
      this.afterResize(resizeTo)
    }
    this.imgHeight = px2vp(resizeTo.h)
    this.imgWidth = px2vp(resizeTo.w)
  }

  // 已知尺寸时占位灰块铺满按比例算出的尺寸，避免加载前后宽高跳变
  private fillByKnownSize(): boolean {
    return this.fitCellWidth || this.imgSize !== undefined
  }

  // 首次加载完成后用文件缓存里的原图算一次 ThumbHash 并持久化，供二次查看时的占位模糊图使用
  async computeThumbHash(w: number, h: number): Promise<void> {
    if (this.hashRequested || queryImageHash(this.src) !== undefined) {
      return
    }
    this.hashRequested = true
    try {
      // 冷启动时可能只命中内存，为生成占位图再次下载原图得不偿失。
      const knife = ImageKnife.getInstance()
      if (!knife.isFileCacheInit()) {
        return
      }
      const key = knife.getEngineKeyImpl().generateFileKey(encodeURI(this.src))
      const path = knife.getFileCache().getFileToPath(key)
      if (!path) {
        return
      }
      let hash = ''
      try {
        hash = (await taskpool.execute(encodeThumbHashTask, path)) as string
      } catch (e) {
        // TaskPool 不可用时退回宿主线程
        hash = await encodeThumbHashFromFile(path)
      }
      if (hash.length == 0) {
        return
      }
      reportImageHash(this.src, w, h, hash)
      const pixelMap = getPlaceholderPixelMap(this.src, hash)
      if (pixelMap !== undefined) {
        this.placeholderPixelMap = pixelMap
      }
    } catch (e) {
      // 算不出来不影响图片展示
    }
  }

  private cacheOnly(): boolean {
    return !this.autoLoadImages && !this.requested &&
      (this.src.startsWith('https://') || this.src.startsWith('http://'))
  }

  private setSource(url: string): void {
    this.imageUrl = url
    this.cacheMiss = false
    this.updateOption()
  }

  policyChanged(): void {
    if (!this.requested && !this.loadComplete && this.imageUrl) {
      this.cacheMiss = false
      this.updateOption()
    }
  }

  private fullResolutionChanged(): void {
    if (this.loadFailed || (this.cacheOnly() && !this.loadComplete)) {
      return
    }
    this.updateOption()
  }

  private requestImage(): void {
    this.retry = 0
    this.retryHint = ''
    this.loadFailed = false
    this.requested = true
    this.setSource(this.src)
  }

  private stopWaiting(): void {
    if (this.waitingHub) {
      this.waitingHub.off(Event.ViewerImageLoaded, this.onViewerImageLoaded)
      this.waitingHub = undefined
    }
  }

  updateOption(): void {
    this.stopWaiting()
    if (!this.imageUrl) {
      this.option = undefined
      return
    }
    const option = new ImageKnifeOption()
    const cacheOnly = this.cacheOnly()
    option.loadSrc = encodeURI(this.imageUrl)
    option.onlyRetrieveFromCache = cacheOnly
    // ImageKnife 的自定义下载器优先于 onlyRetrieveFromCache，查本地缓存时不能设置。
    if (!cacheOnly) {
      option.headerOption = imageRequestHeaders(this.imageUrl)
      option.customGetImage = this.retry >= NO_PROXY_FROM_RETRY ? customGetImageNoProxy :
        (this.showDownloadProgress() ? customGetImageWithProgress : undefined)
    }
    option.objectFit = ImageFit.Contain
    option.onLoadListener = {
      onLoadFailed: (err: string, request?: ImageKnifeRequest) => {
        if (this.option !== option) {
          return
        }
        if (cacheOnly) {
          this.cacheMiss = true
          if (!this.usedByImageViewer && this.guardId >= 0 && !this.waitingHub) {
            this.waitingHub = this.getUIContext().getHostContext()?.eventHub
            this.waitingHub?.on(Event.ViewerImageLoaded, this.onViewerImageLoaded)
          }
          return
        }
        // 被 WAF 拦下时返回的是 200 + 挑战页，会被当成图片落盘；不删掉的话每次重试都读同一份坏缓存
        dropFileCache(encodeURI(this.imageUrl))
        if (this.retry >= MAX_RETRY) {
          this.loadFailed = true
          this.retryHint = ''
          this.onFailed()
        } else {
          this.retry += 1
          this.retryHint = this.retry >= NO_PROXY_FROM_RETRY
            ? '网络异常\n\n重试2次'
            : '网络异常\n\n重试1次'
          this.setSource('')
          setTimeout(() => {
            this.setSource(this.src)
          }, 10)
        }
      }
    }
    // 预览只解码到显示区域大小；查看器在转场动画结束后才切到原图
    option.downsampleOf = this.usedByImageViewer && this.fullResolution
      ? DownsampleStrategy.NONE
      : DownsampleStrategy.FIT_CENTER_QUALITY
    option.onComplete = (imageSize) => {
      if (this.option !== option) {
        return
      }
      // 给ImageKnifeComponent用auto height在显示动图的时候，会按height 100%来处理，而不是自适应图片高度
      // 暂时二次设置图片高度
      if (this.usedByImageViewer && this.requested && !this.loadComplete) {
        this.getUIContext().getHostContext()?.eventHub.emit(Event.ViewerImageLoaded, this.src)
      }
      this.loadComplete = true
      this.retryHint = ''
      if (imageSize) {
        this.imgSize = {
          w: imageSize.width,
          h: imageSize.height
        }
        if (this.usedByImageViewer === false) {
          reportImageSize(this.src, imageSize.width, imageSize.height)
          this.computeThumbHash(imageSize.width, imageSize.height)
        }
        this.resize(imageSize.componentWidth)
      }
      // 切页动画先结束时，等缓存命中后再按原图解码。
      if (cacheOnly && this.usedByImageViewer && this.fullResolution && option.downsampleOf != DownsampleStrategy.NONE) {
        this.updateOption()
      }
    }
    this.option = option
  }

  private showDownloadProgress(): boolean {
    return !this.usedByImageViewer && this.retry === 0 &&
      (this.imageUrl.startsWith('https://') || this.imageUrl.startsWith('http://'))
  }

  build() {
    Stack() {
      if (this.usedByImageViewer && !this.loadComplete && !this.loadFailed) {
        if (!this.cacheOnly()) {
          LoadingIcon({ iconSize: 64 })
        } else if (this.cacheMiss) {
          Button('加载此图片')
            .fontSize(FontSizeEnum[this.appState.fontSize].vp16)
            .fontColor(themeColorDark.fontPrimary)
            .backgroundColor(themeColorDark.backgroundTertiary)
            .zIndex(1)
            .onClick(() => this.requestImage())
        }
      } else if (!this.loadComplete || this.loadFailed || this.teardownFading) {
        Stack() {
          if (!this.cacheOnly() && this.placeholderPixelMap !== undefined && !this.loadFailed) {
            Image(this.placeholderPixelMap)
              .objectFit(ImageFit.Cover)
              .width('100%')
              .height('100%')
              .borderRadius(5)
          }
          Column({ space: 4 }) {
            if (this.cacheOnly() && !this.teardownFading) {
              Image($r('app.media.picture'))
                .width(FontSizeEnum[this.appState.fontSize].vp28)
                .height(FontSizeEnum[this.appState.fontSize].vp28)
                .fillColor($r('sys.color.font_secondary'))
              Text('待加载')
                .fontSize(FontSizeEnum[this.appState.fontSize].vp12)
                .fontColor($r('sys.color.font_secondary'))
            } else if (this.loadFailed) {
              Text('图片加载失败').opacity(.6).fontSize(FontSizeEnum[this.appState.fontSize].vp12)
              Image($r('app.media.face_253_akarin'))
                .width(FontSizeEnum[this.appState.fontSize].vp40)
                .height(FontSizeEnum[this.appState.fontSize].vp40)
            } else if (!this.teardownFading && this.showDownloadProgress()) {
              ImageDownloadIndicator({
                src: encodeURI(this.imageUrl),
                labelSize: FontSizeEnum[this.appState.fontSize].vp12
              })
            } else if (this.retryHint) {
              Text(this.retryHint)
                .opacity(.4)
                .fontSize(FontSizeEnum[this.appState.fontSize].vp12)
                .textAlign(TextAlign.Center)
            }
          }
          .alignItems(HorizontalAlign.Center)
          .justifyContent(FlexAlign.Center)
          .width('100%')
          .height('100%')
        }
        .zIndex(this.cacheOnly() ? 1 : 0)
        .onClick(e => {
          if (this.cacheOnly()) {
            this.requestImage()
          } else {
            openInBrowser(getContext(this) as common.UIAbilityContext, this.imageUrl)
          }
        })
        .width(this.fillByKnownSize() ? '100%' : 100 * FontSizeEnum[this.appState.fontSize].ratio)
        .height(this.fillByKnownSize() ? '100%' : 90 * FontSizeEnum[this.appState.fontSize].ratio)
        .margin({
          top: this.fillByKnownSize() ? 0 : 5,
          bottom: this.fillByKnownSize() ? 0 : 5
        })
        .backgroundColor(this.loadFailed ? (this.usedByImageViewer ? '#ffdbdbdb' : '#5F808080') : '#7F808080')
        .borderRadius(5)
      }
      if (this.option && !this.loadFailed) {
        ImageKnifeComponent({
          imageKnifeOption: this.option
        })
          .hitTestBehavior(HitTestMode.None)
          .opacity(this.imageFadeOpacity)
      }
    }.alignContent(this.usedByImageViewer ? Alignment.Center : Alignment.TopStart)
    // 缓存命中后图片子组件可能沿用创建时的命中策略，由外层按点击时的状态处理。
    .onClick(this.onImgClick ? (e: ClickEvent) => {
      if (this.loadComplete && !this.loadFailed) {
        markImageViewerTransitionFromClick(e)
        this.onImgClick?.()
      }
    } : undefined)
    .height(this.imgHeight)
    .width(this.loadFailed ? (this.usedByImageViewer ? 'auto' : '100%') : this.imgWidth)
    .onAreaChange((oldValue, newValue) => {
      this.resizeOnAreaChange(newValue.width as number)
    })
    .onVisibleAreaChange([0, 1], (isVisible: boolean, currentRatio: number) => {
      if (currentRatio > 0) {
        imageBackgroundGuard.release(this.guardId)
        this.teardownFadeKey += 1
        this.teardownFading = false
        this.imageFadeOpacity = 1
        if (this.imageUrl != this.src) {
          this.setSource(this.src)
        }
      } else if (this.lazyLoad && !this.usedByImageViewer && this.imageUrl.length > 0 &&
        !imageBackgroundGuard.isHeld(this.guardId) && !this.teardownFading) {
        this.teardownFading = true
        this.teardownFadeKey += 1
        const token = this.teardownFadeKey
        animateTo({
          duration: AniSpeed.ms300,
          curve: Curve.EaseIn,
          onFinish: () => {
            if (token !== this.teardownFadeKey) {
              return
            }
            this.imageFadeOpacity = 1
            this.setSource('')
            this.loadComplete = false
            this.teardownFading = false
          }
        }, () => {
          this.imageFadeOpacity = 0
        })
      }
    })
  }
}


export function resizeImgFitHeight(imageSize: RectSize, height: number) {
  const result: RectSize = {
    w: imageSize.w * height / imageSize.h,
    h: imageSize.h * height / imageSize.h
  }
  return result
}

export function resizeImgFitWidth(imageSize: RectSize, width: number) {
  const result: RectSize = {
    w: imageSize.w * width / imageSize.w,
    h: imageSize.h * width / imageSize.w
  }
  return result
}

/** 删除某张图片的文件缓存，用于清掉被当成图片存下的 WAF 挑战页 */
function dropFileCache(loadSrc: string): void {
  const knife = ImageKnife.getInstance()
  if (!knife.isFileCacheInit()) {
    return
  }
  knife.getFileCache().remove(knife.getEngineKeyImpl().generateFileKey(loadSrc))
}

@Concurrent
async function customGetImageWithProgress(context: Context, src: string | PixelMap | Resource,
  headers?: Record<string, Object>): Promise<ArrayBuffer | undefined> {
  return typeof src === 'string' ? downloadImage(src, headers) : undefined
}

@Concurrent
async function customGetImageNoProxy(context: Context, src: string | PixelMap | Resource,
  headers?: Record<string, Object>): Promise<ArrayBuffer | undefined> {
  return new Promise((resolve, reject) => {
    if (typeof src !== 'string') {
      resolve(undefined)
      return
    }
    const session = rcp.createSession()
    try {
      const req = new rcp.Request(src, 'GET')
      req.configuration = {
        proxy: 'no-proxy',
        transfer: {
          autoRedirect: true
        }
      }
      const reqHeaders: Record<string, string> = {}
      if (headers) {
        const keys = Object.keys(headers)
        for (let i = 0; i < keys.length; i++) {
          const k = keys[i]
          reqHeaders[k] = `${headers[k]}`
        }
      }
      req.headers = reqHeaders
      session.fetch(req).then((response: rcp.Response) => {
        if (response.statusCode === 200 || response.statusCode === 206) {
          resolve(response.body as ArrayBuffer)
        } else {
          reject('rcp code:' + response.statusCode)
        }
      }).catch((err: BusinessError) => {
        reject('error rcp src:' + src + ',err:' + JSON.stringify(err))
      }).finally(() => {
        session.close()
      })
    } catch (e) {
      session.close()
      reject('customGetImageNoProxy error:' + JSON.stringify(e))
    }
  })
}