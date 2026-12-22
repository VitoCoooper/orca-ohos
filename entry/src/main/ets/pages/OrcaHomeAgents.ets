import { pasteboard } from '@kit.BasicServicesKit'
import { HomeAgentList, HomeAgentOptions, HomeAgentRow, HomeAgentSection, HomeAgentView, HomeHostOverview,
  PairedHost, loadAgentListView, saveAgentListView } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'
import { OrcaButtonStyle } from '../theme/OrcaButtonStyle'

interface AgentGrouping { value: string; label: string }

@Component
export struct OrcaHomeAgents {
  @StorageProp('orcaTitleRightInset') private titleRightInset: number = 0
  @StorageProp('orcaTitleBarHeight') private titleBarHeight: number = 0
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('update') hosts: PairedHost[] = []
  @Prop @Watch('update') feed: HomeHostOverview[] = []
  @Prop @Watch('update') foreground: boolean = true
  read: (options: HomeAgentOptions) => HomeAgentList = () => ({ anyLive: false, sections: [] })
  refresh: () => Promise<void> = async () => {}
  activity: (rows: HomeAgentRow[], action: string) => Promise<void> = async () => {}
  onOpen: (row: HomeAgentRow, pane: boolean) => void = () => {}
  onNew: () => void = () => {}
  @State private data: HomeAgentList = { anyLive: false, sections: [] }
  @State private view: HomeAgentView = { groupBy: 'status', showWorkers: true, unreadOnly: false }
  @State private query: string = ''
  @State private filterHost: string = ''
  @State private showFilters: boolean = false
  @State private idleOpen: boolean = false
  @State private refreshing: boolean = false
  @State private writing: boolean = false
  @State private notice: string = ''
  private alive: boolean = false
  private writeView: Promise<void> = Promise.resolve()
  private changedView: boolean = false
  private groups: AgentGrouping[] = [
    { value: 'status', label: '状态' }, { value: 'workspace', label: '工作区' },
    { value: 'project', label: '项目' }, { value: 'agent', label: '智能体' }, { value: 'desktop', label: '电脑' }
  ]

  aboutToAppear(): void {
    this.alive = true
    this.update()
    loadAgentListView().then((view) => {
      if (!this.alive || this.changedView) return
      this.view = view
      this.update()
    }).catch(() => {})
  }

  aboutToDisappear(): void { this.alive = false }

  private update(): void {
    if (!this.foreground) return
    const hostFilter = this.hosts.some((host) => host.id === this.filterHost) ? this.filterHost : ''
    this.data = this.read({ view: this.view, hostFilter, query: this.query })
  }

  private setView(groupBy: string, showWorkers: boolean, unreadOnly: boolean): void {
    const view: HomeAgentView = { groupBy, showWorkers, unreadOnly }
    this.changedView = true
    this.view = view
    this.update()
    this.writeView = this.writeView.then(() => saveAgentListView(view)).catch(() => {
      if (this.alive) this.notice = '无法保存智能体列表设置。'
    })
  }

  private async pull(): Promise<void> {
    try { await this.refresh(); if (this.alive) this.update() }
    finally { if (this.alive) this.refreshing = false }
  }

  private async change(rows: HomeAgentRow[], action: string): Promise<void> {
    const eligible = rows.filter((row) => action === 'clear' ? row.clearable : row.unread !== undefined)
    if (!eligible.length || this.writing) return
    this.writing = true
    this.notice = ''
    try { await this.activity(eligible, action) }
    catch (error) { if (this.alive) this.notice = (error as Error).message }
    finally {
      if (this.alive) { this.writing = false; this.update() }
    }
  }

  private async open(row: HomeAgentRow, pane: boolean): Promise<void> {
    if (row.offline || this.writing) return
    if (pane && row.unread) {
      this.writing = true
      await this.activity([row], 'read').catch(() => {})
      this.writing = false
    }
    if (this.alive && this.foreground) this.onOpen(row, pane)
  }

