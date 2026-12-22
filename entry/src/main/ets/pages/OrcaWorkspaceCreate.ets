import { AutomationConsent, CreatedWorkspace, DesktopItem, WorkspaceCreateInput, WorkspaceCreation, WorkspaceProject } from '../orca/mobile'
import { OrcaButtonStyle } from '../theme/OrcaButtonStyle'
import { orcaIconTint } from '../theme/OrcaTheme'

const sourceTypes: DesktopItem[] = [
  { id: 'blank', title: '空白工作区', detail: '' }, { id: 'branch', title: '从分支开始', detail: '' },
  { id: 'named-branch', title: '创建指定分支', detail: '' }, { id: 'github', title: 'GitHub PR / Issue', detail: '' },
  { id: 'gitlab', title: 'GitLab MR / Issue', detail: '' }, { id: 'linear', title: 'Linear 任务', detail: '' },
  { id: 'jira', title: 'Jira 任务', detail: '' }
]
const blank: DesktopItem = { id: '', title: '稍后再启动 Agent', detail: '' }

@Component
export struct OrcaWorkspaceCreate {
  session?: WorkspaceCreation
  @Prop @Watch('back') backRequest: number = 0
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  onExit: () => void = () => {}
  onCreated: (row: CreatedWorkspace) => void = () => {}
  @State private projects: WorkspaceProject[] = []
  @State private project: string = ''
  @State private type: string = 'blank'
  @State private source: string = ''
  @State private query: string = ''
  @State private results: DesktopItem[] = []
  @State private searched: boolean = false
  @State private name: string = ''
  @State private note: string = ''
  @State private branchName: string = ''
  @State private reuseBranch: boolean = false
  @State private agents: DesktopItem[] = [blank]
  @State private agent: string = ''
  @State private runSetup: boolean = false
  @State private ssh: string = ''
  @State private checkingSsh: boolean = false
  @State private busy: boolean = false
  @State private notice: string = ''
  @State private consent?: AutomationConsent = undefined
  private finishConsent?: (choice: string) => void
  private mounted: boolean = false
  private agentsEpoch: number = 0

  aboutToAppear(): void { this.mounted = true; this.projectsRead() }
  aboutToDisappear(): void {
    this.mounted = false
    this.agentsEpoch += 1
    this.answer('cancel')
    this.session?.dispose()
  }

  private async projectsRead(): Promise<void> {
    if (this.busy || !this.session) return
    this.busy = true
    this.notice = ''
    try {
      const projects = await this.session.list()
      if (!this.mounted) return
      this.projects = projects
      this.pickProject(projects.find((row: WorkspaceProject) => row.id === this.project)?.id ?? projects[0]?.id ?? '')
    } catch (error) {
      if (this.mounted) this.notice = (error as Error).message || '无法读取项目。'
    } finally { if (this.mounted) this.busy = false }
  }

  private pickProject(id: string): void {
    this.agentsEpoch += 1
    this.checkingSsh = false
    this.project = id
    this.agent = ''
    this.agents = [blank]
    this.ssh = ''
    const task = this.session?.task
    this.pickType(task?.provider ?? 'blank')
    if (task && id) this.loadTaskSource(task.id)
    this.agentsRead()
  }

  private async loadTaskSource(sourceId: string): Promise<void> {
    const session = this.session
    const project = this.project
    if (!session || !project) return
    try {
      const rows = await session.sources(project, this.type, '')
      if (this.mounted && project === this.project) this.source = rows.find((row: DesktopItem) => row.id === sourceId)?.id ?? ''
    } catch (error) {
      if (this.mounted && project === this.project) this.notice = (error as Error).message
    }
  }

  private async agentsRead(connect: boolean = false): Promise<void> {
    if (!this.session || !this.project) return
    const epoch = ++this.agentsEpoch
    this.checkingSsh = true
    if (connect) this.notice = ''
    try {
      const result = await this.session.agents(this.project, connect)
      if (epoch !== this.agentsEpoch) return
      this.ssh = result.ssh
      this.agents = [blank, ...result.agents]
    } catch (error) {
      if (epoch === this.agentsEpoch) this.notice = (error as Error).message || '无法读取 Agent。'
    } finally { if (epoch === this.agentsEpoch) this.checkingSsh = false }
  }

