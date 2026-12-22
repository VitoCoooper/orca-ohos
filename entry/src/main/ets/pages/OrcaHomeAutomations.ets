import { orcaButton } from '../theme/OrcaButtonStyle'
import { DesktopItem, HomeAutomationRun, HomeAutomationSession, HomeAutomationsSnapshot, PairedHost } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint } from '../theme/OrcaTheme'

@Component
export struct OrcaHomeAutomations {
  @StorageProp('orcaTitleRightInset') private titleRightInset: number = 0
  @StorageProp('orcaTitleBarHeight') private titleBarHeight: number = 0
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('hostChanged') host?: PairedHost = undefined
  @Prop canPick: boolean = false
  @Prop @Watch('hostChanged') connected: boolean = false
  @Prop @Watch('hostChanged') foreground: boolean = true
  sessionFor: (id: string) => HomeAutomationSession | undefined = () => undefined
  onPick: () => void = () => {}
  onOpen: (id: string, create: boolean) => void = () => {}
  @State private data?: HomeAutomationsSnapshot = undefined
  @State private error: string = ''
  @State private writing: string = ''
  private epoch: number = 0
  private timer: number = -1
  @State private reading: boolean = false

  aboutToAppear(): void {
    this.hostChanged()
    this.timer = setInterval(() => { this.load() }, 10000)
  }

  aboutToDisappear(): void { this.epoch += 1; clearInterval(this.timer) }

  private hostChanged(): void {
    this.epoch += 1
    this.data = undefined
    this.writing = ''
    this.reading = false
    this.error = ''
    this.load()
  }

  private async load(): Promise<void> {
    if (!this.connected || !this.foreground || !this.host || this.reading || this.writing) return
    const session = this.sessionFor(this.host.id)
    if (!session) return
    const epoch = this.epoch
    this.reading = true
    try {
      const data = await session.home()
      if (this.epoch === epoch && !this.writing) { this.data = data; this.error = '' }
    } catch (error) {
      if (this.epoch === epoch) this.error = (error as Error).message || '无法读取自动化，请重试。'
    } finally { if (this.epoch === epoch) this.reading = false }
  }

  private async setEnabled(row: DesktopItem, value: boolean): Promise<void> {
    if (!this.host || this.writing || this.reading || !this.connected || value === row.enabled) return
    const session = this.sessionFor(this.host.id)
    if (!session || !this.data) return
    const epoch = this.epoch
    const previous = this.data
    this.error = ''
    this.writing = row.id
    this.updateRow(row.id, value)
    try {
      const enabled = await session.setHomeEnabled(row.id, value)
      if (this.epoch === epoch) this.updateRow(row.id, enabled)
    } catch {
      if (this.epoch === epoch) {
        this.data = previous
        this.error = '未能确认排程更改。请刷新查看桌面状态。'
      }
    } finally {
      if (this.epoch === epoch) this.writing = ''
    }
  }

  private updateRow(id: string, enabled: boolean): void {
    if (!this.data) return
    this.data = { runs: this.data.runs, runsUnavailable: this.data.runsUnavailable,
      rows: this.data.rows.map((row): DesktopItem => ({ id: row.id, title: row.title, detail: row.detail,
        enabled: row.id === id ? enabled : row.enabled })) }
  }

  private open(create: boolean): void { if (this.host) this.onOpen(this.host.id, create) }

  private age(at: number): string {
    const mins = Math.max(0, Math.floor((Date.now() - at) / 60000))
    if (mins >= 1440) return `${Math.floor(mins / 1440)}天`
    if (mins >= 60) return `${Math.floor(mins / 60)}小时`
    return mins > 0 ? `${mins}分钟` : '刚刚'
  }

  @Builder
  private empty(title: string, detail: string) {
    Column({ space: 8 }) {
      Image($r('app.media.ic_tab_automations')).width(28).height(28).colorFilter(orcaIconTint(this.theme.textMuted))
      Text(title).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
      Text(detail).fontSize(15).lineHeight(20).fontColor(this.theme.textSecondary).textAlign(TextAlign.Center)
    }.width('100%').padding({ left: 24, right: 24, top: 28, bottom: 28 }).margin({ top: 24 })
  }

