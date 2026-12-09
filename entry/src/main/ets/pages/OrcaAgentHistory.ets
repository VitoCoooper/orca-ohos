import { orcaButton } from '../theme/OrcaButtonStyle'
import {
  AgentHistoryDestination, AgentHistoryHandoff, AgentHistoryHandoffResult, AgentHistoryRow,
  AgentHistoryScanIssue, AgentHistorySection, AgentHistorySession, DesktopItem
} from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'
import { pasteboard } from '@kit.BasicServicesKit'

@Component
export struct OrcaAgentHistory {
  session?: AgentHistorySession
  @Prop name: string = ''
  @Prop pickingHandoff: boolean = false
  @Prop @Watch('connectionChanged') connected: boolean = false
  @Prop @Watch('goBack') backRequest: number = 0
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  onExit: () => void = () => {}
  onOpen: (target: AgentHistoryDestination) => void = () => {}
  onReconnect: () => void = () => {}
  @State private scope: string = 'workspace'
  @State private query: string = ''
  @State private excluded: string[] = []
  @State private sort: string = 'updated'
  @State private agents: DesktopItem[] = []
  @State private sections: AgentHistorySection[] = []
  @State private options: boolean = false
  @State private state: string = 'loading'
  @State private refreshing: boolean = false
  @State private error: string = ''
  @State private notice: string = ''
  @State private skipped: AgentHistoryScanIssue[] = []
  @State private showSkipped: boolean = false
  @State private copyFeedback: string = ''
  @State private resuming: string = ''
  @State private handoffOpen: boolean = false
  @State private handoffDraft?: AgentHistoryHandoff = undefined
  @State private handoffResult?: AgentHistoryHandoffResult = undefined
  @State private contextMode: string = 'focused'
  private revision: number = 0
  private alive: boolean = false
  private stopWatching?: () => void
  private associationChanged: boolean = false
  private reading: boolean = false

  aboutToAppear(): void {
    this.alive = true
    this.stopWatching = this.session?.watch((associationChanged: boolean) => {
      if (!this.alive) return
      this.syncSections()
      this.associationChanged = this.associationChanged || associationChanged
      this.refreshAssociations()
    })
    this.load(false)
  }

  aboutToDisappear(): void {
    this.alive = false
    this.revision += 1
    this.stopWatching?.()
    this.stopWatching = undefined
  }

  private connectionChanged(): void {
    if (this.alive && this.connected) this.load(false)
  }

  private goBack(): void {
    if (this.handoffOpen) this.handoffOpen = false
    else if (this.options) this.options = false
    else this.onExit()
  }

  private syncSections(): void {
    this.sections = this.session?.sections(this.query, this.excluded, this.sort) ?? []
  }

  private refreshAssociations(): void {
    if (this.associationChanged && !this.reading && !this.resuming && !this.handoffOpen && this.connected && this.state === 'ready') {
      this.associationChanged = false
      this.load(false, true)
    }
  }

  private async load(force: boolean, keepRows: boolean = false): Promise<void> {
    const session = this.session
    const revision = ++this.revision
    if (!session || !this.connected) {
      this.state = 'offline'
      this.refreshing = false
      return
    }
    this.reading = true
    if ((!force && !keepRows) || this.state !== 'ready') this.state = 'loading'
    this.refreshing = force
    this.error = ''
    try {
      const result = await session.load(this.scope, force)
      if (!this.alive || revision !== this.revision) return
      this.state = result.supported ? 'ready' : 'unsupported'
      this.agents = result.agents
      this.notice = result.notice
      this.skipped = result.skipped
      this.syncSections()
    } catch (error) {
      if (!this.alive || revision !== this.revision) return
      if (this.state !== 'ready') this.state = this.connected ? 'error' : 'offline'
      this.error = (error as Error).message || '无法加载 Agent 会话。'
    } finally {
      if (revision === this.revision) {
        this.reading = false
        this.refreshing = false
        this.refreshAssociations()
      }
    }
  }

