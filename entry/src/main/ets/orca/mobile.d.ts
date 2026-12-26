import type { common } from '@kit.AbilityKit'
import type { image } from '@kit.ImageKit'

export interface PairedHost {
  id: string
  name: string
  personalName: string
  endpoint: string
  credentialStatus: string
}

export interface HomeFeedRow {
  key: string
  hostId: string
  worktreeId: string
  worktreeKey?: string
  botId?: string
  groupId?: string
  placeKey?: string
  hostLabel?: string
  offline?: boolean
  unread?: boolean
  paneKey: string
  executionHost: string
  title: string
  preview: string
  age: string
  activityAt: number
  needsYou: number
  avatar: string
  avatarColor: string
  status: string
  agent: string
}

export interface HomeBotUnavailable { key: string; label: string; reason: string; desktopLabel?: string }

export interface HomeBotsView {
  rows: HomeFeedRow[]
  awaiting: boolean
  unavailable: HomeBotUnavailable[]
  createHosts: string[]
}

export interface HomeHostOverview {
  connection?: string
  id: string
  connected: boolean
  worktreeCount: number
  activeCount: number
  machine: string
  bots: HomeFeedRow[]
  agents: HomeFeedRow[]
}

export interface HomeUsageMeter {
  label: string
  used: number
  resetAt: number
  loading: boolean
  wide?: boolean
}

export interface HomeUsageCard {
  id: string
  title: string
  subtitle: string
  active: boolean
  meters: HomeUsageMeter[]
}

export interface HomeUsageSection {
  provider: string
  updatedAt: number
  cards: HomeUsageCard[]
}

export interface AccountCard extends HomeUsageCard { selectable: boolean; note: string }
export interface AccountSection { provider: string; title: string; cards: AccountCard[] }
export interface AccountsView {
  state: string
  refreshing: boolean
  sections: AccountSection[]
  target: string
  resetCount: number
  resetExpiry: number
  resetLabel: string
}
export interface AccountsSession {
  refresh(): Promise<void>
  select(provider: string, id: string): Promise<void>
  prepareReset(): void
  consumeReset(): Promise<string>
  dispose(): void
}

export interface HomeUsageStats {
  totalAgentsSpawned: number
  totalPRsCreated: number
  totalAgentTimeMs: number
}

export interface HomeUsageView {
  id: string
  state: string
  refreshing: boolean
  sections: HomeUsageSection[]
  stats: HomeUsageStats | null
  refreshFailed?: boolean
}

export interface HomeAgentRow extends HomeFeedRow {
  agentType: string
  depth: number
  offline: boolean
  stale: boolean
  unread?: boolean
  clearable: boolean
  forked: boolean
}

export interface HomeAgentSection {
  key: string
  kind: string
  title: string
  offline: boolean
  rows: HomeAgentRow[]
  idle: HomeAgentRow[]
}

export interface HomeAgentView {
  groupBy: string
  showWorkers: boolean
  unreadOnly: boolean
}

export interface HomeAgentOptions {
  view: HomeAgentView
  hostFilter: string
  query: string
}

export interface HomeAgentList { anyLive: boolean; sections: HomeAgentSection[] }

export function loadAgentListView(): Promise<HomeAgentView>
export function saveAgentListView(view: HomeAgentView): Promise<void>

export interface HostUpdateStatus {
  appVersion: string
  state: string
  version: string
  percent: number
  message: string
  automatic: boolean
  installing: boolean
  reason: string
}

export interface HomeFeedSession {
  setPaused(id: string, value: boolean): void
  voiceSettings(id: string): VoiceSettings | undefined
  refreshUsage(id: string): void
  automations(id: string): HomeAutomationSession | undefined
  terminalFit(id: string): Promise<number | null>
  setTerminalFit(id: string, ms: number | null): Promise<number | null>
  hostUpdate(id: string, action: string): Promise<HostUpdateStatus>
  agents(hosts: PairedHost[], options: HomeAgentOptions): HomeAgentList
  refreshAgents(): Promise<void>
  setAgentActivity(rows: HomeAgentRow[], action: string): Promise<void>
  dispose(): void
}

export interface DesktopCallbacks {
  connection: (state: string, path: string, outage: boolean) => void
  keepScreenOn: (enabled: boolean) => void
}

export interface WorkspaceRow {
  id: string
  path?: string
  repoId?: string
  key?: string
  name: string
  repo: string
  branch: string
  status: string
  executionHost: string
  pinned?: boolean
  canSleep?: boolean
  canRemove?: boolean
  occurrenceKey?: string
  lineageKey?: string
  depth?: number
  childCount?: number
  collapsed?: boolean
  card?: WorkspaceCard
  displayName?: string
  unread?: boolean
  canEdit?: boolean
  botHome?: boolean
}

export interface WorkspaceRemovalOutcome { state: string; message: string }
export interface WorkspaceRemoval {
  folder: boolean; environment: string; destroysEnvironment: boolean; changes: number; ignored: number; checkedIgnored: boolean
  remove(consent: (script: string) => Promise<string>, waive: boolean, visible: () => boolean): Promise<WorkspaceRemovalOutcome>
}

export interface WorkspaceCard {
  folder: boolean
  host: string
  marks: string[]
  agents: WorkspaceCardAgent[]
  fullAgentList: boolean
  projectInTitle: boolean
  project: string
  remoteGlyph: boolean
  childBadge: boolean
  identity: string
  pr: string
  prState: string
  terminals: number
}

export interface WorkspaceCardAgent {
  key: string
  paneKey: string
  label: string
  provider: string
  status: string
  age: string
  depth: number
  parentKey: string
  unread: boolean
  childCount: number
  hiddenUnread?: boolean
  hiddenStatus?: string
}

export interface WorkspaceStatusOption {
  id: string
  label: string
}

export interface WorkspaceCatalog {
  rows: WorkspaceRow[]
  statuses: WorkspaceStatusOption[]
  collapsedGroups: string[]
  options: WorkspaceViewChoice[]
  cardProperties: WorkspaceFilterOption[]
  cardStyle: string
  cardPropertyValue: string
  hosts: WorkspaceFilterOption[]
  projects: WorkspaceFilterOption[]
  toggles: WorkspaceFilterOption[]
  filterCount: number
}

export interface WorkspaceViewChoice { id: string; choices: WorkspaceStatusOption[]; value: string }
export interface WorkspaceFilterOption extends WorkspaceStatusOption { enabled: boolean }
export interface WorkspaceSection { id: string; title: string; count: number; depth: number; rows: WorkspaceRow[] }

export interface AgentHistoryRow {
  id: string
  agentLabel: string
  title: string
  lastMessage: string
  messageCount: number | null
  timeAgo: string
  showWorkspace: boolean
  forked: boolean
}
export interface AgentHistorySection { key: string; label: string; rows: AgentHistoryRow[] }
export interface AgentHistoryScanIssue { path: string; message: string }
export interface AgentHistoryRead { supported: boolean; agents: DesktopItem[]; notice: string; skipped: AgentHistoryScanIssue[] }
export interface AgentHistoryDestination { workspace: WorkspaceRow; paneKey: string }
export interface AgentHistoryHandoff { title: string; full: boolean; agents: DesktopItem[] }
export interface AgentHistoryHandoffResult { target: AgentHistoryDestination; warning: string; unsentPrompt: string }
export interface AgentHistorySession {
  watch(publish: (associationChanged: boolean) => void): () => void
  load(scope: string, force: boolean): Promise<AgentHistoryRead>
  sections(query: string, excluded: string[], sort: string): AgentHistorySection[]
  resume(id: string, current: () => boolean): Promise<AgentHistoryDestination>
  prepareHandoff(id: string, current: () => boolean): Promise<AgentHistoryHandoff>
  handoff(agent: string, mode: string, current: () => boolean): Promise<AgentHistoryHandoffResult>
}

