import { OrcaTheme, resolveOrcaTheme } from './OrcaTheme'

export class OrcaButtonStyle implements AttributeModifier<ButtonAttribute> {
  private readonly foreground: string
  private readonly background: ResourceColor
  private readonly height: number
  private readonly size: number

  constructor(foreground: string, background: ResourceColor = Color.Transparent, height: number = 36, size: number = 14) {
    this.foreground = foreground
    this.background = background
    this.height = height
    this.size = size
  }

  applyNormalAttribute(button: ButtonAttribute): void {
    button.height(this.height).padding({ left: 10, right: 10 }).borderRadius(8)
      .fontSize(this.size).fontColor(this.foreground).backgroundColor(this.background)
  }
}

export type OrcaButtonTone = 'neutral' | 'primary' | 'danger'

class OrcaDefaultButtonModifier implements AttributeModifier<ButtonAttribute> {
  private readonly tone: OrcaButtonTone
  private readonly theme?: OrcaTheme

  constructor(tone: OrcaButtonTone = 'neutral', theme?: OrcaTheme) {
    this.tone = tone
    this.theme = theme
  }

  private resolve(): OrcaTheme {
    return this.theme ?? resolveOrcaTheme(AppStorage.get<boolean>('orcaEffectiveDark') ?? AppStorage.get<boolean>('orcaDark') ?? true)
  }

  applyNormalAttribute(button: ButtonAttribute): void {
    const theme = this.resolve()
    const fg = this.tone === 'primary' ? theme.primaryButtonFg : this.tone === 'danger' ? theme.statusRed : theme.textPrimary
    const bg = this.tone === 'primary' ? theme.primaryButtonBg : theme.bgRaised
    button.type(ButtonType.Normal).borderRadius(10).padding({ left: 12, right: 12 })
      .fontSize(14).fontWeight(FontWeight.Medium).fontColor(fg).backgroundColor(bg)
      .constraintSize({ minHeight: 36 }).opacity(1)
  }

  applyPressedAttribute(button: ButtonAttribute): void {
    button.opacity(0.72)
  }
}

export function orcaButton(tone: OrcaButtonTone = 'neutral', theme?: OrcaTheme): AttributeModifier<ButtonAttribute> {
  return new OrcaDefaultButtonModifier(tone, theme)
}
