import { orcaButton } from '../theme/OrcaButtonStyle'
import { ChatVisual, ChatVisualImage } from '../orca/mobile'
import { OrcaImagePreview } from './OrcaImagePreview'

@Component
export struct OrcaChatVisual {
  @StorageProp('orcaTitleRightInset') private titleRightInset: number = 0
  @StorageProp('orcaTitleBarHeight') private titleBarHeight: number = 0
  @Prop @Watch('load') item: ChatVisual = { file: '', title: '' }
  @Prop color: string = '#F0F0F0'
  @Prop surface: string = '#1E1E1E'
  read: (file: string) => Promise<ChatVisualImage | null> = async () => null
  @State private picture?: ChatVisualImage = undefined
  @State private loading: boolean = true
  @State private fullscreen: boolean = false
  @State private previewWidth: number = 0
  private request: number = 0
  private loadedFile: string = ''

  aboutToAppear(): void { this.load() }
  aboutToDisappear(): void { this.request += 1; this.loadedFile = '' }

  private async load(): Promise<void> {
    const file = this.item.file
    if (file === this.loadedFile) return
    this.loadedFile = file
    const at = ++this.request
    this.picture = undefined
    this.fullscreen = false
    this.loading = true
    try {
      const picture = await this.read(file)
      if (at === this.request) this.picture = picture ?? undefined
    } catch {
      if (at === this.request) this.picture = undefined
    } finally { if (at === this.request) this.loading = false }
  }

  private retry(): void {
    this.loadedFile = ''
    this.load()
  }

  private fail(): void {
    this.fullscreen = false
    this.picture = undefined
  }

  @Builder
  private fullView() {
    Column() {
      Row({ space: 8 }) {
        Text(this.item.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.color)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Button('关闭').fontSize(13).height(36).onClick(() => this.fullscreen = false)
      }.width('100%').constraintSize({ minHeight: this.titleBarHeight }).padding({ left: 16, right: 12 + this.titleRightInset, top: 8, bottom: 8 })
      if (this.picture) OrcaImagePreview({ source: this.picture.uri, label: this.item.title, upscale: true,
        onFailure: () => this.fail() })
    }.width('100%').height('100%').backgroundColor(this.surface)
  }

  build() {
    Column() {
      if (this.loading) {
        Row() { LoadingProgress().width(24).height(24).color(this.color).opacity(0.6) }
          .width('100%').height(160).justifyContent(FlexAlign.Center).accessibilityText('正在加载图表')
      } else if (this.picture) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Image(this.picture.uri).width('100%').height(this.previewWidth > 0 ?
            Math.max(100, Math.min(520, this.previewWidth * this.picture.height / this.picture.width)) : 160)
            .objectFit(ImageFit.Contain).accessibilityText(this.item.title).onError(() => this.fail())
          Button('全屏').attributeModifier(orcaButton()).fontSize(12).height(30).margin(6).accessibilityText(`全屏打开${this.item.title}`)
            .onClick(() => this.fullscreen = true)
        }.width('100%').onAreaChange((_previous: Area, area: Area) => {
          const width = Number(area.width)
          if (width > 0 && width !== this.previewWidth) this.previewWidth = width
        })
      } else {
        Text('图表暂不可用').width('100%').fontSize(13).fontColor(this.color).opacity(0.65)
          .padding({ top: 6, bottom: 6 }).accessibilityDescription('点按重试').onClick(() => this.retry())
      }
    }.width('100%').backgroundColor(this.loading || this.picture ? this.surface : Color.Transparent).borderRadius(8)
      .bindContentCover($$this.fullscreen, this.fullView())
  }
}
