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
