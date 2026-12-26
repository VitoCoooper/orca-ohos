import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { pasteboard } from '@kit.BasicServicesKit'
import { OrcaBotGroups } from './OrcaBotGroups'
import { OrcaBotItems } from './OrcaBotItems'
import { OrcaBotSettings } from './OrcaBotSettings'
import { OrcaMcp } from './OrcaMcp'
import { OrcaReviewCreate } from './OrcaReviewCreate'
import { OrcaGitHistory } from './OrcaGitHistory'
import { OrcaAccounts } from './OrcaAccounts'
import { OrcaQuickCommands } from './OrcaQuickCommands'
import {
  AgentHistoryDestination, AgentHistorySession, AutomationSession, BotChatsSession, BotDestination, BotGroupManager, BotImportDirectory, BotItemsSession, BotSettingsSession, BrowserProfile, ChatMailDestination, ChatSession, ChatSnapshot, CreatedWorkspace, DesktopConnection, DesktopItem, FileDecoration, FileDirectoryState, FileEntry, FileRowDisplay, FileSearchResult, FileTreeRow, fileSearchRows, fileTreeRows, terminalPaneDirection, windowFitsSideBySide, vibrate,
  FilePreview, FileUploadOutcome, GitBranchChanges, GitEntry, GitHistorySession, GitSnapshot, GitTreeRow, gitTreeRows, LegacyFileDirectory, McpSession, NewTabAgent, NewTabOptions, PickedUploadFile, ReviewCreateSession, HomeFeedRow, HomeHostOverview, NewBotTemplate, NotificationDestination, PullRequestSession, SessionTab,
  ChatFileTarget, QuickCommandRun, QuickCommands, scrollOffsetForPreviewLine, textOffsetForLineColumn, TerminalChatViews, TerminalKey, TerminalSession, TerminalTranscriptSession, WorkspaceCardAgent, WorkspaceCatalog, WorkspaceCreation,
  WorkspaceFilterOption, WorkspaceRemoval, WorkspaceRow, WorkspaceSection, WorkspaceStatusOption, WorkspaceViewChoice
} from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'
import { OrcaButtonStyle, orcaButton } from '../theme/OrcaButtonStyle'
import { OrcaChat } from './OrcaChat'
import { OrcaBrowser } from './OrcaBrowser'
import { OrcaGroup } from './OrcaGroup'
import { OrcaMarkdown } from './OrcaMarkdown'
import { OrcaTerminal } from './OrcaTerminal'
import { OrcaTasks } from './OrcaTasks'
import { OrcaPullRequest } from './OrcaPullRequest'
import { OrcaAutomations } from './OrcaAutomations'
import { OrcaWorkspaceCreate } from './OrcaWorkspaceCreate'
import { OrcaAgentHistory } from './OrcaAgentHistory'
import { OrcaImagePreview } from './OrcaImagePreview'

interface FileUploadRow {
  id: string
  name: string
  parent: string
  byteLength: number
  sentBytes: number
  status: string
  copyName: string
  message: string
}

interface FileUploadPatch {
  sentBytes?: number
  status?: string
  copyName?: string
  message?: string
}

@Component
export struct OrcaWorkspaces {
  @StorageProp('orcaTitleRightInset') private titleRightInset: number = 0
  @StorageProp('orcaTitleBarHeight') private titleBarHeight: number = 0
  @Prop desktop?: DesktopConnection = undefined
  @Prop hostName: string = ''
  @Prop @Watch('catalogMenuChanged') catalogMenuRequest: string = ''
  @Prop @Watch('connectedChanged') connection: string = ''
  @Prop connectionOutage: boolean = false
  @Prop @Watch('notificationChanged') notification?: NotificationDestination = undefined
  @Prop @Watch('initialViewChanged') initialView: string = ''
  @Prop @Watch('handleBackRequest') backRequest: number = 0
  @Prop @Watch('presenceChanged') foreground: boolean = true
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  @Prop pageColor: string = '#141414'
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop terminalKeys: TerminalKey[] = []
  @Prop smartRail: boolean = false
  @Prop @Watch('updateFileTree') compactFolders: boolean = false
  @Prop echoMode: string = 'off'
  @Prop echoStyle: string = 'underline'
  @Prop terminalFontSize: number = 13
  @Prop terminalFontFace: string = 'monospace'
  @Prop terminalFontWeight: number = 400
  @Prop terminalLineHeight: number = 1
  @Prop terminalLayout: string = 'auto'
  @Prop labels: Record<string, string> = {}
  onTerminalLayout: (layout: string) => void = () => {}
  @Prop usageDisplay: string = 'used'
  @Prop chatFontSize: number = 14
  @Prop chatFontFace: string = 'sans-serif'
  @Prop chatLineHeight: number = 21
  onDepth: (canBack: boolean) => void = () => {}
  onSessionScreen: (showing: boolean, terminal: boolean) => void = () => {}
  onTextSettings: (section: string) => void = () => {}
  onChatFontSize: (size: number) => void = () => {}
  onExit: () => void = () => {}
  onLink: (url: string) => void = () => {}
  onRepair: () => void = () => {}
  @State private workspaces: WorkspaceRow[] = []
  @State private workspaceView?: WorkspaceCatalog = undefined
  @State private workspaceSections: WorkspaceSection[] = []
  @State private expandedCardAgents: string[] = []
  private workspaceScroller: ListScroller = new ListScroller()
  private cardClock: number = -1
  @State private optionsOpen: boolean = false
  @State private optionsPage: string = ''
  @State private optionsError: string = ''
  @State private overview?: HomeHostOverview = undefined
  @State private collapsedSections: string[] = []
  @State private workspaceStatuses: WorkspaceStatusOption[] = []
  @State private removeOpen: boolean = false
  @State private removal?: WorkspaceRemoval = undefined
  @State private removalName: string = ''
  @State private removalBranch: string = ''
  @State private removalScript: string = ''
  @State private removalError: string = ''
  @State private archiveFailed: boolean = false
  private chooseArchive?: (choice: string) => void
  @State private renameOpen: boolean = false
  @State private renameDraft: string = ''
  @State private renameError: string = ''
  @State private catalogWriting: boolean = false
  @State private offlineWorkspaces: WorkspaceRow[] = []
  private terminalRenameTarget?: SessionTab
  private workspaceMenuRead: number = 0
  private gitFromCatalog: boolean = false
  @State private botCreateOpen: boolean = false
  @State private botSettingsBack: number = 0
  private botSettingsSession?: BotSettingsSession
  @State private botItemsBack: number = 0
  private botItemsSession?: BotItemsSession
  private botChatsSession?: BotChatsSession
  private botPanelTab: string = 'items'
  private botPanelFromSession: boolean = false
  private botItemsName: string = ''
  @State private botCreating: boolean = false
  @State private botName: string = ''
  @State private botPurpose: string = ''
  @State private botMascot: string = ''
  @State private botComputers: DesktopItem[] = []
  @State private botComputer: string = ''
  @State private botAgents: DesktopItem[] = []
  @State private botAgent: string = ''
  @State private botTemplates: NewBotTemplate[] = []
  @State private botTemplatesOpen: boolean = false
  @State private botTemplateDetail?: NewBotTemplate = undefined
  @State private botTemplateSearch: string = ''
  @State private botTemplateCategory: string = ''
  @State private botTemplateId: string = ''
  @State private botImportOpen: boolean = false
  @State private botImports: DesktopItem[] = []
  @State private botImportId: string = ''
  @State private botImportLoading: boolean = false
  @State private botExportOpen: boolean = false
  @State private botFoldersOpen: boolean = false
  @State private botImportFolder?: BotImportDirectory = undefined
  @State private botExportFolder?: BotImportDirectory = undefined
  @State private botExportReply: string = ''
  private botFolderPath: string[] = []
  private botImportRead: number = 0
  @State private botChoicesLoading: boolean = false
  @State private botCreateError: string = ''
  private botChoicesRead: number = 0
  private renameTarget?: WorkspaceRow
  @State private catalogLoaded: boolean = false
  @State private catalogError: string = ''
  @State private showCatalogDetails: boolean = false
  @State private selected?: WorkspaceRow = undefined
  @State private screen: string = 'catalog'
  @State private query: string = ''
  @State private notice: string = ''
  @State private loading: boolean = false
  @State private tabs: SessionTab[] = []
  @State private tab?: SessionTab = undefined
  @State private botDraftSession: string = ''
  @State private botDraft: string = ''
  @State @Watch('syncSessionScreen') private terminal?: TerminalSession = undefined
  @State private terminalRevision: number = 0
  @State private secondTerminal?: TerminalSession = undefined
  @State private secondRevision: number = 0
  @State private split: boolean = false
  @State private paneWidth: number = 0
  @State private paneHeight: number = 0
  @State private chat?: ChatSession = undefined
  @State private terminalTranscript?: TerminalTranscriptSession = undefined
  private terminalChatViews: TerminalChatViews = { defaultView: 'terminal', tabs: [] }
  @State private chatSnapshot?: ChatSnapshot = undefined
  @State private chatBackRequest: number = 0
  @State private fileTree: FileTreeRow[] = []
  @State private openFolders: string[] = []
  @State private rootLoading: boolean = false
  @State private rootError: string = ''
  @State private legacyFilesTruncated: boolean = false
  @State private canUploadFiles: boolean = false
  @State private fileUploads: FileUploadRow[] = []
  private uploadGeneration: number = 0
  private legacyFileList: boolean = false
  private folders: Map<string, FileDirectoryState> = new Map<string, FileDirectoryState>()
  @State private fileQuery: string = ''
  @State private fileMatches: FileSearchResult[] = []
  private remoteFileMatches: FileSearchResult[] = []
  @State private fileSearchLoading: boolean = false
  @State private fileSearchError: string = ''
  private fileSearchTimer: number = -1
  private fileSearchRequest: number = 0
  private fileAnswerQuery: string = ''
  private fileReturnTab: string = ''
  private fileFromChat: boolean = false
  private fileTarget?: ChatFileTarget
  private fileLine: number = 0
  private revealFileLine: boolean = false
  @State private fileOffset: number = -1
  private fileScroller: Scroller = new Scroller()
  @State private fileDecorations: Map<string, FileDecoration> = new Map<string, FileDecoration>()
  private stopFileStatus?: () => void
  private fileStatusTimer: number = -1
  private fileStatusRequest: number = 0
  @State private mediaType: string = ''
  @State private mediaBusy: boolean = false
  @State private file?: FilePreview = undefined
  @State private fileSource: boolean = false
  @State private fileReadError: string = ''
  @State private fileImageError: boolean = false
  @State private imageReset: number = 0
  private imageZoomed: boolean = false
  @State private path: string = ''
  @State private git: GitEntry[] = []
  @State private gitSnapshot?: GitSnapshot = undefined
  @State private gitUncertain: boolean = false
  @StorageLink('orcaGitTreeView') private gitTreeView: boolean = false
  @State private gitCollapsedDirs: string[] = []
  @State private gitBranchCollapsedDirs: string[] = []
  @State private branches: DesktopItem[] = []
  @State private branchQuery: string = ''
  @State private branchChanges?: GitBranchChanges = undefined
  @State private branchLoading: boolean = false
  @State private branchNotice: string = ''
  @State private prBack: number = 0
  private prSession?: PullRequestSession
  @State private historyBack: number = 0
  private historySession?: AgentHistorySession
  private historyWorkspace?: WorkspaceRow
  private historyFromSession: boolean = false
  private historyPickingHandoff: boolean = false
  private reviewCreate?: ReviewCreateSession
  @State private reviewCreateBack: number = 0
  private gitHistory?: GitHistorySession
  @State private gitHistoryBack: number = 0
  @State private diff: string = ''
  @State private items: DesktopItem[] = []
  @State private collection: string = ''
  @State private newTabOpen: boolean = false
  @State private sessionSidebarOpen: boolean = false
  @State private sessionMenuOpen: boolean = false
  @State private sessionMenuHistory: boolean = false
  @State private newTabOptions?: NewTabOptions = undefined
  @State private newTabBusy: boolean = false
  @State private newTabError: string = ''
  @State private newTabMode: string = ''
  @State private profilePicker: boolean = false
  @State private newTabProfile: string = ''
  @State private browserFocusPage: string = ''
  private newTabRead: number = 0
  @State private workspaceBack: number = 0
  private workspaceCreation?: WorkspaceCreation
  @State private editingFile: boolean = false
  @State private fileDraft: string = ''
  @State private gitMessage: string = ''
  @State private gitAi: boolean = false
  @State private generatingCommit: boolean = false
  private generationRun: number = 0
  @State private hasStaged: boolean = false
  @State private taskHasBack: boolean = false
  @State private taskBack: number = 0
  @State private automationBack: number = 0
  private automationSession?: AutomationSession
  private quickCommands?: QuickCommands
  @State private quickBack: number = 0
  @State private activeGroup: string = ''
  private fromBots: boolean = false
  private routeEpoch: number = 0
  @State private paneEpoch: number = 0
  private catalogRead: number = 0
  private stopTabs?: () => void
  private mounted: boolean = false
  private pendingNotification?: NotificationDestination
  private pendingInitialView: string = ''
  private pendingPane: string = ''
  private pendingBotId?: string
  private tabsRevision: number = 0
  @State private tabsLoading: boolean = false
  @State private tabsError: string = ''
  private secondKey: string = ''
  private wasConnected: boolean = false

  aboutToAppear(): void {
    this.mounted = true
    this.wasConnected = this.connected()
    this.pendingNotification = this.notification
    this.pendingInitialView = this.initialView
    void this.desktop?.cachedWorkspaces().then((rows: WorkspaceRow[]) => {
      if (this.mounted && !this.catalogLoaded && this.connection !== 'auth-failed') this.offlineWorkspaces = rows
    })
    if (this.connected()) {
      if (!this.openPendingInitialView()) this.loadCatalog()
    }
  }

  aboutToDisappear(): void {
    this.mounted = false
    this.cancelFileSearch()
    this.stopFileDecorations()
    this.folders.clear()
    this.answerArchive('cancel')
    if (this.cardClock !== -1) clearInterval(this.cardClock)
    this.cardClock = -1
    this.routeEpoch += 1
    this.stopStreams()
  }

  private connectedChanged(): void {
    const nowConnected = this.connected()
    if (!nowConnected) {
      this.wasConnected = false
      if (this.connection === 'auth-failed') {
        this.offlineWorkspaces = []
        this.stopPane()
        this.tabs = []
        this.tab = undefined
      }
      if (this.newTabOpen) { this.newTabRead += 1; this.newTabBusy = false; this.newTabOptions = undefined }
      this.stopWatchingTabs()
      this.stopFileDecorations()
      return
    }
    if (this.wasConnected) return
    this.wasConnected = true
    if (this.newTabOpen) this.readNewTab()
    if (this.openPendingInitialView()) return
    if (this.screen === 'catalog' || this.pendingNotification) {
      this.loadCatalog(this.catalogLoaded && this.workspaceSections.length > 0)
    }
    else if (this.screen === 'session') this.retryTabs()
    else this.watchTabs()
    if (this.screen === 'files') {
      this.watchFileDecorations()
      if (this.fileQuery.trim()) this.searchFiles(this.fileQuery)
      if (this.rootError) this.loadDirectory('', this.folders.get('')?.hasMore === true)
      this.openFolders.forEach((folder: string) => {
        const state = this.folders.get(folder)
        if (state?.error) this.loadDirectory(folder, state.entries.length > 0 && state.hasMore)
      })
    }
  }

