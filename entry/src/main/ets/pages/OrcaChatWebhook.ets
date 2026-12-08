import { ChatWebhookCard } from '../orca/mobile'

@Component
export struct OrcaChatWebhook {
  @Prop @Watch('load') hookId: string = ''
  @Prop color: string = '#F0F0F0'
  @Prop surface: string = '#1E1E1E'
  readCard: (hookId: string) => Promise<ChatWebhookCard | null> = async () => null
  copyUrl: (hookId: string, wanted: () => boolean) => Promise<boolean> = async () => false
  @State private card?: ChatWebhookCard = undefined
  @State private loading: boolean = true
  @State private copying: boolean = false
  @State private copyLabel: string = '复制 URL'
  private request: number = 0

  aboutToAppear(): void { this.load() }
  aboutToDisappear(): void { this.request += 1 }

  private async load(): Promise<void> {
    const at = ++this.request
    this.loading = true
    this.copying = false
    this.copyLabel = '复制 URL'
    this.card = undefined
    try {
      const card = await this.readCard(this.hookId)
      if (at === this.request) this.card = card ?? undefined
    } catch {
      if (at === this.request) this.card = undefined
    } finally { if (at === this.request) this.loading = false }
  }

  private async copy(): Promise<void> {
    if (!this.card?.canCopy || this.copying) return
    const at = this.request
    this.copying = true
    try {
      const copied = await this.copyUrl(this.hookId, () => at === this.request)
      if (at === this.request) this.copyLabel = copied ? '已复制' : '重试复制'
    } catch {
      if (at === this.request) this.copyLabel = '重试复制'
    } finally { if (at === this.request) this.copying = false }
  }

  private status(card: ChatWebhookCard): string {
    if (card.state === 'paused') return '已暂停'
    if (card.state === 'orphaned') return '未连接'
    if (card.state === 'pending') return '正在设置'
    return card.lastAt ? `上次调用 ${new Date(card.lastAt).toLocaleString()}` : '暂无调用'
  }

  build() {
    if (this.loading || this.card?.canCopy) {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text('Webhook').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.color).layoutWeight(1)
          if (this.loading) LoadingProgress().width(18).height(18).color(this.color)
          else if (this.card) Text(this.status(this.card)).fontSize(12).fontColor(this.color).opacity(0.7)
        }.width('100%')
        if (this.card?.canCopy) {
          Text(`触发「${this.card.title}」`).fontSize(14).fontColor(this.color)
          Button(this.copyLabel).fontSize(13).height(32).enabled(!this.copying).onClick(() => this.copy())
        }
      }.width('100%').padding(10).backgroundColor(this.surface).borderRadius(8).alignItems(HorizontalAlign.Start)
    } else {
      Text(this.card?.botName ? `在 ${this.card.botName} 的聊天或连接器中复制 Webhook URL。` : '在所属 Bot 的连接器中复制 Webhook URL。')
        .width('100%').fontColor(this.color).fontSize(14)
    }
  }
}
