import { HomeUsageMeter, homeUsageResetLabel } from '../orca/mobile'
import { OrcaTheme, ORCA_DARK_THEME } from '../theme/OrcaTheme'

@Component
export struct OrcaUsageMeter {
  @Prop meter: HomeUsageMeter = { label: '', used: -1, resetAt: 0, loading: false }
  @Prop display: string = 'used'
  @Prop now: number = 0
  @Prop theme: OrcaTheme = ORCA_DARK_THEME

  private shown(): number {
    return this.meter.used < 0 ? 0 : this.display === 'remaining' ? 100 - this.meter.used : this.meter.used
  }

  @Builder
  private label() {
    Text(this.meter.label).fontSize(13).fontColor(this.theme.textSecondary).maxLines(1)
  }

  build() {
    Column({ space: 2 }) {
      if (this.meter.wide) this.label()
      Row({ space: 6 }) {
        if (!this.meter.wide) Row() { this.label() }.constraintSize({ minWidth: 24 })
        Row() {
          Row().width(`${this.shown()}%`).height('100%').borderRadius(3)
            .backgroundColor(this.meter.used >= 80 ? this.theme.statusRed :
              this.meter.used >= 60 ? this.theme.statusAmber : this.theme.statusGreen)
        }.height(6).layoutWeight(1).backgroundColor(this.theme.translucentFill).borderRadius(3).clip(true)
        if (this.meter.loading) {
          LoadingProgress().width(16).height(16).margin({ left: 24 }).color(this.theme.textSecondary)
        } else {
          Text(this.meter.used < 0 ? '—' : this.display === 'remaining' ? `剩余 ${this.shown()}%` : `${this.meter.used}%`)
            .constraintSize({ minWidth: 38 }).fontSize(13).fontColor(this.theme.textPrimary).textAlign(TextAlign.End)
        }
      }.width('100%')
      if (this.meter.resetAt) Text(homeUsageResetLabel(this.meter.resetAt, this.now)).margin({ left: this.meter.wide ? 0 : 30 })
        .fontSize(12).fontColor(this.theme.textMuted).maxLines(1)
    }.width('100%').alignItems(HorizontalAlign.Start).accessibilityGroup(true)
  }
}
