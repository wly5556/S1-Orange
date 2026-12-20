import http from '@ohos.net.http'
import emitter from '@ohos.events.emitter'

// 使用 ImageKnife 的 loadSrc，重复出现的同一张图也能收到合并请求的进度。
export function imageProgressEvent(src: string): string {
  // 事件名会被 Android 记录到日志，不直接拼接带查询参数的 URL。
  let hash = 0
  for (let i = 0; i < src.length; i++) {
    hash = (hash * 31 + src.charCodeAt(i)) | 0
  }
  return 'orange.image.progress.' + hash
}

// 仅在 ImageKnife 未命中文件缓存时调用。复用同一次 GET 的字节流，解码、落盘仍由 ImageKnife 负责。
export async function downloadImage(src: string, headers?: Record<string, Object>): Promise<ArrayBuffer | undefined> {
  const request = http.createHttp()
  const chunks: ArrayBuffer[] = []
  const event = imageProgressEvent(src)
  let received = 0
  let total = 0
  let lastUpdate = 0
  const report = (force: boolean): void => {
    const now = Date.now()
    if (force || now - lastUpdate >= 80) {
      lastUpdate = now
      emitter.emit(event, { data: { 'src': src, 'received': received, 'total': total } })
    }
  }
  try {
    report(true)
    request.on('dataReceive', (chunk: ArrayBuffer) => {
      chunks.push(chunk)
      received += chunk.byteLength
      report(false)
    })
    request.on('dataReceiveProgress', (info: http.DataReceiveProgressInfo) => {
      if (info.totalSize > 0 && info.totalSize !== total) {
        total = info.totalSize
        report(true)
      }
    })
    const status = await request.requestInStream(src, {
      header: headers,
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      // 部分 CDN 的 HTTP/2 响应不带 Content-Length，会拿不到总大小和 dataReceiveProgress
      usingProtocol: http.HttpProtocol.HTTP1_1,
      connectTimeout: 60000,
      readTimeout: 30000
    })
    if ((status !== 200 && status !== 206) || received === 0) {
      return undefined
    }
    report(true)
    if (chunks.length === 1) {
      return chunks[0]
    }
    const result = new Uint8Array(received)
    let offset = 0
    for (const chunk of chunks) {
      result.set(new Uint8Array(chunk), offset)
      offset += chunk.byteLength
    }
    return result.buffer
  } catch {
    // 交给 ImageContainer 的重试和直连逻辑处理。
    return undefined
  } finally {
    request.destroy()
  }
}
