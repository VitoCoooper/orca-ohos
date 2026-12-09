import { orcaButton } from '../theme/OrcaButtonStyle'
import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { pasteboard } from '@kit.BasicServicesKit'
import { BotDestination, BotSettingsSession, BotWebhook, BotWebhookCall } from '../orca/mobile'
import { OrcaTheme, ORCA_DARK_THEME } from '../theme/OrcaTheme'

@Component
export struct OrcaBotWebhooks {
  session?: BotSettingsSession
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('back') backRequest: number = 0
  @Prop foreground: boolean = true
  onExit: () => void = () => {}
  onChat: (destination: BotDestination) => void = () => {}
  @State private hooks: BotWebhook[] = []
  @State private picked: string = ''
  @State private calls: BotWebhookCall[] = []
  @State private showAllCalls: boolean = false
  @State private menuOpen: boolean = false
  @State private busy: boolean = false
  @State private message: string = ''
  @State private keyStep: string = ''
  @State private adapter: string = 'standard'
  @State private generate: boolean = false
  @State private stopOldKey: boolean = false
  @State private secretReady: boolean = false
  private secret: string = ''
  private generatedSecret: string = ''
  private visible: boolean = false
  private timer: number = -1

  aboutToAppear(): void {
    this.visible = true
    this.refresh()
    this.timer = setInterval(() => { if (this.foreground && !this.keyStep) this.refresh(false) }, 30000)
  }

  aboutToDisappear(): void { this.visible = false; clearInterval(this.timer); this.secret = ''; this.generatedSecret = '' }

  private back(): void {
    if (this.busy) return
    if (this.keyStep) { this.closeKeyStep(); return }
    if (this.picked) {
      this.picked = ''
      this.calls = []
      this.showAllCalls = false
      this.message = ''
    } else this.onExit()
  }

