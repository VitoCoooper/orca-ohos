import { orcaButton } from '../theme/OrcaButtonStyle'
import { TerminalKey, TerminalSpecialKey, terminalSpecialKeys } from '../orca/mobile'
import { OrcaTheme, ORCA_DARK_THEME } from '../theme/OrcaTheme'

interface KeyChange {
  action: string
  id?: string
  visible?: boolean
  direction?: number
  mode?: string
  key?: string
  modifiers?: string[]
  label?: string
  text?: string
  enter?: boolean
}

@Component
export struct OrcaTerminalKeys {
  @Prop labels: Record<string, string> = {}
  @Prop keys: TerminalKey[] = []
  @Prop smartRail: boolean = false
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  save: (value: string) => Promise<boolean> = async () => false
  @State private adding: boolean = false
  @State private busy: boolean = false
  @State private mode: string = 'combo'
  @State private special: string = ''
  @State private keyText: string = 'c'
  @State private modifiers: string[] = ['ctrl']
  @State private label: string = ''
  @State private text: string = ''
  @State private enter: boolean = true

  private keyLabel(value: string): string {
    return this.labels[value] ?? value
  }

  private begin(): void {
    this.mode = 'combo'
    this.special = ''
    this.keyText = 'c'
    this.modifiers = ['ctrl']
    this.label = ''
    this.text = ''
    this.enter = true
    this.adding = true
  }

  private async write(change: KeyChange): Promise<void> {
    if (this.busy) return
    this.busy = true
    try {
      if (await this.save(JSON.stringify(change)) && change.action === 'add') this.adding = false
    } finally { this.busy = false }
  }

  @Builder
  private keyRow(key: TerminalKey) {
    Row({ space: 6 }) {
      Text(key.label).fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1).maxLines(2)
      Button('↑').attributeModifier(orcaButton()).fontSize(14).height(32).enabled(!this.busy).accessibilityText(`${key.label}上移`)
        .onClick(() => this.write({ action: 'move', id: key.id, direction: -1 }))
      Button('↓').attributeModifier(orcaButton()).fontSize(14).height(32).enabled(!this.busy).accessibilityText(`${key.label}下移`)
        .onClick(() => this.write({ action: 'move', id: key.id, direction: 1 }))
      if (key.custom) Button(this.keyLabel('删除')).attributeModifier(orcaButton('danger')).fontSize(12).height(32).enabled(!this.busy)
        .accessibilityText(`删除${key.label}`).onClick(() => this.write({ action: 'remove', id: key.id }))
      Toggle({ type: ToggleType.Switch, isOn: key.visible }).enabled(!this.busy)
        .accessibilityText(`显示${key.label}`).onChange((value: boolean) => {
          if (value !== key.visible) this.write({ action: 'visible', id: key.id, visible: value })
        })
    }.width('100%').padding({ left: 14, right: 12, top: 8, bottom: 8 })
  }

  @Builder
  private editor() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Button(this.keyLabel('按键组合')).attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => { this.mode = 'combo' })
        Button(this.keyLabel('发送文本')).attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => { this.mode = 'text' })
      }.width('100%')
      if (this.mode === 'combo') {
        Select([{ value: this.keyLabel('字母、数字或符号') }, ...terminalSpecialKeys.map((key: TerminalSpecialKey): SelectOption => ({ value: key.label }))])
          .selected(terminalSpecialKeys.findIndex((key: TerminalSpecialKey) => key.id === this.special) + 1)
          .enabled(!this.busy).onSelect((index: number) => { this.special = terminalSpecialKeys[index - 1]?.id ?? '' })
        if (!this.special) TextInput({ text: this.keyText, placeholder: this.keyLabel('按键') }).fontColor(this.theme.textPrimary)
          .maxLength(1).enabled(!this.busy).onChange((value: string) => { this.keyText = value })
        Row({ space: 12 }) {
          ForEach(['ctrl', 'alt', 'shift'], (modifier: string) => {
            Checkbox({ name: modifier }).select(this.modifiers.includes(modifier)).enabled(!this.busy)
              .accessibilityText(modifier).onChange((checked: boolean) => {
                this.modifiers = checked ? [...this.modifiers.filter((key) => key !== modifier), modifier] :
                  this.modifiers.filter((key) => key !== modifier)
              })
            Text(modifier === 'ctrl' ? 'Ctrl' : modifier === 'alt' ? 'Alt' : 'Shift').fontColor(this.theme.textPrimary)
          }, (modifier: string) => modifier)
        }.width('100%')
      } else {
        TextInput({ text: this.label, placeholder: this.keyLabel('名称') }).maxLength(60).fontColor(this.theme.textPrimary)
          .enabled(!this.busy).onChange((value: string) => { this.label = value })
        TextArea({ text: this.text, placeholder: this.keyLabel('要发送的文本') }).height(96).maxLength(4096).fontColor(this.theme.textPrimary)
          .enabled(!this.busy).onChange((value: string) => { this.text = value })
        Row() {
          Text(this.keyLabel('发送后按回车')).fontColor(this.theme.textPrimary).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.enter }).enabled(!this.busy)
            .accessibilityText(this.keyLabel('发送后按回车')).onChange((value: boolean) => { this.enter = value })
        }.width('100%')
      }
      Row({ space: 8 }) {
        Button(this.keyLabel('取消')).attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => { this.adding = false })
        Button(this.keyLabel('添加')).enabled(!this.busy && (this.mode === 'combo' ? !!(this.special || this.keyText) : !!this.text.trim()))
          .onClick(() => this.write({ action: 'add', mode: this.mode, key: this.special || this.keyText,
            modifiers: this.modifiers, label: this.label, text: this.text, enter: this.enter }))
      }.width('100%')
    }.width('100%').padding(12).backgroundColor(this.theme.sheetGroup).borderRadius(16)
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.keyLabel('智能快捷键')).fontSize(16).fontColor(this.theme.textPrimary)
          Text(this.keyLabel('根据 Agent 当前状态显示按键')).fontSize(13).fontColor(this.theme.textSecondary)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({ type: ToggleType.Switch, isOn: this.smartRail }).enabled(!this.busy)
          .onChange((enabled: boolean) => this.write({ action: 'smartRail', visible: enabled }))
      }.width('100%').padding(12).backgroundColor(this.theme.sheetGroup).borderRadius(16)
      if (this.adding) this.editor()
      else Button(this.keyLabel('添加快捷键')).attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.begin())
      ForEach([false, true], (custom: boolean) => {
        Text(this.keyLabel(custom ? '自定义' : '内置按键')).width('100%').fontSize(13).fontColor(this.theme.textSecondary).padding({ left: 12 })
        Column() {
          ForEach(this.keys.filter((key) => key.custom === custom), (key: TerminalKey, index: number) => {
            if (index > 0) Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
            this.keyRow(key)
          }, (key: TerminalKey, index: number) => `${key.id}:${key.visible}:${index}`)
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).clip(true)
      }, (custom: boolean) => String(custom))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
