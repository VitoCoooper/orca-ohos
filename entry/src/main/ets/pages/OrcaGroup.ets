import { orcaButton } from '../theme/OrcaButtonStyle'
import { BotGroupMessage, BotGroupPrompt, BotGroupRemote, BotGroupSession, BotGroupSnapshot, BotGroupTurn, ChatAnswer, ChatAttachment, ChatImage, ChatPrompt, ChatRow, ChatTool, DesktopConnection, DesktopItem, insertGroupMention } from '../orca/mobile'
import { OrcaChatImage } from './OrcaChatImage'
import { OrcaChatPrompt } from './OrcaChatPrompt'
import { OrcaMarkdown } from './OrcaMarkdown'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'

@Component
export struct OrcaGroup {
  @Prop desktop?: DesktopConnection = undefined
  @Prop @Watch('groupChanged') groupId: string = ''
  @Prop @Watch('connect') foreground: boolean = true
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  onManage: () => void = () => {}
  onLink: (url: string) => void = () => {}
  @State private thread: string = ''
  @State private groupName: string = ''
  @State private threads: DesktopItem[] = []
  @State private messages: BotGroupMessage[] = []
  @State private canAttach: boolean = false
  @State private attachments: ChatAttachment[] = []
  @State private hasOlder: boolean = false
  @State private draft: string = ''
  @State private busy: boolean = false
  @State private notice: string = ''
  @State private ready: boolean = false
  @State private mentions: DesktopItem[] = []
  @State private audience: string = ''
  @State private prompts: BotGroupPrompt[] = []
  @State private promptMember: string = ''
  @State private openDetails: string[] = []
  @State private now: number = Date.now()
  private caret: number = 0
  private composer = new TextAreaController()
  private life: number = 0
  private session?: BotGroupSession
  private scroller = new Scroller()
  private followEnd: boolean = true
  private clock?: number

  aboutToAppear(): void { this.connect() }
  aboutToDisappear(): void { this.disconnect() }

  private disconnect(): void {
    this.life += 1
    this.session?.dispose()
    this.session = undefined
    this.busy = false
    this.ready = false
    this.canAttach = false
    this.attachments = []
    this.mentions = []
    this.audience = ''
    this.prompts = []
    this.promptMember = ''
    this.openDetails = []
    this.updateClock(false)
  }

  private groupChanged(): void {
    this.disconnect()
    this.thread = ''
    this.threads = []
    this.groupName = ''
    this.draft = ''
    this.messages = []
    this.followEnd = true
    this.connect()
  }

  private connect(): void {
    if (this.session) return
    this.disconnect()
    if (!this.foreground || !this.desktop || !this.groupId) return
    this.notice = ''
    const life = this.life
    this.session = this.desktop.group(this.groupId, this.thread, (snapshot: BotGroupSnapshot) => {
      if (life !== this.life) return
      this.ready = true
      this.canAttach = snapshot.canAttach
      this.groupName = snapshot.name
      this.threads = snapshot.threads
      this.messages = snapshot.messages
      this.updateClock(this.messages.some((post) => post.turns.some((turn) => turn.startedAt > 0)))
      this.hasOlder = snapshot.hasOlder
      this.prompts = snapshot.prompts
      if (!this.prompts.some((row) => row.sessionId === this.promptMember)) this.promptMember = this.prompts[0]?.sessionId ?? ''
      this.refreshComposer()
      if (this.followEnd && this.messages.length) this.scroller.scrollToIndex(this.messages.length - 1, false, ScrollAlign.END)
    }, (message: string) => { if (life === this.life) this.notice = message })
  }

  private refreshComposer(): void {
    this.mentions = this.session?.mentions(this.draft, this.caret) ?? []
    this.audience = this.session?.audience(this.draft) ?? ''
  }

  private chooseMention(item: DesktopItem): void {
    const next = insertGroupMention(this.draft, this.caret, item.title)
    this.draft = next.draft
    this.caret = next.caret
    this.refreshComposer()
    const life = this.life
    setTimeout(() => { if (life === this.life) this.composer.caretPosition(next.caret) }, 0)
  }

  private chooseThread(index: number): void {
    const thread = index > 0 ? this.threads[index - 1]?.id ?? '' : ''
    if (thread !== this.thread && !this.busy) this.showThread(thread)
  }

  private showThread(thread: string): void {
    this.disconnect()
    this.thread = thread
    this.messages = []
    this.draft = ''
    this.followEnd = true
    this.connect()
  }

  private async attach(): Promise<void> {
    if (!this.session || this.busy || !this.canAttach || !this.foreground) return
    const life = this.life
    this.busy = true
    this.notice = ''
    try {
      const image = await this.session.attach()
      if (life === this.life && image) this.attachments = [...this.attachments, image]
    } catch (error) { if (life === this.life) this.notice = (error as Error).message }
    finally { if (life === this.life) this.busy = false }
  }

