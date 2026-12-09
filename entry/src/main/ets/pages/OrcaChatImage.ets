import { ChatImage } from '../orca/mobile'
import { OrcaImagePreview } from './OrcaImagePreview'
import { OrcaButtonStyle } from '../theme/OrcaButtonStyle'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'

@Component
export struct OrcaChatImage {
  @Prop @Watch('updateImage') item: ChatImage = { uri: '', path: '', label: '' }
  @Prop color: string = '#F0F0F0'
  @Prop surface: string = '#1E1E1E'
  @Prop thumbnailHeight: number = 192
  readImage: (path: string) => Promise<string> = async () => ''
  actOnImage?: (uri: string, operation: string, isCurrent: () => boolean) => Promise<boolean>
  @State private source: string = ''
  @State private loading: boolean = false
  @State private expanded: boolean = false
  @State private imageActionBusy: boolean = false
  @State private previewReset: number = 0
  private zoomed: boolean = false
  private read = 0
  private lastUri = ''
  private lastPath = ''

  aboutToAppear(): void { this.load() }
  aboutToDisappear(): void { ++this.read; this.expanded = false }

  private updateImage(): void {
    if (this.lastUri !== this.item.uri || this.lastPath !== this.item.path) this.load()
  }

  private async load(): Promise<void> {
    const ticket = ++this.read
    this.lastUri = this.item.uri
    this.lastPath = this.item.path
    this.expanded = false
    this.source = this.item.uri
    this.loading = !this.source && !!this.item.path
    if (!this.loading) return
    try {
      const source = await this.readImage(this.item.path)
      if (ticket === this.read) this.source = source
    } catch {
      if (ticket === this.read) this.source = ''
    } finally { if (ticket === this.read) this.loading = false }
  }

  private offersActions(): boolean {
    return this.actOnImage !== undefined && (/^data:image\/(?:a?png|bmp|gif|ico|jpe?g|pjpeg|vnd\.microsoft\.icon|webp|x-bmp|x-icon|x-ms-bmp);base64,/i.test(this.source.slice(0, 64)) ||
      /^https:\/\//i.test(this.source) && !/\.svg(?:[?#]|$)/i.test(this.source))
  }

  private async runImageAction(operation: string): Promise<void> {
    const act = this.actOnImage
    if (!this.source || !act || !this.expanded || this.imageActionBusy) return
    const ticket = this.read
    this.imageActionBusy = true
    let feedback = ''
    try {
      const done = await act(this.source, operation, () => ticket === this.read && this.expanded)
      if (done && operation !== 'share') feedback = operation === 'copy' ? '已复制图片' : '已保存图片'
    } catch {
      feedback = operation === 'copy' ? '无法复制图片' : operation === 'save' ? '无法保存图片' : '无法分享图片'
    } finally { this.imageActionBusy = false }
    if (feedback && ticket === this.read && this.expanded) {
      try { this.getUIContext().getPromptAction().showToast({ message: feedback }) } catch {}
    }
  }

  private showImageActions(): void {
    showOrcaActionSheet(this.getUIContext(), { title: '图片操作', message: '', sheets: [
      { title: '复制图片', action: () => this.runImageAction('copy') },
      { title: '保存图片', action: () => this.runImageAction('save') },
      { title: '分享…', action: () => this.runImageAction('share') }
    ] })
  }

  @Builder
  preview() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.item.label).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.color)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        if (this.offersActions()) {
          Button('分享', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.color, Color.Transparent, 36, 13))
            .enabled(!this.imageActionBusy)
            .accessibilityText('图片操作').onClick(() => this.showImageActions())
        }
        Button('关闭', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.color, Color.Transparent, 36, 13))
          .onClick(() => this.expanded = false)
      }.width('100%').alignItems(VerticalAlign.Center)
      OrcaImagePreview({ source: this.source, label: this.item.label, resetRequest: this.previewReset,
        onZoom: (value: boolean) => { this.zoomed = value },
        onFailure: () => { this.expanded = false; this.source = '' } })
    }.width('100%').height('100%').padding(12).backgroundColor(this.surface)
  }

  build() {
    Column() {
      if (this.source) {
        Image(this.source).objectFit(ImageFit.Contain).width('100%').height(this.thumbnailHeight)
          .accessibilityText(this.item.label).accessibilityDescription('查看图片')
          .onError(() => this.source = '').onClick(() => this.expanded = true)
      } else if (this.loading) {
        LoadingProgress().width(28).height(28).accessibilityText('正在加载图片')
      } else {
        Text(this.item.label).fontSize(13).fontColor(this.color).maxLines(2)
        if (this.item.path || this.item.uri) {
          Button('重试图片', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.color, Color.Transparent, 32, 12))
            .onClick(() => this.load())
        }
      }
    }.width('100%').padding(4).backgroundColor(this.surface).borderRadius(8)
      .bindSheet($$this.expanded, this.preview(), {
        height: SheetSize.LARGE,
        backgroundColor: this.surface,
        showClose: false,
        onWillDismiss: (action: DismissSheetAction) => {
          if (this.zoomed && action.reason === DismissReason.PRESS_BACK) this.previewReset += 1
          else action.dismiss()
        } })
  }
}
