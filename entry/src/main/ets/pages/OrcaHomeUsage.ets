import { OrcaUsageMeter } from './OrcaUsageMeter'
import { HomeUsageCard, HomeUsageMeter, HomeUsageSection, HomeUsageStats, HomeUsageView, PairedHost } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint } from '../theme/OrcaTheme'

@Component
export struct OrcaHomeUsage {
  @StorageProp('orcaTitleRightInset') private titleRightInset: number = 0
  @StorageProp('orcaTitleBarHeight') private titleBarHeight: number = 0
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop host?: PairedHost = undefined
  @Prop canPick: boolean = false
  @Prop views: HomeUsageView[] = []
  @Prop display: string = 'used'
  onPick: () => void = () => {}
  onRefresh: (id: string) => void = () => {}
  onAccounts: (id: string) => void = () => {}
  @State private now: number = Date.now()
  private timer: number = -1

  aboutToAppear(): void { this.timer = setInterval(() => { this.now = Date.now() }, 60000) }
  aboutToDisappear(): void { clearInterval(this.timer) }

  private view(): HomeUsageView | undefined { return this.views.find((view) => view.id === this.host?.id) }

  private totals(): HomeUsageStats | null {
    const rows = this.views.flatMap((view) => view.stats ? [view.stats] : [])
    if (!rows.length) return null
    return rows.reduce((total, row) => ({
      totalAgentsSpawned: total.totalAgentsSpawned + row.totalAgentsSpawned,
      totalAgentTimeMs: total.totalAgentTimeMs + row.totalAgentTimeMs,
      totalPRsCreated: total.totalPRsCreated + row.totalPRsCreated
    }))
  }

  private duration(ms: number): string {
    const minutes = Math.max(0, Math.floor(ms / 60000))
    if (minutes >= 1440) return `${Math.floor(minutes / 1440)}天`
    if (minutes >= 60) return `${Math.floor(minutes / 60)}小时`
    return `${minutes}分钟`
  }

  private updated(at: number): string {
    if (!at) return ''
    const age = this.now - at
    return age < 60000 ? '刚刚更新' : `${this.duration(age)}前更新`
  }

