import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { AutomationConsent, AutomationDraft, AutomationEditor, AutomationSession, AutomationSetup, DesktopItem } from '../orca/mobile'
import { OrcaButtonStyle } from '../theme/OrcaButtonStyle'

@Component
export struct OrcaAutomations {
  session?: AutomationSession
  startCreating: boolean = false
  @Prop @Watch('back') backRequest: number = 0
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  onExit: () => void = () => {}
  @State private hosts: DesktopItem[] = []
  @State private host: string = ''
  @State private rows: DesktopItem[] = []
  @State private selected?: DesktopItem = undefined
  @State private draft?: AutomationDraft = undefined
  @State private runs: DesktopItem[] = []
  @State private projects: AutomationSetup[] = []
  @State private workspaces: DesktopItem[] = []
  @State private agents: DesktopItem[] = []
  @State private agentBusy: boolean = false
  @State private agentError: string = ''
  @State private notice: string = ''
  @State private inventoryError: string = ''
  @State private busy: boolean = false
  @State private checkingCreate: boolean = false
  @State private editing: boolean = false
  @State private advanced: boolean = false
  @State private runDetail?: DesktopItem = undefined
  @State private consent?: AutomationConsent = undefined
  private finishConsent?: (decision: string) => void
  private editor?: AutomationEditor
  private epoch: number = 0
  private agentsEpoch: number = 0

  aboutToAppear(): void { if (this.startCreating) this.open(); else this.list(true) }
  aboutToDisappear(): void { this.retireEditor() }

  private retireEditor(): void {
    this.epoch += 1
    this.agentsEpoch += 1
    this.editor?.dispose()
    this.editor = undefined
    this.answerConsent('cancel')
  }

