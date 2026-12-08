import { ChatVisualImage, ChatWebhookCard, MarkdownBlock, MarkdownSpan, MarkdownTable, MarkdownTableCell, MarkdownTableRow, markdownBlocks } from '../orca/mobile'
import { OrcaChatImage } from './OrcaChatImage'
import { OrcaChatVisual } from './OrcaChatVisual'
import { OrcaChatWebhook } from './OrcaChatWebhook'
import { ORCA_DARK_THEME, ORCA_LIGHT_THEME, OrcaTheme } from '../theme/OrcaTheme'

@Component
export struct OrcaMarkdown {
  @Prop @Watch('readContent') content: string = ''
  @Prop chat: boolean = false
  @Prop @Watch('readContent') visuals: boolean = false
  @Prop @Watch('readContent') fileRevision: string = ''
  @Prop color: string = '#F0F0F0'
  @Prop surface: string = '#1E1E1E'
  @Prop fontSize: number = 14
  @Prop fontFace: string = 'sans-serif'
  @Prop lineHeight: number = 21
  onLink: (value: string) => void = () => {}
  checkFile?: (location: string) => Promise<string>
  onFile?: (location: string) => void
  readImage: (path: string) => Promise<string> = async () => ''
  readVisual: (file: string) => Promise<ChatVisualImage | null> = async () => null
  readWebhookCard: (hookId: string) => Promise<ChatWebhookCard | null> = async () => null
  copyWebhookCard: (hookId: string, wanted: () => boolean) => Promise<boolean> = async () => false
  actOnImage?: (uri: string, operation: string, isCurrent: () => boolean) => Promise<boolean>
  @State private blocks: MarkdownBlock[] = []
  @State private contentWidth: number = 0
  private readSerial: number = 0

  aboutToAppear(): void { this.readContent() }
  aboutToDisappear(): void { this.readSerial += 1 }

  private readContent(): void {
    const serial = ++this.readSerial
    const check = this.checkFile
    const paths = new Set<string>()
    const content = this.content
    try {
      this.blocks = markdownBlocks(content, this.chat, this.visuals, check ? (path: string) => {
        if (paths.size < 128) paths.add(path)
        return false
      } : undefined)
      if (!check || !paths.size || !this.fileRevision) return
      void Promise.all(Array.from(paths).map(async (path: string): Promise<string> => {
        return (await check(path).catch(() => '')) ? path : ''
      })).then((accepted: string[]) => {
        if (this.readSerial !== serial || !accepted.some((path) => !!path)) return
        const confirmed = new Set(accepted.filter((path) => !!path))
        this.blocks = markdownBlocks(content, this.chat, this.visuals, (path: string) => confirmed.has(path))
      }).catch(() => {})
    }
    catch { this.blocks = [] }
  }

  private tableTheme(): OrcaTheme {
    return this.color === ORCA_LIGHT_THEME.textPrimary ? ORCA_LIGHT_THEME : ORCA_DARK_THEME
  }

  @Builder
  phrase(run: MarkdownSpan, size: number, heading: boolean) {
    Span(run.text).fontSize(size).fontFamily(run.style === 'code' ? 'monospace' : this.fontFace)
      .fontColor(run.url || run.file ? '#558AFE' : this.color)
      .fontWeight(heading || run.style === 'strong' ? FontWeight.Medium : FontWeight.Normal)
      .fontStyle(run.style === 'emphasis' ? FontStyle.Italic : FontStyle.Normal)
      .decoration({ type: run.url || run.file ? TextDecorationType.Underline : run.style === 'delete' ? TextDecorationType.LineThrough : TextDecorationType.None })
      .onClick(() => { if (run.url) this.onLink(run.url); else if (run.file) this.onFile?.(run.file) })
  }

