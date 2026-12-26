import { common } from '@kit.AbilityKit'
import { util } from '@kit.ArkTS'
import { OrcaTerminalKeys } from './OrcaTerminalKeys'
import { checkHarmonyUpdate, sendTestNotification, loadPendingHostCredentialCleanup, retryPendingHostCredentialCleanup, subscribePendingHostCredentialCleanup, desktopRevision, desktopVersion, settingsLocale, LanguageOption, MobileSettings, PairedHost, VoiceModel, VoiceSetup } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'

interface ChoiceOption {
  value: string
  label: string
  subtitle?: string
}

export interface DiagnosticCheck {
  label: string
  status: string
  detail: string
}

interface TroubleshootIssue {
  id: string
  title: string
  steps: string[]
}

@Component
export struct OrcaSettings {
  @Prop labels: Record<string, string> = {}
  @Prop settings?: MobileSettings = undefined
  @Prop fit: string = ''
  @Prop hostFitLabels: Record<string, string> = {}
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop voice?: VoiceSetup = undefined
  @Prop voiceBusy: boolean = false
  @Prop log: string = ''
  @Prop connection: string = ''
  @Prop version: string = ''
  @Prop appVersion: string = ''
  @Prop hasDesktop: boolean = false
  @Prop hostName: string = ''
  @Prop hosts: PairedHost[] = []
  @Prop notificationAllowed: boolean = true
  @Prop notificationChecked: boolean = false
  @Prop linkError: boolean = false
  @Prop diagnosticStatus: string = 'idle'
  @Prop diagnosticChecks: DiagnosticCheck[] = []
  @Prop @Watch('sectionChanged') section: string = ''
  @Prop settingsHost: string = ''
  @Prop hostConnections: Record<string, string> = {}
  @Prop pausedHosts: string[] = []
  onHostAction: (id: string, action: string) => void = () => {}
  @State private cleanupNote: string = ''
  @State private cleaning: boolean = false
  @State private testing: boolean = false
  @State private testResult: string = ''
  @State private checking: boolean = false
  @State private updateResult: string = ''
  @State private newVersion: string = ''
  private stopCleanup?: () => void
  private cleanupEpoch: number = 0
  private scroll: Scroller = new Scroller()

  aboutToAppear(): void {
    this.stopCleanup = subscribePendingHostCredentialCleanup(() => { void this.refreshCleanup() })
    void this.refreshCleanup()
  }

  aboutToDisappear(): void {
    this.cleanupEpoch++
    this.stopCleanup?.()
  }

  private label(text: string): string {
    return this.labels[text] ?? text
  }

  private sectionChanged(): void {
    this.scroll.scrollEdge(Edge.Top)
    this.testResult = ''
  }

  private async refreshCleanup(retry: boolean = false): Promise<void> {
    if (this.cleaning) return
    const epoch = ++this.cleanupEpoch
    this.cleaning = retry
    try {
      if (retry) await retryPendingHostCredentialCleanup()
      const state = await loadPendingHostCredentialCleanup()
      if (epoch !== this.cleanupEpoch) return
      this.cleanupNote = state.storageUnreadable ? '无法确认配对凭据清理状态。' :
        state.ids.length ? `还有 ${state.ids.length} 台已移除电脑的配对凭据待清理。` : ''
    } catch {
      if (epoch === this.cleanupEpoch) this.cleanupNote = '无法确认配对凭据清理状态。'
    } finally { if (epoch === this.cleanupEpoch) this.cleaning = false }
  }

  private async testNotification(): Promise<void> {
    if (this.testing) return
    this.testing = true
    try {
      this.testResult = await sendTestNotification() ? '已发送，请查看系统通知中心。' : '请先在系统设置中允许通知。'
    } catch { this.testResult = '测试通知发送失败，请检查系统通知设置。' }
    finally { this.testing = false }
  }

  private async checkUpdate(): Promise<void> {
    if (this.checking) return
    this.checking = true
    this.updateResult = ''
    try {
      this.newVersion = await checkHarmonyUpdate(this.appVersion)
      this.updateResult = this.newVersion ? `发现新版本 ${this.newVersion}` : '当前已是最新版本'
    } catch { this.updateResult = '暂时无法检查更新，可前往发布页查看。' }
    finally { this.checking = false }
  }
  onSelectSection: (section: string) => void = () => {}
  onChange: (key: string, value: string) => void = () => {}
  onSaveTerminalKeys: (value: string) => Promise<boolean> = async () => false
  onDesktopEdit: () => void = () => {}
  onReconnect: () => void = () => {}
  onFit: (value: string) => void = () => {}
  onPickHostFit: (hostId: string) => void = () => {}
  onVoiceLoad: () => void = () => {}
  onVoiceMode: (mode: string) => void = () => {}
  onVoiceModel: (action: string, model: string) => void = () => {}
  onOpenNotificationSettings: () => void = () => {}
  onRunDiagnostics: () => void = () => {}
  onReadLog: () => void = () => {}
  onCopyLog: () => void = () => {}
  onLink: (url: string) => void = () => {}
  @State private licenseFiles: string[] = []
  @State private licenseText: string = ''
  @State private licenseLoadedFor: string = ''
  @State private licenseError: string = ''

  private languageName(): string {
    const language = this.settings?.language
    return this.settings?.locales.find((item: LanguageOption) => item.value === language)?.label ?? this.systemLanguage()
  }

  private systemLanguage(): string {
    const locale = settingsLocale('system')
    const name = this.settings?.locales.find((item: LanguageOption) => item.value === locale)?.label ?? locale
    return (this.labels['systemWithCurrent'] ?? '系统（{{language}}）').replace('{{language}}', name)
  }

  private appearanceLabel(): string {
    switch (this.settings?.appearance) {
      case 'light': return '浅色'
      case 'dark': return '深色'
      default: return '跟随系统'
    }
  }

  private notificationSummary(): string {
    if (this.settings?.notifications && this.notificationChecked && !this.notificationAllowed) return '系统已禁用'
    return this.settings?.notifications && (!this.notificationChecked || this.notificationAllowed) ? '已开启' : '未开启'
  }

  private voiceSummary(): string {
    if (!this.voice) return ''
    return this.voice.enabled ? '已开启' : '未开启'
  }

  private browserLabel(): string {
    switch (this.settings?.browser) {
      case 'orca-browser': return 'Orca 浏览器'
      case 'phone-browser': return '手机浏览器'
      default: return '每次询问'
    }
  }

  private resolveTerminalFontWeight(): FontWeight {
    const weight = this.settings?.terminalFont.weight ?? 400
    if (weight >= 500) return FontWeight.Medium
    if (weight <= 300) return FontWeight.Lighter
    return FontWeight.Normal
  }

  private resolveChatFontFamily(): string {
    if (this.settings?.chat.font === 'mono') return 'monospace'
    if (this.settings?.chat.font === 'serif') return 'serif'
    return 'sans-serif'
  }

  private resolveChatLineHeight(): number {
    const mode = this.settings?.chat.lineSpacing ?? 'default'
    const size = this.settings?.chat.size ?? 14
    const factor = mode === 'compact' ? 1.25 : mode === 'relaxed' ? 1.7 : 1.5
    return Math.round(size * factor)
  }

