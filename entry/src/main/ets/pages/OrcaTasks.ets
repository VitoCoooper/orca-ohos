import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { pasteboard } from '@kit.BasicServicesKit'
import { CreatedWorkspace, DesktopConnection, DesktopItem, TaskComment, TaskDetail, TaskProjectsSession, TaskReview,
  TaskReviewJob, TaskRow, WorkspaceCreation, WorkspaceRepository } from '../orca/mobile'
import { OrcaMarkdown } from './OrcaMarkdown'
import { OrcaTaskProjects } from './OrcaTaskProjects'
import { OrcaWorkspaceCreate } from './OrcaWorkspaceCreate'
import { OrcaButtonStyle, orcaButton } from '../theme/OrcaButtonStyle'
import { orcaIconTint } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'

interface TaskSection {
  id: string
  title: string
  rows: TaskRow[]
}

@Component
export struct OrcaTasks {
  @Prop desktop?: DesktopConnection = undefined
  @Prop @Watch('leaveItem') backRequest: number = 0
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  onDepth: (inDetail: boolean) => void = () => {}
  onLink: (url: string) => void = () => {}
  onWorkspace: (row: CreatedWorkspace) => void = () => {}
  @State private repos: WorkspaceRepository[] = []
  @State private repoIndex: number = 0
  @State private createRepoIndex: number = -1
  @State private source: string = 'github'
  @State private search: string = ''
  @State private sections: TaskSection[] = []
  @State private gitlabFilter: number = 0
  @State private gitlabTodos: boolean = false
  @State private githubPulls: boolean = false
  @State private githubPreset: number = 0
  @State private hasMore: boolean = false
  @State private jiraFilter: number = 0
  @State private jiraSites: DesktopItem[] = []
  @State private jiraSite: string = ''
  @State private linearFilter: number = 1
  @State private linearWorkspaces: DesktopItem[] = []
  @State private linearWorkspace: string = ''
  @State private linearTeams: DesktopItem[] = []
  @State private linearTeamIds: string[] = []
  @State private linearOrder: number = 0
  @State private linearGroup: number = 0
  @State private linearBoard: boolean = false
  @State private item?: TaskRow = undefined
  private parents: TaskRow[] = []
  @State private detail?: TaskDetail = undefined
  @State private checksOpen: boolean = false
  @State private commentDraft: string = ''
  @State private actionsOpen: boolean = false
  @State private mergeOpen: boolean = false
  @State private loading: boolean = false
  @State private notice: string = ''
  @State private editor: string = ''
  @State private titleDraft: string = ''
  @State private bodyDraft: string = ''
  @State private teams: DesktopItem[] = []
  @State private team: string = ''
  @State private writing: boolean = false
  @State private uncertain: boolean = false
  @State private projectsOpen: boolean = false
  @State private projectsBack: number = 0
  private projectSession?: TaskProjectsSession
  private workspaceSession?: WorkspaceCreation
  @State private workspaceOpen: boolean = false
  @State private workspaceBack: number = 0
  private request: number = 0
  private open: boolean = false

  aboutToAppear(): void { this.open = true; this.loadRepos() }
  aboutToDisappear(): void { this.open = false; this.request += 1 }

  private async loadRepos(): Promise<void> {
    try {
      const repos = await this.desktop?.repositories()
      if (!this.open || !repos) return
      this.repos = repos.filter((repo) => repo.enabled)
      if (this.needsRepo() && !this.item) this.refresh()
    } catch (error) { if (this.open && this.needsRepo()) this.notice = (error as Error).message }
  }

  private needsRepo(): boolean { return this.source === 'github' || this.source === 'gitlab' }

  private repositoryOptions(): SelectOption[] {
    return [{ value: '所有仓库' }, ...this.repos.map((repo): SelectOption => ({ value: repo.title }))]
  }

