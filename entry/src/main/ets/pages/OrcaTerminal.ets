import { orcaButton } from '../theme/OrcaButtonStyle'
import { AGENT_SMART_KEY_STEP_MS, createTerminalAccessoryRepeatController, TERMINAL_ACCESSORY_REPEAT_DELAY_MS, TerminalFrame,
  TerminalKey, TerminalPoint, TerminalRun, TerminalSelection, TerminalSession, TerminalSmartKey, vibrate } from '../orca/mobile'
import { AnimatorResult } from '@kit.ArkUI'
import { pasteboard } from '@kit.BasicServicesKit'

@Component
export struct OrcaTerminal {
  @Prop @Watch('changeTerminal') terminal?: TerminalSession = undefined
  @Prop @Watch('repaint') revision: number = 0
  @Prop @Watch('fontChanged') foreground: boolean = true
  @Prop @Watch('fontChanged') fontSize: number = 13
  @Prop @Watch('fontChanged') fontFace: string = 'monospace'
  @Prop @Watch('fontChanged') fontWeightValue: number = 400
  @Prop @Watch('fontChanged') lineHeight: number = 1
  @Prop @Watch('syncEcho') echoMode: string = 'off'
  @Prop @Watch('syncEcho') echoStyle: string = 'underline'
  @Prop keys: TerminalKey[] = []
  @Prop smartKeys: TerminalSmartKey[] = []
  @State private draft: string = ''
  @State private composing: boolean = false
  @State private submitting: boolean = false
  @State private back: number = 0
  @State private frameReady: boolean = false
  @State private outputError: string = ''
  @State private selecting: boolean = false
  @State private selectionMenuX: number = 8
  @State private selectionMenuY: number = 8
  report: (notice: string) => void = () => {}
  private canvas = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private canvasHeight: number = 0
  private canvasWidth: number = 0
  private cellWidth: number = 8
  private cellHeight: number = 16
  private rows: number = 24
  private cols: number = 80
  private available: number = 0
  private viewportStart: number = 0
  private visibleLines: number = 0
  private range: TerminalSelection | null = null
  private dragging: boolean = false
  private movingStart: boolean = false
  private dragX: number = 0
  private dragY: number = 0
  private dragRowOffset: number = 0
  private dragColOffset: number = 0
  private edgeTimer: number = -1
  private startBack: number = 0
  private inputGeneration: number = 0
  private resizeTimer: number = -1
  private fling?: AnimatorResult
  private repeat = createTerminalAccessoryRepeatController()
  private holdTimer: number = -1
  private pressedX: number = 0
  private pressedY: number = 0
  private heldKey: string = ''
  private smartPress: string = ''
  private inputController: TextInputController = new TextInputController()
  private selectionStart: number = 0
  private selectionEnd: number = 0

  aboutToDisappear(): void {
    this.inputGeneration += 1
    clearTimeout(this.resizeTimer)
    this.cancelKeyRepeat()
    this.stopFling()
    this.stopSelectionDrag()
    this.terminal?.clearSelection()
    this.terminal?.setEcho('off', this.echoStyle)
  }

  private syncEcho(): void {
    this.terminal?.setEcho(this.foreground ? this.echoMode : 'off', this.echoStyle)
  }

  private changeTerminal(): void {
    this.cancelKeyRepeat()
    this.heldKey = ''
    this.smartPress = ''
    this.stopFling()
    this.inputGeneration += 1
    this.submitting = false
    this.back = 0
    this.draft = ''
    this.composing = false
    this.selectionStart = 0
    this.selectionEnd = 0
    this.cancelSelection()
    this.fontChanged()
  }

