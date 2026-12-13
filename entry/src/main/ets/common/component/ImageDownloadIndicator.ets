import emitter from '@ohos.events.emitter'
import { imageProgressEvent } from '../net/ImageDownload'

function formatSize(bytes: number): string {
  if (bytes < 1024) {
    return bytes + ' B'
  }
  if (bytes < 1024 * 1024) {
    return (bytes / 1024).toFixed(bytes < 10240 ? 1 : 0) + ' KB'
  }
  return (bytes / (1024 * 1024)).toFixed(1) + ' MB'
}

@Component
export struct ImageDownloadIndicator {
  src: string = ''
  @Prop labelSize: number = 12
  @State private visibleRing: boolean = false
  @State private received: number = 0
  @State private total: number = 0
  private timer: number = -1
  private readonly onProgress = (event: emitter.EventData): void => {
    if (!event.data || event.data['src'] !== this.src) {
      return
    }
    this.received = event.data['received'] as number
    this.total = event.data['total'] as number
    // 缓存命中没有事件，快速下载也不闪现进度环。
    if (this.timer === -1) {
      this.timer = setTimeout(() => {
        this.visibleRing = true
      }, 150)
    }
  }

  aboutToAppear(): void {
    emitter.on(imageProgressEvent(this.src), this.onProgress)
  }

  aboutToDisappear(): void {
    emitter.off(imageProgressEvent(this.src), this.onProgress)
    clearTimeout(this.timer)
  }

  build() {
    Column({ space: 5 }) {
      if (this.visibleRing) {
        Progress({
          value: this.total > 0 ? Math.min(100, 100 * this.received / this.total) : 0,
          total: 100,
          type: ProgressType.Ring
        })
          .style({ strokeWidth: 3 })
          .color($r('sys.color.font_primary'))
          .backgroundColor(this.total > 0 ? $r('sys.color.font_fourth') : $r('sys.color.font_primary'))
          .opacity(this.total > 0 ? .6 : .4)
          .width(30)
          .height(30)
        if (this.total > 0 || this.received > 0) {
          Text(this.total > 0 ? formatSize(this.total) : '已加载 ' + formatSize(this.received))
            .fontSize(this.labelSize)
            .opacity(.4)
            .textAlign(TextAlign.Center)
            .maxLines(1)
        }
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .borderRadius(5)
    .justifyContent(FlexAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }
}