  private async refresh(showError: boolean = true, keepMessage: boolean = false): Promise<void> {
    const session = this.session
    if (!session || !this.visible || this.busy) return
    this.busy = true
    if (showError && !keepMessage) this.message = ''
    try {
      const hooks = await session.webhooks()
      if (!this.visible) return
      this.hooks = hooks
      if (this.picked && hooks.some((hook: BotWebhook) => hook.id === this.picked)) {
        const rows = await session.webhookCalls(this.picked)
        if (this.visible) this.calls = rows
      } else if (this.picked) {
        this.picked = ''
        this.calls = []
        this.showAllCalls = false
      }
    } catch (error) { if (showError && this.visible) this.message = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async draft(hookId: string): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.message = ''
    try {
      const target = await this.session.webhookDraft(hookId)
      if (this.visible) this.onChat(target)
    } catch (error) { if (this.visible) this.message = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private async act(hook: BotWebhook, action: string): Promise<void> {
    if (!this.session || this.busy || !hook.online || this.picked !== hook.id) return
    this.busy = true
    this.message = ''
    try {
      const notice = await this.session.webhookAction(hook.id, action, hook.state, hook.deletesAutomation)
      if (this.visible) {
        this.message = notice || (action === 'sample' ? '已发送示例调用' : action === 'delete' ? '已删除' : hook.state === 'live' ? '已暂停' : '已恢复')
        this.busy = false
        await this.refresh(true, true)
      }
    } catch (error) { if (this.visible) this.message = (error as Error).message }
    finally { if (this.visible) this.busy = false }
  }

  private confirmDelete(hook: BotWebhook): void {
    showOrcaAlertDialog(this.getUIContext(), { title: `删除「${hook.title}」的 Webhook？`,
      message: hook.deletesAutomation ? '关联的自动化和运行记录也会删除。链接将失效，等待中的调用将取消。' : '链接将失效，等待中的调用将取消。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: hook.deletesAutomation ? '一并删除' : '删除 Webhook', action: () => this.act(hook, 'delete') } })
  }

  private closeKeyStep(): void {
    this.secret = ''
    this.generatedSecret = ''
    this.secretReady = false
    this.keyStep = ''
  }

  private async copy(hook: BotWebhook, what: string): Promise<void> {
    if (!this.session || this.busy || !hook.online) return
    this.busy = true
    try {
      const copied = await this.session.copyWebhookKey(hook.id, hook.keyGeneration, what,
        () => this.visible && this.foreground && this.picked === hook.id)
      if (this.visible && copied) this.message = '已复制'
    } catch { if (this.visible) this.message = '无法复制，请刷新后重试。' }
    finally { if (this.visible) this.busy = false }
  }

  private async rotateKey(hook: BotWebhook): Promise<void> {
    if (!this.session || this.busy || !hook.online) return
    this.busy = true
    try {
      await this.session.rotateWebhookKey(hook.id, hook.keyGeneration, this.stopOldKey)
      if (!this.visible) return
      this.keyStep = ''
      this.message = '密钥已轮换。请复制新链接。'
      this.busy = false
      await this.refresh(true, true)
    } catch { if (this.visible) this.message = '轮换结果未确认，请刷新核对。' }
    finally { if (this.visible) this.busy = false }
  }

  private async saveSecret(hook: BotWebhook): Promise<void> {
    if (!this.session || this.busy || !hook.online) return
    const generate = this.adapter === 'github' || (this.adapter === 'standard' && this.generate)
    if (!generate && !this.secret.trim()) { this.message = '请输入签名密钥。'; return }
    this.busy = true
    try {
      const secret = await this.session.setWebhookSecret(hook.id, hook.keyGeneration, this.adapter, generate ? null : this.secret.trim())
      if (!this.visible) return
      this.secret = ''
      this.generatedSecret = generate ? secret : ''
      this.secretReady = generate && !!secret
      if (!generate) { this.closeKeyStep(); this.message = '签名密钥已保存。' }
      this.busy = false
      if (!generate) await this.refresh(true, true)
    } catch { if (this.visible) this.message = '签名密钥保存结果未确认，请刷新核对。' }
    finally { if (this.visible) this.busy = false }
  }

  private async copyGenerated(): Promise<void> {
    if (!this.generatedSecret || !this.foreground || this.busy) return
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.generatedSecret))
      if (this.visible) this.message = '已复制签名密钥'
    } catch { if (this.visible) this.message = '无法复制，请重试。' }
  }

  @Builder
  private keys(hook: BotWebhook) {
    if (this.secretReady) {
      Text('签名密钥已生成').fontSize(18).fontColor(this.theme.textPrimary)
      Text('复制后把密钥填到发送方。').fontSize(13).fontColor(this.theme.textSecondary)
      Button('复制签名密钥').attributeModifier(orcaButton()).onClick(() => this.copyGenerated())
      Button('完成').attributeModifier(orcaButton('primary')).onClick(() => { this.closeKeyStep(); this.refresh() })
    } else if (this.keyStep === 'rotate') {
      Text('轮换密钥').fontSize(18).fontColor(this.theme.textPrimary)
      Toggle({ type: ToggleType.Switch, isOn: this.stopOldKey }).enabled(!this.busy).onChange((on: boolean) => this.stopOldKey = on)
      Text(this.stopOldKey ? '旧密钥立即失效，等待中的调用会取消。' : '旧密钥保留 24 小时。').fontColor(this.theme.textSecondary)
      Button('轮换').attributeModifier(orcaButton()).enabled(!this.busy && hook.online).onClick(() => this.rotateKey(hook))
    } else {
      Text('发送方').fontSize(14).fontColor(this.theme.textSecondary)
      Select([{ value: 'Standard Webhooks' }, { value: 'GitHub' }, { value: 'Sentry' }, { value: 'Linear' },
        { value: 'PagerDuty' }, { value: 'Stripe' }])
        .selected(['standard', 'github', 'sentry', 'linear', 'pagerduty', 'stripe'].indexOf(this.adapter)).enabled(!this.busy)
        .onSelect((index: number) => { this.adapter = ['standard', 'github', 'sentry', 'linear', 'pagerduty', 'stripe'][index]; this.secret = '' })
      if (this.adapter === 'standard') {
        Text('生成签名密钥').fontSize(13).fontColor(this.theme.textSecondary)
        Toggle({ type: ToggleType.Switch, isOn: this.generate }).enabled(!this.busy).onChange((on: boolean) => this.generate = on)
      }
      if (this.adapter === 'github' || (this.adapter === 'standard' && this.generate)) {
        Button('生成').attributeModifier(orcaButton()).enabled(!this.busy && hook.online).onClick(() => this.saveSecret(hook))
      } else {
        TextInput({ placeholder: '粘贴发送方的签名密钥' }).type(InputType.Password).enabled(!this.busy)
          .onChange((value: string) => this.secret = value)
        Button('保存').attributeModifier(orcaButton('primary')).enabled(!this.busy && hook.online).onClick(() => this.saveSecret(hook))
      }
    }
  }

  private stateLabel(state: string): string {
    switch (state) {
      case 'live': return '已启用'
      case 'paused': return '已暂停'
      case 'orphaned': return '未关联自动化'
      default: return '等待启用'
    }
  }

  @Builder
  private hookMenu(hook: BotWebhook) {
    Menu() {
      MenuItem({ content: '发送示例调用', labelInfo: '会实际运行自动化' })
        .enabled(!this.busy && hook.online && hook.state === 'live').onClick(() => this.act(hook, 'sample'))
      MenuItem({ content: hook.state === 'paused' ? '恢复' : '暂停' })
        .enabled(!this.busy && hook.online && (hook.state === 'live' || hook.state === 'paused'))
        .onClick(() => this.act(hook, 'pause'))
      MenuItem({ content: '轮换密钥…' }).enabled(!this.busy && hook.online).onClick(() => {
        this.stopOldKey = false
        this.keyStep = 'rotate'
      })
      MenuItem({ content: hook.adapter ? '更换签名密钥…' : '添加签名密钥…' }).enabled(!this.busy && hook.online).onClick(() => {
        this.adapter = hook.adapter || 'standard'
        this.generate = false
        this.keyStep = 'secret'
      })
      MenuItem({ content: '删除 Webhook…' }).enabled(!this.busy && hook.online).onClick(() => this.confirmDelete(hook))
    }
  }

  @Builder
  private detail(hook: BotWebhook) {
    Text(hook.title).fontSize(20).fontColor(this.theme.textPrimary)
    Text(`${this.stateLabel(hook.state)}${hook.online ? '' : ' · 电脑离线'}`).fontColor(this.theme.textSecondary)
    if (hook.adapter) Text(`检查 · ${hook.adapter}`).fontColor(this.theme.textSecondary).fontSize(13)
    Text(hook.detail).fontColor(this.theme.textSecondary).fontSize(13)
    if (hook.filters) Text(`仅当 · ${hook.filters}`).fontColor(this.theme.textSecondary).fontSize(13)
    if (hook.picks.length) Text(`传入字段 · ${hook.picks.join('、')}`).fontColor(this.theme.textSecondary).fontSize(13)
    Button('复制 URL').attributeModifier(orcaButton()).enabled(!this.busy && hook.online).onClick(() => this.copy(hook, 'url'))
    Button('在聊天中编辑').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.draft(hook.id))
    if (hook.state === 'paused') Button('恢复').attributeModifier(orcaButton())
      .enabled(!this.busy && hook.online).onClick(() => this.act(hook, 'pause'))
    Row({ space: 8 }) {
      Text(`最近调用${hook.pending ? ` · ${hook.pending} 条等待处理` : ''}`).fontColor(this.theme.textPrimary).layoutWeight(1)
      if (this.calls.length > 5) Button(this.showAllCalls ? '收起' : '显示全部').attributeModifier(orcaButton()).fontSize(13)
        .onClick(() => this.showAllCalls = !this.showAllCalls)
    }.width('100%')
    if (!this.calls.length && !this.busy) Text('暂无调用').fontColor(this.theme.textSecondary).fontSize(13)
    ForEach(this.showAllCalls ? this.calls : this.calls.slice(0, 5), (row: BotWebhookCall) => {
      Text(`${row.title} · ${row.detail} · ${new Date(row.at).toLocaleString()}`).fontSize(13).fontColor(this.theme.textSecondary)
    }, (row: BotWebhookCall) => JSON.stringify([row.id, row.detail]))
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button('返回').attributeModifier(orcaButton()).onClick(() => this.back())
        Text('Webhooks').fontSize(18).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (!this.keyStep && this.hooks.find((hook: BotWebhook) => hook.id === this.picked)) {
          Button('⋯').attributeModifier(orcaButton()).accessibilityText('更多操作').onClick(() => this.menuOpen = true)
            .bindMenu(this.menuOpen, this.hookMenu(this.hooks.find((hook: BotWebhook) => hook.id === this.picked)!),
              { onDisappear: () => this.menuOpen = false })
        } else if (!this.keyStep) Button('刷新').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.refresh())
      }.width('100%').padding(14)
      Scroll() {
        Column({ space: 10 }) {
          if (this.picked) {
            if (this.hooks.find((hook: BotWebhook) => hook.id === this.picked)) {
              if (this.keyStep) this.keys(this.hooks.find((hook: BotWebhook) => hook.id === this.picked)!)
              else this.detail(this.hooks.find((hook: BotWebhook) => hook.id === this.picked)!)
            }
          } else {
            ForEach(this.hooks, (hook: BotWebhook) => {
              Column({ space: 4 }) {
                Text(hook.title).fontColor(this.theme.textPrimary).fontSize(16)
                Text(`${this.stateLabel(hook.state)} · ${hook.detail} · ${hook.lastAt ? new Date(hook.lastAt).toLocaleString() : '暂无调用'}`)
                  .fontColor(this.theme.textSecondary).fontSize(13)
              }.alignItems(HorizontalAlign.Start).width('100%').padding(12).backgroundColor(this.theme.bgPanel).borderRadius(12)
                .enabled(!this.busy).onClick(() => { this.picked = hook.id; this.refresh() })
            }, (hook: BotWebhook) => JSON.stringify([hook.id, hook.state, hook.lastAt, hook.detail]))
            Button('在聊天中添加').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.draft(''))
          }
          if (this.busy) LoadingProgress().width(24).height(24)
          if (this.message) Text(this.message).fontSize(13).fontColor(this.theme.textSecondary)
        }.alignItems(HorizontalAlign.Start).width('100%').padding(14)
      }.width('100%').layoutWeight(1).align(Alignment.TopStart)
    }.width('100%').layoutWeight(1)
  }
}