  private async resume(row: AgentHistoryRow): Promise<void> {
    const session = this.session
    if (!session || !this.connected || this.resuming || this.state !== 'ready') return
    this.resuming = row.id
    this.error = ''
    this.handoffResult = undefined
    try {
      const target = await session.resume(row.id, (): boolean => this.alive && this.resuming === row.id)
      if (this.alive) this.onOpen(target)
    } catch (error) {
      if (this.alive) this.error = (error as Error).message || '无法恢复会话。'
    } finally { if (this.alive) { this.resuming = ''; this.refreshAssociations() } }
  }

  private async prepareHandoff(row: AgentHistoryRow): Promise<void> {
    const session = this.session
    if (!session || !this.connected || this.resuming || this.state !== 'ready') return
    this.resuming = row.id
    this.error = ''
    this.copyFeedback = ''
    this.handoffResult = undefined
    try {
      const draft = await session.prepareHandoff(row.id, (): boolean => this.alive && this.resuming === row.id)
      if (!this.alive) return
      this.contextMode = 'focused'
      this.handoffDraft = draft
      this.handoffOpen = true
    } catch (error) {
      if (this.alive) this.error = (error as Error).message || '无法准备会话交接。'
    } finally { if (this.alive) { this.resuming = ''; this.refreshAssociations() } }
  }

  private async launchHandoff(agent: string): Promise<void> {
    const session = this.session
    if (!session || !this.connected || this.resuming || !this.handoffOpen) return
    this.handoffOpen = false
    this.resuming = 'handoff'
    this.error = ''
    try {
      const result = await session.handoff(agent, this.contextMode, (): boolean => this.alive && this.resuming === 'handoff')
      if (!this.alive) return
      if (result.warning || result.unsentPrompt) this.handoffResult = result
      else this.onOpen(result.target)
    } catch (error) {
      if (this.alive) this.error = (error as Error).message || '无法启动交接会话。'
    } finally { if (this.alive) { this.resuming = ''; this.refreshAssociations() } }
  }

