import { text } from '@kit.ArkGraphics2D'
import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { bundleManager, common, ConfigurationConstant } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { util } from '@kit.ArkTS'
import { BusinessError, deviceInfo, pasteboard } from '@kit.BasicServicesKit'
import { socket } from '@kit.NetworkKit'
import { hilog } from '@kit.PerformanceAnalysisKit'
import { scanBarcode, scanCore } from '@kit.ScanKit'
import { launchIntents } from '../entryability/LaunchIntents'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint, resolveOrcaTheme } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'
import { OrcaHomeAgents } from './OrcaHomeAgents'
import { OrcaHomeAutomations } from './OrcaHomeAutomations'
import { OrcaHomeUsage } from './OrcaHomeUsage'
import { DiagnosticCheck, OrcaSettings } from './OrcaSettings'
import { OrcaWorkspaces } from './OrcaWorkspaces'
import {
  DesktopConnection, HomeFeedRow, HomeFeedSession, HomeHostOverview, HomeUsageView, HomeBotUnavailable, HomeBotsView, HomeAgentOptions, HomeAgentRow, HostUpdateStatus, MobileSettings, NotificationDestination, PairedHost, PairingAttempt, VoiceSetup, VoiceSettings,
  desktopVersion, settingsLocale, editHost, openDesktop, openDeviceLink, openNotificationSettings, pairedHosts, pairCodeValid, readConnectionLog,
  readNetworkSummary, readNotificationLink, readNotificationPermission, readSettings, removePairedHost, saveSetting, setAppForeground, startMobile, startPairCode,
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
const APP_VERSION = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName
const VOICE_POLL_INTERVAL_MS = 1500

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
  @State private showStartupProgress: boolean = false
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
  @State @Watch('applySystemBars') private workspaceTerminal: boolean = false
  @State private catalogMenuRequest: string = ''
  private catalogMenuSerial: number = 0
  @State private catalogMenuOpen: boolean = false
  @State private backRequest: number = 0
  @State private connection: string = ''
  @State private connectionOutage: boolean = false
  @State private showConnectionBanner: boolean = false
  private bannerTimer: number = -1
  @State private link: string = ''
  @State private labels: Record<string, string> = {}
  private activeLocale: string = ''
  @State @Watch('applyLanguage') private prefs?: MobileSettings = undefined
  @State @Watch('updateHomeFeed') private settingsSection: string = ''
  @State private fit: string = ''
  @State private pausedHosts: string[] = []
  @State private settingsHost: string = ''
  @State private voiceHost: string = ''
  private voiceEpoch: number = 0
  private logParent: string = ''
  @State private hostFitLabels: Record<string, string> = {}
  @State private voice?: VoiceSetup = undefined
  @State private voiceBusy: boolean = false
  @State private log: string = ''
  @State private notificationAllowed: boolean = true
  @State private notificationChecked: boolean = false
  @State private linkError: boolean = false
  @State private diagnosticStatus: string = 'idle'
  @State private diagnosticChecks: DiagnosticCheck[] = []
  @State private hostId: string = ''
  @State private hostUpdate?: HostUpdateStatus = undefined
  @State private hostUpdateBusy: boolean = false
  @State private hostUpdateError: string = ''
  private hostUpdateTimer: number = -1
  private hostUpdateEpoch: number = 0
  private diagnosticsHostId: string = ''
  private voicePollTimer: number = -1
  private notifPrompted: boolean = false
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

  private applyLanguage(): void {
    const locale = settingsLocale(this.prefs?.language ?? 'system')
    if (!this.ability || this.activeLocale === locale) return
    try {
      if (locale === 'zh') this.labels = {}
      else {
        const bytes = this.ability.resourceManager.getRawFileContentSync(`orca-mobile/labels/${locale}.json`)
        this.labels = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(bytes)) as Record<string, string>
      }
      this.activeLocale = locale
    } catch { this.message = '无法读取语言资源。' }
  }

  private label(text: string): string {
    return this.labels[text] ?? text
  }

  private computeDark(): boolean {
    if (this.prefs?.appearance === 'dark') return true
    if (this.prefs?.appearance === 'light') return false
    return this.systemDark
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

  private pageBackground(): string {
    if (this.panel === 'workspace' && this.workspaceTerminal) return this.theme.terminalBg
    return this.panel === 'settings' || this.panel === 'edit' ? this.theme.groupedPage : this.theme.bgBase
  }

  private applySystemBars(): void {
    const win = this.window
    if (!win) return
    const terminal = this.panel === 'workspace' && this.workspaceTerminal
    const barBg = this.pageBackground()
    const barFg = terminal ? this.theme.terminalFg : this.theme.textPrimary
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
          colorMode: terminal || this.computeDark()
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
    const fonts = text.FontCollection.getGlobalInstance()
    fonts.loadFontSync('JetBrainsMono', $rawfile('fonts/JetBrainsMono.ttf'))
    fonts.loadFontSync('FiraCode', $rawfile('fonts/FiraCode.ttf'))
    fonts.loadFontSync('GeistMono', $rawfile('fonts/GeistMono.ttf'))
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
    this.stopVoicePoll()
    this.stopHostUpdatePoll()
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
    // 仅慢启动时显示进度，避免与系统启动图标的淡出动画重叠。
    this.showStartupProgress = false
    const progressTimer = setTimeout(() => {
      if (this.alive) this.showStartupProgress = true
    }, 300)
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
    } finally {
      clearTimeout(progressTimer)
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
    if (this.foreground && this.loaded) this.applyLanguage()
    if (this.foreground && this.panel === 'settings') {
      if (this.settingsSection === 'notifications' || !this.settingsSection) this.refreshNotificationPermission()
      if (this.settingsSection === 'voice') {
        this.selectVoiceHost()
        this.syncVoicePoll()
      }
    } else if (!this.foreground) {
      this.stopVoicePoll()
    }
  }

  private updateHomeFeed(): void {
    const keepForTerminalSettings = this.panel === 'settings' && ((!this.desktop &&
      ['', 'terminal', 'voice', 'log'].includes(this.settingsSection)) || ['hosts', 'host'].includes(this.settingsSection))
    const keepForHostEdit = this.panel === 'edit' && !(this.desktop && this.selected && this.hostId === this.selected.id)
    if (!this.alive || !this.loaded || !this.foreground ||
      (this.panel !== 'home' && !keepForTerminalSettings && !keepForHostEdit) || this.hosts.length === 0) {
      this.homeFeedSession?.dispose()
      this.homeFeedSession = undefined
      this.clearLiveUsage()
      this.homeBots = { rows: [], awaiting: true, unavailable: [], createHosts: [] }
      return
    }
    if (this.homeFeedSession) return
    this.homeFeedSession = watchHomeFeed((view: HomeHostOverview) => {
      this.homeFeed = [...this.homeFeed.filter((row) => row.id !== view.id), view]
      if (this.panel === 'settings' && this.settingsSection === 'terminal' && view.connected &&
        (!this.hostFitLabels[view.id] || this.hostFitLabels[view.id] === '离线')) {
        void this.loadHostFit(view.id)
      }
      if (this.panel === 'settings' && this.settingsSection === 'voice') this.selectVoiceHost()
      if (this.panel === 'edit' && view.connected && this.selected?.id === view.id && !this.hostUpdate && !this.hostUpdateBusy) {
        void this.runHostUpdate(view.id, 'status')
      }
    }, (view: HomeUsageView) => {
      const stats = view.stats ?? this.homeUsage.find((row) => row.id === view.id)?.stats ?? null
      this.homeUsage = [...this.homeUsage.filter((row) => row.id !== view.id), {
        id: view.id, state: view.state, refreshing: view.refreshing, sections: view.sections, stats, refreshFailed: view.refreshFailed
      }]
    }, (view: HomeBotsView) => { this.homeBots = view }, this.desktop ? [...this.pausedHosts, this.hostId] : this.pausedHosts)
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
    if (this.panel !== 'pair' || panel !== 'pair') {
      this.backPanel = this.panel === 'settings' && (panel === 'pair' || panel === 'edit') ? 'settings' :
        this.hostId ? 'workspace' : 'home'
    }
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
      if (this.settingsSection === 'voice') { this.stopVoicePoll(); this.voiceEpoch++; this.voiceBusy = false; this.voice = undefined }
      if (this.settingsSection === 'about') this.linkError = false
      if (this.settingsSection === 'terminal-keys' || this.settingsSection === 'terminal-font') this.settingsSection = 'terminal'
      else if (this.settingsSection === 'language') this.settingsSection = 'appearance'
      else if (this.settingsSection === 'host') this.settingsSection = 'hosts'
      else if (this.settingsSection === 'log') { this.settingsSection = this.logParent; this.diagnosticsHostId = '' }
      else if (this.settingsSection.startsWith('troubleshoot-issue:')) this.settingsSection = 'troubleshoot'
      else if (this.settingsSection.startsWith('about-license:')) this.settingsSection = 'about-licenses'
      else if (this.settingsSection === 'about-licenses') this.settingsSection = 'about'
      else this.settingsSection = ''
      this.message = ''
      return
    }
    if (this.panel === 'edit') this.stopHostUpdatePoll()
    this.stopVoicePoll()
    this.linkError = false
    this.diagnosticsHostId = ''
    this.message = ''
    this.panel = this.backPanel
    if (this.backPanel === 'settings') this.backPanel = this.hostId ? 'workspace' : 'home'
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
        if (this.attempt === attempt) {
          this.openHost(hostId, undefined, true)
          void this.maybePromptNotificationsAfterPair()
        }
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
      this.hostUpdate = undefined
      this.hostUpdateError = ''
      this.showPanel('edit')
      void this.runHostUpdate(host.id, 'status')
    } catch { this.message = '无法读取配对的电脑。' }
  }

  private stopHostUpdatePoll(): void {
    if (this.hostUpdateTimer !== -1) {
      clearTimeout(this.hostUpdateTimer)
      this.hostUpdateTimer = -1
    }
    this.hostUpdateEpoch += 1
  }

  private syncHostUpdatePoll(hostId: string): void {
    if (this.hostUpdateTimer !== -1) {
      clearTimeout(this.hostUpdateTimer)
      this.hostUpdateTimer = -1
    }
    const state = this.hostUpdate?.state
    if (this.panel !== 'edit' || this.selected?.id !== hostId || (state !== 'checking' && state !== 'downloading')) return
    const epoch = this.hostUpdateEpoch
    this.hostUpdateTimer = setTimeout(() => {
      this.hostUpdateTimer = -1
      if (epoch !== this.hostUpdateEpoch || this.panel !== 'edit' || this.selected?.id !== hostId) return
      void this.runHostUpdate(hostId, 'status', true)
    }, 1500)
  }

  private async runHostUpdate(hostId: string, action: string, silent: boolean = false): Promise<void> {
    const useDesktop = this.desktop !== undefined && this.hostId === hostId && this.isConnected()
    if (!useDesktop && !this.homeFeedSession) {
      this.hostUpdateError = '正在连接该电脑，请稍候重试。'
      return
    }
    const epoch = this.hostUpdateEpoch
    if (!silent) {
      this.hostUpdateBusy = true
      this.hostUpdateError = ''
    }
    try {
      const result = useDesktop && this.desktop
        ? await this.desktop.hostUpdate(action)
        : await this.homeFeedSession!.hostUpdate(hostId, action)
      if (epoch !== this.hostUpdateEpoch || this.selected?.id !== hostId) return
      this.hostUpdate = result
      this.hostUpdateError = ''
      this.syncHostUpdatePoll(hostId)
    } catch (error) {
      if (epoch !== this.hostUpdateEpoch || this.selected?.id !== hostId) return
      if (!silent) this.hostUpdateError = (error as Error).message || '无法读取桌面更新状态。'
    } finally {
      if (epoch === this.hostUpdateEpoch && !silent) this.hostUpdateBusy = false
    }
  }

  private confirmHostUpdateInstall(hostId: string, targetVersion: string): void {
    showOrcaAlertDialog(this.getUIContext(), {
      title: '安装并重启桌面 Orca',
      message: `将安装 v${targetVersion} 并重启电脑上的 Orca，期间手机连接会短暂中断。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '安装并重启', action: () => { void this.runHostUpdate(hostId, 'install') } }
    })
  }

  private hostUpdateTitle(): string {
    const info = this.hostUpdate
    if (!info) return this.hostUpdateBusy ? '正在检查…' : '未读取状态'
    if (info.installing) return `正在安装 v${info.version}…`
    switch (info.state) {
      case 'checking': return '正在检查更新…'
      case 'not-available': return '已是最新版本'
      case 'available': return `发现新版本 v${info.version}`
      case 'downloading': return `正在下载 v${info.version}（${info.percent}%）`
      case 'downloaded': return `v${info.version} 已下载，等待安装`
      case 'error': return info.message || '更新检查失败'
      default: return '就绪'
    }
  }

  private hostUpdateSubtitle(): string {
    const info = this.hostUpdate
    if (this.hostUpdateError) return this.hostUpdateError
    if (!info) return '连接该电脑后可检查并安装桌面端更新'
    if (!info.automatic) {
      return `当前 v${info.appVersion} · 该安装方式需在电脑上手动更新`
    }
    return `${this.label('当前桌面版本')} v${info.appVersion}`
  }

  private showHostActions(host: PairedHost): void {
    showOrcaActionSheet(this.getUIContext(), {
      title: host.name,
      message: this.endpointHostLabel(host.endpoint),
      sheets: [
        { title: '编辑电脑', action: () => { this.showHostEdit(host.id) } },
        { title: '连接日志', action: () => { this.showSettings(''); void this.openLog(host.id) } },
        { title: '移除电脑', action: () => {
          this.selected = host
          this.confirmRemoveHost(host)
        } }
      ]
    }, this.theme)
  }

  private settingsAction(id: string, action: string): void {
    if (action === 'scan') { void this.scanFromHome(); return }
    if (action === 'paste') { this.openPairPaste(); return }
    const host = this.hosts.find((item: PairedHost) => item.id === id)
    if (!host) return
    if (action === 'credentials') {
      void this.loadHosts().catch(() => { this.message = '无法读取配对的电脑。' })
      return
    }
    if (action === 'show') { this.settingsHost = id; this.settingsSection = 'host' }
    if (action === 'edit') void this.showHostEdit(id)
    if (action === 'remove') this.confirmRemoveHost(host)
    if (action === 'log') void this.openLog(id)
    if (action === 'disconnect' || action === 'retry') {
      this.pausedHosts = this.pausedHosts.filter((key: string) => key !== id)
      if (action === 'disconnect') this.pausedHosts = [...this.pausedHosts, id]
      this.homeFeed = this.homeFeed.filter((row: HomeHostOverview) => row.id !== id)
      this.homeUsage = this.homeUsage.filter((row: HomeUsageView) => row.id !== id)
      if (id === this.hostId && this.desktop) {
        if (action === 'retry') { this.desktop.retry(); return }
        this.disposeWorkspace()
        this.hostId = ''
        this.notification = undefined
        this.backPanel = 'home'
      }
      if (this.homeFeedSession) this.homeFeedSession.setPaused(id, action === 'disconnect')
      else this.updateHomeFeed()
    }
  }

  private async openLog(id: string): Promise<void> {
    if (!id) { this.message = '尚未配对电脑，暂无连接日志。'; return }
    if (this.settingsSection !== 'log') this.logParent = this.settingsSection
    this.settingsSection = 'log'
    this.diagnosticsHostId = id
    this.log = ''
    try {
      const value = await readConnectionLog(id)
      if (id === this.diagnosticsHostId && this.settingsSection === 'log') this.log = value || '暂无日志记录。'
    } catch { this.message = '无法读取连接日志。' }
  }

  private showHostDiagnostics(hostId: string): void {
    this.diagnosticsHostId = hostId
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
      if (this.settingsHost === host.id) { this.settingsHost = ''; this.settingsSection = 'hosts' }
      this.pausedHosts = this.pausedHosts.filter((id: string) => id !== host.id)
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
    this.workspaceTerminal = false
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
    this.pausedHosts = this.pausedHosts.filter((id: string) => id !== hostId)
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
            if (next !== this.connection) {
              this.connection = next
              if (this.panel === 'settings' && this.settingsSection === 'voice') this.selectVoiceHost()
            }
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

  private stopVoicePoll(): void {
    if (this.voicePollTimer !== -1) {
      clearTimeout(this.voicePollTimer)
      this.voicePollTimer = -1
    }
  }

  private syncVoicePoll(): void {
    this.stopVoicePoll()
    const inFlight = this.voice?.models.some((model) => model.status === 'downloading' || model.status === 'extracting') ?? false
    if (!inFlight || !this.alive || !this.foreground || this.panel !== 'settings' || this.settingsSection !== 'voice' || !this.voiceConnection()) {
      return
    }
    this.voicePollTimer = setTimeout(() => {
      this.voicePollTimer = -1
      if (this.alive && this.foreground && this.panel === 'settings' && this.settingsSection === 'voice') {
        void this.loadVoice(true)
      }
    }, VOICE_POLL_INTERVAL_MS)
  }

  private refreshNotificationPermission(): void {
    readNotificationPermission().then((allowed) => {
      this.notificationAllowed = allowed
      this.notificationChecked = true
    }).catch(() => {})
  }

  private async maybePromptNotificationsAfterPair(): Promise<void> {
    if (this.notifPrompted || !this.alive) return
    const allowed = await readNotificationPermission().catch(() => false)
    if (allowed && this.prefs?.notifications) return
    this.notifPrompted = true
    showOrcaAlertDialog(this.getUIContext(), {
      title: '开启桌面事件通知？',
      message: '当 Agent 需要你的输入或完成任务时，在此设备上提醒你（连接桌面期间有效）。',
      primaryButton: { value: '暂不', action: () => {} },
      secondaryButton: { value: '开启通知', action: () => { void this.updateSetting('notifications', 'true') } }
    })
  }

  private async openSystemNotificationSettings(): Promise<void> {
    if (!this.ability) return
    try {
      await openNotificationSettings(this.ability)
      this.refreshNotificationPermission()
    } catch {
      this.message = '无法打开系统通知设置。'
    }
  }

  private async runDiagnostics(): Promise<void> {
    if (this.diagnosticStatus === 'running') return
    this.diagnosticStatus = 'running'
    this.diagnosticChecks = []
    const locale = this.activeLocale
    const checks: DiagnosticCheck[] = []
    try {
      if (this.hosts.length === 0) {
        checks.push({ label: '已配对电脑', status: 'warn', detail: '尚未配对任何电脑，请先扫描二维码配对。' })
      } else {
        const missing = this.hosts.filter((host) => host.credentialStatus === 'missing').length
        const unavailable = this.hosts.filter((host) => host.credentialStatus === 'temporarily-unavailable').length
        if (missing > 0) {
          checks.push({ label: '已配对电脑', status: 'fail', detail: `共 ${this.hosts.length} 台，其中 ${missing} 台凭据已失效，请重新配对。` })
        } else if (unavailable > 0) {
          checks.push({ label: '已配对电脑', status: 'warn', detail: `共 ${this.hosts.length} 台，其中 ${unavailable} 台凭据暂时不可用。` })
        } else {
          checks.push({ label: '已配对电脑', status: 'pass', detail: this.label('共 {{count}} 台，配对凭据均正常。').replace('{{count}}', String(this.hosts.length)) })
        }
      }

      const net = await readNetworkSummary()
      if (!net.isConnected) {
        checks.push({ label: '设备网络', status: 'fail', detail: '当前无可用网络连接，请检查 Wi-Fi 或蜂窝数据。' })
      } else {
        const kind = net.type === 'WIFI' ? 'Wi-Fi' : net.type === 'ETHERNET' ? '以太网' : net.type === 'CELLULAR' ? '蜂窝网络' : '已连接'
        const status = net.type === 'CELLULAR' ? 'warn' : 'pass'
        const detail = net.type === 'CELLULAR'
          ? `当前为${kind}${net.ip ? ` (${net.ip})` : ''}；局域网直连需连接同一 Wi-Fi。`
          : `${kind}${net.ip ? ` · ${net.ip}` : ''}`
        checks.push({ label: '设备网络', status, detail })
      }

      if (this.desktop) {
        if (this.isConnected()) {
          checks.push({ label: '桌面连接', status: 'pass', detail: this.connectionLabel() })
        } else if (this.connection === 'auth-failed') {
          checks.push({ label: '桌面连接', status: 'fail', detail: '桌面验证失败，请重新扫描二维码配对。' })
        } else {
          checks.push({ label: '桌面连接', status: 'warn', detail: `当前状态：${this.connectionLabel()}` })
        }
      } else {
        const liveCount = this.homeFeed.filter((view) => view.connected).length
        checks.push({
          label: '桌面连接',
          status: liveCount > 0 ? 'pass' : 'warn',
          detail: liveCount > 0 ? this.label('{{count}} 台电脑在线。').replace('{{count}}', String(liveCount)) : (this.hosts.length > 0 ? '当前未打开活跃桌面连接。' : '尚未连接电脑。')
        })
      }

      const notifAllowed = await readNotificationPermission()
      this.notificationAllowed = notifAllowed
      this.notificationChecked = true
      checks.push({
        label: '系统通知权限',
        status: notifAllowed ? 'pass' : 'warn',
        detail: notifAllowed ? '已允许 Orca 发送通知。' : '系统设置已禁用通知，前往“设置 → 通知”可重新开启。'
      })

      if (this.hosts.length > 0 && net.isConnected) {
        const host = this.hosts.find((item) => item.id === this.targetDiagnosticsHostId()) ?? this.hosts[0]
        const probe = await this.probeHostEndpoint(host.endpoint)
        checks.push({ label: `${this.label('主机可达性')} · ${host.name}`, status: probe.status, detail: probe.detail })
      }
    } catch {
      checks.push({ label: '诊断执行', status: 'fail', detail: '检查过程出错，请稍后重试。' })
    } finally {
      if (locale === this.activeLocale) {
        this.diagnosticChecks = checks
        this.diagnosticStatus = 'done'
      } else {
        this.diagnosticStatus = 'idle'
        if (this.panel === 'settings' && this.settingsSection === 'troubleshoot') void this.runDiagnostics()
      }
    }
  }

  private async probeHostEndpoint(raw: string): Promise<DiagnosticCheck> {
    const match = /^(wss?):\/\/(\[[^\]]+\]|[^:/?#]+)(?::(\d+))?/i.exec((raw || '').trim())
    if (!match) {
      return { label: '', status: 'warn', detail: '未识别的桌面地址格式。' }
    }
    const scheme = match[1].toLowerCase()
    const address = match[2].replace(/^\[|\]$/g, '')
    const port = match[3] ? Number(match[3]) : (scheme === 'wss' ? 443 : 80)
    const tcp = socket.constructTCPSocketInstance()
    const start = Date.now()
    try {
      await tcp.connect({ address: { address, port }, timeout: 2500 })
      const ms = Date.now() - start
      return { label: '', status: 'pass', detail: `${address}:${port} ${this.label('TCP 可达')} (${ms} ms)` }
    } catch {
      return { label: '', status: 'fail', detail: `无法连接到 ${address}:${port}（超时或被拒绝），请检查同一 Wi-Fi、防火墙或 Tailscale。` }
    } finally {
      try { await tcp.close() } catch {}
    }
  }

  private async copyConnectionLog(): Promise<void> {
    if (!this.log) return
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.log))
      this.message = ''
    } catch {
      this.message = '无法复制日志，请重试。'
    }
  }

  private targetDiagnosticsHostId(): string {
    return this.diagnosticsHostId || this.hostId || this.hosts[0]?.id || ''
  }

  private showSettings(section: string): void {
    this.stopVoicePoll()
    this.settingsSection = section
    this.fit = ''
    this.voice = undefined
    this.log = ''
    this.linkError = false
    this.diagnosticStatus = 'idle'
    this.diagnosticChecks = []
    this.showPanel('settings')
    readSettings().then((value) => { this.prefs = value; this.syncTheme() }).catch(() => { this.message = '无法读取设置。' })
    this.refreshNotificationPermission()
    if (this.desktop && this.isConnected()) {
      this.desktop.terminalFit().then((ms) => { this.fit = ms === null ? 'none' : String(ms) }).catch(() => {})
      if (section === 'voice') this.selectVoiceHost()
    }
    if (section === 'terminal' && !this.desktop) {
      this.updateHomeFeed()
      this.refreshAllHostFits()
    }
    if (section === 'troubleshoot') {
      void this.runDiagnostics()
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
      if (key === 'language' && this.settingsSection === 'language') this.settingsSection = 'appearance'
      if (key === 'notifications') this.refreshNotificationPermission()
      this.syncTheme()
    })
    this.settingsWrite = receipt.catch(() => {})
    try { await receipt; return true }
    catch (error) { this.message = (error as Error).message || '无法保存设置，请重试。'; return false }
  }

  private formatFitLabel(ms: number | null): string {
    if (ms === null) return '保留手机尺寸'
    if (ms === 60000) return '1 分钟后恢复'
    if (ms === 300000) return '5 分钟后恢复'
    if (ms === 1800000) return '30 分钟后恢复'
    return `${Math.round(ms / 1000)} 秒后恢复`
  }

  private async loadHostFit(hostId: string): Promise<void> {
    const session = this.homeFeedSession
    if (!session) return
    const next: Record<string, string> = {}
    Object.keys(this.hostFitLabels).forEach((k) => { next[k] = this.hostFitLabels[k] })
    next[hostId] = '…'
    this.hostFitLabels = next
    try {
      const ms = await session.terminalFit(hostId)
      const updated: Record<string, string> = {}
      Object.keys(this.hostFitLabels).forEach((k) => { updated[k] = this.hostFitLabels[k] })
      updated[hostId] = this.formatFitLabel(ms)
      this.hostFitLabels = updated
    } catch {
      const updated: Record<string, string> = {}
      Object.keys(this.hostFitLabels).forEach((k) => { updated[k] = this.hostFitLabels[k] })
      updated[hostId] = '离线'
      this.hostFitLabels = updated
    }
  }

  private refreshAllHostFits(): void {
    if (this.desktop) return
    const next: Record<string, string> = {}
    for (const host of this.hosts) {
      const live = this.homeFeed.some((view) => view.id === host.id && view.connected)
      next[host.id] = live ? '…' : '离线'
    }
    this.hostFitLabels = next
    for (const host of this.hosts) {
      if (this.homeFeed.some((view) => view.id === host.id && view.connected)) {
        void this.loadHostFit(host.id)
      }
    }
  }

  private pickHostFit(hostId: string): void {
    const host = this.hosts.find((item) => item.id === hostId)
    const session = this.homeFeedSession
    if (!host || !session) return
    const choices: Array<[string, number | null]> = [
      ['保留手机尺寸', null],
      ['1 分钟后恢复', 60000],
      ['5 分钟后恢复', 300000],
      ['30 分钟后恢复', 1800000]
    ]
    showOrcaActionSheet(this.getUIContext(), {
      title: host.name,
      message: this.label('离开应用时恢复桌面终端尺寸'),
      sheets: choices.map((entry): SheetInfo => ({
        title: this.label(entry[0]),
        action: () => {
          void session.setTerminalFit(hostId, entry[1]).then((saved) => {
            if (session !== this.homeFeedSession) return
            const updated: Record<string, string> = {}
            Object.keys(this.hostFitLabels).forEach((k) => { updated[k] = this.hostFitLabels[k] })
            updated[hostId] = this.formatFitLabel(saved)
            this.hostFitLabels = updated
          }).catch(() => { this.message = '无法保存桌面终端设置。' })
        }
      }))
    }, this.theme)
  }

  private async updateFit(value: string): Promise<void> {
    if (!this.desktop) return
    try {
      const ms = await this.desktop.setTerminalFit(value === 'none' ? null : Number(value))
      this.fit = ms === null ? 'none' : String(ms)
    } catch { this.message = '无法保存桌面终端设置。' }
  }

  private voiceConnection(): VoiceSettings | undefined {
    return this.desktop ?? this.homeFeedSession?.voiceSettings(this.voiceHost)
  }

  private selectVoiceHost(): void {
    const id = this.desktop ? (this.isConnected() ? this.hostId : '') : this.hosts.find((host: PairedHost) =>
      !!this.homeFeedSession?.voiceSettings(host.id))?.id ?? ''
    if (this.voiceHost === id && (this.voice || this.voiceBusy)) return
    this.voiceEpoch++
    this.voiceHost = id
    this.voice = undefined
    this.voiceBusy = false
    if (id) void this.loadVoice()
  }

  private async loadVoice(silent: boolean = false, action: string = '', value: string = ''): Promise<void> {
    const desktop = this.voiceConnection()
    if (!desktop || this.voiceBusy) return
    const epoch = ++this.voiceEpoch
    if (!silent) this.voiceBusy = true
    try {
      if (action === 'enabled') await desktop.setVoiceEnabled(value === 'true')
      else if (action === 'mode') await desktop.setVoiceMode(value)
      else if (action) await desktop.voiceModel(action, value)
      const setup = await desktop.voice()
      if (epoch !== this.voiceEpoch) return
      this.voice = setup
      this.syncVoicePoll()
    } catch {
      if (!silent && epoch === this.voiceEpoch) this.message = action ? '无法更新桌面语音设置。' : '无法读取桌面语音设置。'
    } finally {
      if (epoch === this.voiceEpoch) this.voiceBusy = false
    }
  }

  private changeVoice(action: string, value: string): void {
    void this.loadVoice(false, action, value)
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
    this.linkError = false
    const context = this.ability
    if (!context) return
    const opened = await openDeviceLink(context, url)
    if (!opened) {
      if (this.panel === 'settings' && this.settingsSection === 'about') this.linkError = true
      else this.message = '无法打开链接。'
    }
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

  private hostConnections(): Record<string, string> {
    const states: Record<string, string> = {}
    for (const view of this.homeFeed) states[view.id] = view.connection ?? (view.connected ? 'connected' : '')
    if (this.hostId) states[this.hostId] = this.connection
    return states
  }

  private hostStatusText(host: PairedHost): string {
    if (host.credentialStatus === 'missing') return '配对已失效 · 点击重新配对'
    if (host.credentialStatus === 'temporarily-unavailable') return '凭据暂时不可用'
    const info = this.homeFeed.find((row) => row.id === host.id)
    if (info && info.worktreeCount >= 0) {
      const machine = info.machine && info.machine.trim() !== host.name.trim() ? info.machine : ''
      const count = info.worktreeCount
      const workspaces = this.labels[count === 1 ? 'workspaceCount_one' : 'workspaceCount_other'] ?? '{{count}} 个工作区'
      const active = this.labels['activeCount'] ?? '{{count}} 个活跃'
      return [workspaces.replace('{{count}}', String(count)), active.replace('{{count}}', String(info.activeCount)), machine].filter((part) => !!part).join(' · ')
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
    if (this.settingsSection.startsWith('troubleshoot-issue:')) return '常见问题'
    if (this.settingsSection.startsWith('about-license:')) {
      return this.settingsSection.slice('about-license:'.length).replace(/\.txt$/i, '')
    }
    switch (this.settingsSection) {
      case 'hosts': return '已配对的电脑'
      case 'host': return this.hosts.find((host: PairedHost) => host.id === this.settingsHost)?.name ?? '电脑'
      case 'log': return '连接日志'
      case 'terminal-font': return '字体和字号'
      case 'language': return '语言'
      case 'appearance': return '外观'
      case 'notifications': return '通知'
      case 'voice': return '语音'
      case 'terminal': return '终端'
      case 'terminal-keys': return '快捷键'
      case 'chat': return '聊天'
      case 'browser': return '浏览器'
      case 'troubleshoot': return '连接诊断'
      case 'about': return '关于'
      case 'about-licenses': return '开源许可证'
      default: return '设置'
    }
  }

  @Builder
  private iconButton(icon: Resource, label: string, action: () => void) {
    Row() {
      Image(icon).width(21).height(21).objectFit(ImageFit.Contain)
        .colorFilter(orcaIconTint(this.theme.textSecondary))
    }
    .width(44)
    .height(44)
    .borderRadius(12)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .accessibilityText(this.label(label))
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
          Image(icon).width(18).height(18).objectFit(ImageFit.Contain)
            .colorFilter(orcaIconTint(this.theme.primaryButtonFg))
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
          Image(icon).width(17).height(17).objectFit(ImageFit.Contain)
            .colorFilter(orcaIconTint(this.theme.textSecondary))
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
      Image(icon).width(32).height(32).objectFit(ImageFit.Contain)
        .colorFilter(orcaIconTint(this.theme.textMuted))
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
          Image($r('app.media.ic_plus')).width(16).height(16).objectFit(ImageFit.Contain)
            .colorFilter(orcaIconTint(this.theme.accentBlue))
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
                  Image($r('app.media.ic_laptop')).width(18).height(18).objectFit(ImageFit.Contain)
                    .colorFilter(orcaIconTint(this.theme.textPrimary))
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
                  Image($r('app.media.ic_more')).width(18).height(18).objectFit(ImageFit.Contain)
                    .colorFilter(orcaIconTint(this.theme.textMuted))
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

                Image($r('app.media.ic_chevron_right')).width(16).height(16).objectFit(ImageFit.Contain)
                  .colorFilter(orcaIconTint(this.theme.textMuted))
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
              Image($r('app.media.ic_plus')).width(18).height(18).objectFit(ImageFit.Contain)
                .colorFilter(orcaIconTint(this.theme.accentBlue))
            }
            .width(36)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)

            Text(this.label('配对桌面'))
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
                Image($r('app.media.ic_tab_bots')).width(30).height(30).objectFit(ImageFit.Contain)
                  .colorFilter(orcaIconTint(this.theme.textMuted))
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
      this.navBar(this.label('动态'), false, true)
      if (!this.loaded) {
        if (this.startupError) {
          this.startupFailureView()
        } else if (this.showStartupProgress) {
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
            this.hostGroupSection('', this.label('台式机'), true)
            Row({ space: 12 }) {
              Row() {
                Image($r('app.media.ic_tab_feed')).width(18).height(18).objectFit(ImageFit.Contain)
                  .colorFilter(orcaIconTint(this.theme.textSecondary))
              }
              .width(36)
              .height(36)
              .borderRadius(10)
              .backgroundColor(this.theme.bgRaised)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)

              Column({ space: 2 }) {
                Text(this.label('任务')).fontSize(16).fontColor(this.theme.textPrimary)
                Text(this.label('浏览你的议题和评审')).fontSize(13).fontColor(this.theme.textSecondary)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Image($r('app.media.ic_chevron_right')).width(16).height(16).objectFit(ImageFit.Contain)
                .colorFilter(orcaIconTint(this.theme.textMuted))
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
            Image($r('app.media.ic_plus')).width(26).height(26).objectFit(ImageFit.Contain)
              .colorFilter(orcaIconTint(this.theme.onAccent))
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
          this.iconButton($r('app.media.ic_plus'), '新建 Bot', () => this.newBotFromHome())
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
            Image(this.homeTab === item.id ? item.activeIcon : item.icon)
              .width(24)
              .height(24)
              .objectFit(ImageFit.Contain)
              .colorFilter(orcaIconTint(this.homeTab === item.id ? this.theme.textPrimary : this.theme.textMuted))
            Text(this.label(item.label))
              .fontSize(10.5)
              .fontWeight(this.homeTab === item.id ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.homeTab === item.id ? this.theme.textPrimary : this.theme.textMuted)
              .maxLines(1)
          }
          .layoutWeight(1)
          .height(54)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .accessibilityText(this.label(item.label))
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
            Image($r('app.media.ic_laptop')).width(24).height(24).objectFit(ImageFit.Contain)
              .colorFilter(orcaIconTint(this.theme.textMuted))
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
      Row({ space: 8 }) {
        Image($r('app.media.ic_clipboard')).width(17).height(17).objectFit(ImageFit.Contain)
          .colorFilter(orcaIconTint(this.theme.textSecondary))
        Text(this.label('粘贴配对码'))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.theme.textSecondary)
      }
      .width('100%')
      .height(44)
      .borderRadius(12)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .opacity(!this.scanning ? 1 : 0.4)
      .enabled(!this.scanning)
      .stateStyles({
        pressed: { .backgroundColor(this.theme.bgRaised) },
        normal: { .backgroundColor(Color.Transparent) }
      })
      .onClick(() => this.openPairPaste())
    }.width('100%').layoutWeight(1).backgroundColor(this.theme.bgBase)
  }

  @Builder
  private pairPasteSheet() {
    Column({ space: 8 }) {
      Row() {
        Button(this.label('取消'), { type: ButtonType.Normal }).height(44).padding({ left: 8, right: 8 })
          .fontSize(15).fontColor(this.theme.textSecondary).backgroundColor(Color.Transparent)
          .onClick(() => { this.pairPasteOpen = false })
        Text(this.label('粘贴配对码')).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          .layoutWeight(1).textAlign(TextAlign.Center)
        Button(this.label('保存'), { type: ButtonType.Normal }).height(44).padding({ left: 8, right: 8 })
          .fontSize(15).fontColor(this.theme.textPrimary).backgroundColor(Color.Transparent)
          .enabled(this.pairText.trim().length > 0).onClick(() => this.submitPairPaste())
      }.width('100%')
      TextInput({ text: this.pairText, placeholder: 'orca://pair?code=... 或粘贴配对码' })
        .width('100%').height(44).fontSize(15).fontColor(this.theme.textPrimary)
        .placeholderColor(this.theme.textMuted).backgroundColor(this.theme.sheetGroup).borderRadius(10)
        .defaultFocus(true).maxLength(32768).enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => { if (this.pairPasteOpen) this.pairText = value })
        .onSubmit(() => this.submitPairPaste())
      Text(this.label('复制电脑上二维码下方显示的配对码')).width('100%').fontSize(13).fontColor(this.theme.textSecondary)
    }.width('100%').padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  private editPanel() {
    Column() {
      this.navBar(this.label('编辑电脑'), true)
      Scroll() {
        Column({ space: 16 }) {
          Column() {
            Column({ space: 6 }) {
              Text(this.label('电脑名称')).fontSize(13).fontColor(this.theme.textSecondary)
              TextInput({ text: this.name, placeholder: this.label('留空则使用桌面报告名称') })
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
              Text(this.label('桌面地址')).fontSize(13).fontColor(this.theme.textSecondary)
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

          this.primaryButton(this.label('保存修改'), undefined, true, false, () => this.saveHostEdit())

          Column({ space: 10 }) {
            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Text(this.label('桌面 Orca 更新')).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
                Text(this.label(this.hostUpdateTitle()))
                  .fontSize(13.5)
                  .fontColor(this.hostUpdate?.state === 'error' ? this.theme.statusRed
                    : this.hostUpdate?.state === 'available' || this.hostUpdate?.state === 'downloaded' ? this.theme.accentBlue
                    : this.theme.textSecondary)
                Text(this.hostUpdateSubtitle())
                  .fontSize(12.5)
                  .lineHeight(17)
                  .fontColor(this.hostUpdateError ? this.theme.statusRed : this.theme.textMuted)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')

            Row({ space: 8 }) {
              if (this.hostUpdate?.state === 'available' && this.hostUpdate.automatic) {
                Button(this.hostUpdateBusy ? '开始下载…' : '下载更新', { type: ButtonType.Normal })
                  .height(36)
                  .padding({ left: 14, right: 14 })
                  .borderRadius(10)
                  .fontSize(13.5)
                  .fontColor(this.theme.primaryButtonFg)
                  .backgroundColor(this.theme.primaryButtonBg)
                  .enabled(!this.hostUpdateBusy)
                  .onClick(() => { if (this.selected) void this.runHostUpdate(this.selected.id, 'download') })
              } else if (this.hostUpdate?.state === 'downloaded' && this.hostUpdate.automatic && !this.hostUpdate.installing) {
                Button(this.label('安装并重启'), { type: ButtonType.Normal })
                  .height(36)
                  .padding({ left: 14, right: 14 })
                  .borderRadius(10)
                  .fontSize(13.5)
                  .fontColor(this.theme.primaryButtonFg)
                  .backgroundColor(this.theme.primaryButtonBg)
                  .enabled(!this.hostUpdateBusy)
                  .onClick(() => {
                    if (this.selected && this.hostUpdate) {
                      this.confirmHostUpdateInstall(this.selected.id, this.hostUpdate.version)
                    }
                  })
              }
              Button(this.label(this.hostUpdateBusy ? '检查中…' : '检查更新'), { type: ButtonType.Normal })
                .height(36)
                .padding({ left: 14, right: 14 })
                .borderRadius(10)
                .fontSize(13.5)
                .fontColor(this.theme.textPrimary)
                .backgroundColor(this.theme.bgRaised)
                .enabled(!this.hostUpdateBusy && this.hostUpdate?.state !== 'checking' && this.hostUpdate?.state !== 'downloading')
                .onClick(() => { if (this.selected) void this.runHostUpdate(this.selected.id, 'check') })
            }
            .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
          .alignItems(HorizontalAlign.Start)

          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.trash')).fontSize(17).fontColor([this.theme.statusRed])
            Text(this.label('移除配对')).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.statusRed)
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
        Text(this.settingsSection === 'host' ? this.settingsTitle() : this.label(this.settingsTitle())).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Center).layoutWeight(1)
        if (this.titleRightInset <= 0) Blank().width(44)
      }.width('100%').height(this.topBarHeight(52)).padding({ left: 8, right: 8 + this.titleRightInset }).backgroundColor(this.theme.groupedPage)
      OrcaSettings({
        settings: this.prefs, labels: this.labels,
        section: this.settingsSection,
        fit: this.fit,
        hostFitLabels: this.hostFitLabels,
        voice: this.voice,
        voiceBusy: this.voiceBusy,
        log: this.log,
        connection: this.connection,
        hasDesktop: this.settingsSection === 'voice' ? !!this.voiceHost : !!this.desktop,
        hostName: this.hosts.find((host) => host.id === (this.settingsSection === 'voice' ? this.voiceHost : this.hostId))?.name ?? '',
        hosts: this.hosts,
        settingsHost: this.settingsHost,
        hostConnections: this.hostConnections(),
        pausedHosts: this.pausedHosts,
        onHostAction: (id: string, action: string) => this.settingsAction(id, action),
        notificationAllowed: this.notificationAllowed,
        notificationChecked: this.notificationChecked,
        linkError: this.linkError,
        diagnosticStatus: this.diagnosticStatus,
        diagnosticChecks: this.diagnosticChecks,
        version: desktopVersion,
        appVersion: APP_VERSION,
        theme: this.theme,
        onSelectSection: (section: string) => {
          this.stopVoicePoll()
          this.linkError = false
          this.settingsSection = section
          if (section === 'hosts') this.updateHomeFeed()
          if (section === 'notifications') this.refreshNotificationPermission()
          if (section === 'terminal' && !this.desktop) {
            this.updateHomeFeed()
            this.refreshAllHostFits()
          }
          if (section === 'voice') this.selectVoiceHost()
          if (section === 'troubleshoot') void this.runDiagnostics()
        },
        onChange: (key: string, value: string) => { this.updateSetting(key, value) },
        onSaveTerminalKeys: (value: string) => this.updateSetting('terminalKeys', value),
        onDesktopEdit: () => {
          const target = this.targetDiagnosticsHostId()
          if (target) this.showHostEdit(target)
        },
        onReconnect: () => { this.desktop?.retry(); this.leavePanel() },
        onFit: (value: string) => this.updateFit(value),
        onPickHostFit: (hostId: string) => this.pickHostFit(hostId),
        onVoiceLoad: () => this.loadVoice(),
        onVoiceMode: (mode: string) => this.changeVoice('mode', mode),
        onVoiceModel: (action: string, value: string) => this.changeVoice(action, value),
        onOpenNotificationSettings: () => { void this.openSystemNotificationSettings() },
        onRunDiagnostics: () => { void this.runDiagnostics() },
        onReadLog: () => { void this.openLog(this.targetDiagnosticsHostId()) },
        onCopyLog: () => { void this.copyConnectionLog() },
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
        MenuItem({ content: '刷新' }).height(44).contentFont({ size: 15.5 }).contentFontColor(this.theme.textPrimary)
          .enabled(this.isConnected()).onClick(() => this.selectCatalogAction('refresh'))
        MenuItem({ content: '任务' }).height(44).contentFont({ size: 15.5 }).contentFontColor(this.theme.textPrimary)
          .enabled(this.isConnected()).onClick(() => this.selectCatalogAction('tasks'))
        MenuItem({ content: '自动化' }).height(44).contentFont({ size: 15.5 }).contentFontColor(this.theme.textPrimary)
          .enabled(this.isConnected()).onClick(() => this.selectCatalogAction('automations'))
        MenuItem({ content: '账户' }).height(44).contentFont({ size: 15.5 }).contentFontColor(this.theme.textPrimary)
          .enabled(this.isConnected()).onClick(() => this.selectCatalogAction('accounts'))
        if (this.catalogMenuMcp) {
          MenuItem({ content: 'MCP 服务器' }).height(44).contentFont({ size: 15.5 }).contentFontColor(this.theme.textPrimary)
            .enabled(this.isConnected()).onClick(() => this.selectCatalogAction('mcp'))
        }
      }
      MenuItemGroup() {
        MenuItem({ content: '编辑电脑' }).height(44).contentFont({ size: 15.5 }).contentFontColor(this.theme.textPrimary)
          .onClick(() => this.selectCatalogAction('edit'))
        MenuItem({ content: '连接诊断' }).height(44).contentFont({ size: 15.5 }).contentFontColor(this.theme.textPrimary)
          .onClick(() => this.selectCatalogAction('diagnostics'))
      }
    }.width(252).backgroundColor(this.theme.bgRaised)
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
            Image($r('app.media.ic_more')).width(21).height(21).objectFit(ImageFit.Contain)
              .colorFilter(orcaIconTint(this.theme.textSecondary))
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
          echoMode: this.prefs?.echoMode ?? 'off', echoStyle: this.prefs?.echoStyle ?? 'underline',
          compactFolders: this.prefs?.compactFolders ?? false,
          terminalFontSize: this.prefs?.terminalSize ?? 13,
          terminalLineHeight: this.prefs?.terminalFont.lineHeight ?? 1,
          terminalFontFace: this.prefs?.terminalFontFace ?? 'monospace',
          terminalFontWeight: this.prefs?.terminalFont.weight ?? 400,
          terminalLayout: this.prefs?.split ?? 'auto', labels: this.labels,
          onTerminalLayout: (layout: string) => { void this.updateSetting('terminalSplit', layout) },
          chatFontSize: this.prefs?.chat.size ?? 14,
          chatFontFace: this.resolveChatFont(),
          chatLineHeight: this.resolveChatLineHeight(),
          onDepth: (canBack: boolean) => { this.workspaceHasBack = canBack },
          onSessionScreen: (showing: boolean, terminal: boolean) => {
            this.workspaceSession = showing
            this.workspaceTerminal = showing && terminal
          },
          onTextSettings: (section: string) => { this.showSettings(section) },
          onChatFontSize: (size: number) => { void this.updateSetting('chat-size', String(size)) },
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
    .backgroundColor(this.workspaceTerminal ? this.theme.terminalBg : this.theme.bgBase)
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
    .backgroundColor(this.pageBackground())
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .bindSheet($$this.pairPasteOpen, this.pairPasteSheet(), {
      height: SheetSize.FIT_CONTENT,
      backgroundColor: this.theme.sheetSurface,
      showClose: false
    })
  }
}
