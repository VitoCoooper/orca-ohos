import { orcaButton } from '../theme/OrcaButtonStyle'
import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { BotGroupList, BotGroupManager, BotGroupRow, BotOrderRow, DesktopItem } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'

@Component
export struct OrcaBotGroups {
  session?: BotGroupManager
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('back') backRequest: number = 0
  onExit: () => void = () => {}
  onOpen: (id: string) => void = () => {}
  @State private rooms: BotGroupRow[] = []
  @State private bots: DesktopItem[] = []
  @State private order: BotOrderRow[] = []
  @State private reordering: boolean = false
  @State private editing: boolean = false
  @State private group?: BotGroupRow = undefined
  @State private name: string = ''
  @State private picks: string[] = []
  @State private busy: boolean = false
  @State private error: string = ''
  private alive: boolean = false

  aboutToAppear(): void { this.alive = true; this.load() }
  aboutToDisappear(): void { this.alive = false; this.session?.dispose() }

  private back(): void {
    if (this.busy) return
    if (this.reordering) { this.reordering = false; this.error = ''; return }
    if (this.editing) { this.editing = false; this.error = ''; return }
    this.onExit()
  }

  private async load(): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const data = await this.session.load()
      if (this.alive) this.apply(data)
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private apply(data: BotGroupList): void {
    this.rooms = data.rooms
    this.bots = data.bots
    this.order = data.order
    if (this.order.length < 2) this.reordering = false
  }

  private async startReorder(): Promise<void> {
    await this.load()
    if (this.alive && !this.error && this.order.length >= 2) this.reordering = true
  }

  private async move(from: number, to: number): Promise<void> {
    const session = this.session
    if (!session || this.busy || from === to || !this.order[from] || !this.order[to]) return
    const shown = this.order
    const keys = shown.map((row: BotOrderRow) => row.id)
    keys.splice(to, 0, keys.splice(from, 1)[0])
    this.error = ''
    this.busy = true
    try {
      const data = await session.reorder(shown, keys)
      if (this.alive) this.apply(data)
    } catch (error) {
      const data = await session.load().catch(() => undefined)
      if (this.alive) {
        if (data) this.apply(data)
        this.error = (error as Error).message
      }
    } finally { if (this.alive) this.busy = false }
  }

  private edit(group?: BotGroupRow): void {
    if (this.busy) return
    this.group = group
    this.name = group?.title ?? ''
    this.picks = [...(group?.bots ?? [])]
    this.error = ''
    this.editing = true
  }

  private update(group: BotGroupRow): void {
    const existing = this.rooms.some((room) => room.id === group.id)
    this.rooms = existing ? this.rooms.map((room) => room.id === group.id ? group : room) : [...this.rooms, group]
  }

  private async save(): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const room = await this.session.save({ id: this.group?.id ?? '', revision: this.group?.revision ?? 0,
        name: this.name, bots: this.picks })
      if (!this.alive) return
      this.update(room)
      this.editing = false
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private async setReply(group: BotGroupRow, kind: string, bot: string = ''): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const row = await this.session.reply(group.id, group.revision, kind, bot)
      if (this.alive) this.update(row)
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private async remove(group: BotGroupRow): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      await this.session.remove(group.id)
      if (this.alive) this.rooms = this.rooms.filter((room) => room.id !== group.id)
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private replyLabel(group: BotGroupRow): string {
    if (group.reply === 'all') return '所有成员'
    if (group.reply === 'bot') return this.bots.find((bot) => bot.id === group.defaultBot)?.title ?? '指定成员'
    return '仅被提及的成员'
  }

  private selectReply(group: BotGroupRow): void {
    const actions: SheetInfo[] = [
      { title: '仅被提及的成员', action: () => { this.setReply(group, 'mentions') } },
      { title: '所有成员', action: () => { this.setReply(group, 'all') } }
    ]
    for (const bot of this.bots.filter((item) => group.bots.includes(item.id))) {
      actions.push({ title: bot.title, action: () => { this.setReply(group, 'bot', bot.id) } })
    }
    showOrcaActionSheet(this.getUIContext(), { title: '默认回复方式', message: '', sheets: actions }, this.theme)
  }

