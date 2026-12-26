import url from '@ohos.url'
import nativeSocket from '@ohos.net.webSocket'
import systemDateTime from '@ohos.systemDateTime'

export { TextEncoder, TextDecoder, atob, btoa } from '../../protocol/harmony.js'
export const URL = url.URL
export const URLSearchParams = url.URLSearchParams
// xterm reads platform information even when running headless.
export const navigator = { userAgent: 'HarmonyOS', platform: 'HarmonyOS' }
// xterm 初始化和重置时复制冻结的模式配置，保留值为 undefined 的光标选项。
// 当前打包范围只用到普通配置对象，避免改写系统全局对象。
function cloneOptions(value) {
  if (value === null || typeof value !== 'object') return value
  if (Array.isArray(value)) return value.map(cloneOptions)
  return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, cloneOptions(item)]))
}
export const structuredClone = globalThis.structuredClone ?? cloneOptions
export const performance = { now: () => systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE) }

class AbortSignal {
  aborted = false
  reason
  listeners = new Set()
  addEventListener(type, fn) {
    if (type === 'abort') this.listeners.add(fn)
  }
  removeEventListener(type, fn) {
    if (type === 'abort') this.listeners.delete(fn)
  }
  throwIfAborted() {
    if (this.aborted) throw this.reason
  }
}

export class AbortController {
  signal = new AbortSignal()
  abort(reason = Object.assign(new Error('The operation was aborted'), { name: 'AbortError' })) {
    if (this.signal.aborted) return
    this.signal.aborted = true
    this.signal.reason = reason
    for (const listener of [...this.signal.listeners]) listener({ type: 'abort', target: this.signal })
    this.signal.listeners.clear()
  }
}

export class WebSocket {
  static CONNECTING = 0
  static OPEN = 1
  static CLOSING = 2
  static CLOSED = 3
  get OPEN() { return WebSocket.OPEN }
  readyState = WebSocket.CONNECTING
  binaryType = 'arraybuffer'
  bufferedAmount = 0
  outbox = []
  listeners = new Map()
  socket = nativeSocket.createWebSocket()

  constructor(address) {
    this.url = address
    const socket = this.socket
    socket.on('open', (error) => {
      if (this.readyState !== WebSocket.CONNECTING) return
      if (error) return this.fail()
      this.readyState = WebSocket.OPEN
      this.emit('open')
    })
    socket.on('message', (error, data) => {
      if (this.readyState !== WebSocket.OPEN) return
      if (error) return this.fail()
      this.emit('message', { data })
    })
    socket.on('close', (_error, result) => this.finish(result?.code ?? 1006, result?.reason ?? ''))
    socket.on('error', () => this.fail())
    queueMicrotaskCompat(() => {
      if (this.readyState !== WebSocket.CONNECTING) return
      socket.connect(address).then((connected) => {
        if (!connected) this.fail()
      }).catch(() => this.fail())
    })
  }

  addEventListener(type, listener) {
    if (!this.listeners.has(type)) this.listeners.set(type, new Set())
    this.listeners.get(type).add(listener)
  }

  removeEventListener(type, listener) {
    this.listeners.get(type)?.delete(listener)
  }

  emit(type, props = {}) {
    const event = { ...props, type, target: this, currentTarget: this }
    this[`on${type}`]?.(event)
    for (const listener of [...(this.listeners.get(type) ?? [])]) listener(event)
  }

  send(data) {
    if (this.readyState !== WebSocket.OPEN) throw new Error('WebSocket is not open')
    const payload = ArrayBuffer.isView(data)
      ? data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength) : data.slice(0)
    const bytes = payload.byteLength ?? payload.length
    this.bufferedAmount += bytes
    // 鸿蒙并发发送可能乱序，重连时也必须按生成顺序交付每一帧。
    if (this.outbox.push({ payload, bytes }) === 1) void this.drain()
  }

  async drain() {
    try {
      while (this.readyState === WebSocket.OPEN && this.outbox.length) {
        const { payload, bytes } = this.outbox[0]
        if (!await this.socket.send(payload)) return this.fail()
        if (this.readyState !== WebSocket.OPEN) return
        this.bufferedAmount -= bytes
        this.outbox.shift()
      }
    } catch { this.fail() }
  }

  close(code = 1000, reason = '') {
    if (this.readyState >= WebSocket.CLOSING) return
    this.readyState = WebSocket.CLOSING
    this.socket.close({ code, reason }).then((closed) => {
      if (!closed) this.finish(1006, '')
    }).catch(() => this.finish(1006, ''))
  }

  fail() {
    if (this.readyState === WebSocket.CLOSED) return
    this.emit('error', { message: 'WebSocket connection failed' })
    this.finish(1006, '')
    void this.socket.close().catch(() => {})
  }

  finish(code, reason) {
    if (this.readyState === WebSocket.CLOSED) return
    this.readyState = WebSocket.CLOSED
    this.outbox.length = 0
    this.bufferedAmount = 0
    for (const type of ['open', 'message', 'close', 'error']) this.socket.off(type)
    this.emit('close', { code, reason, wasClean: code === 1000 })
    this.listeners.clear()
  }
}

export function queueMicrotaskCompat(callback) { void Promise.resolve().then(callback) }
export { queueMicrotaskCompat as queueMicrotask }