  private isChatTextCustomized(): boolean {
    if (!this.settings) return false
    if (this.settings.chatCustom) return true
    return this.settings.chat.size !== 14 ||
      this.settings.chat.font !== 'system' ||
      this.settings.chat.lineSpacing !== 'default'
  }

  private currentDictationMode(): string {
    if (this.voice?.dictationMode === 'hold') return 'hold'
    if (this.voice?.dictationHoldToRecord !== undefined) {
      return this.voice.dictationHoldToRecord === false ? 'toggle' : 'auto'
    }
    return 'toggle'
  }

  private dictationModeOptions(): ChoiceOption[] {
    const toggle: ChoiceOption = { value: 'toggle', label: '点击切换', subtitle: '点一下开始，再点一下停止' }
    const hold: ChoiceOption = { value: 'hold', label: '按住说话', subtitle: '按住期间录音，松开结束' }
    if (this.voice?.dictationHoldToRecord !== undefined) {
      const auto: ChoiceOption = { value: 'auto', label: '自动', subtitle: '手机点按启停；电脑端按住快捷键' }
      return [auto, hold, toggle]
    }
    return [toggle, hold]
  }

  private dictationEngineOptions(): ChoiceOption[] {
    const supported = this.settings?.nativeSpeechAvailable === true
    return [
      {
        value: 'auto',
        label: '自动',
        subtitle: supported ? '优先使用本机离线识别，不可用时回退到电脑' : '当前设备不支持系统离线识别，将使用电脑端'
      },
      {
        value: 'phone',
        label: '本机离线（中文）',
        subtitle: supported ? '使用鸿蒙系统 CoreSpeechKit，无需联网和电脑模型' : '当前设备不支持系统离线语音识别'
      },
      {
        value: 'computer',
        label: '电脑端',
        subtitle: '录音上传至当前电脑，使用电脑配置的语音模型'
      }
    ]
  }

  private dictationEngineFooter(): string {
    return this.settings?.nativeSpeechAvailable === true
      ? '本机离线识别使用鸿蒙系统能力，不增加安装包体积，支持中文实时转写（单次最长 58 秒）。'
      : '当前设备未检测到系统离线语音识别能力，可连接电脑后使用桌面语音转写模型。'
  }

  private readRadioSelected(key: string): string {
    const settings = this.settings
    if (!settings) return ''
    switch (key) {
      case 'terminal-font': return settings.terminalFont.font
      case 'terminal-weight': return String(settings.terminalFont.weight)
      case 'terminal-lineHeight': return String(settings.terminalFont.lineHeight)
      case 'echoMode': return settings.echoMode
      case 'echoStyle': return settings.echoStyle
      case 'chat-font': return settings.chat.font
      case 'chat-lineSpacing': return settings.chat.lineSpacing
      case 'appearance': return settings.appearance
      case 'usageDisplay': return settings.usageDisplay
      case 'language': return settings.language
      case 'dictationEngine': return settings.dictationEngine ?? 'auto'
      case 'browser': return settings.browser
      case 'voiceMode': return this.currentDictationMode()
      case 'fit': return this.fit
      default: return ''
    }
  }

  private modelStatusLabel(model: VoiceModel): string {
    if (model.status === 'downloading') return '下载中…'
    if (model.status === 'extracting') return '解压中…'
    if (model.status === 'ready') return model.provider === 'local' ? '已下载到电脑' : '云端模型'
    if (model.provider === 'local') return '未下载'
    return ''
  }

  private endpointPorts(): string[] {
    const ports: string[] = []
    for (const host of this.hosts) {
      let port = ''
      const raw = host.endpoint || ''
      const match = /^wss?:\/\/(?:\[[^\]]+\]|[^:/?#]+):(\d+)/i.exec(raw)
      if (match) port = match[1]
      else if (raw.startsWith('wss://')) port = '443'
      else if (raw.startsWith('ws://')) port = '80'
      else port = '6768'
      if (port && !ports.includes(port)) ports.push(port)
    }
    return ports.length > 0 ? ports : ['6768']
  }

  private commonIssues(): TroubleshootIssue[] {
    const firewallIssues: TroubleshootIssue[] = this.endpointPorts().map((port): TroubleshootIssue => ({
      id: `firewall-${port}`,
      title: (this.labels['firewallIssue'] ?? '端口 {{port}} 被拦截').replace('{{port}}', port),
      steps: [
        'macOS：系统设置 → 网络 → 防火墙，允许 Orca 通过',
        'Windows：Defender 防火墙 → 允许应用，允许 Orca 通过专用网络',
        (this.labels['linuxFirewall'] ?? 'Linux：执行 sudo ufw allow {{port}}。').replace('{{port}}', port),
        '公司或学校网络可能阻止 P2P 连接，请尝试使用个人热点'
      ]
    }))
    return [
      {
        id: 'wifi',
        title: '不在同一 Wi-Fi 下',
        steps: [
          '两台设备必须处于同一 LAN（通过 Tailscale 连接时除外）',
          '以太网和 WiFi 必须位于同一子网',
          '尝试在两台设备上重新连接 WiFi'
        ]
      },
      ...firewallIssues,
      {
        id: 'desktop',
        title: '电脑上未运行 Orca',
        steps: [
          '桌面上的 Orca 必须保持运行才能接受连接',
          '尝试重启 Orca，移动端连接服务会随应用启动',
          '更新后可能需要重新扫描二维码配对'
        ]
      },
      {
        id: 'timeout',
        title: '连接超时',
        steps: [
          '检查手机的 WiFi 信号强度',
          '返回主机列表，点按要连接的主机以重试',
          '如果持续超时，请重启手机端和桌面端应用'
        ]
      },
      {
        id: 'tailscale',
        title: 'Tailscale 无法连接到它',
        steps: [
          '100.x.x.x 或 *.ts.net 等主机地址通过 Tailscale 连接，请保持 Tailscale 开启',
          '系统可能静默挂起隧道：在 Tailscale 应用内关闭再重新开启。',
          '确认桌面未休眠，并在 tailnet 中显示为已连接',
          '请更新 Tailscale 应用，近期版本修复了重新连接时的问题'
        ]
      },
      {
        id: 'vpn',
        title: '开启了其他 VPN',
        steps: [
          'Tailscale 以外的 VPN 可能会将本地流量经由远程服务器转发',
          '关闭该 VPN，或启用分流功能／“允许 LAN”选项'
        ]
      },
      {
        id: 'notifications',
        title: '收不到通知',
        steps: [
          '检查系统设置是否允许 Orca 发送通知，并确认专注模式或勿扰模式已关闭',
          '尝试切换到蜂窝网络或其他 Wi-Fi 网络。如果切换后能收到通知，则原网络可能导致通知延迟'
        ]
      }
    ]
  }

  private diagnosticSummary(): string {
    if (this.diagnosticStatus !== 'done') return '连接检查'
    const fails = this.diagnosticChecks.filter((check) => check.status !== 'pass').length
    if (fails === 0) return '一切正常'
    return (this.labels[fails === 1 ? 'problems_one' : 'problems_other'] ?? '{{count}} 个问题').replace('{{count}}', String(fails))
  }

  private diagnosticStatusColor(status: string): string {
    if (status === 'pass') return this.theme.statusGreen
    if (status === 'fail') return this.theme.statusRed
    return this.theme.statusAmber
  }

  private diagnosticStatusIcon(status: string): Resource {
    if (status === 'pass') return $r('sys.symbol.checkmark_circle')
    if (status === 'fail') return $r('sys.symbol.xmark_circle')
    return $r('sys.symbol.warning')
  }

  private ensureLicensesLoaded(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!context || this.licenseFiles.length > 0) return
    context.resourceManager.getRawFileList('licenses').then((files: string[]) => {
      this.licenseFiles = files.filter((name) => name.endsWith('.txt')).sort()
      this.licenseError = ''
    }).catch(() => {
      this.licenseError = '无法读取开源许可证列表。'
    })
  }