export interface SessionTab {
  id: string
  type: string
  title: string
  active: boolean
  terminal: string
  incarnationId: string
  sessionId: string
  agent?: string
  relativePath: string
  browserPageId: string
  url: string
  paneKey: string
  cliAgent?: string
  providerSessionId?: string
  cliPaneKey?: string
  terminalChat?: TerminalChatIdentity | null
  parentTabId?: string
  loading?: boolean
  loadError?: string
  certificate?: BrowserCertificate | null
  smartKeys?: TerminalSmartKey[]
}
export interface TerminalChatIdentity { agent: string; sessionId: string | null; transcriptPath: string | null }
export interface TerminalChatView { id: string; view: string }
export interface TerminalChatViews { defaultView: string; tabs: TerminalChatView[] }

export interface QuickCommand { id: string; label: string; kind: string; body: string; repoOnly: boolean; agent: string; appendEnter: boolean }
export interface QuickCommandRun { tab: SessionTab; notice: string }
export interface QuickCommands {
  canUseRepo: boolean
  list(): Promise<QuickCommand[]>
  agents(): Promise<DesktopItem[]>
  save(command: QuickCommand, remove?: boolean): Promise<QuickCommand[]>
  run(id: string, afterTabId: string): Promise<QuickCommandRun>
}

export interface TerminalRun {
  predicted?: boolean
  column: number
  width: number
  text: string
  fg: string
  bg: string
  font: string
  underline: boolean
}

export interface TerminalLine { runs: TerminalRun[] }

export interface TerminalPoint { row: number; col: number }
export interface TerminalSelection { start: TerminalPoint; end: TerminalPoint }

export interface TerminalFrame {
  lines: TerminalLine[]
  cols: number
  available: number
  cursorCol: number
  cursorRow: number
  startRow: number
  selection: TerminalSelection | null
  outputError: string
}

export interface TerminalSession {
  setEcho(mode: string, style: string): void
  frame(back: number, count: number): TerminalFrame
  retryOutput(): void
  selectWord(row: number, col: number): boolean
  moveSelection(movingStart: boolean, row: number, col: number): boolean
  selectAll(): void
  clearSelection(): boolean
  selectionText(): string
  resize(cols: number, rows: number): void
  send(text: string, enter: boolean, rawKey?: boolean, suffixKey?: string): Promise<void>
  dispose(): void
}

export interface ChatRow {
  canFork: boolean
  id: string
  revision: number
  kind: string
  role: string
  title: string
  text: string
  images?: ChatImage[]
  googleChoice?: string
  notice?: boolean
  continueTurnId?: string
  toolKey?: string
  tools?: ChatTool[]
  turnKey?: string
  folded?: boolean
  collapsible?: boolean
  mail?: ChatMail
  mergedEvents?: ChatRow[]
  eventKey?: string
}
export interface ChatMail { preview: string; senders: DesktopItem[]; at: number; queueId: string; canSend: boolean; canEdit: boolean }
export interface ChatMailDestination { worktreeId: string; paneKey: string }
export interface ChatFileTarget {
  path: string; worktreeId: string; sourceWorkspaceId: string; executionHost: string; generation: number; line: number; column: number; artifact?: object
}
export interface FilePosition { line: number; column: number | null }

export interface ChatTool {
  id: string; kind: string; title: string; path: string; verb: string; added: number; removed: number
  status: string; failed: boolean; command: string; output: string; preview: string; fullId: string; note?: string
}
export interface ChatToolOutput { text: string; note: string }

export interface MarkdownSpan { text: string; style: string; url: string; file?: string }
export interface ChatImage { uri: string; path: string; label: string }
export interface ChatVisual { file: string; title: string }
export interface ChatWebhookCard { title: string; botName: string; state: string; lastAt: number; canCopy: boolean }
export interface ChatVisualImage { uri: string; width: number; height: number }
export interface MarkdownTableCell { runs: MarkdownSpan[] }
export interface MarkdownTableRow { cells: MarkdownTableCell[] }
export interface MarkdownTable { widths: number[]; align: string[]; rows: MarkdownTableRow[] }
export interface MarkdownBlock { id: number; kind: string; label: string; depth: number; runs: MarkdownSpan[]; image?: ChatImage; visual?: ChatVisual; webhook?: string; table?: MarkdownTable }

