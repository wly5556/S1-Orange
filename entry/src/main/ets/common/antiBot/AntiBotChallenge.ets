import { rcp } from '@kit.RemoteCommunicationKit'

/**
 * 论坛接入阿里云 ESA 后，部分请求会返回滑块验证页面而不是正常数据。
 * 请求层丢弃这类响应并通过本模块挂起，等待验证页面回传结果后重试。
 */
export class AntiBotSignal {
  response: rcp.Response

  constructor(response: rcp.Response) {
    this.response = response
  }
}

interface AntiBotWaiter {
  resolve: () => void
  reject: (error: Error) => void
}

/**
 * 阿里云 ESA 的滑块拦截响应会带 X-Tengine-Error: denied by http_security_level。
 * 只认这个响应头，避免把论坛自身的 403、封禁提示、PHP 错误页误判成验证挑战。
 */
export function isAntiBotChallengeResponse(resp: rcp.Response): boolean {
  const tengineError = resp.headers['x-tengine-error']
  if (typeof tengineError == 'string' && tengineError.toLowerCase().includes('denied')) {
    return true
  }
  const contentType = resp.headers['content-type']
  if (typeof contentType != 'string' || !contentType.toLowerCase().includes('text/html')) {
    return false
  }
  try {
    const text = resp.toString()
    if (text == null) {
      return false
    }
    return text.includes('_waf_is_mobile') && (text.includes('CF_APP_WAF') || text.includes('waf-nc-h5'))
  } catch (error) {
    return false
  }
}

export function isAntiBotChallengeBody(resp: rcp.Response): boolean {
  return isAntiBotChallengeResponse(resp)
}

class AntiBotChallengeManager {
  private active: boolean = false
  private challengeUrl: string = ''
  private waiters: AntiBotWaiter[] = []
  private handler: ((url: string) => void) | null = null
  private handlerNotified: boolean = false
  private suppressedUntil: number = 0

  setHandler(handler: ((url: string) => void) | null): void {
    this.handler = handler
    this.handlerNotified = false
    if (handler && this.active) {
      this.notifyHandler()
    }
  }

  private notifyHandler(): void {
    if (this.handler == null || !this.active || this.handlerNotified) {
      return
    }
    this.handlerNotified = true
    try {
      this.handler(this.challengeUrl)
    } catch (error) {
    }
  }

  wait(url: string): Promise<void> {
    if (Date.now() < this.suppressedUntil) {
      return Promise.reject(new Error('anti-bot challenge suppressed'))
    }
    return new Promise<void>((resolve, reject) => {
      if (!this.active) {
        this.active = true
        this.challengeUrl = url
        this.handlerNotified = false
      }
      this.waiters.push({ resolve, reject })
      this.notifyHandler()
    })
  }

  getChallengeUrl(): string {
    return this.challengeUrl
  }

  isActive(): boolean {
    return this.active
  }

  complete(): void {
    if (!this.active) {
      return
    }
    const waiters = this.waiters
    this.active = false
    this.handlerNotified = false
    this.challengeUrl = ''
    this.waiters = []
    waiters.forEach(waiter => waiter.resolve())
  }

  cancel(message: string): void {
    if (!this.active) {
      return
    }
    const waiters = this.waiters
    this.active = false
    this.handlerNotified = false
    this.challengeUrl = ''
    this.waiters = []
    this.suppressedUntil = Date.now() + 5000
    const error = new Error(message)
    waiters.forEach(waiter => waiter.reject(error))
  }
}

export const antiBotChallenge = new AntiBotChallengeManager()