  private async refresh(more: boolean = false): Promise<void> {
    const desktop = this.desktop
    if (!desktop || this.item || this.editor || this.projectsOpen) return
    if (more && (this.loading || !this.hasMore)) return
    const request = ++this.request
    const repository = this.repos[this.repoIndex] ?? (this.source === 'gitlab' && this.gitlabTodos ? this.repos[0] : undefined)
    this.loading = false
    this.notice = ''
    if (!more) { this.sections = []; this.hasMore = false }
    if (this.needsRepo() && !this.repos.length) {
      this.notice = '选择一个已配置任务来源的 Git 仓库。'
      return
    }
    this.loading = true
    try {
      if (this.source === 'jira' && !this.jiraSite) {
        const result = await desktop.jiraSites()
        if (this.request !== request) return
        this.jiraSites = result.sites
        this.jiraSite = result.selected
      }
      if (this.source === 'linear' && !this.linearWorkspace) {
        const result = await desktop.linearWorkspaces()
        if (this.request !== request) return
        this.linearWorkspaces = result.sites
        this.linearWorkspace = result.selected
        this.linearTeams = []
      }
      if (this.source === 'linear' && !this.linearTeams.length) {
        const teams = await desktop.linearTeams(this.linearWorkspace).catch((): DesktopItem[] => [])
        if (this.request !== request) return
        this.linearTeams = teams
      }
      const result = await desktop.tasks(this.source, repository?.id ?? '', this.search, {
        filter: this.source === 'linear' ? ['all', 'assigned', 'created', 'completed'][this.linearFilter] :
          this.source === 'jira' ? ['assigned', 'reported', 'all', 'done'][this.jiraFilter] : ['opened', 'merged', 'closed', 'all'][this.gitlabFilter],
        order: ['updated', 'priority', 'identifier'][this.linearOrder],
        group: ['none', 'status', 'assignee', 'priority', 'team'][this.linearBoard && !this.linearGroup ? 1 : this.linearGroup],
        site: this.source === 'jira' ? this.jiraSite : this.source === 'linear' ? this.linearWorkspace : undefined,
        teamIds: this.source === 'linear' ? this.linearTeamIds : undefined,
        view: this.source === 'gitlab' && this.gitlabTodos ? 'todos' : undefined,
        preset: (this.githubPulls ? ['prs', 'my-prs', 'review'] : ['issues', 'my-issues'])[this.githubPreset],
        more: more,
        repositories: this.needsRepo() && !repository && !more ? this.repos : undefined
      })
      if (this.request !== request) return
      const sections = new Map<string, TaskSection>()
      for (const row of result.rows) {
        const id = row.group ?? 'all'
        const section = sections.get(id)
        if (section) section.rows.push(row)
        else sections.set(id, { id: id, title: row.groupTitle ?? '', rows: [row] })
      }
      this.sections = Array.from(sections.values())
      this.notice = result.notice
      this.hasMore = result.hasMore
    } catch (error) {
      if (this.request === request) this.notice = (error as Error).message || '无法读取任务。'
    } finally { if (this.request === request) this.loading = false }
  }

  private async openItem(item: TaskRow, reload: boolean = false, keepNotice: boolean = false): Promise<void> {
    const desktop = this.desktop
    if (!desktop) return
    const request = ++this.request
    this.item = item
    this.onDepth(true)
    if (!reload) { this.detail = undefined; this.uncertain = false; this.commentDraft = '' }
    if (!keepNotice) this.notice = ''
    this.loading = true
    try {
      const detail = await desktop.taskDetail(item, reload)
      if (this.request === request) this.detail = detail
    } catch (error) {
      if (this.request === request) this.notice = (error as Error).message || '无法读取任务详情。'
    } finally { if (this.request === request) this.loading = false }
  }

  private leaveItem(): void {
    if (this.workspaceOpen) { this.workspaceBack += 1; return }
    if (this.projectsOpen) { this.projectsBack += 1; return }
    if (this.mergeOpen) { this.mergeOpen = false; return }
    if (this.checksOpen) { this.checksOpen = false; return }
    if (this.writing) return
    if (this.editor) {
      const changed = !!(this.titleDraft.trim() || this.bodyDraft.trim())
      if (changed && !this.uncertain) {
        const at = this.request
        showOrcaAlertDialog(this.getUIContext(), { message: '舍弃还没保存的改动？',
          primaryButton: { value: '继续编辑', action: () => {} },
          secondaryButton: { value: '舍弃', action: () => { if (at === this.request) this.closeEditor() } } })
      } else this.closeEditor()
      return
    }
    ++this.request
    const parent = this.parents.pop()
    if (parent) { this.openItem(parent); return }
    this.item = undefined
    this.detail = undefined
    this.loading = false
    this.notice = ''
    this.uncertain = false
    this.onDepth(false)
    this.refresh()
  }