export interface ChatChoice { id: string; label: string; detail: string }
export interface ChatGoogleSetup {
  title: string; revision: number; choices: ChatChoice[]; picked: string[]; receipt: string; open: boolean; canChange: boolean
  steps?: ChatGoogleStep[]; before?: number; after?: number; note?: string
}
export interface ChatGoogleStep extends ChatChoice { status: string }
export interface ChatQuestion {
  id: string; title: string; choices: ChatChoice[]; multi: boolean; other: boolean; placeholder: string; initialValue: string
}
export interface ChatPrompt { itemId: string; revision: number; kind: string; title: string; text: string; choices: ChatChoice[]; questions: ChatQuestion[]; canCancel?: boolean }
export interface ChatAnswer { questionId: string; optionIds: string[]; other?: string }
export interface ChatAttachment { id: string; name: string; image?: boolean; previewUri?: string; byteLength?: number }
export interface ChatBotMention extends DesktopItem { chats: boolean; own: boolean; botId?: string }
export interface ChatMentionSpan { start: number; end: number; shownStart: number; shownEnd: number }
export interface ChatMentionDisplay { text: string; spans: ChatMentionSpan[] }
export interface ChatSelection { start: number; end: number }
export function botMentionDisplay(text: string): ChatMentionDisplay
export function formatNativeChatQuote(text: string): string
export function appendNativeChatQuote(draft: string, quote: string): string
export function draftOffset(display: ChatMentionDisplay, position: number, before?: boolean): number
export function shownOffset(display: ChatMentionDisplay, position: number): number
export function draftAfterShownEdit(source: string, display: ChatMentionDisplay, next: string, selection: ChatSelection): { draft: string; caret: number }
export interface DictationSession { start(onPartial?: (text: string) => void): Promise<void>; finish(): Promise<string>; cancel(): Promise<void> }
export interface ChatGoal { objective: string; status: string; tokensUsed: number; timeUsedSeconds: number; editable: boolean; clearable: boolean; canResume: boolean }
export interface ChatQueueImage extends ChatImage { id: string }
export interface ChatQueueEdit { text: string; canEditImages: boolean; images: ChatQueueImage[] }
export interface ChatQueuedMessage { id: string; text: string; images: ChatImage[]; hold: string; canSend: boolean; steer: boolean; canEdit: boolean }
export interface ChatUsageLimit {
  turnItemId: string; resetsAt: number; continueAt: number; limitedAccount: string
  autoContinue: string; canSwitchAccount: boolean
}
export interface ChatSnapshot {
  items: ChatRow[]; canSend: boolean; working: boolean; hasOlder: boolean; canFork: boolean; prompt: ChatPrompt | null
  readError: string
  canStop?: boolean; canConfigure?: boolean; emptyLabel?: string; inputHint?: string
  cachedAt?: number
  fileRevision?: number
  canSetGoal?: boolean; goal?: ChatGoal | null; canUseMcp?: boolean; canReadUsage?: boolean
  queue?: ChatQueuedMessage[]; queuePaused?: boolean; canMoveQueue?: boolean
  canSendAllQueue?: boolean; queueSendAllBlock?: string
  usageLimit?: ChatUsageLimit | null
}
export interface TerminalTranscriptSession {
  updateTab(tab?: SessionTab): void
  dictation: DictationSession
  readDraft(): Promise<string>
  saveDraft(text: string): Promise<void>
  retryRead(): void
  checkFileLink(location: string): Promise<string>
  resolveFileLink(location: string): Promise<ChatFileTarget | null>
  readImage(path: string): Promise<string>
  actOnImage(uri: string, operation: string, current: () => boolean): Promise<boolean>
  commands(): Promise<DesktopItem[]>
  options(): Promise<ChatOption[]>
  setOption(id: string, choice: string): Promise<TerminalChatOptionResult>
  attach(source: string, onSelected?: (file: ChatAttachment) => void): Promise<ChatAttachment | null>
  removeAttachment(id: string): void
  send(text: string, attachmentIds?: string[]): Promise<boolean>
  approve(itemId: string, revision: number, optionId: string): Promise<void>
  answer(itemId: string, revision: number, answers: ChatAnswer[]): Promise<void>
  stop(): Promise<void>
  older(): Promise<void>
  dispose(): void
}
export interface ChatOption extends DesktopItem { value: string; choices: DesktopItem[]; action?: string }
export interface TerminalChatOptionResult { options: ChatOption[]; showTerminal: boolean }
export interface ChatCommandResult { handled: boolean; picker: boolean; sessionId: string }
export interface ChatMcpRow extends DesktopItem { status: string; canSignIn: boolean; canReconnect: boolean; canToggle: boolean }
export interface ChatMcpSignIn { server: string; finish: string; url: string }
export interface ChatMcpView { rows: ChatMcpRow[]; idle: boolean; signIn: ChatMcpSignIn | null }
export interface ChatAccountUsage { account: string; meters: HomeUsageMeter[]; note: string }
export function chatFileMention(draft: string, caret: number): string | null
export function scrollOffsetForPreviewLine(line: number): number
export function textOffsetForLineColumn(content: string, target: FilePosition): number
export function insertChatFileMention(draft: string, caret: number, path: string): { draft: string; caret: number }
export interface ChatSession {
  dictation: DictationSession
  readDraft(onSent?: () => void): Promise<string>
  saveDraft(text: string): Promise<void>
  readToolOutput(itemId: string): Promise<ChatToolOutput>
  retryRead(): void
  findFiles(query: string): Promise<DesktopItem[]>
  checkFileLink(location: string): Promise<string>
  resolveFileLink(location: string): Promise<ChatFileTarget | null>
  openMailSender(itemId: string, index: number, showing: () => boolean): Promise<ChatMailDestination>
  mentionQuery(text: string, caret: number, prefix?: string): string | null
  mentionBots(query: string, botId: string, prefix: string): Promise<ChatBotMention[]>
  pickMention(text: string, caret: number, id: string, prefix?: string): { draft: string; caret: number }
  queueAction(action: string, id: string, neighbor: string): Promise<void>
  beginQueueEdit(id: string): Promise<ChatQueueEdit>
  removeQueueImage(id: string, imageId: string, text: string): ChatQueueEdit
  addQueueImage(id: string, source: string, text: string): Promise<ChatQueueEdit>
  cancelQueueEdit(): void
  skillQuery(text: string, caret: number): string | null
  skills(text: string, caret: number): Promise<DesktopItem[]>
  pickSkill(text: string, caret: number, itemId: string): { draft: string; caret: number }
  isSkillMessage(text: string): boolean
  pickCommand(): void
  queueSkillQuery(text: string, caret: number): string | null
  queueSkills(id: string, text: string, caret: number): Promise<DesktopItem[]>
  pickQueueSkill(id: string, text: string, caret: number, itemId: string): { draft: string; caret: number }
  saveQueueEdit(id: string, text: string): Promise<void>
  googleSetup(itemId: string): Promise<ChatGoogleSetup>
  answerGoogleSetup(itemId: string, revision: number, values: string[]): Promise<ChatGoogleSetup>
  readImage(path: string): Promise<string>
  readVisual(file: string): Promise<ChatVisualImage | null>
  readWebhookCard(hookId: string): Promise<ChatWebhookCard | null>
  copyWebhookCard(hookId: string, wanted: () => boolean): Promise<boolean>
  actOnImage(uri: string, operation: string, isCurrent: () => boolean): Promise<boolean>
  attach(source: string, onSelected?: (file: ChatAttachment) => void): Promise<ChatAttachment | null>
  removeAttachment(id: string): void
  send(text: string, attachmentIds?: string[], onRecorded?: () => void): Promise<void>
  commands(): Promise<DesktopItem[]>
  command(text: string, hasAttachments: boolean): Promise<ChatCommandResult>
  goal(action: string, text: string): Promise<boolean>
  mcp(action: string, server: string, value: string): Promise<ChatMcpView>
  accountUsage(): Promise<ChatAccountUsage>
  approve(id: string, revision: number, optionId: string): Promise<void>
  answer(id: string, revision: number, answers: ChatAnswer[]): Promise<void>
  cancelPrompt(id: string, revision: number, kind: string): Promise<void>
  stop(): Promise<void>
  continueInterrupted(turnItemId: string): Promise<void>
  continueUsageLimit(turnItemId: string): Promise<void>
  older(): Promise<void>
  fork(itemId: string): Promise<string>
  options(): Promise<ChatOption[]>
  chooseOption(id: string, choice: string): Promise<ChatOption[]>
  dispose(): void
}
export interface FileEntry { name: string; path: string; isDirectory: boolean; isSymlink?: boolean }
export interface FileRowDisplay extends FileEntry { previewable: boolean; icon: string }
export interface FileSearchResult extends FileRowDisplay { folder: string }
export interface FileDecoration { path: string; status: string; letter: string; ignored: boolean }
export interface FileDirectoryListing { entries: FileEntry[]; total: number; hasMore: boolean }
export interface LegacyFileDirectory extends FileDirectoryListing { path: string }
export interface DirectoryPage extends FileDirectoryListing { legacyFolders?: LegacyFileDirectory[]; truncated?: boolean }
export interface FileDirectoryState extends DirectoryPage { loading: boolean; error: string }
export interface FileTreeRow extends FileRowDisplay {
  folderChain?: string[]
  id: string; depth: number; kind: string; error: string; loaded: number; total: number; entryCount: number
}
export interface PickedUploadFile { id: string; name: string; byteLength: number }
export interface FileUploadOutcome { status: string; path: string; copyName: string; message: string }
export interface GitTreeRow { id: string; kind: string; path: string; name: string; depth: number; count: number; collapsed: boolean; entry?: GitEntry }
export function vibrate(kind: string): void
export function fileTreeRows(folders: Map<string, FileDirectoryState>, expanded: string[], compact?: boolean): FileTreeRow[]
export function fileSearchRows(folders: Map<string, FileDirectoryState>, query: string, remote: FileSearchResult[]): FileSearchResult[]
export function gitTreeRows(entries: GitEntry[], collapsedDirs: string[]): GitTreeRow[]
export interface FilePreview { content: string; uri: string; mimeType?: string; vector?: boolean; truncated: boolean; version: string }
export interface PanZoomSize { width: number; height: number }
export interface PanZoomPoint { x: number; y: number }
export interface PanZoomView { zoom: number; center: PanZoomPoint }
export interface PanZoomGeometry { content: PanZoomSize; viewport: PanZoomSize; fitScale: number }
export interface PanZoomChange extends PanZoomGeometry {
  view: PanZoomView; nextZoom: number; anchor: PanZoomPoint; target?: PanZoomPoint; contain: boolean
}
export function containPanZoomView(view: PanZoomView, geometry: PanZoomGeometry): PanZoomView
export function getFittedPanZoomView(content: PanZoomSize): PanZoomView
export function getPanZoomFitScale(content: PanZoomSize, viewport: PanZoomSize, padding: number, upscale: boolean): number
export function getPanZoomViewOffset(view: PanZoomView, viewport: PanZoomSize, scale: number): PanZoomPoint
export function panView(view: PanZoomView, delta: PanZoomPoint, scale: number, content: PanZoomSize, viewport: PanZoomSize): PanZoomView
export function zoomViewAt(options: PanZoomChange): PanZoomView
export interface GitEntry {
  path: string; status: string; area?: string; oldPath?: string; added?: number; removed?: number
  submoduleRoot?: string; conflictStatus?: string; conflictKind?: string; resolutions?: string[]
  canStage?: boolean; canUnstage?: boolean; canDiscard?: boolean
}
export interface GitBranchChanges {
  baseRef: string; baseOid: string; headOid: string; mergeBase: string; commitsAhead: number; files: GitEntry[]
}
export interface McpWorkspaceScope { later: boolean; on: string[]; off: string[] }
export interface McpServer {
  id: string; name: string; detail: string; transport: string; plugin: string; shared: boolean
  agentsOff: string[]; workspaces: McpWorkspaceScope; signIn: string
}
export interface McpInventory { choices: DesktopItem[]; agents: DesktopItem[]; partial: boolean }
export interface McpApp extends DesktopItem {
  category: string; addedId: string; header: string; placeLabel: string; placeDefault: string; places: DesktopItem[]
}
export interface McpHeader { key: string; value: string }
export interface McpProblem { id: string; kind: string }
export interface McpDiscoveredServer extends DesktopItem { agents: string[]; movable: boolean }
export interface McpRestartResult { restarted: number; skipped: number }
export interface McpLoginView { state: string; url: string; message: string }
export interface McpLoginSession { finish(address: string): Promise<void>; dispose(): void }
export interface McpSession {
  list(): Promise<McpServer[]>
  problems(): Promise<McpProblem[]>
  discover(): Promise<McpDiscoveredServer[]>
  importServer(id: string, move: boolean, agentsToRemove: string[]): Promise<McpServer>
  staleSessions(): Promise<number>
  restartSessions(count: number): Promise<McpRestartResult>
  inventory(): Promise<McpInventory>
  details(id: string): Promise<DesktopItem[]>
  preview(source: string): Promise<DesktopItem[]>
  catalog(): McpApp[]
  addApp(id: string, place: string, token: string): Promise<McpServer>
  add(source: string, headers?: McpHeader[]): Promise<void>
  remove(id: string): Promise<void>
  agent(id: string, agent: string, enabled: boolean, allowFile: boolean): Promise<McpServer>
  workspace(id: string, key: string): Promise<McpServer>
  shared(id: string, enabled: boolean): Promise<McpServer>
  signIn(id: string, publish: (view: McpLoginView) => void): McpLoginSession
  signOut(id: string): Promise<McpServer>
  dispose(): void
}

