import { mcpServerSignInOps } from 'orca-upstream/mobile/src/mcp-servers/mcp-server-operations'
import { botToolSignInFailureWords, botToolSignInPastedQuery } from 'orca-upstream/src/shared/bot-tool-sign-in'
import { readBridgeExternalLinkUrl } from 'orca-upstream/mobile/src/mobile-web-shell/bridge/protocol/bridge-caps'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'

export function openMcpSignIn(client, id, publish) {
  const ops = mcpServerSignInOps(id)
  const generation = client.getGeneration()
  const connected = () => client.getState() === 'connected' && client.getGeneration() === generation
  let closed = false
  let flow
  let waiting
  let busy = false
  let timer
  let off
  const current = () => !closed && connected()
  const port = { sendRequest(method, params, options) {
    return client.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend() {
      if (!current()) throw new Error('连接已变更，请重新登录。')
    } })
  } }
  const release = () => {
    if (closed) return false
    closed = true
    clearTimeout(timer)
    off?.()
    return true
  }
  const cancel = (attempt) => {
    if (!attempt?.flowId || !connected()) return
    void ops.cancel({ sendRequest: (method, params, options) => client.sendRequest(method, params, {
      ...options, failWhenDisconnected: true, beforeSend() {
        if (!connected()) throw new Error('连接已变更。')
      }
    }) }, attempt.flowId).catch(() => {})
  }
  const end = (state, message) => {
    if (!release()) return
    flow = waiting = undefined
    publish({ state, url: '', message })
  }
  function settle(view) {
    if (!current() || (flow && (view.flowId !== flow.flowId || view.revision < flow.revision))) return
    flow = view
    if (view.state === 'done') { end('done', '已登录'); return }
    if (view.state === 'failed') { end('failed', botToolSignInFailureWords(view.code, '桌面 Orca', translate)); return }
    if (view.state === 'waiting') {
      waiting = view
      const url = readBridgeExternalLinkUrl(view.authorizationUrl)
      if (!url || !/^https?:\/\//i.test(url)) { cancel(view); end('failed', '桌面返回了无效的登录地址。'); return }
      if (!busy) publish({ state: 'waiting', url, message: '' })
    } else publish({ state: 'finishing', url: '', message: '' })
  }
  async function poll() {
    if (!current() || !flow) return
    if (Date.now() >= flow.expiresAt) { cancel(flow); end('failed', '登录已过期，请重试。'); return }
    try { settle(await ops.wait(port, flow.flowId, flow.revision)) } catch {}
    if (current()) timer = setTimeout(poll, 1000)
  }
  off = client.onStateChange(() => {
    if (!connected()) end('failed', '连接已变更，请重新登录。')
  })
  void ops.start(port).then((view) => {
    if (!current()) { cancel(view); return }
    settle(view)
    if (current()) timer = setTimeout(poll, 1000)
  }).catch(() => end('failed', '无法开始登录，请重试。'))
  return {
    async finish(address) {
      if (!current() || flow?.state !== 'waiting' || !waiting || busy || Date.now() >= flow.expiresAt) {
        throw new Error('当前没有可以完成的登录。')
      }
      const query = botToolSignInPastedQuery(address, waiting)
      if (query === null) throw new Error('该地址与本次登录不匹配。请复制浏览器跳转后的地址。')
      busy = true
      try {
        const result = await ops.finish(port, flow.flowId, query)
        busy = false
        settle(result)
      }
      catch { throw new Error('桌面未确认登录，请核对后重试。') }
      finally { busy = false }
    },
    dispose() {
      if (!release()) return
      cancel(flow)
      flow = waiting = undefined
    }
  }
}
