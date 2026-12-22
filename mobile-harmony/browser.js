import image from '@ohos.multimedia.image'
import { buildMobileBrowserScreencastRequest } from 'orca-upstream/mobile/src/browser/screencast/browser-screencast-request'
import { browserScreenToPageCssScale, computeBrowserFrameGeometry, computeBrowserTouchClickRadiusCss,
  mapScreenToBrowserPoint, clampBrowserZoomState } from 'orca-upstream/mobile/src/browser/page-interaction/browser-touch-geometry'

function browserWheelDeltaFromScreen(screenDx, screenDy, geometry, zoomScale) {
  const scale = browserScreenToPageCssScale(geometry, zoomScale) ?? 1
  const round = (value) => { const n = Math.round(value); return Object.is(n, -0) ? 0 : n }
  return { dx: round(-screenDx / scale), dy: round(-screenDy / scale) }
}
import { createPinchGesture, updatePinchZoom, MIN_ZOOM, MAX_ZOOM } from 'orca-upstream/mobile/src/browser/screencast/mobile-browser-frame-state'
import { displayBrowserUrl, normalizeBrowserUrl } from 'orca-upstream/mobile/src/browser/pane-view/browser-url'
import { browserNavigate, browserGoBack, browserGoForward, browserReload, browserStop, browserPointerClick,
  browserPointerMove, browserPointerWheel, browserInsertText, browserKeypress, browserDialogAccept,
  browserDialogDismiss, browserPagePromptAnswer, browserCertificateProceed } from 'orca-upstream/mobile/src/browser/page-interaction/mobile-browser-command-operations'
import { mobileBrowserHostSupport, NO_MOBILE_BROWSER_HOST_SUPPORT } from 'orca-upstream/mobile/src/browser/mobile-browser-host-support'
import { decodeHostStatusReply, readHostStatusReply } from 'orca-upstream/mobile/src/query/host-status-query'
import { readBridgeExternalLinkUrl } from 'orca-upstream/mobile/src/mobile-web-shell/bridge/protocol/bridge-caps'

const permissionNames = { camera: '摄像头', microphone: '麦克风', location: '位置信息', notifications: '通知',
  clipboard: '剪贴板', midi: 'MIDI 设备', 'window-management': '窗口管理', 'idle-detection': '空闲状态', 'local-network': '局域网' }

export { normalizeBrowserUrl }

const noZoom = { scale: 1, offsetX: 0, offsetY: 0 }
const options = { timeoutMs: 8000, failWhenDisconnected: true }