export interface ReviewCreateView {
  provider: string; branch: string; base: string; title: string; body: string; reason: string; push: boolean
}
export interface ReviewCreateInput { base: string; title: string; body: string; draft: boolean; allowPush: boolean }
export interface ReviewCreateResult { url: string; warning: string }
export interface ReviewCreateSession {
  load(): Promise<ReviewCreateView>
  save(input: ReviewCreateInput): Promise<ReviewCreateResult>
  dispose(): void
}

export interface GitHistoryRow {
  id: string; shortId: string; subject: string; author: string; parentId: string | null; relativeTime: string
  message: string; insertions: number; deletions: number
}
export interface GitCommitFile { path: string; oldPath: string; added: number; removed: number }
export interface GitCommitDetail { files: GitCommitFile[]; url: string; parent: string | null; hasParent: boolean }
export interface GitHistoryPage { rows: GitHistoryRow[]; hasMore: boolean }
export interface GitHistorySession {
  list(more: boolean): Promise<GitHistoryPage>
  detail(commit: string): Promise<GitCommitDetail>
  diff(commit: string, parent: string | null, file: GitCommitFile): Promise<string>
}

export interface GitSnapshot {
  branch?: string; head?: string; entries: GitEntry[]; readError?: string; upstreamStatus?: GitUpstreamStatus
  conflictOperation?: string; didHitLimit?: boolean; shouldForcePush?: boolean
}
export interface GitUpstreamStatus {
  hasUpstream?: boolean; ahead?: number; behind?: number; upstreamName?: string
  hasConfiguredPushTarget?: boolean; behindCommitsArePatchEquivalent?: boolean
}
export interface PullRequestFile { path: string; status: string; viewed: string; canView: boolean; added: number; removed: number }
export interface PullRequestDiffLine { text: string; kind: string; oldLine: number; newLine: number; commentable: boolean }
export interface PullRequestDiff { lines: PullRequestDiffLine[]; message: string }
export interface PullRequestCheck extends DesktopItem { url: string }
export interface PullRequestComment {
  id: number; author: string; body: string; time: string; path: string; line: number; thread: string
  resolved: boolean; outdated: boolean; editable: boolean; replies: DesktopItem[]
}
export interface PullRequestInfo {
  number: number; title: string; state: string; stateLabel: string; url: string; repo: string; refs: string; linked: boolean
  body: string; hasDetails: boolean; detailsError: string; checksError: string; filesError: string
  comments: PullRequestComment[]; checks: PullRequestCheck[]; files: PullRequestFile[]
  reviewers: DesktopItem[]; reviews: DesktopItem[]; mergeMethods: DesktopItem[]; mergeHint: string
  canMerge: boolean; canAutoMerge: boolean; autoMerge: boolean; canComment: boolean
}
export interface PullRequestSnapshot { token: number; branch: string; review: PullRequestInfo | null }
export interface PullRequestEdit {
  action: string; text?: string; path?: string; line?: number; startLine?: number; commentId?: number; method?: string
}
export interface PullRequestSession {
  load(refresh?: boolean): Promise<PullRequestSnapshot>
  file(token: number, path: string): Promise<PullRequestDiff>
  check(token: number, key: string): Promise<string>
  people(token: number): Promise<DesktopItem[]>
  write(token: number, input: PullRequestEdit): Promise<string>
  dispose(): void
}
export interface DesktopItem { id: string; title: string; detail: string; enabled?: boolean }
export interface NewBotTemplate {
  id: string; name: string; title: string; description: string; mascot: string; category: string
  examples: string[]; firstChat: string; needsSetup: string; includes: DesktopItem[]
}
export interface BotAgentOptions { agents: DesktopItem[]; defaultAgent: string; templates: NewBotTemplate[] }
export interface BotImportDirectory extends DesktopItem { count: number; folders: DesktopItem[] }
export interface WorkspaceRepository extends DesktopItem { enabled: boolean }
export interface WorkspaceProject extends DesktopItem { folder: boolean }
export interface WorkspaceCreateInput {
  project: string; type: string; source: string; name: string; note: string; branchName: string; reuse: boolean; agent: string; setup: string
}
export interface WorkspaceAgentOptions { ssh: string; agents: DesktopItem[] }
export interface CreatedWorkspace { id: string; executionHost: string; warning: string }
export interface WorkspaceCreation {
  task?: TaskRow
  list(): Promise<WorkspaceProject[]>
  agents(project: string, connect?: boolean): Promise<WorkspaceAgentOptions>
  sources(project: string, type: string, query: string): Promise<DesktopItem[]>
  create(input: WorkspaceCreateInput, consent: (prompt: AutomationConsent) => Promise<string>, visible: () => boolean): Promise<CreatedWorkspace | null>
  dispose(): void
}
export interface TaskRow extends DesktopItem {
  provider: string; repoId: string; number: number; kind: string; workspaceId: string; url: string
  group?: string; groupTitle?: string
}
export interface TaskListOptions {
  filter: string; order: string; group: string; site?: string; view?: string; teamIds?: string[]; preset?: string; more?: boolean
  repositories?: WorkspaceRepository[]
}
export interface TaskListResult { rows: TaskRow[]; notice: string; hasMore: boolean }
export interface TaskProviderSites { sites: DesktopItem[]; selected: string }
export interface TaskProject extends DesktopItem { owner: string; ownerType: string; number: number; host: string }
export interface TaskProjectList { projects: TaskProject[]; notice: string }
export interface TaskProjectResolved { project: TaskProject; viewNumber: number }
export interface TaskProjectView { id: string; title: string; number: number; supported: boolean }
export interface TaskProjectSection { id: string; title: string; rows: DesktopItem[] }
export interface TaskProjectTable { query: string; url: string; sections: TaskProjectSection[] }
export interface TaskProjectComment extends DesktopItem { source: string; date: string }
export interface TaskProjectDiscussion { id: string; root: TaskProjectComment; resolved: boolean; replies: TaskProjectComment[] }
export interface TaskProjectDetail {
  title: string; url: string; body: string; discussion: TaskProjectDiscussion[]; commentCount: number
  canComment: boolean; canStartWorkspace: boolean; stateAction: string; showMerge: boolean; canMerge: boolean
}
export interface TaskProjectsSession {
  list(): Promise<TaskProjectList>
  resolve(input: string): Promise<TaskProjectResolved>
  views(project: TaskProject): Promise<TaskProjectView[]>
  table(project: TaskProject, view: string, query?: string): Promise<TaskProjectTable>
  detail(rowId: string): Promise<TaskProjectDetail>
  workspace(rowId: string): Promise<WorkspaceCreation>
  state(rowId: string, state: string): Promise<string>
  merge(rowId: string, method: string): Promise<string>
  comment(rowId: string, text: string): Promise<string>
}
export interface TaskComment extends DesktopItem { location?: string }
export interface TaskReviewJob extends DesktopItem { url: string }
export interface TaskReview {
  showMerge: boolean; canMerge: boolean; checkState: string; notice: string; jobs: TaskReviewJob[]
}
export interface TaskDetail {
  title: string; body: string; state: string; canWrite: boolean; statusChoices: DesktopItem[]; comments: TaskComment[]; labels: string[]; assignees: string[]
  children?: DesktopItem[]
  review?: TaskReview
}
export interface BotDestination { workspace: WorkspaceRow; sessionId: string; draft?: string }
export interface BotChatRow extends DesktopItem {
  workers: DesktopItem[]; foldable: boolean; moreRunning: number; earlier: number; stepped: boolean; unread: boolean; lastActiveAt: number; canDelete: boolean
}
export interface BotChatsView { rows: BotChatRow[]; more: number; searching: boolean }
export interface BotChatsSession {
  list(query: string): Promise<BotChatsView>
  expand(chatId: string, part: string): Promise<BotChatsView>
  open(chatId: string, workerId: string, showing: () => boolean): Promise<BotDestination>
  remove(chatId: string, showing: () => boolean): Promise<BotChatsView>
}
export interface BotActivitySession { items: BotItemsSession; chats: BotChatsSession }
export interface BotItemRow {
  uid: string; number: number; title: string; status: string; label: string; description: string; doneMeans: string
  closeNote: string; wait: string; question: string; chat: string; snoozedUntil: number
}
export interface BotItemActivityAnswer { index: number; question: string; answer: string }
export interface BotItemEvent extends DesktopItem { at: number; images: ChatImage[]; quote: string; answers: BotItemActivityAnswer[] }
export interface BotItemOption { index: number; title: string; detail: string; recommended: boolean }
export interface BotItemQuestion { index: number; title: string; multi: boolean; options: BotItemOption[] }
export interface BotItemSelection { index: number; picks: number[]; other: string }
export interface BotItemDetails {
  item: BotItemRow; events: BotItemEvent[]; statuses: DesktopItem[]; earlier: string; questionId: string; canCommentSeparately: boolean
  canAttach: boolean; questions: BotItemQuestion[]; answerDraft: string; selections: BotItemSelection[]
}
export interface BotItemsSession {
  list(cursor: string): Promise<{ items: BotItemRow[]; next: string; groups: DesktopItem[]; statuses: DesktopItem[] }>
  show(uid: string, before: string): Promise<BotItemDetails>
  saveAnswerDraft(uid: string, questionId: string, text: string, selections: BotItemSelection[]): void
  skillQuery(text: string, caret: number): string | null
  skills(uid: string, text: string, caret: number): Promise<DesktopItem[]>
  pickSkill(uid: string, text: string, caret: number, id: string): { draft: string; caret: number }
  comment(uid: string, text: string, questionId?: string, images?: string[]): Promise<void>
  answer(uid: string, questionId: string, selections: BotItemSelection[], images: string[]): Promise<void>
  attach(uid: string): Promise<ChatAttachment | null>
  removeAttachment(id: string): void
  clearAttachments(): void
  readImage(uid: string, path: string): Promise<string>
  status(uid: string, status: string, note: string): Promise<void>
  move(uids: string[], status: string, note: string): Promise<void>
  snooze(uid: string, until: number | null): Promise<void>
  chat(uid: string): Promise<BotDestination>
}
export interface BotDraftDestination extends BotDestination { draft: string }
export interface BotNotifications { needsPermission: boolean; taskComplete: boolean; couldNotFinish: boolean }
export interface BotSettingsView { name: string; folder: string; agent: string; agentId: string; active: boolean; avatar: string; permission: string; notifications: BotNotifications; google: boolean; github: boolean; linear: DesktopItem[]; warning?: string }
export interface BotModelOptions {
  agents: DesktopItem[]; models: DesktopItem[]; efforts: DesktopItem[]; model: string; effort: string; hasOverride: boolean; notice: string
}
export interface BotGoogleView { accounts: DesktopItem[]; defaultAccount: string; allowed: boolean; canEnable: boolean; configured: boolean; askers: string[] }
export interface BotConnectorBrowserPage { workspace: WorkspaceRow; tab: SessionTab }
export interface BotAutomation extends DesktopItem { scheduled: boolean; wait: boolean; events: string[] }
export interface BotAutomationEdit {
  name: string; prompt: string; rrule: string; eventsOnly: boolean; runsIn: string
  botId: string; agent: string; resultKind: string; resultPlace: string; letBotReact: boolean
}
export interface BotAutomationTargetChoice { id: string; title: string; slack: boolean; linear: boolean }
export interface BotAutomationEditor {
  draft: BotAutomationEdit; canThread: boolean; hasEvents: boolean
  savedChatTitle: string; bots: BotAutomationTargetChoice[]; agents: DesktopItem[]
  save(input: BotAutomationEdit): Promise<void>
}
export interface BotLinearRow extends DesktopItem { installed: boolean; account: string; attached: boolean; defaultBot: string; people: DesktopItem[] }
export interface BotLinearView { rows: BotLinearRow[]; installUrl: string }
export interface BotLinearSignIn { bot: BotSettingsView; view: BotLinearView; workspaceId: string; enabled: boolean }
export interface BotGitHubAccount extends DesktopItem { installations: string[]; defaultBot: string }
export interface BotGitHubOrg extends DesktopItem { repositories: string[]; people: DesktopItem[] }
export interface BotGitHubView { enabled: boolean; installUrl: string; ghSignedOut: boolean; accounts: BotGitHubAccount[]; orgs: BotGitHubOrg[] }
export interface BotGitHubSignIn { bot: BotSettingsView; view: BotGitHubView; enabled: boolean }
export interface BotWebhook extends DesktopItem {
  state: string; lastAt: number; pending: number; online: boolean; adapter: string; keyGeneration: number; deletesAutomation: boolean; filters: string; picks: string[]
}
export interface BotWebhookCall extends DesktopItem { at: number }
export interface BotSettingsSession {
  load(): Promise<BotSettingsView>
  modelOptions(): Promise<BotModelOptions>
  webhooks(): Promise<BotWebhook[]>
  webhookCalls(hookId: string): Promise<BotWebhookCall[]>
  webhookAction(hookId: string, action: string, state: string, deletesAutomation: boolean): Promise<string>
  copyWebhookKey(hookId: string, generation: number, what: string, current: () => boolean): Promise<boolean>
  rotateWebhookKey(hookId: string, generation: number, stopNow: boolean): Promise<void>
  setWebhookSecret(hookId: string, generation: number, adapter: string, secret: string | null): Promise<string>
  webhookDraft(hookId: string): Promise<BotDestination>
  linear(): Promise<BotLinearView>
  linearDefaults(workspaceId: string): Promise<DesktopItem[]>
  updateLinear(action: string, workspaceId: string, nextBotId?: string): Promise<BotSettingsView>
  connectLinear(switchAccount: boolean, showPage: (page: BotConnectorBrowserPage) => void): Promise<BotLinearSignIn | null>
  github(): Promise<BotGitHubView>
  githubDefaults(userId: string): Promise<DesktopItem[]>
  updateGitHub(action: string, targetId: string, nextBotId?: string): Promise<BotSettingsView>
  connectGitHub(switchAccount: boolean, showPage: (page: BotConnectorBrowserPage) => void): Promise<BotGitHubSignIn | null>
  removeConnectorPerson(provider: string, workspaceId: string, personId: string): Promise<BotSettingsView>
  cancelConnector(cancelOnHost: boolean): void
  google(check?: boolean): Promise<BotGoogleView>
  connectGoogle(account: string, showPage: (page: BotConnectorBrowserPage) => void): Promise<BotDestination | null>
  cancelGoogle(): void
  importGoogle(current: () => boolean): Promise<boolean>
  disconnectGoogle(account: string, revoke: boolean): Promise<string>
  updateGoogle(action: string, value: string): Promise<void>
  change(action: string, value: string): Promise<BotSettingsView>
  reset(): Promise<BotDestination>
  remove(name: string): Promise<void>
  automations(): Promise<BotAutomation[]>
  automation(id: string, action: string, enabled?: boolean): Promise<void>
  automationRuns(id: string): Promise<HomeAutomationRun[]>
  automationEditor(id: string): Promise<BotAutomationEditor>
  automationDraft(id: string, action?: string): Promise<BotDraftDestination>
  automationRun(id: string, runId: string): Promise<HomeAutomationRun | null>
}
export interface BotGroupRow extends DesktopItem {
  revision: number; bots: string[]; remoteMembers: DesktopItem[]; reply: string; defaultBot: string
}
export interface BotOrderRow extends DesktopItem { rank: number | null }
export interface BotGroupList { rooms: BotGroupRow[]; bots: DesktopItem[]; order: BotOrderRow[] }
export interface BotGroupEdit { id: string; revision: number; name: string; bots: string[] }
export interface BotGroupManager {
  load(): Promise<BotGroupList>
  reorder(shown: BotOrderRow[], moved: string[]): Promise<BotGroupList>
  save(input: BotGroupEdit): Promise<BotGroupRow>
  reply(id: string, revision: number, kind: string, botId: string): Promise<BotGroupRow>
  remove(id: string): Promise<void>
  dispose(): void
}
export interface BotGroupTurn {
  id: string; botId: string; name: string; status: string; error: string; startedAt: number; at: number
  canStop: boolean; canReply: boolean; rows: ChatRow[]; answer: ChatRow[]; foldedAnswer: ChatRow[]
}
export interface BotGroupRemote extends DesktopItem { status: string; shortened: boolean }
export interface BotGroupMessage extends DesktopItem { images: ChatImage[]; owner: boolean; at: number; turns: BotGroupTurn[]; remote: BotGroupRemote[] }
export interface BotGroupPrompt { sessionId: string; name: string; prompt: ChatPrompt }
export interface BotGroupSnapshot {
  name: string; messages: BotGroupMessage[]; threads: DesktopItem[]; hasOlder: boolean; canAttach: boolean; prompts: BotGroupPrompt[]
}
export function insertGroupMention(draft: string, caret: number, name: string): { draft: string; caret: number }
export interface BotGroupSession {
  replyDraft(botId: string, draft: string): string
  approve(sessionId: string, itemId: string, revision: number, optionId: string): Promise<void>
  answer(sessionId: string, itemId: string, revision: number, answers: ChatAnswer[]): Promise<void>
  cancelPrompt(sessionId: string, itemId: string, revision: number, kind: string): Promise<void>
  mentions(draft: string, caret: number): DesktopItem[]
  audience(draft: string): string
  attach(): Promise<ChatAttachment | null>
  remove(id: string): void
  readImage(path: string): Promise<string>
  send(text: string, images: string[]): Promise<void>
  older(): Promise<void>
  stop(operationId?: string): Promise<void>
  newThread(): Promise<string>
  dispose(): void
}
export interface AutomationDraft {
  name: string; prompt: string; enabled: boolean; agentId: string; surface?: string
  setupId: string; workspaceId: string; workspaceMode: string; rrule: string; timezone: string; baseBranch: string
  setupDecision: string; setupDecisionEdited?: boolean; reuseSession: boolean; extraAgentArgs: string
  precheckCommand: string; precheckTimeout: string; grace: string
}
export interface AutomationSetup extends DesktopItem { folder: boolean }
export interface AutomationConsent { repo: string; script: string; versionOnly: boolean }
export interface AutomationSave { id: string; notice: string; pending: boolean }
export interface AutomationEditor {
  draft: AutomationDraft; pending: boolean; inventoryError: string; setups: AutomationSetup[]
  workspaces(setupId: string): DesktopItem[]
  agents(setupId: string, workspaceId: string): Promise<DesktopItem[]>
  changed(draft: AutomationDraft): boolean
  save(draft: AutomationDraft, consent: (prompt: AutomationConsent) => Promise<string>): Promise<AutomationSave>
  dispose(): void
}
export interface HomeAutomationRun extends DesktopItem {
  at: number
  status: string
}