  private ensureLicenseContent(name: string): void {
    if (!name || this.licenseLoadedFor === name) return
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!context) return
    this.licenseLoadedFor = name
    this.licenseText = ''
    this.licenseError = ''
    context.resourceManager.getRawFileContent(`licenses/${name}`).then((bytes: Uint8Array) => {
      if (this.licenseLoadedFor !== name) return
      this.licenseText = util.TextDecoder.create('utf-8').decodeToString(bytes)
    }).catch(() => {
      if (this.licenseLoadedFor === name) this.licenseError = '无法读取此许可证文件。'
    })
  }

  private licenseDisplayName(file: string): string {
    return file.replace(/\.txt$/i, '')
  }

  @Builder
  private sectionTitle(title: string, first: boolean = false) {
    Text(this.label(title))
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.theme.textSecondary)
      .width('100%')
      .padding({ left: 12, right: 12, top: first ? 4 : 18, bottom: 8 })
  }

  @Builder
  private sectionFooter(text: string, isError: boolean = false) {
    Text(this.label(text))
      .fontSize(12)
      .lineHeight(17)
      .fontColor(isError ? this.theme.statusRed : this.theme.textMuted)
      .width('100%')
      .padding({ left: 14, right: 14, top: 8 })
  }

  private readToggleValue(key: string): boolean {
    switch (key) {
      case 'notifications': return this.isNotificationsSwitchOn()
      case 'onlyWhenDesktopAway': return this.settings?.delivery.onlyWhenDesktopAway ?? false
      case 'onlyWhenAgentNeedsInput': return this.settings?.delivery.onlyWhenAgentNeedsInput ?? false
      case 'suppressWhileViewing': return this.settings?.delivery.suppressWhileViewing ?? false
      case 'sound': return this.settings?.delivery.sound ?? false
      case 'compactFolders': return this.settings?.compactFolders ?? false
      case 'voiceEnabled': return this.voice?.enabled === true
      default: return false
    }
  }

  private readToggleEnabled(key: string): boolean {
    if (key === 'voiceEnabled') return !this.voiceBusy
    return true
  }

  private readSliderValue(key: string): number {
    if (key === 'terminalSize') return this.settings?.terminalSize ?? 14
    if (key === 'chat-size') return this.settings?.chat.size ?? 14
    return 14
  }

  private readMenuSummary(summaryKey: string): string {
    switch (summaryKey) {
      case 'appearance': return this.appearanceLabel()
      case 'notifications': return this.notificationSummary()
      case 'voice': return this.voiceSummary()
      case 'terminal': return this.settings ? `${this.settings.terminalSize}px` : ''
      case 'chat': return this.settings ? `${this.settings.chat.size}px` : ''
      case 'browser': return this.browserLabel()
      case 'about': return this.newVersion || (this.appVersion ? `v${this.appVersion}` : (this.version ? `v${this.version}` : ''))
      default: return ''
    }
  }

  private notificationsFooter(): string {
    return this.settings?.notifications && this.isNotificationsBlocked()
      ? '通知已在系统设置中被禁用，点击开关或前往系统设置重新开启。'
      : '当 Agent 需要你的输入或完成任务时，在此设备上接收通知（连接桌面期间有效）。'
  }

  @Builder
  private menuRow(icon: Resource, label: string, summaryKey: string, divider: boolean, action: () => void, external: boolean = false) {
    Column() {
      Row({ space: 12 }) {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([this.theme.textSecondary])
          .width(24)
        Text(this.label(label))
          .fontSize(16)
          .fontColor(this.theme.textPrimary)
          .layoutWeight(1)
        if (this.readMenuSummary(summaryKey)) {
          Text(this.label(this.readMenuSummary(summaryKey)))
            .fontSize(14)
            .fontColor(this.theme.textMuted)
            .maxLines(1)
        }
        SymbolGlyph(external ? $r('sys.symbol.link') : $r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([this.theme.textMuted])
      }
      .width('100%')
      .height(50)
      .padding({ left: 16, right: 14 })
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        pressed: { .backgroundColor(this.theme.bgRaised) },
        normal: { .backgroundColor(Color.Transparent) }
      })
      .onClick(action)

      if (divider) {
        Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 52 })
      }
    }
  }

  @Builder
  private plainNavRow(label: string, value: string, divider: boolean, action: () => void, accent: boolean = false, host: boolean = false) {
    Column() {
      Row({ space: 10 }) {
        Text(host ? label : this.label(label))
          .fontSize(15)
          .fontColor(accent ? this.theme.accentBlue : this.theme.textPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (value) {
          Text(value)
            .fontSize(13)
            .fontColor(this.theme.textMuted)
            .maxLines(1)
        }
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([this.theme.textMuted])
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        pressed: { .backgroundColor(this.theme.bgRaised) },
        normal: { .backgroundColor(Color.Transparent) }
      })
      .onClick(action)

      if (divider) {
        Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
      }
    }
  }

  @Builder
  private radioGroup(key: string, options: ChoiceOption[]) {
    Column() {
      ForEach(options, (option: ChoiceOption, index: number) => {
        Column() {
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text(this.label(option.label))
                .fontSize(15)
                .fontColor(this.theme.textPrimary)
              if (option.subtitle) {
                Text(this.label(option.subtitle))
                  .fontSize(12.5)
                  .lineHeight(17)
                  .fontColor(this.theme.textMuted)
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (option.value === this.readRadioSelected(key)) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(18)
                .fontColor([this.theme.accentBlue])
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .padding({ left: 16, right: 16, top: option.subtitle ? 10 : 0, bottom: option.subtitle ? 10 : 0 })
          .alignItems(VerticalAlign.Center)
          .stateStyles({
            pressed: { .backgroundColor(this.theme.bgRaised) },
            normal: { .backgroundColor(Color.Transparent) }
          })
          .enabled(key !== 'dictationEngine' || option.value !== 'phone' || this.settings?.nativeSpeechAvailable === true)
          .opacity(key === 'dictationEngine' && option.value === 'phone' && !this.settings?.nativeSpeechAvailable ? 0.5 : 1)
          .onClick(() => {
            if (key === 'fit') this.onFit(option.value)
            else if (key === 'voiceMode') this.onVoiceMode(option.value)
            else this.onChange(key, option.value)
          })

          if (index < options.length - 1) {
            Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
          }
        }
      }, (option: ChoiceOption) => `${option.value}:${option.value === this.readRadioSelected(key)}:${option.subtitle ?? ''}`)
    }
    .width('100%')
    .backgroundColor(this.theme.sheetGroup)
    .borderRadius(16)
    .clip(true)
  }

  @Builder
  private toggleRow(label: string, key: string, divider: boolean, subtitle: string = '') {
    Column() {
      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text(this.label(label))
            .fontSize(15)
            .fontColor(this.theme.textPrimary)
          if (subtitle) {
            Text(this.label(subtitle))
              .fontSize(12.5)
              .fontColor(this.theme.textMuted)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.readToggleValue(key) })
          .selectedColor(this.theme.accentBlue)
          .enabled(this.readToggleEnabled(key))
          .onChange((next: boolean) => {
            if (this.readToggleEnabled(key) && next !== this.readToggleValue(key)) this.onChange(key, String(next))
          })
      }
      .width('100%')
      .constraintSize({ minHeight: 50 })
      .padding({ left: 16, right: 14, top: subtitle ? 10 : 0, bottom: subtitle ? 10 : 0 })
      .alignItems(VerticalAlign.Center)
      .opacity(this.readToggleEnabled(key) ? 1 : 0.5)

      if (divider) {
        Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
      }
    }
  }

  @Builder
  private sliderCard(label: string, key: string, min: number, max: number) {
    Column({ space: 6 }) {
      Row() {
        Text(this.label(label)).fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
        Text(`${this.readSliderValue(key)} px`).fontSize(14).fontColor(this.theme.textSecondary)
      }.width('100%')
      Slider({ min, max, value: this.readSliderValue(key), step: 1 })
        .selectedColor(this.theme.accentBlue)
        .trackColor(this.theme.bgRaised)
        .onChange((next: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) this.onChange(key, String(next))
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 10 })
    .backgroundColor(this.theme.sheetGroup)
    .borderRadius(16)
  }

  @Builder
  private actionPill(label: string, primary: boolean, enabled: boolean, action: () => void) {
    Row() {
      Text(this.label(label))
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(primary ? this.theme.primaryButtonFg : this.theme.textPrimary)
    }
    .height(40)
    .padding({ left: 16, right: 16 })
    .borderRadius(10)
    .backgroundColor(primary ? this.theme.primaryButtonBg : this.theme.bgRaised)
    .opacity(enabled ? 1 : 0.45)
    .justifyContent(FlexAlign.Center)
    .enabled(enabled)
    .onClick(action)
  }

  @Builder
  private connectionLog() {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Text(this.label('连接日志')).fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
          this.actionPill('读取日志', false, true, () => this.onReadLog())
          if (this.log) {
            this.actionPill('复制', false, true, () => this.onCopyLog())
          }
        }.width('100%').alignItems(VerticalAlign.Center)

        if (this.log) {
          Text(this.log)
            .fontColor(this.theme.textSecondary)
            .fontSize(12)
            .fontFamily('monospace')
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
            .padding(12)
            .borderRadius(10)
            .backgroundColor(this.theme.bgRaised)
        }
      }
      .width('100%')
      .padding(16)
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)

  }

  private hostConnected(id: string): boolean {
    return ['connected', 'lan', 'relay', 'tailscale'].includes(this.hostConnections[id])
  }

  private hostState(host: PairedHost): string {
    const state = this.hostConnections[host.id]
    if (host.credentialStatus === 'temporarily-unavailable') return this.label('凭据暂不可用')
    if (host.credentialStatus === 'missing' || state === 'auth-failed') return this.label('需要重新配对')
    if (this.pausedHosts.includes(host.id)) return this.label('已断开')
    if (!this.hostConnected(host.id)) return this.label('未连接')
    const path = state === 'lan' ? this.label('局域网') : state === 'relay' ? 'Relay' : state === 'tailscale' ? 'Tailscale' : ''
    return path ? `${this.label('已连接')} · ${path}` : this.label('已连接')
  }

  @Builder
  private computers() {
    Column({ space: 16 }) {
      if (this.hosts.length) {
        Column() {
          ForEach(this.hosts, (host: PairedHost, index: number) => {
            this.plainNavRow(host.name, this.hostState(host), index < this.hosts.length - 1,
              () => this.onHostAction(host.id, 'show'), false, true)
          }, (host: PairedHost) => `${host.id}:${host.name}:${this.hostState(host)}`)
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).clip(true)
      } else {
        this.sectionFooter('尚未配对电脑。')
      }
      Column() {
        this.plainNavRow('扫描二维码', '', true, () => this.onHostAction('', 'scan'), true)
        this.plainNavRow('粘贴配对码', '', false, () => this.onHostAction('', 'paste'), true)
      }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).clip(true)
    }.width('100%')
  }

  @Builder
  private computer(host: PairedHost) {
    Column({ space: 16 }) {
      this.sectionFooter(`${this.hostState(host)} · ${host.endpoint.replace(/^wss?:\/\//, '').split('/')[0]}`)
      Column() {
        if (host.credentialStatus === 'ready') {
          this.plainNavRow('编辑电脑', '', true, () => this.onHostAction(host.id, 'edit'))
        }
        if (host.credentialStatus === 'temporarily-unavailable') {
          this.plainNavRow('重试', '', false, () => this.onHostAction(host.id, 'credentials'))
        } else if (host.credentialStatus === 'missing' || this.hostConnections[host.id] === 'auth-failed') {
          this.plainNavRow('重新配对', '', host.credentialStatus === 'ready', () => this.onHostAction(host.id, 'scan'))
        } else {
          this.plainNavRow(this.hostConnected(host.id) ? '重新连接' : '连接', '', true, () => this.onHostAction(host.id, 'retry'))
          if (this.hostConnected(host.id)) {
            this.plainNavRow('断开连接', '', true, () => this.onHostAction(host.id, 'disconnect'))
          }
        }
        if (host.credentialStatus === 'ready') {
          this.plainNavRow('连接日志', '', false, () => this.onHostAction(host.id, 'log'))
        }
      }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).clip(true)
      Button(this.label('移除电脑'), { type: ButtonType.Normal }).fontColor(this.theme.statusRed)
        .backgroundColor(this.theme.sheetGroup).borderRadius(16).width('100%').height(48)
        .onClick(() => this.onHostAction(host.id, 'remove'))
    }.width('100%')
  }

  @Builder
  private defaultViewOption(value: string, title: string, icon: Resource) {
    Row({ space: 6 }) {
      SymbolGlyph(icon).fontSize(18).fontColor([this.theme.textPrimary])
      Text(this.label(title)).fontSize(14).fontColor(this.theme.textPrimary)
    }.height(42).layoutWeight(1).borderRadius(9).justifyContent(FlexAlign.Center)
      .backgroundColor(this.settings?.defaultSessionView === value ? this.theme.sheetGroup : Color.Transparent)
      .accessibilityGroup(true).accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.label(title)).accessibilitySelected(this.settings?.defaultSessionView === value)
      .onClick(() => { if (this.settings?.defaultSessionView !== value) this.onChange('defaultSessionView', value) })
  }

  @Builder
  private rootMenu() {
    Column({ space: 16 }) {
      Column() {
        this.menuRow($r('sys.symbol.desktop_site'), '已配对的电脑', '', false, () => this.onSelectSection('hosts'))
      }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).clip(true)

      Column() {
        this.menuRow($r('sys.symbol.sun_max'), '外观', 'appearance', true, () => this.onSelectSection('appearance'))
        this.menuRow($r('sys.symbol.bell'), '通知', 'notifications', true, () => this.onSelectSection('notifications'))
        this.menuRow($r('sys.symbol.mic'), '语音', 'voice', false, () => this.onSelectSection('voice'))
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)

      Column({ space: 8 }) {
        Text(this.label('智能体默认视图')).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
        Row() {
          this.defaultViewOption('chat', '聊天界面', $r('sys.symbol.message'))
          this.defaultViewOption('terminal', 'TUI', $r('sys.symbol.code_square'))
        }.width('100%').padding(3).borderRadius(12).backgroundColor(this.theme.groupedPage)
        Text(this.label(this.settings?.defaultSessionView === 'chat' ? '阅读排版清晰的消息和代码。' : '在终端中操控智能体。'))
          .fontSize(13).fontColor(this.theme.textSecondary)
      }.width('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor(this.theme.sheetGroup).borderRadius(16)

      Column() {
        this.menuRow($r('sys.symbol.code_square'), '终端', 'terminal', true, () => this.onSelectSection('terminal'))
        this.menuRow($r('sys.symbol.message'), '聊天', 'chat', true, () => this.onSelectSection('chat'))
        this.menuRow($r('sys.symbol.desktop_site'), '浏览器', 'browser', false, () => this.onSelectSection('browser'))
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)

      if (this.cleanupNote) {
        Column() {
          this.sectionFooter(this.cleanupNote, true)
          this.actionPill('重试清理', false, !this.cleaning, () => { void this.refreshCleanup(true) })
        }.width('100%')
      }
      Column() {
        this.menuRow($r('sys.symbol.wrench_and_screwdriver'), '连接诊断', '', true, () => this.onSelectSection('troubleshoot'))
        this.menuRow($r('sys.symbol.info_circle'), '关于', 'about', true, () => this.onSelectSection('about'))
        this.menuRow($r('sys.symbol.info_shield'), '桌面 Orca 隐私政策', '', true, () => this.onLink('https://orca.dev/privacy'), true)
        this.menuRow($r('sys.symbol.questionmark_circle'), '支持', '', false, () => this.onLink('https://github.com/stablyai/orca/issues'), true)
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)
    }
    .width('100%')
  }

  @Builder
  private appearanceView() {
    if (this.settings) {
      Column() {
        this.sectionTitle('主题', true)
        this.radioGroup('appearance', [
          { value: 'system', label: '跟随系统' },
          { value: 'light', label: '浅色' },
          { value: 'dark', label: '深色' }
        ])
        this.sectionFooter('跟随系统将随设备的深色或浅色设置自动切换。')

        this.sectionTitle('用量百分比')
        this.radioGroup('usageDisplay', [
          { value: 'used', label: '已用' },
          { value: 'remaining', label: '剩余' }
        ])
        this.sectionFooter('首页和账户页的用量条可显示已用或剩余比例，仅保存在本机。')

        this.sectionTitle('文件')
        Column() {
          this.toggleRow('紧凑文件夹', 'compactFolders', false, '将只有一个子文件夹的目录合并显示在同一行。')
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16)

        this.sectionTitle('语言')
        Column() {
          this.plainNavRow('语言', this.languageName(), false,
            () => this.onSelectSection('language'))
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16)
        this.sectionFooter('权限提示使用设备的语言')
      }.width('100%')
    }
  }

  @Builder
  private terminalPreview() {
    if (this.settings) {
      Column({ space: 2 }) {
        Text('~/orca $ npm test')
          .fontSize(this.settings.terminalSize)
          .fontFamily(this.settings?.terminalFontFace ?? 'monospace')
          .fontWeight(this.resolveTerminalFontWeight())
          .lineHeight(Math.round(this.settings.terminalSize * this.settings.terminalFont.lineHeight))
          .fontColor('#86EFAC')
          .width('100%')
        Text('PASS protocol/wire.test.js (42ms)')
          .fontSize(this.settings.terminalSize)
          .fontFamily(this.settings?.terminalFontFace ?? 'monospace')
          .fontWeight(this.resolveTerminalFontWeight())
          .lineHeight(Math.round(this.settings.terminalSize * this.settings.terminalFont.lineHeight))
          .fontColor(this.theme.terminalFg)
          .width('100%')
        Text('All checks passed · 0 errors')
          .fontSize(this.settings.terminalSize)
          .fontFamily(this.settings?.terminalFontFace ?? 'monospace')
          .fontWeight(this.resolveTerminalFontWeight())
          .lineHeight(Math.round(this.settings.terminalSize * this.settings.terminalFont.lineHeight))
          .fontColor('#9CA3AF')
          .width('100%')
      }
      .width('100%')
      .padding(14)
      .borderRadius(16)
      .backgroundColor(this.theme.terminalBg)
      .margin({ bottom: 8 })
      .clip(true)
    }
  }

  private readHostFitLabel(hostId: string): string {
    return this.hostFitLabels[hostId] ?? '离线'
  }

  private readHostFitEditable(hostId: string): boolean {
    const label = this.hostFitLabels[hostId] ?? ''
    return label !== '' && label !== '离线' && label !== '…'
  }

  @Builder
  private terminalFontView() {
    if (this.settings) {
      Column() {
        this.terminalPreview()

        this.sectionTitle('字号', true)
        this.sliderCard('终端字号', 'terminalSize', 8, 26)

        this.sectionTitle('字体')
        this.radioGroup('terminal-font', [
          { value: 'system', label: '系统等宽' },
          { value: 'jetbrains-mono', label: 'JetBrains Mono' },
          { value: 'fira-code', label: 'Fira Code' },
          { value: 'geist-mono', label: 'Geist Mono' }
        ])

        this.sectionTitle('字重')
        this.radioGroup('terminal-weight', [
          { value: '300', label: '轻' },
          { value: '400', label: '正常' },
          { value: '500', label: '中等' }
        ])

        this.sectionTitle('行高')
        this.radioGroup('terminal-lineHeight', [
          { value: '1', label: '紧凑' },
          { value: '1.15', label: '正常' },
          { value: '1.3', label: '宽松' }
        ])

        Column() {
          this.plainNavRow('重置字体设置', '', false, () => this.onChange('terminal-reset', 'true'), true)
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).margin({ top: 16 })
      }.width('100%')
    }
  }

  @Builder
  private terminalView() {
    if (this.settings) {
      Column() {
        Column() {
          this.plainNavRow('字体和字号', `${this.settings.terminalSize}px`, true, () => this.onSelectSection('terminal-font'))
          this.plainNavRow('终端快捷键', '', false, () => this.onSelectSection('terminal-keys'))
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16)
        this.sectionTitle('预测性本地回显')
        this.radioGroup('echoMode', [
          { value: 'off', label: '关闭' },
          { value: 'auto', label: '自动', subtitle: '仅在连接延迟较高时预测输入' },
          { value: 'always', label: '始终', subtitle: '在当前行确认回显后开始预测' }
        ])
        this.sectionTitle('预测文本样式')
        this.radioGroup('echoStyle', [
          { value: 'underline', label: '下划线' },
          { value: 'dim', label: '变暗' },
          { value: 'none', label: '无' }
        ])
        this.sectionFooter('只预测已发送的单个按键，不读取输入法候选。')
        this.sectionTitle('离开应用时恢复桌面终端尺寸')
        if (this.fit) {
          this.radioGroup('fit', [
            { value: 'none', label: '保留手机尺寸' },
            { value: '60000', label: '1 分钟后恢复' },
            { value: '300000', label: '5 分钟后恢复' },
            { value: '1800000', label: '30 分钟后恢复' }
          ])
        } else if (this.hosts.length > 0) {
          Column() {
            ForEach(this.hosts, (host: PairedHost, index: number) => {
              Column() {
                Row({ space: 10 }) {
                  Text(host.name)
                    .fontSize(15)
                    .fontColor(this.theme.textPrimary)
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.label(this.readHostFitLabel(host.id)))
                    .fontSize(13.5)
                    .fontColor(this.theme.textMuted)
                    .maxLines(1)
                  if (this.readHostFitEditable(host.id)) {
                    SymbolGlyph($r('sys.symbol.chevron_right'))
                      .fontSize(14)
                      .fontColor([this.theme.textMuted])
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: 48 })
                .padding({ left: 16, right: 14, top: 10, bottom: 10 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  if (this.readHostFitEditable(host.id)) this.onPickHostFit(host.id)
                })
                if (index < this.hosts.length - 1) {
                  Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
                }
              }
            }, (host: PairedHost) => `${host.id}:${this.hostFitLabels[host.id] ?? ''}`)
          }
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
          .clip(true)
        } else {
          Column() {
            Text(this.label('尚未配对电脑。'))
              .fontSize(14)
              .lineHeight(20)
              .fontColor(this.theme.textMuted)
              .padding(16)
              .width('100%')
          }
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
        }
        this.sectionFooter('保留手机尺寸可避免 CLI 工具反复重绘。')
      }.width('100%')
    }
  }

  @Builder
  private chatPreview() {
    if (this.settings) {
      Column({ space: 10 }) {
        Row() {
          Text(this.label('帮我检查下这个分支的改动。'))
            .fontSize(this.settings.chat.size)
            .fontFamily(this.resolveChatFontFamily())
            .lineHeight(this.resolveChatLineHeight())
            .fontColor(this.theme.textPrimary)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(14)
            .backgroundColor(this.theme.chatUserSurface)
            .border({ width: 0.5, color: this.theme.chatUserBorder })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)

        Text(this.label('已查看差异，共修改 2 个文件，本地构建与校验均已通过。'))
          .fontSize(this.settings.chat.size)
          .fontFamily(this.resolveChatFontFamily())
          .lineHeight(this.resolveChatLineHeight())
          .fontColor(this.theme.textPrimary)
          .width('100%')
      }
      .width('100%')
      .padding(14)
      .borderRadius(16)
      .backgroundColor(this.theme.chatCanvas)
      .border({ width: 0.5, color: this.theme.borderSubtle })
      .margin({ bottom: 8 })
    }
  }

  @Builder
  private chatView() {
    if (this.settings) {
      Column() {
        this.chatPreview()

        this.sectionTitle('字号', true)
        this.sliderCard('聊天字号', 'chat-size', 11, 28)
        this.sectionFooter('在聊天中双指捏合可调整字号，并自动保存于此。')

        this.sectionTitle('字体')
        this.radioGroup('chat-font', [
          { value: 'system', label: '系统默认' },
          { value: 'serif', label: '衬线' },
          { value: 'mono', label: '等宽' }
        ])

        this.sectionTitle('行距')
        this.radioGroup('chat-lineSpacing', [
          { value: 'compact', label: '紧凑' },
          { value: 'default', label: '正常' },
          { value: 'relaxed', label: '宽松' }
        ])

        if (this.isChatTextCustomized()) {
          Column() {
            Row() {
              Text(this.label('重置文字设置'))
                .fontSize(15)
                .fontColor(this.theme.accentBlue)
                .layoutWeight(1)
            }
            .width('100%')
            .height(48)
            .padding({ left: 16, right: 16 })
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              pressed: { .backgroundColor(this.theme.bgRaised) },
              normal: { .backgroundColor(Color.Transparent) }
            })
            .onClick(() => this.onChange('chat-reset', 'true'))
          }
          .width('100%')
          .margin({ top: 18 })
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
          .clip(true)
        }
      }.width('100%')
    }
  }

  @Builder
  private browserView() {
    if (this.settings) {
      Column() {
        this.sectionTitle('打开链接方式', true)
        this.radioGroup('browser', [
          { value: 'ask', label: '每次询问', subtitle: '选择浏览器或复制链接' },
          { value: 'orca-browser', label: 'Orca 桌面浏览器', subtitle: '从你的电脑实时传回画面' },
          { value: 'phone-browser', label: '手机系统浏览器', subtitle: '使用系统浏览器或其他应用打开' }
        ])
      }.width('100%')
    }
  }

  private isNotificationsBlocked(): boolean {
    return this.notificationChecked && !this.notificationAllowed
  }

  private isNotificationsSwitchOn(): boolean {
    return !!this.settings?.notifications && (!this.notificationChecked || this.notificationAllowed)
  }

  private findIssue(issueId: string): TroubleshootIssue | undefined {
    return this.commonIssues().find((item) => item.id === issueId)
  }

  @Builder
  private notificationsView() {
    if (this.settings) {
      Column() {
        this.sectionTitle('桌面事件通知', true)
        Column() {
          this.toggleRow('启用通知', 'notifications', this.isNotificationsBlocked())
          if (this.isNotificationsBlocked()) {
            this.plainNavRow('打开系统设置', '', false, () => this.onOpenNotificationSettings(), true)
          }
        }
        .width('100%')
        .backgroundColor(this.theme.sheetGroup)
        .borderRadius(16)
        .clip(true)
        Text(this.label(this.notificationsFooter()))
          .fontSize(12)
          .lineHeight(17)
          .fontColor(this.theme.textMuted)
          .width('100%')
          .padding({ left: 14, right: 14, top: 8 })

        Column() {
          this.plainNavRow(this.testing ? '正在发送…' : '发送测试通知', '', false, () => { void this.testNotification() }, true)
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).margin({ top: 16 })
        if (this.testResult) {
          Text(this.label(this.testResult)).width('100%').fontColor(this.theme.textSecondary).fontSize(13).padding(12)
        } else {
          this.sectionFooter('仅测试本机通知显示，不需要连接电脑。')
        }
        if (this.isNotificationsSwitchOn()) {
          this.sectionTitle('提醒策略')
          Column() {
            this.toggleRow('仅在离开桌面时通知', 'onlyWhenDesktopAway', true)
            this.toggleRow('仅在 Agent 需要回复时通知', 'onlyWhenAgentNeedsInput', true)
            this.toggleRow('正在查看时静音', 'suppressWhileViewing', true)
            this.toggleRow('通知声音', 'sound', false)
          }
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
          .clip(true)
        }
      }.width('100%')
    }
  }

  @Builder
  private voiceView() {
    Column({ space: 12 }) {
      this.sectionTitle('转写方式', true)
      this.radioGroup('dictationEngine', this.dictationEngineOptions())
      this.sectionFooter(this.dictationEngineFooter())

      if (this.hasDesktop) {
        this.sectionTitle('桌面语音转写')
        if (this.voice) {
          Column() {
            this.toggleRow(
              '启用桌面语音转写',
              'voiceEnabled',
              false,
              this.hostName ? `运行于 ${this.hostName}` : ''
            )
          }
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
          .clip(true)

          if (this.voice.enabled === true) {
            this.sectionTitle('模式')
            this.radioGroup('voiceMode', this.dictationModeOptions())

            this.sectionTitle('桌面转写模型')
            Column() {
              ForEach(this.voice.models, (model: VoiceModel, index: number) => {
                Column() {
                  Row({ space: 10 }) {
                    Column({ space: 2 }) {
                      Text(model.label || model.id).fontSize(15).fontColor(this.theme.textPrimary)
                      if (this.modelStatusLabel(model)) {
                        Text(this.label(this.modelStatusLabel(model))).fontSize(12.5).fontColor(this.theme.textMuted)
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (model.status === 'ready') {
                      this.actionPill(
                        this.voice?.selectedModelId === model.id ? '已选' : '选择',
                        this.voice?.selectedModelId === model.id,
                        !this.voiceBusy,
                        () => this.onVoiceModel('select', model.id)
                      )
                      if (model.provider === 'local' && this.voice?.selectedModelId !== model.id) {
                        this.actionPill('删除', false, !this.voiceBusy, () => this.onVoiceModel('delete', model.id))
                      }
                    } else if (model.provider === 'local') {
                      this.actionPill(
                        model.status === 'downloading' || model.status === 'extracting' ? '下载中' : '下载',
                        false,
                        !this.voiceBusy && model.status !== 'downloading' && model.status !== 'extracting',
                        () => this.onVoiceModel('download', model.id)
                      )
                    }
                  }
                  .width('100%')
                  .padding({ left: 16, right: 14, top: 10, bottom: 10 })
                  .alignItems(VerticalAlign.Center)

                  if (index < (this.voice?.models.length ?? 0) - 1) {
                    Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
                  }
                }
              }, (model: VoiceModel) => `${model.id}:${model.status ?? ''}:${this.voice?.selectedModelId === model.id}`)
            }
            .width('100%')
            .backgroundColor(this.theme.sheetGroup)
            .borderRadius(16)
            .clip(true)
          } else {
            this.sectionFooter('在聊天和终端中用语音替代打字输入。')
          }
        } else if (this.voiceBusy) {
          Column({ space: 10 }) {
            LoadingProgress().width(26).height(26).color(this.theme.textSecondary)
            Text(this.label('正在读取桌面语音设置…')).fontSize(14).fontColor(this.theme.textSecondary)
          }
          .width('100%')
          .padding(24)
          .alignItems(HorizontalAlign.Center)
        }
        Row() {
          Text(this.label(this.voiceBusy ? '正在同步…' : '刷新桌面语音模型'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.theme.primaryButtonFg)
        }
        .height(40)
        .padding({ left: 16, right: 16 })
        .borderRadius(10)
        .backgroundColor(this.theme.primaryButtonBg)
        .opacity(this.voiceBusy ? 0.45 : 1)
        .justifyContent(FlexAlign.Center)
        .enabled(!this.voiceBusy)
        .onClick(() => this.onVoiceLoad())
      } else {
        Text(this.label('请先连接一台电脑，即可在手机上配置桌面语音转写模型。'))
          .fontSize(14)
          .lineHeight(20)
          .fontColor(this.theme.textSecondary)
          .padding(16)
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private troubleshootView() {
    Column({ space: 12 }) {
      Text(this.label(this.diagnosticSummary()))
        .fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary)
        .width('100%').padding({ left: 12, right: 12, top: 4, bottom: 8 })
      Column() {
        ForEach(this.diagnosticChecks, (check: DiagnosticCheck) => {
          Column() {
            Row({ space: 12 }) {
              SymbolGlyph(this.diagnosticStatusIcon(check.status))
                .fontSize(18)
                .fontColor([this.diagnosticStatusColor(check.status)])
              Column({ space: 2 }) {
                Text(this.label(check.label)).fontSize(15).fontColor(this.theme.textPrimary)
                Text(this.label(check.detail))
                  .fontSize(12.5)
                  .lineHeight(17)
                  .fontColor(check.status === 'fail' ? this.theme.statusRed : this.theme.textMuted)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 11, bottom: 11 })
            .alignItems(VerticalAlign.Center)

            Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 46 })
          }
        }, (check: DiagnosticCheck) => `${check.label}:${check.status}:${check.detail}`)

        Row({ space: 12 }) {
          if (this.diagnosticStatus === 'running') {
            LoadingProgress().width(18).height(18).color(this.theme.accentBlue)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(18).fontColor([this.theme.accentBlue])
          }
          Text(this.label(this.diagnosticStatus === 'idle' ? '运行检查' : '重新检查'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.theme.accentBlue)
            .layoutWeight(1)
        }
        .width('100%')
        .height(48)
        .padding({ left: 16, right: 16 })
        .alignItems(VerticalAlign.Center)
        .stateStyles({
          pressed: { .backgroundColor(this.theme.bgRaised) },
          normal: { .backgroundColor(Color.Transparent) }
        })
        .enabled(this.diagnosticStatus !== 'running')
        .onClick(() => this.onRunDiagnostics())
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)

      if (this.hasDesktop) {
        Column({ space: 10 }) {
          Row() {
            Text(this.label('当前连接状态')).fontSize(15).fontColor(this.theme.textSecondary).layoutWeight(1)
            Text(this.connection || '未连接').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          }.width('100%')
          Row({ space: 8 }) {
            this.actionPill('重新连接', true, true, () => this.onReconnect())
            this.actionPill('编辑电脑', false, true, () => this.onDesktopEdit())
          }.width('100%')
        }
        .width('100%')
        .padding(16)
        .backgroundColor(this.theme.sheetGroup)
        .borderRadius(16)
      }

      Column() {
        this.plainNavRow('连接日志', '', false, () => this.onReadLog())
      }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).margin({ top: 16 })

      this.sectionTitle('常见问题')
      Column() {
        ForEach(this.commonIssues(), (issue: TroubleshootIssue, index: number) => {
          this.plainNavRow(
            issue.title,
            '',
            index < this.commonIssues().length - 1,
            () => this.onSelectSection(`troubleshoot-issue:${issue.id}`)
          )
        }, (issue: TroubleshootIssue) => issue.id)
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private troubleshootIssueView(issueId: string) {
    if (this.findIssue(issueId)) {
      Column({ space: 12 }) {
        Text(this.label(this.findIssue(issueId)?.title ?? ''))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.theme.textPrimary)
          .width('100%')
          .padding({ left: 4, right: 4, top: 4 })

        Column() {
          ForEach(this.findIssue(issueId)?.steps ?? [], (step: string, index: number) => {
            Column() {
              Row({ space: 12 }) {
                Text(`${index + 1}`)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.theme.textSecondary)
                  .width(22)
                  .height(22)
                  .textAlign(TextAlign.Center)
                  .borderRadius(11)
                  .backgroundColor(this.theme.bgRaised)
                Text(this.label(step))
                  .fontSize(14.5)
                  .lineHeight(21)
                  .fontColor(this.theme.textPrimary)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .alignItems(VerticalAlign.Top)

              if (index < (this.findIssue(issueId)?.steps.length ?? 0) - 1) {
                Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 50 })
              }
            }
          }, (step: string, index: number) => `${index}:${step}`)
        }
        .width('100%')
        .backgroundColor(this.theme.sheetGroup)
        .borderRadius(16)
        .clip(true)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private aboutView() {
    Column({ space: 16 }) {
      Column({ space: 6 }) {
        Text('Orca')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.theme.textPrimary)
        Text(this.label('面向百倍效率开发者的开源 Agent IDE'))
          .fontSize(13.5)
          .fontColor(this.theme.textSecondary)
      }
      .width('100%')
      .padding({ top: 18, bottom: 10 })
      .alignItems(HorizontalAlign.Center)

      Column() {
        this.plainNavRow(this.checking ? '正在检查更新…' : '检查客户端更新', `v${this.appVersion}`, true,
          () => { void this.checkUpdate() })
        this.plainNavRow('查看鸿蒙版发布页', this.newVersion, false, () => this.onLink('https://github.com/VitoCoooper/orca-ohos/releases/latest'), true)
      }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).clip(true)
      if (this.updateResult) Text(this.label(this.updateResult)).fontSize(13).fontColor(this.theme.textSecondary).width('100%').padding(12)
      this.sectionFooter('发布页提供未签名的 HAP，需签名后安装。')

      Column() {
        this.menuRow($r('sys.symbol.desktop_site'), 'orca.dev', '', true, () => this.onLink('https://orca.dev'), true)
        this.menuRow($r('sys.symbol.code'), 'stablyai/orca', '', true, () => this.onLink('https://github.com/stablyai/orca'), true)
        this.menuRow($r('sys.symbol.message'), '@orca_build', '', false, () => this.onLink('https://x.com/orca_build'), true)
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)

      Column() {
        this.menuRow($r('sys.symbol.doc_text'), '开源许可证', '', true, () => {
          this.ensureLicensesLoaded()
          this.onSelectSection('about-licenses')
        })
        this.menuRow($r('sys.symbol.code_square'), `基准源码 (v${desktopVersion})`, '', true, () => this.onLink(`https://github.com/stablyai/orca/tree/${desktopRevision}`), true)
        this.menuRow($r('sys.symbol.info_shield'), '桌面 Orca 隐私政策', '', false, () => this.onLink('https://orca.dev/privacy'), true)
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)

      Text(`Orca for HarmonyOS v${this.appVersion}（非官方）· 参考 Android v${this.version || desktopVersion}`)
        .fontSize(12.5)
        .fontColor(this.theme.textMuted)
        .textAlign(TextAlign.Center)
        .width('100%')

      if (this.linkError) {
        Text(this.label('无法打开该链接，请稍后重试。'))
          .fontSize(13)
          .fontColor(this.theme.statusRed)
          .textAlign(TextAlign.Center)
          .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  private licensesView() {
    Column({ space: 12 }) {
      if (this.licenseError) {
        this.sectionFooter(this.licenseError, true)
      } else if (this.licenseFiles.length === 0) {
        Column() {
          LoadingProgress().width(26).height(26).color(this.theme.textSecondary)
        }.width('100%').padding(28).alignItems(HorizontalAlign.Center)
      } else {
        Column() {
          ForEach(this.licenseFiles, (file: string, index: number) => {
            this.plainNavRow(
              this.licenseDisplayName(file),
              '',
              index < this.licenseFiles.length - 1,
              () => {
                this.ensureLicenseContent(file)
                this.onSelectSection(`about-license:${file}`)
              }
            )
          }, (file: string) => file)
        }
        .width('100%')
        .backgroundColor(this.theme.sheetGroup)
        .borderRadius(16)
        .clip(true)
      }
    }
    .width('100%')
    .onAppear(() => this.ensureLicensesLoaded())
  }

  @Builder
  private licenseDetailView(file: string) {
    Column({ space: 10 }) {
      if (this.licenseError) {
        this.sectionFooter(this.licenseError, true)
      } else if (!this.licenseText) {
        Column() {
          LoadingProgress().width(26).height(26).color(this.theme.textSecondary)
        }.width('100%').padding(28).alignItems(HorizontalAlign.Center)
      } else {
        Text(this.licenseText)
          .fontSize(12)
          .lineHeight(18)
          .fontFamily('monospace')
          .fontColor(this.theme.textSecondary)
          .copyOption(CopyOptions.LocalDevice)
          .width('100%')
          .padding(14)
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
      }
    }
    .width('100%')
    .onAppear(() => this.ensureLicenseContent(file))
  }

  build() {
    Scroll(this.scroll) {
      Column() {
        if (!this.settings && this.section !== 'about' && this.section !== 'about-licenses' &&
          !this.section.startsWith('about-license:') && this.section !== 'troubleshoot' &&
          !this.section.startsWith('troubleshoot-issue:') && this.section !== 'voice') {
          Column() {
            LoadingProgress().width(28).height(28).color(this.theme.textSecondary)
          }.width('100%').padding(32).alignItems(HorizontalAlign.Center)
        } else if (!this.section) {
          this.rootMenu()
        } else if (this.section === 'hosts') {
          this.computers()
        } else if (this.section === 'host') {
          ForEach(this.hosts.filter((host: PairedHost) => host.id === this.settingsHost), (host: PairedHost) => {
            this.computer(host)
          }, (host: PairedHost) => `${host.id}:${host.name}:${host.endpoint}:${this.hostState(host)}`)
        } else if (this.section === 'log') {
          this.connectionLog()
        } else if (this.section === 'language' && this.settings) {
          this.radioGroup('language', [{ value: 'system', label: this.systemLanguage() }, ...this.settings.locales])
        } else if (this.section === 'appearance') {
          this.appearanceView()
        } else if (this.section === 'terminal') {
          this.terminalView()
        } else if (this.section === 'terminal-font') {
          this.terminalFontView()
        } else if (this.section === 'terminal-keys') {
          OrcaTerminalKeys({ labels: this.labels, keys: this.settings?.terminalKeys ?? [], smartRail: this.settings?.smartRail ?? false,
            theme: this.theme, save: this.onSaveTerminalKeys })
        } else if (this.section === 'chat') {
          this.chatView()
        } else if (this.section === 'browser') {
          this.browserView()
        } else if (this.section === 'notifications') {
          this.notificationsView()
        } else if (this.section === 'voice') {
          this.voiceView()
        } else if (this.section === 'troubleshoot') {
          this.troubleshootView()
        } else if (this.section.startsWith('troubleshoot-issue:')) {
          this.troubleshootIssueView(this.section.slice('troubleshoot-issue:'.length))
        } else if (this.section === 'about-licenses') {
          this.licensesView()
        } else if (this.section.startsWith('about-license:')) {
          this.licenseDetailView(this.section.slice('about-license:'.length))
        } else {
          this.aboutView()
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 32 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
  }
}
