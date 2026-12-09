import { orcaButton } from '../theme/OrcaButtonStyle'
import { ChatSession, ChatTool, ChatToolOutput } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'

@Component
export struct OrcaChatToolDetail {
  @Require @Prop tool: ChatTool
  @Prop chat?: ChatSession = undefined
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @State private full?: ChatToolOutput = undefined
  @State private loading: boolean = false
  @State private error: string = ''
  private active: boolean = true

  aboutToDisappear(): void { this.active = false }

  private async showFull(): Promise<void> {
    if (this.loading) return
    const chat = this.chat
    if (!this.tool.fullId) { this.full = { text: this.tool.output, note: this.tool.note ?? '' }; return }
    if (!chat) return
    this.error = ''
    this.loading = true
    try {
      const output = await chat.readToolOutput(this.tool.fullId)
      if (this.active) this.full = output
    } catch (error) {
      if (this.active) this.error = (error as Error).message || '无法读取完整输出。'
    } finally { if (this.active) this.loading = false }
  }

  build() {
    Column({ space: 6 }) {
      if (this.tool.command || this.tool.path) {
        Text(this.tool.command || this.tool.path).fontFamily('monospace').fontSize(12)
          .fontColor(this.theme.textSecondary).copyOption(CopyOptions.LocalDevice).width('100%')
      }
      if (this.full?.text || this.tool.preview) {
        Scroll() {
          Text(this.full?.text ?? this.tool.preview).fontFamily('monospace').fontSize(12)
            .fontColor(this.tool.failed ? this.theme.statusRed : this.theme.textPrimary)
            .copyOption(CopyOptions.LocalDevice).width('100%').padding(8)
        }.width('100%').constraintSize({ maxHeight: 220 }).backgroundColor(this.theme.chatPanel).borderRadius(6)
          .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
      }
      if (!this.full && (this.tool.fullId || this.tool.preview !== this.tool.output)) {
        Button(this.loading ? '正在读取…' : this.error ? '重试读取完整输出' : '显示完整输出').attributeModifier(orcaButton())
          .fontSize(12).height(30).enabled(!this.loading).onClick(() => this.showFull())
      }
      if (this.error || this.full?.note || this.tool.note) {
        Text(this.error || this.full?.note || this.tool.note || '').fontSize(12)
          .fontColor(this.error ? this.theme.statusRed : this.theme.textMuted).width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 10, bottom: 5 })
  }
}
