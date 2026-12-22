import { orcaButton } from '../theme/OrcaButtonStyle'
import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { pasteboard } from '@kit.BasicServicesKit'
import { BotAutomation, BotAutomationEdit, BotAutomationEditor, BotAutomationTargetChoice, BotDestination, BotConnectorBrowserPage, BotGoogleView, BotGitHubAccount, BotGitHubOrg, BotGitHubView, BotLinearRow, BotLinearView, BotModelOptions, BotSettingsSession, BotSettingsView, BotWebhook, DesktopConnection, DesktopItem, HomeAutomationRun } from '../orca/mobile'
import { OrcaBrowser } from './OrcaBrowser'
import { OrcaBotWebhooks } from './OrcaBotWebhooks'
import { LengthMetrics } from '@kit.ArkUI'
import { OrcaTheme, ORCA_DARK_THEME } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'

@Component
export struct OrcaBotSettings {
  session?: BotSettingsSession
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('back') backRequest: number = 0
  onExit: () => void = () => {}
  onChat: (destination: BotDestination) => void = () => {}
  onShuffle: (avatar: string) => string = () => ''
  @State private bot?: BotSettingsView = undefined
  @State private name: string = ''
  @State private avatar: string = ''
  @State private editing: boolean = false
  @State private modelOpen: boolean = false
  @State private choices?: BotModelOptions = undefined
  @State private connectorsOpen: boolean = false
  @State private webhooksOpen: boolean = false
  @State private webhookCount: number = 0
  @State private webhooksBack: number = 0
  @State private addingConnector: boolean = false
  @State private githubOpen: boolean = false
  @State private github?: BotGitHubView = undefined
  @State private githubOrg: string = ''
  @State private githubDefaultAccount?: BotGitHubAccount = undefined
  @State private githubDefaultBots: DesktopItem[] = []
  @State private githubTryIt: boolean = false
  @State private linearOpen: boolean = false
  @State private linear?: BotLinearView = undefined
  @State private linearWorkspace: string = ''
  @State private linearChoosingDefault: boolean = false
  @State private linearDefaultBots: DesktopItem[] = []
  @State private linearTryIt: boolean = false
  @State private connecting: string = ''
  @State private connectorPage?: BotConnectorBrowserPage = undefined
  @State private googleOpen: boolean = false
  @State private google?: BotGoogleView = undefined
  @State private googleConnecting: boolean = false
  @State private googlePage?: BotConnectorBrowserPage = undefined
  @State private googleBrowserOpen: boolean = false
  @Prop desktop?: DesktopConnection = undefined
  @Prop @Watch('refreshConnectorWhenForeground') foreground: boolean = true
  onLink: (url: string) => void = () => {}
  @State private automationOpen: boolean = false
  @State private automations: BotAutomation[] = []
  @State private automationId: string = ''
  @State private automationEditor?: BotAutomationEditor = undefined
  @State private automationDraft?: BotAutomationEdit = undefined
  @State private history?: BotAutomation = undefined
  @State private runs: HomeAutomationRun[] = []
  @State private run?: HomeAutomationRun = undefined
  @State private busy: boolean = false
  @State private error: string = ''
  private visible: boolean = false
  private googleRequest: number = 0
  private connectorRequest: number = 0

  aboutToAppear(): void { this.visible = true; this.load() }
  aboutToDisappear(): void {
    this.visible = false
    this.cancelGoogle()
    this.connectorRequest += 1
    this.session?.cancelConnector(false)
  }

  private back(): void {
    if (this.webhooksOpen) { this.webhooksBack += 1; return }
    if (this.googleConnecting) { this.cancelGoogle(); return }
    if (this.connecting) { this.cancelConnector(); return }
    if (this.busy) return
    if (this.editing) { this.editing = false; this.error = '' }
    else if (this.modelOpen) { this.modelOpen = false; this.error = '' }
    else if (this.googleOpen) { this.googleOpen = false; this.error = '' }
    else if (this.githubTryIt) this.githubTryIt = false
    else if (this.githubDefaultAccount) this.githubDefaultAccount = undefined
    else if (this.githubOpen && this.githubOrg) this.githubOrg = ''
    else if (this.githubOpen) { this.githubOpen = false; this.error = '' }
    else if (this.linearTryIt) this.linearTryIt = false
    else if (this.linearChoosingDefault) { this.linearChoosingDefault = false; this.error = '' }
    else if (this.linearOpen) { this.linearOpen = false; this.error = '' }
    else if (this.addingConnector) this.addingConnector = false
    else if (this.connectorsOpen) { this.connectorsOpen = false; this.error = '' }
    else if (this.run) { this.run = undefined; this.error = '' }
    else if (this.history) { this.history = undefined; this.runs = []; this.error = '' }
    else if (this.automationId) this.leaveAutomation(() => this.closeAutomation())
    else if (this.automationOpen) { this.automationOpen = false; this.error = '' }
    else this.onExit()
  }