  @Builder
  private tableView(table: MarkdownTable) {
    Scroll() {
      Column() {
        ForEach(table.rows, (row: MarkdownTableRow, rowIndex: number) => {
          Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Stretch }) {
            ForEach(row.cells, (cell: MarkdownTableCell, index: number) => {
              Text() {
                ForEach(cell.runs, (run: MarkdownSpan) => this.phrase(run, this.fontSize * 12 / 14, rowIndex === 0))
              }.width(this.tableColumnWidth(table, index)).fontSize(this.fontSize * 12 / 14)
                .lineHeight(this.lineHeight * 17 / 21).fontColor(this.color).fontFamily(this.fontFace)
                .textAlign(table.align[index] === 'right' ? TextAlign.End : table.align[index] === 'center' ? TextAlign.Center : TextAlign.Start)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 }).copyOption(CopyOptions.LocalDevice)
                .backgroundColor(rowIndex === 0 ? this.tableTheme().bgRaised : this.surface)
                .border({ width: { right: 1, bottom: 1 }, color: this.tableTheme().borderSubtle }).flexShrink(0)
            }, (_cell: MarkdownTableCell, index: number) => String(index))
          }.width(Math.max(this.contentWidth - 1, this.tableNaturalWidth(table)))
        }, (_row: MarkdownTableRow, index: number) => String(index))
      }.backgroundColor(this.surface).border({ width: { left: 1, top: 1 }, color: this.tableTheme().borderSubtle })
        .borderRadius(8).clip(true)
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.TopStart).width('100%')
  }

  private tableColumnWidth(table: MarkdownTable, index: number): number {
    return table.widths[index] * this.fontSize / 14 + Math.max(0, this.contentWidth - this.tableNaturalWidth(table) - 1) / table.widths.length
  }

  private tableNaturalWidth(table: MarkdownTable): number {
    return table.widths.reduce((sum: number, width: number) => sum + width, 0) * this.fontSize / 14
  }

  @Builder
  blockView(block: MarkdownBlock) {
    if (block.kind === 'line') {
      Divider().color(this.surface).margin({ top: 4, bottom: 4 })
    } else if (block.table) {
      this.tableView(block.table)
    } else if (block.visual) {
      OrcaChatVisual({ item: block.visual, color: this.color, surface: this.surface, read: this.readVisual })
    } else if (block.webhook) {
      OrcaChatWebhook({ hookId: block.webhook, color: this.color, surface: this.surface,
        readCard: this.readWebhookCard, copyUrl: this.copyWebhookCard })
    } else if (block.image) {
      OrcaChatImage({ item: block.image, color: this.color, surface: this.surface, readImage: this.readImage, actOnImage: this.actOnImage })
    } else if (block.kind === 'code') {
      Column({ space: 4 }) {
        if (block.label) Text(block.label).fontSize(11).fontColor(this.color).opacity(0.65)
        Scroll() {
          Text(block.runs[0]?.text ?? '').fontFamily('monospace').fontSize(this.fontSize - 1)
            .fontColor(this.color).copyOption(CopyOptions.LocalDevice)
        }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      }.width('100%').padding(10).alignItems(HorizontalAlign.Start).borderRadius(8).backgroundColor(this.surface)
    } else {
      Text() {
        if (block.label) Span(block.label).fontColor(this.color)
        ForEach(block.runs, (run: MarkdownSpan) => {
          this.phrase(run, block.kind === 'heading' ? this.fontSize + 3 : this.fontSize, block.kind === 'heading')
        })
      }.width('100%').fontSize(this.fontSize).lineHeight(block.kind === 'heading' ? this.lineHeight + 6 : this.lineHeight)
        .padding({ left: block.depth * 8 }).copyOption(CopyOptions.LocalDevice)
    }
  }

  build() {
    Column({ space: 7 }) {
      ForEach(this.blocks, (block: MarkdownBlock) => { this.blockView(block) }, (block: MarkdownBlock) => `${block.id}:${block.visual?.file ?? block.webhook ?? block.kind}`)
      if (!this.blocks.length) Text(this.content).fontSize(this.fontSize).fontColor(this.color).copyOption(CopyOptions.LocalDevice)
    }.width('100%').alignItems(HorizontalAlign.Start)
      .onAreaChange((_before: Area, after: Area) => {
        const measured = Number(after.width)
        if (measured > 0 && measured !== this.contentWidth) this.contentWidth = measured
      })
  }
}
