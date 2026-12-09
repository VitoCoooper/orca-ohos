import { orcaButton } from '../theme/OrcaButtonStyle'
import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { DesktopItem, QuickCommand, QuickCommandRun, QuickCommands } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'

@Component
export struct OrcaQuickCommands {
  @Prop @Watch('back') backRequest: number = 0
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  session?: QuickCommands
  afterTab: () => string = () => ''
  onExit: () => void = () => {}
  onRun: (result: QuickCommandRun) => void = () => {}
  @State private rows: QuickCommand[] = []
  @State private agents: DesktopItem[] = []
  @State private search: string = ''
  @State private draft?: QuickCommand = undefined
  @State private busy: boolean = false
  @State private ready: boolean = false
  @State private error: string = ''
  private visible: boolean = false

  aboutToAppear(): void { this.visible = true; this.load() }
  aboutToDisappear(): void { this.visible = false }

  private back(): void {
    if (this.busy) return
    if (this.draft) { this.draft = undefined; this.error = '' }
    else this.onExit()
  }

  private async load(): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    this.ready = false
    try {
      const rows = await this.session.list()
      if (this.visible) { this.rows = rows; this.ready = true }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async agentChoices(): Promise<void> {
    if (!this.session || this.busy || this.agents.length) return
    this.busy = true
    this.error = ''
    try {
      const agents = await this.session.agents()
      if (this.visible) this.agents = agents
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private edit(command?: QuickCommand): void {
    if (this.busy || !this.ready) return
    this.error = ''
    this.draft = command ? { id: command.id, label: command.label, kind: command.kind, body: command.body,
      repoOnly: command.repoOnly, agent: command.agent, appendEnter: command.appendEnter } : { id: '', label: '', kind: 'terminal-command', body: '', repoOnly: false,
      agent: '', appendEnter: true }
    if (command?.kind === 'agent-prompt') this.agentChoices()
  }

  private async save(command: QuickCommand, remove: boolean = false): Promise<void> {
    if (!this.session || this.busy || !this.ready) return
    this.busy = true
    this.error = ''
    try {
      const rows = await this.session.save(command, remove)
      if (this.visible) { this.rows = rows; this.draft = undefined }
    } catch (error) {
      if (this.visible) { this.error = (error as Error).message; this.ready = false }
    } finally { if (this.visible) this.busy = false }
  }

  private async run(command: QuickCommand): Promise<void> {
    if (!this.session || this.busy || !this.ready) return
    this.busy = true
    this.error = ''
    try {
      const result = await this.session.run(command.id, this.afterTab())
      if (this.visible) this.onRun(result)
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private confirmDelete(command: QuickCommand): void {
    showOrcaAlertDialog(this.getUIContext(), { title: '删除快速命令？', message: command.label,
      primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '删除', action: () => this.save(command, true) } })
  }

  private filtered(repoOnly: boolean): QuickCommand[] {
    const query = this.search.trim().toLowerCase()
    return this.rows.filter((row) => row.repoOnly === repoOnly && `${row.label}\n${row.body}`.toLowerCase().includes(query))
  }

  private update(field: string, value: string): void {
    const command = this.draft
    if (!command || this.busy) return
    this.draft = { id: command.id, label: field === 'label' ? value : command.label,
      kind: field === 'kind' ? value : command.kind, body: field === 'body' ? value : command.body,
      repoOnly: field === 'scope' ? value === 'repo' : command.repoOnly,
      agent: field === 'agent' ? value : command.agent, appendEnter: field === 'enter' ? value === 'true' : command.appendEnter }
  }

  @Builder
  private editor(command: QuickCommand) {
    TextInput({ text: command.label, placeholder: '名称' }).fontColor(this.theme.textPrimary).maxLength(80)
      .enabled(!this.busy).onChange((label: string) => this.update('label', label))
    Select([{ value: '终端命令' }, { value: 'Agent 提示词' }]).selected(command.kind === 'agent-prompt' ? 1 : 0)
      .enabled(!this.busy)
      .onSelect((index: number) => {
        this.update('kind', index === 1 ? 'agent-prompt' : 'terminal-command')
        if (index === 1) this.agentChoices()
      })
    if (command.kind === 'agent-prompt' && this.agents.length) {
      Select(this.agents.map((agent: DesktopItem): SelectOption => ({ value: agent.title })))
        .selected(this.agents.findIndex((agent: DesktopItem) => agent.id === command.agent)).value(command.agent || '选择 Agent')
        .enabled(!this.busy).onSelect((index: number) => this.update('agent', this.agents[index].id))
    } else if (command.kind === 'agent-prompt' && !this.busy) {
      Button('重新读取可用 Agent').attributeModifier(orcaButton()).onClick(() => this.agentChoices())
    }
    TextArea({ text: command.body, placeholder: command.kind === 'agent-prompt' ? '提示词' : '命令内容' })
      .fontColor(this.theme.textPrimary).height(145).maxLength(command.kind === 'terminal-command' ? 4000 : 20000)
      .enabled(!this.busy).onChange((body: string) => this.update('body', body))
    if (command.kind === 'terminal-command') {
      Row() {
        Text('按下回车执行').fontColor(this.theme.textPrimary).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: command.appendEnter })
          .enabled(!this.busy).onChange((appendEnter: boolean) => this.update('enter', String(appendEnter)))
      }.width('100%')
    }
    if (this.session?.canUseRepo) {
      Select([{ value: '全局' }, { value: '当前仓库' }]).selected(command.repoOnly ? 1 : 0)
        .enabled(!this.busy).onSelect((index: number) => this.update('scope', index === 1 ? 'repo' : 'global'))
    }
    Button('保存').attributeModifier(orcaButton('primary')).enabled(this.ready && !this.busy && !!command.label.trim() && !!command.body.trim() &&
      (command.kind !== 'agent-prompt' || !!command.agent)).onClick(() => this.save(command))
  }

  @Builder
  private commandGroup(title: string, rows: QuickCommand[]) {
    if (rows.length) Text(title).fontColor(this.theme.textSecondary).fontSize(13).width('100%')
    ForEach(rows, (row: QuickCommand) => {
      Column({ space: 5 }) {
        Text(row.label).fontColor(this.theme.textPrimary).width('100%')
        Text(row.body).fontColor(this.theme.textSecondary).fontSize(13).maxLines(2).width('100%')
        Row({ space: 6 }) {
          Button('运行').enabled(this.ready && !this.busy).onClick(() => this.run(row))
          Button('编辑').enabled(this.ready && !this.busy).onClick(() => this.edit(row))
          Button('删除').enabled(this.ready && !this.busy).onClick(() => this.confirmDelete(row))
        }.width('100%')
      }.padding(10).width('100%').backgroundColor(this.theme.bgPanel).borderRadius(10)
    }, (row: QuickCommand) => JSON.stringify(row))
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button('返回').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.back())
        Text(this.draft ? this.draft.id ? '编辑快速命令' : '新建快速命令' : '快速命令')
          .fontColor(this.theme.textPrimary).fontSize(18).layoutWeight(1)
        if (!this.draft) Button('新建').attributeModifier(orcaButton()).enabled(this.ready && !this.busy).onClick(() => this.edit())
      }.width('100%').padding(14)
      Scroll() {
        Column({ space: 10 }) {
          if (this.draft) this.editor(this.draft)
          else {
            TextInput({ text: this.search, placeholder: '搜索快速命令' }).fontColor(this.theme.textPrimary)
              .onChange((value: string) => this.search = value)
            this.commandGroup('当前仓库', this.filtered(true))
            this.commandGroup('全局', this.filtered(false))
            if (this.ready && !this.filtered(true).length && !this.filtered(false).length) {
              Text(this.search.trim() ? '没有匹配的命令' : '暂无快速命令').fontColor(this.theme.textSecondary)
            }
          }
          if (this.busy) LoadingProgress().width(26).height(26)
          if (this.error) Text(this.error).fontColor(this.theme.statusRed).width('100%')
          if (!this.ready && !this.busy) Button('重试读取').attributeModifier(orcaButton()).onClick(() => this.load())
        }.alignItems(HorizontalAlign.Start).padding(14).width('100%')
      }.width('100%').layoutWeight(1).align(Alignment.TopStart)
    }.width('100%').layoutWeight(1)
  }
}
