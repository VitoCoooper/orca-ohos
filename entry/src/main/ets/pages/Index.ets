import { PairingOffer, parsePairing } from '../orca/wire'
import { forgetHost, loadHost, OrcaClient, saveHost, Terminal, Workspace } from '../orca/Client'

const background = '#111C24'
const surface = '#1A2B36'
const ink = '#E8F1F5'
const muted = '#ADC1CC'
const mint = '#78E6C5'
const alert = '#FFBEA8'

@Entry
@Component
struct Index {
  @State private connected: boolean = false
  @State private busy: boolean = false
  @State private savedAddress: string = ''
  @State private message: string = ''
  @State private storageNote: string = ''
  @State private pairingCode: string = ''
  @State private workspaces: Workspace[] = []
  @State private terminals: Terminal[] = []
  @State private workspace?: Workspace = undefined
  @State private terminal?: Terminal = undefined
  @State private output: string = ''
  @State private draft: string = ''
  @State private truncated: boolean = false
  private saved?: PairingOffer
  private client?: OrcaClient
  private scroller: Scroller = new Scroller()
  private timer: number = -1

  aboutToAppear(): void {
    this.busy = true
    loadHost().then(offer => {
      this.saved = offer
      this.savedAddress = offer?.endpoint ?? ''
    }).catch(() => {
      this.message = '无法读取已保存的配对，请重新配对'
    }).finally(() => { this.busy = false })
  }

  onPageShow(): void { this.startPolling() }
  onPageHide(): void { clearInterval(this.timer) }
  aboutToDisappear(): void {
    clearInterval(this.timer)
    this.client?.close()
  }

  private startPolling(): void {
    clearInterval(this.timer)
    this.timer = setInterval(() => {
      if (this.client && this.terminal && !this.busy) this.refreshTail(false)
    }, 2500)
  }

  private async run(action: () => Promise<void>): Promise<void> {
    if (this.busy) return
    this.busy = true
    this.message = ''
    try { await action() } catch (error) {
      this.message = (error as Error).message || '操作失败，请重试'
    } finally { this.busy = false }
  }

  private async link(offer: PairingOffer, fresh: boolean): Promise<void> {
    const client = new OrcaClient(offer, message => {
      if (this.client !== client) return
      this.client = undefined
      this.connected = false
      this.workspace = undefined
      this.terminal = undefined
      this.workspaces = []
      this.terminals = []
      this.output = ''
      this.draft = ''
      this.message = message
    })
    this.client = client
    try {
      await client.connect()
      if (fresh) {
        this.pairingCode = ''
        await client.preparePairing()
        this.saved = offer
        this.savedAddress = offer.endpoint
        this.storageNote = ''
        try { await saveHost(offer) } catch (_) {
          this.storageNote = '配对仅在本次启动有效，系统未能保存配对'
        }
      }
      const result = await client.workspaces()
      this.workspaces = result.worktrees.filter(row => !row.isArchived)
      this.truncated = result.truncated === true
      this.connected = true
    } catch (error) {
      client.close()
      throw error as Error
    }
  }

  private async openWorkspace(client: OrcaClient, workspace: Workspace): Promise<void> {
    const result = await client.terminals(workspace)
    this.terminals = result.terminals
    this.truncated = result.truncated === true
    this.workspace = workspace
  }

  private async showTail(client: OrcaClient, terminal: Terminal): Promise<void> {
    const output = await client.tail(terminal)
    if (this.output !== output) this.output = output
  }

  private refreshTail(scroll: boolean): void {
    const client = this.client
    const terminal = this.terminal
    if (!client || !terminal) return
    this.run(async () => {
      await this.showTail(client, terminal)
      if (scroll) this.scroller.scrollEdge(Edge.Bottom)
    })
  }

  private sendReply(): void {
    const client = this.client
    const terminal = this.terminal
    const text = this.draft
    if (!client || !terminal?.writable || !text.trim()) return
    this.run(async () => {
      await client.send(terminal, text)
      this.draft = ''
      await this.showTail(client, terminal)
      this.scroller.scrollEdge(Edge.Bottom)
    })
  }