  private fontChanged(): void {
    this.syncEcho()
    if (!this.foreground) { this.stopFling(); this.stopSelectionDrag(); this.cancelKeyRepeat(); return }
    if (!this.frameReady) return
    this.canvas.font = `${this.fontWeightValue} ${this.fontSize}vp ${this.fontFace}`
    this.cellWidth = Math.max(1, this.canvas.measureText('M').width)
    this.cellHeight = Math.ceil((this.fontSize + 3) * this.lineHeight)
    this.cols = Math.min(240, Math.max(12, Math.floor((this.canvasWidth - 12) / this.cellWidth)))
    this.rows = Math.min(180, Math.max(4, Math.floor(this.canvasHeight / this.cellHeight)))
    clearTimeout(this.resizeTimer)
    this.resizeTimer = setTimeout(() => { if (this.foreground) this.terminal?.resize(this.cols, this.rows) }, 130)
    this.repaint()
  }

  private stopFling(): void {
    this.fling?.cancel()
    this.fling = undefined
  }

  private setScrollBack(back: number): void {
    const next = Math.max(0, Math.min(Math.max(0, this.available - this.rows), Math.round(back)))
    if (this.back === next) return
    this.drawViewport(next)
  }

  private finishScroll(velocity: number): void {
    const start = this.back
    const distance = Math.max(-100, Math.min(100, velocity * 0.18 / this.cellHeight))
    const end = Math.max(0, Math.min(this.available - this.rows, start + distance))
    if (Math.abs(end - start) < 2) return
    this.stopFling()
    const fling = this.getUIContext().createAnimator({ duration: 360, easing: 'ease-out', delay: 0,
      fill: 'forwards', direction: 'normal', iterations: 1, begin: start, end })
    let previous = start
    fling.onFrame = (value: number) => {
      if (this.fling !== fling) return
      const next = Math.round(value)
      this.setScrollBack(this.back + next - previous)
      previous = next
    }
    fling.onFinish = () => { if (this.fling === fling) this.fling = undefined }
    this.fling = fling
    fling.play()
  }

  private repaint(): void {
    const previous = this.back
    this.drawViewport(-1)
    this.startBack += this.back - previous
  }

  private drawViewport(back: number): void {
    if (!this.frameReady || !this.foreground) return
    const frame = this.terminal?.frame(back, this.rows)
    this.canvas.fillStyle = '#1A1B26'
    this.canvas.fillRect(0, 0, this.canvasWidth, this.canvasHeight)
    this.range = frame?.selection ?? null
    this.outputError = frame?.outputError ?? ''
    this.selecting = this.range !== null
    if (!frame) return
    this.back = frame.available - frame.startRow - frame.lines.length
    this.available = frame.available
    this.viewportStart = frame.startRow
    this.visibleLines = frame.lines.length
    this.drawFrame(frame)
  }

  private drawFrame(frame: TerminalFrame): void {
    this.canvas.textBaseline = 'middle'
    const count = Math.min(frame.lines.length, this.rows)
    for (let row = 0; row < count; row++) {
      const runs = frame.lines[row].runs
      for (let index = 0; index < runs.length; index++) this.drawRun(runs[index], row)
      if (frame.selection) this.drawSelectionRow(frame.selection, frame.startRow, row, frame.cols)
    }
    if (frame.selection) {
      this.drawHandle(frame.selection.start, true)
      this.drawHandle(frame.selection.end, false)
      this.positionSelectionMenu(frame.selection)
    }
    if (!this.selecting && this.back === 0 && frame.cursorRow >= 0 && frame.cursorRow < this.rows) {
      this.canvas.fillStyle = '#E6E8F0'
      this.canvas.fillRect(6 + frame.cursorCol * this.cellWidth, frame.cursorRow * this.cellHeight + 2, 1.5, this.cellHeight - 4)
    }
  }

  private drawRun(run: TerminalRun, row: number): void {
    if (run.column >= this.cols) return
    const left = 6 + run.column * this.cellWidth
    const top = row * this.cellHeight
    const width = this.cellWidth * run.width
    if (run.predicted || (run.bg !== '#121212' && run.bg !== '#1A1B26')) {
      this.canvas.fillStyle = run.bg
      this.canvas.fillRect(left, top, width, this.cellHeight)
    }
    this.canvas.fillStyle = run.fg
    if (run.text.trim()) {
      const style = run.font.includes('bold') ? run.font : `${run.font}${this.fontWeightValue} `
      this.canvas.font = `${style}${this.fontSize}vp ${this.fontFace}`
      this.canvas.fillText(run.text, left, top + this.cellHeight / 2, width)
    }
    if (run.underline) this.canvas.fillRect(left, top + this.cellHeight - 2, width, 1)
  }