export interface HomeAutomationsSnapshot {
  rows: DesktopItem[]
  runs: HomeAutomationRun[]
  runsUnavailable: boolean
}

export interface HomeAutomationSession {
  home(): Promise<HomeAutomationsSnapshot>
  setHomeEnabled(id: string, enabled: boolean): Promise<boolean>
}

export interface AutomationSession {
  hosts(): Promise<DesktopItem[]>
  list(host: string): Promise<DesktopItem[]>
  runs(host: string, id: string): Promise<DesktopItem[]>
  editor(host: string, id: string): Promise<AutomationEditor>
  run(host: string, id: string): Promise<void>
  remove(host: string, id: string): Promise<void>
}

export interface BrowserProfile { id: string; label: string }
export interface NewTabAgent { id: string; title: string; cliOnly: boolean; defaultChat?: boolean }
export interface NewTabOptions {
  agents: NewTabAgent[]
  mode: string
  showMode: boolean
  agentError: string
  browser: boolean
  profiles: BrowserProfile[]
  markdown: boolean
  shells: DesktopItem[]
  botId: string
  botName: string
}
export interface BrowserDialog { kind: string; message: string; origin: string; value: string }
export interface BrowserCertificate { challengeId: string; browserPageId: string; origin: string; error: string; canProceed: boolean }
export interface BrowserPrompt { requestId: string; kind: string; origin: string; message: string; canAllow: boolean }
export interface BrowserZoom { scale: number; offsetX: number; offsetY: number }
export interface BrowserFeatures { certificateTrust: boolean; stop: boolean; hardReload: boolean; pagePrompts: boolean }
export interface BrowserCallbacks {
  frame: (pixels: image.PixelMap) => void; page: (url: string) => void; dialog: (dialog: BrowserDialog | null) => void
  prompt: (prompt: BrowserPrompt | null) => void; status: (message: string) => void
  features: (features: BrowserFeatures) => void; zoom: (zoom: BrowserZoom) => void; error: (reason: string) => void
}
export interface BrowserSession {
  navigate(url: string): Promise<void>
  back(): Promise<void>
  forward(): Promise<void>
  reload(hard?: boolean): Promise<void>
  stop(): Promise<void>
  insert(text: string): Promise<void>
  key(key: string): Promise<void>
  answer(accepted: boolean, value: string): Promise<void>
  respond(requestId: string, allow: boolean, username: string, password: string): Promise<void>
  certificate(challengeId: string): Promise<void>
  viewport(width: number, height: number): void
  pinch(ax: number, ay: number, bx: number, by: number, start: boolean): void
  resetZoom(): void
  tap(x: number, y: number, button: string): Promise<void>
  scroll(x: number, y: number, dx: number, dy: number): void
  dispose(): void
}

