import { webSocket } from '@kit.NetworkKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { asset } from '@kit.AssetStoreKit'
import { BusinessError } from '@kit.BasicServicesKit'
import util from '@ohos.util'
import { PairingOffer, WireSession } from './wire'

export interface Workspace {
  worktreeId: string
  displayName: string
  repo: string
  branch: string
  isArchived: boolean
}
export interface Terminal {
  handle: string
  title?: string
  paneTitle?: string
  writable: boolean
  incarnationId?: string
}
interface Params {
  limit?: number
  worktree?: string
  includePreview?: boolean
  terminal?: string
  expectedIncarnationId?: string
  screen?: boolean
  text?: string
  enter?: boolean
  deviceToken?: string
}
interface Reply {
  id?: string
  ok?: boolean
  result?: Object
  error?: RpcError
}
interface RpcError { code: string }
interface Pending {
  id: string
  resolve: (result: Object) => void
  reject: (error: Error) => void
}
interface WorkspaceResult { worktrees: Workspace[], truncated?: boolean }
interface TerminalResult { terminals: Terminal[], truncated?: boolean }
interface TailResult { terminal: TerminalTail }
interface TerminalTail { tail: string[] }
interface SendResult { send: SendReceipt }
interface SendReceipt { accepted: boolean }
interface StatusResult { capabilities?: string[] }
interface ExchangeResult { deviceId: string }

function secureRandom(length: number): Uint8Array {
  return cryptoFramework.createRandom().generateRandomSync(length).data
}

export class OrcaClient {
  private socket: webSocket.WebSocket = webSocket.createWebSocket()
  private wire: WireSession
  private phase: number = 0
  private timer: number = -1
  private counter: number = 0
  private pending?: Pending
  private ready?: () => void
  private failReady?: (error: Error) => void

  private offer: PairingOffer
  private onDisconnect: (message: string) => void

  constructor(offer: PairingOffer, onDisconnect: (message: string) => void) {
    this.offer = offer
    this.onDisconnect = onDisconnect
    this.wire = new WireSession(offer, secureRandom)
  }