  private async retryTabs(): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    if (!row || !desktop || !this.foreground || !this.connected() || this.tabsLoading) return
    const epoch = this.routeEpoch
    const revision = this.tabsRevision
    this.tabsLoading = true
    this.stopWatchingTabs()
    try {
      if (this.pendingBotId) {
        const homeChat = await desktop.openBotHome(row.executionHost, this.pendingBotId, this.pendingPane)
        if (this.routeEpoch !== epoch) return
        this.pendingPane = homeChat
        this.pendingBotId = undefined
      }
      this.watchTabs()
      const tabs = await desktop.tabs(row)
      if (this.routeEpoch === epoch && this.tabsRevision === revision) this.applyTabs(tabs)
    } catch (error) {
      if (this.routeEpoch === epoch && this.tabsRevision === revision) {
        this.tabsError = (error as Error).message || '无法读取会话。'
      }
    } finally {
      if (this.routeEpoch === epoch) {
        this.tabsLoading = false
        this.watchTabs()
      }
    }
  }

  private initialViewChanged(): void {
    this.pendingInitialView = this.initialView
    if (this.connected()) this.openPendingInitialView()
  }

  private openPendingInitialView(): boolean {
    const view = this.pendingInitialView
    if (!view || view === 'catalog' || this.pendingNotification) return false
    this.pendingInitialView = ''
    if (view === 'workspace-new') {
      this.offerWorkspace()
      return true
    }
    if (view === 'bot-new') {
      this.showCollection('bots')
      this.offerBotCreation()
      return true
    }
    if (view === 'accounts') { this.openAccounts(); return true }
    if (view === 'mcp') { this.openMcp(); return true }
    if (view === 'bots') {
      this.showCollection(view)
      return true
    }
    if (view === 'automations' || view === 'automation-new') {
      this.openAutomations(view === 'automation-new')
      return true
    }
    if (view === 'tasks') {
      this.taskHasBack = false
      this.nextScreen('tasks')
      this.onDepth(true)
      return true
    }
    return false
  }

  private connected(): boolean {
    return ['connected', 'lan', 'relay', 'tailscale'].includes(this.connection)
  }

  private presenceChanged(): void {
    this.desktop?.viewing(this.foreground ? this.selected?.id ?? '' : '')
    if (!this.foreground) this.stopWatchingTabs()
    else if (this.screen === 'catalog') this.loadCatalog()
    else if (this.screen === 'session') this.retryTabs()
    else this.watchTabs()
    if (this.foreground && this.screen === 'files') this.watchFileDecorations()
    else this.stopFileDecorations()
  }

  private notificationChanged(): void {
    this.pendingNotification = this.notification
    if (this.connected() && !this.openNotificationWorkspace()) this.loadCatalog()
  }

  private async loadCatalog(silent: boolean = false): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.foreground || !this.connected()) return
    const serial = ++this.catalogRead
    const epoch = this.routeEpoch
    const quiet = silent && this.catalogLoaded && this.workspaceSections.length > 0
    if (!quiet) this.loading = true
    this.notice = ''
    this.catalogError = ''
    this.showCatalogDetails = false
    void desktop.overview().then((value) => {
      if (this.mounted && serial === this.catalogRead) {
        this.overview = value
        this.refreshSections()
      }
    }).catch(() => {})
    try {
      const catalog = await desktop.workspaces()
      if (!this.mounted || serial !== this.catalogRead || epoch !== this.routeEpoch) return
      this.workspaces = catalog.rows
      this.workspaceView = catalog
      this.workspaceStatuses = catalog.statuses
      this.collapsedSections = catalog.collapsedGroups
      this.refreshSections()
      this.catalogLoaded = true
      this.offlineWorkspaces = []
      this.openNotificationWorkspace()
    } catch (error) {
      if (this.mounted && serial === this.catalogRead && epoch === this.routeEpoch) {
        this.catalogError = (error as Error).message || '无法读取工作区。'
        if (this.screen !== 'catalog') this.notice = this.catalogError
      }
    } finally {
      if (!quiet && serial === this.catalogRead && epoch === this.routeEpoch) this.loading = false
    }
  }

  private openNotificationWorkspace(): boolean {
    const target = this.pendingNotification
    if (!target) return false
    if (target.groupId) {
      this.pendingNotification = undefined
      this.openGroup(target.groupId)
      return true
    }
    if (!target.worktreeId) { this.pendingNotification = undefined; return false }
    const matches = this.workspaces.filter((value) => value.id === target.worktreeId &&
      value.executionHost === target.executionHost && (!target.worktreeKey || value.key === target.worktreeKey))
    if (matches.length !== 1) return false
    this.pendingNotification = undefined
    this.open(matches[0], target.paneKey, target.botId)
    return true
  }

  private async open(row: WorkspaceRow, pane: string = '', botId?: string, draft: string = ''): Promise<void> {
    this.gitFromCatalog = false
    this.stopStreams()
    this.nextScreen('session')
    this.selected = row
    this.terminalChatViews = { defaultView: 'terminal', tabs: [] }
    this.botDraftSession = draft ? pane : ''
    this.botDraft = draft
    this.split = false
    this.tabs = []
    this.tabsError = ''
    this.tab = undefined
    this.pendingPane = pane
    this.pendingBotId = botId
    this.onDepth(true)
    this.desktop?.viewing(this.foreground ? row.id : '')
    const epoch = this.routeEpoch
    const revision = this.tabsRevision
    const desktop = this.desktop
    if (desktop) void desktop.terminalChatViews(row).then((views: TerminalChatViews) => {
      if (this.routeEpoch !== epoch || this.selected !== row) return
      const changed = this.terminalChatViews.tabs
      this.terminalChatViews = { defaultView: views.defaultView, tabs: [...views.tabs.filter((item) => !changed.some((entry) => entry.id === item.id)), ...changed] }
      if (this.screen === 'session' && this.tab?.type === 'terminal' && this.wantsTerminalChat(this.tab) !== !!this.terminalTranscript) this.openTab(this.tab)
    }).catch(() => {})
    if (this.connection !== 'auth-failed') {
      void this.desktop?.cachedChatTabs(row).then((tabs: SessionTab[]) => {
        if (this.routeEpoch === epoch && this.tabsRevision === revision && !this.tab && tabs.length && this.connection !== 'auth-failed') {
          this.applyTabs(tabs, true)
        }
      })
    }
    await this.retryTabs()
  }

  private groupManager?: BotGroupManager
  @State private groupManagerBack: number = 0

  private showBotGroups(): void {
    if (!this.desktop) return
    this.groupManager = this.desktop.botGroups()
    this.nextScreen('bot-groups')
    this.onDepth(true)
  }

  private openGroup(group: string): void {
    this.stopStreams()
    this.desktop?.viewing('')
    this.selected = undefined
    this.fromBots = false
    this.nextScreen('bot-group')
    this.activeGroup = group
    this.onDepth(true)
  }

  private offerWorkspace(): void {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.loading) return
    this.workspaceCreation = desktop.workspaceCreation()
    this.nextScreen('workspace-new')
    this.onDepth(true)
  }

  private closeWorkspaceCreation(): number {
    this.workspaceCreation = undefined
    this.onDepth(false)
    return this.nextScreen('catalog')
  }

  private async workspaceCreated(created: CreatedWorkspace): Promise<void> {
    const epoch = this.closeWorkspaceCreation()
    await this.loadCatalog()
    if (this.routeEpoch !== epoch) return
    const row = this.workspaces.find((value) => value.id === created.id && value.executionHost === created.executionHost)
    if (row) {
      const open = this.open(row)
      const opened = this.routeEpoch
      await open
      if (this.routeEpoch === opened && created.warning) this.notice = created.warning
    } else this.notice = [this.catalogError || '创建成功，工作区列表尚未返回此条目。', created.warning].filter((value) => !!value).join(' ')
  }

  private watchTabs(): void {
    const desktop = this.desktop
    const row = this.selected
    if (!desktop || !row || !this.foreground || !this.connected() || this.stopTabs || this.pendingBotId) return
    this.stopTabs = desktop.watchTabs(row, (tabs: SessionTab[]) => {
      if (this.selected === row && this.foreground && this.connected()) this.applyTabs(tabs)
    }, (reason: string) => {
      if (this.selected !== row || !this.foreground || !this.connected()) return
      this.terminalTranscript?.updateTab()
      this.tabsError = reason
    })
  }

  private stopWatchingTabs(): void {
    this.stopTabs?.()
    this.stopTabs = undefined
    this.terminalTranscript?.updateTab()
  }

  private applyTabs(rows: SessionTab[], cached: boolean = false): void {
    if (!cached) { this.tabsRevision += 1; this.tabsError = '' }
    this.tabs = rows
    if (this.editingFile) return
    const current = rows.find((row) => row.id === this.tab?.id)
    const requested = this.pendingPane ? rows.find((row) => row.paneKey === this.pendingPane || row.browserPageId === this.pendingPane ||
      row.sessionId === this.pendingPane || row.id === this.pendingPane || row.terminal === this.pendingPane ||
      ((row.type === 'markdown' || row.type === 'file') && row.relativePath === this.pendingPane)) : undefined
    if (requested && !cached) this.pendingPane = ''
    const active = requested ?? current ?? rows.find((row) => row.active) ?? rows[0]
    if (this.screen === 'session' && active && (active.id !== this.tab?.id || active.type !== this.tab?.type || active.terminal !== this.tab?.terminal ||
      active.incarnationId !== this.tab?.incarnationId || active.sessionId !== this.tab?.sessionId ||
      active.browserPageId !== this.tab?.browserPageId || active.relativePath !== this.tab?.relativePath ||
      this.wantsTerminalChat(active) !== !!this.terminalTranscript || (this.terminalTranscript &&
        (active.terminalChat?.sessionId !== this.tab?.terminalChat?.sessionId || active.terminalChat?.agent !== this.tab?.terminalChat?.agent ||
         active.terminalChat?.transcriptPath !== this.tab?.terminalChat?.transcriptPath)))) {
      this.openTab(active)
    } else if (active) {
      this.tab = active
      if (this.screen === 'session' && this.foreground) this.terminalTranscript?.updateTab(active)
      else this.terminalTranscript?.updateTab()
      if (this.screen === 'session') this.updateSplit()
    } else if (!active) {
      this.stopPane()
      this.tab = undefined
    }
  }

  private wantsTerminalChat(tab: SessionTab): boolean {
    return tab.type === 'terminal' && !!tab.terminal && !!tab.terminalChat &&
      (this.terminalChatViews.tabs.find((item) => item.id === tab.id)?.view ?? this.terminalChatViews.defaultView) === 'chat'
  }

  private openTab(tab: SessionTab): void {
    const desktop = this.desktop
    const row = this.selected
    if (!desktop || !row) return
    this.stopPane()
    const epoch = this.paneEpoch
    this.editingFile = false
    this.fileDraft = ''
    this.loading = false
    this.tab = tab
    this.notice = ''
    this.file = undefined
    this.fileReadError = ''
    if (this.mediaBusy) { this.desktop?.cancelMedia().catch(() => {}); this.mediaBusy = false }
    this.mediaType = ''
    this.path = tab.relativePath
    this.onDepth(true)
    const report = (value: string): void => { if (this.paneEpoch === epoch) this.notice = value }
    try {
      if (this.wantsTerminalChat(tab)) {
        this.terminalTranscript = desktop.terminalTranscript(row, tab, (snapshot: ChatSnapshot) => {
          if (this.paneEpoch === epoch) this.chatSnapshot = snapshot
        }, report)
      } else if (tab.type === 'terminal' && tab.terminal) {
        this.terminal = desktop.terminal(row, tab, 80, 24, (revision: number) => {
          if (this.paneEpoch === epoch) this.terminalRevision = revision
        })
        this.updateSplit()
      } else if (tab.type === 'agent-session') {
        this.chat = desktop.chat(row, tab, (snapshot: ChatSnapshot) => {
          if (this.paneEpoch !== epoch) return
          this.chatSnapshot = snapshot
        }, report)
      } else if (tab.type === 'file' || tab.type === 'markdown') {
        this.readFile(tab.relativePath, true)
      }
    } catch (error) { report((error as Error).message) }
  }

  private openNewTab(): void {
    if (!this.selected || this.loading || this.newTabOpen) return
    this.profilePicker = false
    this.newTabOptions = undefined
    this.newTabOpen = true
    this.readNewTab()
  }

  private async readNewTab(): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    if (!this.newTabOpen || !row || !desktop) return
    const request = ++this.newTabRead
    const epoch = this.routeEpoch
    this.newTabBusy = this.connected()
    this.newTabError = ''
    if (!this.newTabBusy) return
    try {
      const options = await desktop.newTabOptions(row)
      if (request !== this.newTabRead || epoch !== this.routeEpoch || !this.newTabOpen) return
      this.newTabOptions = options
      this.newTabMode = options.mode
      if (!options.profiles.some((profile) => profile.id === this.newTabProfile)) {
        this.newTabProfile = options.profiles[0]?.id ?? ''
      }
    } catch (error) {
      if (request === this.newTabRead && epoch === this.routeEpoch && this.newTabOpen) {
        this.newTabError = (error as Error).message || '无法加载新建标签选项。'
      }
    } finally {
      if (request === this.newTabRead) this.newTabBusy = false
    }
  }

  private selectNewTabMode(mode: string): void {
    this.newTabMode = mode
    this.desktop?.saveNewTabAgentMode(mode).catch(() => { this.newTabError = '无法保存启动方式。' })
  }

  private chooseAgent(item: NewTabAgent): void {
    const botId = this.newTabOptions?.botId ?? ''
    const chat = item.cliOnly || this.newTabMode === 'terminal' ? false :
      this.newTabMode === 'chat' ? true : item.defaultChat
    this.createNewTab(botId ? 'bot-side' : 'agent', item.id, chat)
  }

  private confirmNewBotHome(): void {
    const botId = this.newTabOptions?.botId
    const epoch = this.routeEpoch
    if (!botId) return
    showOrcaAlertDialog(this.getUIContext(), {
      title: '新建主聊天？', message: 'Bot 会从一段新的主聊天开始。已有聊天仍可查看。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '新建', action: () => {
        if (this.routeEpoch === epoch && this.newTabOptions?.botId === botId) this.createNewTab('bot-home')
      } }
    })
  }

  private async createNewTab(kind: string, value: string = '', chat?: boolean): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    if (!row || !desktop || !this.connected() || this.loading || this.screen !== 'session') return
    const epoch = this.routeEpoch
    const pane = this.paneEpoch
    const after = this.tab?.id ?? ''
    const botId = this.newTabOptions?.botId ?? ''
    this.newTabOpen = false
    this.notice = ''
    this.loading = true
    try {
      if (kind === 'terminal') {
        const tab = await desktop.newTerminal(row, after, value)
        if (this.routeEpoch !== epoch || this.paneEpoch !== pane) return
        if (!this.tabs.some((item) => item.id === tab.id)) this.tabs = [...this.tabs, tab]
        this.openTab(tab)
        return
      }
      let target = ''
      let notice = ''
      if (kind === 'agent') {
        const result = await desktop.newAgent(row, after, value, chat)
        target = result.target
        notice = result.notice
      } else if (kind === 'browser') {
        target = await desktop.newBrowser(row, 'about:blank', this.newTabProfile)
      } else if (kind === 'note') {
        target = await desktop.newMarkdownNote(row)
      } else {
        target = await desktop.newBotTab(row, botId, kind === 'bot-home' ? 'home' : 'side', value)
      }
      if (this.routeEpoch !== epoch || this.paneEpoch !== pane) return
      this.pendingPane = target
      if (kind === 'browser') this.browserFocusPage = target
      const revision = this.tabsRevision
      const rows = await desktop.tabs(row)
      if (this.routeEpoch !== epoch) return
      if (this.tabsRevision === revision) this.applyTabs(rows)
      else if (this.pendingPane === target) this.applyTabs(this.tabs)
      if (notice) this.notice = notice
    } catch (error) {
      if (this.routeEpoch === epoch) this.notice = (error as Error).message || '无法新建标签。'
    } finally {
      if (this.routeEpoch === epoch) this.loading = false
    }
  }

  private stopPane(): void {
    this.paneEpoch += 1
    this.terminal?.dispose()
    this.stopSplit()
    this.chat?.dispose()
    this.terminalTranscript?.dispose()
    this.terminal = undefined
    this.chat = undefined
    this.terminalTranscript = undefined
    this.chatSnapshot = undefined
  }

  private stopSplit(): void {
    this.secondKey = ''
    this.secondTerminal?.dispose()
    this.secondTerminal = undefined
  }

  private companion(): SessionTab | undefined {
    const handle = this.tab?.terminal
    if (!handle) return undefined
    return this.tabs.find((tab) => tab.type === 'terminal' && !!tab.terminal && tab.terminal !== handle)
  }

  private chooseTerminalLayout(): void {
    this.sessionMenuOpen = false
    const wide = windowFitsSideBySide(this.paneWidth)
    const selected = this.secondTerminal ? (wide ? this.terminalLayout : 'stacked') : 'single'
    const layouts = wide ? ['single', 'auto', 'side-by-side', 'stacked'] : ['single', 'stacked']
    const titles: Record<string, string> = { 'single': '一个终端', 'auto': '自动', 'side-by-side': '并排', 'stacked': '上下排列' }
    showOrcaActionSheet(this.getUIContext(), {
      title: this.labels['终端布局'] ?? '终端布局',
      sheets: layouts.map((layout: string): SheetInfo => ({
        title: (selected === layout ? '✓  ' : '') + (this.labels[titles[layout]] ?? titles[layout]),
        action: () => {
          this.split = layout !== 'single'
          if (this.split && wide && layout !== this.terminalLayout) this.onTerminalLayout(layout)
          this.updateSplit()
        }
      }))
    }, this.theme)
  }

  private updateSplit(): void {
    const tab = this.split ? this.companion() : undefined
    const row = this.selected
    const desktop = this.desktop
    if (!tab || !row || !desktop || !this.terminal) { this.stopSplit(); return }
    const key = `${tab.terminal}:${tab.incarnationId}`
    if (this.secondKey === key) return
    this.stopSplit()
    try {
      this.secondKey = key
      this.secondTerminal = desktop.terminal(row, tab, 80, 24, (revision: number) => {
        if (this.secondKey === key) this.secondRevision = revision
      })
    } catch (error) { this.secondKey = ''; this.notice = (error as Error).message }
  }

  private stopStreams(): void {
    this.stopPane()
    this.stopWatchingTabs()
  }

  private openQuickCommands(): void {
    if (!this.desktop || !this.selected || !this.connected()) return
    this.quickCommands = this.desktop.quickCommands(this.selected)
    this.nextScreen('quick-commands')
  }

  private closeQuickCommands(result?: QuickCommandRun): void {
    this.quickCommands = undefined
    this.nextScreen('session')
    if (result) {
      if (!this.tabs.some((tab) => tab.id === result.tab.id)) this.tabs = [...this.tabs, result.tab]
      this.openTab(result.tab)
      if (result.notice) this.notice = result.notice
    } else if (this.tab) this.openTab(this.tab)
  }

  private confirmClose(tab: SessionTab): void {
    const row = this.selected
    const desktop = this.desktop
    if (!row || !desktop) return
    const epoch = this.routeEpoch
    showOrcaAlertDialog(this.getUIContext(), {
      message: `关闭桌面上的「${tab.title}」？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '关闭', action: () => {
        if (this.routeEpoch !== epoch) return
        desktop.closeTab(row, tab).then(() => desktop.tabs(row)).then((rows) => {
          if (this.routeEpoch === epoch) this.applyTabs(rows)
        }).catch(() => { if (this.routeEpoch === epoch) this.notice = '无法关闭标签。' })
      } }
    })
  }

  private terminalMenuSerial: number = 0
  private terminalContinuationBusy: boolean = false

  private async tabActions(tab: SessionTab): Promise<void> {
    if (tab.type !== 'terminal' || !tab.terminal) { if (this.connected()) this.confirmClose(tab); return }
    const desktop = this.desktop
    const row = this.selected
    if (!desktop || !row || this.terminalContinuationBusy) return
    const route = this.routeEpoch
    const serial = ++this.terminalMenuSerial
    const canContinue = this.connected() && !tab.terminalChat && await desktop.terminalChatAvailable(row, tab).catch(() => false)
    if (this.routeEpoch !== route || this.terminalMenuSerial !== serial) return
    const sheets: SheetInfo[] = this.connected() ? [
      { title: '重命名', action: () => {
        this.terminalRenameTarget = tab
        this.renameDraft = tab.title
        this.renameError = ''
        this.renameOpen = true
      } },
      { title: '关闭', action: () => this.confirmClose(tab) }
    ] : []
    const latest = this.tabs.find((item) => item.id === tab.id)
    if (latest?.terminalChat) sheets.unshift({ title: this.wantsTerminalChat(latest) ? '切换到终端' : '切换到聊天',
      action: () => this.toggleTerminalChat(latest.id, route) })
    if (canContinue) sheets.unshift({ title: '在聊天中继续', action: () => { void this.continueTerminal(tab, route, serial) } })
    if (sheets.length) showOrcaActionSheet(this.getUIContext(), { title: tab.title, message: '', sheets }, this.theme)
  }

  private async toggleTerminalChat(tabId: string, route: number): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    const tab = this.tabs.find((item) => item.id === tabId)
    if (route !== this.routeEpoch || !row || !desktop || !tab?.terminalChat) return
    const view = this.wantsTerminalChat(tab) ? 'terminal' : 'chat'
    this.terminalChatViews.tabs = [...this.terminalChatViews.tabs.filter((item) => item.id !== tabId), { id: tabId, view }]
    if (this.tab?.id === tabId) this.openTab(tab)
    try { await desktop.setTerminalChatView(row, tabId, view) }
    catch { if (route === this.routeEpoch) this.notice = '未能保存标签视图。' }
  }

  private async continueTerminal(tab: SessionTab, route: number, serial: number): Promise<void> {
    const desktop = this.desktop
    const row = this.selected
    const showing = () => route === this.routeEpoch && serial === this.terminalMenuSerial && this.connected()
    if (!desktop || !row || this.loading || this.terminalContinuationBusy || !showing()) return
    this.terminalContinuationBusy = true
    this.notice = '正在打开聊天…'
    try {
      const session = await desktop.continueTerminalChat(row, tab, showing)
      if (!showing()) return
      this.pendingPane = session
      this.notice = ''
      const rows = await desktop.tabs(row)
      if (showing()) this.applyTabs(rows)
    } catch (error) {
      if (showing()) this.notice = (error as Error).message || '无法在聊天中继续。'
    } finally { this.terminalContinuationBusy = false }
  }

  private syncSessionScreen(): void {
    if (this.mounted) this.onSessionScreen(this.screen === 'session', this.terminal !== undefined)
  }

  private nextScreen(screen: string): number {
    this.newTabOpen = false
    this.sessionSidebarOpen = false
    this.sessionMenuOpen = false
    this.newTabRead += 1
    if (this.generatingCommit) this.cancelCommitGeneration()
    if (this.screen === 'files' && screen !== 'files') {
      this.cancelFileSearch()
      this.stopFileDecorations()
    }
    this.fileReturnTab = ''
    this.fileFromChat = false
    this.fileTarget = undefined
    this.fileLine = 0
    this.revealFileLine = false
    if (screen !== 'agent-history') {
      this.historySession = undefined
      this.historyWorkspace = undefined
    }
    if (this.mediaBusy) {
      this.desktop?.cancelMedia().catch(() => {})
      this.mediaBusy = false
    }
    this.screen = screen
    this.syncSessionScreen()
    this.notice = ''
    this.loading = false
    this.tabsLoading = false
    this.editingFile = false
    this.fileDraft = ''
    return ++this.routeEpoch
  }

  private cancelFileSearch(): void {
    if (this.fileSearchTimer !== -1) clearTimeout(this.fileSearchTimer)
    this.fileSearchTimer = -1
    this.fileSearchRequest += 1
    this.fileSearchLoading = false
  }

  private searchFiles(query: string): void {
    this.cancelFileSearch()
    this.fileQuery = query
    this.fileSearchError = ''
    const normalized = query.trim().toLowerCase().slice(0, 256)
    if (!normalized || !normalized.startsWith(this.fileAnswerQuery)) {
      this.remoteFileMatches = []
      this.fileAnswerQuery = ''
    }
    this.fileMatches = fileSearchRows(this.folders, normalized, this.remoteFileMatches)
    this.refreshFileDecorations()
    const workspace = this.selected
    const desktop = this.desktop
    if (!normalized || !workspace || !desktop || this.screen !== 'files' || this.legacyFileList) return
    if (!this.connected()) {
      this.fileSearchError = '电脑未连接。当前只搜索已加载的目录。'
      return
    }
    const request = this.fileSearchRequest
    this.fileSearchLoading = true
    this.fileSearchTimer = setTimeout(() => {
      this.fileSearchTimer = -1
      desktop.searchFiles(workspace, query).then((rows: FileSearchResult[]) => {
        if (this.fileSearchRequest !== request) return
        this.remoteFileMatches = rows
        this.fileMatches = fileSearchRows(this.folders, normalized, rows)
        this.fileAnswerQuery = normalized
        this.refreshFileDecorations()
      }).catch((error: Error) => {
        if (this.fileSearchRequest === request) this.fileSearchError = error.message || '无法搜索工作区文件。'
      }).finally(() => {
        if (this.fileSearchRequest === request) this.fileSearchLoading = false
      })
    }, 120)
  }

  private returnToFiles(): void {
    this.nextScreen('files')
    this.stopPane()
    this.watchFileDecorations()
    const query = this.fileQuery.trim().toLowerCase().slice(0, 256)
    if (query && (this.fileAnswerQuery !== query || this.fileSearchError)) this.searchFiles(this.fileQuery)
  }

  private openFiles(): void {
    this.nextScreen('files')
    this.stopPane()
    this.searchFiles('')
    this.folders.clear()
    this.openFolders = []
    this.legacyFileList = false
    this.legacyFilesTruncated = false
    this.canUploadFiles = false
    this.fileDecorations = new Map<string, FileDecoration>()
    this.loadDirectory('')
    this.watchFileDecorations()
    const row = this.selected
    const desktop = this.desktop
    const epoch = this.routeEpoch
    if (row && desktop) {
      desktop.canUploadFiles(row).then((supported: boolean) => {
        if (this.routeEpoch === epoch) this.canUploadFiles = supported
      }).catch(() => {})
    }
  }

  private updateFileTree(): void {
    this.fileTree = fileTreeRows(this.folders, this.openFolders, this.compactFolders && !this.legacyFilesTruncated)
    for (const row of this.fileTree) {
      const chain = row.folderChain
      if (!chain || !this.openFolders.includes(chain[0])) continue
      const missing = chain.filter((path: string) => !this.openFolders.includes(path))
      if (missing.length) this.openFolders = [...this.openFolders, ...missing]
      if (!this.folders.has(row.path)) void this.loadDirectory(row.path)
    }
    if (this.fileQuery.trim()) this.fileMatches = fileSearchRows(this.folders, this.fileQuery, this.remoteFileMatches)
    const root = this.folders.get('')
    this.rootLoading = root?.loading ?? false
    this.rootError = root?.error ?? ''
    this.refreshFileDecorations()
  }

  private stopFileDecorations(): void {
    clearTimeout(this.fileStatusTimer)
    this.fileStatusRequest += 1
    this.stopFileStatus?.()
    this.stopFileStatus = undefined
  }

  private watchFileDecorations(): void {
    if (!this.legacyFileList && this.selected && this.desktop && this.connected() && this.foreground && !this.stopFileStatus) {
      this.stopFileStatus = this.desktop.watchFileStatus(this.selected, () => this.refreshFileDecorations(1000))
    }
    this.refreshFileDecorations()
  }

  private refreshFileDecorations(delay: number = 120): void {
    clearTimeout(this.fileStatusTimer)
    const workspace = this.selected
    const desktop = this.desktop
    if (!workspace || !desktop || this.screen !== 'files' || !this.foreground || !this.connected() || this.legacyFileList) return
    const request = ++this.fileStatusRequest
    this.fileStatusTimer = setTimeout(() => {
      const rows: FileEntry[] = this.fileQuery.trim() ? this.fileMatches :
        this.fileTree.filter((row: FileTreeRow) => row.kind === 'directory' || row.kind === 'text' || row.kind === 'binary')
      if (!rows.length) return
      desktop.fileDecorations(workspace, rows).then((items: FileDecoration[]) => {
        if (this.fileStatusRequest !== request) return
        const decorations = new Map<string, FileDecoration>()
        items.forEach((item: FileDecoration) => decorations.set(item.path, item))
        this.fileDecorations = decorations
      }).catch(() => { /* Keep the last confirmed decorations while status is unavailable. */ })
    }, delay)
  }

  private async loadDirectory(folder: string, append: boolean = false): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    const previous = this.folders.get(folder)
    if (!row || !desktop || previous?.loading) return
    const entries = previous?.entries ?? []
    const after = append ? entries[entries.length - 1] : undefined
    const request: FileDirectoryState = { entries, total: previous?.total ?? 0, hasMore: previous?.hasMore ?? false,
      loading: true, error: '' }
    this.folders.set(folder, request)
    this.updateFileTree()
    try {
      const page = await desktop.directory(row, folder, after)
      if (this.folders.get(folder) !== request) return
      if (page.legacyFolders) {
        this.legacyFileList = true
        this.legacyFilesTruncated = page.truncated === true
        this.stopFileDecorations()
        this.folders.clear()
        page.legacyFolders.forEach((listing: LegacyFileDirectory) => {
          this.folders.set(listing.path, { entries: listing.entries, total: listing.total,
            hasMore: false, loading: false, error: '' })
        })
        this.remoteFileMatches = []
        this.searchFiles(this.fileQuery)
      } else {
        this.folders.set(folder, { entries: after ? [...entries, ...page.entries] : page.entries,
          total: page.total, hasMore: page.hasMore, loading: false, error: '' })
      }
    } catch (error) {
      if (this.folders.get(folder) !== request) return
      request.loading = false
      request.error = (error as Error).message || '无法读取目录。'
    }
    this.updateFileTree()
  }

  private toggleFolder(path: string): void {
    const chain = this.fileTree.find((row: FileTreeRow) => row.path === path)?.folderChain ?? [path]
    if (this.openFolders.includes(chain[0])) {
      this.openFolders = this.openFolders.filter((folder: string) => !chain.includes(folder))
      this.updateFileTree()
    } else {
      this.openFolders = [...this.openFolders, ...chain.filter((part: string) => !this.openFolders.includes(part))]
      const state = this.folders.get(path)
      if (!state || state.error) this.loadDirectory(path, !!state?.entries.length && state.hasMore)
      else this.updateFileTree()
    }
  }

  private async revealFolder(path: string): Promise<void> {
    this.searchFiles('')
    const epoch = this.routeEpoch
    const parts = path.split('/')
    let folder = ''
    for (const part of parts) {
      if (this.routeEpoch !== epoch || this.fileQuery.trim()) return
      const parent = folder
      folder = parent ? `${parent}/${part}` : part
      // Bring a match beyond the current page into the tree before expanding it.
      let state = this.folders.get(parent)
      while (state?.hasMore && !state.loading && !state.error && !state.entries.some((entry: FileEntry) => entry.path === folder)) {
        await this.loadDirectory(parent, true)
        if (this.routeEpoch !== epoch || this.fileQuery.trim()) return
        const next = this.folders.get(parent)
        if (!next || next.entries.length <= state.entries.length) break
        state = next
      }
      if (!this.openFolders.includes(folder)) this.openFolders = [...this.openFolders, folder]
      if (!this.folders.has(folder) || this.folders.get(folder)?.error) await this.loadDirectory(folder)
      else this.updateFileTree()
    }
  }

  private async readFile(path: string, inTab: boolean, target?: ChatFileTarget): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    const tab = inTab ? this.tab : undefined
    if (!row || !desktop || (!path && tab?.type !== 'markdown')) return
    const pane = this.paneEpoch
    const epoch = inTab ? this.routeEpoch : this.nextScreen('preview')
    const line = target?.line ?? 0
    this.fileTarget = target
    this.fileFromChat = target !== undefined
    this.fileLine = line
    this.fileOffset = -1
    this.revealFileLine = line > 0
    this.file = undefined
    this.fileSource = line > 0 && /\.(md|markdown|mdx|svg)$/i.test(path)
    this.fileReadError = ''
    this.fileImageError = false
    this.path = path
    this.mediaType = !target || (!target.artifact && target.worktreeId === row.id) ? desktop.mediaType(path) : ''
    if (this.mediaType) return
    this.loading = true
    try {
      if (!inTab && !target && /\.(md|markdown|mdx)$/i.test(path)) {
        const opened = await desktop.openFileTab(row, path)
        if (this.routeEpoch !== epoch || this.paneEpoch !== pane) return
        if (opened) {
          this.nextScreen('session')
          this.fileReturnTab = opened.id
          if (!this.tabs.some((item) => item.id === opened.id)) this.tabs = [...this.tabs, opened]
          this.openTab(opened)
          return
        }
      }
      const preview = await desktop.file(row, path, tab, target)
      if (this.routeEpoch === epoch && this.paneEpoch === pane) {
        if (target && line > 0 && target.column > 0) {
          this.fileOffset = textOffsetForLineColumn(preview.content, { line, column: target.column })
        }
        this.file = preview
      }
    } catch (error) {
      if (this.routeEpoch === epoch && this.paneEpoch === pane) this.fileReadError = (error as Error).message || '无法打开文件。'
    } finally { if (this.routeEpoch === epoch && this.paneEpoch === pane) this.loading = false }
  }

  private async mediaAction(action: string): Promise<void> {
    const workspace = this.selected
    const desktop = this.desktop
    if (!workspace || !desktop || !this.path || this.mediaBusy) return
    const epoch = this.routeEpoch
    const path = this.path
    this.mediaBusy = true
    this.notice = ''
    try { await desktop.media(workspace, path, action, this.file?.mimeType) }
    catch (error) { if (this.routeEpoch === epoch && this.path === path) this.notice = (error as Error).message }
    finally { if (this.routeEpoch === epoch && this.path === path) this.mediaBusy = false }
  }

  private async copyFileLabel(value: string): Promise<void> {
    try { await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, value)) }
    catch { this.notice = '无法复制。' }
  }

  private fileActions(file: FileEntry): void {
    vibrate('impact')
    const sheets: SheetInfo[] = [
      { title: '复制名称', action: () => { this.copyFileLabel(file.name) } },
      { title: '复制相对路径', action: () => { this.copyFileLabel(file.path) } }
    ]
    if (file.isDirectory && !this.legacyFileList && this.canUploadFiles) {
      sheets.push({ title: '上传文件到此处', action: () => { void this.startFileUpload(file.path) } })
    }
    showOrcaActionSheet(this.getUIContext(), { title: file.name, message: '', sheets }, this.theme)
  }

  private updateUploadRow(id: string, patch: FileUploadPatch): void {
    this.fileUploads = this.fileUploads.map((item: FileUploadRow) => {
      if (item.id !== id) return item
      return {
        id: item.id,
        name: item.name,
        parent: item.parent,
        byteLength: item.byteLength,
        sentBytes: patch.sentBytes ?? item.sentBytes,
        status: patch.status ?? item.status,
        copyName: patch.copyName ?? item.copyName,
        message: patch.message ?? item.message
      }
    })
  }

  private removeUploadRow(id: string): void {
    this.fileUploads = this.fileUploads.filter((item: FileUploadRow) => item.id !== id)
  }

  private async startFileUpload(parent: string): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    if (!row || !desktop || !this.connected() || this.legacyFileList || !this.canUploadFiles) return
    let picked: PickedUploadFile[] = []
    try {
      picked = await desktop.pickFilesToUpload()
    } catch (error) {
      vibrate('error')
      this.notice = (error as Error).message || '无法打开文件选择器。'
      return
    }
    if (!picked.length) return
    if (parent) {
      const parts = parent.split('/')
      let acc = ''
      const nextOpen = [...this.openFolders]
      for (const part of parts) {
        acc = acc ? `${acc}/${part}` : part
        if (!nextOpen.includes(acc)) nextOpen.push(acc)
      }
      this.openFolders = nextOpen
      this.updateFileTree()
    }
    vibrate('selection')
    const added: FileUploadRow[] = picked.map((file: PickedUploadFile): FileUploadRow => ({
      id: file.id,
      name: file.name,
      parent,
      byteLength: file.byteLength,
      sentBytes: 0,
      status: 'waiting',
      copyName: '',
      message: ''
    }))
    this.fileUploads = [...added, ...this.fileUploads]
    const gen = ++this.uploadGeneration
    for (const item of added) {
      if (!this.mounted || this.selected?.id !== row.id) {
        await desktop.releasePickedFile(item.id)
        continue
      }
      await this.runSingleUpload(row, item, false, gen)
    }
  }

  private async runSingleUpload(row: WorkspaceRow, item: FileUploadRow, keepBoth: boolean, gen: number): Promise<void> {
    const desktop = this.desktop
    if (!desktop) return
    this.updateUploadRow(item.id, { status: 'uploading', sentBytes: 0, message: '' })
    let lastReport = 0
    const outcome: FileUploadOutcome = await desktop.uploadPickedFile(row, item.id, item.parent, keepBoth, (sent: number) => {
      const now = Date.now()
      if (sent >= item.byteLength || now - lastReport >= 120) {
        lastReport = now
        this.updateUploadRow(item.id, { sentBytes: sent })
      }
    })
    if (!this.mounted) return
    if (outcome.status === 'uploaded') {
      this.updateUploadRow(item.id, { status: 'uploaded', sentBytes: item.byteLength, message: '已上传' })
      if (this.screen === 'files' && this.selected?.id === row.id) {
        void this.loadDirectory(item.parent)
      }
      setTimeout(() => {
        if (this.mounted) this.removeUploadRow(item.id)
      }, 2500)
      return
    }
    if (outcome.status === 'clash') {
      this.updateUploadRow(item.id, { status: 'clash', copyName: outcome.copyName, message: '存在同名文件' })
      if (this.uploadGeneration === gen || this.screen === 'files') {
        this.promptUploadClash(row, item.id, outcome.copyName)
      }
      return
    }
    if (outcome.status === 'unconfirmed') {
      this.updateUploadRow(item.id, { status: 'unconfirmed', message: outcome.message })
      if (this.screen === 'files' && this.selected?.id === row.id) {
        void this.loadDirectory(item.parent)
      }
      return
    }
    vibrate('error')
    this.updateUploadRow(item.id, { status: 'failed', message: outcome.message })
  }

  private promptUploadClash(row: WorkspaceRow, id: string, copyName: string): void {
    const current = this.fileUploads.find((entry: FileUploadRow) => entry.id === id)
    if (!current || !this.desktop) return
    const desktop = this.desktop
    const folderLabel = current.parent ? current.parent.slice(current.parent.lastIndexOf('/') + 1) : '工作区根目录'
    showOrcaActionSheet(this.getUIContext(), {
      title: current.name,
      message: `「${folderLabel}」中已存在同名文件`,
      sheets: [
        {
          title: copyName ? `保留两份（${copyName}）` : '保留两份',
          action: () => { void this.runSingleUpload(row, current, true, this.uploadGeneration) }
        },
        {
          title: '跳过',
          action: () => {
            void desktop.releasePickedFile(id)
            this.removeUploadRow(id)
          }
        }
      ]
    }, this.theme)
  }

  private formatUploadBytes(bytes: number): string {
    if (bytes < 1024) return `${bytes} B`
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`
  }

  private uploadStatusLabel(item: FileUploadRow): string {
    if (item.status === 'uploading') {
      const pct = item.byteLength > 0 ? Math.min(100, Math.round(item.sentBytes * 100 / item.byteLength)) : 0
      return `上传中 ${pct}% · ${this.formatUploadBytes(item.sentBytes)} / ${this.formatUploadBytes(item.byteLength)}`
    }
    if (item.status === 'waiting') return `等待上传 · ${this.formatUploadBytes(item.byteLength)}`
    if (item.status === 'clash') return '存在同名文件，点击选择处理方式'
    return item.message || item.status
  }

  private async saveFile(): Promise<void> {
    const row = this.selected
    const tab = this.tab
    const file = this.file
    const desktop = this.desktop
    if (!row || !tab || !file?.version || !desktop || this.loading) return
    const epoch = this.routeEpoch
    const pane = this.paneEpoch
    const content = this.fileDraft
    this.loading = true
    this.notice = ''
    try {
      const saved = await desktop.saveFile(row, tab, content, file.version)
      if (this.routeEpoch !== epoch || this.paneEpoch !== pane) return
      this.file = saved
      this.editingFile = false
      this.fileDraft = ''
    } catch (error) {
      if (this.routeEpoch === epoch && this.paneEpoch === pane) this.notice = (error as Error).message
    } finally {
      if (this.routeEpoch === epoch && this.paneEpoch === pane) this.loading = false
    }
  }

  private leaveEditor(then: () => void): void {
    if (this.loading && this.editingFile) return
    if (!this.editingFile || this.file?.content === this.fileDraft) { then(); return }
    showOrcaAlertDialog(this.getUIContext(), { message: '舍弃还没保存的改动？',
      primaryButton: { value: '继续编辑', action: () => {} },
      secondaryButton: { value: '舍弃', action: () => { this.editingFile = false; this.fileDraft = ''; then() } } })
  }

  private async loadGit(keepNotice: string = ''): Promise<void> {
    const row = this.selected
    if (!row || !this.desktop) return
    this.stopPane()
    const epoch = this.nextScreen('git')
    this.hasStaged = false
    this.gitAi = false
    this.git = []
    this.gitSnapshot = undefined
    this.gitUncertain = false
    this.gitCollapsedDirs = []
    this.gitBranchCollapsedDirs = []
    this.branchChanges = undefined
    this.branchLoading = false
    this.branchNotice = ''
    this.loading = true
    try {
      const result = await this.desktop.git(row)
      if (this.routeEpoch !== epoch) return
      this.git = result.entries
      this.gitSnapshot = result
      this.hasStaged = !result.readError && result.entries.some((entry) => entry.area === 'staged') &&
        !result.conflictOperation && !result.entries.some((entry) => entry.conflictStatus === 'unresolved')
      this.notice = result.readError || keepNotice
      if (result.readError) return
      if (this.hasStaged) {
        this.desktop.canGenerateCommitMessage(row).then((enabled: boolean) => {
          if (this.routeEpoch === epoch) this.gitAi = enabled
        }).catch(() => {})
      }
      this.branchLoading = true
      this.desktop.branchChanges(row, result.upstreamStatus?.upstreamName).then((comparison: GitBranchChanges | null) => {
        if (this.routeEpoch === epoch) this.branchChanges = comparison ?? undefined
      }).catch((error: Error) => {
        if (this.routeEpoch === epoch) this.branchNotice = error.message
      }).finally(() => {
        if (this.routeEpoch === epoch) this.branchLoading = false
      })
    } catch (error) { if (this.routeEpoch === epoch) this.notice = (error as Error).message }
    finally { if (this.routeEpoch === epoch) this.loading = false }
  }

  private openPullRequest(): void {
    if (!this.selected || !this.desktop) return
    this.prSession = this.desktop.pullRequest(this.selected)
    this.nextScreen('pull-request')
  }

  private async gitWrite(entry?: GitEntry, action: string = ''): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    if (!row || !desktop || this.loading || this.generatingCommit || this.gitUncertain || !this.gitSnapshot || this.gitSnapshot.readError) return
    const epoch = this.routeEpoch
    this.notice = ''
    this.loading = true
    try {
      if (entry && action === 'discard') {
        const warning = await desktop.discard(row, this.gitSnapshot, entry)
        if (warning && this.routeEpoch === epoch) {
          this.gitUncertain = true
          this.notice = warning
          return
        }
      } else if (entry) await desktop.stage(row, entry)
      else if (action === 'stage-all' || action === 'unstage-all') {
        await desktop.bulkStage(row, this.gitSnapshot, action === 'stage-all')
      }
      else if (action === 'commit') {
        if (!this.hasStaged || !this.gitMessage.trim()) return
        await desktop.commit(row, this.gitMessage.trim())
        if (this.routeEpoch === epoch) this.gitMessage = ''
      } else await desktop.syncGit(row, action)
      if (this.routeEpoch === epoch) this.loadGit()
    } catch (error) {
      if (this.routeEpoch === epoch) this.notice = (error as Error).message
    } finally { if (this.routeEpoch === epoch) this.loading = false }
  }

  private confirmDiscard(entry: GitEntry): void {
    if (this.loading || this.gitUncertain || this.gitSnapshot?.readError) return
    const epoch = this.routeEpoch
    const snapshot = this.gitSnapshot
    showOrcaAlertDialog(this.getUIContext(), { title: '丢弃修改', message: `丢弃「${entry.path}」的修改？此操作无法撤销。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '丢弃', action: () => {
        if (this.routeEpoch === epoch && this.gitSnapshot === snapshot) this.gitWrite(entry, 'discard')
      } } })
  }

  private async generateCommit(): Promise<void> {
    const desktop = this.desktop
    const row = this.selected
    if (!desktop || !row || this.loading || this.generatingCommit || !this.hasStaged || !this.gitAi || this.gitMessage.trim()) return
    const run = ++this.generationRun
    this.generatingCommit = true
    this.notice = ''
    try {
      const message = await desktop.generateCommitMessage(row)
      if (this.generationRun === run && !this.gitMessage.trim()) this.gitMessage = message
    } catch (error) { if (this.generationRun === run) this.notice = (error as Error).message }
    finally { if (this.generationRun === run) this.generatingCommit = false }
  }

  private cancelCommitGeneration(): void {
    ++this.generationRun
    this.generatingCommit = false
    if (this.desktop && this.selected) this.desktop.cancelCommitMessage(this.selected).catch(() => {})
  }

  private gitConflictLabel(action: string): string {
    switch (action) {
      case 'keep_file': return '保留文件'
      case 'keep_deletion': return '保留删除'
      case 'complete': return '完成合并'
      case 'abort': return this.gitSnapshot?.conflictOperation === 'rebase' ? '中止变基' : '中止合并'
      default: return '标记为已解决'
    }
  }

  private confirmGitConflict(action: string, entry?: GitEntry): void {
    if (this.loading || this.gitUncertain || this.gitSnapshot?.readError) return
    const title = this.gitConflictLabel(action)
    const epoch = this.routeEpoch
    const message = entry ? `${title}「${entry.path}」？` : `${title}？`
    showOrcaAlertDialog(this.getUIContext(), { message: message,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: title, action: () => { if (this.routeEpoch === epoch) this.writeGitConflict(action, entry) } } })
  }

  private async writeGitConflict(action: string, entry?: GitEntry): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    const snapshot = this.gitSnapshot
    if (!row || !desktop || !snapshot || this.loading || this.gitUncertain) return
    const epoch = this.routeEpoch
    this.loading = true
    this.notice = ''
    try {
      const warning = await desktop.gitConflict(row, snapshot, action, entry)
      if (this.routeEpoch === epoch) {
        if (warning) { this.gitUncertain = true; this.notice = warning }
        else this.loadGit()
      }
    } catch (error) { if (this.routeEpoch === epoch) this.notice = (error as Error).message }
    finally { if (this.routeEpoch === epoch) this.loading = false }
  }

  private async loadDiff(entry: GitEntry, comparison?: GitBranchChanges): Promise<void> {
    const row = this.selected
    if (!row || !this.desktop) return
    const epoch = this.nextScreen('diff')
    this.path = entry.path
    this.diff = ''
    this.loading = true
    try {
      const diff = comparison ? await this.desktop.branchDiff(row, comparison, entry) : await this.desktop.diff(row, entry)
      if (this.routeEpoch === epoch) this.diff = diff
    } catch (error) { if (this.routeEpoch === epoch) this.notice = (error as Error).message }
    finally { if (this.routeEpoch === epoch) this.loading = false }
  }

  private async showBranches(): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    if (!row || !desktop || !this.gitSnapshot || this.loading) return
    const epoch = this.nextScreen('git-branches')
    this.branches = []
    this.branchQuery = ''
    this.loading = true
    try {
      const rows = await desktop.localBranches(row)
      if (epoch === this.routeEpoch) this.branches = rows
    } catch (error) { if (epoch === this.routeEpoch) this.notice = (error as Error).message }
    finally { if (epoch === this.routeEpoch) this.loading = false }
  }

  private async switchBranch(branch: string): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    const snapshot = this.gitSnapshot
    if (!row || !desktop || !snapshot || this.loading) return
    const epoch = this.routeEpoch
    this.loading = true
    let warning = ''
    try { await desktop.checkoutBranch(row, snapshot, branch) }
    catch (error) { warning = (error as Error).message || '无法切换分支。' }
    if (epoch === this.routeEpoch) this.loadGit(warning)
  }

  private async showCollection(kind: string): Promise<void> {
    const desktop = this.desktop
    if (!desktop) return
    const epoch = this.nextScreen('collection')
    this.collection = kind
    this.items = []
    this.loading = true
    this.onDepth(true)
    try {
      const result = await desktop.catalog(kind)
      if (this.routeEpoch === epoch) this.items = result
    } catch (error) { if (this.routeEpoch === epoch) this.notice = (error as Error).message }
    finally { if (this.routeEpoch === epoch) this.loading = false }
  }

  private async openCollectionBot(item: DesktopItem): Promise<void> {
    const desktop = this.desktop
    if (!desktop || this.loading) return
    const epoch = this.routeEpoch
    this.notice = ''
    this.loading = true
    try {
      const bot = await desktop.openBot(item.id)
      if (this.routeEpoch !== epoch) return
      this.fromBots = true
      await this.open(bot.workspace, bot.sessionId)
    } catch (error) {
      if (this.routeEpoch === epoch) this.notice = (error as Error).message
    } finally { if (this.routeEpoch === epoch) this.loading = false }
  }

  private openBotSettings(item: DesktopItem): void {
    if (!this.desktop || this.loading) return
    try {
      this.botSettingsSession = this.desktop.botSettings(item.id)
      this.nextScreen('bot-settings')
    } catch (error) { this.notice = (error as Error).message }
  }

  private openBotItems(item: DesktopItem, initialTab: string = 'items'): void {
    if (!this.desktop || this.loading) return
    try {
      this.botItemsSession = this.desktop.botItems(item.id)
      this.botChatsSession = this.desktop.botChats(item.id)
      this.botPanelFromSession = false
      this.botPanelTab = initialTab
      this.botItemsName = item.title
      this.nextScreen('bot-items')
    } catch (error) { this.notice = (error as Error).message }
  }

  private async openBotActivity(): Promise<void> {
    const row = this.selected
    const desktop = this.desktop
    if (!row || !desktop || !this.connected() || this.loading) return
    const epoch = this.routeEpoch
    this.loading = true
    try {
      const activity = await desktop.botActivity(row)
      if (this.routeEpoch !== epoch) return
      this.botItemsSession = activity.items
      this.botChatsSession = activity.chats
      this.botPanelFromSession = true
      this.botPanelTab = 'items'
      this.botItemsName = row.name
      this.nextScreen('bot-items')
    } catch (error) { if (this.routeEpoch === epoch) this.notice = (error as Error).message }
    finally { if (this.routeEpoch === epoch) this.loading = false }
  }

  private closeBotActivity(): void {
    this.botItemsSession = undefined
    this.botChatsSession = undefined
    if (this.botPanelFromSession) {
      this.nextScreen('session')
      if (this.tab) this.openTab(this.tab)
      void this.retryTabs()
    } else void this.showCollection('bots')
  }

  private mcpSession?: McpSession
  @State private mcpBack: number = 0

  private openMcp(): void {
    if (!this.desktop) return
    this.mcpSession = this.desktop.mcp()
    this.nextScreen('mcp')
    this.onDepth(true)
  }

  private closeMcp(): void {
    this.nextScreen('catalog')
    this.onDepth(false)
    if (!this.catalogLoaded) this.loadCatalog()
  }

  private automationCreate: boolean = false

  private accountsFromSession: boolean = false

  private openAccounts(fromSession: boolean = false): void {
    this.accountsFromSession = fromSession
    this.nextScreen('accounts')
    this.onDepth(true)
  }

  private closeAccounts(): void {
    if (this.accountsFromSession && this.selected) {
      this.accountsFromSession = false
      this.nextScreen('session')
      this.onDepth(true)
      return
    }
    this.accountsFromSession = false
    this.nextScreen('catalog')
    this.onDepth(false)
    if (!this.catalogLoaded) this.loadCatalog()
  }

  private openAutomations(create: boolean = false): void {
    if (!this.desktop) return
    this.automationCreate = create
    this.automationSession = this.desktop.automations()
    this.nextScreen('automations')
    this.onDepth(true)
  }

  private closeAutomations(): void {
    this.nextScreen('catalog')
    this.onDepth(false)
    if (!this.catalogLoaded) this.loadCatalog()
  }

  private handleBackRequest(): void { this.goBack() }

  private goBack(skipChat: boolean = false): void {
    if (this.renameOpen) { if (!this.catalogWriting) this.renameOpen = false; return }
    if (this.newTabOpen) { this.newTabOpen = false; return }
    if (this.sessionSidebarOpen) { this.sessionSidebarOpen = false; return }
    if (this.screen === 'session') {
      const first = this.terminal?.clearSelection() ?? false
      const second = this.secondTerminal?.clearSelection() ?? false
      if (first) this.terminalRevision += 1
      if (second) this.secondRevision += 1
      if (first || second) return
    }
    if (this.screen === 'mcp') { this.mcpBack += 1; return }
    if (this.removeOpen) { this.cancelRemoval(); return }
    if (this.screen === 'accounts') { this.closeAccounts(); return }
    if (this.screen === 'agent-history') { this.historyBack += 1; return }
    if (this.optionsOpen) {
      if (this.optionsPage) this.optionsPage = ''
      else this.optionsOpen = false
      return
    }
    if (this.botCreateOpen) {
      if (this.botTemplateDetail) this.botTemplateDetail = undefined
      else if (this.botTemplatesOpen) this.botTemplatesOpen = false
      else if (this.botImportOpen && !this.botCreating) this.backBotImport()
      else if (!this.botCreating) this.botCreateOpen = false
      return
    }
    if (this.screen === 'catalog') {
      this.onExit()
      return
    }
    if (this.screen === 'pull-request') { this.prBack += 1; return }
    if (this.screen === 'workspace-new') { this.workspaceBack += 1; return }
    if (this.screen === 'tasks' && this.taskHasBack) { this.taskBack += 1; return }
    if (this.screen === 'bot-group') { this.showBotGroups(); return }
    if (this.screen === 'bot-settings') { this.botSettingsBack += 1; return }
    if (this.screen === 'bot-items') { this.botItemsBack += 1; return }
    if (this.screen === 'quick-commands') { this.quickBack += 1; return }
    if (this.screen === 'bot-groups') { this.groupManagerBack += 1; return }
    if (this.screen === 'automations') { this.automationBack += 1; return }
    if (this.editingFile) {
      this.leaveEditor(() => { this.editingFile = false; this.fileDraft = '' })
      return
    }
    if (this.imageZoomed && (this.screen === 'preview' || (this.screen === 'session' && this.tab?.type === 'file'))) {
      this.imageReset += 1
      return
    }
    if (this.screen === 'preview' || (this.screen === 'session' && this.fileReturnTab && this.tab?.id === this.fileReturnTab)) {
      if (this.fileFromChat) {
        this.nextScreen('session')
        if (this.tab) this.openTab(this.tab)
      } else this.returnToFiles()
      return
    }
    if (this.screen === 'files' && this.fileQuery.trim()) { this.searchFiles(''); return }
    if (this.screen === 'diff') { this.loadGit(); return }
    if (this.screen === 'git-branches') { if (!this.loading) this.loadGit(); return }
    if (this.screen === 'review-create') { this.reviewCreateBack += 1; return }
    if (this.screen === 'git-history') { this.gitHistoryBack += 1; return }
    if (!skipChat && this.screen === 'session' && (this.chat || this.terminalTranscript)) {
      this.chatBackRequest += 1
      return
    }
    if (this.selected && this.screen !== 'session' && !this.gitFromCatalog) {
      this.nextScreen('session')
      if (this.tab) this.openTab(this.tab)
      return
    }
    if (this.screen === 'session' && this.fromBots) {
      this.fromBots = false
      this.stopStreams()
      this.desktop?.viewing('')
      this.selected = undefined
      this.tab = undefined
      this.pendingPane = ''
      this.pendingBotId = undefined
      this.showCollection('bots')
      return
    }
    this.stopStreams()
    this.nextScreen('catalog')
    this.gitFromCatalog = false
    this.desktop?.viewing('')
    this.selected = undefined
    this.tab = undefined
    this.pendingPane = ''
    this.pendingBotId = undefined
    this.onDepth(false)
    this.loadCatalog()
  }

  private refreshSections(): void {
    const bots = (this.overview?.bots ?? []).filter((bot) => !bot.executionHost).map((bot) => bot.worktreeId)
    this.workspaceSections = this.desktop?.workspaceSections(this.query, this.collapsedSections, bots) ?? []
    if (this.cardClock === -1 && this.workspaceSections.some((section) =>
      section.rows.some((row) => (row.card?.agents.length ?? 0) > 0))) {
      this.cardClock = setInterval(() => {
        if (this.mounted && this.foreground && this.connected() && this.screen === 'catalog' && !this.catalogWriting) {
          this.refreshSections()
        }
      }, 30000)
    }
  }

  private visibleBots(): HomeFeedRow[] {
    const search = this.query.trim().toLowerCase()
    if (this.workspaceView?.hosts.find((host) => host.id === 'local')?.enabled === false) return []
    return (this.overview?.bots ?? []).filter((row) => !search || `${row.title} ${row.preview}`.toLowerCase().includes(search))
  }

  private async toggleSection(id: string): Promise<void> {
    const desktop = this.desktop
    if (!desktop || this.query.trim() || this.catalogWriting || !this.connected() || this.screen !== 'catalog') return
    const epoch = this.routeEpoch
    this.catalogWriting = true
    try {
      const groups = await desktop.setWorkspaceCollapsed(id, !this.collapsedSections.includes(id))
      if (epoch !== this.routeEpoch) return
      this.collapsedSections = groups
      this.refreshSections()
    } catch (error) {
      if (epoch === this.routeEpoch) this.notice = (error as Error).message || '无法保存折叠状态。'
    } finally {
      this.catalogWriting = false
    }
  }

  private catalogMenuChanged(): void {
    if (this.screen !== 'catalog' || !this.connected()) return
    switch (this.catalogMenuRequest.split(':')[0]) {
      case 'refresh': this.loadCatalog(); break
      case 'tasks': this.taskHasBack = false; this.nextScreen('tasks'); this.onDepth(true); break
      case 'automations': this.openAutomations(); break
      case 'accounts': this.openAccounts(); break
      case 'mcp': this.openMcp(); break
    }
  }

  private optionsLabel(id: string): string {
    switch (id) {
      case 'hosts': return '电脑'
      case 'projects': return '项目'
      case 'groupBy': return '分组方式'
      case 'sortBy': return '排序方式'
      case 'projectOrderBy': return '项目顺序'
      case 'cardLayout': return '卡片布局'
      case 'cardProperties': return this.workspaceView?.cardStyle === 'display' ? '卡片显示' : '显示属性'
      default: return '工作区选项'
    }
  }

  private toggleWorkspaceFilter(field: string, option: WorkspaceFilterOption): void {
    const items = field === 'hosts' ? this.workspaceView?.hosts ?? [] : this.workspaceView?.projects ?? []
    if (field === 'hosts' && option.enabled && items.filter((item) => item.enabled).length === 1) return
    const ids = items.filter((item) => item.id === option.id ? !item.enabled : item.enabled).map((item) => item.id)
    this.writeWorkspaceView(field, '', field === 'hosts' && ids.length === items.length ? [] : ids)
  }

  @Builder
  workspaceOptionsSheet() {
    Column() {
      Row() {
        if (this.optionsPage) {
          Button('返回').backgroundColor(Color.Transparent).fontColor(this.theme.textSecondary)
            .onClick(() => { this.optionsPage = '' })
        }
        Text(this.optionsLabel(this.optionsPage)).layoutWeight(1).fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor(this.theme.textPrimary).textAlign(TextAlign.Center)
        Button('完成').backgroundColor(Color.Transparent).fontColor(this.theme.textPrimary)
          .onClick(() => { this.optionsOpen = false })
      }.height(48).width('100%')
      if (this.catalogWriting) Text('正在保存…').fontSize(12).fontColor(this.theme.textSecondary)
      if (this.optionsError) Text(this.optionsError).fontSize(13).fontColor(this.theme.statusRed).width('100%')
      Scroll() {
        Column({ space: 8 }) {
          if (!this.optionsPage) {
            if ((this.workspaceView?.hosts.length ?? 0) > 1) this.workspaceOptionPageRow('hosts', '')
            if ((this.workspaceView?.projects.length ?? 0) > 1) this.workspaceOptionPageRow('projects', '')
            ForEach(this.workspaceView?.options ?? [], (option: WorkspaceViewChoice) => {
              if (option.id !== 'agentActivityDisplayMode' && (option.id !== 'projectOrderBy' ||
                this.workspaceView?.options.find((item) => item.id === 'groupBy')?.value === 'repo')) {
                this.workspaceOptionPageRow(option.id, option.choices.find((choice) => choice.id === option.value)?.label ?? '')
              }
            }, (option: WorkspaceViewChoice) => option.id)
            if (this.workspaceView) this.workspaceOptionPageRow('cardProperties', this.workspaceView.cardPropertyValue)
            Text('筛选').fontSize(13).fontColor(this.theme.textSecondary).width('100%').padding({ top: 8 })
            ForEach(this.workspaceView?.toggles ?? [], (option: WorkspaceFilterOption) => {
              Row() {
                Text(option.label).layoutWeight(1).fontColor(this.theme.textPrimary)
                Toggle({ type: ToggleType.Switch, isOn: option.enabled }).enabled(this.connected() && !this.catalogWriting)
                  .onChange((value: boolean) => this.writeWorkspaceView(option.id, value ? 'on' : 'off'))
              }.width('100%').height(46).padding({ left: 12, right: 12 }).backgroundColor(this.theme.sheetGroup)
            }, (option: WorkspaceFilterOption) => `${option.id}:${option.enabled}`)
            if ((this.workspaceView?.filterCount ?? 0) > 0) this.chip('清除筛选', () => this.writeWorkspaceView('clear', ''))
          } else if (this.optionsPage === 'hosts' || this.optionsPage === 'projects') {
            ForEach(this.optionsPage === 'hosts' ? this.workspaceView?.hosts ?? [] : this.workspaceView?.projects ?? [],
              (option: WorkspaceFilterOption) => {
                this.workspaceOptionChoiceRow(option.label, option.enabled, () => this.toggleWorkspaceFilter(this.optionsPage, option))
              }, (option: WorkspaceFilterOption) => `${option.id}:${option.enabled}`)
          } else if (this.optionsPage === 'cardProperties') {
            ForEach(this.workspaceView?.cardProperties ?? [], (option: WorkspaceFilterOption) => {
              this.workspaceOptionChoiceRow(option.label, option.enabled, () => this.writeWorkspaceView('cardProperty', option.id))
            }, (option: WorkspaceFilterOption) => `${option.id}:${option.enabled}`)
            if (this.workspaceView?.cardStyle === 'properties') {
              Text('Agent 活动布局').fontSize(13).fontColor(this.theme.textSecondary).width('100%').padding({ top: 8 })
              ForEach(this.workspaceView?.options.find((option) => option.id === 'agentActivityDisplayMode')?.choices ?? [],
                (choice: WorkspaceStatusOption) => {
                  this.workspaceOptionChoiceRow(choice.label,
                    this.workspaceView?.options.find((option) => option.id === 'agentActivityDisplayMode')?.value === choice.id,
                    () => this.writeWorkspaceView('agentActivityDisplayMode', choice.id))
                }, (choice: WorkspaceStatusOption) => choice.id)
            }
          } else {
            ForEach(this.workspaceView?.options.find((option) => option.id === this.optionsPage)?.choices ?? [],
              (choice: WorkspaceStatusOption) => {
                this.workspaceOptionChoiceRow(choice.label,
                  this.workspaceView?.options.find((option) => option.id === this.optionsPage)?.value === choice.id,
                  () => this.writeWorkspaceView(this.optionsPage, choice.id))
              }, (choice: WorkspaceStatusOption) => choice.id)
          }
        }.width('100%')
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  workspaceOptionPageRow(id: string, value: string) {
    Row({ space: 8 }) {
      Text(this.optionsLabel(id)).layoutWeight(1).fontColor(this.theme.textPrimary)
      if (value) Text(value).fontColor(this.theme.textSecondary)
      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([this.theme.textSecondary])
    }.width('100%').height(46).padding({ left: 12, right: 12 }).backgroundColor(this.theme.sheetGroup)
      .onClick(() => { this.optionsPage = id })
  }

  @Builder
  workspaceOptionChoiceRow(label: string, checked: boolean, action: () => void) {
    Button(`${checked ? '✓  ' : ''}${label}`, { type: ButtonType.Normal }).width('100%').height(46)
      .backgroundColor(this.theme.sheetGroup).fontColor(this.theme.textPrimary)
      .enabled(this.connected() && !this.catalogWriting).onClick(action)
  }

  private async writeWorkspaceView(field: string, value: string, ids: string[] = []): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.catalogWriting || this.screen !== 'catalog') return
    const epoch = this.routeEpoch
    this.catalogWriting = true
    try {
      this.optionsError = ''
      await desktop.setWorkspaceView(field, value, ids)
      if (epoch === this.routeEpoch) await this.loadCatalog()
    } catch (error) {
      if (epoch === this.routeEpoch) {
        const message = (error as Error).message || '无法保存工作区视图。'
        if (field === 'cardLayout') await this.loadCatalog()
        if (epoch !== this.routeEpoch) return
        if (this.optionsOpen) this.optionsError = message
        else this.notice = message
      }
    } finally {
      this.catalogWriting = false
    }
  }

  private openCatalogBot(bot: HomeFeedRow): void {
    const row = this.workspaces.find((item) => item.id === bot.worktreeId && item.executionHost === bot.executionHost)
    if (row) this.open(row, bot.paneKey, bot.botId)
    else this.showCollection('bots')
  }

  private async showWorkspaceActions(row: WorkspaceRow): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.catalogWriting) return
    if (!row.canEdit) {
      if (row.canRemove) showOrcaActionSheet(this.getUIContext(), { title: row.name, message: '', sheets: [
        { title: '移除工作区', action: () => { this.inspectRemoval(row) } }
      ] }, this.theme)
      return
    }
    const read = ++this.workspaceMenuRead
    const epoch = this.routeEpoch
    const results = await Promise.all([desktop.workspaceNotificationMute(row), desktop.supportsAgentHistory(row),
      desktop.supportsHistoryHandoff(row)])
    const muted = results[0]
    const history = results[1]
    if (!this.mounted || !this.connected() || this.catalogWriting || read !== this.workspaceMenuRead ||
      epoch !== this.routeEpoch) return
    showOrcaActionSheet(this.getUIContext(), { title: row.name, message: '', sheets: [
      { title: '源代码管理', action: () => {
        this.gitFromCatalog = true
        this.selected = row
        this.onDepth(true)
        this.loadGit()
      } },
      ...(history ? [{ title: 'Agent 历史', action: () => { this.openAgentHistory(row, false) } } as SheetInfo] : []),
      ...(results[2] ? [{ title: '交接给 Agent', action: () => { this.openAgentHistory(row, false, true) } } as SheetInfo] : []),
      { title: row.unread ? '标记为已读' : '标记为未读', action: () => { this.writeWorkspaceFlag(row, false) } },
      { title: row.pinned ? '取消固定' : '固定', action: () => { this.writeWorkspaceFlag(row, true) } },
      ...(muted !== null ? [{ title: muted ? '取消通知静音' : '通知静音',
        action: () => { this.writeWorkspaceMute(row, !muted) } } as SheetInfo] : []),
      { title: '重命名', action: () => {
        this.renameTarget = row
        this.renameDraft = row.displayName ?? row.name
        this.renameError = ''
        this.renameOpen = true
      } },
      ...(!row.executionHost && this.workspaceStatuses.length > 0 ? [{
        title: '状态', action: () => { this.showWorkspaceStatuses(row) }
      } as SheetInfo] : []),
      ...(row.canSleep ? [{ title: '休眠', action: () => { this.sleepWorkspace(row) } } as SheetInfo] : []),
      ...(row.canRemove ? [{ title: '删除', action: () => { this.inspectRemoval(row) } } as SheetInfo] : [])
    ] }, this.theme)
  }

  private cancelRemoval(): void {
    if (this.chooseArchive) this.answerArchive('cancel')
    else if (this.catalogWriting) return
    this.removeOpen = false
  }

  private answerArchive(choice: string): void {
    const resolve = this.chooseArchive
    this.chooseArchive = undefined
    this.removalScript = ''
    resolve?.(choice)
  }

  private async inspectRemoval(row: WorkspaceRow): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.catalogWriting || this.screen !== 'catalog') return
    const epoch = this.routeEpoch
    this.removalName = row.name
    this.removalBranch = row.branch
    this.removal = undefined
    this.removalError = ''
    this.archiveFailed = false
    this.removeOpen = true
    this.catalogWriting = true
    try {
      const removal = await desktop.workspaceRemoval(row)
      if (this.removeOpen && this.routeEpoch === epoch) this.removal = removal
    } catch (error) {
      if (this.removeOpen && this.routeEpoch === epoch) this.removalError = (error as Error).message
    } finally { this.catalogWriting = false }
  }

  private async applyRemoval(waive: boolean): Promise<void> {
    const removal = this.removal
    if (!removal || !this.removeOpen || !this.connected() || this.catalogWriting) return
    const epoch = this.routeEpoch
    const visible = (): boolean => this.mounted && this.foreground && this.connected() && this.removeOpen && this.routeEpoch === epoch
    this.catalogWriting = true
    this.removalError = ''
    try {
      const outcome = await removal.remove((script: string) => new Promise<string>((resolve) => {
        if (!visible()) { resolve('cancel'); return }
        this.chooseArchive = resolve
        this.removalScript = script || '（空脚本）'
      }), waive, visible)
      if (!visible()) return
      if (outcome.state === 'accepted') {
        this.removeOpen = false
        await this.loadCatalog()
      } else if (outcome.state === 'hook-failed') {
        this.archiveFailed = true
        this.removalError = outcome.message
      }
    } catch (error) {
      if (visible()) {
        this.removalError = (error as Error).message || '无法确认删除结果，请刷新工作区。'
        this.removal = undefined
      }
    } finally { this.catalogWriting = false }
  }

  @Builder
  private workspaceRemovalSheet() {
    Scroll() {
      Column({ space: 12 }) {
        Text(this.removalScript ? '审查归档脚本' : this.removal?.folder ? '移除工作区' : '删除工作区')
          .fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).width('100%')
        Text(this.removalBranch ? `${this.removalName} · ${this.removalBranch}` : this.removalName)
          .fontSize(15).fontColor(this.theme.textPrimary).width('100%')
        if (this.removalScript) {
          Text(this.removalScript).fontSize(13).fontFamily('monospace').fontColor(this.theme.textSecondary).width('100%')
          Row({ space: 8 }) {
            Button('取消', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textSecondary, this.theme.sheetGroup, 40))
              .layoutWeight(1).onClick(() => this.cancelRemoval())
            Button('跳过脚本', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.sheetGroup, 40))
              .layoutWeight(1).onClick(() => this.answerArchive('skip'))
            Button('运行一次', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.primaryButtonFg, this.theme.primaryButtonBg, 40))
              .layoutWeight(1).onClick(() => this.answerArchive('run'))
          }.width('100%')
        } else {
          if (this.removal) {
            if (this.removal.folder) {
              Text('此操作会从 Orca 移除工作区，磁盘上的文件夹会保留。').fontColor(this.theme.textSecondary).width('100%')
            } else {
              if (this.removal.changes > 0) Text(`将丢失 ${this.removal.changes} 项未提交改动。`)
                .fontColor(this.theme.statusRed).width('100%')
              if (this.removal.ignored > 0) Text(`有 ${this.removal.ignored} 个被 Git 忽略的文件或文件夹可能丢失。`)
                .fontColor(this.theme.statusRed).width('100%')
              if (this.removal.changes < 0 || !this.removal.checkedIgnored) Text('部分本地文件未能核对。')
                .fontColor(this.theme.textSecondary).width('100%')
              if (this.removal.environment) Text(this.removal.destroysEnvironment ?
                `同时销毁环境「${this.removal.environment}」，其中的未保存工作和运行中的终端会丢失。` :
                `环境「${this.removal.environment}」将继续运行。`).fontColor(this.theme.textSecondary).width('100%')
            }
          }
          if (this.removalError) Text(this.removalError).fontColor(this.theme.statusRed).width('100%')
          if (this.catalogWriting) LoadingProgress().width(24).height(24).color(this.theme.textSecondary)
          Row({ space: 8 }) {
            Button('取消', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textSecondary, this.theme.sheetGroup, 40))
              .layoutWeight(1).enabled(!this.catalogWriting).onClick(() => this.cancelRemoval())
            if (this.removal) Button(this.archiveFailed ? '仍然删除' : this.removal.folder ? '移除' : '删除', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle('#FFFFFF', this.theme.statusRed, 40))
              .layoutWeight(1).enabled(!this.catalogWriting && this.connected()).onClick(() => this.applyRemoval(this.archiveFailed))
          }.width('100%')
        }
      }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
    }.scrollBar(BarState.Off)
  }

  private async sleepWorkspace(row: WorkspaceRow): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.catalogWriting || this.screen !== 'catalog') return
    const epoch = this.routeEpoch
    this.catalogWriting = true
    this.notice = ''
    try {
      await desktop.sleepWorkspace(row)
      if (epoch === this.routeEpoch) this.refreshSections()
    } catch (error) {
      if (epoch === this.routeEpoch) this.notice = (error as Error).message || '无法休眠工作区。'
    } finally {
      this.catalogWriting = false
    }
  }

  private openAgentHistory(row: WorkspaceRow, fromSession: boolean, pickingHandoff: boolean = false): void {
    const desktop = this.desktop
    if (!desktop) return
    this.historyWorkspace = row
    this.historySession = desktop.agentHistory(row)
    this.historyFromSession = fromSession
    this.historyPickingHandoff = pickingHandoff
    this.stopStreams()
    this.desktop?.viewing('')
    this.nextScreen('agent-history')
    this.onDepth(true)
  }

  private closeAgentHistory(): void {
    const row = this.historyWorkspace
    if (this.historyFromSession && row) {
      this.open(row, this.tab?.paneKey ?? this.tab?.id ?? '')
    } else {
      this.nextScreen('catalog')
      this.onDepth(false)
      if (!this.catalogLoaded) this.loadCatalog()
    }
  }

  private async showSessionMore(): Promise<void> {
    const desktop = this.desktop
    const row = this.selected
    if (!desktop || !row || !this.connected()) return
    const epoch = this.routeEpoch
    this.sessionMenuHistory = false
    this.sessionMenuOpen = true
    const history = await desktop.supportsAgentHistory(row).catch(() => false)
    if (this.mounted && epoch === this.routeEpoch && this.sessionMenuOpen) this.sessionMenuHistory = history
  }

  @Builder
  private sessionMenu() {
    Menu() {
      if (this.sessionMenuHistory) {
        MenuItem({ content: 'Agent 历史' }).contentFontColor(this.theme.textPrimary).height(44).onClick(() => {
          const row = this.selected
          this.sessionMenuOpen = false
          if (row) this.leaveEditor(() => this.openAgentHistory(row, true))
        })
      }
      MenuItem({ content: '快速命令' }).contentFontColor(this.theme.textPrimary).height(44).onClick(() => {
        this.sessionMenuOpen = false
        this.leaveEditor(() => this.openQuickCommands())
      })
      if (this.terminal && (this.companion() || this.secondTerminal)) {
        MenuItem({ content: this.labels['终端布局'] ?? '终端布局' }).contentFontColor(this.theme.textPrimary).height(44)
          .onClick(() => this.chooseTerminalLayout())
      }
      if (this.chat || this.terminalTranscript || this.terminal) {
        MenuItem({ content: '文字大小' }).contentFontColor(this.theme.textPrimary).height(44).onClick(() => {
          this.sessionMenuOpen = false
          this.onTextSettings(this.terminal ? 'terminal' : 'chat')
        })
      }
    }.width(252).backgroundColor(this.theme.sheetGroup)
  }

  private async writeWorkspaceMute(row: WorkspaceRow, muted: boolean): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.catalogWriting || this.screen !== 'catalog') return
    this.catalogWriting = true
    this.notice = ''
    const epoch = this.routeEpoch
    try {
      await desktop.setWorkspaceNotificationMute(row, muted)
    } catch (error) {
      if (epoch === this.routeEpoch) this.notice = (error as Error).message || '无法保存通知设置。'
    } finally {
      this.catalogWriting = false
    }
  }

  private showWorkspaceStatuses(row: WorkspaceRow): void {
    showOrcaActionSheet(this.getUIContext(), { title: '状态', message: '', sheets: this.workspaceStatuses.map((status): SheetInfo => ({
      title: status.label, action: () => { this.writeWorkspaceStatus(row, status.id) }
    })) }, this.theme)
  }

  private async writeWorkspaceStatus(row: WorkspaceRow, status: string): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.catalogWriting || this.screen !== 'catalog') return
    const epoch = this.routeEpoch
    this.catalogWriting = true
    try {
      await desktop.setWorkspaceStatus(row, status)
      if (epoch === this.routeEpoch) await this.loadCatalog()
    } catch (error) {
      if (epoch === this.routeEpoch) this.notice = (error as Error).message || '无法更改工作区状态。'
    } finally { this.catalogWriting = false }
  }

  private async writeWorkspaceFlag(row: WorkspaceRow, pin: boolean): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.catalogWriting || this.screen !== 'catalog') return
    const epoch = this.routeEpoch
    this.catalogWriting = true
    try {
      if (pin) await desktop.setWorkspacePinned(row, !row.pinned)
      else await desktop.setWorkspaceUnread(row, row.unread !== true)
      if (epoch === this.routeEpoch) await this.loadCatalog()
    } catch (error) {
      if (epoch === this.routeEpoch) this.notice = (error as Error).message || '无法更新工作区。'
    } finally { this.catalogWriting = false }
  }

  private async saveWorkspaceName(): Promise<void> {
    const terminal = this.screen === 'session' ? this.terminalRenameTarget : undefined
    const row = terminal ? this.selected : this.renameTarget
    const desktop = this.desktop
    if (!row || !desktop || !this.renameOpen || !this.connected() || this.catalogWriting) return
    const name = this.renameDraft.trim()
    if (name === (terminal?.title ?? row.displayName ?? row.name)) { this.renameOpen = false; return }
    const epoch = this.routeEpoch
    this.catalogWriting = true
    this.renameError = ''
    try {
      if (terminal) {
        await desktop.renameTerminal(row, terminal, name)
        if (this.mounted && this.routeEpoch === epoch) void this.retryTabs()
      } else await desktop.renameWorkspace(row, name)
      this.renameOpen = false
      if (this.mounted && this.screen === 'catalog') await this.loadCatalog()
    } catch (error) {
      if (this.renameOpen) this.renameError = (error as Error).message || '无法重命名工作区。'
    } finally { this.catalogWriting = false }
  }

  @Builder
  workspaceRenameSheet() {
    Column({ space: 8 }) {
      Row() {
        Button('取消').backgroundColor(Color.Transparent).fontColor(this.theme.textSecondary)
          .enabled(!this.catalogWriting).onClick(() => { this.renameOpen = false })
        Text(this.screen === 'session' ? '重命名终端' : '重命名工作区').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          .layoutWeight(1).textAlign(TextAlign.Center)
        Button('保存').backgroundColor(Color.Transparent).fontColor(this.theme.textPrimary)
          .enabled(this.connected() && !this.catalogWriting).onClick(() => this.saveWorkspaceName())
      }.width('100%').height(44)
      TextInput({ text: this.renameDraft, placeholder: this.screen === 'session' ? '终端名称' : '工作区名称' })
        .width('100%').height(44).fontColor(this.theme.textPrimary).backgroundColor(this.theme.sheetGroup)
        .defaultFocus(true).enabled(!this.catalogWriting).enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => { this.renameDraft = value })
        .onSubmit(() => this.saveWorkspaceName())
      Text(this.renameError || (this.connected() ? '留空将使用默认名称。' : '请先重新连接电脑。'))
        .fontSize(13).fontColor(this.renameError ? this.theme.statusRed : this.theme.textSecondary)
        .width('100%')
    }.width('100%').padding({ left: 16, right: 16, bottom: 16 })
  }

  private collectionTitle(): string {
    switch (this.collection) {
      case 'bots': return 'Bots'
      case 'mcp': return 'MCP 服务器'
      default: return '账号'
    }
  }

  private async offerBotCreation(): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.connected() || this.botCreateOpen) return
    const serial = ++this.botChoicesRead
    this.botName = ''
    this.botPurpose = ''
    this.botMascot = desktop.shuffleBotMascot('')
    this.botComputers = []
    this.botAgents = []
    this.botAgent = ''
    this.botTemplates = []
    this.botTemplatesOpen = false
    this.botTemplateDetail = undefined
    this.botTemplateSearch = ''
    this.botTemplateCategory = ''
    this.botTemplateId = ''
    this.closeBotImport()
    this.botCreateError = ''
    this.botChoicesLoading = true
    this.botCreateOpen = true
    try {
      const computers = await desktop.botComputers()
      if (!this.botCreateOpen || this.botChoicesRead !== serial) return
      this.botComputers = computers
      await this.readBotAgents('')
    } catch (error) {
      if (!this.botCreateOpen || this.botChoicesRead !== serial) return
      this.botCreateError = (error as Error).message
      this.botChoicesLoading = false
    }
  }

  private async readBotAgents(computer: string): Promise<void> {
    const desktop = this.desktop
    if (!desktop) return
    const serial = ++this.botChoicesRead
    this.botComputer = computer
    this.botAgents = []
    this.botAgent = ''
    this.botTemplates = []
    this.botCreateError = ''
    this.botChoicesLoading = true
    try {
      const answer = await desktop.botAgentOptions(computer)
      if (!this.botCreateOpen || this.botChoicesRead !== serial) return
      this.botAgents = answer.agents
      this.botAgent = answer.defaultAgent
      this.botTemplates = answer.templates
      if (!answer.templates.some((item) => item.id === this.botTemplateId)) this.botTemplateId = ''
      if (!answer.agents.length) this.botCreateError = '这台电脑没有可用的 Agent。'
    } catch (error) {
      if (this.botCreateOpen && this.botChoicesRead === serial) this.botCreateError = (error as Error).message
    } finally {
      if (this.botChoicesRead === serial) this.botChoicesLoading = false
    }
  }

  private botCanCreate(): boolean {
    return this.connected() && !this.botCreating && !this.botChoicesLoading &&
      this.botName.trim().length > 0 && this.botAgent.length > 0
  }

  private async saveBot(): Promise<void> {
    const desktop = this.desktop
    if (!desktop || !this.botCanCreate()) return
    const epoch = this.routeEpoch
    this.botCreating = true
    this.botCreateError = ''
    try {
      const created = await desktop.createBot(this.botComputer, this.botName, this.botPurpose, this.botAgent,
        this.botMascot, this.botTemplateId, this.botImportOpen ? this.botImportId : undefined,
        this.botExportOpen ? this.botExportReply : undefined)
      if (!this.mounted || epoch !== this.routeEpoch || !this.botCreateOpen) return
      this.botCreateOpen = false
      this.fromBots = this.screen === 'collection'
      void this.open(created.workspace, created.sessionId)
    } catch (error) {
      if (this.botCreateOpen) this.botCreateError = (error as Error).message || '无法创建 Bot。'
    } finally {
      this.botCreating = false
    }
  }

  private closeBotImport(): void {
    this.botImportRead += 1
    this.botImportOpen = false
    this.botImportLoading = false
    this.botImports = []
    this.botImportId = ''
    this.botExportOpen = false
    this.botFoldersOpen = false
    this.botImportFolder = undefined
    this.botExportFolder = undefined
    this.botExportReply = ''
    this.botFolderPath = []
    this.botCreateError = ''
  }

  private async readBotImports(): Promise<void> {
    const desktop = this.desktop
    if (!desktop || this.botCreating || this.botChoicesLoading) return
    const read = ++this.botImportRead
    this.botImportOpen = true
    this.botImportLoading = true
    this.botImports = []
    this.botImportId = ''
    this.botCreateError = ''
    try {
      const rows = await desktop.botImportChoices(this.botComputer)
      if (!this.botCreateOpen || this.botImportRead !== read) return
      this.botImports = rows
      const first = rows[0]
      if (first) this.selectBotImport(first)
    } catch (error) {
      if (this.botCreateOpen && this.botImportRead === read) this.botCreateError = (error as Error).message || '无法读取导入来源。'
    } finally { if (this.botImportRead === read) this.botImportLoading = false }
  }

  private selectBotImport(row: DesktopItem): void {
    this.botImportId = row.id
    this.botName = row.enabled === false ? '' : row.title.slice(0, 64)
  }

  private async continueBotImport(): Promise<void> {
    const desktop = this.desktop
    if (!desktop || this.botCreating || this.botImportLoading || !this.botImportId) return
    const epoch = this.routeEpoch
    this.botCreating = true
    this.botCreateError = ''
    try {
      const destination = await desktop.continueBotImport(this.botComputer, this.botImportId)
      if (!this.mounted || !this.botCreateOpen || epoch !== this.routeEpoch) return
      this.botCreateOpen = false
      this.fromBots = this.screen === 'collection'
      await this.open(destination.workspace, destination.sessionId, undefined, destination.draft)
    } catch (error) {
      if (this.botCreateOpen && epoch === this.routeEpoch) this.botCreateError = (error as Error).message
    } finally { this.botCreating = false }
  }

  private backBotImport(): void {
    if (this.botFoldersOpen) {
      this.botFoldersOpen = false
      this.botImportLoading = false
      this.botImportRead += 1
      this.botCreateError = ''
    } else if (this.botExportOpen) {
      this.botExportOpen = false
      this.botExportFolder = undefined
      this.botExportReply = ''
      this.botImportId = ''
      if (this.botImports.length) this.selectBotImport(this.botImports[0])
    } else this.closeBotImport()
  }

  private async openImportFolder(id: string, parent: boolean = false): Promise<void> {
    const desktop = this.desktop
    if (!desktop || this.botImportLoading || this.botCreating) return
    const at = ++this.botImportRead
    this.botFoldersOpen = true
    this.botCreateError = ''
    this.botImportLoading = true
    try {
      const folder = await desktop.botImportDirectory(this.botComputer, id)
      if (!this.botCreateOpen || at !== this.botImportRead) return
      if (parent) this.botFolderPath.pop()
      else this.botFolderPath.push(id)
      this.botImportFolder = folder
    } catch (error) {
      if (at === this.botImportRead && this.botCreateOpen) this.botCreateError = (error as Error).message
    } finally { if (at === this.botImportRead) this.botImportLoading = false }
  }

  private chooseExportFolder(folder: BotImportDirectory): void {
    this.botExportFolder = folder
    this.botImportId = folder.id
    this.botName = folder.title.slice(0, 64)
    this.botFoldersOpen = false
  }

  private botCategory(category: string): string {
    switch (category) {
      case 'coding': return '编程'
      case 'releases': return '发布和 CI'
      case 'support': return '支持和分流'
      case 'planning': return '规划和文档'
      case 'ops': return '运维'
      case 'personal': return '个人助手'
      default: return '全部'
    }
  }

  private selectBotTemplate(template?: NewBotTemplate): void {
    this.botTemplateId = template?.id ?? ''
    if (template) {
      this.botName = template.name
      this.botMascot = template.mascot
    }
    this.botTemplatesOpen = false
    this.botTemplateDetail = undefined
  }

  private visibleBotTemplates(): NewBotTemplate[] {
    const query = this.botTemplateSearch.trim().toLowerCase()
    return this.botTemplates.filter((template: NewBotTemplate) =>
      (!this.botTemplateCategory || template.category === this.botTemplateCategory) &&
        `${template.title} ${template.description} ${this.botCategory(template.category)}`.toLowerCase().includes(query))
  }

  @Builder
  botTemplateDetails(template: NewBotTemplate) {
    Column({ space: 8 }) {
      Row() {
        this.chip('返回', () => this.botTemplateDetail = undefined)
        Text(template.title).fontSize(18).fontColor(this.color).layoutWeight(1).textAlign(TextAlign.Center)
      }.width('100%')
      Scroll() {
        Column({ space: 12 }) {
          Image($rawfile(`orca-mobile/mascots/${template.mascot}.webp`)).width(56).height(56).objectFit(ImageFit.Contain)
          Text(`${this.botCategory(template.category)} · Orca`).fontSize(13).fontColor(this.muted)
          Text(template.description).fontSize(14).fontColor(this.color).textAlign(TextAlign.Center)
          Button('使用模板…').attributeModifier(orcaButton()).width('100%').onClick(() => this.selectBotTemplate(template))
          Column({ space: 8 }) {
            ForEach(template.examples, (example: string) => {
              Text(example).fontSize(14).fontColor(this.color).width('100%')
            })
          }.padding(12).width('100%').borderRadius(10).backgroundColor(this.theme.sheetGroup)
          this.listRow('首次聊天', template.firstChat)
          if (template.needsSetup) this.listRow('需要设置', template.needsSetup)
          Text('随模板提供').fontSize(14).fontColor(this.muted).width('100%')
          ForEach(template.includes, (row: DesktopItem) => {
            this.listRow(row.title, row.detail)
          }, (row: DesktopItem) => row.id)
        }.width('100%').padding({ bottom: 16 })
      }.width('100%').layoutWeight(1).align(Alignment.TopStart)
    }.width('100%').height('100%').padding(16)
  }

  @Builder
  botTemplateList() {
    Column({ space: 8 }) {
      Row() {
        this.chip('返回', () => this.botTemplatesOpen = false)
        Text('Bot 模板').fontSize(18).fontColor(this.color).layoutWeight(1).textAlign(TextAlign.Center)
      }.width('100%')
      TextInput({ text: this.botTemplateSearch, placeholder: '搜索模板' }).width('100%')
        .fontColor(this.color).backgroundColor(this.theme.sheetGroup).onChange((value: string) => this.botTemplateSearch = value)
      Scroll() {
        Row({ space: 8 }) {
          ForEach(['', 'coding', 'releases', 'support', 'planning', 'ops', 'personal'], (category: string) => {
            this.chip(this.botCategory(category), () => this.botTemplateCategory = category, this.botTemplateCategory === category)
          }, (category: string) => category)
        }
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
      List() {
        ForEach(this.visibleBotTemplates(), (template: NewBotTemplate) => {
          ListItem() {
            Row() {
              Image($rawfile(`orca-mobile/mascots/${template.mascot}.webp`)).width(32).height(32).objectFit(ImageFit.Contain)
              Column() { this.listRow(template.title, template.description) }.layoutWeight(1)
              Text('›').fontSize(20).fontColor(this.muted)
            }.padding({ left: 12, right: 12 })
          }.onClick(() => this.botTemplateDetail = template)
        }, (template: NewBotTemplate) => template.id)
        if (!this.visibleBotTemplates().length) {
          ListItem() { this.listRow('没有匹配的模板', '') }
        }
        ListItem() { this.listRow('空白 Bot', '在第一次聊天中告诉它要做什么。') }.onClick(() => this.selectBotTemplate())
      }.width('100%').layoutWeight(1).divider({ strokeWidth: 1, color: this.theme.borderSubtle, startMargin: 14 })
    }.width('100%').height('100%').padding(16)
  }

  @Builder
  botCreationSheet() {
    if (this.botTemplateDetail) this.botTemplateDetails(this.botTemplateDetail)
    else if (this.botTemplatesOpen) this.botTemplateList()
    else if (this.botImportOpen && this.botFoldersOpen) this.botFolderForm()
    else if (this.botImportOpen) this.botImportForm()
    else this.botCreationForm()
  }

  @Builder
  botImportForm() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Button('返回').attributeModifier(orcaButton()).enabled(!this.botCreating).onClick(() => this.backBotImport())
        Text('从其他应用导入').fontSize(16).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (!this.botExportOpen) Button('刷新').attributeModifier(orcaButton()).enabled(!this.botCreating && !this.botImportLoading).onClick(() => this.readBotImports())
      }.width('100%')
      Text(`运行在 ${this.botComputers.find((item: DesktopItem) => item.id === this.botComputer)?.title || this.hostName}`)
        .fontSize(13).fontColor(this.theme.textSecondary).width('100%')
      if (this.botImportLoading) LoadingProgress().width(24).height(24)
      if (this.botExportOpen) {
        Button('复制给原 Bot 的导出说明').attributeModifier(orcaButton()).enabled(!this.botCreating).onClick(() => {
          const prompt = this.desktop?.botExportPrompt()
          if (prompt) this.copyFileLabel(prompt)
        })
        Button(this.botExportFolder?.detail ?? '选择电脑上的导出文件夹').enabled(!this.botCreating)
          .onClick(() => { this.botFolderPath = []; this.botImportFolder = undefined; this.openImportFolder('') })
        TextArea({ text: this.botExportReply, placeholder: '粘贴原 Bot 的回复（可选）' }).height(72)
          .fontColor(this.theme.textPrimary).backgroundColor(this.theme.sheetGroup).enabled(!this.botCreating)
          .onChange((value: string) => this.botExportReply = value)
      } else if (this.botImports.length) {
        Select(this.botImports.map((row: DesktopItem): SelectOption => ({ value: `${row.title} · ${row.detail}` })))
          .selected(this.botImports.findIndex((row: DesktopItem) => row.id === this.botImportId))
          .enabled(!this.botCreating).onSelect((index: number) => this.selectBotImport(this.botImports[index]))
      } else if (!this.botImportLoading && !this.botCreateError) {
        Text('这台电脑没有发现可导入的 Bot。').fontSize(14).fontColor(this.theme.textSecondary)
      }
      if (!this.botExportOpen) Button('从导出文件夹导入').enabled(!this.botCreating && !this.botImportLoading)
        .onClick(() => { this.botExportOpen = true; this.botImportId = ''; this.botName = ''; this.botCreateError = '' })
      if (this.botImports.length || this.botExportOpen) {
        TextInput({ text: this.botName, placeholder: '新 Bot 名称' }).fontColor(this.theme.textPrimary)
          .backgroundColor(this.theme.sheetGroup).maxLength(64).enabled(!this.botCreating)
          .onChange((value: string) => this.botName = value)
        if (this.botAgents.length) {
          Select(this.botAgents.map((item: DesktopItem): SelectOption => ({ value: item.title })))
            .selected(this.botAgents.findIndex((item: DesktopItem) => item.id === this.botAgent)).enabled(!this.botCreating)
            .onSelect((index: number) => this.botAgent = this.botAgents[index].id)
        }
        Text('密钥和登录保留在原应用。').fontSize(13).fontColor(this.theme.textSecondary)
        if (!this.botName.trim() && !this.botExportOpen &&
          this.botImports.some((row: DesktopItem) => row.id === this.botImportId && row.enabled === false)) {
          Button(this.botCreating ? '正在打开…' : '更新原 Bot').attributeModifier(orcaButton()).enabled(this.connected() && !this.botCreating && !this.botImportLoading)
            .onClick(() => this.continueBotImport())
        } else {
          Button(this.botCreating ? '正在导入…' : '导入为新 Bot').attributeModifier(orcaButton()).enabled(!!this.botImportId && this.botCanCreate())
            .onClick(() => this.saveBot())
        }
      }
      if (this.botCreateError) Text(this.botCreateError).fontSize(13).fontColor(this.theme.statusRed).width('100%')
    }.width('100%').padding(16)
  }

  @Builder
  botFolderForm() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Button('返回').attributeModifier(orcaButton()).onClick(() => this.backBotImport())
        Text('选择导出文件夹').fontSize(16).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (this.botFolderPath.length > 1) Button('上一级').attributeModifier(orcaButton()).enabled(!this.botImportLoading)
          .onClick(() => this.openImportFolder(this.botFolderPath[this.botFolderPath.length - 2], true))
        else Button('主目录').attributeModifier(orcaButton()).enabled(!this.botImportLoading).onClick(() => this.openImportFolder('home'))
      }.width('100%')
      if (this.botImportFolder) {
        Text(this.botImportFolder.detail).fontSize(13).fontColor(this.theme.textSecondary).width('100%').maxLines(2)
        List() {
          ForEach(this.botImportFolder.folders, (folder: DesktopItem) => {
            ListItem() { this.listRow(folder.title, '') }.enabled(!this.botImportLoading)
              .onClick(() => this.openImportFolder(folder.id))
          }, (folder: DesktopItem) => folder.id)
        }.width('100%').layoutWeight(1)
        Button('选定此文件夹').attributeModifier(orcaButton()).enabled(!this.botImportLoading && !!this.botImportFolder.id).onClick(() => {
          if (this.botImportFolder) this.chooseExportFolder(this.botImportFolder)
        })
      } else if (!this.botImportLoading) Button('重试').attributeModifier(orcaButton()).onClick(() => this.openImportFolder(''))
      if (this.botImportLoading) LoadingProgress().width(24).height(24)
      if (this.botCreateError) Text(this.botCreateError).fontSize(13).fontColor(this.theme.statusRed).width('100%')
    }.width('100%').height('100%').padding(16)
  }

  @Builder
  botCreationForm() {
    Column({ space: 10 }) {
      Row() {
        Button('取消').backgroundColor(Color.Transparent).fontColor(this.theme.textSecondary)
          .enabled(!this.botCreating).onClick(() => { this.botCreateOpen = false })
        Text('新建 Bot').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          .layoutWeight(1).textAlign(TextAlign.Center)
        Button(this.botCreating ? '正在创建…' : '创建').backgroundColor(Color.Transparent).fontColor(this.theme.textPrimary)
          .enabled(this.botCanCreate()).onClick(() => this.saveBot())
      }.width('100%').height(44)
      if (this.botMascot) {
        Image($rawfile(`orca-mobile/mascots/${this.botMascot}.webp`)).width(64).height(64).objectFit(ImageFit.Contain)
          .accessibilityText('更换 Bot 头像').onClick(() => {
            if (!this.botCreating && this.desktop) this.botMascot = this.desktop.shuffleBotMascot(this.botMascot)
          })
      }
      TextInput({ text: this.botName, placeholder: 'Bot 名称' }).width('100%').maxLength(64)
        .fontColor(this.theme.textPrimary).backgroundColor(this.theme.sheetGroup).enabled(!this.botCreating)
        .defaultFocus(true).enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => { this.botName = value }).onSubmit(() => this.saveBot())
      if (this.botTemplateId) {
        Text(this.botTemplates.find((item) => item.id === this.botTemplateId)?.description ?? '')
          .width('100%').fontColor(this.theme.textSecondary).fontSize(13)
      } else {
        TextArea({ text: this.botPurpose, placeholder: '它是谁，要做什么' }).width('100%').height(80).maxLength(1000)
          .fontColor(this.theme.textPrimary).backgroundColor(this.theme.sheetGroup).enabled(!this.botCreating)
          .onChange((value: string) => { this.botPurpose = value })
      }
      if (this.botComputers.length > 1) {
        Row() {
          Text('运行在').fontColor(this.theme.textPrimary).layoutWeight(1)
          Select(this.botComputers.map((item): SelectOption => ({ value: item.id ? item.title : this.hostName })))
            .selected(this.botComputers.findIndex((item) => item.id === this.botComputer)).enabled(!this.botCreating)
            .onSelect((index: number) => this.readBotAgents(this.botComputers[index].id))
        }.width('100%')
      }
      Row() {
        Text('Agent').fontColor(this.theme.textPrimary).layoutWeight(1)
        if (this.botChoicesLoading) LoadingProgress().width(20).height(20)
        else if (this.botAgents.length > 0) {
          Select(this.botAgents.map((item): SelectOption => ({ value: item.title })))
            .selected(this.botAgents.findIndex((item) => item.id === this.botAgent)).enabled(!this.botCreating)
            .onSelect((index: number) => { this.botAgent = this.botAgents[index].id })
        }
      }.width('100%')
      if (this.botTemplates.length > 0) {
        Row() {
          Text('使用模板').fontColor(this.theme.textPrimary).layoutWeight(1)
          Button(this.botTemplates.find((item) => item.id === this.botTemplateId)?.title ?? '浏览模板').attributeModifier(orcaButton())
            .enabled(!this.botCreating).onClick(() => this.botTemplatesOpen = true)
        }.width('100%')
      }
      Button('从其他应用导入').attributeModifier(orcaButton()).enabled(!this.botCreating && !this.botChoicesLoading && this.botAgents.length > 0)
        .onClick(() => this.readBotImports())
      if (this.botCreateError) {
        Text(this.botCreateError).fontSize(13).fontColor(this.theme.statusRed).width('100%')
      }
    }.width('100%').padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  chip(label: string, action: () => void, primary: boolean = false) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(primary ? this.theme.primaryButtonFg : this.theme.textPrimary)
    }
    .height(34)
    .padding({ left: 12, right: 12 })
    .borderRadius(10)
    .backgroundColor(primary ? this.theme.primaryButtonBg : this.theme.bgRaised)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .stateStyles({
      pressed: { .opacity(0.7) },
      normal: { .opacity(1) }
    })
    .onClick(action)
  }

  @Builder
  listRow(title: string, detail: string) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(title).fontSize(16).fontColor(this.theme.textPrimary).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (detail) Text(detail).fontColor(this.theme.textSecondary).fontSize(13).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 }).alignItems(VerticalAlign.Center)
  }

  @Builder
  catalogStatus() {
    Column({ space: 6 }) {
      if (this.connection === 'auth-failed') {
        SymbolGlyph($r('sys.symbol.key')).fontSize(24).fontColor([this.theme.textMuted])
        Text('配对被拒绝').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
        Text('请在电脑端 Orca 重新配对。').fontSize(13).fontColor(this.theme.textSecondary)
        Row({ space: 8 }) {
          this.chip('重试', () => this.desktop?.retry())
          this.chip('重新配对', this.onRepair)
        }
      } else if (!this.connected()) {
        if (this.connectionOutage) {
          SymbolGlyph($r('sys.symbol.link')).fontSize(24).fontColor([this.theme.textMuted])
          Text('无法连接桌面').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          Text('请确认电脑已唤醒且 Orca 正在运行').fontSize(13).fontColor(this.theme.textSecondary)
          this.chip('重新连接', () => this.desktop?.retry())
        } else {
          LoadingProgress().width(24).height(24).color(this.theme.textSecondary)
          Text('正在加载工作区…').fontSize(13).fontColor(this.theme.textSecondary)
        }
      } else if (this.catalogError) {
        SymbolGlyph($r('sys.symbol.warning')).fontSize(24).fontColor([this.theme.textMuted])
        Text('无法从此主机加载工作区').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
        Button(this.showCatalogDetails ? '隐藏详情' : '详情', { type: ButtonType.Normal })
          .height(44).fontSize(12).fontColor(this.theme.textMuted).backgroundColor(Color.Transparent)
          .onClick(() => { this.showCatalogDetails = !this.showCatalogDetails })
        if (this.showCatalogDetails) {
          Text(this.catalogError).fontSize(11).fontColor(this.theme.textSecondary)
            .textAlign(TextAlign.Center).maxLines(4).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        this.chip('重试', () => this.loadCatalog())
      } else if (this.loading || !this.catalogLoaded) {
        LoadingProgress().width(24).height(24).color(this.theme.textSecondary)
        Text('正在加载工作区…').fontSize(13).fontColor(this.theme.textSecondary)
      } else if (this.query.trim()) {
        SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(24).fontColor([this.theme.textMuted])
        Text('没有匹配的工作区').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
        this.chip('清除搜索', () => { this.query = ''; this.refreshSections() })
      } else if ((this.workspaceView?.filterCount ?? 0) > 0) {
        Text('没有符合筛选条件的工作区').fontSize(15).fontColor(this.theme.textPrimary)
        this.chip('清除筛选', () => this.writeWorkspaceView('clear', ''))
      } else {
        SymbolGlyph($r('sys.symbol.folder')).fontSize(24).fontColor([this.theme.textMuted])
        Text('暂无工作区').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
        this.chip('新建工作区', () => this.offerWorkspace())
      }
    }.width('100%').layoutWeight(1).padding(24).justifyContent(FlexAlign.Center)
  }

  @Builder
  sectionHeading(id: string, title: string, count: number, depth: number = 0) {
    if (id !== 'all') {
      Row({ space: 8 }) {
        SymbolGlyph(this.collapsedSections.includes(id) ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_down'))
          .fontSize(12).fontColor([this.theme.textSecondary])
        Text(title).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary)
        Text(String(count)).fontSize(14).fontColor(this.theme.textSecondary)
      }.width('100%').height(46).padding({ left: 8 + Math.min(depth, 5) * 20, right: 8 })
        .onClick(() => this.toggleSection(id))
    }
  }

  @Builder
  catalog() {
    Column() {
      if (this.connection !== 'auth-failed' && !this.catalogLoaded && this.offlineWorkspaces.length) {
        List() {
          ListItem() { this.catalogHeader() }
          ListItem() { this.listRow('本机副本', '打开工作区可查看已保存的最近聊天。') }
          ForEach(this.offlineWorkspaces.filter((row) => `${row.name} ${row.repo} ${row.branch}`.toLowerCase().includes(this.query.trim().toLowerCase())), (row: WorkspaceRow) => {
            ListItem() { this.listRow(row.name, [row.repo, row.branch].filter((part) => !!part).join(' · ')) }
              .onClick(() => this.open(row))
          }, (row: WorkspaceRow) => row.key ?? `${row.executionHost}:${row.id}`)
        }.width('100%').layoutWeight(1).padding({ left: 16, right: 16 })
      } else if (this.connection === 'auth-failed' || (this.workspaceSections.length === 0 && this.visibleBots().length === 0)) {
        Column() {
          this.catalogHeader()
          this.catalogStatus()
        }.width('100%').layoutWeight(1)
      } else {
        List({ scroller: this.workspaceScroller }) {
          ListItem() { this.catalogHeader() }
          if (this.catalogError && this.connected()) {
            ListItem() {
              Row({ space: 8 }) {
                Text(this.catalogError).fontSize(13).fontColor(this.theme.textSecondary).layoutWeight(1)
                this.chip('重试', () => this.loadCatalog())
              }.width('100%').padding({ bottom: 8 })
            }
          }
          if (this.visibleBots().length > 0) {
            ListItem() { this.sectionHeading('bots', 'Bots', this.visibleBots().length) }
            if (!this.collapsedSections.includes('bots')) {
              ForEach(this.visibleBots(), (bot: HomeFeedRow) => {
                ListItem() {
                  Row({ space: 12 }) {
                    if (bot.avatar) {
                      Image($rawfile(`orca-mobile/mascots/${bot.avatar}.webp`)).width(34).height(34)
                        .borderRadius(8).backgroundColor(bot.avatarColor).objectFit(ImageFit.Contain)
                    } else {
                      Image($r('app.media.ic_tab_bots')).width(34).height(34).objectFit(ImageFit.Contain)
                        .colorFilter(orcaIconTint(this.theme.textMuted))
                    }
                    Column({ space: 4 }) {
                      Text(bot.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).maxLines(1)
                      if (bot.preview) Text(bot.preview).fontSize(13).fontColor(this.theme.textSecondary).maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                    if (bot.age) Text(bot.age).fontSize(12).fontColor(this.theme.textMuted)
                  }.width('100%').height(65).onClick(() => this.openCatalogBot(bot))
                }
              }, (bot: HomeFeedRow) => bot.key)
            }
          }
          Repeat<WorkspaceSection>(this.workspaceSections).each((section: RepeatItem<WorkspaceSection>) => {
            ListItemGroup({ header: this.sectionHeading(section.item.id, section.item.title, section.item.count, section.item.depth) }) {
              if (section.item.id === 'all' || this.query.trim() || !this.collapsedSections.includes(section.item.id)) {
                Repeat<WorkspaceRow>(section.item.rows).each((row: RepeatItem<WorkspaceRow>) => {
                  ListItem() {
                    this.workspaceCardRow(row.item)
                  }.swipeAction({
                    start: row.item.canEdit && this.connected() ? () => this.workspaceSwipeAction(row.item, false) : undefined,
                    end: row.item.canEdit && this.connected() ? () => this.workspaceSwipeAction(row.item, true) : undefined,
                    edgeEffect: SwipeEdgeEffect.None
                  })
                }).key((row: WorkspaceRow) => row.occurrenceKey ?? row.key ?? `${row.executionHost}:${row.id}`)
              }
            }.divider({ strokeWidth: 0.5, color: this.theme.borderSubtle, startMargin: 32 })
          }).key((section: WorkspaceSection) => section.id)
        }.width('100%').layoutWeight(1).padding({ left: 16, right: 16 }).scrollBar(BarState.Off)
      }
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_settings')).width(20).height(20).objectFit(ImageFit.Contain)
            .colorFilter(orcaIconTint((this.workspaceView?.filterCount ?? 0) > 0 ? this.theme.accentBlue : this.theme.textPrimary))
        }.width(46).height(46).backgroundColor(this.theme.bgRaised).accessibilityText('筛选')
          .onClick(() => { this.optionsPage = ''; this.optionsError = ''; this.optionsOpen = true })
        Search({ value: this.query, placeholder: '搜索' }).layoutWeight(1).height(46)
          .backgroundColor(this.theme.bgRaised).fontColor(this.theme.textPrimary)
          .onChange((value: string) => { this.query = value; this.refreshSections() })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus')).fontSize(24).fontColor([this.theme.bgBase])
        }.width(46).height(46).backgroundColor(this.theme.textPrimary).accessibilityText('新建工作区')
          .enabled(this.connected()).onClick(() => this.offerWorkspace())
      }.width('100%').padding({ left: 12, right: 12, top: 7, bottom: 8 })
    }.width('100%').layoutWeight(1)
      .bindSheet($$this.optionsOpen, this.workspaceOptionsSheet(), {
        height: SheetSize.LARGE, backgroundColor: this.theme.sheetSurface, showClose: false
      })
  }

  @Builder
  catalogHeader() {
    Column({ space: 6 }) {
      Text(this.hostName).fontSize(27).fontWeight(FontWeight.Bold).fontColor(this.theme.textPrimary)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.overview?.machine) {
        Row({ space: 6 }) {
          Row().width(8).height(8).borderRadius(4)
            .backgroundColor(this.connected() ? this.theme.statusGreen : this.theme.textMuted)
          Text(this.overview?.machine).fontSize(13).fontColor(this.theme.textSecondary).maxLines(1)
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 4, right: 4, top: 4, bottom: 16 })
  }

  private cardRoots(row: WorkspaceRow): WorkspaceCardAgent[] {
    return (row.card?.agents ?? []).filter((agent) => !agent.parentKey)
  }

  private cardSummaryKey(row: WorkspaceRow): string {
    return `${row.key ?? row.id}:summary`
  }

  private cardAgentKey(row: WorkspaceRow, agent: WorkspaceCardAgent): string {
    return `${row.key ?? row.id}:agent:${agent.key}`
  }

  private toggleCardAgents(key: string): void {
    this.expandedCardAgents = this.expandedCardAgents.includes(key)
      ? this.expandedCardAgents.filter((value) => value !== key)
      : [...this.expandedCardAgents, key]
  }

  private visibleCardAgents(row: WorkspaceRow): WorkspaceCardAgent[] {
    if (!row.card?.fullAgentList && this.cardRoots(row).length > 1 &&
      !this.expandedCardAgents.includes(this.cardSummaryKey(row))) return []
    const expandedParents = new Set<string>()
    const shown: WorkspaceCardAgent[] = []
    for (const agent of row.card?.agents ?? []) {
      if (agent.parentKey && !expandedParents.has(agent.parentKey)) continue
      shown.push(agent)
      if (this.expandedCardAgents.includes(this.cardAgentKey(row, agent))) expandedParents.add(agent.key)
    }
    return shown
  }

  private cardMarkLabel(mark: string): string {
    switch (mark) {
      case 'notes': return '备注'
      case 'automation': return '自动化'
      case 'cli': return 'CLI'
      case 'issue': return 'Issue'
      case 'linear': return 'Linear'
      case 'jira': return 'Jira'
      default: return 'MR'
    }
  }

  @Builder
  workspaceSwipeAction(row: WorkspaceRow, pin: boolean) {
    Button(pin ? (row.pinned ? '取消固定' : '固定') : (row.unread ? '已读' : '未读'), { type: ButtonType.Normal })
      .width(76).height('100%').padding(0).fontSize(12).fontColor(this.theme.onAccent)
      .backgroundColor(pin ? this.theme.textMuted : this.theme.accentBlue)
      .enabled(!this.catalogWriting).onClick(() => {
        this.workspaceScroller.closeAllSwipeActions()
        this.writeWorkspaceFlag(row, pin)
      })
  }

  @Builder
  workspaceCardRow(row: WorkspaceRow) {
    Row({ space: 8 }) {
      Column({ space: 3 }) {
        Row().width(7).height(7).borderRadius(4).backgroundColor(this.workspaceStatusColor(row.status))
        if (row.unread) Text('●').fontSize(8).fontColor(this.theme.statusAmber).accessibilityText('未读')
      }.width(12).padding({ top: 6 })
      Column({ space: 4 }) {
        Row({ space: 5 }) {
          if (row.card?.remoteGlyph) {
            Image($r('app.media.ic_laptop')).width(12).height(12).objectFit(ImageFit.Contain)
              .colorFilter(orcaIconTint(this.theme.textMuted))
          }
          if (row.card?.projectInTitle) {
            SymbolGlyph($r('sys.symbol.folder')).fontSize(12).fontColor([this.theme.textMuted]).accessibilityText(row.repo)
          }
          Text(row.name).fontSize(14).fontWeight(row.unread ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.theme.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          if (row.card?.pr) Text(row.card.pr).fontSize(11).fontColor(this.workspacePrColor(row.card.prState))
          if (row.card?.folder) Text('文件夹').fontSize(10).fontColor(this.theme.textMuted)
          ForEach(row.card?.marks ?? [], (mark: string) => {
            Text(this.cardMarkLabel(mark)).fontSize(10).fontColor(this.theme.textMuted).maxLines(1)
          }, (mark: string) => mark)
          if ((row.card?.terminals ?? 0) > 0) Text(String(row.card?.terminals)).fontSize(11).fontColor(this.theme.textMuted)
        }.width('100%').height(23).onClick(() => this.open(row))
        if (row.card?.childBadge || row.card?.host || row.card?.project || row.card?.identity) {
          Row({ space: 6 }) {
            if (row.card?.childBadge) Text('子工作区').fontSize(11).fontColor(this.theme.textMuted)
            if (row.card?.host) Text(row.card.host).fontSize(11).fontColor(this.theme.textSecondary).maxLines(1)
            if (row.card?.project) Text(row.card.project).fontSize(11).fontColor(this.theme.textMuted).maxLines(1)
            if (row.card?.identity) Text(row.card.identity).layoutWeight(1).fontSize(11).fontColor(this.theme.textMuted)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.width('100%').height(19).onClick(() => this.open(row))
        }
        if (!row.card?.fullAgentList && this.cardRoots(row).length > 1) {
          Row({ space: 5 }) {
            if (this.expandedCardAgents.includes(this.cardSummaryKey(row))) {
              Text(`${this.cardRoots(row).length} 个 Agent`).fontSize(11).fontColor(this.theme.textSecondary).layoutWeight(1)
            } else {
              ForEach(this.cardRoots(row).slice(0, 3), (agent: WorkspaceCardAgent) => {
                Row({ space: 3 }) {
                  Row().width(5).height(5).borderRadius(3).backgroundColor(this.workspaceStatusColor(agent.status))
                  if (agent.provider) Text(agent.provider).fontSize(10).fontColor(this.theme.textSecondary).maxLines(1)
                }.padding({ left: 4, right: 4 }).height(18).backgroundColor(this.theme.bgPanel).borderRadius(9)
              }, (agent: WorkspaceCardAgent) => agent.key)
              if (this.cardRoots(row).length > 3) Text(`+${this.cardRoots(row).length - 3}`).fontSize(10).fontColor(this.theme.textMuted)
              Blank()
            }
            if (row.card?.agents.some((agent) => agent.unread)) Text('●').fontSize(8).fontColor(this.theme.statusAmber).accessibilityText('未读')
            SymbolGlyph(this.expandedCardAgents.includes(this.cardSummaryKey(row)) ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
              .fontSize(11).fontColor([this.theme.textMuted])
          }.width('100%').height(26).padding({ left: 6, right: 6 }).borderRadius(6)
            .backgroundColor(this.theme.bgRaised).accessibilityText('展开或折叠 Agent 活动')
            .onClick(() => this.toggleCardAgents(this.cardSummaryKey(row)))
        }
        ForEach(this.visibleCardAgents(row), (agent: WorkspaceCardAgent) => {
          Row({ space: 5 }) {
            Row().width(6).height(6).borderRadius(3).backgroundColor(this.workspaceStatusColor(agent.status))
            if (agent.provider) Text(agent.provider).fontSize(11).fontColor(this.theme.textMuted).maxLines(1)
            Text(agent.label).layoutWeight(1).fontSize(12).fontColor(this.theme.textSecondary)
              .fontWeight(row.unread ? FontWeight.Medium : FontWeight.Normal).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).onClick(() => {
                if (agent.paneKey) this.open(row, agent.paneKey)
                else this.toggleCardAgents(this.cardAgentKey(row, agent))
              })
            if (agent.unread) Text('●').fontSize(8).fontColor(this.theme.statusAmber).accessibilityText('未读')
            if (agent.childCount > 0) {
              if (!this.expandedCardAgents.includes(this.cardAgentKey(row, agent))) {
                if (agent.hiddenStatus) Row().width(6).height(6).borderRadius(3)
                  .backgroundColor(this.workspaceStatusColor(agent.hiddenStatus))
                if (agent.hiddenUnread) Text('●').fontSize(8).fontColor(this.theme.statusAmber).accessibilityText('子 Agent 未读')
              }
              Text(`${this.expandedCardAgents.includes(this.cardAgentKey(row, agent)) ? '⌄' : '›'} ${agent.childCount}`)
                .fontSize(11).fontColor(this.theme.textSecondary).padding(4)
                .accessibilityText('展开或折叠子 Agent').onClick(() => this.toggleCardAgents(this.cardAgentKey(row, agent)))
            }
            if (agent.age) Text(agent.age).fontSize(10).fontColor(this.theme.textMuted)
          }.width('100%').height(24).padding({ left: Math.min(agent.depth, 5) * 14 })
        }, (agent: WorkspaceCardAgent) => `${agent.key}:${agent.label}:${agent.status}:${agent.age}:${agent.unread}:${agent.childCount}:${agent.hiddenStatus}:${agent.hiddenUnread}`)
        if ((row.childCount ?? 0) > 0 && row.lineageKey) {
          Row({ space: 5 }) {
            SymbolGlyph(row.collapsed ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_down'))
              .fontSize(11).fontColor([this.theme.textMuted])
            Text(`${row.childCount} 个子工作区`).fontSize(11).fontColor(this.theme.textSecondary)
          }.height(26).padding({ left: 4, right: 6 }).onClick(() => this.toggleSection(row.lineageKey ?? ''))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%').padding({ top: 8, bottom: 8, left: 8 + Math.min(row.depth ?? 0, 5) * 18, right: 6 })
      .alignItems(VerticalAlign.Top).gesture(LongPressGesture({ duration: 400 }).onAction(() => this.showWorkspaceActions(row)))
  }

  private workspacePrColor(state: string): string {
    if (state === 'merged') return this.theme.accentBlue
    if (state === 'closed') return this.theme.statusRed
    if (state === 'open') return this.theme.statusGreen
    return this.theme.textMuted
  }

  private workspaceStatusColor(status: string): string {
    if (status === 'failed') return this.theme.statusRed
    if (['working', 'monitoring', 'waiting', 'blocked', 'permission', 'unconfirmed', 'unverifiable'].includes(status)) {
      return this.theme.statusAmber
    }
    if (status === 'active' || status === 'done') return this.theme.statusGreen
    return this.theme.textMuted
  }

  @Builder
  private sidebarRow(label: string, icon: Resource, active: boolean, action: () => void) {
    Row({ space: 12 }) {
      SymbolGlyph(icon).fontSize(17).fontColor([this.theme.textSecondary])
      Text(label).fontSize(15).fontWeight(active ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.theme.textPrimary).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width('100%').constraintSize({ minHeight: 46 }).padding({ left: 12, right: 12, top: 4, bottom: 4 })
      .backgroundColor(active ? this.theme.translucentFill : Color.Transparent).borderRadius(10)
      .accessibilitySelected(active).onClick(action)
  }

  @Builder
  private sessionSidebar() {
    Row() {
      Column().width(80).height('100%').backgroundColor('#45000000').accessibilityText('返回会话')
        .onClick(() => this.sessionSidebarOpen = false)
      Column() {
        Scroll() {
          Column({ space: 3 }) {
            Text(this.selected?.name ?? '').fontSize(24).fontWeight(FontWeight.Bold).fontColor(this.theme.textPrimary)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).padding({ left: 12, bottom: 10 })
            this.sidebarRow(this.selected?.botHome ? '活动' : '源代码管理',
              this.selected?.botHome ? $r('sys.symbol.list_bullet') : $r('sys.symbol.code_square'), false, () => {
                this.leaveEditor(() => {
                  if (this.selected?.botHome) this.openBotActivity()
                  else void this.loadGit()
                })
              })
            this.sidebarRow('文件', $r('sys.symbol.folder'), false, () => this.leaveEditor(() => this.openFiles()))
            if (this.tabs.length) {
              Text('标签').fontSize(13).fontColor(this.theme.textSecondary).padding({ left: 12, top: 12, bottom: 3 })
              ForEach(this.tabs, (tab: SessionTab) => {
                Column() {
                  this.sidebarRow(tab.title, tab.type === 'agent-session' ? $r('sys.symbol.message') :
                    tab.type === 'terminal' ? $r('sys.symbol.code_square') : tab.type === 'browser' ? $r('sys.symbol.link') :
                      $r('sys.symbol.doc_text'), tab.id === this.tab?.id, () => this.leaveEditor(() => {
                    this.sessionSidebarOpen = false
                    this.terminalMenuSerial += 1
                    this.pendingPane = ''
                    const latest = this.tabs.find((item) => item.id === tab.id)
                    if (latest && latest.id !== this.tab?.id) this.openTab(latest)
                  }))
                }.width('100%').gesture(LongPressGesture().onAction(() => this.leaveEditor(() => this.tabActions(tab))))
              }, (tab: SessionTab) => `${tab.id}:${tab.title}:${tab.id === this.tab?.id}`)
            }
          }.width('100%').padding({ left: 8, right: 8, top: this.titleBarHeight > 0 ? this.titleBarHeight : 16, bottom: 12 }).alignItems(HorizontalAlign.Start)
        }.width('100%').layoutWeight(1).align(Alignment.TopStart).scrollBar(BarState.Off)
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.plus')).fontSize(18).fontColor([this.theme.bgBase])
            Text('新建标签').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.theme.bgBase)
          }.padding({ left: 16, right: 20 })
        }.height(48).margin({ right: 16, bottom: 12 }).backgroundColor(this.theme.textPrimary)
          .enabled(this.connected() && !this.loading).onClick(() => this.leaveEditor(() => {
            this.sessionSidebarOpen = false
            this.openNewTab()
          }))
      }.layoutWeight(1).height('100%').alignItems(HorizontalAlign.End)
        .backgroundColor(this.theme.dark ? this.theme.bgPanel : this.theme.bgRaised)
        .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 28 }).onActionEnd((event: GestureEvent) => {
          if (event.offsetX > 30) this.sessionSidebarOpen = false
        }))
    }.width('100%').height('100%')
  }

  private sessionTitleColor(): string {
    return this.terminal ? this.theme.terminalFg : this.theme.textPrimary
  }

  @Builder
  session() {
    Stack({ alignContent: Alignment.TopStart }) {
    Column() {
      Row({ space: 4 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_chevron_left')).width(20).height(20).colorFilter(orcaIconTint(this.sessionTitleColor()))
        }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('返回工作区')
          .onClick(() => this.goBack())
        if (this.titleRightInset <= 0) Blank().width(44)
        Column({ space: 2 }) {
          Text(this.tab?.title || this.selected?.name || '').fontSize(16).fontWeight(FontWeight.Medium)
            .fontColor(this.sessionTitleColor()).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.tab) Text(this.selected?.name ?? '').fontSize(12).fontColor(this.terminal ? ORCA_DARK_THEME.textSecondary : this.theme.textSecondary)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Center).onClick(() => {
          const tab = this.tab
          if (tab) this.leaveEditor(() => this.tabActions(tab))
        })
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_more')).width(18).height(18).colorFilter(orcaIconTint(this.sessionTitleColor()))
        }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('更多操作')
          .onClick(() => this.showSessionMore())
          .bindMenu(this.sessionMenuOpen, this.sessionMenu(), { placement: Placement.BottomRight,
            onDisappear: () => this.sessionMenuOpen = false })
        Button({ type: ButtonType.Circle }) {
          Text(this.tabs.length > 99 ? '99+' : String(this.tabs.length)).fontSize(11).fontWeight(FontWeight.Bold)
            .fontColor(this.sessionTitleColor()).textAlign(TextAlign.Center).constraintSize({ minWidth: 19 })
            .height(19).padding({ left: 3, right: 3 }).border({ width: 1.8, color: this.sessionTitleColor(), radius: 6 })
        }.id('orca-session-tabs').width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('会话标签')
          .onClick(() => this.sessionSidebarOpen = true)
          .bindSheet($$this.newTabOpen, this.newTabSheet(), {
            height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM, backgroundColor: this.theme.sheetSurface, showClose: false,
            onWillDismiss: (action: DismissSheetAction) => {
              if (this.profilePicker && action.reason === DismissReason.PRESS_BACK) this.profilePicker = false
              else action.dismiss()
            }
          })
      }.height(Math.max(52, this.titleBarHeight)).padding({ left: 8, right: 8 + this.titleRightInset }).width('100%')
        .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 28 }).onActionEnd((event: GestureEvent) => {
          if (this.titleBarHeight === 0 && event.offsetX < -30) this.sessionSidebarOpen = true
        }))
      if (this.tab && this.tabsError) {
        Text(this.tabsError).fontSize(13).fontColor(this.terminal ? ORCA_DARK_THEME.textSecondary : this.theme.textSecondary).padding({ left: 12, right: 12 })
        Button('重试加载会话', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.sessionTitleColor(), this.terminal ? this.theme.terminalKeyBg : this.theme.bgRaised, 34, 13))
          .enabled(this.connected() && !this.tabsLoading).onClick(() => this.retryTabs())
      }
      if (!(this.chat || this.terminalTranscript || this.terminal)) Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
      if (this.tab?.type === 'terminal' && this.terminal) {
        Flex({ direction: terminalPaneDirection({ width: this.paneWidth, height: this.paneHeight }, this.terminalLayout) === 'row' ? FlexDirection.Row : FlexDirection.Column }) {
          Column() { this.terminalView(false) }.layoutWeight(1)
          if (this.secondTerminal) {
            Column() { this.terminalView(true) }.layoutWeight(1)
          }
        }.width('100%').layoutWeight(1)
      } else if (this.tab?.type === 'agent-session' || this.terminalTranscript) {
        OrcaChat({ snapshot: this.chatSnapshot, chat: this.chat, terminalChat: this.terminalTranscript,
          sessionKey: this.terminalTranscript ? this.tab?.id ?? '' : this.tab?.sessionId ?? '', paneEpoch: this.paneEpoch,
          backRequest: this.chatBackRequest, onBack: () => this.goBack(true), color: this.color,
          initialDraft: this.tab?.sessionId === this.botDraftSession ? this.botDraft : '',
          onPrefill: (session: string, draft: string) => {
            if (session === this.botDraftSession && draft === this.botDraft) this.botDraft = ''
          },
          muted: this.muted, surface: this.surface, theme: this.theme, fontSize: this.chatFontSize, fontFace: this.chatFontFace,
          lineHeight: this.chatLineHeight, foreground: this.foreground, onLink: this.onLink,
          onTerminal: () => { if (this.tab && this.terminalTranscript) void this.toggleTerminalChat(this.tab.id, this.routeEpoch) },
          onFile: (target: ChatFileTarget) => { if (this.screen === 'session') void this.readFile(target.path, false, target) },
          onMail: (target: ChatMailDestination) => {
            const from = this.selected
            if (!from || this.screen !== 'session') return
            const row: WorkspaceRow = from.id === target.worktreeId ? from : this.workspaces.find((entry) =>
              entry.id === target.worktreeId && entry.executionHost === from.executionHost) ?? {
              id: target.worktreeId, name: target.worktreeId, branch: '', status: '', repo: '', executionHost: from.executionHost
            }
            void this.open(row, target.paneKey)
          },
          onFork: (sessionId: string) => { if (this.selected) this.open(this.selected, sessionId) },
          onSwitchAccount: () => this.openAccounts(true),
          onFontSizeChange: (size: number) => { this.onChatFontSize(size) },
          report: (value: string) => { this.notice = value } })
      } else if (this.tab?.type === 'file' || this.tab?.type === 'markdown') {
        this.preview()
      } else if (this.tab?.type === 'browser') {
        OrcaBrowser({ desktop: this.desktop, workspace: this.selected, tab: this.tab, foreground: this.foreground,
          focusAddress: this.browserFocusPage === this.tab?.browserPageId, onAddressFocus: () => { this.browserFocusPage = '' },
          color: this.color, muted: this.muted, surface: this.surface, onExternal: this.onLink })
      } else {
        Column({ space: 12 }) {
          if (this.tabsLoading) {
            LoadingProgress().width(28).height(28).accessibilityText('正在加载会话')
          } else if (!this.connected()) {
            Text('等待电脑连接…').fontColor(this.theme.textMuted).fontSize(14)
          } else if (this.tabsError) {
            Text(this.tabsError).fontSize(13).fontColor(this.theme.textSecondary).padding({ left: 12, right: 12 })
            Button('重试加载会话', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised))
              .enabled(this.connected()).onClick(() => this.retryTabs())
          } else {
            Text(this.tab ? '正在等待终端启动…' : '此工作区暂无会话。').fontColor(this.theme.textMuted).fontSize(14)
          }
        }
          .justifyContent(FlexAlign.Center).layoutWeight(1)
      }
    }.width('100%').height('100%').backgroundColor(this.terminal ? this.theme.terminalBg :
      this.chat || this.terminalTranscript ? this.theme.chatCanvas : this.theme.bgBase)
      .hitTestBehavior(this.sessionSidebarOpen ? HitTestMode.None : HitTestMode.Default)
      .accessibilityLevel(this.sessionSidebarOpen ? 'no-hide-descendants' : 'auto')
    if (this.sessionSidebarOpen) this.sessionSidebar()
    }.width('100%').layoutWeight(1)
  }

  @Builder
  terminalView(second: boolean) {
    // Builder 的普通参数按值传递，直接读取状态才能在终端收到新帧时触发画布重绘。
    OrcaTerminal({ terminal: second ? this.secondTerminal : this.terminal,
      revision: second ? this.secondRevision : this.terminalRevision, keys: this.terminalKeys,
      echoMode: this.echoMode, echoStyle: this.echoStyle,
      smartKeys: this.smartRail ? (second ? this.companion() : this.tab)?.smartKeys ?? [] : [], fontSize: this.terminalFontSize,
      fontFace: this.terminalFontFace, fontWeightValue: this.terminalFontWeight, foreground: this.foreground,
      lineHeight: this.terminalLineHeight, report: (value: string) => { this.notice = value } })
  }

  @Builder
  newTabRow(icon: Resource, title: string, detail: string, navigates: boolean, action: () => void) {
    Row({ space: 12 }) {
      SymbolGlyph(icon).fontSize(16).fontColor([this.theme.textSecondary])
      Text(title).fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
      if (detail) Text(detail).fontSize(13).fontColor(this.theme.textMuted).maxLines(1)
      if (navigates) Image($r('app.media.ic_chevron_right')).width(14).height(14).colorFilter(orcaIconTint(this.theme.textMuted))
    }.width('100%').constraintSize({ minHeight: 46 }).padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .accessibilityRole(AccessibilityRoleType.BUTTON).onClick(action)
  }

  @Builder
  agentTile(agent: NewTabAgent) {
    Column({ space: 8 }) {
      if (agent.id === 'codex') {
        Image($r('app.media.ic_agent_codex')).width(22).height(22).objectFit(ImageFit.Contain)
          .colorFilter(orcaIconTint(this.theme.textPrimary))
      }
      else if (agent.id === 'claude') Image($r('app.media.ic_agent_claude')).width(22).height(22)
      else SymbolGlyph($r('sys.symbol.code_square')).fontSize(22).fontColor([this.theme.textPrimary])
      Text(agent.title).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (agent.cliOnly && this.newTabMode === 'chat') {
        Text('仅 CLI').fontSize(11).fontColor(this.theme.textMuted).margin({ top: -4 })
      }
    }.padding({ left: 8, right: 8 }).height(78).layoutWeight(1).justifyContent(FlexAlign.Center)
      .borderRadius(16).backgroundColor(this.theme.sheetGroup)
      .accessibilityRole(AccessibilityRoleType.BUTTON).onClick(() => this.chooseAgent(agent))
  }

  @Builder
  newTabModeButton(mode: string, label: string) {
    Text(label).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
      .textAlign(TextAlign.Center).height(34).layoutWeight(1).borderRadius(9)
      .backgroundColor(mode === this.newTabMode ? this.theme.translucentFill : Color.Transparent)
      .accessibilityRole(AccessibilityRoleType.BUTTON).accessibilitySelected(mode === this.newTabMode)
      .onClick(() => this.selectNewTabMode(mode))
  }

  @Builder
  newTabSheet() {
    Column({ space: 8 }) {
      Row() {
        if (this.profilePicker) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_chevron_left')).width(16).height(16).colorFilter(orcaIconTint(this.theme.textPrimary))
          }.width(38).height(38).backgroundColor(this.theme.sheetGroup).accessibilityText('返回')
            .onClick(() => { this.profilePicker = false })
        } else Blank().width(38)
        Column({ space: 2 }) {
          Text(this.profilePicker ? '浏览器配置' : '新建标签').fontSize(17).fontWeight(FontWeight.Medium)
            .fontColor(this.theme.textPrimary).maxLines(1)
          Text(this.selected?.name ?? '').fontSize(12).fontColor(this.theme.textMuted).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(14).fontColor([this.theme.textPrimary])
        }.width(38).height(38).backgroundColor(this.theme.sheetGroup).accessibilityText('关闭')
          .onClick(() => { this.newTabOpen = false })
      }.width('100%').padding({ bottom: 8 })
      Scroll() {
        Column({ space: 8 }) {
          if (this.profilePicker) {
            Column() {
              ForEach(this.newTabOptions?.profiles ?? [], (profile: BrowserProfile) => {
                this.newTabRow($r('sys.symbol.person'), profile.label,
                  profile.id === this.newTabProfile ? '已选' : '', false, () => {
                    this.newTabProfile = profile.id
                    this.profilePicker = false
                  })
              }, (profile: BrowserProfile) => profile.id)
            }.width('100%').borderRadius(16).clip(true).backgroundColor(this.theme.sheetGroup)
          } else if (!this.connected()) {
            Text('等待电脑连接…').fontColor(this.theme.textMuted).fontSize(14).padding(12)
          } else if (this.newTabBusy) {
            Row({ space: 8 }) {
              LoadingProgress().width(20).height(20).color(this.theme.textMuted)
              Text('正在读取桌面选项…').fontColor(this.theme.textSecondary).fontSize(14)
            }.padding(12).width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16)
          } else {
            if (this.newTabOptions?.botId) {
              Column() {
                this.newTabRow($r('sys.symbol.plus'), '新建主聊天', '重新开始', false, () => this.confirmNewBotHome())
              }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16)
              Text(`与 ${this.newTabOptions?.botName ?? ''} 的侧聊天`).fontSize(13)
                .fontColor(this.theme.textMuted).width('100%').padding({ left: 12, top: 8 })
              Column() {
                ForEach(this.newTabOptions?.agents ?? [], (agent: NewTabAgent) => {
                  this.newTabRow($r('sys.symbol.code_square'), agent.title, '', false, () => this.chooseAgent(agent))
                }, (agent: NewTabAgent) => agent.id)
              }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16)
              Text('更多').fontSize(13).fontColor(this.theme.textMuted).width('100%').padding({ left: 12, top: 8 })
            } else {
              Text('Agent').fontSize(13).fontColor(this.theme.textMuted).width('100%').padding({ left: 12 })
              if (this.newTabError || this.newTabOptions?.agentError) {
                this.newTabRow($r('sys.symbol.arrow_clockwise'), this.newTabError || this.newTabOptions?.agentError || '',
                  '重试', false, () => this.readNewTab())
              } else if (!this.newTabOptions?.agents.length) {
                Text('桌面没有报告可启动的 Agent。').fontColor(this.theme.textMuted).fontSize(14)
                  .width('100%').padding(12).backgroundColor(this.theme.sheetGroup).borderRadius(16)
              } else {
                if (this.newTabOptions?.showMode) {
                  Row({ space: 3 }) {
                    this.newTabModeButton('chat', '聊天')
                    this.newTabModeButton('terminal', 'CLI')
                  }.width('100%').padding(3).backgroundColor(this.theme.sheetGroup).borderRadius(12)
                }
                ForEach(this.agentRows(this.newTabOptions?.agents ?? []), (agents: NewTabAgent[]) => {
                  Row({ space: 8 }) {
                    ForEach(agents, (agent: NewTabAgent) => { this.agentTile(agent) }, (agent: NewTabAgent) => agent.id)
                    if (agents.length < 3) Blank().layoutWeight(1)
                    if (agents.length < 2) Blank().layoutWeight(1)
                  }.width('100%')
                }, (agents: NewTabAgent[]) => agents[0].id)
              }
            }
            Column() {
              if (this.newTabOptions?.shells.length) {
                ForEach(this.newTabOptions?.shells ?? [], (shell: DesktopItem) => {
                  this.newTabRow($r('sys.symbol.code_square'), shell.title, '', false, () => this.createNewTab('terminal', shell.id))
                }, (shell: DesktopItem) => shell.id)
              } else {
                this.newTabRow($r('sys.symbol.code_square'), '终端', '', false, () => this.createNewTab('terminal'))
              }
              if (this.newTabOptions?.browser) {
                Divider().strokeWidth(0.5).color(this.theme.inputBorder).margin({ left: 42 })
                this.newTabRow($r('sys.symbol.link'), '浏览器', '', true, () => this.createNewTab('browser'))
                if (this.newTabOptions.profiles.length > 1) {
                  Divider().strokeWidth(0.5).color(this.theme.inputBorder).margin({ left: 42 })
                  this.newTabRow($r('sys.symbol.person'), '浏览器配置',
                    this.newTabOptions?.profiles.find((profile) => profile.id === this.newTabProfile)?.label ?? '',
                    true, () => { this.profilePicker = true })
                }
              }
              if (this.newTabOptions?.markdown) {
                Divider().strokeWidth(0.5).color(this.theme.inputBorder).margin({ left: 42 })
                this.newTabRow($r('sys.symbol.doc_text'), 'Markdown 笔记', '', false, () => this.createNewTab('note'))
              }
            }.width('100%').clip(true).borderRadius(16).backgroundColor(this.theme.sheetGroup)
              .margin({ top: this.newTabOptions?.botId ? 0 : 8 })
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.width('100%').constraintSize({ maxHeight: 420 }).scrollBar(BarState.Off)
    }.width('100%').padding({ top: 10, left: 16, right: 16, bottom: 16 })
  }

  private agentRows(agents: NewTabAgent[]): NewTabAgent[][] {
    const rows: NewTabAgent[][] = []
    for (let index = 0; index < agents.length; index += 3) rows.push(agents.slice(index, index + 3))
    return rows
  }

  @Builder
  fileName(file: FileRowDisplay, folder: string = '', entryCount: number = 0) {
    Row({ space: 8 }) {
      SymbolGlyph(this.fileIcon(file.icon)).fontSize(18).width(24).fontColor([this.theme.textSecondary])
      Column({ space: 2 }) {
        Text(file.name).fontSize(15).fontColor(this.fileDecorationColor(file.path))
          .fontStyle(this.fileDecorations.get(file.path)?.ignored ? FontStyle.Italic : FontStyle.Normal)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (folder) Text(folder).fontSize(13).fontColor(this.theme.textSecondary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (entryCount > 0) Text(entryCount.toLocaleString()).fontSize(12).fontColor(this.theme.textMuted)
      if (this.fileDecorations.get(file.path)?.letter) {
        Text(this.fileDecorations.get(file.path)?.letter).fontSize(12).fontFamily('monospace').fontWeight(FontWeight.Bold)
          .fontColor(this.fileDecorationColor(file.path))
      } else if (this.fileDecorations.get(file.path)?.ignored) {
        Text('⊘').fontSize(13).fontColor(this.theme.textMuted).accessibilityText('被 .gitignore 忽略')
      }
    }.layoutWeight(1)
  }

  private fileIcon(kind: string): Resource {
    switch (kind) {
      case 'folder': return $r('sys.symbol.folder')
      case 'link': return $r('sys.symbol.link')
      case 'image': return $r('sys.symbol.picture')
      case 'markdown': return $r('sys.symbol.doc_text')
      default: return $r('sys.symbol.doc')
    }
  }

  private tapFile(file: FileRowDisplay, search: boolean): void {
    if (file.isDirectory) {
      vibrate('selection')
      if (search) this.revealFolder(file.path)
      else this.toggleFolder(file.path)
    } else if (file.previewable) this.readFile(file.path, false)
  }

  private fileAccessibility(file: FileRowDisplay): string {
    if (file.isDirectory) return `打开文件夹 ${file.name}`
    return file.previewable ? `预览文件 ${file.name}` : `${file.name} 无法在手机上预览`
  }

  private fileDecorationColor(path: string): string {
    const item = this.fileDecorations.get(path)
    if (item?.ignored) return this.theme.textMuted
    switch (item?.status) {
      case 'added':
      case 'copied': return this.theme.statusGreen
      case 'deleted': return this.theme.statusRed
      case 'renamed': return this.theme.accentBlue
      case 'untracked': return this.theme.statusAmber
      case 'modified': return this.theme.gitDecorationModified
      default: return this.color
    }
  }

  @Builder
  fileTreeRow(file: FileTreeRow) {
    if (file.kind === 'loading') {
      LoadingProgress().width(20).height(20).color(this.muted).margin({ left: 12 + Math.min(file.depth, 8) * 16, top: 8, bottom: 8 })
    } else if (file.kind === 'error' || file.kind === 'more') {
      Row({ space: 8 }) {
        if (file.error) Text(file.error).fontColor(this.muted).fontSize(13).layoutWeight(1)
        this.chip(file.kind === 'more' ? `继续加载（${file.loaded}/${file.total}）` : '重试', () => {
          this.loadDirectory(file.path, this.folders.get(file.path)?.hasMore === true)
        })
      }.width('100%').padding({ left: 12 + Math.min(file.depth, 8) * 16, right: 12, top: 4, bottom: 4 })
    } else {
      Row({ space: 8 }) {
        if (file.isDirectory) {
          SymbolGlyph(this.openFolders.includes(file.path) ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
            .fontSize(16).width(16).fontColor([this.theme.textSecondary])
        } else Blank().width(16)
        this.fileName(file, '', file.entryCount)
      }.height(48).width('100%').padding({ left: 12 + Math.min(file.depth, 8) * 16, right: 16 })
        .opacity(file.isDirectory || file.previewable ? 1 : 0.4).accessibilityText(this.fileAccessibility(file))
        .stateStyles({ pressed: { .backgroundColor(file.isDirectory || file.previewable ? this.theme.translucentFill : Color.Transparent) } })
        .gesture(LongPressGesture({ duration: 400 }).onAction(() => this.fileActions(file)))
        .onClick(() => this.tapFile(file, false))
    }
  }

  private toggleGitDir(path: string, branch: boolean): void {
    const list = branch ? this.gitBranchCollapsedDirs : this.gitCollapsedDirs
    const next = list.includes(path) ? list.filter((item: string) => item !== path) : [...list, path]
    if (branch) this.gitBranchCollapsedDirs = next
    else this.gitCollapsedDirs = next
  }

  private gitUpstreamText(): string {
    const upstream = this.gitSnapshot?.upstreamStatus
    if (!upstream) return ''
    if (upstream.hasUpstream === false) return '未关联远端分支'
    const parts: string[] = []
    if (upstream.upstreamName) parts.push(upstream.upstreamName)
    if ((upstream.ahead ?? 0) > 0) parts.push(`↑${upstream.ahead}`)
    if ((upstream.behind ?? 0) > 0) parts.push(`↓${upstream.behind}`)
    if (this.gitSnapshot?.shouldForcePush) parts.push('需 Force Push')
    return parts.join(' · ')
  }

  private confirmGitPush(force: boolean): void {
    const upstream = this.gitSnapshot?.upstreamStatus?.upstreamName || '远端分支'
    showOrcaAlertDialog(this.getUIContext(), {
      title: force ? 'Force Push (with lease)' : '推送',
      message: force
        ? `使用 --force-with-lease 强制推送当前分支到「${upstream}」？仅当远端未被他人更新时才会覆盖。`
        : `将当前分支推送到「${upstream}」？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: force ? '强制推送' : '推送', action: () => { void this.gitWrite(undefined, force ? 'force-push' : 'push') } }
    })
  }

  private openGitMoreMenu(): void {
    if (!this.gitSnapshot || this.gitSnapshot.readError || this.loading || this.gitUncertain) return
    const sheets: SheetInfo[] = [
      { title: '获取 (Fetch)', action: () => { void this.gitWrite(undefined, 'fetch') } },
      { title: '拉取 (Pull)', action: () => { void this.gitWrite(undefined, 'pull') } },
      { title: '快进更新 (Fast-forward)', action: () => { void this.gitWrite(undefined, 'fast-forward') } }
    ]
    if (this.gitSnapshot.upstreamStatus?.hasUpstream === false && this.gitSnapshot.branch) {
      sheets.push({ title: '发布分支 (Publish)', action: () => { void this.gitWrite(undefined, 'publish') } })
    }
    sheets.push({ title: 'Force Push (with lease)', action: () => this.confirmGitPush(true) })
    showOrcaActionSheet(this.getUIContext(), {
      title: 'Git 远端操作',
      message: this.gitUpstreamText(),
      sheets
    }, this.theme)
  }

  @Builder
  files() {
    Column() {
      Row() {
        Column() { this.listRow('文件', this.legacyFilesTruncated ? '仅显示前 5000 个文件' : '') }.layoutWeight(1)
        if (!this.legacyFileList && this.canUploadFiles) {
          this.chip('上传', () => { void this.startFileUpload('') })
        }
      }.width('100%').padding({ right: 12 })
      if (this.fileUploads.length > 0) {
        Column({ space: 6 }) {
          ForEach(this.fileUploads, (item: FileUploadRow) => {
            Column({ space: 4 }) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.doc')).fontSize(16).fontColor([this.theme.textSecondary])
                Column({ space: 2 }) {
                  Text(item.parent ? `${item.parent}/${item.name}` : item.name)
                    .fontSize(13).fontColor(this.color).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.uploadStatusLabel(item))
                    .fontSize(12)
                    .fontColor(item.status === 'failed' ? this.theme.statusRed : item.status === 'clash' || item.status === 'unconfirmed' ? this.theme.statusAmber : this.muted)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                if (item.status !== 'uploading') {
                  Text('×').fontSize(16).fontColor(this.muted).padding({ left: 6, right: 6 })
                    .onClick(() => {
                      if (item.status === 'clash') void this.desktop?.releasePickedFile(item.id)
                      this.removeUploadRow(item.id)
                    })
                }
              }.width('100%')
              if (item.status === 'uploading') {
                Progress({ value: item.sentBytes, total: Math.max(1, item.byteLength), type: ProgressType.Linear })
                  .width('100%').height(3).color(this.theme.accentBlue)
              }
            }
              .width('100%').padding({ left: 12, right: 10, top: 8, bottom: 8 })
              .borderRadius(8).backgroundColor(this.surface)
              .onClick(() => {
                if (item.status === 'clash' && this.selected) {
                  this.promptUploadClash(this.selected, item.id, item.copyName)
                }
              })
          }, (item: FileUploadRow) => `${item.id}:${item.status}:${item.sentBytes}:${item.copyName}`)
        }.width('100%').padding({ left: 12, right: 12, bottom: 8 })
      }
      List() {
        if (this.fileQuery.trim()) {
          ForEach(this.fileMatches, (file: FileSearchResult) => {
            ListItem() {
              Row() { this.fileName(file, file.folder) }.width('100%').height(60)
                .padding({ left: 16, right: 16 }).opacity(file.isDirectory || file.previewable ? 1 : 0.4)
                .accessibilityText(this.fileAccessibility(file))
                .stateStyles({ pressed: { .backgroundColor(file.isDirectory || file.previewable ? this.theme.translucentFill : Color.Transparent) } })
            }
              .gesture(LongPressGesture({ duration: 400 }).onAction(() => this.fileActions(file)))
              .onClick(() => this.tapFile(file, true))
          }, (file: FileSearchResult) => (file.isDirectory ? 'dir:' : 'file:') + file.path)
          if (this.fileSearchLoading) {
            ListItem() { LoadingProgress().width(24).height(24).color(this.muted).margin(12) }
          } else if (this.fileSearchError) {
            ListItem() {
              Row() {
                Text(this.fileSearchError).layoutWeight(1).fontColor(this.muted)
                this.chip('重试', () => this.searchFiles(this.fileQuery))
              }.padding(12).width('100%')
            }
          } else if (!this.fileMatches.length) {
            ListItem() { Text('未找到匹配的文件。').fontColor(this.muted).padding(12) }
          }
        } else {
          ForEach(this.fileTree, (file: FileTreeRow) => {
            ListItem() { this.fileTreeRow(file) }
          }, (file: FileTreeRow) => `${file.id}:${file.path}:${file.name}:${file.icon}:${file.entryCount}:${file.loaded}:${file.total}:${file.error}`)
          if (this.rootLoading) {
            ListItem() { LoadingProgress().width(24).height(24).color(this.muted).margin(12) }
          } else if (this.rootError) {
            ListItem() {
              Row() {
                Text(this.rootError).layoutWeight(1).fontColor(this.muted)
                this.chip('重试', () => this.loadDirectory('', this.folders.get('')?.hasMore === true))
              }.width('100%').padding(12)
            }
          } else if (!this.fileTree.length) {
            ListItem() { Text('工作区内没有文件。').fontColor(this.muted).padding(12) }
          }
        }
      }.width('100%').layoutWeight(1).divider({ strokeWidth: 1, color: this.surface, startMargin: 14 })
      Search({ value: this.fileQuery, placeholder: '搜索文件' }).width('100%').height(44)
        .enabled(!this.rootLoading || this.fileTree.length > 0).fontColor(this.color).backgroundColor(this.surface)
        .onChange((value: string) => this.searchFiles(value))
    }.width('100%').layoutWeight(1)
  }

  @Builder
  preview() {
    Column() {
      Row() {
        Column() { this.listRow(this.path, this.file?.truncated === true ? '仅显示文件的前一部分。' : '') }.layoutWeight(1)
        if (this.editingFile) {
          this.chip('取消', () => this.goBack())
          Button('保存', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.primaryButtonFg, this.theme.primaryButtonBg))
            .enabled(!this.loading).onClick(() => this.saveFile())
        } else if ((this.mediaType || this.file?.mimeType) && !this.mediaBusy &&
          (!this.fileTarget || (!this.fileTarget.artifact && this.fileTarget.worktreeId === this.selected?.id))) {
          this.chip('分享', () => this.mediaAction('share'))
        } else if (this.file?.version) {
          this.chip('编辑', () => { this.fileDraft = this.file?.content ?? ''; this.editingFile = true })
        }
      }.padding({ right: 12 }).width('100%')
      if (!this.editingFile && this.file && (this.file.vector || this.isMarkdownPreview())) {
        Row({ space: 8 }) {
          this.chip('预览', () => { this.fileSource = false }, !this.fileSource)
          this.chip('源码', () => { this.revealFileLine = this.fileLine > 0; this.fileSource = true }, this.fileSource)
        }.width('100%').padding({ left: 16, right: 16, bottom: 8 })
      }
      if (this.mediaBusy) LoadingProgress().width(26).height(26).margin(12).color(this.theme.textSecondary)
      else if (this.mediaType) {
        Column() {
          Button('在系统应用中打开', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised)).onClick(() => this.mediaAction('open'))
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      }
      if (this.file) {
        if (this.editingFile) {
          TextArea({ text: this.fileDraft }).fontFamily('monospace').fontSize(13).fontColor(this.color)
            .backgroundColor(this.surface).width('100%').layoutWeight(1).enabled(!this.loading)
            .onChange((value: string) => this.fileDraft = value)
        } else if (this.file.uri && !this.fileSource) {
          if (this.fileImageError) {
            Column({ space: 8 }) {
              Text(this.file.vector ? '无法绘制此 SVG。' : '无法显示图片。').fontColor(this.theme.textSecondary)
              this.chip('重试', () => this.readFile(this.path, this.screen === 'session', this.fileTarget))
            }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
          } else {
            OrcaImagePreview({ source: this.file.uri, label: this.path, upscale: this.file.vector === true,
              resetRequest: this.imageReset, onZoom: (zoomed: boolean) => { this.imageZoomed = zoomed },
              onFailure: () => { this.fileImageError = true } })
          }
        } else if (!this.file.content) {
          Column() {
            Text('空文件').fontColor(this.theme.textSecondary)
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
        } else {
          Scroll(this.fileScroller) {
            if (!this.fileSource && this.isMarkdownPreview()) {
              OrcaMarkdown({ content: this.file.content, color: this.color, surface: this.surface, onLink: this.onLink }).padding(12)
            }
            else Text() {
              if (this.fileOffset >= 0) {
                Span(this.file.content.substring(0, this.fileOffset))
                Span(this.previewColumnMark(this.file.content)).textBackgroundStyle({ color: this.theme.translucentFill, radius: 2 })
                Span(this.file.content.substring(this.previewColumnEnd(this.file.content)))
              } else Span(this.file.content)
            }.fontFamily('monospace').fontSize(13).lineHeight(19).fontColor(this.color)
              .copyOption(CopyOptions.LocalDevice).width('100%').padding(12)
              .onAreaChange(() => {
                if (!this.revealFileLine || !this.file?.content) return
                this.revealFileLine = false
                const count = this.file.content.split('\n').length
                this.fileScroller.scrollTo({ xOffset: 0, yOffset: scrollOffsetForPreviewLine(Math.min(this.fileLine, count)), animation: false })
              })
          }.width('100%').layoutWeight(1).align(Alignment.TopStart)
        }
      } else if (this.fileReadError) {
        Column({ space: 8 }) {
          Text(this.fileReadError).fontColor(this.theme.textSecondary).textAlign(TextAlign.Center)
          this.chip('重试', () => this.readFile(this.path, this.screen === 'session', this.fileTarget))
        }.width('100%').layoutWeight(1).padding(16).justifyContent(FlexAlign.Center)
      }
    }.width('100%').layoutWeight(1)
  }

  private isMarkdownPreview(): boolean {
    return (this.tab?.type === 'markdown' && this.screen === 'session') || /\.(md|markdown|mdx)$/i.test(this.path)
  }

  private previewColumnEnd(content: string): number {
    const code = content.codePointAt(this.fileOffset)
    return this.fileOffset + (code === undefined || code === 10 || code === 13 ? 0 : code > 0xFFFF ? 2 : 1)
  }

  private previewColumnMark(content: string): string {
    return content.substring(this.fileOffset, this.previewColumnEnd(content)) || ' '
  }

  @Builder
  gitBranchesView() {
    Column() {
      Row({ space: 8 }) {
        this.chip('返回', () => { if (!this.loading) this.loadGit() })
        Text('切换分支').fontSize(19).fontColor(this.color).layoutWeight(1)
        this.chip('刷新', () => this.showBranches())
      }.width('100%').padding(12)
      TextInput({ text: this.branchQuery, placeholder: '搜索本地分支' }).fontColor(this.color)
        .backgroundColor(this.surface).onChange((value: string) => this.branchQuery = value).margin({ left: 12, right: 12 })
      List() {
        ForEach(this.branches.filter((row: DesktopItem) => row.title.toLowerCase().includes(this.branchQuery.trim().toLowerCase())), (branch: DesktopItem) => {
          ListItem() {
            this.listRow(branch.title, branch.detail)
          }.enabled(!this.loading && branch.enabled !== false).onClick(() => {
            const at = this.routeEpoch
            showOrcaAlertDialog(this.getUIContext(), { message: `切换到「${branch.title}」？`,
              primaryButton: { value: '取消', action: () => {} },
              secondaryButton: { value: '切换', action: () => { if (at === this.routeEpoch) this.switchBranch(branch.id) } } })
          })
        }, (branch: DesktopItem) => branch.id)
      }.width('100%').layoutWeight(1)
      if (!this.loading && !this.notice && !this.branches.length) Text('没有本地分支。').fontColor(this.muted).padding(12)
    }.width('100%').layoutWeight(1)
  }

  @Builder
  gitEntryItem(entry: GitEntry, depth: number, displayName: string) {
    Column() {
      Row() {
        Column() { this.listRow(displayName, entry.conflictStatus === 'unresolved' ? '未解决的冲突' : `${entry.area ?? ''} ${entry.status}`.trim()) }
          .layoutWeight(1).onClick(() => { if (!this.loading) this.loadDiff(entry) })
        if (!this.gitUncertain && (entry.canStage || entry.canUnstage)) {
          this.chip(entry.area === 'staged' ? '取消暂存' : '暂存', () => this.gitWrite(entry))
        }
        if (!this.gitUncertain && entry.canDiscard) {
          this.chip('丢弃', () => this.confirmDiscard(entry))
        }
      }.width('100%')
      if (!this.gitUncertain && entry.resolutions?.length) {
        Row({ space: 6 }) {
          ForEach(entry.resolutions, (action: string) => {
            this.chip(this.gitConflictLabel(action), () => this.confirmGitConflict(action, entry))
          }, (action: string) => action)
        }.padding({ left: 14, bottom: 8 }).width('100%')
      }
    }.padding({ left: Math.min(depth, 8) * 16, right: 10 }).width('100%')
  }

  @Builder
  gitView() {
    Column() {
      Row() {
        Text('Git 变更').fontColor(this.color).fontSize(19).layoutWeight(1)
        this.chip('PR', () => this.openPullRequest())
        this.chip('新建', () => {
          if (!this.desktop || !this.selected) return
          this.reviewCreate = this.desktop.reviewCreate(this.selected)
          this.nextScreen('review-create')
        })
        this.chip('提交历史', () => {
          if (!this.desktop || !this.selected) return
          this.gitHistory = this.desktop.history(this.selected)
          this.nextScreen('git-history')
        })
      }.padding(12)
      Scroll() {
        Row({ space: 6 }) {
          this.chip('快进更新', () => this.gitWrite(undefined, 'fast-forward'))
          this.chip(this.gitSnapshot?.shouldForcePush ? '强制推送' : '推送', () => this.confirmGitPush(this.gitSnapshot?.shouldForcePush === true), this.gitSnapshot?.shouldForcePush === true)
          this.chip('更多', () => this.openGitMoreMenu())
          this.chip(this.gitTreeView ? '列表' : '树视图', () => { this.gitTreeView = !this.gitTreeView }, this.gitTreeView)
          this.chip(this.gitUncertain ? '刷新核对' : '刷新', () => this.loadGit())
        }.padding({ left: 12, right: 12 })
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
      if (this.gitUpstreamText()) {
        Text(this.gitUpstreamText()).fontSize(12)
          .fontColor(this.gitSnapshot?.shouldForcePush ? this.theme.statusAmber : this.muted)
          .width('100%').padding({ left: 14, right: 14, top: 6 })
      }
      if (this.gitSnapshot && !this.gitSnapshot.readError && !this.gitUncertain) {
        Row({ space: 6 }) {
          if (this.gitSnapshot.didHitLimit || this.git.some((entry: GitEntry) => entry.canStage === true)) {
            this.chip('全部暂存', () => this.gitWrite(undefined, 'stage-all'))
          }
          if (this.git.some((entry: GitEntry) => entry.canUnstage === true)) {
            this.chip(this.gitSnapshot.didHitLimit ? '取消列表内暂存' : '全部取消暂存', () => this.gitWrite(undefined, 'unstage-all'))
          }
        }.width('100%').padding({ left: 12, top: 6 })
      }
      if (this.gitSnapshot && !this.gitSnapshot.readError && !this.gitSnapshot.conflictOperation) {
        Row() { this.chip(this.gitSnapshot.branch || '切换分支', () => this.showBranches()) }
          .width('100%').padding({ left: 12, top: 6 })
      }
      if (this.gitSnapshot?.conflictOperation && this.gitSnapshot?.conflictOperation !== 'unknown') {
        Row({ space: 6 }) {
          Text(this.gitSnapshot.conflictOperation === 'merge' ? '正在合并' :
            this.gitSnapshot.conflictOperation === 'rebase' ? '正在变基' : '正在拣选提交').fontColor(this.muted).layoutWeight(1)
          if (!this.gitUncertain && !this.gitSnapshot.readError && ['merge', 'rebase'].includes(this.gitSnapshot.conflictOperation)) {
            this.chip(this.gitConflictLabel('abort'), () => this.confirmGitConflict('abort'))
          }
          if (!this.gitUncertain && !this.gitSnapshot.readError && this.gitSnapshot.conflictOperation === 'merge' &&
            !this.gitSnapshot.didHitLimit && !this.git.some((entry: GitEntry) => entry.conflictStatus === 'unresolved')) {
            this.chip('完成合并', () => this.confirmGitConflict('complete'), true)
          }
        }.padding({ left: 12, right: 12, top: 6 }).width('100%')
      }
      List() {
        if (this.gitTreeView) {
          ForEach(gitTreeRows(this.git, this.gitCollapsedDirs), (node: GitTreeRow) => {
            ListItem() {
              if (node.kind === 'folder') {
                Row({ space: 6 }) {
                  SymbolGlyph(node.collapsed ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_down'))
                    .fontSize(14).width(14).fontColor([this.theme.textSecondary])
                  SymbolGlyph($r('sys.symbol.folder')).fontSize(16).fontColor([this.theme.textSecondary])
                  Text(node.name).fontSize(14).fontColor(this.color).layoutWeight(1)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(`${node.count}`).fontSize(12).fontColor(this.muted)
                }.height(42).width('100%').padding({ left: 14 + Math.min(node.depth, 8) * 16, right: 14 })
                  .onClick(() => this.toggleGitDir(node.path, false))
              } else if (node.entry) {
                this.gitEntryItem(node.entry, node.depth, node.name)
              }
            }
          }, (node: GitTreeRow) => `${node.id}:${node.collapsed}:${node.count}:${node.entry?.area ?? ''}:${node.entry?.status ?? ''}`)
        } else {
          ForEach(this.git, (entry: GitEntry) => {
            ListItem() {
              this.gitEntryItem(entry, 0, entry.path)
            }
          }, (entry: GitEntry) => `${entry.path}:${entry.area}:${entry.status}`)
        }
        if (this.branchChanges) {
          ListItem() {
            this.listRow('分支已提交的变更', this.branchSummary(this.branchChanges))
          }
          if (this.gitTreeView) {
            ForEach(gitTreeRows(this.branchChanges.files, this.gitBranchCollapsedDirs), (node: GitTreeRow) => {
              ListItem() {
                if (node.kind === 'folder') {
                  Row({ space: 6 }) {
                    SymbolGlyph(node.collapsed ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_down'))
                      .fontSize(14).width(14).fontColor([this.theme.textSecondary])
                    SymbolGlyph($r('sys.symbol.folder')).fontSize(16).fontColor([this.theme.textSecondary])
                    Text(node.name).fontSize(14).fontColor(this.color).layoutWeight(1)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${node.count}`).fontSize(12).fontColor(this.muted)
                  }.height(42).width('100%').padding({ left: 14 + Math.min(node.depth, 8) * 16, right: 14 })
                    .onClick(() => this.toggleGitDir(node.path, true))
                } else if (node.entry) {
                  Row() {
                    this.listRow(node.name, node.entry.oldPath ? `${node.entry.oldPath} · ${node.entry.status}` : node.entry.status)
                  }.padding({ left: Math.min(node.depth, 8) * 16 })
                    .onClick(() => { if (!this.loading && this.branchChanges && node.entry) this.loadDiff(node.entry, this.branchChanges) })
                }
              }
            }, (node: GitTreeRow) => `branch:${node.id}:${node.collapsed}:${node.count}`)
          } else {
            ForEach(this.branchChanges.files, (entry: GitEntry) => {
              ListItem() {
                this.listRow(entry.path, entry.oldPath ? `${entry.oldPath} · ${entry.status}` : entry.status)
              }.onClick(() => { if (!this.loading && this.branchChanges) this.loadDiff(entry, this.branchChanges) })
            }, (entry: GitEntry) => `branch:${entry.path}`)
          }
        } else if (this.branchLoading) {
          ListItem() { this.listRow('正在加载分支变更', '') }
        } else if (this.branchNotice) {
          ListItem() {
            this.listRow('无法加载分支变更', this.branchNotice)
          }
        }
      }.width('100%').layoutWeight(1).divider({ strokeWidth: 1, color: this.surface, startMargin: 14 })
      if (!this.loading && !this.notice && this.git.length === 0) Text('没有未提交的变更。').fontColor(this.muted).padding(12)
      if (this.hasStaged && !this.gitUncertain) {
        Row({ space: 8 }) {
          TextInput({ text: this.gitMessage, placeholder: '提交说明' }).fontColor(this.color).backgroundColor(this.surface)
            .layoutWeight(1).onChange((value: string) => this.gitMessage = value)
          if (this.generatingCommit) Button('取消生成', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.textSecondary, this.theme.bgRaised)).onClick(() => this.cancelCommitGeneration())
          else if (this.gitAi && !this.gitMessage.trim()) Button('生成说明', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised)).enabled(!this.loading).onClick(() => this.generateCommit())
          Button('提交暂存区', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.primaryButtonFg, this.theme.primaryButtonBg))
            .enabled(!this.loading && !this.generatingCommit && this.gitMessage.trim().length > 0)
            .onClick(() => this.gitWrite(undefined, 'commit'))
        }.width('100%').padding(10)
      }
    }.width('100%').layoutWeight(1)
  }

  private branchSummary(comparison: GitBranchChanges): string {
    const commits = comparison.commitsAhead >= 0 ? ` · ${comparison.commitsAhead} 个提交` : ''
    return `相对于 ${comparison.baseRef}${commits} · ${comparison.files.length} 个文件`
  }

  @Builder
  collectionView() {
    Column() {
      Row() {
        Column() { this.listRow(this.collectionTitle(), '') }.layoutWeight(1)
        if (this.collection === 'bots') this.chip('新建 Bot', () => this.offerBotCreation())
        if (this.collection === 'bots') this.chip('群聊', () => this.showBotGroups())
      }.width('100%').padding({ right: 12 })
      List() {
        ForEach(this.items, (item: DesktopItem) => {
          ListItem() {
            Row() {
              Column() { this.listRow(item.title, item.detail) }.layoutWeight(1).onClick(() => {
                if (this.collection === 'bots') this.openCollectionBot(item)
              })
              if (this.collection === 'bots') this.chip('设置', () => this.openBotSettings(item))
              if (this.collection === 'bots') this.chip('待办', () => this.openBotItems(item))
              if (this.collection === 'bots') this.chip('对话', () => this.openBotItems(item, 'chats'))
            }.padding({ right: 10 })
          }
        }, (item: DesktopItem) => item.id)
      }.width('100%').layoutWeight(1).divider({ strokeWidth: 1, color: this.surface, startMargin: 14 })
      if (!this.loading && !this.notice && this.items.length === 0) Text('暂无条目。').fontColor(this.muted).padding(12)
    }.width('100%').layoutWeight(1)
      .bindSheet($$this.botCreateOpen, this.botCreationSheet(), {
        height: this.botTemplatesOpen || this.botFoldersOpen ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
        backgroundColor: this.theme.sheetSurface,
        showClose: false,
        onWillDismiss: (action: DismissSheetAction) => { if (!this.botCreating) action.dismiss() }
      })
  }

  build() {
    Column() {
      if (this.screen === 'catalog') this.catalog()
      else if (this.screen === 'session') this.session()
      else if (this.screen === 'files') this.files()
      else if (this.screen === 'preview') this.preview()
      else if (this.screen === 'git') this.gitView()
      else if (this.screen === 'git-branches') this.gitBranchesView()
      else if (this.screen === 'review-create') {
        OrcaReviewCreate({ session: this.reviewCreate, theme: this.theme, backRequest: this.reviewCreateBack,
          onExit: () => this.loadGit(), onLink: this.onLink })
      }
      else if (this.screen === 'git-history') {
        OrcaGitHistory({ session: this.gitHistory, theme: this.theme, backRequest: this.gitHistoryBack,
          onExit: () => this.loadGit(), onLink: this.onLink })
      }
      else if (this.screen === 'pull-request') {
        OrcaPullRequest({ session: this.prSession, backRequest: this.prBack, onExit: () => this.loadGit(),
          color: this.color, muted: this.muted, surface: this.surface, onLink: this.onLink })
      }
      else if (this.screen === 'mcp') {
        OrcaMcp({ session: this.mcpSession, theme: this.theme, backRequest: this.mcpBack, onExit: () => this.closeMcp() })
      }
      else if (this.screen === 'accounts') {
        OrcaAccounts({ desktop: this.desktop, hostName: this.hostName, foreground: this.foreground,
          theme: this.theme, display: this.usageDisplay, onExit: () => this.closeAccounts() })
      }
      else if (this.screen === 'collection') this.collectionView()
      else if (this.screen === 'agent-history') {
        OrcaAgentHistory({ session: this.historySession, name: this.historyWorkspace?.name ?? '', connected: this.connected(),
          pickingHandoff: this.historyPickingHandoff, backRequest: this.historyBack, theme: this.theme,
          onExit: () => this.closeAgentHistory(),
          onOpen: (target: AgentHistoryDestination) => this.open(target.workspace, target.paneKey),
          onReconnect: () => this.desktop?.retry() })
      }
      else if (this.screen === 'automations') {
        OrcaAutomations({ session: this.automationSession, startCreating: this.automationCreate, backRequest: this.automationBack,
          onExit: () => this.closeAutomations(), color: this.color, muted: this.muted, surface: this.surface })
      }
      else if (this.screen === 'quick-commands') {
        OrcaQuickCommands({ session: this.quickCommands, theme: this.theme, backRequest: this.quickBack,
          afterTab: () => this.tab?.id ?? '', onExit: () => this.closeQuickCommands(), onRun: (result: QuickCommandRun) => this.closeQuickCommands(result) })
      }
      else if (this.screen === 'workspace-new') {
        OrcaWorkspaceCreate({ session: this.workspaceCreation, backRequest: this.workspaceBack, color: this.color,
          muted: this.muted, surface: this.surface, onExit: () => {
            this.closeWorkspaceCreation()
            if (!this.catalogLoaded) this.loadCatalog()
          },
          onCreated: (row: CreatedWorkspace) => this.workspaceCreated(row) })
      }
      else if (this.screen === 'bot-groups') {
        OrcaBotGroups({ session: this.groupManager, theme: this.theme, backRequest: this.groupManagerBack,
          onExit: () => this.showCollection('bots'), onOpen: (id: string) => this.openGroup(id) })
      }
      else if (this.screen === 'bot-settings') {
        OrcaBotSettings({ session: this.botSettingsSession, theme: this.theme, backRequest: this.botSettingsBack,
          desktop: this.desktop, foreground: this.foreground, onLink: this.onLink,
          onExit: () => { this.botSettingsSession = undefined; this.showCollection('bots') },
          onShuffle: (avatar: string) => this.desktop?.shuffleBotMascot(avatar) ?? '',
          onChat: (destination: BotDestination) => {
            this.botSettingsSession = undefined
            this.fromBots = true
            this.open(destination.workspace, destination.sessionId, undefined, destination.draft ?? '')
          } })
      }
      else if (this.screen === 'bot-items') {
        OrcaBotItems({ session: this.botItemsSession, chats: this.botChatsSession, online: this.connected(), initialTab: this.botPanelTab,
          name: this.botItemsName, theme: this.theme, backRequest: this.botItemsBack,
          openFiles: this.botPanelFromSession ? () => this.openFiles() : undefined,
          onExit: () => this.closeBotActivity(),
          onChat: (destination: BotDestination) => {
            this.botItemsSession = undefined
            this.botChatsSession = undefined
            if (!this.botPanelFromSession) this.fromBots = true
            this.open(destination.workspace, destination.sessionId)
          } })
      }
      else if (this.screen === 'bot-group') {
        OrcaGroup({ desktop: this.desktop, groupId: this.activeGroup, foreground: this.foreground,
          color: this.color, muted: this.muted, surface: this.surface, onLink: this.onLink, onManage: () => this.showBotGroups() })
      }
      else if (this.screen === 'tasks') {
        OrcaTasks({ desktop: this.desktop, backRequest: this.taskBack, color: this.color, muted: this.muted,
          surface: this.surface, onDepth: (hasBack: boolean) => this.taskHasBack = hasBack, onLink: this.onLink,
          onWorkspace: (created: CreatedWorkspace) => this.workspaceCreated(created) })
      }
      else {
        this.listRow(this.path, 'Git 差异')
        Scroll() {
          Text(this.diff || (this.loading ? '' : '没有可显示的文本差异。')).fontFamily('monospace')
            .fontColor(this.color).fontSize(13).copyOption(CopyOptions.LocalDevice).width('100%').padding(12)
        }.layoutWeight(1).width('100%').align(Alignment.TopStart)
      }
      if (this.loading && !(this.screen === 'catalog' && this.workspaceSections.length === 0)) {
        LoadingProgress().width(24).height(24).margin(6)
      }
      if (this.notice) Text(this.notice).fontSize(13).fontColor(this.color).width('100%').padding(10).backgroundColor(this.surface)
    }.width('100%').layoutWeight(1).backgroundColor(this.pageColor)
      .onAreaChange((_previous: Area, area: Area) => {
        this.paneWidth = Number(area.width)
        this.paneHeight = Number(area.height)
      })
      .bindSheet($$this.removeOpen, this.workspaceRemovalSheet(), {
        height: SheetSize.MEDIUM,
        backgroundColor: this.theme.sheetSurface,
        showClose: false,
        onWillDismiss: (action: DismissSheetAction) => {
          if (this.chooseArchive || !this.catalogWriting) { this.cancelRemoval(); action.dismiss() }
        }
      })
      .bindSheet($$this.renameOpen, this.workspaceRenameSheet(), {
        height: SheetSize.FIT_CONTENT,
        backgroundColor: this.theme.sheetSurface,
        showClose: false,
        onWillDismiss: (action: DismissSheetAction) => { if (!this.catalogWriting) action.dismiss() }
      })
  }
}