  private async loadRuns(row: BotAutomation): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.history = row
    this.busy = true
    this.error = ''
    try {
      const runs = await session.automationRuns(row.id)
      if (this.visible) this.runs = runs
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async openRun(run: HomeAutomationRun): Promise<void> {
    const session = this.session
    const history = this.history
    if (!session || !history || this.busy) return
    this.run = run
    this.busy = true
    this.error = ''
    try {
      const result = await session.automationRun(history.id, run.id)
      if (this.visible && result) this.run = result
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async editAutomation(row: BotAutomation, action: string = 'edit'): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const destination = await this.session.automationDraft(row.id, action)
      if (this.visible) this.onChat(destination)
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async openAutomation(row: BotAutomation): Promise<void> {
    if (!this.session || this.busy) return
    this.automationId = row.id
    this.automationEditor = undefined
    this.automationDraft = undefined
    this.busy = true
    this.error = ''
    try {
      const editor = await this.session.automationEditor(row.id)
      if (this.visible) {
        this.automationEditor = editor
        this.automationDraft = this.copyAutomationDraft(editor.draft)
      }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private copyAutomationDraft(draft: BotAutomationEdit): BotAutomationEdit {
    return { name: draft.name, prompt: draft.prompt, rrule: draft.rrule, eventsOnly: draft.eventsOnly,
      botId: draft.botId, agent: draft.agent, runsIn: draft.runsIn, resultKind: draft.resultKind,
      resultPlace: draft.resultPlace, letBotReact: draft.letBotReact }
  }

  private automationChanged(): boolean {
    return !!this.automationDraft && JSON.stringify(this.automationDraft) !== JSON.stringify(this.automationEditor?.draft)
  }

  private leaveAutomation(action: () => void): void {
    if (this.busy) return
    if (!this.automationChanged()) { action(); return }
    showOrcaAlertDialog(this.getUIContext(), { title: '放弃修改？', message: '未保存的自动化修改会丢失。',
      primaryButton: { value: '继续编辑', action: () => {} },
      secondaryButton: { value: '放弃修改', action } })
  }

  private closeAutomation(): void {
    this.automationId = ''
    this.automationEditor = undefined
    this.automationDraft = undefined
    this.error = ''
  }

  private async saveAutomation(): Promise<void> {
    if (!this.automationEditor || !this.automationDraft || this.busy || !this.automationChanged()) return
    this.busy = true
    this.error = ''
    try {
      await this.automationEditor.save(this.automationDraft)
      if (this.visible) {
        this.closeAutomation()
        this.busy = false
        await this.loadAutomations()
      }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async loadAutomations(): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.automationOpen = true
    this.busy = true
    this.error = ''
    try {
      const rows = await session.automations()
      if (this.visible) this.automations = rows
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async changeAutomation(row: BotAutomation, action: string, enabled?: boolean): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      await session.automation(row.id, action, enabled)
      if (!this.visible) return
      this.busy = false
      await this.loadAutomations()
      if (action === 'run' && !this.error) this.getUIContext().getPromptAction().showToast({ message: '已加入运行队列' })
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  @Builder
  private automationRows() {
    ForEach(this.automations, (row: BotAutomation) => {
      Column({ space: 6 }) {
        Row() {
          Text(row.title).fontSize(16).fontColor(this.theme.textPrimary).layoutWeight(1)
          if (!row.wait) Toggle({ type: ToggleType.Switch, isOn: row.enabled === true }).enabled(!this.busy)
            .onChange((enabled: boolean) => { if (enabled !== row.enabled) this.changeAutomation(row, 'enabled', enabled) })
        }.width('100%')
        if (row.detail) Text(row.detail).fontSize(13).fontColor(this.theme.textSecondary).width('100%')
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
          if (row.scheduled && !row.wait) Button('立即运行').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.changeAutomation(row, 'run'))
          if (!row.wait) Button('编辑').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.openAutomation(row))
          if (!row.wait) Button('运行记录').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.loadRuns(row))
          Button(row.wait ? '取消等待' : '删除').attributeModifier(orcaButton('danger')).enabled(!this.busy).onClick(() => {
            showOrcaAlertDialog(this.getUIContext(), { message: row.wait ? `取消等待「${row.title}」？` : `删除「${row.title}」及其保留的运行记录？`,
              primaryButton: { value: '返回', action: () => {} },
              secondaryButton: { value: row.wait ? '取消等待' : '删除', action: () => this.changeAutomation(row, 'delete') } })
          })
        }.width('100%')
      }.width('100%').padding(12).backgroundColor(this.theme.bgPanel).borderRadius(10)
    }, (row: BotAutomation) => JSON.stringify(row))
    if (!this.busy && !this.error && !this.automations.length) Text('暂无自动化。').fontColor(this.theme.textSecondary)
  }

  @Builder
  private automationFields(draft: BotAutomationEdit, editor: BotAutomationEditor) {
    Text('名称').fontSize(13).fontColor(this.theme.textSecondary)
    TextInput({ text: draft.name }).fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel)
      .enabled(!this.busy).onChange((value: string) => { draft.name = value; this.automationDraft = this.copyAutomationDraft(draft) })
    Text('执行什么').fontSize(13).fontColor(this.theme.textSecondary)
    TextArea({ text: draft.prompt }).height(112).fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel)
      .enabled(!this.busy).onChange((value: string) => { draft.prompt = value; this.automationDraft = this.copyAutomationDraft(draft) })
    Text('运行时间').fontSize(13).fontColor(this.theme.textSecondary)
    if (editor.hasEvents) {
      Row({ space: 8 }) {
        Text('只在事件发生时运行').fontColor(this.theme.textPrimary).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: draft.eventsOnly }).enabled(!this.busy).onChange((value: boolean) => {
          draft.eventsOnly = value
          if (!value && draft.resultKind === 'thread') draft.resultKind = 'chat'
          this.automationDraft = this.copyAutomationDraft(draft)
        })
      }.width('100%')
    } else if (draft.eventsOnly) {
      Button('添加排程').enabled(!this.busy).onClick(() => { draft.eventsOnly = false; this.automationDraft = this.copyAutomationDraft(draft) })
    }
    if (!draft.eventsOnly) {
      TextInput({ text: draft.rrule, placeholder: 'Cron 或 RRULE' }).fontColor(this.theme.textPrimary)
        .backgroundColor(this.theme.bgPanel).enabled(!this.busy)
        .onChange((value: string) => { draft.rrule = value; this.automationDraft = this.copyAutomationDraft(draft) })
    }
  }

  private resultKinds(editor: BotAutomationEditor, draft: BotAutomationEdit): DesktopItem[] {
    const rows: DesktopItem[] = [{ id: 'chat', title: 'Bot 聊天', detail: '' }]
    const bot = editor.bots.find((choice: BotAutomationTargetChoice) => choice.id === draft.botId)
    if ((editor.canThread && draft.eventsOnly && draft.runsIn === 'new') || draft.resultKind === 'thread') {
      rows.push({ id: 'thread', title: '事件线程', detail: '' })
    }
    if (bot?.slack || draft.resultKind === 'channel') rows.push({ id: 'channel', title: '频道', detail: '' })
    if (bot?.linear || draft.resultKind === 'linear') rows.push({ id: 'linear', title: 'Linear 条目', detail: '' })
    rows.push({ id: 'none', title: '不发送', detail: '' })
    return rows
  }

  private runChoices(editor: BotAutomationEditor, draft: BotAutomationEdit): SelectOption[] {
    const bot = editor.bots.find((choice: BotAutomationTargetChoice) => choice.id === draft.botId)
    const rows: SelectOption[] = [{ value: '每次开启新对话' }, { value: `${bot?.title ?? 'Bot'} 的主聊天` }]
    if (editor.savedChatTitle && draft.botId === editor.draft.botId && draft.runsIn === 'saved') {
      rows.push({ value: editor.savedChatTitle })
    }
    return rows
  }

