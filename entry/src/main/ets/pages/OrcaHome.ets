import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { common, ConfigurationConstant } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit'
import { hilog } from '@kit.PerformanceAnalysisKit'
import { scanBarcode, scanCore } from '@kit.ScanKit'
import { launchIntents } from '../entryability/LaunchIntents'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint, resolveOrcaTheme } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'
import { OrcaHomeAgents } from './OrcaHomeAgents'
import { OrcaHomeAutomations } from './OrcaHomeAutomations'
import { OrcaHomeUsage } from './OrcaHomeUsage'
import { OrcaSettings } from './OrcaSettings'
import { OrcaWorkspaces } from './OrcaWorkspaces'
import {
  DesktopConnection, HomeFeedRow, HomeFeedSession, HomeHostOverview, HomeUsageView, HomeBotUnavailable, HomeBotsView, HomeAgentOptions, HomeAgentRow, MobileSettings, NotificationDestination, PairedHost, PairingAttempt, VoiceSetup,
  desktopVersion, editHost, openDesktop, openDeviceLink, pairedHosts, pairCodeValid, readConnectionLog,
  readNotificationLink, readSettings, removePairedHost, saveSetting, setAppForeground, startMobile, startPairCode,
  visibleExternalLink, watchHomeFeed
} from '../orca/mobile'

interface HomeTabSpec {
  id: string
  label: string
  icon: Resource
  activeIcon: Resource
}

interface HomeBotSection {
  key: string
  title: string
  rows: HomeFeedRow[]
}

const LOG_DOMAIN = 0x0000
const LOG_TAG = 'OrcaHome'
const PAIRING_SUCCESS_HOLD_MS = 450
const CONNECTION_BANNER_DELAY_MS = 1200
const SCAN_CANCELLED = 1000500002

@Entry
@Component
struct OrcaHome {
  @StorageProp('orcaForeground') @Watch('foregroundChanged') private foreground: boolean = true
  @StorageProp('orcaDark') @Watch('appearanceChanged') private systemDark: boolean = true
  @StorageProp('orcaTitleRightInset') private titleRightInset: number = 0
  @StorageProp('orcaTitleBarHeight') private titleBarHeight: number = 0
  @State private theme: OrcaTheme = ORCA_DARK_THEME
  @State private homeTab: string = 'feed'
  @State @Watch('updateHomeFeed') private panel: string = 'home'
  @State private loaded: boolean = false
  @State private startupStep: string = '读取本机设置'
  @State private startupError: string = ''
  @State private startupDetail: string = ''
  @State private showStartupDetail: boolean = false
  @State private hosts: PairedHost[] = []
  @State private homeFeed: HomeHostOverview[] = []
  @State private homeBots: HomeBotsView = { rows: [], awaiting: true, unavailable: [], createHosts: [] }
  @State private homeUsage: HomeUsageView[] = []
  @State private usageHostId: string = ''
  @State private automationsHostId: string = ''
  @State private selected?: PairedHost = undefined
  @State private pairText: string = ''
  @State private pairPasteOpen: boolean = false
  @State private validCode: boolean = false
  @State private pairing: boolean = false
  @State private pairFromLink: boolean = false
  @State private pairSucceeded: boolean = false
  @State private pairError: string = ''
  @State private pairDetails: string[] = []
  @State private showPairDetails: boolean = false
  @State private pairPasted: boolean = true
  @State private scanning: boolean = false
  @State private message: string = ''
  @State private name: string = ''
  @State private endpoint: string = ''
  @State private opening: boolean = false
  @State private desktop?: DesktopConnection = undefined
  @State private notification?: NotificationDestination = undefined
  @State private initialWorkspaceView: string = ''
  @State private workspaceHasBack: boolean = false
  @State private workspaceSession: boolean = false
  @State private catalogMenuRequest: string = ''
  private catalogMenuSerial: number = 0
  @State private catalogMenuOpen: boolean = false
  @State private backRequest: number = 0
  @State private connection: string = ''
  @State private connectionOutage: boolean = false
  @State private showConnectionBanner: boolean = false
  private bannerTimer: number = -1
  @State private link: string = ''
  @State private prefs?: MobileSettings = undefined
  @State private settingsSection: string = ''
  @State private fit: string = ''
  @State private voice?: VoiceSetup = undefined
  @State private voiceBusy: boolean = false
  @State private log: string = ''
  @State private hostId: string = ''
  private backPanel: string = 'home'
  private ability?: common.UIAbilityContext
  private attempt?: PairingAttempt
  private pairEpoch: number = 0
  private listen?: () => void
  private homeFeedSession?: HomeFeedSession
  private epoch: number = 0
  private alive: boolean = false
  private window?: window.Window
  private settingsWrite: Promise<void> = Promise.resolve()

  private readonly tabs: HomeTabSpec[] = [
    { id: 'feed', label: '动态', icon: $r('app.media.ic_tab_feed'), activeIcon: $r('app.media.ic_tab_feed_active') },
    { id: 'bots', label: 'Bots', icon: $r('app.media.ic_tab_bots'), activeIcon: $r('app.media.ic_tab_bots_active') },
    { id: 'agents', label: '智能体', icon: $r('app.media.ic_tab_agents'), activeIcon: $r('app.media.ic_tab_agents_active') },
    { id: 'usage', label: '使用情况', icon: $r('app.media.ic_tab_usage'), activeIcon: $r('app.media.ic_tab_usage_active') },
    { id: 'automations', label: '自动化', icon: $r('app.media.ic_tab_automations'), activeIcon: $r('app.media.ic_tab_automations_active') }
  ]

  private computeDark(): boolean {
    if (this.prefs?.appearance === 'dark') return true
    if (this.prefs?.appearance === 'light') return false
    return this.systemDark
  }

  private resolveTerminalFont(): string {
    switch (this.prefs?.terminalFont.font) {
      case 'menlo': return 'Menlo, monospace'
      case 'courier-new': return 'Courier New, monospace'
      case 'jetbrains-mono': return 'JetBrains Mono, monospace'
      case 'fira-code': return 'Fira Code, monospace'
      case 'geist-mono': return 'Geist Mono, monospace'
      default: return 'monospace'
    }
  }

  private resolveChatFont(): string {
    if (this.prefs?.chat.font === 'mono') return 'monospace'
    if (this.prefs?.chat.font === 'serif') return 'serif'
    return 'sans-serif'
  }

  private resolveChatLineHeight(): number {
    const mode = this.prefs?.chat.lineSpacing
    const size = this.prefs?.chat.size ?? 14
    const factor = mode === 'compact' ? 1.25 : mode === 'relaxed' ? 1.7 : 1.5
    return Math.round(size * factor)
  }

  private syncTheme(): void {
    this.theme = resolveOrcaTheme(this.computeDark())
    AppStorage.setOrCreate('orcaEffectiveDark', this.theme.dark)
    this.applySystemBars()
  }

  private topBarHeight(base: number): number {
    return Math.max(base, this.titleBarHeight)
  }

  private applySystemBars(): void {
    const win = this.window
    if (!win) return
    const barBg = (this.panel === 'settings' || this.panel === 'edit') ? this.theme.groupedPage : this.theme.bgBase
    const barFg = this.theme.textPrimary
    try {
      win.setWindowSystemBarProperties({
        statusBarColor: barBg,
        navigationBarColor: barBg,
        statusBarContentColor: barFg,
        navigationBarContentColor: barFg
      }).catch(() => {})
    } catch {
      // System bar styling is best-effort and must never fail startup.
    }
    if (deviceInfo.deviceType === '2in1') {
      try {
        win.setDecorButtonStyle({
          colorMode: this.computeDark()
            ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
            : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
        })
      } catch {
        // Decor button styling is best-effort on 2in1 devices.
      }
    }
  }

  aboutToAppear(): void {
    this.alive = true
    this.theme = resolveOrcaTheme(this.computeDark())
    this.ability = this.getUIContext().getHostContext() as common.UIAbilityContext
    setAppForeground(this.foreground)
    if (this.ability) {
      window.getLastWindow(this.ability).then((value) => {
        this.window = value
        this.applySystemBars()
      }).catch(() => {})
    }
    this.initialize()
  }

  aboutToDisappear(): void {
    this.alive = false
    this.updateHomeFeed()
    this.listen?.()
    this.listen = undefined
    this.cancelPairing()
    this.disposeWorkspace()
  }

  private formatError(error: Object | Error | undefined): string {
    if (!error) return ''
    const err = error as Error
    const code = (error as Record<string, Object>)['code']
    const detail = err.message || String(error)
    return code !== undefined ? `[${String(code)}] ${detail}` : detail
  }