export interface VoiceSettings {
  voice(): Promise<VoiceSetup>
  setVoiceEnabled(enabled: boolean): Promise<void>
  setVoiceMode(mode: string): Promise<void>
  voiceModel(operation: string, modelId: string): Promise<void>
}
export interface DesktopConnection extends VoiceSettings {
  supportsMcpServers(): Promise<boolean>
  workspaces(): Promise<WorkspaceCatalog>
  workspaceSections(search: string, collapsedGroups: string[], botHomeIds: string[]): WorkspaceSection[]
  setWorkspaceView(field: string, value: string, ids?: string[]): Promise<void>
  setWorkspaceCollapsed(key: string, collapsed: boolean): Promise<string[]>
  workspaceRemoval(row: WorkspaceRow): Promise<WorkspaceRemoval>
  sleepWorkspace(row: WorkspaceRow): Promise<void>
  supportsAgentHistory(workspace: WorkspaceRow): Promise<boolean>
  supportsHistoryHandoff(workspace: WorkspaceRow): Promise<boolean>
  agentHistory(workspace: WorkspaceRow): AgentHistorySession
  workspaceNotificationMute(row: WorkspaceRow): Promise<boolean | null>
  setWorkspaceNotificationMute(row: WorkspaceRow, muted: boolean): Promise<void>
  openBotHome(executionHost: string, botId: string, previousSessionId: string): Promise<string>
  botComputers(): Promise<DesktopItem[]>
  botAgentOptions(executionHost: string): Promise<BotAgentOptions>
  shuffleBotMascot(current: string): string
  botImportChoices(executionHost: string): Promise<DesktopItem[]>
  continueBotImport(executionHost: string, id: string): Promise<BotDraftDestination>
  botExportPrompt(): string
  botImportDirectory(executionHost: string, id: string): Promise<BotImportDirectory>
  createBot(executionHost: string, name: string, purpose: string, agent: string, mascot: string, templateId?: string,
    importId?: string, exportReply?: string): Promise<BotDestination>
  renameWorkspace(row: WorkspaceRow, displayName: string): Promise<void>
  setWorkspacePinned(row: WorkspaceRow, isPinned: boolean): Promise<void>
  setWorkspaceUnread(row: WorkspaceRow, isUnread: boolean): Promise<void>
  setWorkspaceStatus(row: WorkspaceRow, workspaceStatus: string): Promise<void>
  overview(): Promise<HomeHostOverview>
  repositories(): Promise<WorkspaceRepository[]>
  tasks(provider: string, repoId: string, search: string, options?: TaskListOptions): Promise<TaskListResult>
  jiraSites(): Promise<TaskProviderSites>
  linearWorkspaces(): Promise<TaskProviderSites>
  linearTeams(workspaceId: string): Promise<DesktopItem[]>
  taskProjects(): TaskProjectsSession
  taskDetail(task: TaskRow, reload?: boolean): Promise<TaskDetail>
  taskWorkspace(task: TaskRow): WorkspaceCreation
  linearChild(task: TaskRow, childId: string): TaskRow
  taskTeams(): Promise<DesktopItem[]>
  createTask(provider: string, repoId: string, team: string, title: string, body: string): Promise<string>
  changeTask(task: TaskRow, action: string, value: string, body: string): Promise<string>
  workspaceCreation(): WorkspaceCreation
  tabs(workspace: WorkspaceRow): Promise<SessionTab[]>
  cachedChatTabs(workspace: WorkspaceRow): Promise<SessionTab[]>
  cachedWorkspaces(): Promise<WorkspaceRow[]>
  watchTabs(workspace: WorkspaceRow, publish: (tabs: SessionTab[]) => void, report: (reason: string) => void): () => void
  newTabOptions(workspace: WorkspaceRow): Promise<NewTabOptions>
  saveNewTabAgentMode(mode: string): Promise<void>
  newBotTab(workspace: WorkspaceRow, botId: string, action: string, agent: string): Promise<string>
  newAgent(workspace: WorkspaceRow, afterTabId: string, agent: string, chat?: boolean): Promise<{ target: string; notice: string }>
  newTerminal(workspace: WorkspaceRow, afterTabId: string, shell?: string): Promise<SessionTab>
  newMarkdownNote(workspace: WorkspaceRow): Promise<string>
  quickCommands(workspace: WorkspaceRow): QuickCommands
  closeTab(workspace: WorkspaceRow, tab: SessionTab): Promise<void>
  renameTerminal(workspace: WorkspaceRow, tab: SessionTab, name: string): Promise<void>
  terminalChatAvailable(workspace: WorkspaceRow, tab: SessionTab): Promise<boolean>
  continueTerminalChat(workspace: WorkspaceRow, tab: SessionTab, showing: () => boolean): Promise<string>
  terminal(workspace: WorkspaceRow, tab: SessionTab, cols: number, rows: number,
    publish: (revision: number) => void): TerminalSession
  terminalChatViews(workspace: WorkspaceRow): Promise<TerminalChatViews>
  setTerminalChatView(workspace: WorkspaceRow, tabId: string, view: string): Promise<void>
  terminalTranscript(workspace: WorkspaceRow, tab: SessionTab, publish: (snapshot: ChatSnapshot) => void,
    report: (reason: string) => void): TerminalTranscriptSession
  chat(workspace: WorkspaceRow, tab: SessionTab, publish: (snapshot: ChatSnapshot) => void,
    report: (reason: string) => void): ChatSession
  newBrowser(workspace: WorkspaceRow, url: string, profileId: string): Promise<string>
  browser(workspace: WorkspaceRow, tab: SessionTab, width: number, height: number, density: number, mode: string,
    callbacks: BrowserCallbacks): BrowserSession
  directory(workspace: WorkspaceRow, path: string, after?: FileEntry): Promise<DirectoryPage>
  searchFiles(workspace: WorkspaceRow, query: string): Promise<FileSearchResult[]>
  watchFileStatus(workspace: WorkspaceRow, refresh: () => void): () => void
  fileDecorations(workspace: WorkspaceRow, rows: FileEntry[]): Promise<FileDecoration[]>
  openFileTab(workspace: WorkspaceRow, path: string): Promise<SessionTab | null>
  file(workspace: WorkspaceRow, path: string, tab?: SessionTab, target?: ChatFileTarget): Promise<FilePreview>
  saveFile(workspace: WorkspaceRow, tab: SessionTab, content: string, version: string): Promise<FilePreview>
  mediaType(path: string): string
  media(workspace: WorkspaceRow, path: string, action: string, mimeType?: string): Promise<void>
  cancelMedia(): Promise<void>
  canUploadFiles(workspace: WorkspaceRow): Promise<boolean>
  pickFilesToUpload(): Promise<PickedUploadFile[]>
  uploadPickedFile(workspace: WorkspaceRow, uploadId: string, parent: string, keepBoth: boolean, onProgress?: (sentBytes: number) => void): Promise<FileUploadOutcome>
  releasePickedFile(uploadId: string): Promise<void>
  git(workspace: WorkspaceRow): Promise<GitSnapshot>
  localBranches(workspace: WorkspaceRow): Promise<DesktopItem[]>
  checkoutBranch(workspace: WorkspaceRow, snapshot: GitSnapshot, branch: string): Promise<void>
  gitConflict(workspace: WorkspaceRow, snapshot: GitSnapshot, action: string, entry?: GitEntry): Promise<string>
  branchChanges(workspace: WorkspaceRow, upstreamName?: string): Promise<GitBranchChanges | null>
  branchDiff(workspace: WorkspaceRow, comparison: GitBranchChanges, entry: GitEntry): Promise<string>
  pullRequest(workspace: WorkspaceRow): PullRequestSession
  stage(workspace: WorkspaceRow, entry: GitEntry): Promise<void>
  discard(workspace: WorkspaceRow, snapshot: GitSnapshot, entry: GitEntry): Promise<string>
  bulkStage(workspace: WorkspaceRow, snapshot: GitSnapshot, stage: boolean): Promise<void>
  commit(workspace: WorkspaceRow, message: string): Promise<void>
  canGenerateCommitMessage(workspace: WorkspaceRow): Promise<boolean>
  generateCommitMessage(workspace: WorkspaceRow): Promise<string>
  cancelCommitMessage(workspace: WorkspaceRow): Promise<void>
  syncGit(workspace: WorkspaceRow, action: boolean | string): Promise<void>
  diff(workspace: WorkspaceRow, entry: GitEntry): Promise<string>
  reviewCreate(workspace: WorkspaceRow): ReviewCreateSession
  history(workspace: WorkspaceRow): GitHistorySession
  catalog(kind: string): Promise<DesktopItem[]>
  botGroups(): BotGroupManager
  botSettings(id: string): BotSettingsSession
  botItems(id: string): BotItemsSession
  botChats(id: string): BotChatsSession
  botActivity(workspace: WorkspaceRow): Promise<BotActivitySession>
  group(id: string, thread: string, publish: (snapshot: BotGroupSnapshot) => void, report: (message: string) => void): BotGroupSession
  openBot(id: string): Promise<BotDestination>
  toggleBot(id: string, enabled: boolean): Promise<void>
  accounts(publish: (view: AccountsView) => void): AccountsSession
  mcp(): McpSession
  automations(): AutomationSession
  retry(): void
  viewing(worktreeId: string): void
  terminalFit(): Promise<number | null>
  setTerminalFit(ms: number | null): Promise<number | null>
  hostUpdate(action: string): Promise<HostUpdateStatus>
  setForeground(active: boolean): void
  dispose(): void
}

