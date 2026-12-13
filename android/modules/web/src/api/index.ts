import type { AxiosResponse } from 'axios'
import type { FunReadApiResponse } from './api'
import API, {
  setWebsocketOnError,
  setApiEntryPoint,
  funread_http_entry_point,
  setWebsocketOnMessage,
} from './api'
import ajax from './axios'
import { validatorHttpUrl } from '@/utils/utils'

import store, { useConnectionStore } from '@/store'

const connectionStore = useConnectionStore(store)

const FunReadApiResponseKeys: readonly string[] = ['isSuccess', 'errorMsg']

const notification = ElMessage
/** Axios.Interceptor: check if resp is FunReadApiResponse*/
const responseCheckInterceptor = (resp: AxiosResponse) => {
  let isFunReadApiResponse = true
  try {
    const data = resp.data

    for (const key of FunReadApiResponseKeys) {
      if (!(key in data)) {
        isFunReadApiResponse = false
        break
      }
    }
    if ((data as FunReadApiResponse<unknown>).isSuccess === true) {
      if (!('data' in data)) {
        isFunReadApiResponse = false
      }
    }
  } catch {
    isFunReadApiResponse = false
  }
  if (isFunReadApiResponse === false) {
    notification.warning({ message: '后端返回内容格式错误', grouping: true })
    throw new Error()
  }
  connectionStore.setConnectType('primary')
  connectionStore.setConnectStatus('已连接 ' + funread_http_entry_point)
  return resp
}

const axiosErrorInterceptor = (err: unknown) => {
  notification.error({
    message: '后端连接失败，请检查趣读 Web 服务或者设置其它可用链接',
    grouping: true,
  })
  connectionStore.setConnectType('danger')
  connectionStore.setConnectStatus('连接异常')
  throw err
}
// http全局
ajax.interceptors.response.use(responseCheckInterceptor, axiosErrorInterceptor)
// websocket
setWebsocketOnError(axiosErrorInterceptor)
setWebsocketOnMessage(() => {
  connectionStore.setConnectType('primary')
  connectionStore.setConnectStatus('已连接 ' + funread_http_entry_point)
})
/**
 * 按照趣读的默认规则 解析 HTTP/WebSocket API 入口地址
 * @returns [http_url, webSocket_url]
 */
export const parseFunReadHttpUrlWithDefault = (
  http_url: string | URL,
): [string, string] => {
  let url = new URL(location.origin) //默认当前网址的origin部分
  if (validatorHttpUrl(http_url)) {
    url = new URL(http_url)
  }
  const { protocol, port } = url
  // websocket服务端口 为http服务端口 + 1
  let funread_webSocket_port
  if (port !== '') {
    funread_webSocket_port = String(Number(port) + 1)
  } else {
    funread_webSocket_port = protocol.startsWith('https:') ? '444' : '81'
  }
  // websocket协议是否为加密版本
  const funread_webSocket_protocol = protocol.startsWith('https:')
    ? 'wss://'
    : 'ws://'

  const http_entry_point = url.toString()

  url.protocol = funread_webSocket_protocol
  url.port = funread_webSocket_port
  const webSocket_entry_point = url.toString()

  console.info('funread_api_config:')
  console.table({
    'http API入口': http_entry_point,
    'webSocket API入口': webSocket_entry_point,
  })
  return [http_entry_point, webSocket_entry_point]
}

setApiEntryPoint(
  ...parseFunReadHttpUrlWithDefault(ajax.defaults.baseURL as string),
)

export default API
export * from './api'