  private pickType(type: string): void {
    this.type = type
    this.query = ''
    this.source = ''
    this.results = []
    this.searched = false
    this.reuseBranch = false
  }

  private async search(): Promise<void> {
    if (this.busy || !this.session) return
    this.busy = true
    this.notice = ''
    this.searched = true
    this.source = ''
    this.results = []
    try {
      const results = await this.session.sources(this.project, this.type, this.query)
      if (this.mounted) this.results = results
    } catch (error) {
      if (this.mounted) this.notice = (error as Error).message || '无法读取起点。'
    } finally { if (this.mounted) this.busy = false }
  }

  private async submitCreate(): Promise<void> {
    if (!this.canCreate() || !this.session) return
    const input: WorkspaceCreateInput = { project: this.project, type: this.type, source: this.source, name: this.name,
      note: this.note, branchName: this.branchName, reuse: this.reuseBranch, agent: this.agent, setup: this.runSetup ? 'run' : 'skip' }
    this.busy = true
    this.notice = ''
    try {
      const result = await this.session.create(input, (prompt: AutomationConsent) => new Promise<string>((resolve) => {
        if (!this.mounted) { resolve('cancel'); return }
        this.finishConsent = resolve
        this.consent = prompt
      }), () => this.mounted)
      if (result && this.mounted) this.onCreated(result)
    } catch (error) {
      if (this.mounted) this.notice = (error as Error).message || '无法创建工作区。'
    } finally { if (this.mounted) this.busy = false }
  }

  private answer(choice: string): void {
    const finish = this.finishConsent
    this.finishConsent = undefined
    this.consent = undefined
    finish?.(choice)
  }

  private back(): void {
    if (this.consent) this.answer('cancel')
    else if (!this.busy) this.onExit()
  }

  private canCreate(): boolean {
    return !this.busy && !!this.project && !this.ssh &&
      (this.type === 'blank' || (this.type === 'named-branch' ? !!this.branchName.trim() : !!this.source))
  }

  private availableTypes(): DesktopItem[] {
    return this.projects.find((row: WorkspaceProject) => row.id === this.project)?.folder
      ? sourceTypes.filter((row) => ['blank', 'linear', 'jira'].includes(row.id)) : sourceTypes
  }

  @Builder
  choice(label: string, rows: DesktopItem[], value: string, pick: (index: number) => void) {
    Row({ space: 8 }) {
      Text(label).fontSize(15).fontColor(this.color).layoutWeight(1)
      Select(rows.map((item: DesktopItem): SelectOption => ({ value: item.detail ? `${item.title} · ${item.detail}` : item.title })))
        .selected(rows.findIndex((row: DesktopItem) => row.id === value))
        .value(rows.find((row: DesktopItem) => row.id === value)?.title ?? '请选择')
        .height(36).font({ size: 14 }).fontColor(this.color).backgroundColor(this.surface)
        .optionFontColor(this.color).menuBackgroundColor(this.surface)
        .constraintSize({ maxWidth: '64%' }).enabled(!this.busy && rows.length > 0).onSelect(pick)
    }.width('100%').constraintSize({ minHeight: 44 })
  }

