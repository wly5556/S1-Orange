import { connection } from '@kit.NetworkKit'
import { ImageLoadMode } from '../../config/v1/default'
import { PropKey } from '../Constants'

export class ImageLoadPolicy {
  private monitor?: connection.NetConnection
  private mode?: ImageLoadMode
  private registered: boolean = false

  update(mode: ImageLoadMode, foreground: boolean): void {
    const activeMode = mode == ImageLoadMode.wifi && !foreground ? ImageLoadMode.manual : mode
    if (activeMode == this.mode) {
      return
    }
    this.mode = activeMode
    this.stop()
    AppStorage.setOrCreate(PropKey.autoLoadImages, activeMode == ImageLoadMode.always)
    if (activeMode != ImageLoadMode.wifi) {
      return
    }

    try {
      const monitor = connection.createNetConnection()
      this.monitor = monitor
      const refresh = (): void => {
        if (this.monitor !== monitor) {
          return
        }
        // 只认默认网络，避免已连 Wi-Fi 但数据实际走蜂窝网络时自动下载。
        try {
          const net = connection.getDefaultNetSync()
          const wifi = net.netId > 0 && connection.getNetCapabilitiesSync(net).bearerTypes
            .includes(connection.NetBearType.BEARER_WIFI)
          AppStorage.setOrCreate(PropKey.autoLoadImages, wifi)
        } catch (err) {
          AppStorage.setOrCreate(PropKey.autoLoadImages, false)
        }
      }
      monitor.on('netAvailable', refresh)
      monitor.on('netCapabilitiesChange', refresh)
      monitor.on('netLost', refresh)
      monitor.register(err => {
        if (err) {
          if (this.monitor === monitor) {
            this.monitor = undefined
            AppStorage.setOrCreate(PropKey.autoLoadImages, false)
          }
        } else if (this.monitor === monitor) {
          this.registered = true
          refresh()
        } else {
          this.unregister(monitor)
        }
      })
    } catch (err) {
      this.monitor = undefined
    }
  }

  private stop(): void {
    const monitor = this.monitor
    this.monitor = undefined
    if (monitor && this.registered) {
      this.registered = false
      this.unregister(monitor)
    }
  }

  private unregister(monitor: connection.NetConnection): void {
    try {
      monitor.unregister(() => {})
    } catch (err) {
      console.warn('Failed to unregister image network monitor: ' + err.code)
    }
  }
}