  private async list(refreshHosts: boolean): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.retireEditor()
    const epoch = this.epoch
    this.editing = false
    this.notice = ''
    this.busy = true
    this.rows = []
    try {
      if (refreshHosts) {
        const hosts = await session.hosts()
        if (epoch !== this.epoch) return
        this.hosts = hosts
        if (!hosts.some((item: DesktopItem) => item.id === this.host)) this.host = ''
      }
      const rows = await session.list(this.host)
      if (epoch === this.epoch) this.rows = rows
    } catch (error) {
      if (epoch === this.epoch) this.notice = (error as Error).message || '无法读取自动化。'
    } finally {
      if (epoch === this.epoch) this.busy = false
    }
  }

  private async open(item?: DesktopItem): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.retireEditor()
    const epoch = this.epoch
    this.selected = item
    this.editing = true
    this.advanced = false
    this.checkingCreate = false
    this.busy = true
    this.notice = ''
    this.inventoryError = ''
    this.draft = undefined
    this.runs = []
    this.projects = []
    this.workspaces = []
    this.agents = []
    this.agentError = ''
    this.agentBusy = false
    try {
      const editor = await session.editor(this.host, item?.id ?? '')
      if (epoch !== this.epoch) { editor.dispose(); return }
      this.editor = editor
      this.draft = editor.draft
      this.projects = editor.setups
      this.workspaces = editor.workspaces(editor.draft.setupId)
      this.inventoryError = editor.inventoryError
      this.checkingCreate = editor.pending
      if (!editor.pending) this.loadAgents()
      if (item) this.loadRuns(item.id, epoch)
    } catch (error) {
      if (epoch === this.epoch) this.notice = (error as Error).message || '无法打开自动化。'
    } finally {
      if (epoch === this.epoch) this.busy = false
    }
  }

  private async loadRuns(id: string, epoch: number): Promise<void> {
    try {
      const rows = await this.session?.runs(this.host, id)
      if (epoch === this.epoch && rows) this.runs = rows
    } catch (error) {
      if (epoch === this.epoch) this.notice = (error as Error).message || '无法读取运行记录。'
    }
  }

  private async loadAgents(): Promise<void> {
    const editor = this.editor
    const draft = this.draft
    if (!editor || !draft) return
    const serial = ++this.agentsEpoch
    this.agents = []
    this.agentError = ''
    this.agentBusy = Boolean(draft.setupId)
    if (!draft.setupId) return
    try {
      const choices = await editor.agents(draft.setupId, draft.workspaceMode === 'existing' ? draft.workspaceId : '')
      if (serial === this.agentsEpoch) this.agents = choices
    } catch (error) {
      if (serial === this.agentsEpoch) this.agentError = (error as Error).message || '无法读取 Agent。'
    } finally {
      if (serial === this.agentsEpoch) this.agentBusy = false
    }
  }

  private selectProject(project: AutomationSetup): void {
    const draft = this.draft
    if (!draft || draft.setupId === project.id) return
    draft.setupId = project.id
    draft.workspaceId = ''
    draft.agentId = ''
    if (project.folder) draft.workspaceMode = 'existing'
    this.workspaces = this.editor?.workspaces(project.id) ?? []
    this.loadAgents()
  }

  private async save(): Promise<void> {
    const editor = this.editor
    const draft = this.draft
    if (!editor || !draft || this.busy) return
    const epoch = this.epoch
    this.busy = true
    this.notice = ''
    try {
      const result = await editor.save(draft, (prompt: AutomationConsent) => new Promise<string>((resolve) => {
        if (this.epoch !== epoch) { resolve('cancel'); return }
        this.finishConsent = resolve
        this.consent = prompt
      }))
      if (epoch !== this.epoch) return
      this.notice = result.notice
      this.checkingCreate = result.pending
      if (result.id) { this.busy = false; this.list(this.startCreating && this.hosts.length === 0) }
    } catch (error) {
      if (epoch === this.epoch) this.notice = (error as Error).message || '无法保存自动化。'
    } finally {
      if (epoch === this.epoch) this.busy = false
    }
  }

  private answerConsent(decision: string): void {
    const finish = this.finishConsent
    this.finishConsent = undefined
    this.consent = undefined
    finish?.(decision)
  }

  private confirmAction(remove: boolean): void {
    const item = this.selected
    const session = this.session
    if (!item || !session || this.busy) return
    const epoch = this.epoch
    const host = this.host
    const label = remove ? '移除' : '运行'
    showOrcaAlertDialog(this.getUIContext(), { message: `${label}「${item.title}」？`,
      primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: label, action: () => {
        if (this.epoch !== epoch || this.busy) return
        this.busy = true
        this.notice = ''
        const request = remove ? session.remove(host, item.id) : session.run(host, item.id)
        request.then(() => {
          if (this.epoch !== epoch) return
          this.busy = false
          if (remove) this.list(false)
          else this.loadRuns(item.id, epoch)
        }).catch((error: Error) => {
          if (this.epoch !== epoch) return
          this.busy = false
          this.notice = error.message || '操作未完成。'
        })
      } } })
  }

  private back(): void {
    if (this.consent) { this.answerConsent('cancel'); return }
    if (!this.editing) { this.onExit(); return }
    if (this.busy) return
    if (this.runDetail) { this.runDetail = undefined; return }
    if (this.advanced) { this.advanced = false; return }
    const draft = this.draft
    if (draft && !this.checkingCreate && this.editor?.changed(draft)) {
      const epoch = this.epoch
      showOrcaAlertDialog(this.getUIContext(), { message: '舍弃还没保存的改动？',
        primaryButton: { value: '继续编辑', action: () => {} },
        secondaryButton: { value: '舍弃', action: () => { if (this.epoch === epoch) this.list(this.startCreating && this.hosts.length === 0) } } })
    } else this.list(this.startCreating && this.hosts.length === 0)
  }

  @Builder
  chip(label: string, click: () => void, enabled: boolean = true) {
    Button(label, { type: ButtonType.Normal }).attributeModifier(new OrcaButtonStyle(this.color, this.surface, 36, 13))
      .enabled(enabled).onClick(click)
  }

  @Builder
  choice(label: string, items: DesktopItem[], selected: string, change: (index: number) => void) {
    Row({ space: 7 }) {
      Text(label).fontColor(this.muted).layoutWeight(1)
      Select(items.map((item: DesktopItem): SelectOption => ({ value: item.title })))
        .selected(items.findIndex((item: DesktopItem) => item.id === selected))
        .value(items.find((item: DesktopItem) => item.id === selected)?.title ?? (selected ? selected : '请选择'))
        .constraintSize({ maxWidth: '70%' }).enabled(items.length > 0 && !this.busy && !this.checkingCreate)
        .onSelect(change)
    }.width('100%')
  }

  @Builder
  line(label: string, text: string, placeholder: string, change: (value: string) => void) {
    Column({ space: 4 }) {
      Text(label).fontColor(this.muted).fontSize(13)
      TextInput({ text, placeholder }).fontColor(this.color).backgroundColor(this.surface).width('100%')
        .enabled(!this.busy && !this.checkingCreate).onChange(change)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  switchLine(label: string, checked: boolean, change: (value: boolean) => void) {
    Row() {
      Text(label).fontColor(this.color).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: checked }).enabled(!this.busy && !this.checkingCreate).onChange(change)
    }.width('100%')
  }

  @Builder
  catalog() {
    Column({ space: 8 }) {
      if (this.hosts.length > 1) {
        this.choice('执行主机', this.hosts, this.host, (index: number) => {
          this.host = this.hosts[index].id
          this.list(false)
        })
      }
      List({ space: 5 }) {
        ForEach(this.rows, (item: DesktopItem) => {
          ListItem() {
            Column({ space: 4 }) {
              Text(item.title).fontColor(this.color).fontSize(16)
              Text(item.detail).fontColor(this.muted).fontSize(12)
            }.width('100%').alignItems(HorizontalAlign.Start).padding(10).backgroundColor(this.surface).borderRadius(8)
          }.onClick(() => this.open(item))
        }, (item: DesktopItem) => `${item.id}:${item.title}:${item.detail}`)
        if (!this.busy && !this.notice && !this.rows.length) {
          ListItem() { Text('暂无自动化。').fontColor(this.muted).padding(12) }
        }
      }.width('100%').layoutWeight(1)
    }.width('100%').layoutWeight(1).padding(10)
  }

  @Builder
  basicFields(draft: AutomationDraft) {
    this.line('名称', draft.name, '自动化名称', (value: string) => draft.name = value)
    Text('说明').fontColor(this.muted).fontSize(13)
    TextArea({ text: draft.prompt, placeholder: '让 Agent 做什么？' }).height(112).fontColor(this.color)
      .backgroundColor(this.surface).width('100%').enabled(!this.busy && !this.checkingCreate).onChange((value: string) => draft.prompt = value)
    if (this.inventoryError) Text(this.inventoryError).fontColor(this.muted).fontSize(13)
    this.choice('项目', this.projects, this.projects.some((project: AutomationSetup) => project.id === draft.setupId) ? draft.setupId : '',
      (index: number) => this.selectProject(this.projects[index]))
    if (draft.setupId && !this.projects.find((project: AutomationSetup) => project.id === draft.setupId)?.folder) {
      this.choice('工作区模式', [{ id: 'new_per_run', title: '每次新建', detail: '' }, { id: 'existing', title: '使用现有工作区', detail: '' }],
        draft.workspaceMode, (index: number) => {
          draft.workspaceMode = index === 0 ? 'new_per_run' : 'existing'
          this.loadAgents()
        })
    }
    if (draft.workspaceMode === 'existing') {
      this.choice('工作区', this.workspaces, draft.workspaceId, (index: number) => {
        draft.workspaceId = this.workspaces[index].id
        this.loadAgents()
      })
    }
    this.choice('Agent', this.agents, draft.agentId, (index: number) => draft.agentId = this.agents[index].id)
    if (this.agentBusy) Text('正在读取 Agent…').fontColor(this.muted).fontSize(13)
    if (this.agentError) Text(this.agentError).fontColor(this.muted).fontSize(13)
    this.line('排程', draft.rrule, 'Cron 或 RRULE', (value: string) => draft.rrule = value)
    this.choice('常用排程', [{ id: '0 * * * *', title: '每小时', detail: '' }, { id: '0 9 * * *', title: '每天 09:00', detail: '' },
      { id: '0 9 * * 1-5', title: '工作日 09:00', detail: '' }, { id: '0 9 * * 1', title: '每周一 09:00', detail: '' }], draft.rrule,
      (index: number) => { draft.rrule = ['0 * * * *', '0 9 * * *', '0 9 * * 1-5', '0 9 * * 1'][index] })
    this.switchLine('启用定时运行', draft.enabled, (value: boolean) => draft.enabled = value)
  }

  @Builder
  advancedFields(draft: AutomationDraft) {
    this.line('时区', draft.timezone, '例如 Asia/Shanghai', (value: string) => draft.timezone = value)
    this.line('错过后补跑（分钟）', draft.grace, '0 表示不补跑', (value: string) => draft.grace = value)
    if (draft.workspaceMode === 'new_per_run') {
      this.line('起始分支', draft.baseBranch, '留空使用项目默认分支', (value: string) => draft.baseBranch = value)
      this.choice('项目初始化脚本', [{ id: 'inherit', title: '项目默认', detail: '' }, { id: 'run', title: '运行', detail: '' },
        { id: 'skip', title: '跳过', detail: '' }], draft.setupDecision, (index: number) => {
          draft.setupDecision = ['inherit', 'run', 'skip'][index]
          draft.setupDecisionEdited = true
        })
    } else this.switchLine('复用 Agent 会话', draft.reuseSession, (value: boolean) => draft.reuseSession = value)
    this.line('Agent 参数', draft.extraAgentArgs, '可选', (value: string) => draft.extraAgentArgs = value)
    this.line('运行前检查命令', draft.precheckCommand, '可选，由所选主机执行', (value: string) => draft.precheckCommand = value)
    if (draft.precheckCommand.trim()) this.line('检查超时（秒）', draft.precheckTimeout, '秒', (value: string) => draft.precheckTimeout = value)
  }

  @Builder
  editView(draft: AutomationDraft) {
    Scroll() {
      Column({ space: 10 }) {
        if (this.checkingCreate) Text(`待核对 · ${draft.name}`).fontColor(this.color).width('100%')
        else if (this.advanced) this.advancedFields(draft)
        else this.basicFields(draft)
        Row({ space: 6 }) {
          if (!this.checkingCreate) this.chip(this.advanced ? '基本设置' : '高级设置', () => this.advanced = !this.advanced, !this.busy)
          Blank()
          Button(this.checkingCreate ? '核对创建结果' : this.selected ? '保存' : '创建', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.surface, this.color, 38))
            .enabled(!this.busy && (this.checkingCreate || (!!draft.name.trim() && !!draft.prompt.trim() && !!draft.agentId)))
            .onClick(() => this.save())
        }.width('100%')
        if (this.selected && !this.advanced) {
          Row({ space: 6 }) {
            this.chip('立即运行', () => this.confirmAction(false), !this.busy)
            this.chip('移除', () => this.confirmAction(true), !this.busy)
          }.width('100%')
          Text('运行记录').fontColor(this.color).fontSize(16)
          ForEach(this.runs, (item: DesktopItem) => {
            Column({ space: 4 }) {
              Text(item.title).fontColor(this.color).maxLines(2)
              Text(item.detail).fontColor(this.muted).fontSize(12).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width('100%').alignItems(HorizontalAlign.Start).padding(8).backgroundColor(this.surface).borderRadius(8)
              .onClick(() => this.runDetail = item)
          }, (item: DesktopItem) => `${item.id}:${item.detail.substring(0, 80)}`)
          if (!this.runs.length) Text('暂无运行记录。').fontColor(this.muted).fontSize(13)
        }
      }.width('100%').padding(12).alignItems(HorizontalAlign.Start)
    }.width('100%').layoutWeight(1).align(Alignment.TopStart)
  }

  @Builder
  reviewSetup(prompt: AutomationConsent) {
    Text(`允许「${prompt.repo}」的初始化脚本？`).fontColor(this.color).fontSize(17).padding(10)
    Scroll() {
      Text(prompt.script).fontColor(this.color).fontFamily('monospace').fontSize(13).copyOption(CopyOptions.LocalDevice).padding(12).width('100%')
    }.width('100%').layoutWeight(1).align(Alignment.TopStart)
    Row({ space: 8 }) {
      this.chip('取消', () => this.answerConsent('cancel'))
      this.chip('跳过脚本', () => this.answerConsent('skip'))
      Blank()
      Button(prompt.versionOnly ? '信任此版本' : '始终信任项目', { type: ButtonType.Normal })
        .attributeModifier(new OrcaButtonStyle(this.surface, this.color)).onClick(() => this.answerConsent('run'))
    }.width('100%').padding(10)
  }

  build() {
    Column({ space: 4 }) {
      Row({ space: 7 }) {
        this.chip('返回', () => this.back(), !this.editing || !this.busy || !!this.consent)
        Text(this.runDetail ? this.runDetail.title : this.editing ? (this.selected?.title ?? '新建自动化') : '自动化')
          .fontColor(this.color).fontSize(17).maxLines(1).layoutWeight(1)
        if (!this.editing) {
          this.chip('刷新', () => this.list(true), !this.busy)
          this.chip('新建', () => this.open(), !this.busy)
        }
      }.width('100%').padding(8)
      if (this.consent) this.reviewSetup(this.consent)
      else if (this.runDetail) {
        Scroll() { Text(this.runDetail.detail).fontSize(13).fontColor(this.color).width('100%').copyOption(CopyOptions.LocalDevice).padding(12) }
          .width('100%').layoutWeight(1).align(Alignment.TopStart)
      } else if (!this.editing) this.catalog()
      else if (this.draft) this.editView(this.draft)
      else if (!this.busy) this.chip('重试', () => this.open(this.selected))
      if (this.busy && !this.consent) LoadingProgress().width(24).height(24).margin(4)
      if (this.notice) Text(this.notice).fontSize(13).fontColor(this.color).backgroundColor(this.surface).width('100%').padding(8)
    }.width('100%').layoutWeight(1)
  }
}