  @Builder
  private automationTarget(draft: BotAutomationEdit, editor: BotAutomationEditor) {
    if (draft.runsIn) {
      Text('执行 Bot').fontSize(13).fontColor(this.theme.textSecondary)
      Select(editor.bots.map((bot: BotAutomationTargetChoice): SelectOption => ({ value: bot.title })))
        .selected(editor.bots.findIndex((bot: BotAutomationTargetChoice) => bot.id === draft.botId)).enabled(!this.busy && editor.bots.length > 1)
        .onSelect((index: number) => {
          const bot = editor.bots[index]
          if (!bot || bot.id === draft.botId) return
          draft.botId = bot.id
          draft.agent = ''
          if (draft.runsIn === 'saved') draft.runsIn = 'chat'
          if ((draft.resultKind === 'channel' && !bot.slack) || (draft.resultKind === 'linear' && !bot.linear)) {
            draft.resultKind = 'chat'
            draft.resultPlace = ''
          }
          this.automationDraft = this.copyAutomationDraft(draft)
        })
      Text('运行位置').fontSize(13).fontColor(this.theme.textSecondary)
      Select(this.runChoices(editor, draft)).selected(draft.runsIn === 'saved' ? 2 : draft.runsIn === 'chat' ? 1 : 0).enabled(!this.busy)
        .onSelect((index: number) => {
          if (index === 2) return
          draft.runsIn = index === 1 ? 'chat' : 'new'
          if (draft.runsIn === 'chat') {
            draft.agent = ''
            if (draft.resultKind === 'thread') draft.resultKind = 'chat'
          }
          this.automationDraft = this.copyAutomationDraft(draft)
        })
      Text('Agent').fontSize(13).fontColor(this.theme.textSecondary)
      if (draft.runsIn === 'new') {
        Select([{ value: '与 Bot 相同' }, ...editor.agents.map((agent: DesktopItem): SelectOption => ({ value: agent.title }))])
          .selected(editor.agents.findIndex((agent: DesktopItem) => agent.id === draft.agent) + 1).enabled(!this.busy)
          .onSelect((index: number) => {
            draft.agent = editor.agents[index - 1]?.id ?? ''
            this.automationDraft = this.copyAutomationDraft(draft)
          })
      } else Text('沿用聊天的 Agent').fontSize(14).fontColor(this.theme.textPrimary)
      Text('结果去向').fontSize(13).fontColor(this.theme.textSecondary)
      Select(this.resultKinds(editor, draft).map((item: DesktopItem): SelectOption => ({ value: item.title })))
        .selected(this.resultKinds(editor, draft).findIndex((item: DesktopItem) => item.id === draft.resultKind)).enabled(!this.busy)
        .onSelect((index: number) => {
          const id = this.resultKinds(editor, draft)[index]?.id ?? draft.resultKind
          if (id !== draft.resultKind) draft.resultPlace = ''
          draft.resultKind = id
          this.automationDraft = this.copyAutomationDraft(draft)
        })
      if (draft.resultKind === 'channel' || draft.resultKind === 'linear') {
        TextInput({ text: draft.resultPlace, placeholder: draft.resultKind === 'channel' ? '频道名称或链接' : 'Linear 条目编号或链接' })
          .fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel).enabled(!this.busy)
          .onChange((value: string) => { draft.resultPlace = value; this.automationDraft = this.copyAutomationDraft(draft) })
      }
      if (draft.resultKind === 'chat' && draft.runsIn === 'new') {
        Row({ space: 8 }) {
          Text('允许 Bot 对结果作出回应').fontColor(this.theme.textPrimary).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: draft.letBotReact }).enabled(!this.busy)
            .onChange((value: boolean) => { draft.letBotReact = value; this.automationDraft = this.copyAutomationDraft(draft) })
        }.width('100%')
      }
    }
  }

  @Builder
  private automationDetail(row?: BotAutomation) {
    if (row) {
      if (this.automationDraft && this.automationEditor) this.automationFields(this.automationDraft, this.automationEditor)
      else if (!this.busy) Button('重新加载').attributeModifier(orcaButton()).onClick(() => this.openAutomation(row))
      Button('设置事件').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.leaveAutomation(() => this.editAutomation(row, 'add-event')))
      if (row.events.length) {
        Text('事件').fontSize(13).fontColor(this.theme.textSecondary).width('100%')
        ForEach(row.events, (label: string) => {
          Text(label).fontSize(15).fontColor(this.theme.textPrimary).width('100%').padding(10)
            .backgroundColor(this.theme.bgPanel)
        }, (label: string, index: number) => `${index}:${label}`)
      }
      if (row.events.length) Button('在聊天中编辑').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.leaveAutomation(() => this.editAutomation(row)))
      if (this.automationDraft && this.automationEditor) this.automationTarget(this.automationDraft, this.automationEditor)
    } else if (!this.busy) {
      Text('此自动化已不可用。').fontSize(13).fontColor(this.theme.textSecondary)
    }
  }

  private async load(): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const bot = await session.load()
      if (this.visible) this.bot = bot
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async change(action: string, value: string): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const bot = await session.change(action, value)
      if (this.visible) {
        this.bot = bot
        if (this.modelOpen) {
          this.busy = false
          await this.loadModelOptions(bot.warning ?? '')
        }
      }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async loadModelOptions(warning: string = ''): Promise<void> {
    if (!this.session || this.busy) return
    this.modelOpen = true
    this.busy = true
    this.error = warning
    this.choices = undefined
    try {
      const result = await this.session.modelOptions()
      if (this.visible) this.choices = result
    } catch (error) {
      if (this.visible) this.error = [warning, (error as Error).message].filter((text) => !!text).join('\n')
    } finally { if (this.visible) this.busy = false }
  }

  private refreshConnectorWhenForeground(): void {
    if (!this.foreground || this.connecting) return
    if (this.linearOpen && !this.linearChoosingDefault && !this.linearTryIt) this.loadLinear()
    if (this.githubOpen && !this.githubDefaultAccount && !this.githubTryIt) this.loadGitHub()
  }

  private async loadLinear(workspaceId: string = this.linearWorkspace): Promise<void> {
    if (!this.session || this.busy) return
    this.linearOpen = true
    this.linearWorkspace = workspaceId
    this.busy = true
    this.error = ''
    try {
      const view = await this.session.linear()
      if (this.visible) this.linear = view
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async linearSignIn(switchAccount: boolean): Promise<void> {
    if (!this.session || this.busy || this.connecting) return
    this.connecting = 'Linear'
    this.error = ''
    const attempt = ++this.connectorRequest
    try {
      const result = await this.session.connectLinear(switchAccount, (page: BotConnectorBrowserPage) => {
        if (this.visible && attempt === this.connectorRequest) this.connectorPage = page
      })
      if (this.visible && attempt === this.connectorRequest && result) {
        this.bot = result.bot
        this.linear = result.view
        this.linearWorkspace = result.workspaceId || this.linearWorkspace
        this.linearTryIt = result.enabled
      }
    } catch (error) {
      if (this.visible && attempt === this.connectorRequest) this.error = (error as Error).message
    } finally {
      if (this.visible && attempt === this.connectorRequest) {
        this.connecting = ''
        this.connectorPage = undefined
      }
    }
  }

  private cancelConnector(): void {
    this.connectorRequest += 1
    this.session?.cancelConnector(true)
    this.connecting = ''
    this.connectorPage = undefined
  }

  private async saveLinear(action: string, row: BotLinearRow, botId: string = ''): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const updated = await this.session.updateLinear(action, row.id, botId)
      if (!this.visible) return
      this.bot = updated
      this.busy = false
      this.linearChoosingDefault = false
      if (action === 'remove') this.linearOpen = false
      else {
        await this.loadLinear(row.id)
        if (action === 'enable') this.linearTryIt = true
      }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async linearDefaults(row: BotLinearRow): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const bots = await this.session.linearDefaults(row.id)
      if (this.visible) { this.linearDefaultBots = bots; this.linearChoosingDefault = true }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async copyConnectorMention(mention: string): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, mention))
      if (this.visible) this.getUIContext().getPromptAction().showToast({ message: '已复制' })
    } catch { if (this.visible) this.error = '无法复制。' }
  }

  @Builder
  private linearSettings(view: BotLinearView) {
    if (this.linearTryIt && this.bot) {
      Text(`${this.bot.name} 已在 Linear 启用`).fontSize(18).fontColor(this.theme.textPrimary)
      Text('在任意 Linear 条目中试用').fontSize(15).fontColor(this.theme.textSecondary)
      Button(`复制 @Orca ${this.bot.folder}`).attributeModifier(orcaButton()).onClick(() => this.copyConnectorMention(`@Orca ${this.bot?.folder ?? ''}`))
      Text(`也可以添加标签 bot:${this.bot.folder}`).fontSize(13).fontColor(this.theme.textSecondary)
      Button('完成').attributeModifier(orcaButton('primary')).onClick(() => this.linearTryIt = false)
    } else if (this.linearWorkspace && view.rows.find((row: BotLinearRow) => row.id === this.linearWorkspace)) {
      this.linearDetails(view, view.rows.find((row: BotLinearRow) => row.id === this.linearWorkspace)!)
    } else {
      ForEach(view.rows.filter((row: BotLinearRow) => !row.attached), (row: BotLinearRow) => {
        Button(row.title).attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.linearWorkspace = row.id)
      }, (row: BotLinearRow) => row.id)
      Button(view.rows.some((row: BotLinearRow) => !!row.account) ? '连接另一个 Linear 工作区' : '连接 Linear').attributeModifier(orcaButton())
        .enabled(!this.busy).onClick(() => this.linearSignIn(false))
    }
  }

  @Builder
  private linearDetails(view: BotLinearView, row: BotLinearRow) {
    Text(row.title).fontSize(18).fontColor(this.theme.textPrimary)
    if (this.linearChoosingDefault) {
      Button('不设置默认 Bot').attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.saveLinear('default', row))
      ForEach(this.linearDefaultBots, (bot: DesktopItem) => {
        Button(bot.id === row.defaultBot ? `✓ ${bot.title}` : bot.title).attributeModifier(orcaButton()).width('100%').enabled(!this.busy)
          .onClick(() => this.saveLinear('default', row, bot.id))
      }, (bot: DesktopItem) => bot.id)
    } else {
      Text(row.account || '未连接账户').fontSize(13).fontColor(this.theme.textSecondary)
      if (!row.account) Button('连接 Linear').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.linearSignIn(false))
      else if (!row.installed) {
        Text('需要工作区管理员在 Linear 安装 Orca。').fontSize(13).fontColor(this.theme.textSecondary)
        if (view.installUrl) Button('打开安装页').attributeModifier(orcaButton()).onClick(() => this.onLink(view.installUrl))
      } else if (!row.attached) {
        Button('启用').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.saveLinear('enable', row))
      } else {
        Button('选择默认 Bot').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.linearDefaults(row))
      }
      if (row.account && row.attached) {
        Button('重新登录').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.linearSignIn(true))
        Button('断开 Linear 账户').attributeModifier(orcaButton('danger')).enabled(!this.busy).onClick(() => this.confirmLinear('unlink', row))
      }
      if (row.attached) {
        this.connectorPeople('linear', row.id, row.people)
        Button('从工作区移除此 Bot').attributeModifier(orcaButton('danger')).fontColor(this.theme.statusRed).enabled(!this.busy)
          .onClick(() => this.confirmLinear('remove', row))
      }
    }
  }

  private confirmConnectorPerson(provider: string, workspace: string, person: DesktopItem): void {
    showOrcaAlertDialog(this.getUIContext(), { title: `移除 ${person.title}？`, message: `${person.title} 将不能再向 ${this.bot?.name ?? '此 Bot'} 提出请求。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '移除', action: () => this.removeConnectorPerson(provider, workspace, person.id) } })
  }

  private async removeConnectorPerson(provider: string, workspace: string, person: string): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const bot = await this.session.removeConnectorPerson(provider, workspace, person)
      if (!this.visible) return
      this.bot = bot
      this.busy = false
      if (provider === 'linear') await this.loadLinear(workspace)
      else await this.loadGitHub()
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  @Builder
  private connectorPeople(provider: string, workspace: string, people: DesktopItem[]) {
    Text('谁可以请求 Bot').fontSize(14).fontColor(this.theme.textSecondary)
    Text('你 · 所有者').fontSize(14).fontColor(this.theme.textPrimary)
    ForEach(people, (person: DesktopItem) => {
      Row({ space: 8 }) {
        Text(person.title).fontSize(14).fontColor(this.theme.textPrimary).layoutWeight(1)
        Button('移除').attributeModifier(orcaButton('danger')).fontSize(12).enabled(!this.busy).onClick(() => this.confirmConnectorPerson(provider, workspace, person))
      }.width('100%')
    }, (person: DesktopItem) => person.id)
  }

  private confirmLinear(action: string, row: BotLinearRow): void {
    showOrcaAlertDialog(this.getUIContext(), { message: action === 'remove' ? `移除此 Bot 在 ${row.title} 的访问及成员？` : `断开 ${row.title} 的 Linear 账户？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: action === 'remove' ? '移除' : '断开', action: () => this.saveLinear(action, row) } })
  }

  private async loadGitHub(): Promise<void> {
    if (!this.session || this.busy) return
    this.githubOpen = true
    this.busy = true
    this.error = ''
    try {
      const view = await this.session.github()
      if (this.visible) {
        this.github = view
        if (this.githubOrg && !view.orgs.some((row: BotGitHubOrg) => row.id === this.githubOrg)) this.githubOrg = ''
      }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async gitHubSignIn(switchAccount: boolean): Promise<void> {
    if (!this.session || this.busy || this.connecting) return
    this.connecting = 'GitHub'
    this.error = ''
    const attempt = ++this.connectorRequest
    try {
      const result = await this.session.connectGitHub(switchAccount, (page: BotConnectorBrowserPage) => {
        if (this.visible && attempt === this.connectorRequest) this.connectorPage = page
      })
      if (this.visible && attempt === this.connectorRequest && result) {
        this.bot = result.bot
        this.github = result.view
        this.githubTryIt = result.enabled
      }
    } catch (error) { if (this.visible && attempt === this.connectorRequest) this.error = (error as Error).message }
    finally {
      if (this.visible && attempt === this.connectorRequest) { this.connecting = ''; this.connectorPage = undefined }
    }
  }

  private async saveGitHub(action: string, id: string = '', defaultBot: string = '', reconnect: boolean = false): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const updated = await this.session.updateGitHub(action, id, defaultBot)
      if (!this.visible) return
      this.bot = updated
      this.busy = false
      this.githubDefaultAccount = undefined
      if (action === 'remove') this.githubOrg = ''
      if (reconnect) await this.gitHubSignIn(true)
      else if (action === 'remove' && !updated.github) this.githubOpen = false
      else {
        await this.loadGitHub()
        if (action === 'enable') this.githubTryIt = true
      }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async gitHubDefaults(account: BotGitHubAccount): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const bots = await this.session.githubDefaults(account.id)
      if (this.visible) { this.githubDefaultBots = bots; this.githubDefaultAccount = account }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private confirmGitHub(action: string, id: string, label: string): void {
    showOrcaAlertDialog(this.getUIContext(), { message: action === 'remove' ? `移除此 Bot 在 ${label} 的访问及成员？` : `断开 GitHub 账户 ${label}？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: action === 'remove' ? '移除' : '断开', action: () => this.saveGitHub(action, id) } })
  }

  @Builder
  private gitHubAccount(account: BotGitHubAccount, canDefault: boolean) {
    Text(account.title).fontSize(15).fontColor(this.theme.textPrimary)
    if (canDefault) Button('选择默认 Bot').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.gitHubDefaults(account))
    Button('重新连接').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.saveGitHub('unlink', account.id, '', true))
    Button('断开 GitHub 账户').attributeModifier(orcaButton('danger')).enabled(!this.busy).onClick(() => this.confirmGitHub('unlink', account.id, account.title))
  }

  @Builder
  private gitHubSettings(view: BotGitHubView) {
    if (this.githubTryIt && this.bot) {
      Text(`${this.bot.name} 已在 GitHub 启用`).fontSize(18).fontColor(this.theme.textPrimary)
      Text('在任意 GitHub Issue 或 PR 中试用').fontSize(15).fontColor(this.theme.textSecondary)
      Button(`复制 @orca-bots ${this.bot.folder}`).attributeModifier(orcaButton()).onClick(() => this.copyConnectorMention(`@orca-bots ${this.bot?.folder ?? ''}`))
      Button('完成').attributeModifier(orcaButton('primary')).onClick(() => this.githubTryIt = false)
    } else if (this.githubDefaultAccount) {
      Button('询问要使用哪个 Bot').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.saveGitHub('default', this.githubDefaultAccount?.id ?? ''))
      ForEach(this.githubDefaultBots, (bot: DesktopItem) => {
        Button(bot.id === this.githubDefaultAccount?.defaultBot ? `✓ ${bot.title}` : bot.title).attributeModifier(orcaButton()).width('100%')
          .enabled(!this.busy).onClick(() => this.saveGitHub('default', this.githubDefaultAccount?.id ?? '', bot.id))
      }, (bot: DesktopItem) => bot.id)
    } else {
      if (view.ghSignedOut) Text('所属电脑的 GitHub CLI 未登录。').fontSize(13).fontColor(this.theme.textSecondary)
      if (!view.accounts.length) Button('连接 GitHub').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.gitHubSignIn(false))
      else {
        if (view.orgs.length && !view.enabled) Button('启用').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.saveGitHub('enable'))
        if (view.installUrl) Button(view.orgs.length ? '添加仓库或组织' : '安装 Orca').attributeModifier(orcaButton()).onClick(() => this.onLink(view.installUrl))
        if (view.enabled && !this.githubOrg) {
          ForEach(view.orgs, (org: BotGitHubOrg) => {
            Button(org.title).attributeModifier(orcaButton()).width('100%').onClick(() => this.githubOrg = org.id)
          }, (org: BotGitHubOrg) => org.id)
        }
        ForEach(view.orgs.filter((org: BotGitHubOrg) => org.id === this.githubOrg), (org: BotGitHubOrg) => {
          Text(org.title).fontSize(18).fontColor(this.theme.textPrimary)
          ForEach(org.repositories, (repo: string) => { Text(repo).fontSize(14).fontColor(this.theme.textSecondary) })
          if (view.enabled) this.connectorPeople('github', org.id, org.people)
        }, (org: BotGitHubOrg) => JSON.stringify(org))
        ForEach(view.accounts.filter((account: BotGitHubAccount) => !this.githubOrg || account.installations.includes(this.githubOrg)),
          (account: BotGitHubAccount) => this.gitHubAccount(account, view.enabled), (account: BotGitHubAccount) => JSON.stringify(account))
        if (!this.githubOrg) Button('添加其他 GitHub 账户').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.gitHubSignIn(true))
      }
      if (view.enabled) Button(this.githubOrg ? '从组织移除此 Bot' : '从 GitHub 移除此 Bot').attributeModifier(orcaButton('danger')).fontColor(this.theme.statusRed).enabled(!this.busy)
        .onClick(() => this.confirmGitHub('remove', this.githubOrg, view.orgs.find((org: BotGitHubOrg) => org.id === this.githubOrg)?.title ?? 'GitHub'))
    }
  }

  private loadHookCount(): void {
    this.session?.webhooks().then((hooks: BotWebhook[]) => { if (this.visible) this.webhookCount = hooks.length }).catch(() => {})
  }

  private openConnectors(): void {
    this.connectorsOpen = true
    this.loadHookCount()
  }

  @Builder
  private connectorList(bot: BotSettingsView) {
    if (this.addingConnector) {
      Button('GitHub').attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.loadGitHub())
      Button('Linear').attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.loadLinear(''))
      Button('Google').attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.loadGoogle())
      Button('Webhooks').attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.webhooksOpen = true)
    } else {
      ForEach(bot.linear, (row: DesktopItem) => {
        Button(`Linear · ${row.title}`).attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.loadLinear(row.id))
      }, (row: DesktopItem) => row.id)
      if (bot.github) Button('GitHub').attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.loadGitHub())
      if (bot.google) Button('Google').attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.loadGoogle())
      if (this.webhookCount > 0) Button(`Webhooks · ${this.webhookCount}`).attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.webhooksOpen = true)
      Button('添加连接器').attributeModifier(orcaButton()).width('100%').enabled(!this.busy).onClick(() => this.addingConnector = true)
    }
  }

  private async loadGoogle(check: boolean = false): Promise<void> {
    if (!this.session || this.busy) return
    this.googleOpen = true
    this.busy = true
    this.error = ''
    try {
      const view = await this.session.google(check)
      if (this.visible) this.google = view
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async saveGoogle(action: string, value: string): Promise<void> {
    if (!this.session || this.busy || !this.googleOpen) return
    this.error = ''
    this.busy = true
    try {
      await this.session.updateGoogle(action, value)
      if (this.visible) {
        this.busy = false
        await this.loadGoogle()
      }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async disconnectGoogle(account: string, revoke: boolean): Promise<void> {
    const session = this.session
    if (!session || this.busy || this.googleConnecting || !this.googleOpen) return
    this.error = ''
    this.busy = true
    try {
      const warning = await session.disconnectGoogle(account, revoke)
      if (!this.visible) return
      this.busy = false
      await this.loadGoogle()
      if (this.visible && warning) this.error = [warning, this.error].filter((message: string) => !!message).join('\n')
    } catch (error) {
      if (this.visible) this.error = (error as Error).message
    } finally { if (this.visible) this.busy = false }
  }

  private confirmGoogleDisconnect(account: DesktopItem, revoke: boolean): void {
    const view = this.google
    const nextDefault = view?.defaultAccount === account.id ? view.accounts.find((row: DesktopItem) => row.id !== account.id) : undefined
    const stopped = '这台电脑上的 Bots 将停止使用此账户。'
    const message = stopped + (revoke ? 'Google 也会撤销所有已授予 Orca 的访问权限。' : '') +
      (nextDefault ? `${nextDefault.title} 将成为默认账户。` : '')
    showOrcaAlertDialog(this.getUIContext(), { title: `断开 ${account.title}？`, message,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: revoke ? '断开并撤销' : '断开', action: () => {
        if (view === this.google) this.disconnectGoogle(account.id, revoke)
      } } })
  }

  private cancelGoogle(): void {
    this.googleRequest += 1
    if (this.googleConnecting) this.session?.cancelGoogle()
    this.googlePage = undefined
    this.googleBrowserOpen = false
    this.googleConnecting = false
  }

  private async connectGoogle(account: string): Promise<void> {
    const session = this.session
    if (!session || this.busy || this.googleConnecting) return
    const request = ++this.googleRequest
    this.googleConnecting = true
    this.error = ''
    try {
      const destination = await session.connectGoogle(account, (page: BotConnectorBrowserPage) => {
        if (this.visible && this.googleRequest === request) this.googlePage = page
      })
      if (!this.visible || this.googleRequest !== request) return
      this.googlePage = undefined
      this.googleConnecting = false
      if (destination) this.onChat(destination)
      else await this.loadGoogle()
    } catch (error) {
      if (this.visible && this.googleRequest === request) this.error = (error as Error).message
    } finally {
      if (this.googleRequest === request) {
        this.googlePage = undefined
        this.googleBrowserOpen = false
        this.googleConnecting = false
      }
    }
  }

  private async importGoogle(): Promise<void> {
    if (!this.session || this.busy || this.googleConnecting) return
    this.busy = true
    this.error = ''
    try {
      const imported = await this.session.importGoogle(() => this.visible && this.googleOpen)
      if (imported && this.visible) {
        this.busy = false
        await this.loadGoogle()
      }
    } catch (error) {
      if (this.visible) this.error = (error as Error).message
    } finally { if (this.visible) this.busy = false }
  }

  private confirmGoogle(view: BotGoogleView): void {
    const on = !view.allowed
    const botName = this.bot?.name ?? '此 Bot'
    const people = view.askers.length ? `\n${view.askers.join('、')}也可通过此 Bot 使用这些数据。` : ''
    showOrcaAlertDialog(this.getUIContext(), { title: on ? '允许 Google 访问？' : '移除 Google 访问？',
      message: on ? `允许 ${botName} 使用已连接的 Gmail、日历和云端硬盘。${people}` : `撤销 ${botName} 的 Google 访问权限。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: on ? '允许' : '移除', action: () => this.saveGoogle('access', String(on)) } })
  }

  @Builder
  private googleSettings(view: BotGoogleView) {
    Text(view.allowed ? '已允许访问' : '未授权').fontColor(this.theme.textSecondary).width('100%')
    if (view.allowed || view.canEnable) {
      Button(view.allowed ? '移除访问' : '允许访问').attributeModifier(orcaButton('danger')).enabled(!this.busy && !this.googleConnecting)
        .onClick(() => this.confirmGoogle(view))
    }
    if (this.googleConnecting) {
      if (this.googlePage) {
        Text('选择要登录的 Google 账户，然后选择「允许」。').fontColor(this.theme.textSecondary).width('100%')
        Button('打开登录页').attributeModifier(orcaButton()).onClick(() => { this.googleBrowserOpen = true })
      } else {
        LoadingProgress().width(25).height(25).accessibilityText('正在打开 Google 登录')
      }
    } else {
      Button(view.configured && view.accounts.length ? '添加其他 Google 账户' : '连接 Google').attributeModifier(orcaButton())
        .enabled(!this.busy).onClick(() => this.connectGoogle(''))
      if (!view.configured) {
        Button('导入团队设置文件').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.importGoogle())
      }
    }
    ForEach(view.accounts, (account: DesktopItem) => {
      Column({ space: 4 }) {
        Text(account.title).fontSize(15).fontColor(this.theme.textPrimary)
        if (account.detail) Text(account.detail).fontSize(13).fontColor(this.theme.textSecondary)
        if (account.id === view.defaultAccount) Text('默认账户').fontSize(13).fontColor(this.theme.textSecondary)
        if (!account.enabled) Button('重新登录').attributeModifier(orcaButton()).enabled(!this.busy && !this.googleConnecting)
          .onClick(() => this.connectGoogle(account.id))
        else if (account.id !== view.defaultAccount) Button('设为默认账户').attributeModifier(orcaButton()).enabled(!this.busy && !this.googleConnecting).onClick(() => {
          showOrcaAlertDialog(this.getUIContext(), { message: `设为这台电脑的默认 Google 账户？\n${account.title}`,
            primaryButton: { value: '取消', action: () => {} },
            secondaryButton: { value: '设为默认', action: () => this.saveGoogle('default', account.id) } })
        })
        Button('断开账户').attributeModifier(orcaButton('danger')).enabled(!this.busy && !this.googleConnecting).onClick(() => {
          showOrcaActionSheet(this.getUIContext(), { title: account.title, message: '', sheets: [
            { title: '在这台电脑上断开', action: () => this.confirmGoogleDisconnect(account, false) },
            { title: '断开并撤销 Google 授权', action: () => this.confirmGoogleDisconnect(account, true) }
          ] }, this.theme)
        })
      }.width('100%').padding(10).alignItems(HorizontalAlign.Start).backgroundColor(this.theme.bgPanel).borderRadius(10)
    }, (account: DesktopItem) => account.id)
  }

  private confirmAgent(item: DesktopItem): void {
    if (item.id === this.bot?.agentId || this.busy) return
    showOrcaAlertDialog(this.getUIContext(), { title: `切换到 ${item.title}？`,
      message: '主聊天将重新开始，当前对话保留在历史中。Bot 的记忆、自动化和连接器会保留。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '切换', action: () => this.change('agent', item.id) } })
  }

  @Builder
  private modelPicker(bot: BotSettingsView, choices: BotModelOptions) {
    Text('Agent').fontSize(14).fontColor(this.theme.textSecondary)
    Select(choices.agents.map((row: DesktopItem): SelectOption => ({ value: row.title })))
      .selected(choices.agents.findIndex((row: DesktopItem) => row.id === bot.agentId)).value(bot.agent)
      .enabled(!this.busy).onSelect((index: number) => this.confirmAgent(choices.agents[index]))
    if (choices.models.length) {
      Text('模型').fontSize(14).fontColor(this.theme.textSecondary)
      Select(choices.models.map((row: DesktopItem): SelectOption => ({ value: row.title })))
        .selected(choices.models.findIndex((row: DesktopItem) => row.id === choices.model))
        .value(choices.models.find((row: DesktopItem) => row.id === choices.model)?.title ?? '默认')
        .enabled(!this.busy).onSelect((index: number) => this.change('model', choices.models[index].id))
    }
    if (choices.efforts.length) {
      Text('推理强度').fontSize(14).fontColor(this.theme.textSecondary)
      Select(choices.efforts.map((row: DesktopItem): SelectOption => ({ value: row.title })))
        .selected(choices.efforts.findIndex((row: DesktopItem) => row.id === choices.effort))
        .value(choices.efforts.find((row: DesktopItem) => row.id === choices.effort)?.title ?? '默认')
        .enabled(!this.busy).onSelect((index: number) => this.change('effort', choices.efforts[index].id))
    }
    if (choices.hasOverride) Button('使用聊天默认设置').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.change('chat-defaults', ''))
    if (choices.notice) Text(choices.notice).fontSize(13).fontColor(this.theme.textSecondary)
  }

  private confirm(action: string): void {
    const bot = this.bot
    if (!bot || this.busy) return
    const remove = action === 'remove'
    showOrcaAlertDialog(this.getUIContext(), {
      message: remove ? `删除「${bot.name}」？桌面上的 Bot 文件夹、记忆和配置文件会保留。` : '开启新的主聊天？原对话会保留在聊天记录中。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: remove ? '删除 Bot' : '开启新聊天', action: () => this.perform(action, bot.name) }
    })
  }

  private async perform(action: string, name: string): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      if (action === 'remove') { await session.remove(name); if (this.visible) this.onExit() }
      else {
        const destination = await session.reset()
        if (this.visible) this.onChat(destination)
      }
    } catch (error) { if (this.visible) this.error = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private readToggleValue(key: string): boolean {
    switch (key) {
      case 'active': return this.bot?.active ?? false
      case 'needsPermission': return this.bot?.notifications.needsPermission ?? false
      case 'taskComplete': return this.bot?.notifications.taskComplete ?? false
      case 'couldNotFinish': return this.bot?.notifications.couldNotFinish ?? false
      default: return false
    }
  }

  @Builder
  private toggle(title: string, key: string) {
    Row() {
      Text(title).layoutWeight(1).fontSize(15).fontColor(this.theme.textPrimary)
      Toggle({ type: ToggleType.Switch, isOn: this.readToggleValue(key) }).enabled(!this.busy)
        .onChange((value: boolean) => { if (this.readToggleValue(key) !== value) this.change(key, String(value)) })
    }.width('100%').padding(12).backgroundColor(this.theme.bgPanel).borderRadius(10)
  }

  @Builder
  private settings(bot: BotSettingsView) {
    Row({ space: 12 }) {
      if (bot.avatar) Image($rawfile(`orca-mobile/mascots/${bot.avatar}.webp`)).width(40).height(40).objectFit(ImageFit.Contain)
      Column({ space: 4 }) {
        Text(bot.name).fontSize(17).fontColor(this.theme.textPrimary)
        Text(bot.agent).fontSize(13).fontColor(this.theme.textSecondary)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text('›').fontSize(22).fontColor(this.theme.textMuted)
    }.width('100%').padding(12).backgroundColor(this.theme.bgPanel).borderRadius(10).onClick(() => {
      if (this.busy) return
      this.name = bot.name
      this.avatar = bot.avatar
      this.editing = true
    })
    this.toggle('启用 Bot', 'active')
    Button('Agent 和模型').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.loadModelOptions())
    Button('连接器').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.openConnectors())
    Button('自动化').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.loadAutomations())
    if (bot.permission) Text(`权限 · ${bot.permission}`).fontSize(13).fontColor(this.theme.textSecondary).padding(12).width('100%')
    Text('通知').width('100%').fontSize(13).fontColor(this.theme.textSecondary)
    this.toggle('需要权限', 'needsPermission')
    this.toggle('任务完成', 'taskComplete')
    this.toggle('任务未完成', 'couldNotFinish')
    Button('开启新的主聊天').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.confirm('reset'))
    Button('删除 Bot').attributeModifier(orcaButton('danger')).fontColor(this.theme.statusRed).enabled(!this.busy).onClick(() => this.confirm('remove'))
  }

  @Builder
  private identity(bot: BotSettingsView) {
    Row({ space: 12 }) {
      if (this.avatar) Image($rawfile(`orca-mobile/mascots/${this.avatar}.webp`)).width(48).height(48).objectFit(ImageFit.Contain)
      Button('更换头像').enabled(!this.busy).onClick(() => this.avatar = this.onShuffle(this.avatar))
      if (this.avatar !== bot.avatar && this.avatar) Button('保存头像').enabled(!this.busy).onClick(() => this.change('avatar', this.avatar))
    }.width('100%')
    TextInput({ text: this.name, placeholder: 'Bot 名称' }).fontColor(this.theme.textPrimary)
      .backgroundColor(this.theme.bgPanel).enabled(!this.busy).maxLength(64).onChange((value: string) => this.name = value)
    Button('保存名称').attributeModifier(orcaButton()).enabled(!this.busy && !!this.name.trim() && this.name.trim() !== bot.name).onClick(() => this.change('name', this.name))
  }

  build() {
    if (this.webhooksOpen) {
      OrcaBotWebhooks({ session: this.session, theme: this.theme, backRequest: this.webhooksBack, foreground: this.foreground,
        onExit: () => { this.webhooksOpen = false; this.loadHookCount() }, onChat: this.onChat })
    } else Column() {
      Row({ space: 8 }) {
        Button(this.googleConnecting || this.connecting ? '取消' : '返回').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.back())
        Text(this.editing ? '名称和头像' : this.modelOpen ? 'Agent 和模型' : this.googleConnecting ? '登录 Google' : this.googleOpen ? 'Google' : this.connecting ? `登录 ${this.connecting}` : this.githubOpen ? 'GitHub' : this.linearOpen ? 'Linear' : this.addingConnector ? '添加连接器' : this.connectorsOpen ? '连接器' : this.run ? '运行详情' :
          this.history ? '运行记录' : this.automationId ? '编辑自动化' : this.automationOpen ? '自动化' : 'Bot 设置')
          .fontSize(18).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (this.automationId) Button('保存').attributeModifier(orcaButton('primary')).enabled(!this.busy && this.automationChanged()).onClick(() => this.saveAutomation())
        else if (!this.editing && !this.googleConnecting && !this.connecting) Button('刷新').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => {
          if (this.run) this.openRun(this.run)
          else if (this.history) this.loadRuns(this.history)
          else if (this.automationOpen) this.loadAutomations()
          else if (this.modelOpen) this.loadModelOptions()
          else if (this.googleOpen) this.loadGoogle(true)
          else if (this.linearOpen) this.loadLinear()
          else if (this.githubOpen) this.loadGitHub()
          else this.load()
        })
      }.width('100%').padding(14)
      if (this.connecting) {
        if (this.connectorPage) OrcaBrowser({ desktop: this.desktop, workspace: this.connectorPage.workspace, tab: this.connectorPage.tab,
          foreground: this.foreground, color: this.theme.textPrimary, muted: this.theme.textMuted,
          surface: this.theme.bgPanel, onExternal: this.onLink })
        else LoadingProgress().width(25).height(25).accessibilityText(`正在打开 ${this.connecting} 登录`)
      } else if (this.googlePage && this.googleBrowserOpen) {
        OrcaBrowser({ desktop: this.desktop, workspace: this.googlePage.workspace, tab: this.googlePage.tab,
          foreground: this.foreground, color: this.theme.textPrimary, muted: this.theme.textMuted,
          surface: this.theme.bgPanel, onExternal: this.onLink })
      } else {
      Scroll() {
        Column({ space: 10 }) {
          if (this.run) {
            Text(this.run.title).fontSize(17).fontColor(this.theme.textPrimary).width('100%')
            Text(this.run.detail).fontSize(14).fontColor(this.theme.textSecondary).width('100%').copyOption(CopyOptions.LocalDevice)
          } else if (this.history) {
            ForEach(this.runs, (run: HomeAutomationRun) => {
              Column({ space: 5 }) {
                Text(run.title).fontSize(16).fontColor(this.theme.textPrimary)
                Text(`${new Date(run.at).toLocaleString()} · ${run.detail.split('\n')[0]}`).fontSize(13).fontColor(this.theme.textSecondary)
              }.width('100%').alignItems(HorizontalAlign.Start).padding(12).backgroundColor(this.theme.bgPanel).borderRadius(10)
                .onClick(() => this.openRun(run))
            }, (run: HomeAutomationRun) => run.id)
            if (!this.busy && !this.error && !this.runs.length) Text('暂无运行记录。').fontColor(this.theme.textSecondary)
          } else if (this.automationId) this.automationDetail(this.automations.find((row: BotAutomation) => row.id === this.automationId))
          else if (this.automationOpen) this.automationRows()
          else if (this.modelOpen) {
            if (this.bot && this.choices) this.modelPicker(this.bot, this.choices)
          } else if (this.googleOpen) {
            if (this.google) this.googleSettings(this.google)
          }
          else if (this.githubOpen) {
            if (this.github) this.gitHubSettings(this.github)
          } else if (this.linearOpen) {
            if (this.linear) this.linearSettings(this.linear)
          } else if (this.connectorsOpen && this.bot) this.connectorList(this.bot)
          else if (this.bot && this.editing) this.identity(this.bot)
          else if (this.bot) this.settings(this.bot)
          if (this.busy) LoadingProgress().width(25).height(25)
          if (this.error) Text(this.error).fontSize(13).fontColor(this.theme.statusRed).width('100%')
        }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.TopStart)
      }
    }.width('100%').layoutWeight(1)
  }
}
