import { orcaButton } from '../theme/OrcaButtonStyle'
import { ChatChoice, ChatGoogleSetup, ChatGoogleStep, ChatSession } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'

@Component
export struct OrcaGoogleSetupChoice {
  @Prop chat?: ChatSession = undefined
  @Prop itemId: string = ''
  @Prop kind: string = ''
  @Prop fallback: string = ''
  @Prop @Watch('foregroundChanged') foreground: boolean = true
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @State private card?: ChatGoogleSetup = undefined
  @State private picked: string[] = []
  @State private editing: boolean = false
  @State private expanded: boolean = false
  @State private busy: boolean = false
  @State private error: string = ''
  private mounted: boolean = false
  private timer: number = -1

  aboutToAppear(): void { this.mounted = true; this.foregroundChanged() }
  aboutToDisappear(): void { this.mounted = false; clearTimeout(this.timer) }

  private foregroundChanged(): void {
    clearTimeout(this.timer)
    if (this.mounted && this.foreground) this.read()
  }

  private refreshLater(): void {
    clearTimeout(this.timer)
    if (this.mounted && this.foreground && (!this.card || this.card.open)) {
      this.timer = setTimeout(() => this.read(), 5000)
    }
  }

  private apply(card: ChatGoogleSetup): void {
    if (this.card?.revision !== card.revision) {
      this.picked = card.picked
      this.editing = false
    }
    this.card = card
    this.error = ''
  }

  private async read(): Promise<void> {
    if (!this.chat || this.busy || !this.foreground) return
    this.busy = true
    try {
      const card = await this.chat.googleSetup(this.itemId)
      if (this.mounted) this.apply(card)
    } catch (error) {
      if (this.mounted) this.error = (error as Error).message
    } finally { this.busy = false; this.refreshLater() }
  }

  private async answer(values: string[]): Promise<void> {
    if (!this.chat || !this.card || this.busy || !this.foreground) return
    this.busy = true
    this.error = ''
    try {
      const card = await this.chat.answerGoogleSetup(this.itemId, this.card.revision, values)
      if (this.mounted) this.apply(card)
    } catch (error) {
      if (this.mounted) this.error = (error as Error).message
    } finally { this.busy = false; this.refreshLater() }
  }

  private choose(choice: ChatChoice): void {
    if (this.kind !== 'services') { this.answer([choice.id]); return }
    this.picked = this.picked.includes(choice.id)
      ? this.picked.filter((id: string) => id !== choice.id) : [...this.picked, choice.id]
  }

  @Builder
  private progress(card: ChatGoogleSetup) {
    if (card.receipt) Text(card.receipt).fontSize(13).fontColor(this.theme.textSecondary)
    if (!this.expanded && (card.before ?? 0) > 0) {
      Button(`已完成 ${card.before} 步`).attributeModifier(orcaButton()).onClick(() => { this.expanded = true })
    }
    ForEach(this.expanded ? (card.steps ?? []) : (card.steps ?? []).slice(card.before ?? 0,
      (card.steps?.length ?? 0) - (card.after ?? 0)), (step: ChatGoogleStep) => {
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          Text(step.label).fontSize(14).fontColor(this.theme.textPrimary)
          if (step.detail) Text(step.detail).fontSize(12).fontColor(this.theme.textSecondary)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Text(step.status).fontSize(12).fontColor(this.theme.textSecondary)
      }.width('100%')
    }, (step: ChatGoogleStep) => `${step.id}:${step.status}:${step.detail}`)
    if (!this.expanded && (card.after ?? 0) > 0) {
      Button(`还有 ${card.after} 步`).attributeModifier(orcaButton()).onClick(() => { this.expanded = true })
    }
  }

  build() {
    Column({ space: 8 }) {
      Text('连接 Google').fontSize(12).fontColor(this.theme.textSecondary)
      if (this.card) {
        Text(this.card.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
        if (this.kind === 'progress') this.progress(this.card)
        if (this.card.note) Text(this.card.note).fontSize(13).fontColor(this.theme.textSecondary)
        if (this.card.open && (this.kind === 'progress' || !this.card.receipt || this.editing)) {
          ForEach(this.card.choices, (choice: ChatChoice) => {
            Row({ space: 8 }) {
              Column({ space: 4 }) {
                Text(choice.label).fontSize(14).fontColor(this.theme.textPrimary)
                if (choice.detail) Text(choice.detail).fontSize(12).fontColor(this.theme.textSecondary)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              if (this.kind === 'services' && this.picked.includes(choice.id)) {
                SymbolGlyph($r('sys.symbol.checkmark')).fontSize(14).fontColor([this.theme.accentBlue])
              }
            }.width('100%').padding(10).borderRadius(8).backgroundColor(this.theme.bgRaised)
              .enabled(!this.busy).accessibilityText(choice.label).onClick(() => this.choose(choice))
          }, (choice: ChatChoice) => choice.id)
          if (this.kind === 'services') {
            Button('继续').attributeModifier(orcaButton('primary')).enabled(!this.busy && this.picked.length > 0).onClick(() => this.answer(this.picked))
          }
        } else {
          if (this.card.receipt && this.kind !== 'progress') Text(this.card.receipt).fontSize(13).fontColor(this.theme.textSecondary)
          if (this.card.canChange && this.card.receipt) {
            Button('更改').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => { this.editing = true })
          }
        }
      } else {
        Text(this.fallback).fontSize(13).fontColor(this.theme.textMuted)
        if (this.busy) LoadingProgress().width(22).height(22)
      }
      if (this.error) {
        Text(this.error).fontSize(12).fontColor(this.theme.statusRed)
        Button('刷新').enabled(!this.busy).onClick(() => this.read())
      }
    }.width('100%').padding(12).alignItems(HorizontalAlign.Start)
      .borderRadius(12).backgroundColor(this.theme.chatPanel)
  }
}