  @Builder
  private heading(title: string, count: string = '') {
    Row() {
      Text(title).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary).layoutWeight(1)
      if (count) Text(count).fontSize(13).fontColor(this.theme.textMuted)
    }.width('100%').padding({ left: 12, right: 12, bottom: 8 })
  }

  @Builder
  private rowText(title: string, detail: string) {
    Column({ space: 3 }) {
      Text(title).fontSize(16).fontColor(this.theme.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (detail) Text(detail).fontSize(13).fontColor(this.theme.textSecondary).maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }.alignItems(HorizontalAlign.Start).layoutWeight(1).padding({ top: 12, bottom: 12 })
  }

  @Builder
  private content(data: HomeAutomationsSnapshot) {
    Column({ space: 16 }) {
      Column() {
        this.heading('已排程', String(data.rows.length))
        Column() {
          ForEach(data.rows, (row: DesktopItem, index: number) => {
            if (index > 0) Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
            Row({ space: 12 }) {
              Row() { this.rowText(row.title, row.detail) }.layoutWeight(1).onClick(() => this.open(false))
              Toggle({ type: ToggleType.Switch, isOn: row.enabled === true })
                .enabled(this.connected && !this.writing && !this.reading).accessibilityText(`${row.title}，按排程运行`)
                .onChange((value: boolean) => this.setEnabled(row, value))
            }.width('100%').padding({ left: 16, right: 16 })
          }, (row: DesktopItem, index: number) => JSON.stringify([index, row]))
        }.width('100%').borderRadius(16).clip(true).backgroundColor(this.theme.bgPanel)
      }.width('100%')
      if (data.runs.length > 0 || data.runsUnavailable) {
        Column() {
          this.heading('最近运行')
          if (data.runsUnavailable) {
            Text('无法读取运行记录，点此重试').fontSize(14).fontColor(this.theme.textSecondary)
              .padding(12).onClick(() => this.load())
          } else {
            Column() {
              ForEach(data.runs, (run: HomeAutomationRun, index: number) => {
                if (index > 0) Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 34 })
                Row({ space: 10 }) {
                  Row().width(7).height(7).borderRadius(4).backgroundColor(run.status === 'completed' ? this.theme.statusGreen :
                    run.status === 'dispatch_failed' ? this.theme.statusRed : this.theme.textMuted)
                  this.rowText(run.title, run.detail)
                  Text(this.age(run.at)).fontSize(13).fontColor(this.theme.textMuted)
                  Image($r('app.media.ic_chevron_right')).width(16).height(16).colorFilter(orcaIconTint(this.theme.textMuted))
                }.width('100%').padding({ left: 16, right: 16 }).onClick(() => this.open(false))
              }, (run: HomeAutomationRun, index: number) => JSON.stringify([index, run]))
            }.width('100%').borderRadius(16).clip(true).backgroundColor(this.theme.bgPanel)
          }
        }.width('100%')
      }
    }.width('100%')
  }

  build() {
    Column() {
      Row() {
        Text('自动化').fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.theme.textPrimary)
      }.width('100%').height(Math.max(44, this.titleBarHeight)).padding({ left: 20, right: 8 + this.titleRightInset })
      Stack({ alignContent: Alignment.BottomEnd }) {
        Scroll() {
          Column({ space: 14 }) {
            if (this.host) {
              Row({ space: 6 }) {
                Row().width(7).height(7).borderRadius(4).backgroundColor(this.connected ? this.theme.statusGreen : this.theme.textMuted)
                Text(this.host.name).fontSize(14).fontColor(this.theme.textSecondary).maxLines(1)
                if (this.canPick) SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(14).fontColor([this.theme.textSecondary])
              }.height(32).padding({ left: 12, right: 10 }).margin({ left: 2, top: 4 })
                .backgroundColor(this.theme.bgPanel).borderRadius(20).onClick(() => { if (this.canPick) this.onPick() })
            }
            if (!this.host) this.empty('安排智能体工作', '配对电脑后可查看和运行自动化。')
            else if (!this.connected) this.empty('安排智能体工作', `连接 ${this.host.name} 以查看和运行自动化。`)
            else if (this.error && !this.data) {
              this.empty('无法读取自动化', this.error)
              Button('重试').attributeModifier(orcaButton()).onClick(() => this.load())
            } else if (!this.data) {
              Column() { LoadingProgress().width(24).height(24).color(this.theme.textSecondary) }
                .width('100%').padding({ top: 52, bottom: 52 }).accessibilityText('正在读取自动化')
            } else {
              if (this.error) Text(this.error).fontSize(13).fontColor(this.theme.statusRed).onClick(() => this.load())
              if (this.data.rows.length > 0) this.content(this.data)
              else this.empty('暂无自动化', '安排智能体在这台电脑上定时工作。')
            }
          }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, bottom: 84 })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
        if (this.connected) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_plus')).width(26).height(26).colorFilter(orcaIconTint(this.theme.onAccent))
          }.width(56).height(56).margin({ right: 16, bottom: 16 }).backgroundColor(this.theme.accentBlue)
            .accessibilityText('新建自动化').onClick(() => this.open(true))
        }
      }.width('100%').layoutWeight(1)
    }.width('100%').layoutWeight(1)
  }
}