  private actions(group: BotGroupRow): void {
    if (this.busy) return
    showOrcaActionSheet(this.getUIContext(), { title: group.title, message: `默认回复 · ${this.replyLabel(group)}`, sheets: [
      { title: '编辑名称和成员', action: () => this.edit(group) },
      { title: '默认回复方式', action: () => this.selectReply(group) },
      { title: '删除群聊', action: () => {
        showOrcaAlertDialog(this.getUIContext(), { title: `删除「${group.title}」？`, message: '保留群聊里的 Bots。',
          primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '删除', action: () => { this.remove(group) } } })
      } }
    ] }, this.theme)
  }

  @Builder
  private form() {
    Column({ space: 12 }) {
      TextInput({ text: this.name, placeholder: '群聊名称' }).width('100%').fontColor(this.theme.textPrimary)
        .backgroundColor(this.theme.bgPanel).enabled(!this.busy).onChange((value: string) => { this.name = value })
      Text(this.group?.remoteMembers.length ? '本机成员' : '选择成员')
        .fontSize(13).fontColor(this.theme.textSecondary).width('100%')
      ForEach(this.bots, (bot: DesktopItem) => {
        Row() {
          Text(bot.title).fontSize(16).fontColor(this.theme.textPrimary).layoutWeight(1)
          if (this.picks.includes(bot.id)) SymbolGlyph($r('sys.symbol.checkmark')).fontSize(18).fontColor([this.theme.accentBlue])
        }.width('100%').padding(12).borderRadius(10).backgroundColor(this.theme.bgPanel).onClick(() => {
          if (!this.busy) this.picks = this.picks.includes(bot.id) ? this.picks.filter((id) => id !== bot.id) : [...this.picks, bot.id]
        })
      }, (bot: DesktopItem) => bot.id)
      if (this.group?.remoteMembers.length) {
        Text('其他电脑上的成员').fontSize(13).fontColor(this.theme.textSecondary).width('100%')
        ForEach(this.group?.remoteMembers ?? [], (bot: DesktopItem) => {
          Column({ space: 4 }) {
            Text(bot.title).fontSize(16).fontColor(this.theme.textPrimary)
            Text(bot.detail).fontSize(13).fontColor(this.theme.textSecondary)
          }.width('100%').padding(12).alignItems(HorizontalAlign.Start).borderRadius(10).backgroundColor(this.theme.bgPanel)
        }, (bot: DesktopItem) => bot.id)
        Text('请在群聊所属电脑的 Orca 中添加或移除这些成员。')
          .fontSize(13).fontColor(this.theme.textSecondary).width('100%')
      }
      Button(this.group ? '保存' : '创建').attributeModifier(orcaButton('primary')).enabled(!this.busy && !!this.name.trim() && this.picks.length >= (this.group ? 1 : 2))
        .onClick(() => this.save())
    }.width('100%')
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.ic_chevron_left')).width(20).height(20).colorFilter(orcaIconTint(this.theme.textPrimary))
        }.width(42).height(42).padding(0).backgroundColor(Color.Transparent).accessibilityText('返回').onClick(() => this.back())
        Text(this.reordering ? '重新排列 Bots' : this.editing ? (this.group ? '编辑群聊' : '新建群聊') : 'Bots 群聊')
          .fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (this.reordering) Button('完成').attributeModifier(orcaButton('primary')).fontSize(13).enabled(!this.busy).onClick(() => this.back())
        else if (!this.editing) {
          if (this.order.length >= 2) Button('重新排列').attributeModifier(orcaButton()).fontSize(13).enabled(!this.busy).onClick(() => this.startReorder())
          Button('新建').attributeModifier(orcaButton()).fontSize(13).enabled(!this.busy && this.bots.length >= 2).onClick(() => this.edit())
        }
      }.width('100%').height(52).padding({ left: 6, right: 16 })
      if (this.reordering) {
        List({ space: 1 }) {
          ForEach(this.order, (row: BotOrderRow) => {
            ListItem() {
              Row({ space: 12 }) {
                Text(row.title).fontSize(16).fontColor(this.theme.textPrimary).layoutWeight(1).maxLines(1)
                if (row.detail) Text(row.detail).fontSize(12).fontColor(this.theme.textSecondary)
                Column({ space: 3 }) {
                  Divider().strokeWidth(1).color(this.theme.textSecondary)
                  Divider().strokeWidth(1).color(this.theme.textSecondary)
                  Divider().strokeWidth(1).color(this.theme.textSecondary)
                }.width(16).accessibilityText('拖动排序')
              }.width('100%').height(56).padding({ left: 16, right: 16 }).backgroundColor(this.theme.sheetGroup)
            }
          }, (row: BotOrderRow) => row.id).onMove((from: number, to: number) => { this.move(from, to) })
        }.width('100%').layoutWeight(1).padding({ left: 16, right: 16 }).enabled(!this.busy)
        if (this.busy) LoadingProgress().width(24).height(24).color(this.theme.textSecondary)
        if (this.error) Text(this.error).fontSize(13).fontColor(this.theme.statusRed).width('100%').padding(16)
      } else Scroll() {
        Column({ space: 12 }) {
          if (this.error) {
            Text(this.error).fontSize(13).fontColor(this.theme.statusRed).width('100%')
            if (!this.editing) Button('重试').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.load())
          }
          if (this.editing) this.form()
          else {
            ForEach(this.rooms, (room: BotGroupRow) => {
              Row({ space: 8 }) {
                Column({ space: 4 }) {
                  Text(room.title).fontSize(16).fontColor(this.theme.textPrimary).maxLines(1)
                  Text(room.detail || `${room.bots.length + room.remoteMembers.length} 个成员`)
                    .fontSize(13).fontColor(this.theme.textSecondary).maxLines(1)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start).onClick(() => { if (!this.busy) this.onOpen(room.id) })
                Button({ type: ButtonType.Normal }) {
                  Image($r('app.media.ic_more')).width(20).height(20).colorFilter(orcaIconTint(this.theme.textSecondary))
                }.width(40).height(40).padding(0).backgroundColor(Color.Transparent)
                  .accessibilityText(`${room.title}，更多操作`).onClick(() => this.actions(room))
              }.width('100%').padding({ left: 16, right: 8, top: 8, bottom: 8 }).borderRadius(12).backgroundColor(this.theme.bgPanel)
            }, (room: BotGroupRow) => JSON.stringify(room))
            if (!this.rooms.length && !this.busy && !this.error) Text(this.bots.length < 2 ?
              '这台电脑至少需要两个 Bot 才能新建群聊。' : '暂无群聊').fontSize(15).fontColor(this.theme.textSecondary)
          }
          if (this.busy) LoadingProgress().width(24).height(24).color(this.theme.textSecondary)
        }.width('100%').constraintSize({ maxWidth: 700 }).padding({ left: 16, right: 16, bottom: 24 })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').layoutWeight(1)
  }
}