  private async initialize(): Promise<void> {
    const context = this.ability
    if (!context) {
      this.startupError = '无法获取应用上下文，请重新打开应用。'
      this.startupDetail = 'UIAbilityContext is undefined'
      return
    }
    this.startupError = ''
    this.startupDetail = ''
    this.showStartupDetail = false
    this.message = ''
    try {
      await startMobile(context, (step: string) => { if (this.alive) this.startupStep = step })
      if (!this.alive) return
      this.startupStep = '读取已配对电脑'
      await this.loadHosts()
      if (!this.alive) return
      this.startupStep = '读取显示设置'
      this.prefs = await readSettings()
      if (!this.alive) return
      this.syncTheme()
      this.loaded = true
      this.updateHomeFeed()
      this.listen ??= launchIntents.listen(uri => this.receiveIntent(uri))
    } catch (error) {
      const detail = this.formatError(error as Object)
      hilog.error(LOG_DOMAIN, LOG_TAG, 'initialize failed: %{public}s', detail)
      const frames = (error as Error).stack?.match(/at [A-Za-z0-9_.]+ entry \(entry\/src\/main\/ets\/[A-Za-z0-9_./:-]+\)/g)
      if (frames) hilog.error(LOG_DOMAIN, LOG_TAG, 'frames: %{public}s', frames.slice(0, 5).join(' '))
      if (this.alive) {
        this.startupError = `${this.startupStep}失败，请重试。`
        this.startupDetail = detail
      }
    }
  }

  private async loadHosts(): Promise<void> {
    this.hosts = await pairedHosts()
    this.homeFeed = this.homeFeed.filter((row) => this.hosts.some((host) => host.id === row.id))
    this.clearLiveUsage()
    this.homeFeedSession?.dispose()
    this.homeFeedSession = undefined
    this.homeBots = { rows: [], awaiting: true, unavailable: [], createHosts: [] }
    this.updateHomeFeed()
  }

  private foregroundChanged(): void {
    setAppForeground(this.foreground)
    this.desktop?.setForeground(this.foreground && this.panel === 'workspace')
    this.updateHomeFeed()
  }

  private updateHomeFeed(): void {
    if (!this.alive || !this.loaded || !this.foreground || this.panel !== 'home' || this.hosts.length === 0) {
      this.homeFeedSession?.dispose()
      this.homeFeedSession = undefined
      this.clearLiveUsage()
      this.homeBots = { rows: [], awaiting: true, unavailable: [], createHosts: [] }
      return
    }
    if (this.homeFeedSession) return
    this.homeFeedSession = watchHomeFeed((view: HomeHostOverview) => {
      this.homeFeed = [...this.homeFeed.filter((row) => row.id !== view.id), view]
    }, (view: HomeUsageView) => {
      const stats = view.stats ?? this.homeUsage.find((row) => row.id === view.id)?.stats ?? null
      this.homeUsage = [...this.homeUsage.filter((row) => row.id !== view.id), {
        id: view.id, state: view.state, refreshing: view.refreshing, sections: view.sections, stats, refreshFailed: view.refreshFailed
      }]
    }, (view: HomeBotsView) => { this.homeBots = view })
  }

  private clearLiveUsage(): void {
    this.homeUsage = this.homeUsage.filter((row) => this.hosts.some((host) => host.id === row.id))
      .map((row): HomeUsageView => ({ id: row.id, state: 'offline', refreshing: false, sections: [], stats: row.stats }))
  }

  private homeHost(id: string): PairedHost | undefined {
    return this.hosts.find((host) => host.id === id) ?? this.hosts.find((host) =>
      this.homeUsage.some((view) => view.id === host.id && view.state !== 'offline')) ?? this.hosts[0]
  }

  private pickHomeHost(title: string, pick: (id: string) => void): void {
    showOrcaActionSheet(this.getUIContext(), { title, message: '', sheets: this.hosts.map((host): SheetInfo => ({
      title: host.name, action: () => { pick(host.id) }
    })) }, this.theme)
  }

  private hostIsLive(id?: string): boolean {
    return this.homeUsage.some((view) => view.id === id && view.state !== 'offline')
  }

  private appearanceChanged(): void {
    this.syncTheme()
  }

  private async keepScreenOn(enabled: boolean): Promise<void> {
    try {
      await this.window?.setWindowKeepScreenOn(enabled).catch(() => {})
    } catch {
      // Ignore unsupported window flags.
    }
  }

