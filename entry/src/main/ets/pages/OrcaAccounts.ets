import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { LengthMetrics } from '@kit.ArkUI'
import { AccountCard, AccountSection, AccountsSession, AccountsView, DesktopConnection, HomeUsageMeter } from '../orca/mobile'
import { OrcaTheme, ORCA_DARK_THEME, orcaIconTint } from '../theme/OrcaTheme'
import { OrcaButtonStyle } from '../theme/OrcaButtonStyle'
import { OrcaUsageMeter } from './OrcaUsageMeter'

@Component
export struct OrcaAccounts {
  desktop?: DesktopConnection = undefined
  @Prop hostName: string = ''
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop display: string = 'used'
  @Prop @Watch('foregroundChanged') foreground: boolean = true
  onExit: () => void = () => {}
  @State private view?: AccountsView = undefined
  @State private busy: string = ''
  @State private notice: string = ''
  @State private now: number = Date.now()
  private session?: AccountsSession
  private timer: number = -1
  private cycle: number = 0

  aboutToAppear(): void { this.foregroundChanged() }
  aboutToDisappear(): void { this.stop() }

  private stop(): void {
    this.cycle += 1
    this.session?.dispose()
    this.session = undefined
    clearInterval(this.timer)
  }

  private foregroundChanged(): void {
    if (!this.foreground) { this.stop(); return }
    if (this.session) return
    this.now = Date.now()
    this.timer = setInterval(() => { this.now = Date.now() }, 60000)
    this.session = this.desktop?.accounts((view: AccountsView) => { this.view = view })
  }

  private async select(provider: string, card: AccountCard): Promise<void> {
    const session = this.session
    if (!session || this.busy || this.view?.state !== 'ready' || !card.selectable) return
    this.notice = ''
    this.busy = `${provider}:${card.id}`
    const cycle = this.cycle
    try { await session.select(provider, card.id) }
    catch (error) { if (cycle === this.cycle) this.notice = (error as Error).message }
    finally { this.busy = '' }
  }

  private reset(): void {
    const session = this.session
    const view = this.view
    if (!session || !view?.resetCount || this.busy) return
    try { session.prepareReset() }
    catch (error) { this.notice = (error as Error).message; return }
    showOrcaAlertDialog(this.getUIContext(), { title: '使用一次 Codex 额度重置？',
      message: `将为「${view.resetLabel}」消耗一次重置机会，并立即重置符合条件的额度。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '重置', action: () => { this.consume(session) } } })
  }

  private async consume(session: AccountsSession): Promise<void> {
    if (session !== this.session || this.busy) return
    this.busy = 'reset'
    this.notice = ''
    const cycle = this.cycle
    try {
      const result = await session.consumeReset()
      if (cycle === this.cycle) this.notice = result
    } catch (error) { if (cycle === this.cycle) this.notice = (error as Error).message }
    finally { this.busy = '' }
  }

  @Builder
  private card(provider: string, card: AccountCard) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(card.title).fontSize(16).fontColor(this.theme.textPrimary).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (card.subtitle) Text(card.subtitle).fontSize(13).fontColor(this.theme.textSecondary).maxLines(2)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.busy === `${provider}:${card.id}`) {
          LoadingProgress().width(18).height(18).color(this.theme.textSecondary)
        } else if (card.active) {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(18).fontColor([this.theme.accentBlue]).accessibilityText('使用中')
        }
      }.width('100%')
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(10), cross: LengthMetrics.vp(6) } }) {
        ForEach(card.meters, (meter: HomeUsageMeter) => {
          Row() { OrcaUsageMeter({ meter, display: this.display, now: this.now, theme: this.theme }) }
            .width(meter.wide ? '100%' : '48%')
        }, (meter: HomeUsageMeter, index: number) => JSON.stringify([index, meter]))
      }.width('100%')
      if (card.note) Text(card.note).fontSize(12).fontColor(this.theme.textMuted).maxLines(3)
    }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 }).alignItems(HorizontalAlign.Start)
      .onClick(() => this.select(provider, card))
  }

  @Builder
  private section(section: AccountSection) {
    Column() {
      Row({ space: 6 }) {
        if (section.provider === 'claude') Image($r('app.media.ic_agent_claude')).width(14).height(14)
        if (section.provider === 'codex') Image($r('app.media.ic_agent_codex')).width(14).height(14)
          .colorFilter(orcaIconTint(this.theme.textSecondary))
        Text(section.title).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary)
        if (section.provider === 'codex' && this.view?.target) Text(`WSL · ${this.view?.target}`)
          .fontSize(12).fontColor(this.theme.textMuted).maxLines(1)
      }.width('100%').padding({ left: 12, right: 12, bottom: 8 })
      Column() {
        ForEach(section.cards, (card: AccountCard, index: number) => {
          if (index > 0) Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
          this.card(section.provider, card)
        }, (card: AccountCard, index: number) => JSON.stringify([index, card]))
        if (section.provider === 'codex' && this.view?.resetCount) {
          Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
          Row({ space: 8 }) {
            Column({ space: 3 }) {
              Text(`可重置 ${this.view?.resetCount} 次`).fontSize(15).fontColor(this.theme.textPrimary)
              Text(this.view?.resetLabel ?? '').fontSize(12).fontColor(this.theme.textSecondary).maxLines(2)
              if (this.view?.resetExpiry) Text(`下次到期 ${new Date(this.view.resetExpiry).toLocaleString()}`)
                .fontSize(12).fontColor(this.theme.textMuted)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Button(this.busy === 'reset' ? '重置中' : '重置额度', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 36, 13))
              .enabled(!this.busy).onClick(() => this.reset())
          }.width('100%').padding(12)
        }
      }.width('100%').borderRadius(16).clip(true).backgroundColor(this.theme.bgPanel)
    }.width('100%')
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_chevron_left')).width(20).height(20).colorFilter(orcaIconTint(this.theme.textPrimary))
        }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('返回').onClick(this.onExit)
        Column({ space: 1 }) {
          Text('账户').fontSize(19).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          Text(this.hostName).fontSize(12).fontColor(this.theme.textSecondary).maxLines(1)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button({ type: ButtonType.Normal }) {
          if (this.view?.refreshing) LoadingProgress().width(20).height(20).color(this.theme.textSecondary)
          else SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(20).fontColor([this.theme.textSecondary])
        }.width(44).height(44).padding(0).backgroundColor(Color.Transparent).accessibilityText('刷新账户')
          .enabled(!this.busy && !this.view?.refreshing && this.view?.state !== 'offline').onClick(() => this.session?.refresh())
      }.height(52).width('100%').padding({ left: 16, right: 8 })
      Scroll() {
        Column({ space: 16 }) {
          if (this.notice) Text(this.notice).fontSize(14).fontColor(this.theme.textSecondary).width('100%')
          if (!this.view || this.view.state === 'loading') {
            LoadingProgress().width(24).height(24).color(this.theme.textSecondary).margin({ top: 36 })
          } else if (this.view.state === 'ready') {
            ForEach(this.view.sections, (section: AccountSection) => { this.section(section) },
              (section: AccountSection) => JSON.stringify(section))
          } else {
            Text(this.view.state === 'offline' ? '连接电脑后可查看账户。' : '无法读取账户，请刷新重试。')
              .fontSize(15).fontColor(this.theme.textSecondary).margin({ top: 36 })
          }
        }.width('100%').constraintSize({ maxWidth: 700 }).padding({ left: 16, right: 16, top: 6, bottom: 24 })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').layoutWeight(1)
  }
}