  private startWorkspace(item: TaskRow): void {
    if (!this.desktop || this.loading || this.writing || this.uncertain) return
    try {
      this.workspaceSession = this.desktop.taskWorkspace(item)
      this.workspaceOpen = true
    } catch (error) { this.notice = (error as Error).message }
  }

  private openChild(parent: TaskRow, id: string): void {
    if (!this.desktop || this.loading || this.writing || this.uncertain) return
    try {
      const child = this.desktop.linearChild(parent, id)
      if (this.parents.some((row: TaskRow) => row.id === child.id)) return
      this.parents.push(parent)
      this.openItem(child)
    } catch (error) { this.notice = (error as Error).message }
  }

  private openProjects(): void {
    if (!this.desktop) return
    this.projectSession = this.desktop.taskProjects()
    this.projectsOpen = true
    this.onDepth(true)
  }

  private closeEditor(): void {
    ++this.request
    this.editor = ''
    this.loading = false
    if (!this.item) this.onDepth(false)
  }

  private edit(action: string): void {
    if (!this.desktop || this.writing || this.loading || this.uncertain) return
    const request = ++this.request
    this.editor = action
    this.createRepoIndex = this.repoIndex
    this.titleDraft = ''
    this.bodyDraft = ''
    this.notice = ''
    this.onDepth(true)
    if (action === 'new' && this.source === 'linear') {
      this.teams = []
      this.team = ''
      this.loading = true
      this.desktop.taskTeams().then((items: DesktopItem[]) => {
        if (this.request !== request) return
        this.teams = items
        this.team = items[0]?.id ?? ''
      }).catch((error: Error) => { if (this.request === request) this.notice = error.message })
        .finally(() => { if (this.request === request) this.loading = false })
    }
  }

  private async write(action: string, value: string = '', body: string = this.bodyDraft): Promise<void> {
    const desktop = this.desktop
    if (!desktop || this.writing || this.loading || this.uncertain) return
    const item = this.item
    if (action !== 'new' && !item) return
    const request = ++this.request
    this.writing = true
    this.notice = ''
    try {
      const result = action === 'new' ? await desktop.createTask(this.source, this.repos[this.createRepoIndex]?.id ?? '', this.team,
        this.titleDraft, this.bodyDraft) : item ? await desktop.changeTask(item, action, value, body) : ''
      if (this.request !== request) return
      this.writing = false
      if (result) {
        this.uncertain = true
        this.notice = result
      } else {
        if (action === 'comment') this.commentDraft = ''
        this.closeEditor()
        if (item) this.openItem(item, true)
        else this.refresh()
      }
    } catch (error) {
      if (this.request === request) this.notice = (error as Error).message || '任务更新未确认。'
    } finally { if (this.request === request) this.writing = false }
  }

  private verifyOutcome(): void {
    if (!this.uncertain) return
    this.uncertain = false
    this.closeEditor()
    const item = this.item
    if (item) this.openItem(item, true, true)
    else this.refresh()
  }