  private choosePrompt(): void {
    showOrcaActionSheet(this.getUIContext(), { title: '待处理请求', message: '', sheets: this.prompts.map((row): SheetInfo => ({
      title: row.name, action: () => { if (this.prompts.some((prompt) => prompt.sessionId === row.sessionId)) this.promptMember = row.sessionId }
    })) })
  }

  private async respond(member: string, prompt: ChatPrompt, choice: string, answers?: ChatAnswer[], cancel: boolean = false): Promise<void> {
    const session = this.session
    if (!session || this.busy || member !== this.promptMember) return
    const life = this.life
    this.busy = true
    this.notice = ''
    try {
      if (cancel) await session.cancelPrompt(member, prompt.itemId, prompt.revision, prompt.kind)
      else if (answers) await session.answer(member, prompt.itemId, prompt.revision, answers)
      else await session.approve(member, prompt.itemId, prompt.revision, choice)
    } catch (error) {
      if (life === this.life) this.notice = (error as Error).message || '桌面未确认答复。'
    } finally { if (life === this.life) this.busy = false }
  }

  @Builder
  private pendingPrompt(row: BotGroupPrompt) {
    Column({ space: 4 }) {
      Text(`${row.name} · 需要你处理${this.prompts.length > 1 ? ` · ${this.prompts.length} 条待处理` : ''}`)
        .fontColor(this.muted).fontSize(13).width('100%').padding(4)
        .accessibilityText('待处理请求').onClick(() => this.choosePrompt())
      OrcaChatPrompt({ prompt: row.prompt, scope: row.sessionId, busy: this.busy, color: this.color,
        muted: this.muted, surface: this.surface,
        onApprove: (prompt, option) => this.respond(row.sessionId, prompt, option),
        onAnswer: (prompt, answers) => this.respond(row.sessionId, prompt, '', answers),
        onCancel: (prompt) => this.respond(row.sessionId, prompt, '', undefined, true) })
    }.width('100%')
  }

  private async operate(action: string, operationId?: string): Promise<void> {
    const session = this.session
    if (!session || this.busy || !this.ready) return
    const life = this.life
    this.busy = true
    this.notice = ''
    try {
      if (action === 'older') { this.followEnd = false; await session.older() }
      else if (action === 'stop') await session.stop(operationId)
      else if (action === 'new') {
        const thread = await session.newThread()
        if (life === this.life) this.showThread(thread)
      } else {
        const text = this.draft
        if (!text.trim() && !this.attachments.length) return
        await session.send(text, this.attachments.map((image) => image.id))
        if (life === this.life) this.attachments = []
        if (life === this.life && text === this.draft) {
          this.draft = ''
          this.caret = 0
          this.refreshComposer()
        }
      }
    } catch (error) {
      if (life === this.life) this.notice = (error as Error).message || '桌面未确认群聊操作。'
    } finally { if (life === this.life) this.busy = false }
  }

  private toggle(id: string): void {
    this.openDetails = this.openDetails.includes(id) ? this.openDetails.filter((key) => key !== id) : [...this.openDetails.slice(-199), id]
  }

  private reply(turn: BotGroupTurn): void {
    const next = this.session?.replyDraft(turn.botId, this.draft) ?? this.draft
    if (next === this.draft) return
    this.caret = next.length - this.draft.length
    this.draft = next
    this.refreshComposer()
    try { this.getUIContext().getFocusController().requestFocus('orca-group-composer') } catch {}
    const life = this.life
    setTimeout(() => { if (life === this.life) this.composer.caretPosition(this.caret) }, 0)
  }

  private updateClock(running: boolean): void {
    if (!running && this.clock !== undefined) {
      clearInterval(this.clock)
      this.clock = undefined
    } else if (running && this.clock === undefined) {
      this.now = Date.now()
      this.clock = setInterval(() => { this.now = Date.now() }, 1000)
    }
  }

  private turnStatus(turn: BotGroupTurn): string {
    if (!turn.startedAt) return turn.status
    const seconds = Math.max(0, Math.floor((this.now - turn.startedAt) / 1000))
    return `${turn.status} ${seconds < 60 ? `${seconds}s` : `${Math.floor(seconds / 60)}m ${seconds % 60}s`}`
  }

  private openLink(url: string): void {
    showOrcaActionSheet(this.getUIContext(), { title: '链接', message: url, sheets: [
      { title: '打开链接', action: () => this.onLink(url) }
    ] })
  }

