import { orcaButton } from '../theme/OrcaButtonStyle'
import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { pasteboard } from '@kit.BasicServicesKit'
import { CreatedWorkspace, DesktopItem, TaskProject, TaskProjectComment, TaskProjectDetail, TaskProjectDiscussion, TaskProjectSection,
  TaskProjectsSession, TaskProjectTable, TaskProjectView, WorkspaceCreation } from '../orca/mobile'
import { OrcaMarkdown } from './OrcaMarkdown'
import { OrcaWorkspaceCreate } from './OrcaWorkspaceCreate'

@Component
export struct OrcaTaskProjects {
  session?: TaskProjectsSession
  @Prop @Watch('back') backRequest: number = 0
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  onExit: () => void = () => {}
  onLink: (url: string) => void = () => {}
  onWorkspace: (row: CreatedWorkspace) => void = () => {}
  @State private projects: TaskProject[] = []
  @State private link: string = ''
  @State private project?: TaskProject = undefined
  @State private views: TaskProjectView[] = []
  @State private view?: TaskProjectView = undefined
  @State private table?: TaskProjectTable = undefined
  @State private query: string = ''
  @State private row?: DesktopItem = undefined
  @State private detail?: TaskProjectDetail = undefined
  @State private commentDraft: string = ''
  @State private loading: boolean = false
  @State private writing: boolean = false
  @State private notice: string = ''
  @State private workspace?: WorkspaceCreation = undefined
  @State private workspaceBack: number = 0
  @State private expandedThreads: string[] = []
  @State private copiedLink: boolean = false
  private refreshTable: boolean = false
  private appliedQuery: string = ''
  private request: number = 0

  aboutToAppear(): void { this.loadProjects() }
  aboutToDisappear(): void { this.request += 1 }

  private back(): void {
    if (this.workspace) { this.workspaceBack += 1; return }
    if (this.writing) return
    ++this.request
    this.loading = false
    this.notice = ''
    if (this.row) {
      this.row = undefined
      this.detail = undefined
      this.commentDraft = ''
      this.expandedThreads = []
      this.copiedLink = false
      if (this.refreshTable && this.view) this.openView(this.view, this.appliedQuery)
    }
    else if (this.view) { this.view = undefined; this.table = undefined }
    else if (this.project) this.project = undefined
    else this.onExit()
  }

