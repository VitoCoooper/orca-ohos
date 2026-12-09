import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { BotChatRow, BotChatsSession, BotChatsView, BotDestination, DesktopItem } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'

@Component
export struct OrcaBotChats {
  session?: BotChatsSession
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('refresh') online: boolean = false
  onOpen: (destination: BotDestination) => void = () => {}
  @State private view?: BotChatsView = undefined
  @State private query: string = ''
  @State private foldedOpen: string[] = []
  @State private limit: number = 12
  @State private busy: boolean = false
  @State private error: string = ''
  private visible: boolean = false
  private serial: number = 0
  private timer: number = -1

  aboutToAppear(): void { this.visible = true; this.refresh() }
  aboutToDisappear(): void { this.visible = false; clearTimeout(this.timer); this.serial += 1 }

  private refresh(): void {
    clearTimeout(this.timer)
    if (this.visible && this.online) void this.load()
    else { this.serial += 1; this.busy = false }
  }

  private search(value: string): void {
    this.query = value
    this.serial += 1
    this.busy = false
    clearTimeout(this.timer)
    if (this.online) this.timer = setTimeout(() => this.load(), 220)
  }

  private async run(action: (current: () => boolean) => Promise<void>): Promise<void> {
    const serial = ++this.serial
    const current = () => this.visible && this.online && serial === this.serial
    this.busy = true
    this.error = ''
    try { await action(current) }
    catch (error) { if (current()) this.error = (error as Error).message || '无法读取对话。' }
    finally { if (current()) this.busy = false }
  }

  private async load(): Promise<void> {
    await this.run(async (current) => {
      const view = await this.session?.list(this.query)
      if (current() && view) { this.view = view; this.limit = 12 }
    })
  }

  private async expand(chatId: string, part: string): Promise<void> {
    if (this.busy || !this.online) return
    await this.run(async (current) => {
      const view = await this.session?.expand(chatId, part)
      if (current() && view) this.view = view
    })
  }

  private async open(chat: string, worker: string = ''): Promise<void> {
    if (this.busy || !this.online) return
    await this.run(async (current) => {
      const value = await this.session?.open(chat, worker, current)
      if (current() && value) this.onOpen(value)
    })
  }

  private chatMenu(chat: BotChatRow): void {
    if (!this.online || this.busy || !chat.canDelete) return
    const serial = this.serial
    showOrcaActionSheet(this.getUIContext(), { title: chat.title, message: '', sheets: [
      { title: '打开', action: () => this.open(chat.id) },
      { title: '删除对话', action: () => showOrcaAlertDialog(this.getUIContext(), {
        title: '删除此对话？', message: '这将从所属电脑永久删除此对话，无法撤销。',
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '删除', fontColor: this.theme.statusRed, action: () => {
          if (!this.online || this.busy || serial !== this.serial || !this.visible) return
          void this.run(async (current) => {
            const view = await this.session?.remove(chat.id, current)
            if (current() && view) {
              this.view = view
              await this.load()
            }
          })
        } }
      }) }
    ] }, this.theme)
  }

  @Builder
  private link(label: string, execute: () => void) {
    Button(label, { type: ButtonType.Normal }).fontSize(13).backgroundColor(Color.Transparent).fontColor(this.theme.textPrimary)
      .height(34).enabled(this.online && !this.busy).onClick(execute)
  }

  @Builder
  private row(title: string, detail: string, strong: boolean = false) {
    Column({ space: 4 }) {
      Text(title).fontSize(15).fontWeight(strong ? FontWeight.Bold : FontWeight.Medium).fontColor(this.theme.textPrimary).maxLines(1)
      if (detail) Text(detail).fontSize(13).fontColor(this.theme.textSecondary).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.alignItems(HorizontalAlign.Start).padding({ top: 11, bottom: 11 }).layoutWeight(1)
  }

  @Builder
  private chat(chat: BotChatRow) {
    Column() {
      Row() {
        Row() { this.row(chat.title, chat.detail, chat.unread) }.layoutWeight(1)
          .enabled(chat.enabled !== false && this.online && !this.busy).onClick(() => this.open(chat.id))
          .gesture(LongPressGesture().onAction(() => this.chatMenu(chat)))
        if (chat.lastActiveAt > 0) Text(new Date(chat.lastActiveAt).toLocaleDateString()).fontColor(this.theme.textMuted).fontSize(11)
        if (chat.foldable) {
          Button(this.foldedOpen.includes(chat.id) ? '⌄' : '›').width(36).height(36).fontSize(18)
            .fontColor(this.theme.textSecondary).backgroundColor(Color.Transparent)
            .accessibilityText(this.foldedOpen.includes(chat.id) ? '折叠子任务' : '展开子任务').onClick(() => {
              this.foldedOpen = this.foldedOpen.includes(chat.id) ? this.foldedOpen.filter((id) => id !== chat.id) : [...this.foldedOpen, chat.id]
            })
        }
      }.width('100%')
      if (this.view?.searching || this.foldedOpen.includes(chat.id)) {
        ForEach(chat.workers, (worker: DesktopItem) => {
          Row() { this.row(worker.title, worker.detail) }.padding({ left: 20 }).width('100%')
            .enabled(worker.enabled !== false && this.online && !this.busy).onClick(() => this.open(chat.id, worker.id))
        }, (worker: DesktopItem) => `${worker.id}:${worker.detail}`)
        if (chat.moreRunning > 0) this.link(`再显示 ${Math.min(8, chat.moreRunning)} 个运行中任务`, () => this.expand(chat.id, 'running'))
        if (chat.earlier > 0) this.link(`显示 ${Math.min(8, chat.earlier)} 个更早任务`, () => this.expand(chat.id, 'earlier'))
        if (chat.stepped) this.link('少显示一些', () => this.expand(chat.id, 'reset'))
      }
      Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 12, right: 8 }).backgroundColor(this.theme.bgPanel)
  }

  build() {
    Scroll() {
      Column({ space: 10 }) {
        TextInput({ text: this.query, placeholder: '搜索对话和子任务' }).maxLength(200).width('100%')
          .fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel).enabled(this.online).onChange((value: string) => this.search(value))
        if (!this.online) Text('电脑未连接').fontSize(13).fontColor(this.theme.textMuted)
        if (this.error) {
          Text(this.error).fontSize(13).fontColor(this.theme.statusRed)
          this.link('重试', () => this.refresh())
        }
        if (this.busy) LoadingProgress().width(24).height(24)
        if (this.view && !this.view.rows.length && !this.busy && !this.error) {
          Text(this.view.searching ? '没有找到匹配的对话或子任务' : '暂无对话。').fontSize(14).fontColor(this.theme.textMuted)
        }
        Column() {
          ForEach(this.view?.rows.slice(0, this.limit) ?? [], (chat: BotChatRow) => { this.chat(chat) }, (chat: BotChatRow) => chat.id)
        }.width('100%').borderRadius(12).clip(true)
        if ((this.view?.rows.length ?? 0) > this.limit) this.link('显示更多对话', () => { this.limit += 12 })
        if (this.limit > 12) this.link('少显示一些', () => { this.limit = 12 })
        if (this.view && this.view.more > 0) Text(`还有 ${this.view.more} 条结果，请缩小搜索范围。`).fontSize(13).fontColor(this.theme.textMuted)
      }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
    }.layoutWeight(1).width('100%').align(Alignment.TopStart)
  }
}
