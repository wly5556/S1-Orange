import { HeaderOptions } from '@ohos/imageknife'
import { DomainRegex } from '../../api/base'
import { imageCookieString } from '../../api/request'

const IMAGE_USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36'

/** 图片请求的公共请求头：论坛域名带 WAF 凭据，其余域名只带 UA */
export function imageRequestHeaders(url: string): HeaderOptions[] {
  return [{
    key: 'cookie',
    value: DomainRegex.test(url) ? imageCookieString() : ''
  }, {
    key: 'user-agent',
    value: IMAGE_USER_AGENT
  }]
}