export interface VoiceModel {
  id: string
  label?: string
  provider?: string
  status?: string
}

export interface VoiceSetup {
  enabled?: boolean
  dictationMode?: string
  dictationHoldToRecord?: boolean
  selectedModelId?: string
  models: VoiceModel[]
}

export interface NetworkSummary {
  type: string
  isConnected: boolean
  ip: string
}

export interface TerminalFont {
  font: string
  lineHeight: number
  weight: number
}

export interface ChatText {
  size: number
  font: string
  lineSpacing: string
}

export interface NotificationDelivery {
  onlyWhenDesktopAway: boolean
  onlyWhenAgentNeedsInput: boolean
  sound: boolean
  suppressWhileViewing: boolean
}

export interface TerminalKey {
  id: string; label: string; bytes: string; enter: boolean; visible: boolean; custom: boolean; repeatable?: boolean
}
export interface TerminalSmartKey { id: string; label: string; combo: string; writes: string[]; primary: boolean }
export const AGENT_SMART_KEY_STEP_MS: number
export interface TerminalKeyRepeat {
  start(key: TerminalKey, send: (key: TerminalKey) => Promise<boolean>): void
  cancel(): void
}
export function createTerminalAccessoryRepeatController(): TerminalKeyRepeat
export const TERMINAL_ACCESSORY_REPEAT_DELAY_MS: number
export interface TerminalSpecialKey { id: string; label: string }
export const terminalSpecialKeys: TerminalSpecialKey[]