  connect(): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      this.ready = resolve
      this.failReady = reject
      this.socket.on('open', error => {
        if (this.phase !== 0) return
        if (error) {
          this.close('无法连接桌面 Orca，请检查网络')
          return
        }
        this.write(this.wire.hello())
      })
      this.socket.on('message', (error, frame) => {
        if (error || typeof frame !== 'string' || frame.length > 8 * 1024 * 1024) {
          this.close('收到无法处理的桌面消息，请重新连接')
          return
        }
        this.receive(frame)
      })
      this.socket.on('close', () => this.close('桌面连接已断开'))
      this.socket.on('error', () => this.close('无法连接桌面 Orca，请检查网络'))
      this.timer = setTimeout(() => this.close('连接超时，请检查 Wi‑Fi 和桌面 Orca'), 10000)
      this.socket.connect(this.offer.endpoint).then(connected => {
        if (!connected) {
          this.close('无法连接桌面 Orca，请检查网络')
        }
      }).catch(() => this.close('无法连接桌面 Orca，请检查网络'))
    })
  }

  private receive(frame: string): void {
    if (this.phase === -1) return
    try {
      if (this.phase === 0) {
        const auth = this.wire.auth(frame)
        this.phase = 1
        this.write(auth)
        return
      }
      if (this.phase === 1) {
        this.wire.confirm(frame)
        this.phase = 2
        clearTimeout(this.timer)
        this.ready?.()
        this.ready = undefined
        this.failReady = undefined
        return
      }
      const reply = JSON.parse(this.wire.open(frame)) as Reply
      const pending = this.pending
      if (!pending || reply.id !== pending.id) return
      clearTimeout(this.timer)
      this.pending = undefined
      if (reply.ok === true && reply.result) {
        pending.resolve(reply.result)
      } else {
        const denied = reply.error?.code === 'unauthorized' || reply.error?.code === 'forbidden'
        pending.reject(new Error(denied ? '桌面拒绝了这项操作' : '桌面未能完成这项操作'))
      }
    } catch (error) {
      this.close(this.phase <= 1 ? (error as Error).message : '桌面消息校验失败，请重新连接')
    }
  }

  private write(frame: string): void {
    this.socket.send(frame).then(sent => {
      if (!sent) this.close('连接中断，请在桌面确认操作结果')
    }).catch(() => this.close('连接中断，请在桌面确认操作结果'))
  }

  private request(method: string, params: Params): Promise<Object> {
    return new Promise<Object>((resolve, reject) => {
      if (this.phase !== 2 || this.pending) {
        reject(new Error('连接尚未就绪'))
        return
      }
      const id = String(++this.counter)
      const frame = this.wire.seal(JSON.stringify({ id, method, params }))
      this.pending = { id, resolve, reject }
      this.timer = setTimeout(() => this.close('桌面响应超时，请在桌面确认操作结果'), 10000)
      this.write(frame)
    })
  }

  async preparePairing(): Promise<void> {
    const status = await this.request('status.get', {}) as StatusResult
    if (!status.capabilities?.includes('pairing.ticket-exchange.v1')) return
    const bytes = secureRandom(24)
    let deviceToken = ''
    for (const byte of bytes) deviceToken += byte.toString(16).padStart(2, '0')
    const result = await this.request('pairing.exchangeTicket', { deviceToken }) as ExchangeResult
    if (!result.deviceId) throw new Error('配对未完成，请生成新的配对码')
    this.offer.deviceToken = deviceToken
  }

  async workspaces(): Promise<WorkspaceResult> {
    const result = await this.request('worktree.ps', { limit: 100 }) as WorkspaceResult
    if (!Array.isArray(result.worktrees)) throw new Error('桌面返回了无法识别的工作区列表')
    return result
  }

  async terminals(workspace: Workspace): Promise<TerminalResult> {
    const result = await this.request('terminal.list', {
      worktree: `id:${workspace.worktreeId}`, limit: 50, includePreview: false
    }) as TerminalResult
    if (!Array.isArray(result.terminals)) throw new Error('桌面返回了无法识别的终端列表')
    return result
  }

  async tail(terminal: Terminal): Promise<string> {
    const result = await this.request('terminal.read', { terminal: terminal.handle, limit: 100, screen: true }) as TailResult
    if (!Array.isArray(result.terminal?.tail)) throw new Error('桌面返回了无法识别的终端输出')
    return result.terminal.tail.join('\n').replace(/\x1b\[[0-?]*[ -/]*[@-~]/g, '')
  }

  async send(terminal: Terminal, text: string): Promise<void> {
    const result = await this.request('terminal.send', {
      terminal: terminal.handle, expectedIncarnationId: terminal.incarnationId, text, enter: true
    }) as SendResult
    if (result.send?.accepted !== true) throw new Error('桌面未确认发送，请检查终端后再试')
  }

  close(message: string = ''): void {
    if (this.phase === -1) return
    this.phase = -1
    clearTimeout(this.timer)
    const error = new Error(message || '连接已断开')
    this.failReady?.(error)
    this.pending?.reject(error)
    this.ready = undefined
    this.failReady = undefined
    this.pending = undefined
    this.socket.off('open')
    this.socket.off('message')
    this.socket.off('close')
    this.socket.off('error')
    this.socket.close().catch((): void => {})
    this.onDisconnect(message)
  }
}

const alias = util.TextEncoder.create().encodeInto('orca-direct-v1')

export async function saveHost(offer: PairingOffer): Promise<void> {
  const values: asset.AssetMap = new Map()
  values.set(asset.Tag.ALIAS, alias)
  values.set(asset.Tag.SECRET, util.TextEncoder.create().encodeInto(JSON.stringify(offer)))
  values.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
  await asset.add(values)
}

export async function loadHost(): Promise<PairingOffer | undefined> {
  const query: asset.AssetMap = new Map()
  query.set(asset.Tag.ALIAS, alias)
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
  try {
    const rows = await asset.query(query)
    const secret = rows[0]?.get(asset.Tag.SECRET)
    if (secret instanceof Uint8Array) {
      return JSON.parse(util.TextDecoder.create('utf-8').decodeToString(secret)) as PairingOffer
    }
  } catch (error) {
    if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw error as Error
  }
  return undefined
}

export async function forgetHost(): Promise<void> {
  const query: asset.AssetMap = new Map()
  query.set(asset.Tag.ALIAS, alias)
  try {
    await asset.remove(query)
  } catch (error) {
    if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw error as Error
  }
}