  private async send(value: string, enter: boolean, clearDraft: boolean, rawKey: boolean = false,
    suffixKey?: string): Promise<boolean> {
    const terminal = this.terminal
    if (this.submitting || this.composing || !terminal || !this.foreground) return false
    const generation = this.inputGeneration
    this.submitting = true
    try {
      await terminal.send(value, enter, rawKey, suffixKey)
      if (this.inputGeneration !== generation) return false
      if (clearDraft && this.draft === value) this.draft = ''
      this.stopFling()
      this.setScrollBack(0)
      return true
    } catch (error) {
      if (this.inputGeneration === generation) this.report((error as Error).message)
      return false
    } finally { if (this.inputGeneration === generation) this.submitting = false }
  }

  private sendKey(key: TerminalKey): Promise<boolean> {
    if (this.submitting || this.composing || !this.foreground) return Promise.resolve(false)
    if (!key.custom && key.id === 'enter') return this.send(this.draft, true, true)
    if (this.draft && !key.custom && (key.id === 'backspace' || key.id === 'delete')) {
      let start = Math.min(this.selectionStart, this.draft.length)
      let end = Math.min(this.selectionEnd, this.draft.length)
      if (start === end) {
        if (key.id === 'backspace') {
          const previous = this.draft.charCodeAt(start - 1)
          start = Math.max(0, start - (previous >= 0xDC00 && previous <= 0xDFFF ? 2 : 1))
        } else {
          end = Math.min(this.draft.length, end + ((this.draft.codePointAt(end) ?? 0) > 0xFFFF ? 2 : 1))
        }
      }
      this.draft = this.draft.slice(0, start) + this.draft.slice(end)
      this.selectionStart = start
      this.selectionEnd = start
      this.inputController.caretPosition(start)
      return Promise.resolve(true)
    }
    return this.draft ? this.send(this.draft, key.enter, true, false, key.bytes) :
      this.send(key.bytes, key.enter, false, true)
  }

  private cancelKeyRepeat(): void {
    clearTimeout(this.holdTimer)
    this.repeat.cancel()
  }

  private async sendSmart(key: TerminalSmartKey): Promise<void> {
    if (this.smartPress && this.smartPress !== key.id) return
    this.smartPress = ''
    const generation = this.inputGeneration
    for (let index = 0; index < key.writes.length; index++) {
      if (index > 0) await new Promise<void>((resolve) => { setTimeout(resolve, AGENT_SMART_KEY_STEP_MS) })
      if (generation !== this.inputGeneration || !this.smartKeys.some((row) => row.id === key.id)) return
      if (!await (index === 0 && this.draft ? this.send(this.draft, false, true, false, key.writes[index]) :
        this.send(key.writes[index], false, false, true))) return
    }
  }