  private async copyTitle(title: string): Promise<void> {
    try { await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, title)) }
    catch { if (this.alive) this.notice = '无法复制标题。' }
  }

  private actions(row: HomeAgentRow): void {
    const actions: SheetInfo[] = []
    if (!row.offline) {
      actions.push({ title: '打开', action: () => this.open(row, true) })
      actions.push({ title: '前往工作区', action: () => this.open(row, false) })
    }
    if (row.unread !== undefined) actions.push({ title: row.unread ? '标为已读' : '标为未读',
      action: () => { this.change([row], row.unread ? 'read' : 'unread') } })
    actions.push({ title: '复制标题', action: () => { this.copyTitle(row.title) } })
    if (row.clearable) actions.push({ title: '清理已完成', action: () => { this.change([row], 'clear') } })
    showOrcaActionSheet(this.getUIContext(), { title: row.title, message: row.offline ? '这台电脑已离线。' : '', sheets: actions }, this.theme)
  }

  private more(): void {
    const rows = this.data.sections.flatMap((section) => [...section.rows, ...section.idle])
    const actions: SheetInfo[] = []
    if (rows.some((row) => row.unread)) actions.push({ title: '全部标为已读', action: () => {
      this.change(rows.filter((row) => row.unread === true), 'read')
    } })
    if (rows.some((row) => row.clearable)) actions.push({ title: '清理已完成', action: () => { this.change(rows, 'clear') } })
    if (actions.length) showOrcaActionSheet(this.getUIContext(), { title: '智能体', message: '', sheets: actions }, this.theme)
  }

  private heading(section: HomeAgentSection): string {
    switch (section.kind) {
      case 'needs-you': return '需要你处理'
      case 'working': return '运行中'
      case 'done': return '已完成'
      case 'idle': return '空闲'
      default: return section.offline ? `${section.title} · 离线` : section.title
    }
  }

  private dot(row: HomeAgentRow): string {
    if (row.stale) return this.theme.textMuted
    if (row.status === 'failed') return this.theme.statusRed
    if (row.needsYou) return this.theme.statusAmber
    if (row.status === 'working') return this.theme.accentBlue
    return row.status === 'done' ? this.theme.statusGreen : this.theme.textMuted
  }

  private footer(row: HomeAgentRow): string {
    const name = this.view.groupBy === 'workspace' ? row.agentType : row.agent
    const host = this.hosts.length > 1 && !this.filterHost && this.view.groupBy !== 'desktop' ?
      this.hosts.find((value) => value.id === row.hostId)?.name : ''
    return [name, host].filter((item) => !!item).join(' · ')
  }

  @Builder
  private row(row: HomeAgentRow) {
    Row({ space: 9 }) {
      Row().width(7).height(7).borderRadius(4).backgroundColor(this.dot(row))
      Column({ space: 3 }) {
        Row({ space: 5 }) {
          Text(`${row.forked ? '⑂ ' : ''}${row.title}`).fontSize(16).fontWeight(row.unread ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.theme.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (row.unread) Row().width(5).height(5).borderRadius(3).backgroundColor(this.theme.accentBlue)
        }.width('100%')
        if (row.preview) Text(row.preview).fontSize(13).fontColor(this.theme.textSecondary).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.footer(row)) Text(this.footer(row)).fontSize(12).fontColor(this.theme.textMuted).maxLines(1)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (row.age) Text(row.age).fontSize(12).fontColor(this.theme.textMuted).maxLines(1)
    }.width('100%').padding({ left: 16 + Math.min(row.depth, 5) * 14, right: 16, top: 12, bottom: 12 })
      .onClick(() => this.open(row, true)).gesture(LongPressGesture().onAction(() => this.actions(row)))
  }

  @Builder
  private rows(rows: HomeAgentRow[]) {
    ForEach(rows, (row: HomeAgentRow, index: number) => {
      if (index > 0) Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 32 })
      this.row(row)
    }, (row: HomeAgentRow, index: number) => JSON.stringify([index, row]))
  }

  @Builder
  private section(section: HomeAgentSection) {
    Column() {
      Row() {
        Text(this.heading(section)).fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(this.theme.textSecondary).layoutWeight(1)
        if (section.kind === 'done' && section.rows.some((row) => row.clearable)) {
          Text('清理').fontSize(13).fontColor(this.theme.accentBlue).padding(4)
            .onClick(() => this.change(section.rows, 'clear'))
        }
      }.width('100%').padding({ left: 12, right: 12, bottom: 8 })
      Column() {
        this.rows(section.rows)
        if (section.idle.length) {
          if (section.rows.length) Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
          Row({ space: 8 }) {
            Text(`空闲 · ${section.idle.length}`).fontSize(14).fontColor(this.theme.textSecondary).layoutWeight(1)
            SymbolGlyph(this.idleOpen ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
              .fontSize(14).fontColor([this.theme.textSecondary])
          }.width('100%').padding({ left: 16, right: 16, top: 11, bottom: 11 }).onClick(() => { this.idleOpen = !this.idleOpen })
          if (this.idleOpen) this.rows(section.idle)
        }
      }.width('100%').borderRadius(16).backgroundColor(this.theme.bgPanel).clip(true)
    }.width('100%')
  }

  @Builder
  private empty() {
    Column({ space: 8 }) {
      Image($r('app.media.ic_tab_agents')).width(28).height(28).colorFilter(orcaIconTint(this.theme.textMuted))
      Text(this.query.trim() ? `没有智能体匹配「${this.query.trim()}」` :
        this.hosts.length && !this.data.anyLive ? '未连接电脑' : '暂无运行的智能体')
        .fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).textAlign(TextAlign.Center)
      if (!this.query.trim()) {
        Text(!this.hosts.length ? '配对一台电脑以查看其智能体。' : this.data.anyLive ?
          '在工作区启动智能体后，就会显示在这里。' : '连接电脑后即可查看智能体。')
          .fontSize(15).fontColor(this.theme.textSecondary).textAlign(TextAlign.Center)
      }
    }.width('100%').padding(28).margin({ top: 30 })
  }

  private filterCount(): number {
    return Number(!!this.filterHost) + Number(this.view.groupBy !== 'status') +
      Number(this.view.unreadOnly) + Number(!this.view.showWorkers)
  }

  @Builder
  private filterChoice(label: string, selected: boolean, action: () => void) {
    Row() {
      Text(label).fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
      if (selected) SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.theme.accentBlue])
    }.width('100%').height(48).padding({ left: 16, right: 16 }).accessibilitySelected(selected).onClick(action)
  }

  @Builder
  private filters() {
    Column() {
      Row() {
        Button('重置', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.theme.textSecondary, Color.Transparent, 40, 15))
          .enabled(this.filterCount() > 0).opacity(this.filterCount() > 0 ? 1 : 0.45)
          .onClick(() => { this.filterHost = ''; this.setView('status', true, false) })
        Text('筛选').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          .layoutWeight(1).textAlign(TextAlign.Center)
        Button('完成', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, Color.Transparent, 40, 15))
          .onClick(() => { this.showFilters = false })
      }.width('100%').height(52).padding({ left: 8, right: 8 })
      Scroll() {
        Column({ space: 8 }) {
          if (this.hosts.length > 1) {
            Text('电脑').fontSize(13).fontColor(this.theme.textSecondary).padding({ left: 12 })
            Column() {
              Row() {
                Text('所有电脑').fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
                if (!this.filterHost) SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.theme.accentBlue])
              }.width('100%').height(48).padding({ left: 16, right: 16 }).accessibilitySelected(!this.filterHost)
                .onClick(() => { this.filterHost = ''; this.update() })
              ForEach(this.hosts, (host: PairedHost) => {
                Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
                this.filterChoice(host.name, host.id === this.filterHost, () => { this.filterHost = host.id; this.update() })
              }, (host: PairedHost) => `${host.id}:${host.id === this.filterHost}`)
            }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(14).clip(true)
          }
          Text('分组方式').fontSize(13).fontColor(this.theme.textSecondary).padding({ left: 12 })
          Column() {
            ForEach(this.groups.filter((group) => group.value !== 'desktop' || this.hosts.length > 1 ||
              this.view.groupBy === group.value), (group: AgentGrouping, index: number) => {
              if (index > 0) Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
              this.filterChoice(group.label, group.value === this.view.groupBy,
                () => this.setView(group.value, this.view.showWorkers, this.view.unreadOnly))
            }, (group: AgentGrouping) => `${group.value}:${group.value === this.view.groupBy}`)
          }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(14).clip(true)
          Text('显示').fontSize(13).fontColor(this.theme.textSecondary).padding({ left: 12, top: 8 })
          Column() {
            Row() {
              Text('仅显示未读').fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.view.unreadOnly }).selectedColor(this.theme.accentBlue)
                .onChange((on: boolean) => this.setView(this.view.groupBy, this.view.showWorkers, on))
            }.width('100%').height(48).padding({ left: 16, right: 16 })
            Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
            Row() {
              Text('显示子智能体').fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.view.showWorkers }).selectedColor(this.theme.accentBlue)
                .onChange((on: boolean) => this.setView(this.view.groupBy, on, this.view.unreadOnly))
            }.width('100%').height(48).padding({ left: 16, right: 16 })
          }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(14).clip(true)
        }.width('100%').padding({ left: 16, right: 16, bottom: 20 }).alignItems(HorizontalAlign.Start)
      }.width('100%').constraintSize({ maxHeight: 480 }).scrollBar(BarState.Off)
    }.width('100%')
  }

  build() {
    Column() {
      Row() {
        Text('智能体').fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.theme.textPrimary).layoutWeight(1)
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.ic_more')).width(21).height(21).colorFilter(orcaIconTint(this.theme.textSecondary))
        }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('更多')
          .onClick(() => this.more())
      }.width('100%').height(Math.max(44, this.titleBarHeight)).padding({ left: 20, right: 8 + this.titleRightInset })
      Refresh({ refreshing: $$this.refreshing }) {
        Scroll() {
          Column({ space: 16 }) {
            if (this.notice) Text(this.notice).fontSize(13).fontColor(this.theme.statusRed).width('100%')
            if (!this.data.sections.length) this.empty()
            else ForEach(this.data.sections, (section: HomeAgentSection) => {
              this.section(section)
            }, (section: HomeAgentSection) => JSON.stringify(section))
          }.width('100%').constraintSize({ maxWidth: 700 }).padding({ left: 16, right: 16, bottom: 24 })
        }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
      }.width('100%').layoutWeight(1).onRefreshing(() => this.pull())
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          Stack({ alignContent: Alignment.TopEnd }) {
            SymbolGlyph($r('sys.symbol.adjustment')).fontSize(20).fontColor([this.theme.textPrimary])
            if (this.filterCount() > 0) Row().width(7).height(7).borderRadius(4).backgroundColor(this.theme.accentBlue)
          }
        }.width(44).height(44).backgroundColor(this.theme.bgRaised).accessibilityText('筛选')
          .onClick(() => { this.showFilters = true })
          .bindSheet($$this.showFilters, this.filters(), { height: SheetSize.FIT_CONTENT, backgroundColor: this.theme.sheetSurface, showClose: false })
        Search({ value: this.query, placeholder: '搜索智能体' }).height(40).layoutWeight(1)
          .fontColor(this.theme.textPrimary).placeholderColor(this.theme.textMuted).backgroundColor(this.theme.bgPanel)
          .onChange((value: string) => { this.query = value; this.update() })
        if (this.feed.some((view) => view.connected)) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_plus')).width(21).height(21).colorFilter(orcaIconTint(this.theme.onAccent))
          }.width(40).height(40).backgroundColor(this.theme.accentBlue).accessibilityText('新建工作区').onClick(this.onNew)
        }
      }.width('100%').padding({ left: 16, right: 16, top: 6, bottom: 6 })
    }.width('100%').layoutWeight(1)
  }
}