  private async copyHandoffPrompt(): Promise<void> {
    const prompt = this.handoffResult?.unsentPrompt
    if (!prompt) return
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, prompt))
      if (this.alive) this.copyFeedback = '上下文已复制。可打开 Agent 后粘贴。'
    } catch {
      if (this.alive) this.copyFeedback = '无法复制上下文。'
    }
  }

  @Builder
  scopeButton(value: string, title: string) {
    Button(title, { type: ButtonType.Normal }).height(34).layoutWeight(1).fontSize(13)
      .fontColor(this.scope === value ? this.theme.textPrimary : this.theme.textSecondary)
      .backgroundColor(this.scope === value ? this.theme.bgRaised : Color.Transparent).borderRadius(8)
      .enabled(!this.resuming).onClick(() => {
        if (this.scope !== value) { this.scope = value; this.load(false) }
      })
  }

  @Builder
  sessionRow(row: AgentHistoryRow) {
    Row({ space: 10 }) {
      Text(row.agentLabel).fontSize(11).fontColor(this.theme.textMuted).width(58)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Column({ space: 4 }) {
        Row({ space: 8 }) {
          Text(`${row.forked ? '⑂ ' : ''}${row.title}`).fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.theme.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          if (this.resuming === row.id) LoadingProgress().width(16).height(16)
          else if (row.timeAgo) Text(row.timeAgo).fontSize(11).fontColor(this.theme.textMuted)
        }.width('100%')
        Text(`${row.showWorkspace ? '此工作区 · ' : ''}${row.lastMessage ||
          (row.messageCount === null ? row.agentLabel : `${row.agentLabel} · ${row.messageCount} 条消息`)}`)
          .fontSize(12).fontColor(this.theme.textSecondary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
    }.width('100%').padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .accessibilityText(`${this.pickingHandoff ? '交接' : '恢复'} ${row.title}`)
      .enabled(this.connected && !this.resuming).onClick(() => {
        if (this.pickingHandoff) this.prepareHandoff(row)
        else this.resume(row)
      })
      .gesture(LongPressGesture({ duration: 400 }).onAction(() => {
        if (this.resuming || this.pickingHandoff) return
        showOrcaActionSheet(this.getUIContext(), { title: row.title, message: row.lastMessage,
          sheets: [{ title: '恢复', action: () => { this.resume(row) } },
            { title: '交接给 Agent', action: () => { this.prepareHandoff(row) } }] }, this.theme)
      }))
  }

  @Builder
  selection(title: string, checked: boolean, action: () => void) {
    Button(`${checked ? '✓  ' : ''}${title}`, { type: ButtonType.Normal }).width('100%').height(44)
      .fontColor(this.theme.textPrimary).backgroundColor(this.theme.sheetGroup).onClick(action)
  }

  @Builder
  filterSheet() {
    Column({ space: 8 }) {
      Row() {
        Button('重置').backgroundColor(Color.Transparent).fontColor(this.theme.textSecondary).onClick(() => {
          this.excluded = []; this.sort = 'updated'; this.syncSections()
        })
        Text('筛选和排序').layoutWeight(1).textAlign(TextAlign.Center).fontColor(this.theme.textPrimary)
        Button('完成').backgroundColor(Color.Transparent).fontColor(this.theme.textPrimary).onClick(() => { this.options = false })
      }.width('100%').height(48)
      Scroll() {
        Column({ space: 6 }) {
          Text('Agent').width('100%').fontSize(12).fontColor(this.theme.textSecondary)
          ForEach(this.agents, (agent: DesktopItem) => {
            this.selection(agent.title, !this.excluded.includes(agent.id), () => {
              this.excluded = this.excluded.includes(agent.id) ? this.excluded.filter((id) => id !== agent.id) : [...this.excluded, agent.id]
              this.syncSections()
            })
          }, (agent: DesktopItem) => `${agent.id}:${this.excluded.includes(agent.id)}`)
          Text('排序方式').width('100%').fontSize(12).fontColor(this.theme.textSecondary).padding({ top: 8 })
          this.selection('最近更新', this.sort === 'updated', () => { this.sort = 'updated'; this.syncSections() })
          this.selection('创建时间', this.sort === 'created', () => { this.sort = 'created'; this.syncSections() })
        }.width('100%')
      }.width('100%').layoutWeight(1)
    }.width('100%').height('100%').padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  handoffSheet() {
    Column({ space: 8 }) {
      Row() {
        Column({ space: 3 }) {
          Text('交接给 Agent').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          if (this.handoffDraft?.title) Text(this.handoffDraft.title).fontSize(12).fontColor(this.theme.textSecondary).maxLines(1)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button('关闭').backgroundColor(Color.Transparent).fontColor(this.theme.textSecondary).onClick(() => { this.handoffOpen = false })
      }.width('100%').height(48)
      if (this.handoffDraft?.full) {
        Text('上下文').width('100%').fontSize(12).fontColor(this.theme.textSecondary)
        Row({ space: 6 }) {
          Button('最新状态').layoutWeight(1).fontSize(13).height(34)
            .backgroundColor(this.contextMode === 'focused' ? this.theme.bgRaised : this.theme.sheetGroup)
            .fontColor(this.theme.textPrimary).onClick(() => { this.contextMode = 'focused' })
          Button('完整会话记录').layoutWeight(1).fontSize(13).height(34)
            .backgroundColor(this.contextMode === 'full' ? this.theme.bgRaised : this.theme.sheetGroup)
            .fontColor(this.theme.textPrimary).onClick(() => { this.contextMode = 'full' })
        }.width('100%')
      }
      Text('Agent').width('100%').fontSize(12).fontColor(this.theme.textSecondary)
      if (!this.handoffDraft?.agents.length) Text('此工作区没有可用的 Agent。').fontSize(13).fontColor(this.theme.textMuted)
      Scroll() {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.handoffDraft?.agents ?? [], (agent: DesktopItem) => {
            Button(agent.title, { type: ButtonType.Normal }).width('31%').height(52).margin({ top: 4, right: 5 })
              .fontSize(13).fontColor(this.theme.textPrimary).backgroundColor(this.theme.sheetGroup)
              .enabled(this.connected).onClick(() => this.launchHandoff(agent.id))
          }, (agent: DesktopItem) => agent.id)
        }.width('100%')
      }.width('100%').layoutWeight(1)
    }.width('100%').height('100%').padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  blank(title: string, detail: string = '') {
    Column({ space: 8 }) {
      Text(title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
      if (detail) Text(detail).fontSize(13).fontColor(this.theme.textSecondary).textAlign(TextAlign.Center)
      if (this.state === 'loading') LoadingProgress().width(24).height(24)
      if (this.state === 'error' || this.state === 'offline') Button('重试').attributeModifier(orcaButton()).onClick(() => {
        if (!this.connected) this.onReconnect()
        else this.load(false)
      })
      if (this.state === 'ready' && this.query.trim()) Button('清除搜索').attributeModifier(orcaButton()).onClick(() => { this.query = ''; this.syncSections() })
      else if (this.state === 'ready' && this.excluded.length > 0) Button('显示所有 Agent').attributeModifier(orcaButton()).onClick(() => {
        this.excluded = []; this.syncSections()
      })
    }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).padding(24)
  }

  build() {
    Column() {
      Row() {
        Button('返回').backgroundColor(Color.Transparent).fontColor(this.theme.textSecondary).onClick(() => this.goBack())
        Column({ space: 3 }) {
          Text(this.pickingHandoff ? '交接给 Agent' : 'Agent 历史').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          if (this.name) Text(this.name).fontSize(12).fontColor(this.theme.textSecondary).maxLines(1)
        }.layoutWeight(1)
        Button('刷新').backgroundColor(Color.Transparent).fontColor(this.theme.textSecondary)
          .enabled(this.connected && !this.resuming && !this.refreshing).onClick(() => this.load(true))
      }.width('100%').height(54)
      if (this.state === 'ready' || this.refreshing) {
        Row({ space: 3 }) {
          this.scopeButton('workspace', '工作区')
          this.scopeButton('project', '项目')
          this.scopeButton('all', '全部')
        }.width('100%').padding(4).backgroundColor(this.theme.bgPanel).borderRadius(10)
      }
      if (this.state === 'loading') this.blank('正在加载 Agent 会话…')
      else if (this.state === 'unsupported') this.blank('Agent 历史不可用', '请更新这台电脑上的 Orca。')
      else if (this.state === 'offline') this.blank('连接已断开')
      else if (this.state === 'error') this.blank('无法加载 Agent 会话', this.error)
      else {
        if (this.handoffResult) {
          Column({ space: 5 }) {
            Text(this.copyFeedback || (this.handoffResult.unsentPrompt ? 'Agent 已启动，上下文发送失败。' : this.handoffResult.warning))
              .width('100%').fontSize(12).fontColor(this.theme.statusAmber)
            if (this.handoffResult.unsentPrompt) {
              Text(this.handoffResult.unsentPrompt).maxLines(5).textOverflow({ overflow: TextOverflow.Ellipsis })
                .copyOption(CopyOptions.LocalDevice).width('100%').fontSize(12).fontColor(this.theme.textSecondary)
            }
            Row({ space: 8 }) {
              if (this.handoffResult.unsentPrompt) Button('复制上下文').attributeModifier(orcaButton()).onClick(() => this.copyHandoffPrompt())
              Button('打开 Agent').attributeModifier(orcaButton()).enabled(this.connected).onClick(() => {
                if (this.handoffResult) this.onOpen(this.handoffResult.target)
              })
              Button('关闭').onClick(() => { this.handoffResult = undefined })
            }.width('100%')
          }.width('100%').padding(10).backgroundColor(this.theme.bgPanel)
        } else if (!this.connected || this.error || this.notice) {
          Scroll() {
            Text(this.error || this.notice || '连接已断开').width('100%').padding(8).fontSize(12).fontColor(this.theme.statusAmber)
          }.width('100%').constraintSize({ maxHeight: 160 })
        } else if (this.skipped.length > 0) {
          Row({ space: 8 }) {
            Text(`已跳过 ${this.skipped.length} 份会话记录`).fontSize(12).fontColor(this.theme.textSecondary).layoutWeight(1)
            Button(this.showSkipped ? '隐藏详情' : '显示详情').attributeModifier(orcaButton()).fontSize(12).onClick(() => { this.showSkipped = !this.showSkipped })
          }.width('100%').padding(8)
          if (this.showSkipped) {
            Scroll() {
              Column({ space: 6 }) {
                ForEach(this.skipped, (issue: AgentHistoryScanIssue) => {
                  Column({ space: 3 }) {
                    if (issue.path) Text(issue.path).width('100%').maxLines(2).fontSize(11).fontColor(this.theme.textMuted)
                    Text(issue.message).width('100%').fontSize(12).fontColor(this.theme.textSecondary)
                  }.width('100%')
                }, (issue: AgentHistoryScanIssue, index: number) => `${index}:${issue.path}:${issue.message}`)
              }.width('100%').padding(8)
            }.width('100%').constraintSize({ maxHeight: 160 })
          }
        }
        if (this.sections.length === 0) this.blank(this.query || this.excluded.length > 0 ? '没有匹配的会话' : '暂无 Agent 会话')
        else {
          Refresh({ refreshing: this.refreshing }) {
            List() {
              Repeat<AgentHistorySection>(this.sections).each((section: RepeatItem<AgentHistorySection>) => {
                ListItemGroup({ header: this.groupHeading(section.item.label) }) {
                  Repeat<AgentHistoryRow>(section.item.rows).each((row: RepeatItem<AgentHistoryRow>) => {
                    ListItem() { this.sessionRow(row.item) }
                  }).key((row: AgentHistoryRow) => row.id)
                }.divider({ strokeWidth: 0.5, color: this.theme.borderSubtle, startMargin: 12 })
              }).key((section: AgentHistorySection) => section.key)
            }.width('100%').height('100%')
          }.layoutWeight(1).onRefreshing(() => { if (!this.resuming) this.load(true) })
        }
        Row({ space: 8 }) {
          Button('筛选', { type: ButtonType.Normal }).height(42).borderRadius(15).backgroundColor(this.theme.bgRaised)
            .fontColor(this.excluded.length || this.sort !== 'updated' ? this.theme.accentBlue : this.theme.textPrimary)
            .onClick(() => { this.options = true })
          Search({ value: this.query, placeholder: '搜索 Agent 会话' }).height(42).layoutWeight(1)
            .backgroundColor(this.theme.bgRaised).fontColor(this.theme.textPrimary)
            .onChange((value: string) => { this.query = value; this.syncSections() })
        }.width('100%').padding({ top: 8, bottom: 8 })
          .bindSheet($$this.options, this.filterSheet(), { height: SheetSize.MEDIUM, backgroundColor: this.theme.sheetSurface, showClose: false })
      }
    }.width('100%').layoutWeight(1).padding({ left: 16, right: 16 })
      .bindSheet($$this.handoffOpen, this.handoffSheet(), { height: SheetSize.MEDIUM, backgroundColor: this.theme.sheetSurface, showClose: false })
  }

  @Builder
  groupHeading(label: string) {
    Text(label).width('100%').fontSize(12).fontColor(this.theme.textMuted).padding({ left: 12, top: 12, bottom: 6 })
  }
}