  private async startWorkspace(row: DesktopItem): Promise<void> {
    if (!this.session || this.loading || this.writing) return
    const at = ++this.request
    this.loading = true
    this.notice = ''
    try {
      const session = await this.session.workspace(row.id)
      if (at === this.request) this.workspace = session
      else session.dispose()
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
    finally { if (at === this.request) this.loading = false }
  }

  private async copyLink(url: string): Promise<void> {
    const at = this.request
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url))
      if (at === this.request) this.copiedLink = true
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
  }

  private confirmState(state: string): void {
    const at = this.request
    const label = state === 'open' ? '重新打开' : '关闭'
    const row = this.row
    if (!row || !state || this.writing || this.loading) return
    showOrcaAlertDialog(this.getUIContext(), { title: `${label}此条目？`, message: row.title,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: label, action: () => { if (at === this.request) this.changeState(state) } } })
  }

  private async changeState(state: string): Promise<void> {
    const row = this.row
    if (!this.session || !row || this.detail?.stateAction !== state || this.loading || this.writing) return
    const at = ++this.request
    this.writing = true
    this.notice = ''
    try {
      const warning = await this.session.state(row.id, state)
      if (at !== this.request) return
      this.refreshTable = true
      this.writing = false
      await this.openRow(row, warning)
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
    finally { if (at === this.request) this.writing = false }
  }

  private confirmMerge(index: number): void {
    const method = ['merge', 'squash', 'rebase'][index]
    const label = ['合并', '压缩合并', '变基合并'][index]
    const at = this.request
    if (!method || !this.row || !this.detail?.canMerge) return
    showOrcaAlertDialog(this.getUIContext(), { title: `${label}此 PR？`, message: this.row.title,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: label, action: () => { if (at === this.request) this.merge(method) } } })
  }

  private async merge(method: string): Promise<void> {
    const row = this.row
    if (!this.session || !row || !this.detail?.canMerge || this.loading || this.writing) return
    const at = ++this.request
    this.writing = true
    this.notice = ''
    try {
      const warning = await this.session.merge(row.id, method)
      if (at !== this.request) return
      this.writing = false
      this.refreshTable = true
      await this.openRow(row, warning || 'PR 已合并。')
    } catch (error) {
      if (at === this.request) {
        this.writing = false
        await this.openRow(row, (error as Error).message)
      }
    } finally { if (at === this.request) this.writing = false }
  }

  private async loadProjects(): Promise<void> {
    const session = this.session
    if (!session) return
    const at = ++this.request
    this.loading = true
    this.notice = ''
    try {
      const result = await session.list()
      if (at !== this.request) return
      this.projects = result.projects
      this.notice = result.notice
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
    finally { if (at === this.request) this.loading = false }
  }

  private async pickProject(project?: TaskProject): Promise<void> {
    const session = this.session
    if (!session || this.loading) return
    const at = ++this.request
    this.loading = true
    this.notice = ''
    this.views = []
    try {
      const resolved = project ? undefined : await session.resolve(this.link)
      if (at !== this.request) return
      const picked = project ?? resolved?.project
      if (!picked) return
      this.project = picked
      const views = await session.views(picked)
      if (at !== this.request) return
      this.views = views
      const match = resolved?.viewNumber ? views.find((view: TaskProjectView) => view.number === resolved.viewNumber) : undefined
      if (match?.supported) this.openView(match)
      else if (match) this.notice = '安卓版基线支持表格视图。'
      else if (!views.some((view: TaskProjectView) => view.supported)) this.notice = '这个项目没有可用的表格视图。'
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
    finally { if (at === this.request) this.loading = false }
  }

  private async openView(view: TaskProjectView, query?: string, keepNotice: string = ''): Promise<void> {
    const session = this.session
    const project = this.project
    if (!session || !project || !view.supported) return
    const at = ++this.request
    this.view = view
    this.table = undefined
    this.loading = true
    this.notice = keepNotice
    try {
      const table = await session.table(project, view.id, query)
      if (at !== this.request) return
      this.query = table.query
      this.appliedQuery = table.query
      this.refreshTable = false
      this.table = table
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
    finally { if (at === this.request) this.loading = false }
  }

  private async openRow(row: DesktopItem, keepNotice: string = ''): Promise<void> {
    const session = this.session
    if (!session) return
    const at = ++this.request
    this.row = row
    this.detail = undefined
    this.notice = keepNotice
    this.loading = true
    try {
      const detail = await session.detail(row.id)
      if (at === this.request) this.detail = detail
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
    finally { if (at === this.request) this.loading = false }
  }

  private async saveComment(): Promise<void> {
    const session = this.session
    const row = this.row
    if (!session || !row || this.loading || this.writing || !this.commentDraft.trim()) return
    const at = ++this.request
    this.writing = true
    this.notice = ''
    try {
      const warning = await session.comment(row.id, this.commentDraft)
      if (at !== this.request) return
      this.commentDraft = ''
      this.writing = false
      await this.openRow(row, warning)
    } catch (error) { if (at === this.request) this.notice = (error as Error).message }
    finally { if (at === this.request) this.writing = false }
  }

  @Builder
  private item(title: string, subtitle: string) {
    Column({ space: 4 }) {
      Text(title).fontSize(16).fontColor(this.color).width('100%')
      if (subtitle) Text(subtitle).fontSize(13).fontColor(this.muted).width('100%')
    }.width('100%').padding({ left: 14, right: 14, top: 10, bottom: 10 })
  }

  @Builder
  private projectPicker() {
    Row({ space: 6 }) {
      TextInput({ text: this.link, placeholder: '项目链接或 owner/编号' }).layoutWeight(1).fontColor(this.color)
        .backgroundColor(this.surface).onChange((value: string) => this.link = value)
        .onSubmit(() => { if (this.link.trim()) this.pickProject() })
      Button('打开').attributeModifier(orcaButton()).enabled(!this.loading && !!this.link.trim()).onClick(() => this.pickProject())
      Button('刷新').attributeModifier(orcaButton()).enabled(!this.loading).onClick(() => this.loadProjects())
    }.width('100%').padding({ left: 14, right: 14 })
    List() {
      ForEach(this.projects, (project: TaskProject) => {
        ListItem() { this.item(project.title, project.detail) }.onClick(() => this.pickProject(project))
      }, (project: TaskProject) => project.id)
    }.width('100%').layoutWeight(1)
    if (!this.loading && !this.notice && !this.projects.length) Text('没有可访问的项目。').fontColor(this.muted).padding(14)
  }

  @Builder
  private viewPicker(project: TaskProject) {
    List() {
      ForEach(this.views, (view: TaskProjectView) => {
        ListItem() { this.item(view.title, view.supported ? '' : '此视图类型暂不可用') }
          .enabled(!this.loading && view.supported).onClick(() => this.openView(view))
      }, (view: TaskProjectView) => view.id)
    }.width('100%').layoutWeight(1)
    if (!this.loading && this.notice) Button('重新加载视图').attributeModifier(orcaButton()).onClick(() => this.pickProject(project))
  }

  @Builder
  private viewTable(view: TaskProjectView) {
    Row({ space: 6 }) {
      TextInput({ text: this.query, placeholder: '筛选项目条目' }).layoutWeight(1).fontColor(this.color)
        .backgroundColor(this.surface).onChange((value: string) => this.query = value)
        .onSubmit(() => this.openView(view, this.query))
      Button('筛选').attributeModifier(orcaButton()).enabled(!this.loading).onClick(() => this.openView(view, this.query))
      Button('重置').attributeModifier(orcaButton()).enabled(!this.loading).onClick(() => this.openView(view))
    }.width('100%').padding({ left: 14, right: 14 })
    List() {
      ForEach(this.table?.sections ?? [], (section: TaskProjectSection) => {
        if (section.title) { ListItem() { this.item(section.title, '') } }
        ForEach(section.rows, (row: DesktopItem) => {
          ListItem() { this.item(row.title, row.detail) }.onClick(() => this.openRow(row))
        }, (row: DesktopItem) => row.id)
      }, (section: TaskProjectSection) => section.id)
    }.width('100%').layoutWeight(1)
    if (this.table && !this.table.sections.some((section: TaskProjectSection) => section.rows.length > 0)) {
      Text('没有匹配的条目。').fontColor(this.muted).padding(14)
    }
  }

  @Builder
  private discussionComment(comment: TaskProjectComment) {
    Column({ space: 4 }) {
      Text(comment.source).fontSize(12).fontColor(this.muted).width('100%')
      Text(comment.date ? `${comment.title} · ${comment.date}` : comment.title).fontSize(13).fontColor(this.muted).width('100%')
      OrcaMarkdown({ content: comment.detail, color: this.color, surface: this.surface, onLink: this.onLink })
    }.width('100%')
  }

  @Builder
  private rowContent(row: DesktopItem) {
    Scroll() {
      Column({ space: 8 }) {
        if (this.detail) {
          if (this.detail.body) OrcaMarkdown({ content: this.detail.body, color: this.color, surface: this.surface, onLink: this.onLink })
          if (this.detail.canComment) {
            Row() {
              Text('讨论').fontSize(15).fontColor(this.color).layoutWeight(1)
              Text(this.detail.commentCount ? `${this.detail.commentCount} 条评论` : '暂无评论').fontSize(12).fontColor(this.muted)
            }.width('100%')
            ForEach(this.detail.discussion, (group: TaskProjectDiscussion) => {
              if (group.resolved && !this.expandedThreads.includes(group.id)) {
                Button(`${group.root.title}已解决的${group.id.startsWith('thread:') ? '线程' : '评论'} · ${group.replies.length + 1} 条`).attributeModifier(orcaButton())
                  .onClick(() => this.expandedThreads = [...this.expandedThreads, group.id])
              } else {
                Column({ space: 8 }) {
                  this.discussionComment(group.root)
                  ForEach(group.replies, (reply: TaskProjectComment) => {
                    Column() { this.discussionComment(reply) }.width('100%').padding({ left: 14 })
                  }, (reply: TaskProjectComment) => reply.id)
                }.width('100%')
              }
            }, (group: TaskProjectDiscussion) => `${group.id}:${group.resolved}:${group.replies.length}`)
            TextArea({ text: this.commentDraft, placeholder: '添加评论' })
              .fontColor(this.color).backgroundColor(this.surface).height(88).enabled(!this.writing)
              .onChange((value: string) => this.commentDraft = value)
            Button('发送评论').attributeModifier(orcaButton()).enabled(!this.writing && !!this.commentDraft.trim()).onClick(() => this.saveComment())
          }
          if (this.detail.canStartWorkspace) Button('创建工作区').attributeModifier(orcaButton()).enabled(!this.loading && !this.writing)
            .onClick(() => this.startWorkspace(row))
          if (this.detail.url) {
            Button('在 GitHub 打开').attributeModifier(orcaButton()).onClick(() => this.onLink(this.detail?.url ?? ''))
            Button(this.copiedLink ? '已复制' : '复制 GitHub 链接').attributeModifier(orcaButton()).onClick(() => this.copyLink(this.detail?.url ?? ''))
          }
          if (this.detail.stateAction) Button(this.detail.stateAction === 'open' ? '重新打开条目' : '关闭条目').attributeModifier(orcaButton())
            .enabled(!this.loading && !this.writing).onClick(() => this.confirmState(this.detail?.stateAction ?? ''))
          if (this.detail.showMerge) {
            Select([{ value: '合并' }, { value: '压缩合并' }, { value: '变基合并' }]).value('合并 PR')
              .enabled(this.detail.canMerge && !this.loading && !this.writing).onSelect((index: number) => this.confirmMerge(index))
            if (!this.detail.canMerge) Text('合并需要先在桌面 Orca 添加此仓库。').fontSize(13).fontColor(this.muted)
          }
        } else if (!this.loading) Button('重新加载详情').attributeModifier(orcaButton()).onClick(() => this.openRow(row))
      }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
    }.width('100%').layoutWeight(1).align(Alignment.TopStart)
  }

  build() {
    if (this.workspace) {
      OrcaWorkspaceCreate({ session: this.workspace, backRequest: this.workspaceBack, color: this.color,
        muted: this.muted, surface: this.surface, onExit: () => this.workspace = undefined, onCreated: this.onWorkspace })
    } else Column() {
      Row({ space: 8 }) {
        Button('返回').attributeModifier(orcaButton()).enabled(!this.writing).onClick(() => this.back())
        Text(this.row?.title ?? this.view?.title ?? this.project?.title ?? 'GitHub 项目')
          .fontSize(18).fontColor(this.color).layoutWeight(1).maxLines(2)
      }.width('100%').padding(14)
      if (this.row) this.rowContent(this.row)
      else if (this.view) this.viewTable(this.view)
      else if (this.project) this.viewPicker(this.project)
      else this.projectPicker()
      if (this.loading || this.writing) LoadingProgress().width(26).height(26).margin(8)
      if (this.notice) Text(this.notice).width('100%').fontColor(this.muted).padding(12)
    }.width('100%').layoutWeight(1)
  }
}