  @Builder
  private heading(title: string, aside: string = '') {
    Row() {
      Text(title).layoutWeight(1).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary)
      if (aside) Text(aside).fontSize(12).fontColor(this.theme.textMuted)
    }.width('100%').padding({ left: 12, right: 12, bottom: 8 })
  }

  @Builder
  private cell(value: string, label: string) {
    Column({ space: 2 }) {
      Text(value).fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).maxLines(1)
      Text(label).fontSize(13).fontColor(this.theme.textSecondary).textAlign(TextAlign.Center).maxLines(2)
    }.layoutWeight(1).padding({ top: 13, bottom: 12, left: 8, right: 8 }).accessibilityGroup(true)
  }

  @Builder
  private stats(stats: HomeUsageStats) {
    Column() {
      this.heading('你的统计')
      Row() {
        this.cell(stats.totalAgentsSpawned.toLocaleString(), '启动的智能体')
        Divider().vertical(true).height(52).strokeWidth(0.5).color(this.theme.borderSubtle)
        this.cell(this.duration(stats.totalAgentTimeMs), '智能体耗时')
        Divider().vertical(true).height(52).strokeWidth(0.5).color(this.theme.borderSubtle)
        this.cell(stats.totalPRsCreated.toLocaleString(), '创建的 PR')
      }.width('100%').backgroundColor(this.theme.bgPanel).borderRadius(16)
    }.width('100%')
  }

  @Builder
  private card(card: HomeUsageCard, provider: string) {
    Column() {
      Row({ space: 10 }) {
        Row() {
          if (provider === 'claude') {
            Image($r('app.media.ic_agent_claude')).width(16).height(16)
          } else {
            Image($r('app.media.ic_agent_codex')).width(16).height(16).colorFilter(orcaIconTint(this.theme.textPrimary))
          }
        }.width(28).height(28).borderRadius(8).backgroundColor(this.theme.bgRaised).justifyContent(FlexAlign.Center)
        Column({ space: 1 }) {
          Text(card.title).fontSize(16).fontColor(this.theme.textPrimary).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (card.subtitle) Text(card.subtitle).fontSize(13).fontColor(this.theme.textSecondary).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (card.active) Text('使用中').fontSize(12).fontColor(this.theme.accentBlue)
          .backgroundColor(this.theme.bgRaised).borderRadius(20).padding({ left: 8, right: 8, top: 2, bottom: 2 })
      }.width('100%').margin({ bottom: 4 })
      ForEach(card.meters, (meter: HomeUsageMeter) => {
        OrcaUsageMeter({ meter, display: this.display, now: this.now, theme: this.theme }).margin({ top: 6 })
      }, (meter: HomeUsageMeter) => meter.label)
    }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .stateStyles({ pressed: { .backgroundColor(this.theme.bgRaised) }, normal: { .backgroundColor(this.theme.bgPanel) } })
      .accessibilityDescription('打开此电脑的账户')
      .onClick(() => { if (this.host) this.onAccounts(this.host.id) })
  }

  @Builder
  private section(section: HomeUsageSection) {
    Column() {
      this.heading(section.provider === 'claude' ? 'Claude Code' : 'Codex', this.updated(section.updatedAt))
      Column() {
        ForEach(section.cards, (card: HomeUsageCard, index: number) => {
          if (index > 0) Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
          this.card(card, section.provider)
        }, (card: HomeUsageCard, index: number) => JSON.stringify([index, card]))
      }.width('100%').backgroundColor(this.theme.bgPanel).borderRadius(16).clip(true)
    }.width('100%')
  }

  @Builder
  private empty(title: string, detail: string) {
    Column({ space: 8 }) {
      Image($r('app.media.ic_tab_usage')).width(28).height(28).colorFilter(orcaIconTint(this.theme.textMuted))
      Text(title).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
      Text(detail).fontSize(15).lineHeight(20).fontColor(this.theme.textSecondary).textAlign(TextAlign.Center)
    }.width('100%').padding({ left: 24, right: 24, top: 28, bottom: 28 }).margin({ top: 24 })
  }

  @Builder
  private body(view?: HomeUsageView) {
    if (!this.host) {
      this.empty('暂无使用情况', '配对一台电脑以查看智能体账户用量。')
    } else if (!view || view.state === 'offline') {
      this.empty('暂无使用情况', `连接 ${this.host.name} 以查看智能体账户用量。`)
    } else if (view.state === 'loading') {
      Column() { LoadingProgress().width(24).height(24).color(this.theme.textSecondary) }
        .width('100%').padding({ top: 52, bottom: 52 }).accessibilityText('正在读取账户用量')
    } else if (view.state === 'invalid' || view.state === 'error') {
      this.empty('无法读取账户用量', view.state === 'invalid' ? '电脑返回的账户数据无效。' : '请点右上角刷新重试。')
    } else if (view.sections.length === 0) {
      this.empty('暂无使用情况', '在电脑 Orca 的设置 → 账户中添加账户。')
    } else {
      ForEach(view.sections, (section: HomeUsageSection) => {
        this.section(section)
      }, (section: HomeUsageSection) => JSON.stringify(section))
    }
  }

  build() {
    Column() {
      Row() {
        Text('使用情况').fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (this.host) {
          Button({ type: ButtonType.Normal }) {
            if (this.view()?.refreshing) {
              LoadingProgress().width(21).height(21).color(this.theme.textSecondary)
            } else {
              SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(21).fontColor([this.theme.textSecondary])
            }
          }.width(44).height(44).borderRadius(8).backgroundColor(Color.Transparent).padding(0)
            .accessibilityText('刷新用量').enabled(this.view() !== undefined && this.view()?.state !== 'offline' && !this.view()?.refreshing)
            .onClick(() => { if (this.host) this.onRefresh(this.host.id) })
        }
      }.width('100%').height(Math.max(44, this.titleBarHeight)).padding({ left: 20, right: 8 + this.titleRightInset })
      Scroll() {
        Column({ space: 14 }) {
          if (this.host) {
            Row({ space: 6 }) {
              Row().width(7).height(7).borderRadius(4).backgroundColor(this.view() && this.view()?.state !== 'offline' ?
                this.theme.statusGreen : this.theme.textMuted)
              Text(this.host.name).fontSize(14).fontColor(this.theme.textSecondary).maxLines(1)
              if (this.canPick) SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(14).fontColor([this.theme.textSecondary])
            }.height(32).padding({ left: 12, right: 10 }).margin({ left: 2, top: 4 })
              .backgroundColor(this.theme.bgPanel).borderRadius(20)
              .accessibilityText(this.canPick ? `${this.host.name}，选择电脑` : this.host.name)
              .onClick(() => { if (this.canPick) this.onPick() })
          }
          if (this.totals()) this.stats(this.totals()!)
          if (this.view()?.refreshFailed) {
            Text('刷新用量失败，正在显示上次读取的数据。').fontSize(13).fontColor(this.theme.textSecondary)
          }
          this.body(this.view())
        }.width('100%').constraintSize({ maxWidth: 700 }).alignItems(HorizontalAlign.Start)
          .padding({ left: 16, right: 16, bottom: 24 })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').layoutWeight(1)
  }
}