  private receiveIntent(uri: string): void {
    const target = readNotificationLink(uri)
    if (target && this.hosts.some((host) => host.id === target.hostId && host.credentialStatus === 'ready')) {
      this.openHost(target.hostId, target)
      return
    }
    if (!/^orca:\/\/pair\/?(?:[?#]|$)/i.test(uri)) return
    this.showPanel('pair')
    this.pairFromLink = true
    if (pairCodeValid(uri)) this.setPairText(uri)
    else this.pairError = '配对码无效。'
  }

  private showPanel(panel: string): void {
    this.pairPasteOpen = false
    if (this.panel === 'pair') this.cancelPairing()
    this.desktop?.setForeground(false)
    this.backPanel = this.hostId ? 'workspace' : 'home'
    this.message = ''
    this.panel = panel
    this.applySystemBars()
  }

  private leavePanel(): void {
    if (this.panel === 'pair') {
      const fromLink = this.pairFromLink
      this.cancelPairing()
      if (fromLink) { this.goHome(); return }
    }
    if (this.panel === 'settings' && this.settingsSection) {
      this.settingsSection = this.settingsSection === 'terminal-keys' ? 'terminal' : ''
      this.message = ''
      return
    }
    this.message = ''
    this.panel = this.backPanel
    this.applySystemBars()
    if (this.panel === 'workspace') this.desktop?.setForeground(this.foreground)
  }

  private setPairText(value: string): void {
    this.pairText = value
    this.validCode = pairCodeValid(value)
  }

  private openPairPaste(): void {
    this.setPairText('')
    this.pairPasteOpen = true
  }

  private submitPairPaste(): void {
    if (!this.pairPasteOpen || !this.pairText.trim()) return
    const code = this.pairText.trim()
    this.showPanel('pair')
    this.setPairText(code)
    this.pairPasted = true
    if (this.validCode) this.confirmPairing()
    else this.pairError = '配对码无效，请从电脑上复制后重新粘贴'
  }

  private cancelPairing(): void {
    this.pairEpoch += 1
    this.pairPasteOpen = false
    this.attempt?.cancel()
    this.attempt = undefined
    this.setPairText('')
    this.pairing = false
    this.pairFromLink = false
    this.pairSucceeded = false
    this.pairError = ''
    this.pairDetails = []
    this.showPairDetails = false
    this.pairPasted = true
    this.scanning = false
  }

  private async scanFromHome(): Promise<void> {
    this.showPanel('pair')
    await this.scan()
  }

  private async scan(): Promise<void> {
    if (!this.ability || this.scanning || this.pairing) return
    if (!canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      this.pairError = '当前设备不支持扫码，请粘贴配对码。'
      this.pairPasted = false
      return
    }
    const epoch = ++this.pairEpoch
    this.scanning = true
    this.pairError = ''
    this.pairPasted = false
    this.message = ''
    try {
      if (canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
        const result = await scanBarcode.startScanForResult(this.ability, { scanTypes: [scanCore.ScanType.QR_CODE] })
        if (epoch !== this.pairEpoch || this.panel !== 'pair') return
        this.setPairText(result.originalValue)
        if (this.validCode) {
          this.scanning = false
          await this.confirmPairing(false)
          return
        }
        this.pairError = '无效的 Orca 二维码'
      }
    } catch (error) {
      if (epoch === this.pairEpoch && this.panel === 'pair') {
        if ((error as BusinessError).code === SCAN_CANCELLED) this.leavePanel()
        else this.pairError = '未扫描到二维码，也可以粘贴配对码。'
      }
    } finally {
      if (epoch === this.pairEpoch) this.scanning = false
    }
  }

  private async confirmPairing(pasted: boolean = true): Promise<void> {
    if (!this.validCode || this.pairing || this.scanning) return
    this.pairPasted = pasted
    this.pairing = true
    this.pairError = ''
    this.pairDetails = []
    this.showPairDetails = false
    this.message = ''
    let paired = false
    const epoch = this.pairEpoch
    try {
      const attempt = startPairCode(this.pairText, (status: string) => {
        if (epoch === this.pairEpoch && this.pairing) this.pairDetails = [...this.pairDetails.slice(-29), status]
      })
      this.attempt = attempt
      try {
        const hostId = await attempt.result
        if (this.attempt !== attempt) return
        paired = true
        await this.loadHosts()
        if (this.attempt !== attempt) return
        this.pairSucceeded = true
        await new Promise<void>((resolve) => setTimeout(resolve, PAIRING_SUCCESS_HOLD_MS))
        if (this.attempt === attempt) this.openHost(hostId, undefined, true)
      } catch (error) {
        if (this.attempt === attempt && this.panel === 'pair') {
          this.pairError = paired ? '已完成配对，但无法读取电脑列表。' : (error as Error).message
        }
      } finally {
        if (this.attempt === attempt) {
          this.attempt = undefined
          this.pairing = false
        }
      }
    } catch {
      if (this.panel === 'pair') this.pairError = '手机未能开始配对，请重试。'
      this.pairing = false
    }
  }

  private async showHostEdit(id: string): Promise<void> {
    try {
      const host = (await pairedHosts()).find((item) => item.id === id)
      if (!host) return
      this.selected = host
      this.name = host.personalName
      this.endpoint = host.endpoint
      this.showPanel('edit')
    } catch { this.message = '无法读取配对的电脑。' }
  }

  private showHostActions(host: PairedHost): void {
    showOrcaActionSheet(this.getUIContext(), {
      title: host.name,
      message: this.endpointHostLabel(host.endpoint),
      sheets: [
        { title: '编辑电脑', action: () => { this.showHostEdit(host.id) } },
        { title: '连接日志', action: () => this.showHostDiagnostics(host.id) },
        { title: '移除电脑', action: () => {
          this.selected = host
          this.confirmRemoveHost(host)
        } }
      ]
    }, this.theme)
  }

  private showHostDiagnostics(hostId: string): void {
    this.hostId = hostId
    this.showSettings('troubleshoot')
    readConnectionLog(hostId).then((value) => { this.log = value }).catch(() => { this.message = '无法读取连接日志。' })
  }

  private confirmRemoveHost(host: PairedHost): void {
    showOrcaAlertDialog(this.getUIContext(), {
      title: '移除电脑',
      message: `确定要移除「${host.name}」吗？之后可以随时重新配对。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '移除', fontColor: this.theme.statusRed, action: () => { this.selected = host; this.forgetHost() } }
    })
  }

  private async saveHostEdit(): Promise<void> {
    const host = this.selected
    if (!host) return
    try {
      await editHost(host.id, this.name, this.endpoint)
      await this.loadHosts()
      this.leavePanel()
      if (this.hostId === host.id) await this.openHost(host.id, this.notification, true)
    } catch { this.message = '无法保存。请检查桌面地址是否以 ws:// 或 wss:// 开头。' }
  }

  private async forgetHost(): Promise<void> {
    const host = this.selected
    if (!host) return
    try {
      await removePairedHost(host.id)
      if (host.id === this.hostId) this.goHome()
      else if (this.panel === 'edit') this.leavePanel()
      await this.loadHosts()
    } catch { this.message = '无法移除配对，请重试。' }
  }

  private clearBannerTimer(): void {
    if (this.bannerTimer !== -1) {
      clearTimeout(this.bannerTimer)
      this.bannerTimer = -1
    }
  }

  private syncConnectionBanner(): void {
    if (this.isConnected() || !this.hostId) {
      this.clearBannerTimer()
      this.showConnectionBanner = false
      return
    }
    if (this.connection === 'auth-failed' || this.connectionOutage) {
      this.clearBannerTimer()
      this.showConnectionBanner = true
      return
    }
    if (this.showConnectionBanner || this.bannerTimer !== -1) return
    this.bannerTimer = setTimeout(() => {
      this.bannerTimer = -1
      if (this.alive && this.hostId && !this.isConnected()) {
        this.showConnectionBanner = true
      }
    }, CONNECTION_BANNER_DELAY_MS)
  }

  private disposeWorkspace(): void {
    this.epoch += 1
    this.clearBannerTimer()
    this.desktop?.dispose()
    this.desktop = undefined
    this.keepScreenOn(false)
    this.workspaceHasBack = false
    this.workspaceSession = false
    this.opening = false
    this.connection = ''
    this.connectionOutage = false
    this.showConnectionBanner = false
    this.initialWorkspaceView = ''
  }

  private goHome(): void {
    this.disposeWorkspace()
    this.hostId = ''
    this.notification = undefined
    this.panel = 'home'
    this.message = ''
    this.applySystemBars()
    this.loadHosts().catch(() => { this.message = '无法读取配对的电脑。' })
  }

  private async openHost(hostId: string, target?: NotificationDestination, replace: boolean = false, initialView: string = ''): Promise<void> {
    const context = this.ability
    if (!context) return
    if (this.panel === 'pair') this.cancelPairing()
    if (!replace && this.hostId === hostId && (this.desktop || this.opening)) {
      this.panel = 'workspace'
      this.message = ''
      this.notification = target
      if (initialView) this.initialWorkspaceView = initialView
      this.applySystemBars()
      this.desktop?.setForeground(this.foreground)
      return
    }
    this.disposeWorkspace()
    const epoch = this.epoch
    this.hostId = hostId
    this.notification = target
    this.initialWorkspaceView = initialView
    this.panel = 'workspace'
    this.opening = true
    this.message = ''
    this.applySystemBars()
    const current = (): boolean => this.alive && this.epoch === epoch
    try {
      const desktop = await openDesktop(context, hostId, {
        connection: (state: string, path: string, outage: boolean) => {
          if (current()) {
            const next = state === 'connected' && path ? path : state
            if (next !== this.connection) this.connection = next
            if (outage !== this.connectionOutage) this.connectionOutage = outage
            this.syncConnectionBanner()
          }
        },
        keepScreenOn: (value: boolean) => { if (current()) this.keepScreenOn(value) }
      })
      if (!current()) {
        desktop.dispose()
        return
      }
      this.desktop = desktop
      desktop.setForeground(this.foreground && this.panel === 'workspace')
    } catch (error) {
      if (current()) this.message = (error as Error).message || '无法打开工作区。'
    } finally { if (current()) this.opening = false }
  }

  private showSettings(section: string): void {
    this.settingsSection = section
    this.fit = ''
    this.voice = undefined
    this.log = ''
    this.showPanel('settings')
    readSettings().then((value) => { this.prefs = value; this.syncTheme() }).catch(() => { this.message = '无法读取设置。' })
    if (this.desktop && this.isConnected()) {
      this.desktop.terminalFit().then((ms) => { this.fit = ms === null ? 'none' : String(ms) }).catch(() => {})
      if (section === 'voice') this.loadVoice()
    }
  }

  private isConnected(): boolean {
    return ['lan', 'relay', 'tailscale', 'connected'].includes(this.connection)
  }

  private async updateSetting(key: string, value: string): Promise<boolean> {
    const context = this.ability
    if (!context) return false
    if (key === 'voiceEnabled') { this.changeVoice('enabled', value); return true }
    const receipt = this.settingsWrite.then(async () => {
      await saveSetting(context, key, value)
      this.prefs = await readSettings()
      this.syncTheme()
    })
    this.settingsWrite = receipt.catch(() => {})
    try { await receipt; return true }
    catch (error) { this.message = (error as Error).message || '无法保存设置，请重试。'; return false }
  }

  private async updateFit(value: string): Promise<void> {
    if (!this.desktop) return
    try {
      const ms = await this.desktop.setTerminalFit(value === 'none' ? null : Number(value))
      this.fit = ms === null ? 'none' : String(ms)
    } catch { this.message = '无法保存桌面终端设置。' }
  }

  private async loadVoice(): Promise<void> {
    if (!this.desktop || this.voiceBusy) return
    this.voiceBusy = true
    try { this.voice = await this.desktop.voice() }
    catch { this.message = '无法读取桌面语音设置。' }
    finally { this.voiceBusy = false }
  }

  private async changeVoice(action: string, value: string): Promise<void> {
    if (!this.desktop || this.voiceBusy) return
    this.voiceBusy = true
    try {
      if (action === 'enabled') await this.desktop.setVoiceEnabled(value === 'true')
      else await this.desktop.voiceModel(action, value)
      this.voice = await this.desktop.voice()
    } catch { this.message = '无法更新桌面语音设置。' }
    finally { this.voiceBusy = false }
  }

  onBackPress(): boolean {
    if (this.link) { this.link = ''; return true }
    if (this.pairPasteOpen) { this.pairPasteOpen = false; return true }
    if (this.panel === 'home') {
      if (this.homeTab !== 'feed') {
        this.homeTab = 'feed'
        return true
      }
      return false
    }
    if (this.panel === 'workspace') {
      if (this.desktop) this.backRequest += 1
      else this.goHome()
      return true
    }
    this.leavePanel()
    return true
  }

  private async openLink(url: string): Promise<void> {
    this.link = ''
    const context = this.ability
    if (context && !await openDeviceLink(context, url)) this.message = '无法打开链接。'
  }

  private endpointHostLabel(raw: string): string {
    return raw.replace(/^wss?:\/\//, '').replace(/\/.*$/, '') || raw
  }

  private hostStatusDotColor(host: PairedHost): string {
    if (host.credentialStatus === 'missing') return this.theme.statusRed
    if (host.credentialStatus === 'temporarily-unavailable') return this.theme.statusAmber
    if (this.hostId === host.id && this.isConnected()) return this.theme.statusGreen
    if (this.homeFeed.find((row) => row.id === host.id)?.connected) return this.theme.statusGreen
    return this.theme.textMuted
  }

  private hostStatusText(host: PairedHost): string {
    if (host.credentialStatus === 'missing') return '配对已失效 · 点击重新配对'
    if (host.credentialStatus === 'temporarily-unavailable') return '凭据暂时不可用'
    const info = this.homeFeed.find((row) => row.id === host.id)
    if (info && info.worktreeCount >= 0) {
      const machine = info.machine && info.machine.trim() !== host.name.trim() ? info.machine : ''
      return [`${info.worktreeCount} 个工作区`, `${info.activeCount} 个活跃`, machine].filter((part) => !!part).join(' · ')
    }
    if (this.hostId === host.id && this.isConnected()) {
      const path = this.connection === 'relay' ? 'Relay' : this.connection === 'tailscale' ? 'Tailscale' : '局域网'
      return `已连接 · ${path}`
    }
    return this.endpointHostLabel(host.endpoint)
  }

  private connectionLabel(): string {
    if (this.connection === 'auth-failed') return '桌面验证失败，请重新配对'
    if (this.connection === 'lan') return '局域网已连接'
    if (this.connection === 'relay') return 'Relay 已连接'
    if (this.connection === 'tailscale') return 'Tailscale 已连接'
    if (this.connection === 'connected') return '已连接'
    return '正在连接桌面…'
  }

  private settingsTitle(): string {
    switch (this.settingsSection) {
      case 'appearance': return '外观'
      case 'notifications': return '通知'
      case 'voice': return '语音'
      case 'terminal': return '终端'
      case 'terminal-keys': return '快捷键'
      case 'chat': return '聊天'
      case 'browser': return '浏览器'
      case 'troubleshoot': return '连接诊断'
      case 'about': return '关于'
      default: return '设置'
    }
  }

  @Builder
  private vectorIcon(icon: Resource, size: number, color: string) {
    Image(icon)
      .width(size)
      .height(size)
      .objectFit(ImageFit.Contain)
      .colorFilter(orcaIconTint(color))
  }

  @Builder
  private iconButton(icon: Resource, label: string, action: () => void, tint?: string) {
    Row() {
      Image(icon).width(21).height(21).objectFit(ImageFit.Contain)
        .colorFilter(orcaIconTint(tint ?? this.theme.textSecondary))
    }
    .width(44)
    .height(44)
    .borderRadius(12)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .accessibilityText(label)
    .stateStyles({
      pressed: { .backgroundColor(this.theme.bgRaised) },
      normal: { .backgroundColor(Color.Transparent) }
    })
    .onClick(action)
  }

  @Builder
  private navBar(title: string, canBack: boolean, showSettings: boolean = false) {
    Row() {
      if (canBack) {
        this.iconButton($r('app.media.ic_chevron_left'), '返回', () => this.onBackPress())
      } else {
        Row().width(4)
      }
      Text(title)
        .fontSize(canBack ? 18 : 22)
        .fontWeight(canBack ? FontWeight.Medium : FontWeight.Bold)
        .fontColor(this.theme.textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ left: canBack ? 4 : 16 })
      if (showSettings) {
        this.iconButton($r('app.media.ic_settings'), '设置', () => this.showSettings(''))
      } else {
        Row().width(12)
      }
    }
    .width('100%')
    .height(this.topBarHeight(52))
    .padding({ left: 8, right: 8 + this.titleRightInset })
    .backgroundColor(this.panel === 'edit' ? this.theme.groupedPage : this.theme.bgBase)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private primaryButton(label: string, icon: Resource | undefined, enabled: boolean, busy: boolean, action: () => void, useVector: boolean = false) {
    Row({ space: 8 }) {
      if (busy) {
        LoadingProgress().width(18).height(18).color(this.theme.primaryButtonFg)
      } else if (icon) {
        if (useVector) {
          this.vectorIcon(icon, 18, this.theme.primaryButtonFg)
        } else {
          SymbolGlyph(icon).fontSize(18).fontColor([this.theme.primaryButtonFg])
        }
      }
      Text(label)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.theme.primaryButtonFg)
    }
    .width('100%')
    .height(48)
    .borderRadius(12)
    .backgroundColor(this.theme.primaryButtonBg)
    .opacity(enabled ? 1 : 0.4)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .enabled(enabled)
    .stateStyles({
      pressed: { .opacity(0.75) },
      normal: { .opacity(enabled ? 1 : 0.4) }
    })
    .onClick(action)
  }

  @Builder
  private secondaryButton(label: string, icon: Resource | undefined, enabled: boolean, action: () => void, useVector: boolean = false) {
    Row({ space: 8 }) {
      if (icon) {
        if (useVector) {
          this.vectorIcon(icon, 17, this.theme.textSecondary)
        } else {
          SymbolGlyph(icon).fontSize(17).fontColor([this.theme.textSecondary])
        }
      }
      Text(label)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.theme.textSecondary)
    }
    .width('100%')
    .height(44)
    .borderRadius(12)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .opacity(enabled ? 1 : 0.4)
    .enabled(enabled)
    .stateStyles({
      pressed: { .backgroundColor(this.theme.bgRaised) },
      normal: { .backgroundColor(Color.Transparent) }
    })
    .onClick(action)
  }

  @Builder
  private centeredEmpty(icon: Resource, title: string, subtitle: string, showConnectCta: boolean = false) {
    Column({ space: 10 }) {
      this.vectorIcon(icon, 32, this.theme.textMuted)
      Text(title)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.theme.textPrimary)
        .textAlign(TextAlign.Center)
        .margin({ top: 4 })
      Text(subtitle)
        .fontSize(14)
        .lineHeight(20)
        .fontColor(this.theme.textSecondary)
        .textAlign(TextAlign.Center)
        .constraintSize({ maxWidth: 280 })
      if (showConnectCta) {
        Row({ space: 6 }) {
          this.vectorIcon($r('app.media.ic_plus'), 16, this.theme.accentBlue)
          Text('连接电脑').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.accentBlue)
        }
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .margin({ top: 6 })
        .borderRadius(12)
        .stateStyles({
          pressed: { .backgroundColor(this.theme.bgRaised) },
          normal: { .backgroundColor(Color.Transparent) }
        })
        .onClick(() => { this.homeTab = 'feed' })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 24, right: 24 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private startupFailureView() {
    Column() {
      Column({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.warning'))
          .fontSize(34)
          .fontColor([this.theme.statusAmber])
          .margin({ bottom: 4 })
        Text('无法启动 Orca')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.theme.textPrimary)
        Text(this.startupError || '初始化本地数据时出现异常，请重试。')
          .fontSize(14)
          .lineHeight(20)
          .fontColor(this.theme.textSecondary)
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 300 })
        if (this.startupDetail) {
          Text(this.showStartupDetail ? '收起错误详情' : '查看错误详情')
            .fontSize(13)
            .fontColor(this.theme.accentBlue)
            .padding({ top: 6, bottom: 4 })
            .onClick(() => { this.showStartupDetail = !this.showStartupDetail })
          if (this.showStartupDetail) {
            Text(this.startupDetail)
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor(this.theme.textSecondary)
              .backgroundColor(this.theme.bgPanel)
              .borderRadius(12)
              .padding(12)
              .width('100%')
              .copyOption(CopyOptions.LocalDevice)
          }
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 24, right: 24 })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Column() {
        this.primaryButton('重新加载', $r('sys.symbol.arrow_clockwise'), true, false, () => this.initialize())
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 20 })
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private hostGroupSection(targetView: string, heading: string, showAddAction: boolean) {
    Column() {
      Row() {
        Text(heading)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.theme.textPrimary)
        Text(String(this.hosts.length))
          .fontSize(14)
          .fontColor(this.theme.textMuted)
          .margin({ left: 6 })
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 8, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      Column() {
        ForEach(this.hosts, (host: PairedHost, index: number) => {
          Column() {
            Row({ space: 12 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                Row() {
                  this.vectorIcon($r('app.media.ic_laptop'), 18, this.theme.textPrimary)
                }
                .width(36)
                .height(36)
                .borderRadius(10)
                .backgroundColor(this.theme.bgRaised)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)

                Row()
                  .width(10)
                  .height(10)
                  .borderRadius(999)
                  .backgroundColor(this.hostStatusDotColor(host))
                  .border({ width: 1.5, color: this.theme.bgPanel })
                  .offset({ x: 2, y: 2 })
              }
              .width(36)
              .height(36)

              Column({ space: 2 }) {
                Text(host.name)
                  .fontSize(16)
                  .fontColor(this.theme.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.hostStatusText(host))
                  .fontSize(13)
                  .fontColor(host.credentialStatus === 'missing' ? this.theme.statusRed : this.theme.textSecondary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Row({ space: 2 }) {
                Row() {
                  this.vectorIcon($r('app.media.ic_more'), 18, this.theme.textMuted)
                }
                .width(34)
                .height(34)
                .borderRadius(10)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .accessibilityText(`更多操作 ${host.name}`)
                .stateStyles({
                  pressed: { .backgroundColor(this.theme.bgRaised) },
                  normal: { .backgroundColor(Color.Transparent) }
                })
                .onClick(() => this.showHostActions(host))

                this.vectorIcon($r('app.media.ic_chevron_right'), 16, this.theme.textMuted)
              }
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding({ left: 16, right: 12, top: 13, bottom: 13 })
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              pressed: { .backgroundColor(this.theme.bgRaised) },
              normal: { .backgroundColor(Color.Transparent) }
            })
            .onClick(() => {
              if (host.credentialStatus === 'ready') this.openHost(host.id, undefined, false, targetView)
              else this.scanFromHome()
            })
            .gesture(LongPressGesture().onAction(() => this.showHostActions(host)))

            if (showAddAction || index < this.hosts.length - 1) {
              Divider()
                .strokeWidth(0.5)
                .color(this.theme.borderSubtle)
                .margin({ left: index === this.hosts.length - 1 ? 16 : 64 })
            }
          }
        }, (item: PairedHost) => `${item.id}:${item.name}:${item.endpoint}:${item.credentialStatus}:${this.hostId === item.id ? this.connection : ''}`)

        if (showAddAction) {
          Row({ space: 12 }) {
            Row() {
              this.vectorIcon($r('app.media.ic_plus'), 18, this.theme.accentBlue)
            }
            .width(36)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)

            Text('配对桌面')
              .fontSize(16)
              .fontColor(this.theme.accentBlue)
          }
          .width('100%')
          .height(50)
          .padding({ left: 16, right: 16 })
          .alignItems(VerticalAlign.Center)
          .stateStyles({
            pressed: { .backgroundColor(this.theme.bgRaised) },
            normal: { .backgroundColor(Color.Transparent) }
          })
          .onClick(() => this.scanFromHome())
        }
      }
      .width('100%')
      .backgroundColor(this.theme.bgPanel)
      .borderRadius(16)
      .clip(true)
    }
    .width('100%')
  }

  @Builder
  private feedRows(title: string, rows: HomeFeedRow[], bots: boolean, maximum: number) {
    if (rows.length > 0) {
      Column({ space: 8 }) {
        if (title) {
        Row({ space: 6 }) {
          Text(title).fontSize(16).fontColor(this.theme.textPrimary)
          Text(String(rows.length)).fontSize(14).fontColor(this.theme.textMuted)
          Blank()
          if (rows.length > maximum) {
            Text(bots ? '查看全部 bots' : '查看所有智能体').fontSize(14).fontColor(this.theme.accentBlue)
              .onClick(() => { this.homeTab = bots ? 'bots' : 'agents' })
          }
        }.width('100%').padding({ left: 4, right: 4 })
        }
        Column() {
          ForEach(rows.slice(0, maximum), (row: HomeFeedRow, index: number) => {
            Row({ space: 12 }) {
              if (bots && row.avatar) {
                Image($rawfile(`orca-mobile/mascots/${row.avatar}.webp`)).width(34).height(34).borderRadius(8)
                  .backgroundColor(row.avatarColor).objectFit(ImageFit.Contain)
              } else if (bots) {
                this.vectorIcon($r('app.media.ic_tab_bots'), 30, this.theme.textMuted)
              } else {
                Row().width(8).height(8).borderRadius(4)
                  .backgroundColor(row.needsYou ? this.theme.statusRed : this.theme.statusAmber)
              }
              Column({ space: 4 }) {
                Text(row.title).fontSize(16).fontColor(this.theme.textPrimary).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (row.preview) {
                  Text(row.preview).fontSize(13).fontColor(this.theme.textSecondary).maxLines(bots ? 1 : 2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                if (!bots && row.agent) Text(row.agent).fontSize(12).fontColor(this.theme.textMuted).maxLines(1)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              if (row.age) Text(row.age).fontSize(12).fontColor(this.theme.textMuted).maxLines(1)
            }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .opacity(row.offline ? 0.45 : 1)
              .onClick(() => this.openFeedRow(row))
            if (index + 1 < Math.min(maximum, rows.length)) {
              Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: bots ? 62 : 28 })
            }
          }, (row: HomeFeedRow, index: number) => JSON.stringify([index, row]))
        }.width('100%').backgroundColor(this.theme.bgPanel).borderRadius(16).clip(true)
      }.width('100%')
    }
  }

  private feedEntries(bots: boolean): HomeFeedRow[] {
    return bots ? this.homeBots.rows : this.homeFeed.flatMap((view) => view.agents)
      .sort((left, right) => right.needsYou - left.needsYou || right.activityAt - left.activityAt)
  }

  private openFeedRow(row: HomeFeedRow, pane: boolean = true): void {
    if (row.offline) return
    this.openHost(row.hostId, { hostId: row.hostId, worktreeId: row.worktreeId, worktreeKey: row.worktreeKey,
      botId: row.botId, executionHost: row.executionHost, paneKey: pane ? row.paneKey : '', groupId: row.groupId ?? '' })
  }

  private newWorkspaceFromHome(): void {
    const hosts = this.hosts.filter((host) => this.homeFeed.some((view) => view.id === host.id && view.connected))
    if (hosts.length === 1) {
      this.openHost(hosts[0].id, undefined, false, 'workspace-new')
    } else if (hosts.length > 1) {
      showOrcaActionSheet(this.getUIContext(), { title: '选择电脑', message: '', sheets: hosts.map((host): SheetInfo => ({
        title: host.name, action: () => { this.openHost(host.id, undefined, false, 'workspace-new') }
      })) }, this.theme)
    }
  }

  @Builder
  private feedTabContent() {
    Column() {
      this.navBar('动态', false, true)
      if (!this.loaded) {
        if (this.startupError) {
          this.startupFailureView()
        } else {
          Column({ space: 12 }) {
            LoadingProgress().width(30).height(30).color(this.theme.textSecondary)
            Text(`${this.startupStep}…`).fontSize(14).fontColor(this.theme.textSecondary)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
      } else if (this.hosts.length === 0) {
        Column() {
          this.centeredEmpty(
            $r('app.media.ic_laptop'),
            '连接你的电脑',
            '在电脑上打开 Orca，前往 设置 → 移动端。'
          )
          Column({ space: 8 }) {
            this.primaryButton('扫描二维码', $r('app.media.ic_scan_qr'), true, false, () => this.scanFromHome(), true)
            this.secondaryButton('粘贴配对码', $r('app.media.ic_clipboard'), true, () => this.openPairPaste(), true)
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 16 })
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        Stack({ alignContent: Alignment.BottomEnd }) {
        Scroll() {
          Column({ space: 16 }) {
            this.feedRows('Bots', this.feedEntries(true), true, 3)
            this.feedRows('活跃', this.feedEntries(false), false, 3)
            this.hostGroupSection('', '台式机', true)
            Row({ space: 12 }) {
              Row() {
                this.vectorIcon($r('app.media.ic_tab_feed'), 18, this.theme.textSecondary)
              }
              .width(36)
              .height(36)
              .borderRadius(10)
              .backgroundColor(this.theme.bgRaised)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)

              Column({ space: 2 }) {
                Text('任务').fontSize(16).fontColor(this.theme.textPrimary)
                Text('浏览你的议题和评审').fontSize(13).fontColor(this.theme.textSecondary)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              this.vectorIcon($r('app.media.ic_chevron_right'), 16, this.theme.textMuted)
            }
            .width('100%')
            .padding({ left: 16, right: 14, top: 13, bottom: 13 })
            .borderRadius(16)
            .backgroundColor(this.theme.bgPanel)
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              pressed: { .backgroundColor(this.theme.bgRaised) },
              normal: { .backgroundColor(this.theme.bgPanel) }
            })
            .onClick(() => {
              const ready = this.hosts.find((host) => host.credentialStatus === 'ready')
              if (ready) this.openHost(ready.id, undefined, false, 'tasks')
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: this.homeFeed.some((view) => view.connected) ? 84 : 24 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        if (this.homeFeed.some((view) => view.connected)) {
          Button({ type: ButtonType.Circle }) {
            this.vectorIcon($r('app.media.ic_plus'), 26, this.theme.onAccent)
          }.width(56).height(56).margin({ right: 16, bottom: 16 }).backgroundColor(this.theme.accentBlue)
            .accessibilityText('新建工作区').onClick(() => this.newWorkspaceFromHome())
        }
        }.width('100%').layoutWeight(1)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  private botSections(): HomeBotSection[] {
    const sections: HomeBotSection[] = []
    for (const row of this.homeBots.rows) {
      const key = row.placeKey ?? row.hostId
      const section = sections.find((value) => value.key === key)
      if (section) section.rows.push(row)
      else sections.push({ key, title: row.hostLabel ?? '', rows: [row] })
    }
    return sections
  }

  private newBotFromHome(): void {
    const hosts = this.hosts.filter((host) => this.homeBots.createHosts.includes(host.id))
    if (hosts.length === 1) this.openHost(hosts[0].id, undefined, false, 'bot-new')
    else if (hosts.length > 1) {
      showOrcaActionSheet(this.getUIContext(), { title: '选择电脑', message: '', sheets: hosts.map((host): SheetInfo => ({
        title: host.name, action: () => { this.openHost(host.id, undefined, false, 'bot-new') }
      })) }, this.theme)
    }
  }

  private botNotice(item: HomeBotUnavailable): string {
    if (item.reason === 'off') return `${item.desktopLabel || item.label} 关闭了 Bots`
    if (item.reason === 'update') return `请更新 ${item.label} 上的 Orca`
    return `${item.label} 当前不可用`
  }

  @Builder
  private botsTabContent() {
    Column() {
      Row() {
        Text('Bots').fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (this.homeBots.createHosts.length > 0) {
          this.iconButton($r('app.media.ic_plus'), '新建 Bot', () => this.newBotFromHome(), this.theme.textSecondary)
        }
      }.width('100%').height(this.topBarHeight(44)).padding({ left: 20, right: 8 + this.titleRightInset })
      if (!this.hosts.length) {
        this.centeredEmpty($r('app.media.ic_tab_bots'), '暂无 Bots', '配对一台电脑以查看它的 Bots。')
      } else {
        Scroll() {
          Column({ space: 16 }) {
            ForEach(this.botSections(), (section: HomeBotSection) => {
              this.feedRows(this.botSections().length > 1 ? section.title : '', section.rows, true, 2147483647)
            }, (section: HomeBotSection) => JSON.stringify(section))
            if (this.homeBots.awaiting && !this.homeBots.rows.length) {
              LoadingProgress().width(24).height(24).color(this.theme.textSecondary).margin({ top: 48 })
            } else if (!this.homeBots.rows.length && !this.homeBots.unavailable.length) {
              Text('暂无 Bots').fontSize(15).fontColor(this.theme.textSecondary).margin({ top: 36 })
            }
            ForEach(this.homeBots.unavailable, (item: HomeBotUnavailable) => {
              Text(this.botNotice(item)).fontSize(14).fontColor(this.theme.textSecondary)
            }, (item: HomeBotUnavailable) => JSON.stringify(item))
          }.width('100%').constraintSize({ maxWidth: 700 }).padding({ left: 16, right: 16, top: 6, bottom: 24 })
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
      }
    }.width('100%').layoutWeight(1)
  }

  @Builder
  private homeTabBar() {
    Column() {
      Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
      Row() {
        ForEach(this.tabs, (item: HomeTabSpec) => {
          Column({ space: 3 }) {
            this.vectorIcon(
              this.homeTab === item.id ? item.activeIcon : item.icon,
              24,
              this.homeTab === item.id ? this.theme.textPrimary : this.theme.textMuted
            )
            Text(item.label)
              .fontSize(10.5)
              .fontWeight(this.homeTab === item.id ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.homeTab === item.id ? this.theme.textPrimary : this.theme.textMuted)
              .maxLines(1)
          }
          .layoutWeight(1)
          .height(54)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .accessibilityText(item.label)
          .onClick(() => { this.homeTab = item.id })
        }, (item: HomeTabSpec) => item.id)
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 6, bottom: 8 })
    }
    .width('100%')
    .backgroundColor(this.theme.bgBase)
  }

  @Builder
  private home() {
    Column() {
      if (this.homeTab === 'feed') {
        this.feedTabContent()
      } else if (this.homeTab === 'bots') {
        this.botsTabContent()
      } else if (this.homeTab === 'agents') {
        OrcaHomeAgents({ theme: this.theme, hosts: this.hosts, feed: this.homeFeed, foreground: this.foreground,
          read: (options: HomeAgentOptions) => this.homeFeedSession?.agents(this.hosts, options) ?? { anyLive: false, sections: [] },
          refresh: async () => { await this.homeFeedSession?.refreshAgents() },
          activity: async (rows: HomeAgentRow[], action: string) => { await this.homeFeedSession?.setAgentActivity(rows, action) },
          onOpen: (row: HomeAgentRow, pane: boolean) => this.openFeedRow(row, pane), onNew: () => this.newWorkspaceFromHome() })
      } else if (this.homeTab === 'usage') {
        OrcaHomeUsage({ theme: this.theme, host: this.homeHost(this.usageHostId), canPick: this.hosts.length > 1,
          views: this.homeUsage, display: this.prefs?.usageDisplay ?? 'used',
          onPick: () => this.pickHomeHost('查看哪台电脑的用量', (id: string) => { this.usageHostId = id }), onRefresh: (id: string) => this.homeFeedSession?.refreshUsage(id),
          onAccounts: (id: string) => { this.openHost(id, undefined, false, 'accounts') } })
      } else {
        OrcaHomeAutomations({ theme: this.theme, host: this.homeHost(this.automationsHostId),
          canPick: this.hosts.length > 1, foreground: this.foreground,
          connected: this.hostIsLive(this.homeHost(this.automationsHostId)?.id),
          sessionFor: (id: string) => this.homeFeedSession?.automations(id),
          onPick: () => this.pickHomeHost('查看哪台电脑的自动化', (id: string) => { this.automationsHostId = id }),
          onOpen: (id: string, create: boolean) => { this.openHost(id, undefined, false, create ? 'automation-new' : 'automations') } })
      }
      this.homeTabBar()
    }
    .width('100%')
    .layoutWeight(1)
    .backgroundColor(this.theme.bgBase)
  }

  @Builder
  private pairingStatus() {
    Column() {
      this.navBar('', true)
      Column({ space: 6 }) {
        if (this.pairing) {
          if (this.pairSucceeded) {
            Row() {
              SymbolGlyph($r('sys.symbol.checkmark')).fontSize(22).fontColor([this.theme.bgBase])
            }.width(36).height(36).borderRadius(18).justifyContent(FlexAlign.Center)
              .backgroundColor(this.theme.statusGreen)
          } else {
            LoadingProgress().width(36).height(36).color(this.theme.textSecondary)
          }
          Text(this.pairSucceeded ? '已连接' : '正在连接…')
            .fontSize(14).fontColor(this.theme.textSecondary).margin({ top: 10 })
        } else {
          if (this.pairError) {
            SymbolGlyph($r('sys.symbol.warning')).fontSize(24).fontColor([this.theme.textMuted])
          } else {
            this.vectorIcon($r('app.media.ic_laptop'), 24, this.theme.textMuted)
          }
          Text(this.pairError ? '无法配对' : '要与这台电脑配对吗？')
            .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).margin({ top: 4 })
          Text(this.pairError || '只与你信任的电脑配对')
            .fontSize(13).lineHeight(17).fontColor(this.theme.textSecondary)
            .textAlign(TextAlign.Center).constraintSize({ maxWidth: 280 })
          if (this.pairError) {
            if (this.pairDetails.length > 0) {
              Button(this.showPairDetails ? '隐藏详情' : '详情', { type: ButtonType.Normal })
                .height(44).fontSize(12).fontColor(this.theme.textMuted).backgroundColor(Color.Transparent)
                .onClick(() => { this.showPairDetails = !this.showPairDetails })
              if (this.showPairDetails) {
                Scroll() {
                  Text(this.pairDetails.join('\n')).fontSize(11).lineHeight(15).fontFamily('monospace')
                    .fontColor(this.theme.textSecondary).copyOption(CopyOptions.LocalDevice)
                }.constraintSize({ maxHeight: 120, maxWidth: 300 })
              }
            }
            if (this.pairFromLink) {
              this.chipForPairing('返回首页', () => this.leavePanel())
            } else {
              Row({ space: 8 }) {
                this.chipForPairing(this.pairPasted ? '扫描二维码' : '粘贴配对码', () => {
                  if (this.pairPasted) this.scan()
                  else this.openPairPaste()
                })
                this.chipForPairing(this.pairPasted ? '粘贴配对码' : '重试', () => {
                  if (this.pairPasted) this.openPairPaste()
                  else this.scan()
                })
              }
            }
          }
        }
      }.width('100%').layoutWeight(1).padding(24).justifyContent(FlexAlign.Center)
      if (this.pairFromLink && !this.pairing && !this.pairError) {
        Column({ space: 8 }) {
          Button('配对', { type: ButtonType.Normal })
            .width('100%').height(48).borderRadius(12).fontSize(15).fontWeight(FontWeight.Medium)
            .backgroundColor(this.theme.textPrimary).fontColor(this.theme.bgBase)
            .enabled(this.validCode).onClick(() => this.confirmPairing())
          this.secondaryButton('取消', undefined, true, () => this.leavePanel())
        }.width('100%').padding({ left: 16, right: 16, bottom: 16 })
      }
    }.width('100%').layoutWeight(1).backgroundColor(this.theme.bgBase)
  }

  @Builder
  private chipForPairing(label: string, action: () => void) {
    Button(label, { type: ButtonType.Normal })
      .height(44).padding({ left: 12, right: 12 }).borderRadius(8)
      .fontSize(13).fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgRaised)
      .onClick(action)
  }

  @Builder
  private pairingPanel() {
    Column() {
      this.navBar('扫描二维码', true)
      Column({ space: 8 }) {
        if (this.scanning) {
          LoadingProgress().width(28).height(28).color(this.theme.textSecondary)
        } else {
          this.chipForPairing('扫描二维码', () => this.scan())
        }
        Text('将相机对准电脑上 Orca 中的二维码').fontSize(13).fontColor(this.theme.textSecondary)
          .textAlign(TextAlign.Center)
      }.layoutWeight(1).padding(24).justifyContent(FlexAlign.Center)
      this.secondaryButton('粘贴配对码', $r('app.media.ic_clipboard'), !this.scanning,
        () => this.openPairPaste(), true)
    }.width('100%').layoutWeight(1).backgroundColor(this.theme.bgBase)
  }

  @Builder
  private pairPasteSheet() {
    Column({ space: 8 }) {
      Row() {
        Button('取消', { type: ButtonType.Normal }).height(44).padding({ left: 8, right: 8 })
          .fontSize(15).fontColor(this.theme.textSecondary).backgroundColor(Color.Transparent)
          .onClick(() => { this.pairPasteOpen = false })
        Text('粘贴配对码').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          .layoutWeight(1).textAlign(TextAlign.Center)
        Button('保存', { type: ButtonType.Normal }).height(44).padding({ left: 8, right: 8 })
          .fontSize(15).fontColor(this.theme.textPrimary).backgroundColor(Color.Transparent)
          .enabled(this.pairText.trim().length > 0).onClick(() => this.submitPairPaste())
      }.width('100%')
      TextInput({ text: this.pairText, placeholder: 'orca://pair?code=... 或粘贴配对码' })
        .width('100%').height(44).fontSize(15).fontColor(this.theme.textPrimary)
        .placeholderColor(this.theme.textMuted).backgroundColor(this.theme.sheetGroup).borderRadius(10)
        .defaultFocus(true).maxLength(32768).enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => { if (this.pairPasteOpen) this.pairText = value })
        .onSubmit(() => this.submitPairPaste())
      Text('复制电脑上二维码下方显示的配对码').width('100%').fontSize(13).fontColor(this.theme.textSecondary)
    }.width('100%').padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  private editPanel() {
    Column() {
      this.navBar('编辑电脑', true)
      Scroll() {
        Column({ space: 16 }) {
          Column() {
            Column({ space: 6 }) {
              Text('电脑名称').fontSize(13).fontColor(this.theme.textSecondary)
              TextInput({ text: this.name, placeholder: '留空则使用桌面报告名称' })
                .fontSize(15)
                .fontColor(this.theme.textPrimary)
                .placeholderColor(this.theme.textMuted)
                .backgroundColor(this.theme.bgRaised)
                .borderRadius(10)
                .height(44)
                .onChange((value: string) => { this.name = value })
            }
            .width('100%')
            .padding(14)
            .alignItems(HorizontalAlign.Start)

            Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 14 })

            Column({ space: 6 }) {
              Text('桌面地址').fontSize(13).fontColor(this.theme.textSecondary)
              TextInput({ text: this.endpoint, placeholder: 'ws://192.168.x.x:port' })
                .type(InputType.URL)
                .fontSize(14)
                .fontFamily('monospace')
                .fontColor(this.theme.textPrimary)
                .placeholderColor(this.theme.textMuted)
                .backgroundColor(this.theme.bgRaised)
                .borderRadius(10)
                .height(44)
                .onChange((value: string) => { this.endpoint = value })
            }
            .width('100%')
            .padding(14)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)

          this.primaryButton('保存修改', undefined, true, false, () => this.saveHostEdit())

          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.trash')).fontSize(17).fontColor([this.theme.statusRed])
            Text('移除配对').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.statusRed)
          }
          .width('100%')
          .height(48)
          .borderRadius(12)
          .backgroundColor(this.theme.sheetGroup)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .stateStyles({
            pressed: { .opacity(0.7) },
            normal: { .opacity(1) }
          })
          .onClick(() => {
            if (this.selected) this.confirmRemoveHost(this.selected)
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 24 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.TopStart)
    }
    .width('100%')
    .layoutWeight(1)
    .backgroundColor(this.theme.groupedPage)
  }

  @Builder
  private settings() {
    Column() {
      Row() {
        this.iconButton($r('app.media.ic_chevron_left'), '返回', () => this.onBackPress())
        Text(this.settingsTitle()).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Center).layoutWeight(1)
        if (this.titleRightInset <= 0) Blank().width(44)
      }.width('100%').height(this.topBarHeight(52)).padding({ left: 8, right: 8 + this.titleRightInset }).backgroundColor(this.theme.groupedPage)
      OrcaSettings({
        settings: this.prefs,
        section: this.settingsSection,
        fit: this.fit,
        voice: this.voice,
        voiceBusy: this.voiceBusy,
        log: this.log,
        connection: this.connection,
        hasDesktop: !!this.desktop,
        version: desktopVersion,
        theme: this.theme,
        onSelectSection: (section: string) => {
          this.settingsSection = section
          if (section === 'voice' && this.desktop && this.isConnected()) this.loadVoice()
        },
        onChange: (key: string, value: string) => { this.updateSetting(key, value) },
        onSaveTerminalKeys: (value: string) => this.updateSetting('terminalKeys', value),
        onDesktopEdit: () => this.showHostEdit(this.hostId),
        onReconnect: () => { this.desktop?.retry(); this.leavePanel() },
        onFit: (value: string) => this.updateFit(value),
        onVoiceLoad: () => this.loadVoice(),
        onVoiceModel: (action: string, value: string) => this.changeVoice(action, value),
        onReadLog: () => {
          readConnectionLog(this.hostId).then((value) => { this.log = value }).catch(() => { this.message = '无法读取连接日志。' })
        },
        onLink: (url: string) => this.openLink(url)
      })
    }
    .width('100%')
    .layoutWeight(1)
    .backgroundColor(this.theme.groupedPage)
  }

  @Builder
  private catalogMenu() {
    Menu() {
      MenuItemGroup() {
        this.catalogMenuItem('刷新', 'refresh', this.isConnected())
        this.catalogMenuItem('任务', 'tasks', this.isConnected())
        this.catalogMenuItem('自动化', 'automations', this.isConnected())
        this.catalogMenuItem('账户', 'accounts', this.isConnected())
        if (this.catalogMenuMcp) {
          this.catalogMenuItem('MCP 服务器', 'mcp', this.isConnected())
        }
      }
      MenuItemGroup() {
        this.catalogMenuItem('编辑电脑', 'edit', true)
        this.catalogMenuItem('连接诊断', 'diagnostics', true)
      }
    }.width(252).backgroundColor(this.theme.bgRaised)
  }

  @Builder
  private catalogMenuItem(label: string, action: string, enabled: boolean) {
    MenuItem({ content: label }).height(44).contentFont({ size: 15.5 }).contentFontColor(this.theme.textPrimary)
      .enabled(enabled).onClick(() => this.selectCatalogAction(action))
  }

  @State private catalogMenuMcp: boolean = false

  private openCatalogMenu(): void {
    const desktop = this.desktop
    this.catalogMenuMcp = false
    this.catalogMenuOpen = true
    if (this.isConnected()) {
      void desktop?.supportsMcpServers().then((supported) => {
        if (this.desktop === desktop && this.catalogMenuOpen) this.catalogMenuMcp = supported
      }).catch(() => {})
    }
  }

  private selectCatalogAction(action: string): void {
    this.catalogMenuOpen = false
    if (action === 'edit') { void this.showHostEdit(this.hostId); return }
    if (action === 'diagnostics') { this.showHostDiagnostics(this.hostId); return }
    this.catalogMenuRequest = `${action}:${++this.catalogMenuSerial}`
  }

  @Builder
  private workspacePage() {
    Column() {
      if (!this.workspaceSession && (this.workspaceHasBack || !this.desktop)) {
        this.navBar(this.hosts.find((host) => host.id === this.hostId)?.name ?? 'Orca', true, true)
      } else if (!this.workspaceSession) {
        Row() {
          this.iconButton($r('app.media.ic_chevron_left'), '返回', () => { this.onBackPress() })
          Blank()
          Button({ type: ButtonType.Circle }) {
            this.vectorIcon($r('app.media.ic_more'), 21, this.theme.textSecondary)
          }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('更多操作')
            .onClick(() => this.openCatalogMenu())
            .bindMenu(this.catalogMenuOpen, this.catalogMenu(), { placement: Placement.BottomRight,
              onDisappear: () => this.catalogMenuOpen = false })
        }.width('100%').height(this.topBarHeight(52)).padding({ left: 12, right: 12 + this.titleRightInset })
      }
      if (this.desktop) {
        if (this.showConnectionBanner && !this.isConnected()) {
          Row({ space: 10 }) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(999)
              .backgroundColor(this.connection === 'auth-failed' ? this.theme.statusRed : this.theme.statusAmber)
            Text(this.connectionLabel())
              .fontSize(13)
              .fontColor(this.theme.textSecondary)
              .layoutWeight(1)
            Text('重连')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.theme.accentBlue)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(8)
              .backgroundColor(this.theme.bgRaised)
              .onClick(() => this.desktop?.retry())
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 6, bottom: 8 })
          .backgroundColor(this.theme.bgPanel)
        }
        OrcaWorkspaces({
          desktop: this.desktop,
          hostName: this.hosts.find((host) => host.id === this.hostId)?.name ?? 'Orca',
          catalogMenuRequest: this.catalogMenuRequest,
          connection: this.connection,
          connectionOutage: this.connectionOutage,
          notification: this.notification,
          initialView: this.initialWorkspaceView,
          backRequest: this.backRequest,
          foreground: this.foreground && this.panel === 'workspace',
          color: this.theme.textPrimary,
          muted: this.theme.textSecondary,
          surface: this.theme.bgPanel,
          pageColor: this.theme.bgBase,
          theme: this.theme,
          usageDisplay: this.prefs?.usageDisplay ?? 'used',
          terminalKeys: this.prefs?.terminalKeys ?? [],
          smartRail: this.prefs?.smartRail ?? false,
          terminalFontSize: this.prefs?.terminalSize ?? 13,
          terminalLineHeight: this.prefs?.terminalFont.lineHeight ?? 1,
          terminalFontFace: this.resolveTerminalFont(),
          terminalFontWeight: this.prefs?.terminalFont.weight ?? 400,
          terminalLayout: this.prefs?.split ?? 'auto',
          chatFontSize: this.prefs?.chat.size ?? 14,
          chatFontFace: this.resolveChatFont(),
          chatLineHeight: this.resolveChatLineHeight(),
          onDepth: (canBack: boolean) => { this.workspaceHasBack = canBack },
          onSessionScreen: (showing: boolean) => { this.workspaceSession = showing },
          onTextSettings: (section: string) => { this.showSettings(section) },
          onExit: () => this.goHome(),
          onLink: (value: string) => { this.link = visibleExternalLink(value) ?? '' },
          onRepair: () => { this.scanFromHome() }
        })
      } else {
        Column({ space: 14 }) {
          if (this.opening) {
            LoadingProgress().width(32).height(32).color(this.theme.textSecondary)
            Text('正在连接桌面…').fontSize(14).fontColor(this.theme.textSecondary)
          } else {
            SymbolGlyph($r('sys.symbol.warning')).fontSize(32).fontColor([this.theme.statusAmber])
            Text(this.message || '无法打开工作区。').fontSize(15).fontColor(this.theme.textPrimary)
            Column() {
              this.primaryButton('重试连接', $r('sys.symbol.arrow_clockwise'), true, false, () => this.openHost(this.hostId, this.notification))
            }.width(180)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding(24)
      }
      if (this.desktop && this.message) {
        Text(this.message)
          .fontColor(this.theme.statusRed)
          .fontSize(13)
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 10 })
          .backgroundColor(this.theme.bgPanel)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.theme.bgBase)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.hostId) {
        this.workspacePage()
      }
      if (this.panel !== 'workspace') {
        Column() {
          if (this.panel === 'home') this.home()
          else if (this.panel === 'pair') {
            if (this.pairing || this.pairFromLink || this.pairError) this.pairingStatus()
            else this.pairingPanel()
          }
          else if (this.panel === 'edit') this.editPanel()
          else this.settings()
          if (this.message && !(this.panel === 'pair' && (this.pairFromLink || this.pairing || this.pairError))) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.warning')).fontSize(16).fontColor([this.theme.statusRed])
              Text(this.message).fontColor(this.theme.statusRed).fontSize(13).layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 10, bottom: 12 })
            .backgroundColor(this.theme.bgPanel)
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor((this.panel === 'settings' || this.panel === 'edit') ? this.theme.groupedPage : this.theme.bgBase)
      }
      if (this.link) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#80000000')
            .onClick(() => { this.link = '' })
          Column({ space: 14 }) {
            Text('打开外部链接？')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.theme.textPrimary)
              .width('100%')
            Text(this.link)
              .fontSize(13)
              .fontFamily('monospace')
              .fontColor(this.theme.textSecondary)
              .maxLines(4)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Row({ space: 10 }) {
              Row() {
                Text('取消').fontSize(15).fontColor(this.theme.textSecondary)
              }
              .layoutWeight(1)
              .height(44)
              .borderRadius(12)
              .backgroundColor(this.theme.bgRaised)
              .justifyContent(FlexAlign.Center)
              .onClick(() => { this.link = '' })

              Row() {
                Text('打开').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.primaryButtonFg)
              }
              .layoutWeight(1)
              .height(44)
              .borderRadius(12)
              .backgroundColor(this.theme.primaryButtonBg)
              .justifyContent(FlexAlign.Center)
              .onClick(() => this.openLink(this.link))
            }.width('100%')
          }
          .width('86%')
          .padding(20)
          .borderRadius(20)
          .backgroundColor(this.theme.sheetGroup)
          .border({ width: 1, color: this.theme.floatingCardBorder })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.panel === 'settings' || this.panel === 'edit' ? this.theme.groupedPage : this.theme.bgBase)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .bindSheet($$this.pairPasteOpen, this.pairPasteSheet(), {
      height: SheetSize.FIT_CONTENT,
      backgroundColor: this.theme.sheetSurface,
      showClose: false
    })
  }
}