  @Builder
  smartKey(key: TerminalSmartKey) {
    Row({ space: 5 }) {
      Text(key.label).fontSize(12).fontWeight(FontWeight.Medium).fontColor(key.primary ? '#0A0A0A' : '#E6E8F0')
      if (key.label !== key.combo) Text(key.combo).fontSize(11).fontColor(key.primary ? '#424242' : '#A0A5B8')
    }.height(32).padding({ left: 10, right: 10 }).borderRadius(8)
      .backgroundColor(key.primary ? '#FAFAFA' : '#242636').enabled(this.terminal !== undefined && this.foreground)
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) this.smartPress = key.id
        else if (event.type === TouchType.Cancel) this.smartPress = ''
      })
      .onClick(() => this.sendSmart(key))
  }

  private touchKey(key: TerminalKey, event: TouchEvent): void {
    const touch = event.touches[0]
    if (event.type === TouchType.Down && touch) {
      this.cancelKeyRepeat()
      this.heldKey = ''
      this.pressedX = touch.windowX
      this.pressedY = touch.windowY
      if (key.repeatable && !this.submitting && this.terminal && this.foreground) {
        this.holdTimer = setTimeout(() => {
          this.heldKey = key.id
          this.repeat.start(key, (held: TerminalKey) => this.sendKey(held))
        }, TERMINAL_ACCESSORY_REPEAT_DELAY_MS)
      }
    } else if (event.type === TouchType.Move && touch &&
      Math.hypot(touch.windowX - this.pressedX, touch.windowY - this.pressedY) > 8) {
      this.heldKey = key.id
      this.cancelKeyRepeat()
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.cancelKeyRepeat()
  }

  private drawSelectionRow(range: TerminalSelection, firstRow: number, row: number, cols: number): void {
    const absolute = firstRow + row
    if (absolute < range.start.row || absolute > range.end.row) return
    const left = absolute === range.start.row ? range.start.col : 0
    const right = absolute === range.end.row ? range.end.col + 1 : cols
    this.canvas.fillStyle = 'rgba(93, 156, 236, 0.38)'
    this.canvas.fillRect(6 + left * this.cellWidth, row * this.cellHeight, (right - left) * this.cellWidth, this.cellHeight)
  }

  private handleX(point: TerminalPoint, start: boolean): number {
    return Math.max(6, Math.min(this.canvasWidth - 6, 6 + (point.col + (start ? 0 : 1)) * this.cellWidth))
  }

  private handleY(point: TerminalPoint, start: boolean): number {
    return Math.max(6, Math.min(this.canvasHeight - 6, (point.row - this.viewportStart + (start ? 0 : 1)) * this.cellHeight))
  }

  private positionSelectionMenu(range: TerminalSelection): void {
    const startY = this.handleY(range.start, true)
    const endY = this.handleY(range.end, false)
    let centerX = this.canvasWidth / 2
    let top = this.canvasHeight / 2 - 22
    if (this.pointVisible(range.start) && startY > 56) {
      centerX = this.handleX(range.start, true)
      top = startY - 56
    } else if (this.pointVisible(range.end) && endY + 56 < this.canvasHeight) {
      centerX = this.handleX(range.end, false)
      top = endY + 12
    }
    this.selectionMenuX = Math.max(8, Math.min(this.canvasWidth - 148, centerX - 70))
    this.selectionMenuY = Math.max(0, top)
  }

  private pointVisible(point: TerminalPoint): boolean {
    return point.row >= this.viewportStart && point.row < this.viewportStart + this.visibleLines && point.col < this.cols
  }

  private drawHandle(point: TerminalPoint, start: boolean): void {
    if (!this.pointVisible(point)) return
    const x = this.handleX(point, start)
    const y = this.handleY(point, start)
    this.canvas.fillStyle = '#5D9CEC'
    this.canvas.beginPath()
    this.canvas.arc(x, y, 5, 0, Math.PI * 2)
    this.canvas.fill()
  }

  private beginSelection(x: number, y: number): void {
    if (!this.terminal || !this.foreground || x < 6 || y < 0 || y >= this.visibleLines * this.cellHeight) return
    this.stopFling()
    this.stopSelectionDrag()
    if (this.terminal.selectWord(this.viewportStart + Math.floor(y / this.cellHeight), Math.floor((x - 6) / this.cellWidth))) {
      vibrate('selection')
      this.repaint()
    }
  }

  private beginPan(event: GestureEvent): void {
    this.stopFling()
    this.startBack = this.back
    const finger = event.fingerList[0]
    const range = this.range
    if (!finger || !range) return
    const x = finger.localX - event.offsetX
    const y = finger.localY - event.offsetY
    const start = this.pointVisible(range.start) ? Math.hypot(x - this.handleX(range.start, true), y - this.handleY(range.start, true)) : Infinity
    const end = this.pointVisible(range.end) ? Math.hypot(x - this.handleX(range.end, false), y - this.handleY(range.end, false)) : Infinity
    this.dragging = Math.min(start, end) <= 22
    this.movingStart = start <= end
    if (this.dragging) {
      const point = this.movingStart ? range.start : range.end
      this.dragRowOffset = (point.row - this.viewportStart + 0.5) * this.cellHeight - y
      this.dragColOffset = 6 + (point.col + 0.5) * this.cellWidth - x
    }
  }

  private updatePan(event: GestureEvent): void {
    const finger = event.fingerList[0]
    if (!this.dragging || !finger) {
      this.setScrollBack(this.startBack + event.offsetY / this.cellHeight)
      return
    }
    this.dragX = finger.localX
    this.dragY = finger.localY
    this.moveHandle()
    if (this.edgeTimer < 0) {
      this.edgeTimer = setInterval(() => {
        const direction = this.dragY < 18 ? 1 : this.dragY > this.canvasHeight - 18 ? -1 : 0
        if (this.dragging && this.range && direction) {
          this.setScrollBack(this.back + direction)
          this.moveHandle()
        }
      }, 65)
    }
  }

  private moveHandle(): void {
    if (!this.terminal || !this.range || !this.visibleLines) return
    const row = Math.floor((this.dragY + this.dragRowOffset) / this.cellHeight)
    const col = Math.floor((this.dragX + this.dragColOffset - 6) / this.cellWidth)
    this.movingStart = this.terminal.moveSelection(this.movingStart, this.viewportStart + Math.max(0, Math.min(this.visibleLines - 1, row)), col)
    this.repaint()
  }

  private stopSelectionDrag(): void {
    this.dragging = false
    clearInterval(this.edgeTimer)
    this.edgeTimer = -1
  }

  private cancelSelection(): void {
    this.stopSelectionDrag()
    this.terminal?.clearSelection()
    this.range = null
    this.selecting = false
    this.repaint()
  }

  private async copySelection(): Promise<void> {
    const text = this.terminal?.selectionText()
    if (!text) { this.cancelSelection(); return }
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
      this.cancelSelection()
    } catch { this.report('无法复制终端输出。') }
  }

  @Builder
  terminalKey(key: TerminalKey) {
    Row() {
      Text(key.label).fontSize(12).fontWeight(FontWeight.Medium).fontColor('#E6E8F0')
    }
    .height(32)
    .padding({ left: 10, right: 10 })
    .borderRadius(8)
    .backgroundColor('#242636')
    .border({ width: 0.5, color: '#34384E' })
    .justifyContent(FlexAlign.Center)
    .enabled(this.terminal !== undefined && this.foreground)
    .opacity(this.submitting ? 0.45 : 1)
    .onTouch((event: TouchEvent) => this.touchKey(key, event))
    .onClick(() => {
      if (this.heldKey === key.id) this.heldKey = ''
      else this.sendKey(key)
    })
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Canvas(this.canvas).width('100%').height('100%')
          .accessibilityText('终端输出')
          .onReady(() => { this.frameReady = true; this.fontChanged() })
          .onAreaChange((_old: Area, area: Area) => {
            this.canvasHeight = Number(area.height)
            this.canvasWidth = Number(area.width)
            this.fontChanged()
          })
          .gesture(GestureGroup(GestureMode.Exclusive,
            LongPressGesture({ duration: 500 }).onAction((event: GestureEvent) => {
              const finger = event.fingerList[0]
              if (finger) this.beginSelection(finger.localX, finger.localY)
            }),
            PanGesture({ direction: PanDirection.All, distance: 6 })
              .onActionStart((event: GestureEvent) => this.beginPan(event))
              .onActionUpdate((event: GestureEvent) => this.updatePan(event))
              .onActionEnd((event: GestureEvent) => {
                if (!this.dragging) this.finishScroll(event.velocityY)
                this.stopSelectionDrag()
              })
              .onActionCancel(() => this.stopSelectionDrag()),
            TapGesture().onAction(() => { if (this.selecting) this.cancelSelection() })))
        if (this.selecting) {
          Row() {
            Text('复制').fontSize(13).fontColor('#E6E8F0').layoutWeight(1).textAlign(TextAlign.Center)
              .height('100%').accessibilityRole(AccessibilityRoleType.BUTTON).onClick(() => this.copySelection())
            Divider().vertical(true).height(24).color('#34384E')
            Text('全选').fontSize(13).fontColor('#E6E8F0').layoutWeight(1).textAlign(TextAlign.Center)
              .height('100%').accessibilityRole(AccessibilityRoleType.BUTTON).onClick(() => { this.terminal?.selectAll(); this.repaint() })
          }.width(140).height(44).backgroundColor('#242636').borderRadius(22)
            .position({ x: this.selectionMenuX, y: this.selectionMenuY })
        }
        if (this.back > 0) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(14).fontColor(['#0A0A0A'])
            Text('回到底部').fontSize(12).fontWeight(FontWeight.Medium).fontColor('#0A0A0A')
          }
          .height(32)
          .padding({ left: 12, right: 12 })
          .borderRadius(999)
          .backgroundColor('#FAFAFA')
          .margin(12)
          .onClick(() => { this.stopFling(); this.setScrollBack(0) })
        }
      }.width('100%').layoutWeight(1)
      if (this.outputError) {
        Row({ space: 8 }) {
          Text(this.outputError).fontSize(12).fontColor('#EF7772').layoutWeight(1)
          Button('重试').attributeModifier(orcaButton()).fontSize(12).height(32).onClick(() => this.terminal?.retryOutput())
        }.width('100%').padding({ left: 10, right: 10 })
      }
      Divider().strokeWidth(0.5).color('#2A2D3D')
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.smartKeys, (key: TerminalSmartKey) => { this.smartKey(key) }, (key: TerminalSmartKey) => key.id)
          ForEach(this.keys.filter((key) => key.visible), (key: TerminalKey) => {
            this.terminalKey(key)
          }, (key: TerminalKey) => key.id)
        }.padding({ left: 10, right: 10, top: 6, bottom: 6 })
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
      Row({ space: 8 }) {
        TextInput({ text: this.draft, placeholder: '输入命令…', controller: this.inputController })
          .fontFamily(this.fontFace)
          .fontSize(14)
          .fontColor('#E6E8F0')
          .placeholderColor('#7B8098')
          .backgroundColor('#242636')
          .borderRadius(10)
          .height(40)
          .layoutWeight(1)
          .enterKeyType(EnterKeyType.Send)
          .onTextSelectionChange((start: number, end: number) => {
            this.selectionStart = start
            this.selectionEnd = end
          })
          .onChange((value: string, preview?: PreviewText) => {
            this.composing = Boolean(preview?.value)
            if (!this.composing) this.draft = value
          })
          .onSubmit((_key: EnterKeyType, event: SubmitEvent) => {
            event.keepEditableState()
            if (this.composing) return
            this.draft = event.text
            this.send(event.text, true, true)
          })
        Row() {
          Text('发送').fontSize(13).fontColor('#E6E8F0')
        }
        .height(40)
        .padding({ left: 12, right: 12 })
        .borderRadius(10)
        .backgroundColor('#242636')
        .opacity(!this.submitting && this.draft.length > 0 ? 1 : 0.4)
        .enabled(!this.submitting && !this.composing && this.draft.length > 0)
        .onClick(() => this.send(this.draft, false, true))
        Row() {
          Text('↵').fontSize(16).fontWeight(FontWeight.Bold).fontColor('#0A0A0A')
        }
        .width(42)
        .height(40)
        .borderRadius(10)
        .backgroundColor('#FAFAFA')
        .justifyContent(FlexAlign.Center)
        .accessibilityText('发送并回车')
        .opacity(!this.submitting ? 1 : 0.4)
        .enabled(!this.submitting && !this.composing)
        .onClick(() => this.send(this.draft, true, true))
      }.padding({ left: 10, right: 10, bottom: 10 })
    }.width('100%').layoutWeight(1).backgroundColor('#1A1B26')
  }
}