  @Builder
  private replyContent(row: ChatRow) {
    if (row.text) OrcaMarkdown({ content: row.text, chat: true, color: this.color, surface: this.surface,
      onLink: (url: string) => this.openLink(url), readImage: (path: string) => this.session?.readImage(path) ?? Promise.resolve('') })
    ForEach(row.images ?? [], (image: ChatImage, index: number) => {
      OrcaChatImage({ item: image, color: this.color, surface: this.surface,
        readImage: (path: string) => this.session?.readImage(path) ?? Promise.resolve('') })
    }, (image: ChatImage, index: number) => `${index}:${image.path}`)
  }

  @Builder
  private memberRow(row: ChatRow, turnId: string) {
    Column({ space: 4 }) {
      if (row.tools?.length || row.mail || row.mergedEvents?.length) {
        Text(`${row.title} ${this.openDetails.includes(`${turnId}:${row.id}`) ? '⌄' : '›'}`)
          .fontColor(this.muted).fontSize(13).width('100%').padding({ top: 4, bottom: 4 })
          .accessibilityRole(AccessibilityRoleType.BUTTON).onClick(() => this.toggle(`${turnId}:${row.id}`))
        if (this.openDetails.includes(`${turnId}:${row.id}`)) {
          this.replyContent(row)
          ForEach(row.tools ?? [], (tool: ChatTool) => {
            Text([tool.title, tool.status, tool.command === tool.title ? '' : tool.command, tool.output].filter((text) => !!text).join('\n'))
              .fontColor(tool.failed ? '#E86C68' : this.color).fontSize(12).fontFamily('monospace').copyOption(CopyOptions.LocalDevice)
          }, (tool: ChatTool) => tool.id)
          ForEach(row.mergedEvents ?? [], (event: ChatRow) => {
            Text(event.title).fontColor(this.muted).fontSize(12)
            this.replyContent(event)
          }, (event: ChatRow) => event.id)
        }
      } else {
        if (row.title) Text(row.title).fontColor(this.muted).fontSize(12)
        this.replyContent(row)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private memberTurn(turn: BotGroupTurn) {
    Column({ space: 5 }) {
      Row({ space: 8 }) {
        Text(turn.name).fontColor(this.color).fontWeight(FontWeight.Medium).fontSize(13)
        Text(`${this.turnStatus(turn)}${turn.rows.some((row) => row.folded) ? this.openDetails.includes(turn.id) ? ' ⌄' : ' ›' : ''}`)
          .fontColor(this.muted).fontSize(12).layoutWeight(1)
          .onClick(() => { if (turn.rows.some((row) => row.folded)) this.toggle(turn.id) })
        if (turn.canStop) Button('■', { type: ButtonType.Normal }).width(32).height(28).fontSize(12)
          .fontColor(this.muted).backgroundColor(Color.Transparent).enabled(!this.busy).accessibilityText(`停止 ${turn.name}`)
          .onClick(() => this.operate('stop', turn.id))
      }.width('100%')
      if (turn.error) Text(turn.error).fontSize(13).fontColor(this.muted).copyOption(CopyOptions.LocalDevice)
      ForEach(turn.rows.filter((row) => !row.folded || this.openDetails.includes(turn.id))
        .concat(this.openDetails.includes(turn.id) ? turn.answer : turn.foldedAnswer), (row: ChatRow) => {
        this.memberRow(row, turn.id)
      }, (row: ChatRow) => row.id)
      if (turn.canReply || turn.at > 0) Row({ space: 6 }) {
        if (turn.at > 0) Text(new Date(turn.at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }))
          .fontColor(this.muted).fontSize(11)
        if (turn.canReply) Button('↩', { type: ButtonType.Normal }).width(32).height(26).fontSize(14)
          .fontColor(this.muted).backgroundColor(Color.Transparent).accessibilityText(`回复 ${turn.name}`).onClick(() => this.reply(turn))
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 8, bottom: 6 })
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.groupName || 'Bots 群聊').fontSize(18).fontColor(this.color).fontWeight(FontWeight.Medium).layoutWeight(1)
        Button('新对话').attributeModifier(orcaButton()).fontSize(13).enabled(this.ready && !this.busy && !this.draft.trim() && !this.attachments.length).onClick(() => this.operate('new'))
        Button('管理').attributeModifier(orcaButton()).fontSize(13).enabled(!this.busy && !this.draft.trim() && !this.attachments.length).onClick(this.onManage)
        Button('停止').attributeModifier(orcaButton('danger')).fontSize(13).enabled(this.ready && !this.busy).onClick(() => this.operate('stop'))
      }.width('100%')
      if (this.threads.length) {
        Select([{ value: '群聊' }, ...this.threads.map((item): SelectOption => ({ value: item.title }))])
          .selected(this.threads.findIndex((item) => item.id === this.thread) + 1)
          .enabled(!this.busy && !this.draft.trim() && !this.attachments.length).onSelect((index: number) => this.chooseThread(index))
      }
      if (this.hasOlder) Button('更早消息').attributeModifier(orcaButton()).height(32).fontSize(12).enabled(!this.busy).onClick(() => this.operate('older'))
      List({ scroller: this.scroller }) {
        ForEach(this.messages, (message: BotGroupMessage) => {
          ListItem() {
            Column({ space: 4 }) {
              Column({ space: 4 }) {
                Text(message.title).fontSize(12).fontColor(this.muted)
                if (message.detail) Text(message.detail).fontSize(15).fontColor(this.color).copyOption(CopyOptions.LocalDevice)
                ForEach(message.images, (image: ChatImage) => {
                  OrcaChatImage({ item: image, color: this.color, surface: this.surface,
                    readImage: (path: string) => this.session?.readImage(path) ?? Promise.resolve('') })
                }, (image: ChatImage, index: number) => `${index}:${image.path}`)
              }.alignItems(HorizontalAlign.Start).padding(message.owner ? 10 : 0).borderRadius(12)
                .backgroundColor(message.owner ? this.surface : Color.Transparent)
              if (message.owner) Text(new Date(message.at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }))
                .alignSelf(ItemAlign.End).fontColor(this.muted).fontSize(11)
              ForEach(message.turns, (turn: BotGroupTurn) => this.memberTurn(turn), (turn: BotGroupTurn) => turn.id)
              ForEach(message.remote, (ask: BotGroupRemote) => {
                Text(`${ask.title} · ${ask.status}`).fontColor(this.muted).fontSize(13)
                if (ask.detail) OrcaMarkdown({ content: ask.detail, chat: true, color: this.color, surface: this.surface,
                  onLink: (url: string) => this.openLink(url) })
                if (ask.shortened) Text('答复已截短').fontColor(this.muted).fontSize(12)
              }, (ask: BotGroupRemote) => ask.id)
            }.width('100%').padding(10).alignItems(HorizontalAlign.Start)
          }
        }, (message: BotGroupMessage) => message.id)
      }.layoutWeight(1).width('100%').onScrollIndex((_start: number, end: number) => this.followEnd = end >= this.messages.length - 1)
      if (!this.ready && !this.notice) LoadingProgress().width(28).height(28)
      if (this.notice) Text(this.notice).fontColor(this.muted).fontSize(13)
      ForEach(this.prompts.filter((row) => row.sessionId === this.promptMember), (row: BotGroupPrompt) => {
        this.pendingPrompt(row)
      }, (row: BotGroupPrompt) => row.sessionId)
      if (this.mentions.length) {
        Scroll() {
          Column() {
            ForEach(this.mentions, (item: DesktopItem) => {
              Row({ space: 8 }) {
                Text(`@${item.title}`).layoutWeight(1).fontSize(14).fontColor(this.color)
                if (item.detail) Text(item.detail).fontSize(12).fontColor(this.muted).maxLines(1)
              }.width('100%').padding(8).onClick(() => this.chooseMention(item))
            }, (item: DesktopItem) => item.id)
          }.width('100%')
        }.width('100%').constraintSize({ maxHeight: 160 }).backgroundColor(this.surface)
      }
      if (this.audience) Text(`回复 · ${this.audience}`).fontSize(13).fontColor(this.muted).width('100%')
      if (this.attachments.length) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.attachments, (image: ChatAttachment) => {
              Button(`${image.name} ×`).attributeModifier(orcaButton()).fontSize(12).enabled(!this.busy).accessibilityText(`移除 ${image.name}`).onClick(() => {
                this.session?.remove(image.id)
                this.attachments = this.attachments.filter((item) => item.id !== image.id)
              })
            }, (image: ChatAttachment) => image.id)
          }
        }.scrollable(ScrollDirection.Horizontal).width('100%')
      }
      Row({ space: 8 }) {
        if (this.canAttach) Button('+').width(36).height(36).accessibilityText('添加图片')
          .enabled(this.ready && !this.busy).onClick(() => this.attach())
        TextArea({ text: this.draft, placeholder: '群聊消息', controller: this.composer }).height(56).layoutWeight(1)
          .id('orca-group-composer')
          .fontColor(this.color).backgroundColor(this.surface).onChange((value: string) => {
            if (value !== this.draft) {
              let tail = 0
              while (tail < Math.min(this.draft.length, value.length) &&
                this.draft[this.draft.length - 1 - tail] === value[value.length - 1 - tail]) tail += 1
              this.caret = value.length - tail
            }
            this.draft = value
            this.refreshComposer()
          }).onTextSelectionChange((start: number, end: number) => {
            this.caret = start === end ? end : 0
            this.refreshComposer()
          })
        Button('发送').attributeModifier(orcaButton('primary')).enabled(this.ready && !this.busy && (!!this.draft.trim() || this.attachments.length > 0)).onClick(() => this.operate('send'))
      }.width('100%')
    }.width('100%').layoutWeight(1).padding(12)
  }
}