  onBackPress(): boolean {
    if (this.busy && this.connected) return true
    return this.goBack()
  }

  private goBack(): boolean {
    this.message = ''
    if (this.terminal) {
      this.terminal = undefined
      this.output = ''
      this.draft = ''
      return true
    }
    if (this.workspace) {
      this.workspace = undefined
      this.terminals = []
      this.truncated = this.workspaces.length >= 100
      return true
    }
    return false
  }

  @Builder
  heading(title: string) {
    Text(title).fontSize(28).fontWeight(FontWeight.Bold).fontColor(ink).width('100%')
  }

  @Builder
  button(label: string, action: () => void, canClick: () => boolean = () => true) {
    Button(label).fontSize(14).fontWeight(FontWeight.Medium).fontColor(background)
      .backgroundColor(mint).borderRadius(10).height(44)
      .enabled(!this.busy && canClick()).onClick(action)
  }

  @Builder
  pairing() {
    Scroll() {
      Column({ space: 14 }) {
        this.heading('连接桌面')
        Text('在桌面 Orca 选择局域网配对，然后把配对码贴到这里。')
          .fontSize(15).lineHeight(23).fontColor(muted).width('100%')
        if (this.savedAddress) {
          Text(this.savedAddress).fontSize(13).fontColor(muted).textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxLines(1).width('100%')
          Row({ space: 12 }) {
            this.button('重新连接', () => {
              const host = this.saved
              if (host) this.run(() => this.link(host, false))
            })
            Button('移除配对').fontColor(muted).backgroundColor(surface).height(44).borderRadius(10)
              .enabled(!this.busy).onClick(() => this.run(async () => {
                await forgetHost()
                this.saved = undefined
                this.savedAddress = ''
                this.storageNote = ''
              }))
          }.width('100%')
        }
        TextInput({ placeholder: '粘贴 Orca 配对码', text: this.pairingCode })
          .type(InputType.Password).showPasswordIcon(false).copyOption(CopyOptions.None)
          .fontColor(ink).placeholderColor(muted).backgroundColor(surface).borderRadius(10)
          .height(52).maxLength(132096).enabled(!this.busy)
          .onChange(value => { this.pairingCode = value }).accessibilityText('Orca 配对码')
        this.button('配对并连接', () => this.run(() => this.link(parsePairing(this.pairingCode), true)),
          () => this.pairingCode.trim().length > 0)
      }.width('100%').alignItems(HorizontalAlign.Start)
    }.align(Alignment.TopStart).width('100%').layoutWeight(1).scrollBar(BarState.Auto)
  }

  @Builder
  list() {
    Row({ space: 12 }) {
      this.heading(this.workspace?.displayName || '工作区')
    }.width('100%')
    if (this.truncated) {
      Text('桌面只返回了部分结果').fontColor(muted).fontSize(13).width('100%')
    }
    List({ space: 8 }) {
      if (this.workspace) {
        ForEach(this.terminals, (terminal: Terminal) => {
          ListItem() {
            Button(terminal.paneTitle || terminal.title || '终端')
              .fontColor(ink).fontSize(16).backgroundColor(surface).borderRadius(10)
              .width('100%').height(52).enabled(!this.busy)
              .onClick(() => {
                const client = this.client
                if (!client) return
                this.run(async () => {
                  await this.showTail(client, terminal)
                  this.terminal = terminal
                  setTimeout((): void => { this.scroller.scrollEdge(Edge.Bottom) }, 0)
                })
              })
          }
        }, (terminal: Terminal) => terminal.handle)
        if (this.terminals.length === 0) {
          ListItem() { Text('这个工作区还没有终端').fontColor(muted).fontSize(15).padding({ top: 12 }) }
        }
      } else {
        ForEach(this.workspaces, (workspace: Workspace) => {
          ListItem() {
            Button({ type: ButtonType.Normal }) {
              Column({ space: 5 }) {
                Text(workspace.displayName || workspace.repo).fontSize(16).fontColor(ink).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(workspace.branch ? `${workspace.repo} · ${workspace.branch}` : workspace.repo)
                  .fontSize(13).fontColor(muted).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }.alignItems(HorizontalAlign.Start).width('100%')
            }.width('100%').padding(14).backgroundColor(surface).borderRadius(10)
              .enabled(!this.busy).onClick(() => {
                const client = this.client
                if (client) this.run(() => this.openWorkspace(client, workspace))
              })
          }
        }, (workspace: Workspace) => workspace.worktreeId)
        if (this.workspaces.length === 0) {
          ListItem() { Text('桌面没有打开的工作区').fontColor(muted).fontSize(15).padding({ top: 12 }) }
        }
      }
    }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
  }