export function terminalPaneDirection(frame: { width: number; height: number }, layout: string): string
export function windowFitsSideBySide(width: number): boolean
export interface LanguageOption { value: string; label: string }
export interface MobileSettings {
  terminalFontFace: string
  locales: LanguageOption[]
  echoMode: string
  echoStyle: string
  compactFolders: boolean
  appearance: string
  usageDisplay: string
  language: string
  terminalSize: number
  terminalKeys: TerminalKey[]
  smartRail: boolean
  terminalFont: TerminalFont
  split: string
  browser: string
  chat: ChatText
  chatCustom?: boolean
  defaultSessionView: string
  dictationEngine?: string
  nativeSpeechAvailable?: boolean
  notifications: boolean
  delivery: NotificationDelivery
}

export interface NotificationDestination {
  hostId: string
  worktreeId: string
  worktreeKey?: string
  botId?: string
  executionHost: string
  paneKey: string
  groupId: string
}

export interface PairingAttempt {
  result: Promise<string>
  cancel(): void
}

export function startMobile(context: common.UIAbilityContext, progress?: (step: string) => void): Promise<void>
export function markdownBlocks(source: string, chat: boolean, visualEnabled?: boolean, fileExists?: (location: string) => boolean): MarkdownBlock[]
export const desktopVersion: string
export const desktopRevision: string
export function pairedHosts(): Promise<PairedHost[]>
export function pairCodeValid(code: string): boolean
export function startPairCode(code: string, report?: (status: string) => void): PairingAttempt
export function watchHomeFeed(publish: (view: HomeHostOverview) => void, usage: (view: HomeUsageView) => void, bots: (view: HomeBotsView) => void, paused?: string[]): HomeFeedSession
export function homeUsageResetLabel(at: number, now: number): string
export function editHost(id: string, name: string, endpoint: string): Promise<void>
export function removePairedHost(id: string): Promise<void>
export function openDesktop(context: common.UIAbilityContext, hostId: string, callbacks: DesktopCallbacks): Promise<DesktopConnection>
export function openDeviceLink(context: common.UIAbilityContext, url: string): Promise<boolean>
export function visibleExternalLink(url: string): string | null
export function setAppForeground(active: boolean): void
export function readSettings(): Promise<MobileSettings>
export function saveSetting(context: common.UIAbilityContext, key: string, value: string): Promise<void>
export function settingsLocale(value: string): string
export function readNotificationPermission(): Promise<boolean>
export interface PendingCleanup { ids: string[]; storageUnreadable: boolean }
export interface CleanupResult { remainingIds: string[]; storageUnreadable: boolean }
export function loadPendingHostCredentialCleanup(): Promise<PendingCleanup>
export function retryPendingHostCredentialCleanup(): Promise<CleanupResult>
export function subscribePendingHostCredentialCleanup(listener: () => void): () => void
export function sendTestNotification(): Promise<boolean>
export function checkHarmonyUpdate(installed: string): Promise<string>
export function openNotificationSettings(context: common.UIAbilityContext): Promise<void>
export function readNetworkSummary(): Promise<NetworkSummary>
export function readConnectionLog(id: string): Promise<string>
export function readNotificationLink(value: string): NotificationDestination | null