  private changeState(choice: DesktopItem): void {
    const at = this.request
    showOrcaAlertDialog(this.getUIContext(), { message: `将任务状态改为「${choice.title}」？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '更改', action: () => { if (at === this.request) this.write('state', choice.id) } } })
  }

  private merge(index: number): void {
    const method = ['merge', 'squash', 'rebase'][index]
    const label = ['合并', '压缩合并', '变基合并'][index]
    const at = this.request
    if (!this.item || !method || !this.detail?.review?.canMerge) return
    this.mergeOpen = false
    showOrcaAlertDialog(this.getUIContext(), { title: '合并请求', message: `用「${label}」合并 ${this.taskNumber(this.item)}？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: label, action: () => { if (at === this.request) this.write('merge', method) } } })
  }

  private taskNumber(item: TaskRow): string {
    if (item.provider === 'linear' || item.provider === 'jira') return item.detail
    return `${item.kind === 'mr' ? '!' : '#'}${item.number}`
  }

  private async copyTaskLink(url: string): Promise<void> {
    const at = this.request
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url))
      if (at === this.request) this.getUIContext().getPromptAction().showToast({ message: '已复制' })
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
  }

  @Builder
  private taskMenu(item: TaskRow) {
    Menu() {
      if (item.url) {
        MenuItem({ content: '复制链接' }).onClick(() => this.copyTaskLink(item.url))
        MenuItem({ content: '打开任务链接' }).onClick(() => this.onLink(item.url))
      }
      MenuItem({ content: this.uncertain ? '核对修改' : '刷新' }).enabled(!this.writing && !this.loading)
        .onClick(() => { if (this.uncertain) this.verifyOutcome(); else this.openItem(item, true) })
      if (this.detail?.statusChoices.length === 1) {
        MenuItem({ content: this.detail.statusChoices[0].title }).enabled(!this.loading && !this.writing && !this.uncertain)
          .onClick(() => { if (this.detail) this.changeState(this.detail.statusChoices[0]) })
      } else if (this.detail && this.detail.statusChoices.length > 1) {
        MenuItem({ content: '更改状态' }).enabled(!this.loading && !this.writing && !this.uncertain)
          .onClick(() => this.chooseStatus())
      }
      if (this.detail?.review?.showMerge) {
        MenuItem({ content: item.kind === 'mr' ? '合并合并请求' : '合并拉取请求' })
          .enabled(this.detail.review.canMerge && !this.writing && !this.loading && !this.uncertain)
          .onClick(() => this.mergeOpen = true)
      }
    }
  }

  private chooseStatus(): void {
    const at = this.request
    const choices = this.detail?.statusChoices ?? []
    showOrcaActionSheet(this.getUIContext(), { title: '更改状态', message: '选择任务状态', sheets: choices.map((choice: DesktopItem): SheetInfo => ({
      title: choice.title, action: () => { if (at === this.request) this.changeState(choice) }
    })) })
  }

  @Builder
  private mergeSheet() {
    Column({ space: 8 }) {
      Row() {
        Text('合并方式').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.color).layoutWeight(1)
        Button('取消', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.muted, Color.Transparent, 36, 14))
          .onClick(() => this.mergeOpen = false)
      }.width('100%')
      Button('合并', { type: ButtonType.Normal }).width('100%')
        .attributeModifier(new OrcaButtonStyle(this.color, this.surface, 44, 15))
        .onClick(() => this.merge(0))
      Button('压缩合并', { type: ButtonType.Normal }).width('100%')
        .attributeModifier(new OrcaButtonStyle(this.color, this.surface, 44, 15))
        .onClick(() => this.merge(1))
      Button('变基合并', { type: ButtonType.Normal }).width('100%')
        .attributeModifier(new OrcaButtonStyle(this.color, this.surface, 44, 15))
        .onClick(() => this.merge(2))
    }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 20 })
  }

  private checkLabel(state: string): string {
    switch (state) {
      case 'success': return '已通过'
      case 'failure': return '未通过'
      case 'pending': return '等待完成'
      case 'neutral': return '无结论'
      default: return '暂无检查'
    }
  }

  @Builder
  reviewChecks(review: TaskReview) {
    Column() {
      Row() {
        Button('返回').attributeModifier(orcaButton()).onClick(() => this.checksOpen = false)
        Text('检查').fontSize(18).fontColor(this.color).padding(12)
      }.width('100%').padding({ left: 14 })
      List({ space: 6 }) {
        ListItem() {
          Column({ space: 8 }) {
            Text(this.checkLabel(review.checkState)).fontColor(this.color)
          }.width('100%').alignItems(HorizontalAlign.Start).padding(10)
        }
        ForEach(review.jobs, (job: TaskReviewJob) => {
          ListItem() {
            Column({ space: 4 }) {
              Text(job.title).fontColor(this.color)
              Text(job.detail).fontSize(13).fontColor(this.muted)
            }.width('100%').alignItems(HorizontalAlign.Start).padding(10).backgroundColor(this.surface).borderRadius(8)
          }.onClick(() => { if (job.url) this.onLink(job.url) })
        }, (job: TaskReviewJob) => job.id)
      }.layoutWeight(1).width('100%').padding({ left: 14, right: 14 })
    }.layoutWeight(1).width('100%')
  }

  @Builder
  taskRow(row: TaskRow) {
    Column({ space: 4 }) {
      Text(row.title).fontColor(this.color).fontSize(16)
      Text(row.detail).fontColor(this.muted).fontSize(12).maxLines(2)
    }.width('100%').padding({ left: 14, right: 14, top: 10, bottom: 10 }).alignItems(HorizontalAlign.Start)
      .onClick(() => { if (row.kind === 'link') this.onLink(row.url); else this.openItem(row) })
  }

  @Builder
  sectionTitle(section: TaskSection) {
    Text(`${section.title}  ${section.rows.length}`).fontColor(this.muted).fontSize(13).fontWeight(FontWeight.Medium)
      .width('100%').padding({ left: 14, top: 12, bottom: 6 })
  }

  @Builder
  linearControls() {
    if (this.linearWorkspaces.length) {
      Row({ space: 8 }) {
        Select(this.linearWorkspaces.map((row: DesktopItem): SelectOption => ({ value: row.title })))
          .selected(this.linearWorkspaces.findIndex((row: DesktopItem) => row.id === this.linearWorkspace))
          .onSelect((index: number) => {
            this.linearWorkspace = this.linearWorkspaces[index].id
            this.linearTeams = []
            this.linearTeamIds = []
            this.refresh()
          })
        if (this.linearTeams.length) {
          Button(this.linearTeamIds.length ? `${this.linearTeamIds.length} 个团队` : '所有团队').attributeModifier(orcaButton())
            .onClick(() => this.pickLinearTeams())
        }
      }.padding({ left: 14, right: 14, bottom: 8 }).width('100%')
    }
    Row({ space: 8 }) {
      Select([{ value: '全部' }, { value: '指派给我' }, { value: '我创建的' }, { value: '已完成' }])
        .selected(this.linearFilter).onSelect((index: number) => { this.linearFilter = index; this.refresh() })
      Select([{ value: '列表' }, { value: '看板' }]).selected(this.linearBoard ? 1 : 0)
        .onSelect((index: number) => { this.linearBoard = index === 1; this.refresh() })
    }.padding({ left: 14, bottom: 8 }).width('100%')
    Row({ space: 8 }) {
      Select([{ value: '按更新时间' }, { value: '按优先级' }, { value: '按任务编号' }])
        .selected(this.linearOrder).onSelect((index: number) => { this.linearOrder = index; this.refresh() })
      Select([{ value: '不分组' }, { value: '按状态分组' }, { value: '按负责人分组' }, { value: '按优先级分组' }, { value: '按团队分组' }])
        .selected(this.linearBoard && !this.linearGroup ? 1 : this.linearGroup)
        .onSelect((index: number) => { this.linearGroup = this.linearBoard && index === 0 ? 1 : index; this.refresh() })
    }.padding({ left: 14, bottom: 8 }).width('100%')
  }

  private pickLinearTeams(): void {
    const at = this.request
    const rows: SheetInfo[] = [{ title: '所有团队', action: () => {
      if (at !== this.request) return
      this.linearTeamIds = []
      this.refresh()
    } }]
    for (const row of this.linearTeams) {
      const selected = this.linearTeamIds.includes(row.id)
      rows.push({ title: selected ? `✓ ${row.title}` : row.title, action: () => {
        if (at !== this.request) return
        this.linearTeamIds = selected ? this.linearTeamIds.filter((id: string) => id !== row.id) : [...this.linearTeamIds, row.id]
        this.refresh()
      } })
    }
    showOrcaActionSheet(this.getUIContext(), { title: '选择团队', message: '', sheets: rows })
  }

  @Builder
  taskList() {
    Row({ space: 8 }) {
      Text('任务').fontColor(this.color).fontSize(19).fontWeight(FontWeight.Medium).layoutWeight(1)
      Select([{ value: 'GitHub' }, { value: 'GitLab' }, { value: 'Linear' }, { value: 'Jira' }])
        .selected(['github', 'gitlab', 'linear', 'jira'].indexOf(this.source))
        .onSelect((index: number) => {
          this.source = ['github', 'gitlab', 'linear', 'jira'][index]
          this.jiraSite = ''
          this.jiraSites = []
          this.refresh()
        })
    }.padding({ left: 14, right: 14, bottom: 8 }).width('100%')
    if (this.source === 'linear') this.linearControls()
    else if (this.source === 'jira') {
      Row({ space: 8 }) {
        if (this.jiraSites.length) Select(this.jiraSites.map((site: DesktopItem): SelectOption => ({ value: site.title })))
          .selected(this.jiraSites.findIndex((site: DesktopItem) => site.id === this.jiraSite))
          .onSelect((index: number) => { this.jiraSite = this.jiraSites[index].id; this.refresh() })
        Select([{ value: '指派给我' }, { value: '我报告的' }, { value: '全部' }, { value: '已完成' }])
          .selected(this.jiraFilter).onSelect((index: number) => { this.jiraFilter = index; this.refresh() })
      }.width('100%').padding({ left: 14, right: 14, bottom: 8 })
    }
    else if (this.repos.length) {
      Row({ space: 8 }) {
        if (this.source !== 'gitlab' || !this.gitlabTodos) {
          Select(this.repositoryOptions())
            .selected(this.repoIndex + 1).value(this.repos[this.repoIndex]?.title ?? '所有仓库')
            .onSelect((index: number) => { this.repoIndex = index - 1; this.refresh() })
        }
        if (this.source === 'gitlab' && !this.gitlabTodos) {
          Select([{ value: '开启' }, { value: '已合并' }, { value: '已关闭' }, { value: '全部' }])
            .selected(this.gitlabFilter).onSelect((index: number) => { this.gitlabFilter = index; this.refresh() })
        }
        if (this.source === 'github') Button('项目', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.color, this.surface)).onClick(() => this.openProjects())
      }.padding({ left: 14, right: 14, bottom: 8 }).width('100%')
    }
    if (this.source === 'gitlab') {
      Row({ space: 8 }) {
        Select([{ value: '项目任务' }, { value: '待办' }]).selected(this.gitlabTodos ? 1 : 0)
          .onSelect((index: number) => { this.gitlabTodos = index === 1; this.refresh() })
        if (this.gitlabTodos) Button('刷新', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.color, this.surface)).enabled(!this.loading).onClick(() => this.refresh())
      }.padding({ left: 14, right: 14, bottom: 8 }).width('100%')
    }
    if (this.source === 'github' && this.repos.length) {
      Row({ space: 8 }) {
        Select([{ value: '议题' }, { value: '拉取请求' }]).selected(this.githubPulls ? 1 : 0).onSelect((index: number) => {
          this.githubPulls = index === 1
          this.githubPreset = 0
          this.search = ''
          this.refresh()
        })
        Select(this.githubPulls ? [{ value: '开启' }, { value: '我创建的' }, { value: '待我审查' }] : [{ value: '开启' }, { value: '指派给我' }])
          .selected(this.githubPreset).onSelect((index: number) => {
            this.githubPreset = index
            this.search = ''
            this.refresh()
          })
      }.padding({ left: 14, right: 14, bottom: 8 }).width('100%')
    }
    if (this.source === 'github' && !this.repos.length) Button('GitHub 项目', { type: ButtonType.Normal })
      .attributeModifier(new OrcaButtonStyle(this.color, this.surface)).margin({ left: 14, bottom: 8 })
      .onClick(() => this.openProjects())
    if (this.source !== 'gitlab' || !this.gitlabTodos) {
      Row({ space: 8 }) {
        TextInput({ text: this.search, placeholder: '搜索任务' }).fontColor(this.color).backgroundColor(this.surface)
          .fontSize(14).height(38).layoutWeight(1).onChange((value: string) => this.search = value).onSubmit(() => this.refresh())
        Button('搜索', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.color, this.surface, 38)).onClick(() => this.refresh())
        if (this.source !== 'jira') Button('新建', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.surface, this.color, 38))
          .enabled(!this.loading && !this.uncertain && (this.source === 'linear' || this.repos.length > 0))
          .onClick(() => this.edit('new'))
      }.width('100%').padding({ left: 14, right: 14, bottom: 8 })
    }
    if (this.source === 'linear' && this.linearBoard && this.sections.length) {
      Scroll() {
        Row({ space: 12 }) {
          ForEach(this.sections, (section: TaskSection) => {
            Column() {
              this.sectionTitle(section)
              List() {
                ForEach(section.rows, (row: TaskRow) => {
                  ListItem() { this.taskRow(row) }
                }, (row: TaskRow) => row.id)
              }.width('100%').layoutWeight(1)
            }.width(268).height('100%').backgroundColor(this.surface).borderRadius(8)
          }, (section: TaskSection) => section.id)
        }.height('100%').padding({ left: 14, right: 14 })
      }.scrollable(ScrollDirection.Horizontal).width('100%').layoutWeight(1).align(Alignment.TopStart)
    } else {
      List() {
        ForEach(this.sections, (section: TaskSection) => {
          if (section.id !== 'all') {
            ListItem() { this.sectionTitle(section) }
          }
          ForEach(section.rows, (row: TaskRow) => {
            ListItem() { this.taskRow(row) }
          }, (row: TaskRow) => row.id)
        }, (section: TaskSection) => section.id)
        if (this.hasMore) {
          ListItem() { Button('加载更多').attributeModifier(orcaButton()).enabled(!this.loading).onClick(() => this.refresh(true)) }
        }
      }.width('100%').layoutWeight(1).divider({ strokeWidth: 1, color: this.surface, startMargin: 14 })
    }
    if (!this.loading && !this.notice && !this.sections.length) Text('没有匹配的任务。').fontColor(this.muted).padding(14)
  }

  @Builder
  editView() {
    Scroll() {
      Column({ space: 10 }) {
        Text(this.editor === 'subtask' ? '新建子任务' : '新建任务')
          .fontSize(19).fontColor(this.color)
        if (this.editor === 'new' && this.source === 'linear' && this.teams.length) {
          Select(this.teams.map((row: DesktopItem): SelectOption => ({ value: row.detail ? `${row.title} · ${row.detail}` : row.title })))
            .selected(this.teams.findIndex((row: DesktopItem) => row.id === this.team)).enabled(!this.writing && !this.uncertain)
            .onSelect((index: number) => this.team = this.teams[index].id)
        }
        if (this.editor === 'new' && this.needsRepo() && this.repoIndex < 0) {
          Select(this.repos.map((repo): SelectOption => ({ value: repo.title }))).value(this.repos[this.createRepoIndex]?.title ?? '选择目标仓库')
            .selected(this.createRepoIndex).enabled(!this.writing && !this.uncertain)
            .onSelect((index: number) => this.createRepoIndex = index)
        }
        TextInput({ text: this.titleDraft, placeholder: '标题' }).fontColor(this.color).backgroundColor(this.surface)
          .enabled(!this.writing && !this.uncertain).onChange((text: string) => this.titleDraft = text)
        if (this.editor !== 'subtask') {
          TextArea({ text: this.bodyDraft, placeholder: '描述' })
            .fontColor(this.color).backgroundColor(this.surface).height(150).enabled(!this.writing && !this.uncertain)
            .onChange((text: string) => this.bodyDraft = text)
        }
        Row({ space: 6 }) {
          Button('返回').attributeModifier(orcaButton()).enabled(!this.writing).onClick(() => this.leaveItem())
          if (this.uncertain) Button('刷新核对').attributeModifier(orcaButton()).onClick(() => this.verifyOutcome())
          else Button('保存').attributeModifier(orcaButton('primary')).enabled(!this.writing && !this.loading && this.titleDraft.trim().length > 0 &&
            (this.editor !== 'new' || (this.source === 'linear' ? !!this.team : !!this.repos[this.createRepoIndex])))
            .onClick(() => this.write(this.editor, this.titleDraft))
        }.width('100%')
      }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
    }.width('100%').layoutWeight(1).align(Alignment.TopStart)
  }

  @Builder
  taskView(item: TaskRow) {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_chevron_left')).width(20).height(20).colorFilter(orcaIconTint(this.color))
      }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('返回').onClick(() => this.leaveItem())
      Text(this.taskNumber(item)).fontSize(17).fontColor(this.color).layoutWeight(1)
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_more')).width(20).height(20).colorFilter(orcaIconTint(this.color))
      }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('更多操作').onClick(() => this.actionsOpen = true)
        .bindMenu(this.actionsOpen, this.taskMenu(item), { placement: Placement.BottomRight, onDisappear: () => this.actionsOpen = false })
    }.width('100%').padding({ left: 14, right: 14 })
    Scroll() {
      Column({ space: 12 }) {
        Text(this.detail?.title ?? item.title).fontSize(21).fontColor(this.color).fontWeight(FontWeight.Medium)
        Text(this.detail?.state || item.detail).fontSize(13).fontColor(this.muted)
        if (this.detail) {
          if (this.detail.labels.length) Text(`标签 · ${this.detail.labels.join('、')}`).fontSize(13).fontColor(this.muted)
          if (this.detail.assignees.length) Text(`指派 · ${this.detail.assignees.join('、')}`).fontSize(13).fontColor(this.muted)
          if (item.provider === 'github' && this.detail.review && this.detail.review.jobs.length) {
            Button(`检查 · ${this.checkLabel(this.detail.review.checkState)}`).attributeModifier(orcaButton()).onClick(() => this.checksOpen = true)
          }
          if (this.detail.review?.notice) Text(this.detail.review.notice).fontSize(13).fontColor(this.muted)
          Text('描述').fontSize(16).fontColor(this.color).fontWeight(FontWeight.Medium)
          if (this.detail.body) OrcaMarkdown({ content: this.detail.body, color: this.color, surface: this.surface, onLink: this.onLink })
          else Text('暂无描述').fontSize(13).fontColor(this.muted)
          if (item.provider === 'linear') {
            Row() {
              Text('子任务').fontSize(16).fontColor(this.color).layoutWeight(1)
              Button('新建').attributeModifier(orcaButton()).enabled(!this.loading && !this.writing && !this.uncertain).onClick(() => this.edit('subtask'))
            }.width('100%')
            ForEach(this.detail.children ?? [], (child: DesktopItem) => {
              Button(`${child.detail} · ${child.title}`).attributeModifier(orcaButton()).width('100%').enabled(!this.loading && !this.writing && !this.uncertain)
                .onClick(() => this.openChild(item, child.id))
            }, (child: DesktopItem) => child.id)
          }
          Text('讨论').fontSize(16).fontColor(this.color).fontWeight(FontWeight.Medium)
          if (!this.detail.comments.length) Text('暂无评论').fontSize(13).fontColor(this.muted)
          if (this.detail.comments.length) {
            ForEach(this.detail.comments, (comment: TaskComment) => {
              Column({ space: 4 }) {
                Text(comment.title).fontSize(13).fontColor(this.muted)
                if (comment.location) Text(comment.location).fontSize(12).fontColor(this.muted)
                OrcaMarkdown({ content: comment.detail, color: this.color, surface: this.surface, onLink: this.onLink })
              }.width('100%').padding(10).alignItems(HorizontalAlign.Start).backgroundColor(this.surface).borderRadius(8)
            }, (comment: TaskComment) => comment.id)
          }
          if (this.detail.canWrite) {
            Row({ space: 8 }) {
              TextArea({ text: this.commentDraft, placeholder: '添加评论' }).layoutWeight(1).height(76)
                .fontColor(this.color).backgroundColor(this.surface).enabled(!this.writing && !this.uncertain)
                .onChange((value: string) => this.commentDraft = value)
              Button('发送').attributeModifier(orcaButton('primary')).enabled(!this.writing && !this.loading && !this.uncertain && !!this.commentDraft.trim())
                .onClick(() => this.write('comment', '', this.commentDraft))
            }.width('100%')
          }
        } else if (!this.loading) Button('重试详情').attributeModifier(orcaButton()).onClick(() => this.openItem(item, true))
      }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
    }.width('100%').layoutWeight(1).align(Alignment.TopStart)
    if (this.detail && (item.provider === 'jira' || this.detail.canWrite)) {
      Row() {
        Button('开始工作区', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.surface, this.color, 44, 15))
          .width('100%').enabled(!this.loading && !this.writing && !this.uncertain).onClick(() => this.startWorkspace(item))
      }.width('100%').padding({ left: 14, right: 14, top: 4, bottom: 8 })
    }
  }

  build() {
    Column() {
      if (this.workspaceOpen) {
        OrcaWorkspaceCreate({ session: this.workspaceSession, backRequest: this.workspaceBack, color: this.color,
          muted: this.muted, surface: this.surface,
          onExit: () => { this.workspaceOpen = false; this.workspaceSession = undefined }, onCreated: this.onWorkspace })
      } else if (this.projectsOpen) {
        OrcaTaskProjects({ session: this.projectSession, backRequest: this.projectsBack,
          color: this.color, muted: this.muted, surface: this.surface, onLink: this.onLink,
          onWorkspace: this.onWorkspace,
          onExit: () => { this.projectsOpen = false; this.projectSession = undefined; this.onDepth(false) } })
      } else {
        if (this.editor) this.editView()
        else if (this.checksOpen && this.detail?.review) this.reviewChecks(this.detail.review)
        else if (this.item) this.taskView(this.item)
        else this.taskList()
        if (this.loading || this.writing) LoadingProgress().width(28).height(28).margin(8)
        if (this.notice) Text(this.notice).width('100%').padding(12).fontColor(this.muted)
      }
    }.width('100%').layoutWeight(1).bindSheet($$this.mergeOpen, this.mergeSheet(), {
      height: SheetSize.FIT_CONTENT,
      backgroundColor: this.surface,
      showClose: false
    })
  }
}
