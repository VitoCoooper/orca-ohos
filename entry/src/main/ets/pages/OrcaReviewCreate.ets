import { orcaButton } from '../theme/OrcaButtonStyle'
import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { ReviewCreateResult, ReviewCreateSession, ReviewCreateView } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint } from '../theme/OrcaTheme'

@Component
export struct OrcaReviewCreate {
  session?: ReviewCreateSession
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('back') backRequest: number = 0
  onExit: () => void = () => {}
  onLink: (url: string) => void = () => {}
  @State private view?: ReviewCreateView = undefined
  @State private outcome?: ReviewCreateResult = undefined
  @State private busy: boolean = false
  @State private error: string = ''
  @State private base: string = ''
  @State private title: string = ''
  @State private body: string = ''
  @State private draft: boolean = false
  private alive: boolean = false

  aboutToAppear(): void { this.alive = true; this.load() }
  aboutToDisappear(): void { this.alive = false; this.session?.dispose() }

  private back(): void {
    if (this.busy) return
    if (!this.outcome && this.view && (this.base !== this.view.base || this.title !== this.view.title || this.body !== this.view.body || this.draft)) {
      showOrcaAlertDialog(this.getUIContext(), { message: '舍弃还没保存的改动？',
        primaryButton: { value: '继续编辑', action: () => {} }, secondaryButton: { value: '舍弃', action: this.onExit } })
    } else this.onExit()
  }

  private async load(): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const view = await this.session.load()
      if (!this.alive) return
      if (!this.view) { this.base = view.base; this.title = view.title; this.body = view.body }
      this.view = view
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private async save(): Promise<void> {
    if (!this.session || !this.view || this.busy || this.outcome || this.view.reason) return
    this.busy = true
    this.error = ''
    try {
      const result = await this.session.save({ base: this.base, title: this.title, body: this.body,
        draft: this.draft, allowPush: this.view.push })
      if (this.alive) this.outcome = result
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  @Builder
  private field(label: string, value: string, update: (value: string) => void) {
    Column({ space: 6 }) {
      Text(label).fontSize(14).fontColor(this.theme.textSecondary).width('100%')
      TextInput({ text: value, placeholder: label }).width('100%').fontColor(this.theme.textPrimary)
        .backgroundColor(this.theme.bgPanel).enabled(!this.busy).onChange(update)
    }.width('100%')
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.ic_chevron_left')).width(20).height(20).colorFilter(orcaIconTint(this.theme.textPrimary))
        }.width(42).height(42).padding(0).backgroundColor(Color.Transparent).accessibilityText('返回').onClick(() => this.back())
        Text(this.view?.provider === 'gitlab' ? '新建 MR' : '新建 PR').fontSize(18)
          .fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).layoutWeight(1)
      }.height(52).width('100%').padding({ left: 6, right: 16 })
      Scroll() {
        Column({ space: 14 }) {
          if (this.error) Text(this.error).fontSize(14).fontColor(this.theme.statusRed).width('100%')
          if (this.outcome) {
            Text(this.outcome.warning || '已创建评审').fontSize(16).fontColor(this.theme.textPrimary)
            if (this.outcome.url) Button('打开评审').attributeModifier(orcaButton()).onClick(() => { if (this.outcome?.url) this.onLink(this.outcome.url) })
            Button('完成').attributeModifier(orcaButton('primary')).onClick(this.onExit)
          } else if (this.view) {
            if (this.view.branch) Text(`来源分支 · ${this.view.branch}`).fontSize(14).fontColor(this.theme.textSecondary).width('100%')
            this.field('目标分支', this.base, (value: string) => { this.base = value })
            this.field('标题', this.title, (value: string) => { this.title = value })
            TextArea({ text: this.body, placeholder: '说明' }).width('100%').height(136).fontColor(this.theme.textPrimary)
              .backgroundColor(this.theme.bgPanel).enabled(!this.busy).onChange((value: string) => { this.body = value })
            Row() {
              Text('草稿').fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.draft }).enabled(!this.busy)
                .accessibilityText('草稿').onChange((value: boolean) => { this.draft = value })
            }.width('100%')
            if (this.view.reason) Text(this.view.reason).fontSize(14).fontColor(this.theme.textSecondary).width('100%')
            Button(this.view.push ? '推送并创建' : '创建').attributeModifier(orcaButton('primary')).enabled(!this.busy && !this.view.reason &&
              !!this.base.trim() && !!this.title.trim()).onClick(() => this.save())
          }
          if (!this.busy && !this.outcome && (this.error || this.view?.reason)) Button('重新检查').attributeModifier(orcaButton()).onClick(() => this.load())
          if (this.busy) LoadingProgress().width(24).height(24).color(this.theme.textSecondary)
        }.width('100%').constraintSize({ maxWidth: 700 }).padding({ left: 16, right: 16, top: 8, bottom: 24 })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').layoutWeight(1)
  }
}