  @Builder
  terminalView() {
    this.heading(this.terminal?.paneTitle || this.terminal?.title || '终端')
    Scroll(this.scroller) {
      Text(this.output || '终端暂无输出')
        .fontColor(this.output ? ink : muted).fontSize(13).fontFamily('monospace').lineHeight(19)
        .wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
        .width('100%').padding(12)
    }.backgroundColor('#0B141B').borderRadius(10).align(Alignment.TopStart)
      .width('100%').layoutWeight(1).scrollBar(BarState.Auto)
    if (this.terminal?.writable) {
      Row({ space: 8 }) {
        TextInput({ placeholder: '输入回复', text: this.draft }).fontColor(ink).placeholderColor(muted)
          .backgroundColor(surface).borderRadius(10).height(46).maxLength(4096).layoutWeight(1)
          .onChange(value => { this.draft = value }).accessibilityText('终端回复')
        this.button('发送 ↵', () => this.sendReply(), () => this.draft.trim().length > 0)
      }.width('100%')
    } else {
      Text('终端当前只读').fontColor(muted).fontSize(13).width('100%')
    }
  }

  private refresh(): void {
    const client = this.client
    if (!client) return
    const workspace = this.workspace
    if (this.terminal) return this.refreshTail(true)
    if (workspace) {
      this.run(() => this.openWorkspace(client, workspace))
    } else {
      this.run(async () => {
        const result = await client.workspaces()
        this.workspaces = result.worktrees.filter(row => !row.isArchived)
        this.truncated = result.truncated === true
      })
    }
  }

  build() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        if (this.workspace) {
          Button('‹ 返回').fontColor(muted).backgroundColor(surface).borderRadius(10).height(44)
            .enabled(!this.busy).onClick(() => { this.goBack() })
        } else {
          Text('Orca').fontSize(17).fontWeight(FontWeight.Bold).fontColor(ink)
        }
        Blank()
        if (this.connected) {
          Button('刷新').fontColor(mint).backgroundColor(surface).borderRadius(10).height(44)
            .enabled(!this.busy).onClick(() => this.refresh())
          if (!this.workspace) {
            Button('断开').fontColor(muted).backgroundColor(surface).borderRadius(10).height(44)
              .enabled(!this.busy).onClick(() => this.client?.close())
          }
        } else if (this.busy) {
          LoadingProgress().color(mint).width(24).height(24)
        } else {
          Text('未连接').fontColor(muted).fontSize(13)
        }
      }.width('100%').height(48)
      if (this.message) Text(this.message).fontColor(alert).fontSize(14).width('100%')
      if (this.storageNote) Text(this.storageNote).fontColor(muted).fontSize(13).width('100%')
      if (!this.connected) {
        this.pairing()
      } else if (this.terminal) {
        this.terminalView()
      } else {
        this.list()
      }
    }.padding({ left: 18, right: 18, top: 8, bottom: 12 }).height('100%').width('100%')
      .backgroundColor(background).alignItems(HorizontalAlign.Start)
  }
}
