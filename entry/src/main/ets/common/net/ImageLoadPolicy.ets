import { connection } from '@kit.NetworkKit'
import { ImageLoadMode } from '../../config/v1/default'
import { PropKey } from '../Constants'

export class ImageLoadPolicy {
  private monitor?: connection.NetConnection
  private registered: boolean = false

  update(mode: ImageLoadMode, foreground: boolean): void {
    if (mode != ImageLoadMode.wifi) {
      this.stop()
      this.setAllowed(mode == ImageLoadMode.always)
      return
    }
    if (!foreground) {
      this.stop()
      return
    }
    if (this.monitor) {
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
          this.setAllowed(wifi)
        } catch (err) {
          this.setAllowed(false)
        }
      }
      refresh()
      monitor.on('netAvailable', refresh)
      monitor.on('netCapabilitiesChange', refresh)
      monitor.on('netLost', refresh)
      monitor.register(err => {
        if (err) {
          if (this.monitor === monitor) {
            this.monitor = undefined
            this.setAllowed(false)
          }
        } else if (this.monitor === monitor) {
          this.registered = true
        } else {
          this.unregister(monitor)
        }
      })
    } catch (err) {
      this.monitor = undefined
      this.setAllowed(false)
    }
  }

  private setAllowed(allowed: boolean): void {
    if (AppStorage.get<boolean>(PropKey.autoLoadImages) !== allowed) {
      AppStorage.setOrCreate(PropKey.autoLoadImages, allowed)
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