export function openBrowser(client, pairedClient, worktree, page, width, height, density, viewMode, callbacks, openLink) {
  const { frame: publish, page: showPage, dialog: showDialog, prompt: showPrompt, status: showStatus,
    features: showFeatures, zoom: showZoom, error: report } = callbacks
  const layout = { width, height }
  const request = buildMobileBrowserScreencastRequest(layout, density, viewMode)
  if (!page || !request) throw new Error('浏览器标签尚未就绪。')
  const base = { worktree, page }
  const send = async (operation, fields = {}) => {
    if (disposed) throw new Error('浏览器标签已关闭。')
    return operation.interpret(await operation.request(client, { ...base, ...fields }, options))
  }
  let disposed = false
  let subscriptionId = null
  let painted = null
  let queued = null
  let decoding = false
  let framePixels = null
  let wheel = null
  let scrolling = false
  let support = NO_MOBILE_BROWSER_HOST_SUPPORT
  let pagePrompt = null
  let zoom = noZoom
  let pinch = null
  let unsubscribe
  const timeout = setTimeout(() => report('没有收到桌面浏览器画面。'), 15000)

  function setZoom(value) {
    if (value.scale === zoom.scale && value.offsetX === zoom.offsetX && value.offsetY === zoom.offsetY) return
    zoom = value
    showZoom(zoom)
  }

  function updatePrompt(request) {
    if (request?.requestId === pagePrompt?.requestId) return
    pagePrompt = request
    showPrompt(request)
  }

  function onPrompt(request) {
    const { kind, requestId, details } = request ?? {}
    if (typeof requestId !== 'string' || !requestId || !details) return
    const origin = typeof details.origin === 'string' ? details.origin : ''
    switch (kind) {
      case 'site-permission': {
        if (!origin || !Array.isArray(details.permissions) || !details.permissions.length) return
        const names = details.permissions.filter((name) => typeof name === 'string').map((name) => permissionNames[name] ?? name)
        if (names.length) updatePrompt({ requestId, kind, origin, message: `允许桌面浏览器使用${names.join('、')}？`, canAllow: true })
        break
      }
      case 'http-auth':
        if (origin) updatePrompt({ requestId, kind, origin, canAllow: true,
          message: details.retry ? '用户名或密码未通过。' : origin.startsWith('http:') ? '此站点通过 HTTP 请求登录。' : '此站点要求登录。' })
        break
      case 'external-app': {
        const url = typeof details.url === 'string' ? readBridgeExternalLinkUrl(details.url) : null
        updatePrompt({ requestId, kind, origin, url, canAllow: !!url,
          message: url ? `打开 ${details.appName || details.scheme || '其他应用'}？` : '此链接无法在手机上打开。' })
        break
      }
    }
  }

  async function decode() {
    if (decoding || disposed || !queued) return
    decoding = true
    const frame = queued
    queued = null
    let source
    let pixels
    try {
      const { image: bytes, metadata } = frame
      source = image.createImageSource(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength))
      const info = await source.getImageInfo()
      if (disposed) return
      const { width, height } = info.size
      if (width < 1 || height < 1 || width > 2500 || height > 2300) throw new Error('Invalid frame size')
      pixels = await source.createPixelMap({ editable: false })
      if (disposed) return
      const previous = framePixels
      framePixels = pixels
      pixels = null
      painted = { ...metadata, deviceWidth: metadata.deviceWidth > 0 ? metadata.deviceWidth : width,
        deviceHeight: metadata.deviceHeight > 0 ? metadata.deviceHeight : height }
      publish(framePixels)
      void previous?.release().catch(() => {})
      clearTimeout(timeout)
      report('')
    } catch {
      if (!disposed) report('无法解码桌面浏览器画面。')
    } finally {
      void pixels?.release().catch(() => {})
      void source?.release().catch(() => {})
      decoding = false
      if (queued && !disposed) void decode()
    }
  }

  function pageEvent(event) {
    if (disposed || !event) return
    if (event.type === 'ready') {
      subscriptionId = event.frameAck === true && typeof event.subscriptionId === 'string' ? event.subscriptionId : null
      if (typeof event.tab?.url === 'string') showPage(displayBrowserUrl(event.tab.url))
    } else if (event.type === 'error' || event.type === 'end') {
      clearTimeout(timeout)
      updatePrompt(null)
      showDialog(null)
      report(event.error?.message || event.message || '浏览器画面已断开。')
    } else if (event.type === 'dialog') {
      showDialog({ kind: event.dialogType ?? 'alert', message: String(event.message ?? ''),
        origin: String(event.origin ?? ''), value: String(event.defaultPromptText ?? '') })
    } else if (event.type === 'dialogClosed') showDialog(null)
    else if (event.type === 'pagePrompt' && support.pagePrompts) onPrompt(event.request)
    else if (event.type === 'pagePromptClosed' && pagePrompt?.requestId === event.requestId) updatePrompt(null)
    else if (event.type === 'downloadRequested' || event.type === 'downloadFinished') {
      const { claimLabel, savePath, status } = event.download ?? {}
      const path = typeof claimLabel === 'string' && claimLabel ? claimLabel : typeof savePath === 'string' ? savePath : ''
      if (event.type === 'downloadRequested' && path) showStatus(`正在主机下载 · ${path}`)
      else if (event.type === 'downloadFinished') {
        if (status === 'completed') showStatus(path ? `已保存到主机 · ${path}` : '主机下载完成。')
        else showStatus(status === 'canceled' ? '主机下载已取消。' : '主机下载失败。')
      }
    }
  }

  const streamOptions = {
    onBinaryFrame(frame) {
      if (disposed) return
      if (subscriptionId) {
        void client.sendRequest('browser.screencast.ack', { worktree, subscriptionId, seq: frame.seq }, options).catch(() => {})
      }
      if (frame.image.byteLength > 5 * 1024 * 1024 || frame.image.byteLength === 0) return
      queued = frame
      void decode()
    }
  }
  const readCapabilities = (rpc) => readHostStatusReply(rpc, { timeoutMs: 4000, failWhenDisconnected: true })
    .then((reply) => mobileBrowserHostSupport(decodeHostStatusReply(reply)?.status?.capabilities ?? [])).catch(() => NO_MOBILE_BROWSER_HOST_SUPPORT)
  void Promise.all([readCapabilities(client), pairedClient === client ? null : readCapabilities(pairedClient)]).then(([routed, paired]) => {
    if (disposed) return
    support = { ...routed, pagePrompts: routed.pagePrompts && (!paired || paired.pagePrompts) }
    showFeatures(support)
    unsubscribe = client.subscribe('browser.screencast', { ...base, ...request, frameAck: 1, downloads: 1,
      ...(support.pagePrompts ? { pagePrompts: 1 } : {}) }, pageEvent, streamOptions)
  }).catch((error) => { if (!disposed) report(error.message || '无法订阅桌面浏览器画面。') })

  async function flushWheel() {
    if (scrolling || disposed || !wheel) return
    scrolling = true
    const { point, dx, dy } = wheel
    wheel = null
    try {
      await send(browserPointerMove, point)
      await send(browserPointerWheel, { dx, dy })
    } catch { /* A swipe can end as desktop navigation replaces its page. */ }
    finally { scrolling = false; if (wheel && !disposed) void flushWheel() }
  }

  return {
    async navigate(value) {
      const url = normalizeBrowserUrl(value)
      if (!url) throw new Error('无法打开这个地址。')
      const result = await send(browserNavigate, { url })
      if (!disposed && result?.url) showPage(displayBrowserUrl(result.url))
    },
    back: () => send(browserGoBack),
    forward: () => send(browserGoForward),
    reload: (hard = false) => send(browserReload, hard && support.hardReload ? { ignoreCache: true } : {}),
    stop: () => send(browserStop),
    insert: (text) => send(browserInsertText, { text }),
    key: (key) => send(browserKeypress, { key }),
    answer: (accepted, value) => accepted ? send(browserDialogAccept, { promptText: value }) : send(browserDialogDismiss),
    async respond(requestId, allow, username, password) {
      const request = pagePrompt
      if (disposed || !request || request.requestId !== requestId) throw new Error('页面请求已结束。')
      if (allow && !request.canAllow) throw new Error('手机无法打开这个链接。')
      let answer = null
      if (request.kind === 'site-permission') answer = allow ? 'allow' : 'block'
      else if (allow) answer = request.kind === 'http-auth' ? { username, password } : true
      const params = { requestId, answer }
      const reply = await browserPagePromptAnswer.request(client, params, { timeoutMs: 15000, failWhenDisconnected: true })
      if (browserPagePromptAnswer.interpret(reply).result !== 'answered') throw new Error('桌面浏览器未接受回复。')
      if (pagePrompt?.requestId === requestId) updatePrompt(null)
      if (allow && request.kind === 'external-app' && request.url && !disposed && !await openLink(request.url)) {
        throw new Error('未找到可打开此链接的应用。')
      }
    },
    async certificate(challengeId) {
      if (!support.certificateTrust || !challengeId) throw new Error('主机无法接受证书确认。')
      const outcome = await send(browserCertificateProceed, { challengeId })
      if (!outcome.ok) throw new Error('证书请求已失效，请检查当前页面。')
    },
    viewport(width, height) {
      if (width < 1 || height < 1) return
      layout.width = width
      layout.height = height
      const geometry = computeBrowserFrameGeometry(layout, painted)
      if (geometry) setZoom(clampBrowserZoomState(zoom, geometry, MIN_ZOOM, MAX_ZOOM))
    },
    pinch(aX, aY, bX, bY, start) {
      if (!painted) return
      const event = { nativeEvent: { touches: [{ locationX: aX, locationY: aY }, { locationX: bX, locationY: bY }] } }
      const geometry = computeBrowserFrameGeometry(layout, painted)
      if (start || !pinch) pinch = createPinchGesture(event, geometry, zoom)
      else {
        const nextZoom = updatePinchZoom(event, geometry, pinch)
        if (nextZoom) setZoom(nextZoom)
      }
    },
    resetZoom() { pinch = null; setZoom(noZoom) },
    async tap(x, y, button) {
      const point = painted && mapScreenToBrowserPoint(x, y, layout, painted, zoom)
      if (!point) return
      await send(browserPointerClick, { ...point, button, fileChooserRefusal: 1,
        ...(button === 'left' ? { radius: computeBrowserTouchClickRadiusCss(layout, painted, zoom, 10) } : {}) })
    },
    scroll(x, y, dx, dy) {
      const geometry = computeBrowserFrameGeometry(layout, painted)
      if (zoom.scale > MIN_ZOOM && geometry) {
        setZoom(clampBrowserZoomState({ ...zoom, offsetX: zoom.offsetX + dx, offsetY: zoom.offsetY + dy }, geometry, MIN_ZOOM, MAX_ZOOM))
        return
      }
      const point = painted && mapScreenToBrowserPoint(x, y, layout, painted, zoom)
      if (!point) return
      const delta = browserWheelDeltaFromScreen(dx, dy, geometry, zoom.scale)
      if (!delta.dx && !delta.dy) return
      wheel = { point, dx: (wheel?.dx ?? 0) + delta.dx, dy: (wheel?.dy ?? 0) + delta.dy }
      void flushWheel()
    },
    dispose() {
      if (disposed) return
      disposed = true
      clearTimeout(timeout)
      unsubscribe?.()
      queued = null
      wheel = null
      void framePixels?.release().catch(() => {})
      framePixels = null
    }
  }
}