  @Builder
  form() {
    Scroll() {
      Column({ space: 11 }) {
        this.choice('项目', this.projects, this.project, (index: number) => this.pickProject(this.projects[index].id))
        if (this.ssh) {
          Text(this.ssh).fontColor(this.muted).fontSize(13)
          Button('连接 SSH', { type: ButtonType.Normal }).attributeModifier(new OrcaButtonStyle(this.color, this.surface))
            .enabled(!this.checkingSsh && !this.busy).onClick(() => this.agentsRead(true))
        }
        if (this.session?.task) {
          Text(this.session.task.title).fontSize(16).fontColor(this.color).width('100%')
          Text(this.session.task.detail).fontSize(13).fontColor(this.muted).width('100%')
        } else this.choice('起点', this.availableTypes(), this.type, (index: number) => this.pickType(this.availableTypes()[index].id))
        if (!this.session?.task && this.type === 'named-branch') {
          TextInput({ text: this.branchName, placeholder: '新分支名' }).fontColor(this.color).backgroundColor(this.surface)
            .enabled(!this.busy).onChange((value: string) => this.branchName = value)
        } else if (!this.session?.task && this.type !== 'blank') {
          Row({ space: 6 }) {
            TextInput({ text: this.query, placeholder: '输入名称或编号' }).fontColor(this.color).backgroundColor(this.surface)
              .fontSize(14).height(40).layoutWeight(1).enabled(!this.busy).onChange((value: string) => this.query = value).onSubmit(() => this.search())
            Button('搜索', { type: ButtonType.Normal }).attributeModifier(new OrcaButtonStyle(this.color, this.surface, 40))
              .enabled(!this.busy).onClick(() => this.search())
          }.width('100%')
          if (this.results.length) this.choice('搜索结果', this.results, this.source, (index: number) => {
            this.source = this.results[index].id
            this.reuseBranch = this.results[index].enabled === true
          })
          else if (this.searched && !this.busy && !this.notice) Text('未找到起点。').fontColor(this.muted).fontSize(13)
          if (this.type === 'branch' && this.results.find((row: DesktopItem) => row.id === this.source)?.enabled) {
            Row() {
              Text('复用现有分支').fontColor(this.color).layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.reuseBranch }).enabled(!this.busy).onChange((value: boolean) => this.reuseBranch = value)
            }.width('100%')
          }
        }
        TextInput({ text: this.name, placeholder: '工作区名称（可选）' }).fontColor(this.color).backgroundColor(this.surface)
          .maxLength(120).enabled(!this.busy).onChange((value: string) => this.name = value)
        TextArea({ text: this.note, placeholder: '备注（可选）' }).fontColor(this.color).backgroundColor(this.surface).height(84)
          .enabled(!this.busy).onChange((value: string) => this.note = value)
        this.choice('启动 Agent', this.agents, this.agent, (index: number) => this.agent = this.agents[index].id)
        Row() {
          Text('运行项目初始化脚本').fontColor(this.color).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.runSetup }).enabled(!this.busy).onChange((value: boolean) => this.runSetup = value)
        }.width('100%')
      }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
    }.width('100%').layoutWeight(1).align(Alignment.TopStart)
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_chevron_left')).width(20).height(20).colorFilter(orcaIconTint(this.color))
        }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('返回')
          .enabled(!this.busy || !!this.consent).onClick(() => this.back())
        Text('新建工作区').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.color).layoutWeight(1)
          .textAlign(TextAlign.Center).maxLines(1)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(17).fontColor([this.color])
        }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('刷新项目')
          .enabled(!this.busy && !this.consent).onClick(() => this.projectsRead())
      }.width('100%').height(52).padding({ left: 8, right: 8 })
      if (this.consent) {
        Text(`审核「${this.consent.repo}」的初始化脚本`).fontColor(this.color).fontSize(16).padding(10)
        Scroll() {
          Text(this.consent.script).fontColor(this.color).fontFamily('monospace').fontSize(13)
            .copyOption(CopyOptions.LocalDevice).width('100%').padding(10)
        }.width('100%').layoutWeight(1).align(Alignment.TopStart)
        Row({ space: 8 }) {
          Button('取消', { type: ButtonType.Normal }).attributeModifier(new OrcaButtonStyle(this.muted, this.surface, 40))
            .layoutWeight(1).onClick(() => this.answer('cancel'))
          Button('跳过脚本', { type: ButtonType.Normal }).attributeModifier(new OrcaButtonStyle(this.color, this.surface, 40))
            .layoutWeight(1).onClick(() => this.answer('skip'))
          Button('运行此版本', { type: ButtonType.Normal }).attributeModifier(new OrcaButtonStyle(this.surface, this.color, 40))
            .layoutWeight(1).onClick(() => this.answer('run'))
        }.width('100%').padding(14)
      } else if (this.projects.length) {
        this.form()
        Row() {
          Button('创建工作区', { type: ButtonType.Normal }).attributeModifier(new OrcaButtonStyle(this.surface, this.color, 44, 15))
            .width('100%').enabled(this.canCreate()).onClick(() => this.submitCreate())
        }.width('100%').padding({ left: 14, right: 14, top: 4, bottom: 10 })
      }
      else if (!this.busy && !this.notice) Text('未找到可用项目。').fontColor(this.muted).padding(12)
      if ((this.busy || this.checkingSsh) && !this.consent) LoadingProgress().width(24).height(24).margin(4)
      if (this.notice) Text(this.notice).fontSize(13).fontColor(this.color).backgroundColor(this.surface).width('100%').padding(8)
    }.width('100%').layoutWeight(1)
  }
}
