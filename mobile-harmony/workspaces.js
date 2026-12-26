import { prepareWorkspaceRemoval } from './workspace-removal.js'
import util from '@ohos.util'
import { mobileFileMediaMime } from 'orca-upstream/mobile/src/files/media/mobile-file-media'
import { openMcp } from './mcp.js'
import { openReviewCreate } from './review-create.js'
import { appendMobileGitHistoryPage, fetchMobileGitHistory, toMobileCommitRow } from 'orca-upstream/mobile/src/source-control/history/mobile-git-history'
import { openTerminal } from './terminal.js'
import { canContinueTerminalChat, continueTerminalChat } from './terminal-chat.js'
import { openTerminalTranscript } from './terminal-transcript.js'
import { isMobileFolderNativeChatReadable, resolveMobileNativeChat, withRememberedNativeChatIdentity } from 'orca-upstream/mobile/src/session/native-chat/conversation/mobile-native-chat-eligibility'
import { isNativeChatTranscriptLocalReadable } from 'orca-upstream/src/shared/native-chat/transcript/messages/native-chat-transcript-readability'
import { resumeFolderWorkspaceListRead } from 'orca-upstream/mobile/src/agent-history/mobile-agent-history-operations'
import { terminalSmartKeys } from './terminal-shortcuts.js'
import { openQuickCommands } from './quick-commands.js'
import { loadBotModelChoices } from './bot-models.js'
import { createStructuredChat } from './chat.js'
import { normalizeBrowserUrl, openBrowser } from './browser.js'
import { openTasks } from './tasks.js'
import { openTaskProjects } from './task-projects.js'
import { openPullRequest } from './pull-requests.js'
import { openAutomations } from './automations.js'
import { openWorkspaceCreation } from './workspace-creation.js'
import { manageBotGroups, openBotGroup } from './bot-groups.js'
import { randomUUID } from './platform/crypto.js'
import { worktreeCatalogRead } from 'orca-upstream/mobile/src/worktree/catalog/worktree-catalog-operations'
import { sessionTabClose, sessionTabCreateTerminal } from 'orca-upstream/mobile/src/session/tabs/mobile-session-tab-write-operations'
import { sessionTabsListRead } from 'orca-upstream/mobile/src/session/tabs/mobile-session-tab-read-operations'
import { sessionTerminalRename } from 'orca-upstream/mobile/src/terminal/session/mobile-session-terminal-operations'
import { requestMobileSessionTerminalCreate } from 'orca-upstream/mobile/src/terminal/session/creation/mobile-session-terminal-create-request'
import { sessionTabPaneKey } from 'orca-upstream/src/shared/remote-runtime/session-graph/session-tab-pane-key'
import { createSessionTabsTabDeltaDecoder } from 'orca-upstream/src/shared/remote-runtime/session-graph/session-tabs-tab-delta'
import { fileDirectoryRead, legacyFileListRead } from 'orca-upstream/mobile/src/files/explorer/mobile-file-explorer-operations'
import { directoryCacheFromFileList } from 'orca-upstream/mobile/src/files/explorer/file-list-fallback'
import { isMobileMethodUnavailableError } from 'orca-upstream/mobile/src/transport/rpc/mobile-method-unavailable'
import { nativeChatFileSearchRead, nativeChatFileInventoryRead } from 'orca-upstream/mobile/src/files/explorer/native-chat-file-search-operations'
import { DIRECTORY_PAGE_SIZE, flattenDirectoryCache, isMarkdownPath } from 'orca-upstream/mobile/src/files/explorer/file-tree'
import { listedPathMatches, searchResultRows } from 'orca-upstream/mobile/src/files/explorer/file-search-rows'
import { classifyMobileArtifact } from 'orca-upstream/mobile/src/files/preview/mobile-artifact-kind'

function canPreviewMobileFileRow(item) {
  return item.kind === 'text' || classifyMobileArtifact(item.relativePath) === 'image' || mobileFileMediaMime(item.relativePath) !== null
}
import { buildFolderStatusMap, buildIgnoredSet, buildStatusMap, getPathDecoration, shouldShowIgnoredDecoration } from 'orca-upstream/src/shared/git/status/git-path-decoration'
import { STATUS_LABELS } from 'orca-upstream/src/shared/git/status/git-status-labels'
import { getRepoIdFromWorktreeId, worktreeIdsEqual } from 'orca-upstream/src/shared/worktree/id'
import { subscribeRuntimeClientEvents } from 'orca-upstream/mobile/src/transport/runtime-client-event-subscription'
import { withFolderPaths } from 'orca-upstream/src/shared/quick-open/quick-open-folder-paths'
import { getPreparedQuickOpenFiles, rankQuickOpenFiles } from 'orca-upstream/src/shared/quick-open/quick-open-path-search'
import { filePreviewTextRead, filePreviewImageRead } from 'orca-upstream/mobile/src/files/preview/mobile-file-preview-operations'
import { createMobileFilePreviewRequest, loadMobileFilePreview } from 'orca-upstream/mobile/src/files/preview/mobile-file-preview-request'
import { isSvgFilePath } from 'orca-upstream/src/shared/file-preview/svg-document'
import { markdownTabRead, markdownTabSave, sessionMarkdownNoteCreate } from 'orca-upstream/mobile/src/files/session-documents/mobile-markdown-tab-operations'
import { sourceFileOpenRun } from 'orca-upstream/mobile/src/files/session-documents/mobile-source-file-open-operations'
import { captureMobileFileMutationOwnership } from 'orca-upstream/mobile/src/files/mutation-ownership/mobile-file-mutation-ownership'
import { isFileExistsErrorMessage } from 'orca-upstream/mobile/src/files/mutation-ownership/file-exists-error'
import { STAGED_FILE_UPLOAD_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/file-write/staged-file-save'
import { FILE_MUTATION_OWNERSHIP_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/file-access/files-runtime-capabilities'
import { firstFreeCopyName, uploadStagedFile, uploadStagedFileAsCopy, UploadUnconfirmedError } from 'orca-upstream/mobile/src/files/explorer/mobile-file-explorer-upload'
import { childPathOf } from 'orca-upstream/mobile/src/files/explorer/mobile-file-explorer-mutations'
import { BRIDGE_MEDIA_MAX_LIVE_HANDLES } from 'orca-upstream/mobile/src/mobile-web-shell/bridge/native-capabilities/bridge-media-verbs'
import { MOBILE_PICKED_FILE_MAX_BYTES } from 'orca-upstream/mobile/src/platform/media-picking/media-picker-contract'
import { shouldForcePushWithLeaseForUpstream } from 'orca-upstream/src/shared/git/remotes/git-upstream-status'
import { fileTapOpenRun } from 'orca-upstream/mobile/src/files/session-documents/mobile-file-tap-operations'
import { shouldReadMarkdownFromDiskAfterReadTabFailure } from 'orca-upstream/mobile/src/files/session-documents/mobile-markdown-disk-fallback'
import { gitStatusHostPayloadRead, gitCommitCompareRead, gitRemoteCommitUrlRead } from 'orca-upstream/mobile/src/source-control/git/mobile-git-read-operations'
import { gitBulkStageRun, gitCommitRun, gitFastForwardRun, gitPushRun } from 'orca-upstream/mobile/src/source-control/git/mobile-git-mutation-operations'
import { reviewGitBulkUnstage, reviewGitDiscard, reviewGitStage, reviewGitUnstage } from 'orca-upstream/mobile/src/source-control/review/diff-actions/mobile-diff-review-git-operations'
import { reviewBranchFileDiffRead, reviewCommitFileDiffRead, reviewFileDiffRead } from 'orca-upstream/mobile/src/source-control/review/diff-loading/mobile-diff-review-operations'
import { readBranchCompareOutcome } from 'orca-upstream/mobile/src/source-control/branches/mobile-branch-compare-outcome'
import { canOpenMobileBranchCompareDiff } from 'orca-upstream/mobile/src/source-control/branches/mobile-branch-compare'
import { compareDirEntries, compareFileNames } from 'orca-upstream/src/shared/file-listing/file-name-sort'
import { sourceControlSettingsRead } from 'orca-upstream/mobile/src/source-control/settings/mobile-source-control-settings-operations'
import { canDiscardStatusEntry, canStageStatusEntry, canUnstageStatusEntry, getConflictResolutions } from 'orca-upstream/src/shared/source-control/listing/source-control-entry-actions'
import { getStageAllPaths, getUnstageAllPaths } from 'orca-upstream/src/shared/source-control/listing/source-control-discard-all-sequence'
import { requireGitStageWorktreeScopeReceipt } from 'orca-upstream/src/shared/git/paths/git-stage-worktree-scope'
import { cancelMobileCommitMessage, requestMobileCommitMessage } from 'orca-upstream/mobile/src/source-control/commits/mobile-commit-message-ai'
import { isMobileGitUnavailableReply } from 'orca-upstream/mobile/src/source-control/changes/mobile-git-status'
import { isRpcDeliveryUnknown } from 'orca-upstream/mobile/src/transport/rpc/rpc-delivery-ambiguity'
import { buildMobileDiffLines } from 'orca-upstream/mobile/src/source-control/review/diff-state/mobile-diff-lines'
import { botsListRead } from 'orca-upstream/mobile/src/bots/host-bots-operations'
import { botHomeWorktreeId } from 'orca-upstream/mobile/src/bots/host-bots-read'
import { botLaunchFromChoices, botLaunchWithPicks } from 'orca-upstream/src/shared/bots/bot-launch'
import { botAskerKeys, botOtherAskers } from 'orca-upstream/src/shared/google/google-who-can-ask-warning'
import { googleBotSet, googleClientImport, googleDefaultSet, googleDisconnect, googleSetupStart, linearSetDefaultBot, linearUnlink, gitHubSetDefaultBot, gitHubUnlink } from 'orca-upstream/mobile/src/bots/connectors/bot-connector-account-operations'
import { gitHubStateRead, linearStateRead } from 'orca-upstream/mobile/src/bots/connectors/bot-connector-people-operations'
import { gitHubLinkedAccounts } from 'orca-upstream/src/shared/connector-bot-github-contract'
import { GOOGLE_CLIENT_FILE_MAX_BYTES } from 'orca-upstream/src/shared/google/google-client-config'
import { beginConnect, beginGoogle, CANCELLED, pause, RETRY_MS, TRIP_MS } from 'orca-upstream/mobile/src/bots/connectors/connect-host-trip'
import { googleSetupAnswer, googleStatusRead, webhookKeyReveal } from 'orca-upstream/mobile/src/session/native-chat/transcript/bot-cards/mobile-bot-card-operations'
import { webhooksListRead, webhookCallsRead, webhookDelete, webhookPause, webhookRotate, webhookSample, webhookSecretSet } from 'orca-upstream/mobile/src/bots/webhooks/mobile-webhook-operations'
import { WEBHOOK_ADAPTERS } from 'orca-upstream/src/shared/connector-webhook-contract'
import { botActivityRead, botCreate, botDelete, botHomeChatReset, botSessionStart, botUpdate, memberRemoval } from 'orca-upstream/mobile/src/bots/bot-sheet-operations'
import { automationRunNow, automationSetEnabled } from 'orca-upstream/mobile/src/bots/bot-automation-operations'
import { automationDeleteWrite, automationListRead, automationRunRead, automationRunsRead, automationShowRead, automationUpdateWrite } from 'orca-upstream/mobile/src/automations/automation-operations'
import { botAutomationDraft, botAutomationUpdates } from 'orca-upstream/mobile/src/automations/bot-automation-edit-draft'
import { botEventsHaveThreads, botResultsToChoice, botResultsToOf, missingBotResultsPlace, withBotResultsPlace } from 'orca-upstream/src/shared/automations/bot-automation-target-edit'
import { botResultsPlace } from 'orca-upstream/src/shared/automation-bot-target'
import { toAutomationOwnerPrecondition } from 'orca-upstream/src/shared/automations/ownership/automation-owner-precondition'
import { isRunnableAutomationSchedule } from 'orca-upstream/src/shared/automations/scheduling/automation-schedule-parsing'
import { automationRunErrorText, automationRunStatusLabel } from 'orca-upstream/mobile/src/automations/automation-run-presentation'
import { hasAutomationSchedule } from 'orca-upstream/src/shared/automation-event-triggers'
import { readNewBotAgentChoices } from 'orca-upstream/mobile/src/bots/new-bot-host-reads'
import { automationWhenText, automationWontFireNote, botAgentLabel, eventLabel } from 'orca-upstream/mobile/src/bots/mobile-bot-sheet-copy'
import { BOTS_CREATE_RUNTIME_CAPABILITY, BOTS_GOOGLE_PHONE_SIGN_IN_RUNTIME_CAPABILITY, BOTS_TEMPLATES_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/bot-runtime-capabilities'
import { readHostStatusReply } from 'orca-upstream/mobile/src/query/host-status-query'
import { MCP_SERVERS_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/mcp-servers/mcp-servers'
import { readProbedHostCapabilities } from 'orca-upstream/mobile/src/transport/connection/host-status-probe-operations'
import { BOT_NAME_MAX_LENGTH, botLinearWorkspaces, botMemberSource, gitHubMembersOf, isBotAgent, linearMembersOf } from 'orca-upstream/src/shared/bot-types'
import { BOT_PURPOSE_MAX_LENGTH, proposalCreateParams, templateProposal } from 'orca-upstream/src/shared/bots/bot-proposal'
import { BOT_IMPORT_APP_LABELS, BOT_IMPORT_EXPORT_PROMPT, BOT_IMPORT_REPLY_MAX, BotImportFromSchema, botNameFromExportFolder } from 'orca-upstream/src/shared/bots/bot-import'
import { BOT_CONNECTOR_NAMES, BOT_TEMPLATES, botTemplate, isLegacyBotTemplateId } from 'orca-upstream/src/shared/bots/bot-templates'
import { botTemplateEventWords, botTemplateScheduleWords, botTemplateSkillLine, botTemplateSkillName } from 'orca-upstream/src/shared/bots/bot-template-text'
import { freeBotName } from 'orca-upstream/src/shared/bots/bot-template-view'
import { mascotAvatar, isBotMascotId, randomMascotAvatar } from 'orca-upstream/src/shared/bot-avatar'
import { openAccounts } from './accounts.js'
import { openBotItems } from './bot-items.js'
import { openBotChats } from './bot-chats.js'
import { chatCache } from './chat-cache.js'
import { browserProfileListRead, sessionBrowserTabCreate } from 'orca-upstream/mobile/src/browser/tab-navigation/mobile-session-browser-operations'
import { isKnownRasterImageMimeType } from 'orca-upstream/src/shared/file-preview/raster-image-preview-limits'
import { scopeRpcClientToExecutionHost } from 'orca-upstream/mobile/src/worktree/execution-hosts/execution-host-scoped-rpc-client'
import { canonicalExecutionHostId, getExecutionHostLabel, getRepoExecutionHostId, LOCAL_EXECUTION_HOST_ID } from 'orca-upstream/src/shared/execution-host/execution-host'
import { composeWorktreeHostIdentity } from 'orca-upstream/src/shared/worktree/host-qualified-identity'
import { routeExecutionHostOf } from 'orca-upstream/mobile/src/worktree/row-presentation/host-list-highlight'
import { workspaceOwner } from './workspace-owner.js'
import { nativeChatRepoListRead, newTabRepoListRead } from 'orca-upstream/mobile/src/session/agent-launch/mobile-runtime-repo-operations'
import { preflightDetectAgentsRead } from 'orca-upstream/mobile/src/session/agent-launch/mobile-agent-detection-operations'
import { buildMobileNewTabAgentOptions } from 'orca-upstream/mobile/src/session/agent-launch/mobile-new-tab-agent-options'
import { createMobileStructuredAgentSession } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-agent-session-launch'
import { loadMobileAgentLaunchContext, hostRefusesOtherRuntimeWorkspace } from 'orca-upstream/mobile/src/session/agent-launch/mobile-new-tab-agent-loader'
import { resolveNewTabAgentSurfaces } from 'orca-upstream/mobile/src/session/agent-launch/new-tab-agent-surface'
import { launchAgentInExistingWorkspace } from 'orca-upstream/mobile/src/session/agent-launch/mobile-existing-agent-launch'
import { reserveMobileAgentLaunch } from 'orca-upstream/mobile/src/session/agent-launch/mobile-agent-launch-reservation'
import { createStructuredAgentSessionOperationId } from 'orca-upstream/src/shared/agent-session/lifecycle/operations/structured-agent-session-mutation'
import { AGENT_SESSION_AGENTS_METHOD, decodeAgentSessionAgentsResult } from 'orca-upstream/src/shared/agent-session/agent-discovery/agent-session-registered-agents'
import { AGENT_LAUNCH_PLACEMENT_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-launch/contracts/agent-launch-runtime-capability'
import { STRUCTURED_AGENT_SESSION_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/capabilities/agent-session-runtime-capabilities'
import { SESSION_TABS_TERMINAL_SHELL_CHOICES_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/remote-runtime/protocol/session-tabs-runtime-capabilities'
import { BROWSER_SCREENCAST_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/browser/runtime/browser-runtime-capabilities'
import { isFloatingWorkspaceWorktreeId } from 'orca-upstream/mobile/src/session/floating-workspace'
import { loadNewAgentSurface, saveNewAgentSurface, readSessionViewOverridesPreference, updateSessionViewOverride, loadDefaultSessionView } from 'orca-upstream/mobile/src/storage/session-view-preferences'
import { readAgentLaunchNotice } from 'orca-upstream/mobile/src/session/agent-launch/agent-launch-request'
import { isTuiAgent } from 'orca-upstream/src/shared/agent-launch/catalog/tui-agent-config'
import { relayHostsListRead, relayHostWorktreesRead } from 'orca-upstream/mobile/src/worktree/execution-hosts/server-workspace-operations'
import { workspaceCard } from './workspace-card.js'
import { openAgentHistory, supportsAgentHistory, supportsHistoryHandoff } from './agent-history.js'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'
import { hostCardLayoutWrite, hostRepoCatalogSnapshotRead, hostViewSettingsRead, hostViewSettingsWrite, worktreeDisplayNameWrite, worktreePinWrite, worktreeSleep } from 'orca-upstream/mobile/src/host-screen/host-screen-operations'
import { hostListSettingsRead } from 'orca-upstream/mobile/src/host-screen/view-settings/host-list-settings-operations'
import { readHostMethodReply, setCollapsedWrite } from 'orca-upstream/mobile/src/host-screen/sidebar-feed/host-sidebar-feed-operations'
import { getWorktreeCardModeUpdates } from 'orca-upstream/src/shared/worktree/row-display/card-properties'
import { buildWorktreeHostContextOf } from 'orca-upstream/mobile/src/worktree/row-presentation/worktree-host-context-labels'
import { phoneCardPropertyChoices, withoutPhoneHiddenProperties } from 'orca-upstream/mobile/src/host-screen/workspace-options/phone-card-property-choices'
import { worktreeReadStateWrite, worktreeStatusWrite, workspaceNotificationMutesRead, workspaceNotificationMutesWrite } from 'orca-upstream/mobile/src/host-screen/workspace-actions/workspace-row-menu-operations'
import { folderIdOfSelector } from 'orca-upstream/src/shared/workspace/identity/workspace-scope'
import { applyDesktopViewSettings, buildWorkspaceViewSettingsUpdate, INITIAL_MOBILE_VIEW, rowFiltersForView } from 'orca-upstream/mobile/src/worktree/workspace-list/workspace-view-settings'
import { buildMobileWorkspacePlan } from 'orca-upstream/mobile/src/worktree/workspace-list/workspace-list-sections'
import { buildProjectSectionCatalog } from 'orca-upstream/mobile/src/worktree/project-sections/project-section-catalog'
import { hostProjectGroupsRead, projectSectionsRead, readServedProjectSections } from 'orca-upstream/mobile/src/worktree/project-sections/project-sections-operations'
import { getMobileWorkspaceLineageGroupKey } from 'orca-upstream/mobile/src/worktree/agent-lineage/mobile-workspace-lineage'
import { activeWorkspaceRowFilterKeys, changedWorkspaceRowFilters, NO_WORKSPACE_ROW_FILTERS } from 'orca-upstream/src/shared/workspace-view/workspace-row-filters'

function countActiveWorkspaceFilters(filters, knownRepoIds) {
  const counted = activeWorkspaceRowFilterKeys(filters).filter(
    (key) => key !== 'filterRepoIds' && (key !== 'alwaysShowDefaultBranchWorkspace' || filters.hideSleepingWorkspaces)
  )
  const selectedRepoCount = knownRepoIds.filter((id) => filters.filterRepoIds.includes(id)).length
  return counted.length + selectedRepoCount
}
import { WORKSPACE_GROUP_BY_CHOICES, WORKSPACE_SORT_BY_CHOICES, WORKSPACE_PROJECT_ORDER_CHOICES,
  WORKSPACE_CARD_LAYOUT_CHOICES, WORKSPACE_CARD_PROPERTY_CHOICES, WORKSPACE_CARD_DISPLAY_CHOICES,
  WORKSPACE_AGENT_ACTIVITY_LAYOUT_CHOICES, getWorkspaceCardPropertiesValue, getWorkspaceCardDisplayChoiceLabel,
  getShownWorkspaceViewSections } from 'orca-upstream/src/shared/workspace-view/workspace-view-options'

const filterLabels = {
  hideSleepingWorkspaces: '隐藏休眠工作区', alwaysShowDefaultBranchWorkspace: '保留默认分支',
  hideDefaultBranchWorkspace: '隐藏默认分支', hideAutomationGeneratedWorkspaces: '隐藏自动化工作区',
  hideCliCreatedWorkspaces: '隐藏 CLI 工作区', hideWorkspacesFromOtherDevices: '隐藏其他设备的工作区',
  hideDetachedHeadWorkspaces: '隐藏无分支的工作区'
}

const text = (value) => typeof value === 'string' ? value : ''
const array = (value) => Array.isArray(value) ? value : []
const records = (value) => array(value).filter((row) => row !== null && typeof row === 'object')
const id = (workspace) => `id:${workspace.id}`
const metadataSelector = (workspace) => workspace.selector || id(workspace)
const mutationPolicy = { failWhenDisconnected: true, timeoutMs: 30000 }

async function execute(operation, client, params, options) {
  return operation.interpret(await operation.request(client, params, options))
}

async function accept(operation, client, params, options) {
  const reply = await operation.request(client, params, options)
  if (!reply.ok) throw new Error(reply.error?.message || '桌面未接受这项操作。')
  const outcome = operation.interpret(reply)
  if (outcome?.accepted === false) throw new Error('桌面返回了无法识别的结果。')
  return outcome?.accepted === true ? outcome.value : outcome
}

function fileRowPresentation(row) {
  const isDirectory = row.kind === 'directory'
  const previewable = !isDirectory && (row.kind === 'text' || row.kind === 'binary') &&
    canPreviewMobileFileRow({ kind: row.kind, relativePath: row.relativePath })
  const icon = isDirectory ? 'folder' : row.isSymlink ? 'link' :
    row.kind === 'text' && isMarkdownPath(row.relativePath) ? 'markdown' :
      classifyMobileArtifact(row.relativePath) === 'image' ? 'image' : 'file'
  return { isDirectory, previewable, icon }
}

export function fileTreeRows(folders, expanded, compact = false) {
  return flattenDirectoryCache(Object.fromEntries(folders), new Set(expanded), compact).map((row) => ({
    folderChain: row.folderChain,
    id: row.id, path: row.relativePath, depth: row.depth, kind: row.kind,
    ...fileRowPresentation(row),
    name: row.folderChain ? row.folderChain.map((path) => path.split('/').pop()).join('/') : row.name ?? '', error: row.message ?? '',
    loaded: row.loaded ?? 0, total: row.total ?? 0, entryCount: row.entryCount ?? 0
  }))
}

function projectFileSearch(paths) {
  return searchResultRows(paths).map((row) => ({ name: row.name, path: row.relativePath,
    ...fileRowPresentation(row), folder: row.folder ?? '' }))
}

export function fileSearchRows(folders, query, remote) {
  const seen = new Set(remote.map((row) => row.isDirectory ? `${row.path}/` : row.path))
  return [...remote, ...projectFileSearch(listedPathMatches(Object.fromEntries(folders), query, 32, seen))]
}

export function gitTreeRows(entries, collapsedDirs = []) {
  const collapsed = new Set(collapsedDirs)
  const root = { name: '', path: '', folders: new Map(), files: [] }
  for (const entry of entries) {
    const parts = entry.path.split('/')
    let node = root
    for (let i = 0; i < parts.length - 1; i += 1) {
      const part = parts[i]
      let child = node.folders.get(part)
      if (!child) {
        const nextPath = node.path ? `${node.path}/${part}` : part
        child = { name: part, path: nextPath, folders: new Map(), files: [] }
        node.folders.set(part, child)
      }
      node = child
    }
    node.files.push({ entry, name: parts[parts.length - 1] })
  }
  const rows = []
  function countFiles(node) {
    let total = node.files.length
    for (const child of node.folders.values()) total += countFiles(child)
    return total
  }
  function walk(node, depth) {
    const folders = [...node.folders.values()].sort((a, b) => compareFileNames(a.name, b.name))
    for (let folder of folders) {
      let label = folder.name
      while (folder.files.length === 0 && folder.folders.size === 1) {
        const only = folder.folders.values().next().value
        label = `${label}/${only.name}`
        folder = only
      }
      const key = folder.path
      const isCollapsed = collapsed.has(key)
      rows.push({
        id: `dir:${key}`, kind: 'folder', path: key, name: label, depth,
        count: countFiles(folder), collapsed: isCollapsed
      })
      if (!isCollapsed) walk(folder, depth + 1)
    }
    const files = [...node.files].sort((a, b) => compareFileNames(a.name, b.name))
    for (const file of files) {
      rows.push({
        id: `file:${file.entry.area ?? 'branch'}:${file.entry.path}`,
        kind: 'file', path: file.entry.path, name: file.name, depth,
        count: 0, collapsed: false, entry: file.entry
      })
    }
  }
  walk(root, 0)
  return rows
}

function toStagedUploadFile(device, item, name) {
  let released = false
  return {
    name,
    byteLength: item.byteLength,
    read: (offset, length) => device.serve('native.media.read', { handle: item.handle, offset, length }),
    keepAlive: async () => { await device.serve('native.media.name', { handle: item.handle }).catch(() => {}) },
    release: async () => {
      if (released) return
      released = true
      await device.serve('native.media.release', { handle: item.handle }).catch(() => {})
    }
  }
}

export function openWorkspaceOperations(client, hostToken, device, pairedHostId, deviceStore) {
  const stagedUploads = new Map()
  const scoped = (row) => row.executionHost ? scopeRpcClientToExecutionHost(client, row.executionHost) : client
  const transcriptCache = (workspace, tab) => chatCache(pairedHostId,
    [workspace.executionHost ?? '', workspace.id, tab?.sessionId ?? null, tab?.agent ?? ''], deviceStore)
  const workspaceCache = chatCache(pairedHostId, ['workspace-catalog'], deviceStore)
  const chatViewHost = (workspace) => JSON.stringify([pairedHostId, workspace.executionHost ?? ''])
  const terminalScope = (workspace, tab) => ['terminal-transcript', workspace.executionHost ?? '', workspace.id, tab.id, tab.terminal,
    tab.incarnationId, tab.terminalChat.agent, tab.terminalChat.sessionId, tab.terminalChat.transcriptPath]
  const cacheTabs = (workspace, tabs) => void transcriptCache(workspace)?.write(tabs.flatMap((tab) => {
    if (tab.type === 'agent-session' && tab.sessionId) return [tab]
    if (tab.terminalChat?.sessionId) return [{ ...tab, agentStatus: undefined, launchDraft: undefined, terminalChatGeneration: undefined,
      terminalChat: { ...tab.terminalChat, agentConfirmed: false, sessionLive: false } }]
    return []
  }))
  const readability = new Map()
  function terminalReadability(workspace, generation) {
    if (isFloatingWorkspaceWorktreeId(workspace.id)) return Promise.resolve(true)
    const key = JSON.stringify([workspace.executionHost, workspace.id])
    const prior = readability.get(key)
    if (prior?.generation === generation) return prior.read
    const port = scoped(workspace)
    const operation = workspace.id.startsWith('folder:') ? resumeFolderWorkspaceListRead : nativeChatRepoListRead
    const read = operation.request(port, undefined, { timeoutMs: 5000, failWhenDisconnected: true }).then((reply) => {
      const decoded = operation.interpret(reply)
      if (!decoded.accepted || generation !== client.getGeneration?.()) return false
      if (operation === resumeFolderWorkspaceListRead) return isMobileFolderNativeChatReadable(decoded.value, workspace.id)
      const repo = array(decoded.value).find((item) => item.id === getRepoIdFromWorktreeId(workspace.id))
      return !!repo && isNativeChatTranscriptLocalReadable(repo.connectionId ?? null)
    }).catch(() => false)
    readability.set(key, { generation, read })
    if (readability.size > 32) readability.delete(readability.keys().next().value)
    return read
  }
  const resolvedTabs = (tabs, readable, generation) => tabs.map((tab) => tab.type !== 'terminal' ? tab : ({ ...tab,
    terminalChat: resolveMobileNativeChat(tab, readable), terminalChatGeneration: generation }))
  async function forgetBotChat(executionHost, worktree, sessionId, agent) {
    const workspace = { id: worktree, executionHost }
    const index = transcriptCache(workspace)
    const tabs = await index?.read()
    await Promise.all([...new Set([agent, '', ...(Array.isArray(tabs) ? tabs.filter((tab) => tab?.sessionId === sessionId).map((tab) => tab.agent) : [])])]
      .map((value) => transcriptCache(workspace, { sessionId, agent: value })?.clear()))
    if (Array.isArray(tabs)) await index.write(tabs.filter((tab) => tab?.sessionId !== sessionId))
  }
  const capabilities = async (port) => readProbedHostCapabilities(await readHostStatusReply(port))
  const shellLabels = { 'powershell.exe': 'PowerShell', 'cmd.exe': 'CMD Prompt', 'git-bash': 'Git Bash', 'wsl.exe': 'WSL' }
  async function openBotHome(executionHost, botId, previousSessionId) {
    const reply = await scoped({ executionHost }).sendRequest('bots.chat.open', { botId }, mutationPolicy).catch(() => null)
    return (reply?.ok ? text(reply.result?.sessionId) : '') || previousSessionId || ''
  }
  const reachableServers = async () => {
    const remote = await execute(relayHostsListRead, client, {}).catch(() => null)
    return remote?.accepted ? remote.value.flatMap((host) => {
      const hostId = workspaceOwner(host)
      return hostId && host.relay === 'ready' && !host.stoppedOnDesktop && !host.unavailableOnDesktop
        ? [{ ...host, hostId }] : []
    }) : []
  }
  const bots = new Map()
  let importIndex
  const automations = openAutomations(client)
  let view = INITIAL_MOBILE_VIEW
  let catalogRows = []
  const historyMutationIds = new Map()
  let desktopRepos = []
  let servedProjects = null
  let hostProjectGroups = []
  let lineageStores
  let listSettings
  let hostLabels = new Map()
  let catalogRead = 0
  let viewWrite = 0
  let collapseWriter
  let collapseSeq = 0
  const repoHostIds = new Map()
  const viewChoices = { groupBy: WORKSPACE_GROUP_BY_CHOICES, sortBy: WORKSPACE_SORT_BY_CHOICES,
    projectOrderBy: WORKSPACE_PROJECT_ORDER_CHOICES, agentActivityDisplayMode: WORKSPACE_AGENT_ACTIVITY_LAYOUT_CHOICES }
  return {
    ...openTasks(client),
    taskProjects() { return openTaskProjects(client) },
    reviewCreate(workspace) { return openReviewCreate(scoped(workspace), workspace.id) },
    pullRequest(workspace) { return openPullRequest(scoped(workspace), workspace.id) },
    automations() { return automations },
    supportsAgentHistory(workspace) { return supportsAgentHistory(scoped(workspace)).catch(() => false) },
    supportsHistoryHandoff(workspace) { return supportsHistoryHandoff(scoped(workspace)).catch(() => false) },
    agentHistory(workspace) {
      const routed = scoped(workspace)
      const owner = catalogRows.find((row) => row.key === workspace.key)?.hostId
      return openAgentHistory(routed, { ...workspace, owner }, (worktreeId, paneKey, liveRows) => {
        if (worktreeId === workspace.id) return { workspace, paneKey }
        const executionHost = workspace.executionHost
        const known = catalogRows.filter((row) => row.worktreeId === worktreeId && (routeExecutionHostOf(row.hostId) ?? '') === executionHost)
        const live = liveRows.find((row) => row.worktreeId === worktreeId)
        const row = known.length === 1 ? presentWorkspace(known[0]) : {
          id: worktreeId, name: text(live?.displayName) || worktreeId, repo: text(live?.repo),
          branch: text(live?.branch), status: '', executionHost
        }
        return { workspace: row, paneKey }
      }, historyMutationIds)
    },
    async cachedWorkspaces() {
      if (client.isPairingRejected?.()) return []
      const rows = await workspaceCache?.read()
      return !client.isPairingRejected?.() && Array.isArray(rows) ? rows : []
    },
    async workspaces() {
      const read = ++catalogRead
      const write = viewWrite
      const [{ worktrees, installationId }, servers, settings, repos, served, hostSettings] = await Promise.all([
        accept(worktreeCatalogRead, client, { limit: 10000 }),
        reachableServers(),
        accept(hostViewSettingsRead, client, undefined).catch(() => null),
        accept(hostRepoCatalogSnapshotRead, client, {}).catch(() => null),
        projectSectionsRead.request(client).then(readServedProjectSections).catch(() => ({ kind: 'kept' })),
        accept(hostListSettingsRead, client, undefined).catch(() => null)
      ])
      if (!Array.isArray(worktrees)) throw new Error('桌面未返回工作区。')
      const localRepos = repos?.kind === 'catalog' ? repos.repos : desktopRepos
      const projectSections = served.kind === 'answered' ? served.value : servedProjects
      const projectGroups = projectSections && !projectSections.projectGroups
        ? await accept(hostProjectGroupsRead, client, undefined).catch(() => hostProjectGroups) : []
      const localRepoHosts = new Map(localRepos.map((repo) => [repo.id, getRepoExecutionHostId(repo)]))
      const local = projectWorktrees(worktrees, '', localRepoHosts)
      const lists = await Promise.all(servers.map(async ({ hostId, label }) => {
        try {
          const result = await accept(relayHostWorktreesRead, client, { hostId })
          return projectWorktrees(records(result.worktrees).filter((row) => workspaceOwner(row) === hostId), label)
        } catch { return [] }
      }))
      const combined = new Map([...local, ...lists.flat()].map((row) => [row.key, row]))
      if (read !== catalogRead) throw new Error('工作区列表正在刷新。')
      if (viewWrite === write) {
        if (settings) view = applyDesktopViewSettings(view, settings)
        if (hostSettings) {
          listSettings = hostSettings
          view = { ...view, compactWorktreeCards: hostSettings.compactWorktreeCards, newCardStyle: hostSettings.newCardStyle }
        }
      }
      catalogRows = [...combined.values()]
      repoHostIds.clear()
      for (const [id, owner] of localRepoHosts) repoHostIds.set(id, owner)
      desktopRepos = localRepos
      servedProjects = projectSections
      hostProjectGroups = projectGroups
      lineageStores = { ownInstallationId: text(installationId) || undefined, servers }
      hostLabels = new Map([['local', '此电脑'], ...servers.map(({ hostId, label }) => [hostId, label])])
      for (const owner of [...catalogRows.map((row) => row.hostId), ...repoHostIds.values()]) {
        if (!hostLabels.has(owner)) hostLabels.set(owner, getExecutionHostLabel(owner))
      }
      const knownRepos = projectSections?.repos ?? localRepos
      const knownRepoIds = new Set(knownRepos.map(({ id }) => id))
      const projects = new Map(knownRepos.filter((repo) => !repo.hiddenAt).map((repo) => [repo.id, repo.displayName]))
      for (const row of catalogRows) {
        if (!knownRepoIds.has(row.repoId) && !projects.has(row.repoId) && row.workspaceKind !== 'folder-workspace') {
          projects.set(row.repoId, row.repo || row.repoId)
        }
      }
      const controls = getShownWorkspaceViewSections({ groupBy: view.groupBy,
        hideSleepingWorkspaces: view.filters.hideSleepingWorkspaces, hasRemoteHosts: hostLabels.size > 1,
        projectCount: projects.size, mayHaveServerHosts: view.sharesOtherClientFilter === true && servers.length > 0,
        hideWorkspacesFromOtherDevices: view.filters.hideWorkspacesFromOtherDevices, newCardStyle: view.newCardStyle })
      const toggles = controls.flatMap(({ options }) => options).filter(({ key }) => Object.hasOwn(filterLabels, key))
        .map(({ key }) => ({ id: key, label: filterLabels[key], enabled: view.filters[key] === true }))
      const cardChoices = phoneCardPropertyChoices(view.newCardStyle ? WORKSPACE_CARD_DISPLAY_CHOICES : WORKSPACE_CARD_PROPERTY_CHOICES)
      const cardProperties = cardChoices.map((choice) => ({ id: choice.id,
        label: view.newCardStyle ? getWorkspaceCardDisplayChoiceLabel(choice, catalogRows.some((row) => row.workspaceKind === 'folder-workspace')) : choice.label,
        enabled: view.worktreeCardProperties.includes(choice.id) }))
      const propertyValue = getWorkspaceCardPropertiesValue(withoutPhoneHiddenProperties(view.worktreeCardProperties), view.compactWorktreeCards)
      const rows = catalogRows.map(presentWorkspace)
      void workspaceCache?.write(rows.slice(0, 500))
      return { rows,
        options: [...Object.entries(viewChoices).map(([id, choices]) => ({ id, choices,
          value: view[id] ?? projectSections?.projectOrderBy ?? 'manual' })),
          ...(!view.newCardStyle ? [{ id: 'cardLayout', choices: WORKSPACE_CARD_LAYOUT_CHOICES,
            value: view.compactWorktreeCards ? 'compact' : 'detailed' }] : [])],
        cardProperties, cardStyle: view.newCardStyle ? 'display' : 'properties',
        cardPropertyValue: view.newCardStyle ? '' : propertyValue === 'hover' ? '悬停' : String(propertyValue ?? ''),
        hosts: [...hostLabels].map(([id, label]) => ({ id, label, enabled: view.filters.visibleHostIds?.includes(id) ?? true })),
        projects: [...projects].map(([id, label]) => ({ id, label, enabled: view.filters.filterRepoIds.includes(id) })),
        toggles, filterCount: countActiveWorkspaceFilters(view.filters, [...projects.keys()]),
        statuses: view.workspaceStatuses.map(({ id, label }) => ({ id, label })),
        collapsedGroups: [...view.collapsedGroups] }
    },
    workspaceSections(search, collapsedGroups, botHomeIds) {
      const botHomes = new Set(botHomeIds)
      const rows = catalogRows.filter((row) => row.hostId !== 'local' || !botHomes.has(row.worktreeId))
      const collapsed = search.trim() ? new Set() : new Set(collapsedGroups)
      const projectCatalog = buildProjectSectionCatalog(servedProjects, desktopRepos, hostProjectGroups,
        view.filters.visibleHostIds, view.projectOrderBy)
      const plan = buildMobileWorkspacePlan(translate, rows, view.sortBy, rowFiltersForView(view), search,
        view.groupBy, new Set(), projectCatalog, view.workspaceStatuses, collapsed,
        listSettings?.showPinnedWorktreesInGroups === true, repoHostIds, lineageStores)
      const contextOf = buildWorktreeHostContextOf(rows, { repoHostIdByRepoId: repoHostIds,
        hostLabelById: hostLabels, hostPlatform: null,
        hostHealthById: new Map((lineageStores?.servers ?? []).map((host) => [host.hostId, host.health])) })
      const now = Date.now()
      return plan.render(collapsed, contextOf).map((section) => ({ id: section.key, title: section.title,
        depth: section.projectGroupDepth ?? 0,
        count: section.count ?? (plan.occurrencePlan.bySection.get(section.key)?.length ?? section.data.length),
        rows: section.data.map(({ row, view: occurrence }) => ({ ...presentWorkspace(row), occurrenceKey: occurrence.sectionListKey,
          depth: (occurrence.lineageDepth ?? 0) + (occurrence.projectGroupDepth ?? 0), childCount: occurrence.lineageChildCount ?? 0,
          collapsed: occurrence.lineageCollapsed === true,
          card: workspaceCard(row, occurrence, view, view.groupBy === 'repo' && section.key !== 'pinned', now),
          lineageKey: getMobileWorkspaceLineageGroupKey(row) })) }))
    },
    async setWorkspaceView(field, value, ids = []) {
      let patch
      let cardLayoutPreset = false
      if (viewChoices[field]?.some(({ id }) => id === value)) patch = { [field]: value }
      else if (field === 'cardLayout' && !view.newCardStyle && WORKSPACE_CARD_LAYOUT_CHOICES.some(({ id }) => id === value)) {
        const updates = getWorktreeCardModeUpdates(value === 'compact' ? 'Compact' : 'Default')
        await accept(hostCardLayoutWrite, client, updates.settings, mutationPolicy)
        viewWrite++
        view = { ...view, ...updates.settings }
        patch = { worktreeCardProperties: updates.ui.worktreeCardProperties }
        cardLayoutPreset = true
      } else if (field === 'cardProperty' && phoneCardPropertyChoices(view.newCardStyle
        ? WORKSPACE_CARD_DISPLAY_CHOICES : WORKSPACE_CARD_PROPERTY_CHOICES).some(({ id }) => id === value)) {
        const current = view.worktreeCardProperties
        patch = { worktreeCardProperties: current.includes(value) ? current.filter((id) => id !== value) : [...current, value] }
      }
      else if (Object.hasOwn(filterLabels, field)) patch = { filters: { [field]: value === 'on' } }
      else if (field === 'projects') patch = { filters: { filterRepoIds: ids } }
      else if (field === 'hosts') patch = { filters: { visibleHostIds: ids.length ? ids : null } }
      else if (field === 'clear') patch = { filters: changedWorkspaceRowFilters(view.filters, NO_WORKSPACE_ROW_FILTERS) }
      else throw new Error('无效的工作区视图选项。')
      const next = { ...view, ...patch, filters: { ...view.filters, ...patch.filters } }
      const payload = buildWorkspaceViewSettingsUpdate(patch, next, { cardLayoutPreset })
      if (Object.keys(payload).length === 0) return
      await accept(hostViewSettingsWrite, client, payload, mutationPolicy)
      viewWrite++
      view = next
    },
    async setWorkspaceCollapsed(key, collapsed) {
      collapseWriter ??= `harmony-${randomUUID()}`
      const reply = await setCollapsedWrite.request(client, {
        key, collapsed, opId: { writer: collapseWriter, seq: ++collapseSeq }
      }, mutationPolicy)
      const result = readHostMethodReply(reply, setCollapsedWrite.interpret)
      if (result.kind === 'failed') throw new Error(result.message || '无法保存折叠状态。')
      const apply = (groups, state) => {
        const next = groups.filter((group) => group !== key)
        if (state) next.push(key)
        return next
      }
      let groups
      if (result.kind === 'answered') groups = apply(view.collapsedGroups, result.value.collapsed)
      else {
        const fresh = await accept(hostViewSettingsRead, client, undefined, mutationPolicy)
        groups = apply(fresh.collapsedGroups ?? view.collapsedGroups, collapsed)
        await accept(hostViewSettingsWrite, client, { collapsedGroups: groups }, mutationPolicy)
      }
      viewWrite++
      view = { ...view, collapsedGroups: groups }
      return groups
    },
    async renameWorkspace(row, displayName) {
      if (folderIdOfSelector(row.id) !== undefined) throw new Error('此工作区不支持重命名。')
      await accept(worktreeDisplayNameWrite, scoped(row), { worktree: metadataSelector(row), displayName: displayName.trim() }, mutationPolicy)
    },
    async setWorkspacePinned(row, isPinned) {
      if (folderIdOfSelector(row.id) !== undefined) throw new Error('此工作区不支持固定。')
      await accept(worktreePinWrite, scoped(row), { worktree: metadataSelector(row), isPinned }, mutationPolicy)
    },
    async sleepWorkspace(row) {
      await accept(worktreeSleep, scoped(row), { worktree: metadataSelector(row) }, mutationPolicy)
      catalogRows = catalogRows.map((entry) => entry.key === row.key ? { ...entry, hasHostSidebarActivity: false,
        liveTerminalCount: 0, sidebarStatus: 'inactive', status: 'inactive', agents: [] } : entry)
    },
    workspaceRemoval(workspace) {
      const row = catalogRows.find((entry) => entry.key === workspace.key && entry.worktreeId === workspace.id)
      if (!row || row.isMainWorktree === true) throw new Error('此工作区无法移除。')
      const target = presentWorkspace(row)
      if (target.executionHost !== workspace.executionHost) throw new Error('工作区所属电脑已变更。')
      return prepareWorkspaceRemoval({ row, selector: target.selector, rowClient: scoped(target), desktopClient: client,
        current: () => catalogRows.some((entry) => entry.key === row.key && entry.worktreeInstanceId === row.worktreeInstanceId &&
          entry.identity?.key === row.identity?.key && entry.isMainWorktree !== true) })
    },
    async setWorkspaceUnread(row, isUnread) {
      if (folderIdOfSelector(row.id) !== undefined) throw new Error('此工作区不支持标记已读或未读。')
      await accept(worktreeReadStateWrite, scoped(row), {
        worktree: metadataSelector(row), isUnread, ...(isUnread ? {} : { acknowledgeAttention: true })
      }, mutationPolicy)
    },
    async setWorkspaceStatus(row, workspaceStatus) {
      if (row.executionHost || folderIdOfSelector(row.id) !== undefined) throw new Error('此工作区不支持更改状态。')
      await accept(worktreeStatusWrite, client, { worktree: metadataSelector(row), workspaceStatus }, mutationPolicy)
    },
    async workspaceNotificationMute(row) {
      const mutes = await accept(workspaceNotificationMutesRead, client, undefined).catch(() => null)
      return mutes === null ? null : mutes[row.id] === true
    },
    async setWorkspaceNotificationMute(row, muted) {
      const mutes = await accept(workspaceNotificationMutesRead, client, undefined, mutationPolicy)
      if (mutes === null) throw new Error('此版本的桌面 Orca 不支持工作区通知静音。')
      const next = { ...mutes }
      if (muted) Object.defineProperty(next, row.id, { value: true, enumerable: true, configurable: true })
      else delete next[row.id]
      await accept(workspaceNotificationMutesWrite, client, { notificationsMutedByWorktree: next }, mutationPolicy)
    },
    async repositories() {
      const repos = await execute(newTabRepoListRead, client, {})
      return repos.map((row) => ({ id: row.id, title: text(row.displayName) || text(row.name) || row.id,
        detail: text(row.executionHostId), enabled: row.kind !== 'folder' }))
    },
    workspaceCreation() { return openWorkspaceCreation(client) },
    async tabs(workspace) {
      const generation = client.getGeneration?.()
      const snapshot = await execute(sessionTabsListRead, scoped(workspace), { worktree: id(workspace) })
      if (generation !== client.getGeneration?.()) throw new Error('连接已切换，请重试读取会话。')
      if (!Array.isArray(snapshot?.tabs)) throw new Error('桌面未返回会话标签。')
      const projected = withRememberedNativeChatIdentity(projectTabs(snapshot), [])
      const local = projected.some((tab) => tab.type === 'terminal' && !resolveMobileNativeChat(tab) && resolveMobileNativeChat(tab, true))
        ? await terminalReadability(workspace, generation) : false
      if (generation !== client.getGeneration?.()) throw new Error('连接已切换，请重试读取会话。')
      const tabs = resolvedTabs(projected, local, generation)
      cacheTabs(workspace, tabs)
      return tabs
    },
    async cachedChatTabs(workspace) {
      if (client.isPairingRejected?.()) return []
      const tabs = await transcriptCache(workspace)?.read()
      return !client.isPairingRejected?.() && Array.isArray(tabs) ? tabs : []
    },
    watchTabs(workspace, publish, report) {
      let generation = client.getGeneration?.()
      let epoch = ''
      let version = -1
      let stopped = false
      let previous = []
      let frame = 0
      let decoder = createSessionTabsTabDeltaDecoder()
      const unsubscribe = scoped(workspace).subscribe('session.tabs.subscribe', { worktree: id(workspace) }, (event) => {
        if (stopped || !event) return
        const currentGeneration = client.getGeneration?.()
        if (currentGeneration !== generation) {
          generation = currentGeneration
          epoch = ''
          version = -1
          decoder = createSessionTabsTabDeltaDecoder()
        }
        if (event.type === 'error' || event.type === 'end') {
          frame += 1
          report(event.error?.message || event.message || '会话列表已停止更新。')
          return
        }
        if (event.type !== 'snapshot' && event.type !== 'updated') return
        if (event.publicationEpoch === epoch && Number.isFinite(event.snapshotVersion) && event.snapshotVersion < version) return
        const decoded = decoder.decode(event)
        if (!decoded.ok) { report('会话列表无法同步，请重试。'); return }
        const snapshot = decoded.result
        if (!Array.isArray(snapshot.tabs)) return
        epoch = snapshot.publicationEpoch
        version = snapshot.snapshotVersion
        previous = withRememberedNativeChatIdentity(projectTabs(snapshot), previous)
        const at = ++frame
        const ready = (readable) => {
          if (stopped || at !== frame || generation !== client.getGeneration?.()) return
          const tabs = resolvedTabs(previous, readable, generation)
          cacheTabs(workspace, tabs)
          publish(tabs)
        }
        if (previous.some((tab) => tab.type === 'terminal' && !resolveMobileNativeChat(tab) && resolveMobileNativeChat(tab, true))) {
          void terminalReadability(workspace, generation).then(ready)
        } else ready(false)
      })
      return () => { stopped = true; unsubscribe() }
    },
    async newTabOptions(workspace) {
      const port = scoped(workspace)
      const generation = port.getGeneration()
      const caps = await capabilities(port)
      if (!caps) throw new Error('无法读取桌面状态，请重试。')
      const floating = isFloatingWorkspaceWorktreeId(workspace.id)
      const structured = caps.includes(STRUCTURED_AGENT_SESSION_RUNTIME_CAPABILITY)
      const browser = !floating && caps.includes(BROWSER_SCREENCAST_RUNTIME_CAPABILITY)
      const [profiles, shells, listing] = await Promise.all([
        browser ? accept(browserProfileListRead, port, {}).catch(() => []) : [],
        caps.includes(SESSION_TABS_TERMINAL_SHELL_CHOICES_RUNTIME_CAPABILITY)
          ? port.sendRequest('session.tabs.terminalShellChoices', { worktree: id(workspace) }).then((reply) =>
            reply.ok ? array(reply.result?.shells).filter((shell) => typeof shell === 'string' && Object.hasOwn(shellLabels, shell)) : []
          ).catch(() => []) : [],
        workspace.id.startsWith('folder:') ? accept(botsListRead, port, {}).catch(() => null) : null
      ])
      const bot = listing?.bots.find((entry) => botHomeWorktreeId(entry) === workspace.id)
      let agents = []
      let mode = ''
      let showMode = false
      let agentError = ''
      if (bot) {
        const { agents: choices } = await readNewBotAgentChoices(port)
        agents = [bot.agent, ...choices.filter((agent) => agent !== bot.agent)].map((agent) => ({
          id: agent, title: `${botAgentLabel(agent)} 聊天`, cliOnly: false, defaultChat: false
        }))
      } else {
        try {
          const [context, registry, picked] = await Promise.all([
            loadMobileAgentLaunchContext({ client: port, worktreeId: workspace.id,
              hostRefusesOtherRuntime: hostRefusesOtherRuntimeWorkspace(caps) }),
            structured ? port.sendRequest(AGENT_SESSION_AGENTS_METHOD, {}).then((reply) =>
              reply.ok ? decodeAgentSessionAgentsResult(reply.result) : null).catch(() => null) : null,
            loadNewAgentSurface()
          ])
          const options = buildMobileNewTabAgentOptions(context.settings, context.detectedAgents)
          const surfaces = structured ? resolveNewTabAgentSurfaces({ agents: options.map(({ agent }) => agent),
            chatAgents: registry ? new Set(registry.map(({ agent }) => agent)) : undefined,
            picked, hostDefaults: context.settings?.nativeChatDefaults }) : null
          mode = surfaces?.selected ?? ''
          showMode = surfaces !== null
          agents = options.map(({ agent, label }) => ({ id: agent, title: label,
            cliOnly: surfaces?.canChat(agent) === false,
            defaultChat: surfaces?.nativeChatDefaultFor(agent) }))
        } catch (error) { agentError = error.message || '无法读取桌面 Agent。' }
      }
      if (generation !== port.getGeneration()) throw new Error('连接已变化，请重试。')
      return { agents, mode, showMode, agentError, browser, profiles, markdown: !floating && !!pairedHostId,
        shells: shells.map((shell) => ({ id: shell, title: `终端 · ${shellLabels[shell]}`, detail: '' })),
        botId: bot?.id ?? '', botName: bot?.name ?? '' }
    },
    saveNewTabAgentMode(mode) { return saveNewAgentSurface(mode) },
    async newBotTab(workspace, botId, action, agent) {
      const port = scoped(workspace)
      const listing = await accept(botsListRead, port, {})
      const bot = listing.bots.find((entry) => entry.id === botId && botHomeWorktreeId(entry) === workspace.id)
      if (!bot) throw new Error('此 Bot 已变更，请重新打开新建标签。')
      const reset = action === 'home'
      const result = await execute(reset ? botHomeChatReset : botSessionStart, port,
        { botId, ...(!reset && agent && agent !== bot.agent ? { agent } : {}) }, mutationPolicy)
      return result.sessionId
    },
    async newAgent(workspace, afterTabId, agent, chat) {
      if (!isTuiAgent(agent)) throw new Error('这台电脑不支持此 Agent。')
      const port = scoped(workspace)
      const caps = await capabilities(port)
      if (!caps) throw new Error('无法读取桌面状态，请重试。')
      const result = await launchAgentInExistingWorkspace({ client: port, hostCapabilities: caps, worktreeId: workspace.id,
        agent, nativeChatDefault: chat, reservation: reserveMobileAgentLaunch(agent, caps, randomUUID),
        mintOperationId: () => createStructuredAgentSessionOperationId(randomUUID),
        ...(afterTabId && caps.includes(AGENT_LAUNCH_PLACEMENT_RUNTIME_CAPABILITY) ? { placement: { afterTabId } } : {}) })
      if (result.kind === 'launched') {
        const { outcome } = result.result
        return { target: outcome.kind === 'structured' ? outcome.sessionId : outcome.paneKey ?? outcome.handle,
          notice: readAgentLaunchNotice(result.result) ?? '' }
      }
      if (result.kind !== 'unsupported') throw new Error(result.message)
      if (chat !== false) {
        const structured = await createMobileStructuredAgentSession(port, workspace.id, agent)
        if (structured.kind === 'created') return { target: structured.sessionId, notice: '' }
        if (structured.kind !== 'unsupported') throw new Error(structured.message)
      }
      const reply = await requestMobileSessionTerminalCreate({ client: port, worktreeId: workspace.id,
        afterTabId: afterTabId || undefined, clientMutationId: randomUUID(), agent })
      return { target: sessionTabCreateTerminal.interpret(reply).id, notice: '' }
    },
    async newTerminal(workspace, afterTabId, shell) {
      const reply = await requestMobileSessionTerminalCreate({ client: scoped(workspace), worktreeId: workspace.id,
        afterTabId: afterTabId || undefined, clientMutationId: randomUUID(), shell })
      return projectTab(sessionTabCreateTerminal.interpret(reply))
    },
    async newMarkdownNote(workspace) {
      const port = scoped(workspace)
      const worktree = id(workspace)
      const generation = port.getGeneration()
      const ownership = await captureMobileFileMutationOwnership(port, worktree)
      for (let attempt = 1; attempt <= 100; attempt += 1) {
        if (generation !== port.getGeneration()) throw new Error('连接已变化，请重试。')
        const relativePath = attempt === 1 ? 'untitled.md' : `untitled-${attempt}.md`
        const reply = await sessionMarkdownNoteCreate.request(port, { worktree, relativePath, ...ownership }, mutationPolicy)
        if (!reply.ok && isFileExistsErrorMessage(reply.error.message)) continue
        sessionMarkdownNoteCreate.interpret(reply)
        try {
          if (generation !== port.getGeneration()) throw new Error('连接已变化')
          await execute(sourceFileOpenRun, port, { worktree, relativePath }, mutationPolicy)
        } catch { throw new Error(`已创建 ${relativePath}，请从文件列表打开。`) }
        return relativePath
      }
      throw new Error('无法为新 Markdown 笔记分配文件名。')
    },
    quickCommands(workspace) {
      const routed = scoped(workspace)
      const readAgents = async () => {
        const available = await execute(preflightDetectAgentsRead, routed, { worktreeId: workspace.id })
        return buildMobileNewTabAgentOptions(undefined, available).map(({ agent, label }) => ({ id: agent, title: label, detail: '' }))
      }
      return openQuickCommands(routed, workspace, hostToken, readAgents, projectTab)
    },
    async closeTab(workspace, tab) {
      const result = await accept(sessionTabClose, scoped(workspace), { worktree: id(workspace), tabId: tab.id, reason: 'user',
        ...(tab.terminal ? { terminal: tab.terminal } : {}) })
      if (result.refused) throw new Error('桌面未关闭这个标签。')
    },
    async renameTerminal(workspace, tab, name) {
      const port = scoped(workspace)
      const generation = port.getGeneration()
      const title = name.trim()
      if (tab.type !== 'terminal' || !tab.terminal || title.length > 256) throw new Error('请检查终端名称。')
      const current = () => {
        if (generation !== port.getGeneration() || port.getState() !== 'connected') throw new Error('连接已变化，请重试。')
      }
      current()
      const reply = await sessionTerminalRename.request(port, { terminal: tab.terminal, title }, { ...mutationPolicy, beforeSend: current })
      current()
      if (!reply.ok) throw new Error(reply.error?.message || '无法重命名终端。')
      if (reply.result?.rename?.handle !== tab.terminal || reply.result.rename.title !== (title || null)) throw new Error('桌面未确认终端名称，请刷新后核对。')
    },
    async terminalChatAvailable(workspace, tab) {
      if (!tab.cliAgent || !tab.providerSessionId || !tab.cliPaneKey) return false
      const port = scoped(workspace)
      const generation = port.getGeneration()
      const caps = readProbedHostCapabilities(await readHostStatusReply(port, { failWhenDisconnected: true, timeoutMs: 5000 }))
      return generation === port.getGeneration() && canContinueTerminalChat(tab, caps)
    },
    async continueTerminalChat(workspace, tab, showing) {
      const port = scoped(workspace)
      const generation = port.getGeneration()
      const caps = readProbedHostCapabilities(await readHostStatusReply(port, { failWhenDisconnected: true, timeoutMs: 5000 }))
      if (generation !== port.getGeneration() || !showing()) throw new Error('页面或连接已变更。')
      return continueTerminalChat(port, workspace.id, tab, caps, async (guarded) => projectTabs(await execute(sessionTabsListRead, guarded,
        { worktree: id(workspace) }, { failWhenDisconnected: true, timeoutMs: 6000 })), showing)
    },
    terminal(workspace, tab, cols, rows, publish) {
      if (!tab.terminal) throw new Error('终端尚未就绪。')
      return openTerminal(scoped(workspace), hostToken, tab.terminal, tab.incarnationId, cols, rows, publish)
    },
    async terminalChatViews(workspace) {
      const [preference, defaultView] = await Promise.all([
        readSessionViewOverridesPreference(chatViewHost(workspace), workspace.id), loadDefaultSessionView() ])
      return { defaultView: preference.loaded ? defaultView : 'terminal', tabs: [...preference.overrides].map(([id, view]) => ({ id, view })) }
    },
    setTerminalChatView(workspace, tabId, view) {
      return updateSessionViewOverride(chatViewHost(workspace), workspace.id, tabId, view)
    },
    terminalTranscript(workspace, tab, publish, report) {
      if (!tab.terminal || !tab.terminalChat) throw new Error('终端聊天尚未就绪。')
      const known = catalogRows.find((row) => row.worktreeId === workspace.id && (routeExecutionHostOf(row.hostId) ?? '') === (workspace.executionHost ?? ''))
      const cache = tab.terminalChat.sessionId ? chatCache(pairedHostId, terminalScope(workspace, tab), deviceStore) : undefined
      const key = pairedHostId ? `orca:terminal-draft:${JSON.stringify([chatViewHost(workspace), workspace.id, tab.id, tab.incarnationId || tab.terminal])}` : null
      const attachmentHost = async (port) => {
        if (isFloatingWorkspaceWorktreeId(workspace.id)) return null
        const folder = workspace.id.startsWith('folder:')
        const operation = folder ? resumeFolderWorkspaceListRead : nativeChatRepoListRead
        const result = operation.interpret(await operation.request(port))
        const rows = result.accepted ? array(folder ? result.value?.folderWorkspaces : result.value) : []
        const owner = rows.find((row) => row.id === (folder ? workspace.id.slice(7) : getRepoIdFromWorktreeId(workspace.id)))
        if (!owner || (owner.connectionId != null && typeof owner.connectionId !== 'string')) throw new Error('无法确认终端附件的目标电脑。')
        return owner.connectionId?.trim() || null
      }
      return openTerminalTranscript(scoped(workspace), { ...workspace, path: workspace.path || known?.path }, tab, hostToken, device,
        cache, key, publish, report, () => client.isPairingRejected?.() === true, attachmentHost)
    },
    chat(workspace, tab, publish, report) {
      if (!tab.sessionId) throw new Error('对话尚未就绪。')
      const draftScope = pairedHostId ? [pairedHostId, workspace.executionHost ?? '', workspace.id, tab.sessionId] : null
      const known = catalogRows.find((row) => row.worktreeId === workspace.id && (routeExecutionHostOf(row.hostId) ?? '') === (workspace.executionHost ?? ''))
      return createStructuredChat(scoped(workspace), tab.sessionId, workspace.id, tab.agent, device, publish, report, draftScope,
        workspace.executionHost ? client : undefined, transcriptCache(workspace, tab), () => client.isPairingRejected?.() === true,
        workspace.path || known?.path, undefined, { tabId: tab.id, executionHost: workspace.executionHost })
    },
    async newBrowser(workspace, address, profileId) {
      const url = normalizeBrowserUrl(address)
      if (!url) throw new Error('无法打开这个地址。')
      const result = await execute(sessionBrowserTabCreate, scoped(workspace), { worktree: id(workspace), url, activate: true,
        ...(profileId ? { profileId } : {}) }, { timeoutMs: 30000, failWhenDisconnected: true })
      return result.browserPageId ?? ''
    },
    browser(workspace, tab, width, height, density, mode, callbacks) {
      return openBrowser(scoped(workspace), client, id(workspace), tab.browserPageId, width, height, density, mode,
        callbacks, (url) => device.openLink(url))
    },
    async directory(workspace, relativePath, after) {
      const routed = scoped(workspace)
      const generation = routed.getGeneration()
      const options = { failWhenDisconnected: true, timeoutMs: 8000 }
      const projectEntries = (entries, parent) => entries.map(({ name, isDirectory, isSymlink }) => ({
        name, isDirectory, isSymlink, path: parent ? `${parent}/${name}` : name
      }))
      const reply = await fileDirectoryRead.request(routed, { worktree: id(workspace), relativePath,
        ...(after ? { after: { name: after.name, isDirectory: after.isDirectory } } : {}), limit: DIRECTORY_PAGE_SIZE },
      options)
      if (generation !== routed.getGeneration()) throw new Error('连接已变化，请重试。')
      if (!relativePath && !after && !reply.ok && isMobileMethodUnavailableError(reply.error?.code, reply.error?.message)) {
        const legacy = await accept(legacyFileListRead, routed, { worktree: id(workspace) }, options)
        if (generation !== routed.getGeneration()) throw new Error('连接已变化，请重试。')
        const legacyFolders = Object.entries(directoryCacheFromFileList(legacy.files)).map(([path, folder]) => ({
          path, entries: projectEntries(folder.entries, path), total: folder.entries.length, hasMore: false
        }))
        return { entries: [], total: 0, hasMore: false, legacyFolders, truncated: legacy.truncated }
      }
      const decoded = fileDirectoryRead.interpret(reply)
      if (!decoded.accepted) throw new Error(reply.error?.message || '无法读取目录。')
      const directory = decoded.value
      const entries = directory.whole && after ? directory.entries.filter((row) => compareDirEntries(row, after) > 0) : directory.entries
      return {
        entries: projectEntries(entries, relativePath),
        total: directory.total, hasMore: directory.hasMore === true
      }
    },
    async searchFiles(workspace, query) {
      const normalized = query.trim().toLowerCase().slice(0, 256)
      if (!normalized) return []
      const routed = scoped(workspace)
      const params = { worktree: id(workspace) }
      const generation = routed.getGeneration()
      const options = { failWhenDisconnected: true, timeoutMs: 8000 }
      const limit = 16
      const reply = await nativeChatFileSearchRead.request(routed, { ...params, query: normalized, limit }, options)
      const read = nativeChatFileSearchRead.interpret(reply)
      let paths
      if (read.accepted) paths = read.value
      else if (reply.error?.code === 'method_not_found' && generation === routed.getGeneration()) {
        paths = await accept(nativeChatFileInventoryRead, routed, params, options)
      } else throw new Error(reply.error?.message || '无法搜索工作区文件。')
      if (generation !== routed.getGeneration()) throw new Error('连接已变化，请重试。')
      const ranked = rankQuickOpenFiles(normalized, getPreparedQuickOpenFiles(withFolderPaths(paths)), limit)
      return projectFileSearch(ranked.map(({ path }) => path))
    },
    watchFileStatus(workspace, refresh) {
      if (workspace.id.startsWith('folder:') || workspaceOwner(workspace) !== LOCAL_EXECUTION_HOST_ID ||
        (workspace.executionHost && workspace.executionHost !== LOCAL_EXECUTION_HOST_ID)) return () => {}
      const repoId = getRepoIdFromWorktreeId(workspace.id)
      return subscribeRuntimeClientEvents(client, {
        onReady: (replayed) => { if (replayed) refresh() },
        onEvent: (event) => {
          if (event.type !== 'gitStatusChanged' || event.repoId !== repoId) return
          if (event.worktreeIds === undefined || (Array.isArray(event.worktreeIds) &&
            event.worktreeIds.some((worktreeId) => typeof worktreeId === 'string' && worktreeIdsEqual(worktreeId, workspace.id)))) refresh()
        }
      })
    },
    async fileDecorations(workspace, rows) {
      if (workspace.id.startsWith('folder:') || !rows.length) return []
      const routed = scoped(workspace)
      const generation = routed.getGeneration()
      const worktree = id(workspace)
      const policy = { failWhenDisconnected: true, timeoutMs: 8000 }
      const result = await execute(gitStatusHostPayloadRead, routed, { worktree, includeLineStats: false }, policy)
      if (generation !== routed.getGeneration() || result.readError) throw new Error('无法刷新文件的 Git 状态。')
      const paths = [...new Set(rows.map((row) => row.path))]
      const ignoredPaths = []
      for (let start = 0; start < paths.length; start += 2000) {
        if (generation !== routed.getGeneration()) throw new Error('连接已变化，请重试。')
        const slice = paths.slice(start, start + 2000)
        const reply = await routed.sendRequest('git.checkIgnored', { worktree, paths: slice }, policy)
        if (!reply.ok) break
        const requested = new Set(slice)
        if (Array.isArray(reply.result)) ignoredPaths.push(...reply.result.filter((path) => requested.has(path)))
      }
      if (generation !== routed.getGeneration()) throw new Error('连接已变化，请重试。')
      const files = buildStatusMap(result.entries)
      const folders = buildFolderStatusMap(result.entries)
      const ignored = buildIgnoredSet(ignoredPaths)
      return rows.flatMap((row) => {
        const status = getPathDecoration(row.isDirectory ? folders : files, row.path)
        const hidden = shouldShowIgnoredDecoration(status, ignored, row.path)
        return status || hidden ? [{ path: row.path, status: status ?? '', letter: STATUS_LABELS[status] ?? '', ignored: hidden }] : []
      })
    },
    async openFileTab(workspace, relativePath) {
      const routed = scoped(workspace)
      const reply = await fileTapOpenRun.request(routed, { worktree: id(workspace), relativePath }, mutationPolicy)
      if (!reply.ok && shouldReadMarkdownFromDiskAfterReadTabFailure(reply)) return null
      if (!reply.ok) throw new Error(reply.error?.message || '无法打开文件标签。')
      const status = fileTapOpenRun.interpret(reply)
      if (!status.accepted || !status.value.opened) return null
      const snapshot = await execute(sessionTabsListRead, routed, { worktree: id(workspace) })
      return projectTabs(snapshot).find((tab) => tab.relativePath === relativePath && tab.type === 'markdown') ?? null
    },
    async file(workspace, path, tab, target) {
      const routed = scoped(workspace)
      let port = routed
      let guard = () => {}
      if (target) {
        guard = () => {
          if (routed.getState() !== 'connected' || routed.getGeneration() !== target.generation || target.path !== path ||
            target.sourceWorkspaceId !== workspace.id || target.executionHost !== (workspace.executionHost ?? '')) {
            throw new Error('连接已变更，请从聊天重新打开文件。')
          }
        }
        guard()
        port = Object.create(routed)
        port.sendRequest = (method, params, options) => routed.sendRequest(method, params, { ...options, failWhenDisconnected: true,
          beforeSend: () => { guard(); options?.beforeSend?.() } })
        if (target.artifact) {
          const result = await loadMobileFilePreview(port, target.artifact)
          guard()
          if (result.status === 'empty') return { content: '', uri: '', truncated: false, version: '' }
          if (result.status !== 'ready' || result.kind === 'media') throw new Error(result.message || '暂时无法预览这个文件。')
          if (result.kind === 'image') return { content: '', uri: result.dataUri, truncated: false, version: '' }
          return projectDiskPreview(path, result)
        }
      }
      if (tab?.type === 'markdown') {
        const reply = await markdownTabRead.request(routed, { worktree: id(workspace), tabId: tab.id })
        if (reply.ok || !path || !shouldReadMarkdownFromDiskAfterReadTabFailure(reply)) {
          return projectMarkdown(markdownTabRead.interpret(reply))
        }
      }
      const request = createMobileFilePreviewRequest(target?.worktreeId ?? workspace.id, path)
      const image = request.method === 'files.readPreview'
      const result = await accept(image ? filePreviewImageRead : filePreviewTextRead, port, request.params)
      guard()
      if (image) {
        const mime = text(result.mimeType)
        if (!isKnownRasterImageMimeType(mime) || !/^[A-Za-z0-9+/]+={0,2}$/.test(result.content ?? '')) {
          throw new Error('无法解码这张图片。')
        }
        return { content: '', uri: `data:${mime};base64,${result.content}`, mimeType: mime, truncated: false, version: '' }
      }
      if (result.isBinary) throw new Error('暂时无法预览这个文件类型。')
      return projectDiskPreview(path, result)
    },
    async saveFile(workspace, tab, content, baseVersion) {
      if (tab.type !== 'markdown' || !baseVersion) throw new Error('请先读取完整的 Markdown 文档。')
      const result = await execute(markdownTabSave, scoped(workspace), { worktree: id(workspace), tabId: tab.id,
        baseVersion, content }, mutationPolicy)
      return projectMarkdown(result)
    },
    mediaType(path) { return mobileFileMediaMime(path) ?? '' },
    media(workspace, path, action, mimeType) {
      return device.openFileMedia({ action, worktreeId: workspace.id, relativePath: path, executionHost: workspace.executionHost, mimeType })
    },
    cancelMedia() { return device.openFileMedia({ action: 'cancel' }) },
    async canUploadFiles(workspace) {
      try {
        const status = await readHostStatusReply(scoped(workspace))
        const caps = readProbedHostCapabilities(status)
        return caps?.includes(STAGED_FILE_UPLOAD_RUNTIME_CAPABILITY) === true &&
          caps?.includes(FILE_MUTATION_OWNERSHIP_RUNTIME_CAPABILITY) === true
      } catch { return false }
    },
    async pickFilesToUpload() {
      let picked
      try {
        picked = await device.serve('native.media.pick', { source: 'files', multiple: true })
      } catch (error) {
        const code = error?.code
        if (code === 'native_media_too_large') {
          throw new Error(`暂不支持上传超过 ${Math.floor(MOBILE_PICKED_FILE_MAX_BYTES / (1024 * 1024))} MB 的文件。`)
        }
        if (code === 'native_media_handle_cap') {
          throw new Error(`一次最多同时上传 ${BRIDGE_MEDIA_MAX_LIVE_HANDLES} 个文件。`)
        }
        throw error
      }
      const items = Array.isArray(picked?.items) ? picked.items : []
      const results = []
      for (const item of items) {
        let name = 'file'
        try {
          const reply = await device.serve('native.media.name', { handle: item.handle })
          if (typeof reply?.name === 'string' && reply.name.trim()) name = reply.name.trim()
        } catch {}
        const id = randomUUID()
        const file = toStagedUploadFile(device, item, name)
        stagedUploads.set(id, file)
        results.push({ id, name, byteLength: item.byteLength })
      }
      return results
    },
    async uploadPickedFile(workspace, uploadId, parent, keepBoth, onProgress) {
      const file = stagedUploads.get(uploadId)
      if (!file) return { status: 'failed', path: '', copyName: '', message: '文件已失效，请重新选择。' }
      const port = scoped(workspace)
      const target = { exec: workspace.executionHost || LOCAL_EXECUTION_HOST_ID, worktree: workspace.id }
      const events = { progress: (sent) => { if (typeof onProgress === 'function') onProgress(sent) } }
      try {
        if (keepBoth) {
          const path = await uploadStagedFileAsCopy(port, target, file, parent, events)
          stagedUploads.delete(uploadId)
          await file.release()
          return { status: 'uploaded', path, copyName: '', message: '' }
        }
        const path = childPathOf(parent, file.name)
        await uploadStagedFile(port, target, file, path, events)
        stagedUploads.delete(uploadId)
        await file.release()
        return { status: 'uploaded', path, copyName: '', message: '' }
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error)
        if (error instanceof UploadUnconfirmedError) {
          stagedUploads.delete(uploadId)
          await file.release()
          return { status: 'unconfirmed', path: '', copyName: '', message: '无法确认上传结果，请刷新文件夹核对。' }
        }
        if (!keepBoth && isFileExistsErrorMessage(message)) {
          const copyName = (await firstFreeCopyName(port, target, parent, file.name)) ?? ''
          return { status: 'clash', path: '', copyName, message: '' }
        }
        stagedUploads.delete(uploadId)
        await file.release()
        return { status: 'failed', path: '', copyName: '', message: message || '上传失败。' }
      }
    },
    async releasePickedFile(uploadId) {
      const file = stagedUploads.get(uploadId)
      stagedUploads.delete(uploadId)
      await file?.release()
    },
    async git(workspace) {
      const result = await execute(gitStatusHostPayloadRead, scoped(workspace), { worktree: id(workspace) })
      return { ...result, shouldForcePush: shouldForcePushWithLeaseForUpstream(result.upstreamStatus),
        entries: result.entries.map((entry) => ({ ...entry, resolutions: getConflictResolutions(entry),
          canStage: canStageStatusEntry(entry), canUnstage: canUnstageStatusEntry(entry), canDiscard: canDiscardStatusEntry(entry) })) }
    },
    async localBranches(workspace) {
      const reply = await scoped(workspace).sendRequest('git.localBranches', { worktree: id(workspace) }, mutationPolicy)
      if (!reply.ok || !Array.isArray(reply.result?.branches)) throw new Error(reply.error?.message || '无法读取本地分支。')
      const { current, branches, worktreePaths } = reply.result
      return branches.filter((branch) => typeof branch === 'string' && branch).map((branch) => ({
        id: branch, title: branch, detail: branch === current ? '当前分支' : worktreePaths?.[branch] ? '已在其他工作区使用' : '',
        enabled: branch !== current && !worktreePaths?.[branch]
      }))
    },
    async checkoutBranch(workspace, snapshot, branch) {
      const port = scoped(workspace)
      const params = { worktree: id(workspace) }
      const generation = client.getGeneration()
      const beforeSend = () => {
        if (client.getState() !== 'connected' || client.getGeneration() !== generation) throw new Error('连接已变更，请刷新 Git 状态。')
      }
      const options = { ...mutationPolicy, beforeSend }
      const status = await execute(gitStatusHostPayloadRead, port, params, options)
      if (status.readError || status.conflictOperation || status.head !== snapshot.head || status.branch !== snapshot.branch) {
        throw new Error('当前分支或 Git 状态已变更，请刷新。')
      }
      const listing = await port.sendRequest('git.localBranches', params, options)
      if (!listing.ok || !Array.isArray(listing.result?.branches) || !listing.result.branches.includes(branch) ||
        listing.result.current === branch || listing.result.worktreePaths?.[branch]) throw new Error('所选分支已不可切换，请刷新。')
      const reply = await port.sendRequest('git.checkout', { ...params, branch }, options)
      if (!reply.ok || reply.result?.ok !== true) throw new Error(reply.error?.message || '桌面未确认分支已切换。')
    },
    async gitConflict(workspace, expected, action, entry) {
      const port = scoped(workspace)
      const generation = client.getGeneration()
      const beforeSend = () => {
        if (client.getState() !== 'connected' || client.getGeneration() !== generation) throw new Error('连接已变更，请刷新 Git 状态。')
      }
      beforeSend()
      const params = { worktree: id(workspace) }
      const status = await execute(gitStatusHostPayloadRead, port, params, { ...mutationPolicy, beforeSend })
      beforeSend()
      if (status.readError || status.head !== expected.head || status.conflictOperation !== expected.conflictOperation) {
        throw new Error('Git 冲突状态已变更，请刷新。')
      }
      let method
      if (entry) {
        const match = status.entries.find((row) => row.path === entry.path && row.status === entry.status && row.conflictKind === entry.conflictKind)
        if (!match || !getConflictResolutions(match).includes(action)) throw new Error('该文件的冲突状态已变更，请刷新。')
        method = 'git.resolveConflict'
        params.filePath = entry.path
        params.resolution = action
      } else if (action === 'complete' && status.conflictOperation === 'merge' && !status.didHitLimit &&
        !status.entries.some((row) => row.conflictStatus === 'unresolved')) {
        method = 'git.completeMerge'
      } else if (action === 'abort' && ['merge', 'rebase'].includes(status.conflictOperation)) {
        method = status.conflictOperation === 'merge' ? 'git.abortMerge' : 'git.abortRebase'
      } else throw new Error('当前 Git 状态无法执行此操作。')
      try {
        const reply = await port.sendRequest(method, params, { ...mutationPolicy, beforeSend })
        if (isMobileGitUnavailableReply(reply)) throw new Error('更新运行此工作区的桌面 Orca 后可在手机处理冲突。')
        if (!reply.ok || reply.result?.success === false || (action === 'complete' && reply.result?.success !== true)) {
          throw new Error(reply.error?.message || reply.result?.error || '桌面未完成 Git 操作。')
        }
        return ''
      } catch (error) {
        if (isRpcDeliveryUnknown(error)) return '桌面未确认结果，请刷新 Git 状态后核对。'
        throw error
      }
    },
    async branchChanges(workspace, upstreamName) {
      const port = scoped(workspace)
      const settings = await execute(sourceControlSettingsRead, port).catch(() => null)
      const result = await readBranchCompareOutcome(port, workspace.id, {
        compareAgainstUpstream: settings?.value?.compareAgainstUpstream === true,
        upstreamName
      })
      if (result.kind === 'unavailable') return null
      if (result.kind === 'failed') throw new Error(result.message)
      const { summary, entries } = result.result
      if (!canOpenMobileBranchCompareDiff(summary)) {
        const messages = { 'invalid-base': '目标分支无效。', 'unborn-head': '当前分支还没有提交。', 'no-merge-base': '找不到共同提交。' }
        throw new Error(summary.errorMessage || messages[summary.status] || '无法对比分支。')
      }
      return {
        baseRef: summary.baseRef, baseOid: summary.baseOid ?? '', headOid: summary.headOid, mergeBase: summary.mergeBase,
        commitsAhead: summary.commitsAhead ?? -1, files: [...(entries ?? [])].sort((a, b) => compareFileNames(a.path, b.path))
      }
    },
    async branchDiff(workspace, comparison, entry) {
      const { baseRef, baseOid, headOid, mergeBase } = comparison
      if (!headOid || !mergeBase || !comparison.files.some((file) => file.path === entry.path && file.oldPath === entry.oldPath)) {
        throw new Error('请重新加载分支变更。')
      }
      return diffText(await execute(reviewBranchFileDiffRead, scoped(workspace), {
        worktree: id(workspace), filePath: entry.path, ...(entry.oldPath ? { oldPath: entry.oldPath } : {}),
        compare: { baseRef, ...(baseOid ? { baseOid } : {}), headOid, mergeBase }
      }))
    },
    async stage(workspace, entry) {
      const port = scoped(workspace)
      const worktree = id(workspace)
      if (canUnstageStatusEntry(entry) && entry.status === 'renamed' && entry.oldPath) {
        await execute(reviewGitBulkUnstage, port, { worktree, filePaths: [entry.path, entry.oldPath] }, mutationPolicy)
      } else if (canUnstageStatusEntry(entry) || canStageStatusEntry(entry)) {
        await execute(entry.area === 'staged' ? reviewGitUnstage : reviewGitStage, port, { worktree, filePath: entry.path }, mutationPolicy)
      } else throw new Error('当前不能暂存或取消暂存此文件。')
    },
    async bulkStage(workspace, snapshot, stage) {
      const port = scoped(workspace)
      const worktree = id(workspace)
      const generation = client.getGeneration()
      const beforeSend = () => {
        if (client.getState() !== 'connected' || client.getGeneration() !== generation) throw new Error('连接已变更，请刷新 Git 状态。')
      }
      const options = { ...mutationPolicy, beforeSend }
      const status = await execute(gitStatusHostPayloadRead, port, { worktree }, options)
      if (status.readError || status.head !== snapshot.head || status.branch !== snapshot.branch || status.conflictOperation !== snapshot.conflictOperation) {
        throw new Error('当前分支或 Git 状态已变更，请刷新。')
      }
      if (stage && status.didHitLimit === true) {
        const receipt = await execute(gitBulkStageRun, port, { worktree, filePaths: [], scope: 'all' }, options)
        requireGitStageWorktreeScopeReceipt(receipt, 'all')
        return
      }
      const filePaths = [...new Set(stage
        ? [...getStageAllPaths(status.entries, 'unstaged'), ...getStageAllPaths(status.entries, 'untracked')]
        : getUnstageAllPaths(status.entries))]
      if (!filePaths.length) throw new Error(stage ? '没有可暂存的文件。' : '没有可取消暂存的文件。')
      await execute(stage ? gitBulkStageRun : reviewGitBulkUnstage, port, { worktree, filePaths }, options)
    },
    async discard(workspace, snapshot, entry) {
      const port = scoped(workspace)
      const worktree = id(workspace)
      const generation = client.getGeneration()
      const beforeSend = () => {
        if (client.getState() !== 'connected' || client.getGeneration() !== generation) throw new Error('连接已变更，请刷新 Git 状态。')
      }
      const options = { ...mutationPolicy, beforeSend }
      const status = await execute(gitStatusHostPayloadRead, port, { worktree }, options)
      const unchanged = status.entries.some((row) => row.path === entry.path && row.area === entry.area &&
        row.status === entry.status && row.oldPath === entry.oldPath && canDiscardStatusEntry(row))
      if (status.readError || status.head !== snapshot.head || status.branch !== snapshot.branch ||
          status.conflictOperation !== snapshot.conflictOperation || !unchanged) throw new Error('文件或 Git 状态已变更，请刷新后重新确认。')
      try {
        const result = await execute(reviewGitDiscard, port, { worktree, filePath: entry.path }, options)
        if (result?.ok !== true) throw new Error(result?.error || '桌面未确认丢弃结果，请刷新 Git 状态。')
        return ''
      } catch (error) {
        if (isRpcDeliveryUnknown(error)) return '桌面未确认丢弃结果，请刷新 Git 状态后核对。'
        throw error
      }
    },
    async commit(workspace, message) {
      const result = await execute(gitCommitRun, scoped(workspace), { worktree: id(workspace), message }, mutationPolicy)
      if (!result.success) throw new Error(text(result.error) || '桌面提交未成功。')
    },
    async canGenerateCommitMessage(workspace) {
      const settings = await execute(sourceControlSettingsRead, scoped(workspace)).catch(() => null)
      return settings?.value?.sourceControlAiEnabled !== false
    },
    async generateCommitMessage(workspace) {
      const result = await requestMobileCommitMessage(scoped(workspace), workspace.id)
      if (result.success) return result.message
      if (result.canceled) return ''
      throw new Error(result.error || '无法生成提交说明。')
    },
    cancelCommitMessage(workspace) { return cancelMobileCommitMessage(scoped(workspace), workspace.id) },
    async syncGit(workspace, action) {
      const port = scoped(workspace)
      const worktree = id(workspace)
      const mode = typeof action === 'boolean' ? (action ? 'push' : 'fast-forward') : action
      if (mode === 'push') {
        await execute(gitPushRun, port, { worktree }, mutationPolicy)
      } else if (mode === 'force-push') {
        await execute(gitPushRun, port, { worktree, forceWithLease: true }, mutationPolicy)
      } else if (mode === 'publish') {
        await execute(gitPushRun, port, { worktree, publish: true }, mutationPolicy)
      } else if (mode === 'fast-forward') {
        await execute(gitFastForwardRun, port, { worktree }, mutationPolicy)
      } else if (mode === 'fetch' || mode === 'pull') {
        const reply = await port.sendRequest(mode === 'fetch' ? 'git.fetch' : 'git.pull', { worktree }, mutationPolicy)
        if (!reply.ok || reply.result?.success === false) {
          throw new Error(reply.error?.message || reply.result?.error || (mode === 'fetch' ? '桌面获取失败。' : '桌面拉取失败。'))
        }
      } else {
        throw new Error('不支持的 Git 操作。')
      }
    },
    async diff(workspace, entry) {
      const staged = entry.area === 'staged'
      const result = await execute(reviewFileDiffRead, scoped(workspace), { worktree: id(workspace), filePath: entry.path, staged,
        ...(staged && entry.oldPath ? { oldPath: entry.oldPath } : {}) })
      return diffText(result)
    },
    history(workspace) {
      const port = scoped(workspace)
      let pages = null
      return {
        async list(more) {
          if (!more || pages?.hasMore) {
            const previous = more ? pages : null
            const result = await fetchMobileGitHistory(port, workspace.id, previous ? { baseRef: null, skip: previous.nextSkip } : undefined)
            if (previous && result.skip !== previous.nextSkip) {
              pages = { ...previous, hasMore: false }
            } else {
              pages = appendMobileGitHistoryPage(previous, result)
            }
          }
          return { hasMore: pages?.hasMore === true, rows: (pages?.items ?? []).map((item) => ({
            ...toMobileCommitRow(item, Date.now(), translate), message: item.message || item.subject || '',
            insertions: item.statistics?.insertions ?? 0, deletions: item.statistics?.deletions ?? 0
          })) }
        },
        async detail(commit) {
          const [result, url] = await Promise.all([
            execute(gitCommitCompareRead, port, { worktree: id(workspace), commitId: commit }),
            execute(gitRemoteCommitUrlRead, port, { worktree: id(workspace), sha: commit }).catch(() => null)
          ])
          if (result.summary?.status && result.summary.status !== 'ready') {
            throw new Error(result.summary.errorMessage || '无法读取提交文件。')
          }
          return { parent: result.summary?.parentOid ?? null, hasParent: result.summary?.parentOid !== undefined,
            url: typeof url === 'string' && /^https?:\/\//i.test(url) ? url : '', files: result.entries.map((entry) => ({
              path: entry.path, oldPath: entry.oldPath ?? '', added: entry.added ?? 0, removed: entry.removed ?? 0
            })) }
        },
        async diff(commit, parent, file) {
          return diffText(await execute(reviewCommitFileDiffRead, port, { worktree: id(workspace), filePath: file.path,
            commitOid: commit, ...(parent ? { parentOid: parent } : {}), ...(file.oldPath ? { oldPath: file.oldPath } : {}) }))
        }
      }
    },
    async catalog(kind) {
      if (kind === 'bots') {
        const [listing, servers] = await Promise.all([accept(botsListRead, client, {}), reachableServers()])
        const remote = await Promise.all(servers.map(async ({ hostId, label }) => {
          const listing = await accept(botsListRead, scoped({ executionHost: hostId }), {}).catch(() => null)
          return { listing, executionHost: hostId, label }
        }))
        bots.clear()
        return [{ listing, executionHost: '', label: '' }, ...remote].flatMap(({ listing, executionHost, label }) =>
          (listing?.bots ?? []).map((bot) => {
            const id = composeWorktreeHostIdentity(executionHost || undefined, bot.id)
            bots.set(id, { bot, executionHost })
            return { id, title: bot.name, detail: [label, bot.agent].filter(Boolean).join(' · '), enabled: !bot.paused }
          }))
      }
      throw new Error('无法打开此列表。')
    },
    accounts(publish) { return openAccounts(client, publish) },
    botGroups() { return manageBotGroups(client) },
    group(id, thread, publish, report) { return openBotGroup(client, id, thread, publish, report, device) },
    async botComputers() {
      const servers = await reachableServers()
      return [{ id: '', title: '此电脑', detail: '' }, ...servers.map(({ hostId, label }) => ({ id: hostId, title: label, detail: '' }))]
    },
    async botAgentOptions(executionHost) {
      const routed = scoped({ executionHost })
      const [desktopStatus, listing] = await Promise.all([
        readHostStatusReply(client), accept(botsListRead, routed, {})
      ])
      if (!listing.enabled) throw new Error('这台电脑关闭了 Bots。')
      const status = executionHost ? await readHostStatusReply(routed) : desktopStatus
      if (!readProbedHostCapabilities(desktopStatus)?.includes(BOTS_CREATE_RUNTIME_CAPABILITY) ||
          !readProbedHostCapabilities(status)?.includes(BOTS_CREATE_RUNTIME_CAPABILITY)) {
        throw new Error('当前 Orca 版本不支持从手机创建 Bot。')
      }
      const { agents, defaultAgent } = await readNewBotAgentChoices(routed)
      const supportsPackages = readProbedHostCapabilities(status)?.includes(BOTS_TEMPLATES_RUNTIME_CAPABILITY)
      const names = listing.bots.map((bot) => bot.name)
      const templates = BOT_TEMPLATES.filter((template) => supportsPackages || isLegacyBotTemplateId(template.id))
        .map((template) => {
          const { id, name, line, mascot, category, example, firstChat, needsSetup } = template
          const includes = [
            ...template.skills.map((skill) => ({ id: `skill:${skill}`, title: botTemplateSkillName(skill, translate),
              detail: botTemplateSkillLine(skill, translate) })),
            ...template.schedules.map((schedule) => {
              const { when, what } = botTemplateScheduleWords(template, schedule, translate)
              return { id: `schedule:${schedule.id}`, title: when, detail: `${what} · 已关闭` }
            }),
            ...template.events.map((event) => {
              const { trigger, action } = botTemplateEventWords(template, event, translate)
              return { id: `event:${event.id}`, title: trigger, detail: [action, '在首次聊天中设置'].filter(Boolean).join(' · ') }
            }),
            ...template.connectors.map((kind) => ({ id: `connector:${kind}`, title: BOT_CONNECTOR_NAMES[kind], detail: '未连接' }))
          ]
          return { id, name: freeBotName(name, names), title: name, description: line, mascot, category,
            examples: example, firstChat, needsSetup: needsSetup ?? '', includes }
        })
      return { agents: agents.map((id) => ({ id, title: botAgentLabel(id), detail: '' })),
        defaultAgent: defaultAgent ?? agents[0] ?? '', templates }
    },
    async botImportChoices(executionHost) {
      const generation = client.getGeneration()
      const current = { generation, executionHost, candidates: new Map(), directories: new Map() }
      importIndex = current
      const reply = await scoped({ executionHost }).sendRequest('bots.import.sources', {}, mutationPolicy)
      if (importIndex !== current || generation !== client.getGeneration() || client.getState() !== 'connected') {
        throw new Error('电脑已切换，请重新读取导入来源。')
      }
      if (!reply.ok || !Array.isArray(reply.result?.sources)) throw new Error(reply.error?.message || '无法读取导入来源。')
      return reply.result.sources.filter((source) => source && typeof source === 'object').flatMap(({ app, bots }) => {
        if (!['openclaw', 'hermes', 'openbot'].includes(app) || !Array.isArray(bots)) return []
        return bots.filter((bot) => bot && typeof bot === 'object').flatMap((bot) => {
          const result = BotImportFromSchema.safeParse({ app, path: bot.absolutePath, agent: bot.agent })
          if (!result.success || typeof bot.name !== 'string' || !bot.name.trim()) return []
          const id = String(current.candidates.size)
          const previous = typeof bot.importedAs?.botId === 'string' && typeof bot.importedAs?.name === 'string'
            ? { id: bot.importedAs.botId, name: bot.importedAs.name } : undefined
          current.candidates.set(id, { source: { ...result.data, name: bot.name.trim().slice(0, 200) }, previous })
          const detail = previous ? `${BOT_IMPORT_APP_LABELS[app]} · 已导入为 ${previous.name}` : BOT_IMPORT_APP_LABELS[app]
          return [{ id, title: bot.name, detail, enabled: !previous }]
        })
      })
    },
    botExportPrompt() { return BOT_IMPORT_EXPORT_PROMPT },
    async botImportDirectory(executionHost, id) {
      const index = importIndex
      const check = () => {
        if (!index || index !== importIndex || index.executionHost !== executionHost || index.generation !== client.getGeneration() ||
          client.getState() !== 'connected') throw new Error('电脑已切换，请重新打开导入。')
      }
      check()
      const port = scoped({ executionHost })
      const browse = async (path) => {
        const reply = await port.sendRequest('files.browseServerDir', { path }, { ...mutationPolicy, beforeSend: check })
        check()
        if (!reply.ok || typeof reply.result?.resolvedPath !== 'string' || !Array.isArray(reply.result.entries) ||
          !['win32', 'posix'].includes(reply.result.pathFlavor)) throw new Error(reply.error?.message || '无法读取文件夹。')
        return reply.result
      }
      const child = (directory, name) => {
        const separator = directory.pathFlavor === 'win32' ? '\\' : '/'
        return directory.resolvedPath.endsWith(separator) ? `${directory.resolvedPath}${name}` : `${directory.resolvedPath}${separator}${name}`
      }
      let directory
      if (!id) {
        const home = await browse('~')
        index.directories.set('home', home.resolvedPath)
        directory = await browse(child(home, 'Downloads')).catch(() => home)
      } else {
        const path = index.directories.get(id)
        if (!path) throw new Error('请从电脑文件夹中选择导出目录。')
        directory = await browse(path)
      }
      check()
      const result = BotImportFromSchema.safeParse({ app: 'export', path: directory.resolvedPath })
      const candidate = `export:${index.candidates.size}`
      const name = botNameFromExportFolder(directory.resolvedPath) || ''
      if (result.success) index.candidates.set(candidate, { source: result.data })
      const entries = directory.entries.filter((entry) => typeof entry?.name === 'string' && !entry.name.startsWith('.'))
      const folders = entries.filter((entry) => entry.isDirectory === true && entry.name && !/[\\/\0]/.test(entry.name))
        .map((entry) => {
          const key = `folder:${index.directories.size}`
          index.directories.set(key, child(directory, entry.name))
          return { id: key, title: entry.name, detail: '' }
        })
      return { id: result.success ? candidate : '', title: name, detail: directory.resolvedPath, count: entries.length, folders }
    },
    shuffleBotMascot(current) { return randomMascotAvatar(current ? mascotAvatar(current) : null).slice('mascot:'.length) },
    async continueBotImport(executionHost, id) {
      const index = importIndex
      const candidate = index?.candidates.get(id)
      const previous = candidate?.previous
      const beforeSend = () => {
        if (!index || index !== importIndex || index.executionHost !== executionHost ||
            client.getGeneration() !== index.generation || client.getState() !== 'connected') {
          throw new Error('连接或导入来源已变更。')
        }
      }
      beforeSend()
      if (!previous) throw new Error('没有可打开的原 Bot。')
      const port = scoped({ executionHost })
      const options = { ...mutationPolicy, beforeSend }
      const listing = await accept(botsListRead, port, {}, options)
      beforeSend()
      const bot = listing.enabled ? listing.bots.find((row) => row.id === previous.id) : undefined
      if (!bot) throw new Error('原 Bot 已不可用。可以填写新名称再次导入。')
      const reply = await port.sendRequest('bots.chat.open', { botId: bot.id }, options)
      beforeSend()
      const sessionId = reply.ok ? text(reply.result?.sessionId) || bot.chatSessionId : bot.chatSessionId
      if (!sessionId) throw new Error(reply.error?.message || '无法打开原 Bot 的主聊天。')
      const { app, name } = candidate.source
      return { workspace: { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost },
        sessionId, draft: `请从 ${BOT_IMPORT_APP_LABELS[app]} 中的 ${name} 导入新增内容。` }
    },
    async createBot(executionHost, name, purpose, agent, mascot, templateId, importId, exportReply = '') {
      name = name.trim()
      purpose = purpose.trim()
      if (!name || name.length > BOT_NAME_MAX_LENGTH || purpose.length > BOT_PURPOSE_MAX_LENGTH ||
          !isBotAgent(agent) || !isBotMascotId(mascot)) throw new Error('请检查 Bot 名称、用途和 Agent。')
      const routed = scoped({ executionHost })
      let params = purpose ? proposalCreateParams({ name, purpose }, agent, { templatePackages: false }) : { name, agent }
      let policy = mutationPolicy
      if (importId !== undefined) {
        const index = importIndex
        const importFrom = index?.executionHost === executionHost ? index.candidates.get(importId)?.source : undefined
        if (!importFrom) throw new Error('请重新选择导入来源。')
        const beforeSend = () => {
          if (importIndex !== index || client.getState() !== 'connected' || client.getGeneration() !== index.generation) {
            throw new Error('连接或导入来源已变更。')
          }
        }
        beforeSend()
        policy = { ...mutationPolicy, beforeSend }
        if (exportReply.length > BOT_IMPORT_REPLY_MAX) throw new Error('原 Bot 的回复太长。')
        params = { name, agent, importFrom: importFrom.app === 'export'
          ? { ...importFrom, name, ...(exportReply.trim() ? { reply: exportReply.trim() } : {}) } : importFrom }
      }
      if (templateId && importId === undefined) {
        const template = botTemplate(templateId)
        if (!template) throw new Error('找不到这个 Bot 模板。')
        const templatePackages = readProbedHostCapabilities(await readHostStatusReply(routed))?.includes(BOTS_TEMPLATES_RUNTIME_CAPABILITY) === true
        if (!templatePackages && !isLegacyBotTemplateId(templateId)) throw new Error('这台电脑的 Orca 版本不支持这个模板。')
        params = proposalCreateParams(templateProposal(template, { name }), agent, { templatePackages, templateNameShown: template.name })
      }
      const { bot } = await execute(botCreate, routed, { ...params, avatar: mascotAvatar(mascot) }, policy)
      return { workspace: { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost },
        sessionId: await openBotHome(executionHost, bot.id, bot.chatSessionId) }
    },
    openBotHome,
    botItems(id) {
      const target = bots.get(id)
      if (!target) throw new Error('请刷新 Bots 列表。')
      return openBotItems(scoped(target), target.bot, target.executionHost, device, pairedHostId)
    },
    botChats(id) {
      const target = bots.get(id)
      if (!target) throw new Error('请刷新 Bots 列表。')
      return openBotChats(scoped(target), target.bot, target.executionHost, (botId, session) => openBotHome(target.executionHost, botId, session),
        (worktree, session, agent) => forgetBotChat(target.executionHost, worktree, session, agent))
    },
    async botActivity(workspace) {
      const port = scoped(workspace)
      const generation = port.getGeneration()
      const listing = await accept(botsListRead, port, {}, mutationPolicy)
      const bot = listing.bots.find((entry) => botHomeWorktreeId(entry) === workspace.id)
      if (!bot || port.getGeneration() !== generation) throw new Error('无法读取此 Bot。')
      const host = workspace.executionHost
      return { items: openBotItems(port, bot, host, device), chats: openBotChats(port, bot, host, (botId, session) => openBotHome(host, botId, session),
        (worktree, session, agent) => forgetBotChat(host, worktree, session, agent)) }
    },
    botSettings(id) {
      const target = bots.get(id)
      if (!target) throw new Error('请刷新 Bots 列表。')
      const port = scoped(target)
      const generation = client.getGeneration()
      const guard = () => {
        if (client.getState() !== 'connected' || client.getGeneration() !== generation || !bots.has(id)) {
          throw new Error('连接或 Bot 已变更，请从列表重新打开。')
        }
      }
      const params = { botId: target.bot.id }
      const policy = { ...mutationPolicy, beforeSend: guard }
      const project = (bot) => ({ name: bot.name, folder: bot.folder, agent: botAgentLabel(bot.agent), agentId: bot.agent, active: !bot.paused,
        avatar: bot.avatar?.startsWith('mascot:') && isBotMascotId(bot.avatar.slice(7)) ? bot.avatar.slice(7) : '',
        permission: bot.permissionMode ?? '', notifications: bot.notifications, google: bot.google === true, github: bot.github != null,
        linear: botLinearWorkspaces(bot).map((row) => ({ id: row.workspaceId, title: row.workspaceName || row.urlKey, detail: row.urlKey })) })
      async function load() {
        guard()
        const listing = await accept(botsListRead, port, {}, policy)
        guard()
        const bot = listing.bots.find((row) => row.id === params.botId)
        if (!bot) throw new Error('此 Bot 已不可用。')
        return bot
      }
      async function readAgents() {
        const reply = await port.sendRequest('bots.agentChoices', {}, policy)
        guard()
        if (!reply.ok || !Array.isArray(reply.result?.agents)) throw new Error(reply.error?.message || '无法读取电脑可用的 Agent。')
        return reply.result.agents.filter(isBotAgent)
      }
      let offered
      let googleRead
      let googleAttempt = 0
      let googlePending = false
      let cancelGoogle = null
      let connectorAttempt = 0
      let connectorPending = false
      let cancelConnector
      async function readLinear() {
        const result = await execute(linearStateRead, port, undefined, policy)
        guard()
        if (!result.ok) throw new Error(result.error === 'linear_off' ? '这台电脑未启用 Linear。' : result.error)
        return result.value
      }
      const connectorPeople = (members) => members.map((member) => ({ id: JSON.stringify([member.id, member.workspaceId ?? '']),
        title: member.name, detail: member.handle ?? '' }))
      function linearView(bot, state) {
        const attached = botLinearWorkspaces(bot)
        const link = new URL(state.installUrl)
        const installUrl = link.protocol === 'https:' && !link.username && !link.password ? link.href : ''
        const rows = state.workspaces.map((row) => ({ id: row.workspaceId, title: row.name || row.urlKey, detail: row.urlKey,
          installed: row.installed, account: row.userName, attached: attached.some((entry) => entry.workspaceId === row.workspaceId),
          defaultBot: row.defaultBotId ?? '', people: connectorPeople(linearMembersOf(bot.members, row.workspaceId)) }))
        for (const row of attached) {
          if (!rows.some((entry) => entry.id === row.workspaceId)) rows.push({ id: row.workspaceId, title: row.workspaceName || row.urlKey,
            detail: row.urlKey, installed: false, account: '', attached: true, defaultBot: '',
            people: connectorPeople(linearMembersOf(bot.members, row.workspaceId)) })
        }
        return { rows, installUrl }
      }
      async function writeConnectorBot(updates, options = policy) {
        const result = await execute(botUpdate, port, { ...params, updates }, options)
        guard()
        if (result.bot.id !== params.botId) throw new Error('桌面返回了另一个 Bot。')
        bots.set(id, { ...target, bot: result.bot })
        return result.bot
      }
      function enableLinear(bot, workspace, options = policy) {
        return writeConnectorBot({ linearWorkspaces: [...botLinearWorkspaces(bot), {
          workspaceId: workspace.workspaceId, workspaceName: workspace.name, urlKey: workspace.urlKey
        }] }, options)
      }
      async function readGitHub() {
        const result = await execute(gitHubStateRead, port, undefined, policy)
        guard()
        if (!result.ok) throw new Error(result.error === 'github_off' ? '这台电脑未启用 GitHub 连接器。' : result.error)
        return result.value
      }
      function gitHubView(bot, state) {
        const url = new URL(state.installUrl)
        const trustedInstall = url.protocol === 'https:' && !url.username && !url.password &&
          (url.hostname === 'github.com' || url.hostname.endsWith('.github.com'))
        const removed = new Set(bot.github?.removedInstallationIds ?? [])
        const accounts = gitHubLinkedAccounts(state).map((row) => ({ id: row.userId, title: `@${row.login}`, detail: '',
          installations: row.installations, defaultBot: row.defaultBotId ?? '' }))
        return { enabled: bot.github != null, installUrl: trustedInstall ? url.href : '', ghSignedOut: state.gh === 'signed-out', accounts,
          orgs: state.installations.filter((row) => !removed.has(row.installationId)).map((row) => ({
            id: row.installationId, title: row.accountLogin, detail: '',
            repositories: row.repositories?.map((repo) => repo.fullName) ?? [`${row.accountLogin} 的全部仓库`],
            people: connectorPeople(gitHubMembersOf(bot.members, row.installationId))
          })) }
      }
      async function connectConnector(source, switchAccount, showPage, onLinked) {
        const title = source === 'github' ? 'GitHub' : 'Linear'
        if (connectorPending) throw new Error('正在连接。')
        connectorPending = true
        const attempt = ++connectorAttempt
        const current = () => attempt === connectorAttempt
        const signInPolicy = { ...policy, beforeSend: () => {
          guard()
          if (!current()) throw new Error(`已取消 ${title} 登录。`)
        } }
        let browserOpened = false
        try {
          const bot = await load()
          if (!current()) return null
          const started = await beginConnect(port, source, switchAccount)
          if (!current()) return null
          if (!started.ok) throw new Error(started.error)
          cancelConnector = started.trip.cancel
          const url = new URL(started.trip.url)
          if (url.protocol !== 'https:' || url.username || url.password) throw new Error(`桌面返回了无法使用的 ${title} 登录地址。`)
          const workspace = { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost: target.executionHost }
          const opened = await execute(sessionBrowserTabCreate, port, { worktree: `id:${workspace.id}`, url: url.href, activate: true }, signInPolicy)
          if (!current()) return null
          if (!opened.browserPageId) throw new Error(`桌面未能打开 ${title} 登录页。`)
          browserOpened = true
          showPage({ workspace, tab: { id: opened.browserPageId, type: 'browser', title, active: true, terminal: '',
            incarnationId: '', sessionId: '', relativePath: '', browserPageId: opened.browserPageId, url: url.origin, paneKey: '' } })
          const deadline = Date.now() + TRIP_MS
          while (current() && Date.now() < deadline) {
            guard()
            const asked = Date.now()
            const result = await started.trip.wait()
            if (!current() || result?.status === 'idle') return null
            if (result?.status === 'linked') return await onLinked(result.link, current, signInPolicy)
            if (result?.status === 'failed') throw new Error(result.error === 'loopback_unavailable' ? `请在所属电脑的 Orca 中完成 ${title} 登录。` : result.error)
            if (Date.now() - asked < RETRY_MS) await pause()
          }
          if (current()) throw new Error(`${title} 登录已超时，请重试。`)
          return null
        } finally {
          if (current() && !browserOpened) cancelConnector?.()
          cancelConnector = undefined
          connectorPending = false
        }
      }
      async function hooks() {
        guard()
        const { hooks } = await execute(webhooksListRead, port, params, policy)
        guard()
        return hooks.filter((hook) => hook.botId === params.botId)
      }
      async function ownedHook(id) {
        const hook = (await hooks()).find((row) => row.hookId === id)
        if (!hook) throw new Error('Webhook 已变更，请刷新。')
        return hook
      }
      const googleAskers = (bot) => botAskerKeys(bot).sort()
      const launchKey = (bot) => JSON.stringify([bot.agent, bot.launch ?? null])
      async function activity() {
        guard()
        const { activity } = await accept(botActivityRead, port, params, policy)
        guard()
        return activity
      }
      async function verifyAutomation(id) {
        const rows = await activity()
        const row = rows.automations.find(({ automation }) => automation.id === id)
        if (!row) throw new Error('此自动化已变更，请刷新。')
        return row.automation
      }
      const automationRun = (run) => ({ id: run.id, title: run.title, status: run.status,
        detail: [automationRunStatusLabel(run.status, translate), automationRunErrorText(run, translate), run.outputSnapshot?.content]
          .filter(Boolean).join('\n'), at: run.startedAt ?? run.scheduledFor })
      return {
        async load() { return project(await load()) },
        async webhooks() {
          return (await hooks()).map((hook) => ({ id: hook.hookId, title: hook.automationName,
            detail: hook.resultsTo === 'chat' ? '结果发送到聊天' : hook.resultsTo === 'thread' ? '结果发送到事件线程' :
              hook.resultsTo === 'none' ? '不发送结果' : botResultsPlace(hook.resultsTo),
            state: hook.state, lastAt: hook.lastCall?.at ?? 0, pending: hook.pendingCalls, online: hook.host === 'online',
            adapter: hook.adapter ?? '', keyGeneration: hook.keyGeneration, deletesAutomation: hook.deletesAutomation === true,
            filters: [hook.filters.textContains, hook.filters.subject, ...(hook.filters.where ?? []).map((row) =>
              [row.path, row.op, ...(row.values ?? [])].join(' '))].filter(Boolean).join(' · '), picks: hook.filters.pick ?? [] }))
        },
        async webhookCalls(hookId) {
          await ownedHook(hookId)
          const { calls } = await execute(webhookCallsRead, port, { hookId }, policy)
          guard()
          return calls.map((row) => row.kind === 'call' ? { id: row.callId, title: row.sample ? '示例调用' : '调用',
            detail: [row.state, row.reason].filter(Boolean).join(' · '), at: row.receivedAt } :
            { id: `${row.kind}:${row.minute}`, title: row.kind === 'duplicate' ? '重复' : row.kind === 'over_budget' ? '超出限制' : '已拒绝',
              detail: `${row.count} 次`, at: row.minute })
        },
        async webhookAction(hookId, action, expectedState, deletesAutomation) {
          const hook = await ownedHook(hookId)
          if (hook.host !== 'online' || hook.state !== expectedState || !!hook.deletesAutomation !== deletesAutomation) {
            throw new Error('Webhook 状态已变更，请刷新后确认。')
          }
          try {
            if (action === 'sample' && hook.state === 'live') {
              const result = await execute(webhookSample, port, { hookId, operationId: randomUUID() }, policy)
              if (!result?.callId) throw new Error('桌面未确认示例发送。')
            } else if (action === 'pause' && ['live', 'paused'].includes(hook.state)) {
              const paused = hook.state === 'live'
              const result = await execute(webhookPause, port, { hookId, paused }, policy)
              if (result?.paused !== paused) throw new Error('桌面未确认状态更新。')
              if (result.pending) return '状态更新正在同步。'
            } else if (action === 'delete') {
              const result = await execute(webhookDelete, port, { hookId }, policy)
              if (!result?.removed) throw new Error('桌面未确认删除。')
              if (result.pending) return '删除正在同步。'
            } else throw new Error('此 Webhook 操作不可用。')
            guard()
            return ''
          } catch (error) {
            if (isRpcDeliveryUnknown(error)) return '桌面未确认操作，请刷新后核对。'
            throw error
          }
        },
        async copyWebhookKey(hookId, generation, what, current) {
          const hook = await ownedHook(hookId)
          if (!current() || hook.keyGeneration !== generation || hook.host !== 'online' || !['url', 'key'].includes(what)) {
            throw new Error('Webhook 密钥已变更，请刷新。')
          }
          const answer = await execute(webhookKeyReveal, port, { hookId }, policy)
          guard()
          if (!current()) return false
          const value = what === 'url' ? answer.url : answer.key
          if (!value) throw new Error('请更新所属电脑的 Orca。')
          await device.serve('native.clipboard.write', { value })
          return true
        },
        async rotateWebhookKey(hookId, generation, stopNow) {
          const hook = await ownedHook(hookId)
          if (hook.host !== 'online' || hook.keyGeneration !== generation) throw new Error('Webhook 密钥已变更，请刷新。')
          const answer = await execute(webhookRotate, port, { hookId, operationId: randomUUID(), stopNow }, policy)
          guard()
          if (typeof answer?.cancelledCalls !== 'number') throw new Error('桌面未确认密钥轮换。')
        },
        async setWebhookSecret(hookId, generation, adapter, secret) {
          const hook = await ownedHook(hookId)
          if (hook.host !== 'online' || hook.keyGeneration !== generation || !WEBHOOK_ADAPTERS.includes(adapter)) {
            throw new Error('Webhook 已变更，请刷新。')
          }
          if (secret !== null && !secret.trim()) throw new Error('请输入签名密钥。')
          if (secret === null && !['standard', 'github'].includes(adapter)) throw new Error('请输入服务方提供的签名密钥。')
          if (secret !== null && adapter === 'github') throw new Error('请选择生成 GitHub 签名密钥。')
          const answer = await execute(webhookSecretSet, port, { hookId, operationId: randomUUID(), adapter,
            ...(secret === null ? { generate: true } : { secret }) }, policy)
          guard()
          if (secret === null && !answer.secret) throw new Error('桌面未确认生成结果。')
          return answer.secret ?? ''
        },
        async webhookDraft(hookId) {
          const bot = await load()
          const hook = hookId ? await ownedHook(hookId) : null
          const draft = hook ? `修改「${hook.automationName}」的触发条件：` : '设置一个 Webhook，在以下情况触发：'
          const sessionId = await openBotHome(target.executionHost, bot.id, bot.chatSessionId)
          guard()
          return { workspace: { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost: target.executionHost },
            sessionId, draft }
        },
        async linear() {
          const [bot, state] = await Promise.all([load(), readLinear()])
          return linearView(bot, state)
        },
        async updateLinear(action, workspaceId, nextBotId = '') {
          const bot = await load()
          const links = botLinearWorkspaces(bot)
          const attached = links.some((entry) => entry.workspaceId === workspaceId)
          const state = action === 'remove' ? null : await readLinear()
          const linked = state?.workspaces.find((entry) => entry.workspaceId === workspaceId)
          if (action === 'enable' && !attached && linked?.installed) {
            return project(await enableLinear(bot, linked))
          }
          if (action === 'remove' && attached) {
            for (const member of bot.members.filter((row) => botMemberSource(row) === 'linear' && row.workspaceId === workspaceId)) {
              await writeConnectorBot(memberRemoval(member))
            }
            const latest = await load()
            return project(await writeConnectorBot({ linearWorkspaces: botLinearWorkspaces(latest).filter((row) => row.workspaceId !== workspaceId) }))
          }
          if (action === 'unlink' && linked && attached) {
            const result = await execute(linearUnlink, port, { workspaceId }, policy)
            if (!result.ok) throw new Error(result.error)
            return project(bot)
          }
          if (action === 'default' && linked?.installed && attached) {
            const listing = await accept(botsListRead, port, {}, policy)
            if (nextBotId && !listing.bots.some((row) => row.id === nextBotId &&
                botLinearWorkspaces(row).some((entry) => entry.workspaceId === workspaceId))) throw new Error('默认 Bot 已变更，请刷新。')
            const result = await execute(linearSetDefaultBot, port, { workspaceId, botId: nextBotId || null }, policy)
            if (!result.ok) throw new Error(result.error)
            return project(bot)
          }
          throw new Error('Linear 工作区状态已变更，请刷新。')
        },
        async linearDefaults(workspaceId) {
          const bot = await load()
          if (!botLinearWorkspaces(bot).some((row) => row.workspaceId === workspaceId)) throw new Error('请刷新 Linear 工作区。')
          const { bots: rows } = await accept(botsListRead, port, {}, policy)
          guard()
          return rows.filter((row) => botLinearWorkspaces(row).some((entry) => entry.workspaceId === workspaceId))
            .map((row) => ({ id: row.id, title: row.name, detail: '' }))
        },
        connectLinear(switchAccount, showPage) {
          return connectConnector('linear', switchAccount, showPage, async (link, current, signInPolicy) => {
            const workspaceId = link?.workspace?.id ?? ''
            const [latest, state] = await Promise.all([load(), readLinear()])
            if (!current()) return null
            const selected = state.workspaces.find((row) => row.workspaceId === workspaceId)
            const enable = !switchAccount && selected?.installed && !botLinearWorkspaces(latest).some((row) => row.workspaceId === workspaceId)
            const bot = enable ? await enableLinear(latest, selected, signInPolicy) : latest
            return current() ? { bot: project(bot), view: linearView(bot, state), workspaceId, enabled: !!enable } : null
          })
        },
        async github() {
          const [bot, state] = await Promise.all([load(), readGitHub()])
          return gitHubView(bot, state)
        },
        connectGitHub(switchAccount, showPage) {
          return connectConnector('github', switchAccount, showPage, async (_link, current, signInPolicy) => {
            const [latest, state] = await Promise.all([load(), readGitHub()])
            if (!current()) return null
            const enable = !switchAccount && latest.github == null && state.account && state.installations.length > 0
            const bot = enable ? await writeConnectorBot({ github: {} }, signInPolicy) : latest
            return current() ? { bot: project(bot), view: gitHubView(bot, state), enabled: !!enable } : null
          })
        },
        async githubDefaults(userId) {
          const [state, listing] = await Promise.all([readGitHub(), accept(botsListRead, port, {}, policy)])
          if (!gitHubLinkedAccounts(state).some((row) => row.userId === userId)) throw new Error('请刷新 GitHub 账户。')
          return listing.bots.filter((row) => row.github != null).map((row) => ({ id: row.id, title: row.name, detail: '' }))
        },
        async updateGitHub(action, targetId, nextBotId = '') {
          const [bot, state] = await Promise.all([load(), readGitHub()])
          if (action === 'enable' && bot.github == null && state.account && state.installations.length) {
            return project(await writeConnectorBot({ github: {} }))
          }
          if (['unlink', 'default'].includes(action) && gitHubLinkedAccounts(state).some((row) => row.userId === targetId)) {
            if (action === 'default' && nextBotId) {
              const listing = await accept(botsListRead, port, {}, policy)
              if (!listing.bots.some((row) => row.id === nextBotId && row.github != null)) throw new Error('默认 Bot 已变更，请刷新。')
            }
            const answer = action === 'unlink' ? await execute(gitHubUnlink, port, { userId: targetId }, policy) :
              await execute(gitHubSetDefaultBot, port, { userId: targetId, botId: nextBotId || null }, policy)
            if (!answer.ok) throw new Error(answer.error)
            return project(bot)
          }
          if (action === 'remove' && bot.github != null) {
            const removed = new Set(bot.github.removedInstallationIds ?? [])
            if (targetId && (removed.has(targetId) || !state.installations.some((row) => row.installationId === targetId))) {
              throw new Error('GitHub 组织已变更，请刷新。')
            }
            if (targetId) removed.add(targetId)
            const partial = !!targetId && state.installations.some((row) => !removed.has(row.installationId))
            for (const member of bot.members.filter((row) => botMemberSource(row) === 'github' && (!partial || row.workspaceId === targetId))) {
              await writeConnectorBot(memberRemoval(member))
            }
            const latest = await load()
            if (latest.github == null) return project(latest)
            const rest = new Set([...removed, ...(latest.github.removedInstallationIds ?? [])])
            return project(await writeConnectorBot({ github: partial && state.installations.some((row) => !rest.has(row.installationId))
              ? { removedInstallationIds: [...rest] } : null }))
          }
          throw new Error('GitHub 连接状态已变更，请刷新。')
        },
        async removeConnectorPerson(provider, workspaceId, personId) {
          const bot = await load()
          let members
          if (provider === 'linear' && botLinearWorkspaces(bot).some((row) => row.workspaceId === workspaceId)) {
            members = linearMembersOf(bot.members, workspaceId)
          } else if (provider === 'github' && bot.github != null && gitHubView(bot, await readGitHub()).orgs.some((row) => row.id === workspaceId)) {
            members = gitHubMembersOf(bot.members, workspaceId)
          }
          const member = members?.find((row) => JSON.stringify([row.id, row.workspaceId ?? '']) === personId)
          if (!member) throw new Error('此成员已变更，请刷新连接器。')
          return project(await writeConnectorBot(memberRemoval(member)))
        },
        cancelConnector(cancelOnHost) {
          connectorAttempt += 1
          if (cancelOnHost) cancelConnector?.()
          cancelConnector = undefined
        },
        async google(check = false) {
          googleRead = undefined
          const [bot, status] = await Promise.all([load(), execute(googleStatusRead, port, check ? { check: true } : {}, policy)])
          guard()
          const accounts = (status.accounts ?? []).map((account) => ({ id: account.email, title: account.email,
            detail: account.status === 'reconnect' ? '需要重新登录' : account.services.map((service) => `${service.service} · ${service.state}`).join(' · '),
            enabled: account.status !== 'reconnect' }))
          const canEnable = !!status.client && accounts.some((account) => account.enabled)
          googleRead = { askers: googleAskers(bot), accounts, allowed: bot.google === true, canEnable, configured: !!status.client }
          return { accounts, defaultAccount: status.defaultAccount ?? '', allowed: googleRead.allowed,
            canEnable, configured: googleRead.configured, askers: botOtherAskers(bot) }
        },
        async connectGoogle(account, showPage) {
          if (!googleRead || googlePending || (account && !googleRead.accounts.some((row) => row.id === account))) {
            throw new Error('请刷新 Google 账户后重试。')
          }
          googlePending = true
          const attempt = ++googleAttempt
          const current = () => attempt === googleAttempt
          let signedIn = false
          try {
            const bot = await load()
            if (!current()) return null
            const workspace = { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost: target.executionHost }
            const status = await execute(googleStatusRead, port, {}, policy)
            if (account && !status.accounts?.some((row) => row.email === account)) throw new Error('Google 账户已变更，请刷新。')
            const caps = readProbedHostCapabilities(await readHostStatusReply(port))
            guard()
            if (!current()) return null
            if (!status.client || !caps?.includes(BOTS_GOOGLE_PHONE_SIGN_IN_RUNTIME_CAPABILITY)) {
              await execute(googleSetupStart, port, { ...params, from: 'add-connector' }, policy)
              if (!current()) return null
              if (status.client) await execute(googleSetupAnswer, port, { ...params, card: 'path', values: ['import'] }, policy)
              if (!current()) return null
              return { workspace, sessionId: await openBotHome(target.executionHost, bot.id, bot.chatSessionId) }
            }
            const started = await beginGoogle(port, account ? { account } : {}, current, (handle) => { cancelGoogle = handle.cancel })
            if (!current() || (!started.ok && started.error === CANCELLED)) return null
            if (!started.ok) throw new Error(started.error)
            guard()
            const url = new URL(started.trip.url)
            if (url.origin !== 'https://accounts.google.com' || url.username || url.password) throw new Error('桌面返回了无法使用的 Google 登录地址。')
            const opened = await execute(sessionBrowserTabCreate, port, { worktree: `id:${workspace.id}`, url: url.href, activate: true },
              { ...policy, beforeSend: () => { guard(); if (!current()) throw new Error('已取消 Google 登录。') } })
            if (!current()) return null
            if (!opened.browserPageId) throw new Error('桌面未能打开 Google 登录页。')
            showPage({ workspace, tab: { id: opened.browserPageId, type: 'browser', title: 'Google', active: true,
              terminal: '', incarnationId: '', sessionId: '', relativePath: '', browserPageId: opened.browserPageId, url: url.origin, paneKey: '' } })
            const deadline = Date.now() + TRIP_MS
            while (current() && Date.now() < deadline) {
              const asked = Date.now()
              const result = await started.trip.wait()
              if (!current()) return null
              if (result?.status === 'linked') { signedIn = true; return null }
              if (result?.status === 'idle') return null
              if (result?.status === 'failed') throw new Error(result.error)
              if (Date.now() - asked < RETRY_MS) await pause()
            }
            if (current()) throw new Error('Google 登录已超时，请重试。')
            return null
          } finally {
            if (!signedIn) cancelGoogle?.()
            cancelGoogle = null
            googlePending = false
          }
        },
        cancelGoogle() {
          googleAttempt += 1
          cancelGoogle?.()
          cancelGoogle = null
        },
        async importGoogle(current) {
          if (!googleRead || googleRead.configured || googlePending) throw new Error('请先刷新 Google 连接状态。')
          await load()
          if (!current()) return false
          const file = await device.pickTextFile(GOOGLE_CLIENT_FILE_MAX_BYTES)
          if (file === null || !current()) return false
          const fresh = await execute(googleStatusRead, port, {}, policy)
          if (fresh.client) throw new Error('这台电脑已配置 Google 应用，请刷新。')
          if (!current()) return false
          try {
            const imported = await execute(googleClientImport, port, { file }, { ...policy,
              beforeSend: () => { guard(); if (!current()) throw new Error('导入已取消。') } })
            if (!text(imported?.client?.clientId)) throw new Error('桌面未确认导入。')
          }
          catch { throw new Error('无法导入 Google 设置文件。请确认文件有效后重试。') }
          googleRead = undefined
          return true
        },
        async disconnectGoogle(account, revoke) {
          const shown = googleRead
          if (!shown?.accounts.some((row) => row.id === account) || googlePending) {
            throw new Error('请先刷新 Google 账户。')
          }
          const status = await execute(googleStatusRead, port, {}, policy)
          const beforeSend = () => {
            guard()
            if (googleRead !== shown || googlePending || !status.accounts?.some((row) => row.email === account)) {
              throw new Error('Google 账户已变更，请刷新后重新确认。')
            }
          }
          beforeSend()
          const result = await execute(googleDisconnect, port, { account, revoke }, { ...policy, beforeSend })
          googleRead = undefined
          if (result?.removed !== account.toLowerCase()) throw new Error('桌面未确认断开此账户，请刷新核对。')
          return revoke && result.revoked !== true ? '这台电脑已断开账户。Google 未确认撤销 Orca 的访问权限。' : ''
        },
        async updateGoogle(action, value) {
          const shown = googleRead
          if (!shown) throw new Error('请先刷新 Google 连接状态。')
          const bot = await load()
          if (shown !== googleRead || shown.allowed !== (bot.google === true) ||
              JSON.stringify(shown.askers) !== JSON.stringify(googleAskers(bot))) throw new Error('Bot 的访问设置已变更，请刷新后重新确认。')
          if (action === 'default' && shown.accounts.some((row) => row.id === value && row.enabled)) {
            const reply = await execute(googleDefaultSet, port, { account: value }, policy)
            if (reply?.defaultAccount !== value) throw new Error('桌面未确认默认 Google 账户。')
          } else if (action === 'access' && (value === 'true' || value === 'false')) {
            const on = value === 'true'
            if (on && !shown.canEnable) throw new Error('请先在电脑上连接 Google。')
            const reply = await execute(googleBotSet, port, { ...params, on, ...(on ? { confirmedAskers: shown.askers } : {}) }, policy)
            if (reply?.bot?.id !== params.botId || reply.bot.google !== on) throw new Error('桌面未确认 Google 访问权限。')
          } else throw new Error('此 Google 操作不可用。')
          guard()
          googleRead = undefined
        },
        async modelOptions() {
          const bot = await load()
          const [agents, choices] = await Promise.all([readAgents(), loadBotModelChoices(port, bot)
            .catch((error) => ({ model: '', models: [], effort: '', efforts: [], notice: error.message }))])
          guard()
          offered = { key: launchKey(bot), agents, ...choices }
          const ids = agents.includes(bot.agent) ? agents : [bot.agent, ...agents]
          return { ...choices, hasOverride: !!bot.launch, notice: choices.notice ?? '',
            agents: ids.map((id) => ({ id, title: botAgentLabel(id), detail: '' })) }
        },
        async automations() {
          const [bot, rows] = await Promise.all([load(), activity()])
          const view = (automation, wait) => ({ id: automation.id, title: automation.name,
            detail: [automationWhenText(automation, automation.enabled, translate),
              automationWontFireNote(automation, bot, translate, 'zh-CN')].filter(Boolean).join(' · '),
            enabled: automation.enabled, scheduled: hasAutomationSchedule(automation), wait,
            events: (automation.on ?? []).map((trigger) => eventLabel(trigger, translate)) })
          return [...rows.automations.map(({ automation }) => view(automation, false)),
            ...rows.waits.map(({ automation }) => view(automation, true))]
        },
        async automationRuns(id) {
          await verifyAutomation(id)
          const { runs } = await execute(automationRunsRead, port, { automationId: id, limit: 50, preview: true }, policy)
          guard()
          return runs.map(automationRun)
        },
        async automationEditor(id) {
          await verifyAutomation(id)
          const [rows, listing, agents] = await Promise.all([
            execute(automationListRead, port, {}, policy), accept(botsListRead, port, {}, policy), readAgents().catch(() => [])
          ])
          const row = rows.find(({ automation }) => automation.id === id)
          if (!row) throw new Error('此自动化已不可用。')
          const owner = { id, expectedOwner: toAutomationOwnerPrecondition(row.item.selector) }
          const readSaved = async () => {
            const { automation } = await execute(automationShowRead, port, owner, policy)
            guard()
            if (automation.id !== id || automation.bot?.botId !== params.botId) throw new Error('此自动化的 Bot 已变更。')
            return automation
          }
          const saved = await readSaved()
          const original = botAutomationDraft(saved)
          const originalTarget = original.target
          const triggers = Array.isArray(saved.on) ? saved.on : []
          const canThread = listing.threadReplies && botEventsHaveThreads(true, triggers)
          const resultKind = originalTarget ? botResultsToChoice(originalTarget.resultsTo) : ''
          const resultPlace = typeof originalTarget?.resultsTo === 'object' ? botResultsPlace(originalTarget.resultsTo) : ''
          const botOptions = listing.bots.map((bot) => ({ id: bot.id, title: bot.name, slack: !!bot.slack, linear: !!bot.linear }))
          const ownAgent = originalTarget?.agentSetup?.agent ?? ''
          const sameBotChat = originalTarget?.chat
          return {
            draft: { name: original.name, prompt: original.prompt, rrule: original.rrule, eventsOnly: original.eventsOnly,
              botId: originalTarget?.botId ?? params.botId, agent: ownAgent,
              runsIn: sameBotChat ? 'saved' : originalTarget?.runsIn ?? '', resultKind, resultPlace, letBotReact: originalTarget?.letBotReact === true },
            canThread, hasEvents: triggers.length > 0,
            savedChatTitle: sameBotChat ? sameBotChat.title || '未命名对话' : '', bots: botOptions,
            agents: [...new Set([...agents, ...(ownAgent ? [ownAgent] : [])])].map((id) => ({ id, title: botAgentLabel(id), detail: '' })),
            async save(input) {
              const name = input.name.trim()
              const prompt = input.prompt.trim()
              const rrule = input.rrule.trim()
              if (!name || !prompt) throw new Error('请填写名称和执行内容。')
              if (!input.eventsOnly && (original.eventsOnly || rrule !== original.rrule.trim()) && !isRunnableAutomationSchedule(rrule)) {
                throw new Error('请输入有效的排程。')
              }
              if (input.eventsOnly && !original.eventsOnly && !triggers.length) throw new Error('请先设置至少一个事件。')
              let target = originalTarget
              if (target) {
                const botChanged = input.botId !== target.botId
                const bot = botOptions.find((bot) => bot.id === input.botId)
                const keepChat = input.runsIn === 'saved' && !botChanged && !!sameBotChat
                const availableResult = input.resultKind === 'chat' || input.resultKind === 'none' ||
                  (input.resultKind === 'channel' && bot?.slack) || (input.resultKind === 'linear' && bot?.linear) ||
                  (input.resultKind === 'thread' && input.eventsOnly && canThread && input.runsIn === 'new')
                if ((!bot && botChanged) || (!keepChat && !['new', 'chat'].includes(input.runsIn)) ||
                  (!availableResult && (botChanged || input.resultKind !== resultKind || input.eventsOnly !== original.eventsOnly || input.runsIn !== (sameBotChat ? 'saved' : target.runsIn))) ||
                  (input.runsIn === 'new' && input.agent && !agents.includes(input.agent) && (botChanged || input.agent !== ownAgent))) {
                  throw new Error('请选择有效的运行位置和结果去向。')
                }
                const resultsTo = input.resultKind === resultKind && input.resultPlace.trim() === resultPlace
                  ? target.resultsTo : botResultsToOf(input.resultKind)
                target = { ...target, botId: input.botId, runsIn: keepChat ? 'chat' : input.runsIn, chat: keepChat ? sameBotChat : undefined,
                  agentSetup: input.runsIn === 'new' && input.agent
                    ? !botChanged && input.agent === ownAgent ? target.agentSetup : { agent: input.agent } : undefined,
                  ...(input.letBotReact !== (target.letBotReact === true) ? { letBotReact: input.letBotReact } : {}),
                  resultsTo: typeof resultsTo === 'object' ? withBotResultsPlace(resultsTo, input.resultPlace.trim()) : resultsTo }
                if (missingBotResultsPlace(target)) throw new Error('请填写接收结果的频道或 Linear 条目。')
              }
              const updates = botAutomationUpdates(saved, { name, prompt, rrule, eventsOnly: input.eventsOnly, target }, Date.now())
              if (!Object.keys(updates).length) return
              const fresh = await readSaved()
              if (JSON.stringify(botAutomationDraft(fresh)) !== JSON.stringify(original) || JSON.stringify(fresh.on ?? []) !== JSON.stringify(triggers)) {
                throw new Error('自动化已变更，请返回后重新打开。')
              }
              const result = await execute(automationUpdateWrite, port, { ...owner, updates }, policy)
              if (result.automation.id !== id) throw new Error('桌面返回了另一条自动化。')
            }
          }
        },
        async automationDraft(id, action = 'edit') {
          const [bot, automation] = await Promise.all([load(), verifyAutomation(id)])
          if (!['edit', 'add-event'].includes(action)) throw new Error('此自动化操作不可用。')
          const draft = action === 'add-event' ? `修改自动化「${automation.name}」，让它也在以下事件发生时运行：`
            : `修改自动化「${automation.name}」：`
          const reply = await port.sendRequest('bots.chat.open', params, policy)
          guard()
          const sessionId = (reply.ok ? text(reply.result?.sessionId) : '') || bot.chatSessionId
          if (!sessionId) throw new Error(reply.error?.message || '无法打开 Bot 的主聊天。')
          return { workspace: { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost: target.executionHost },
            sessionId, draft }
        },
        async automationRun(id, runId) {
          await verifyAutomation(id)
          const { run } = await execute(automationRunRead, port, { automationId: id, runId }, policy)
          guard()
          return run?.id === runId ? automationRun(run) : null
        },
        async automation(id, action, enabled) {
          const rows = await activity()
          const automation = rows.automations.find((row) => row.automation.id === id)?.automation
          const wait = rows.waits.some((row) => row.automation.id === id)
          if (action === 'delete' && (automation || wait)) {
            const result = await execute(automationDeleteWrite, port, { id }, policy)
            if (!result.removed) throw new Error('桌面未确认移除。')
          } else if (action === 'run' && automation && hasAutomationSchedule(automation)) {
            await execute(automationRunNow, port, { id }, policy)
          } else if (action === 'enabled' && automation) {
            await execute(automationSetEnabled, port, { id, updates: { enabled } }, policy)
          } else throw new Error('此自动化已变更，请刷新。')
        },
        async change(action, value) {
          const bot = await load()
          let updates
          if (action === 'name' && value.trim() && value.trim().length <= BOT_NAME_MAX_LENGTH) updates = { name: value.trim() }
          else if (action === 'active' && ['true', 'false'].includes(value)) updates = { paused: value !== 'true' }
          else if (action === 'avatar' && isBotMascotId(value)) updates = { avatar: mascotAvatar(value) }
          else if (['agent', 'model', 'effort', 'chat-defaults'].includes(action)) {
            if (!offered || offered.key !== launchKey(bot)) throw new Error('Bot 的模型设置已变更，请刷新。')
            if (action === 'agent' && value !== bot.agent && offered.agents.includes(value)) updates = { agent: value, launch: null }
            else if (action === 'chat-defaults') updates = { launch: null }
            else if (action === 'model' && offered.models.some((row) => row.id === value)) {
              updates = { launch: botLaunchWithPicks(bot.agent, bot.launch, [{ optionId: 'model', modelId: value, value }]) }
            } else if (action === 'effort' && offered.efforts.some((row) => row.id === value)) {
              updates = { launch: offered.model ? botLaunchWithPicks(bot.agent, bot.launch, [{ optionId: 'effort', modelId: offered.model, value }])
                : botLaunchFromChoices({ options: { ...bot.launch?.options, effort: value } }) }
            }
            if (!updates || updates.launch === undefined) throw new Error('桌面未提供这项设置。')
          }
          else if (['needsPermission', 'taskComplete', 'couldNotFinish'].includes(action) && ['true', 'false'].includes(value)) {
            updates = { notifications: { ...bot.notifications, [action]: value === 'true' } }
          } else throw new Error('无法保存该设置。')
          const result = await execute(botUpdate, port, { ...params, updates }, policy)
          guard()
          if (result.bot.id !== params.botId) throw new Error('桌面返回了另一个 Bot。')
          bots.set(id, { ...target, bot: result.bot })
          let warning = ''
          if (action === 'agent') {
            try {
              const reply = await port.sendRequest('bots.chat.open', params, policy)
              if (!reply.ok || !reply.result?.sessionId) warning = 'Agent 已切换，主聊天暂时无法打开。'
            } catch { warning = 'Agent 已切换，主聊天暂时无法打开。' }
          }
          return { ...project(result.bot), warning }
        },
        async reset() {
          const bot = await load()
          const result = await execute(botHomeChatReset, port, params, policy)
          guard()
          return { workspace: { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost: target.executionHost },
            sessionId: result.sessionId }
        },
        async remove(name) {
          const bot = await load()
          if (name !== bot.name) throw new Error('Bot 名称已变更，请刷新后核对。')
          const result = await execute(botDelete, port, params, policy)
          if (!result.deleted) throw new Error('桌面未确认删除。')
          bots.delete(id)
        }
      }
    },
    async openBot(id) {
      const target = bots.get(id)
      if (!target) throw new Error('请刷新 Bots 列表。')
      const { bot, executionHost } = target
      const sessionId = await openBotHome(executionHost, bot.id, bot.chatSessionId)
      return { workspace: { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost, botHome: true }, sessionId }
    },
    async toggleBot(id, enabled) {
      const target = bots.get(id)
      if (!target) throw new Error('请刷新 Bots 列表。')
      await execute(botUpdate, scoped(target), { botId: target.bot.id, updates: { paused: !enabled } }, mutationPolicy)
    },
    async supportsMcpServers() {
      const caps = readProbedHostCapabilities(await readHostStatusReply(client, { failWhenDisconnected: true, timeoutMs: 5000 }))
      return caps?.includes(MCP_SERVERS_RUNTIME_CAPABILITY) === true
    },
    mcp() { return openMcp(client) }
  }
}

function diffText(result) {
  if (result.kind === 'binary') return '这是二进制文件。'
  if (result.kind === 'too-large') return '文件过大，不能在手机上预览差异。'
  const { lines } = buildMobileDiffLines(result.originalContent, result.modifiedContent)
  return lines.map(({ kind, text }) => `${kind === 'add' ? '+' : kind === 'delete' ? '-' : ' '} ${text}`).join('\n')
}

function projectMarkdown(result) {
  return { content: result.content, uri: '', truncated: result.truncated === true,
    version: result.editable === true && !result.truncated ? result.version : '' }
}

function projectDiskPreview(path, result) {
  if (isSvgFilePath(path) && !result.truncated && result.content.trim()) {
    const encoded = new util.Base64Helper().encodeToStringSync(new TextEncoder().encode(result.content))
    return { content: result.content, uri: `data:image/svg+xml;base64,${encoded}`, vector: true, truncated: false, version: '' }
  }
  return { content: result.content, uri: '', truncated: result.truncated === true, version: '' }
}

function projectWorktrees(worktrees, label = '', repoHosts = new Map()) {
  return worktrees.filter((row) => typeof row?.worktreeId === 'string' && row.worktreeId && !row.isArchived)
    .flatMap((row) => {
      const owner = row.hostId == null && row.identity?.executionHostId == null
        ? repoHosts.get(row.repoId) ?? workspaceOwner(row) : workspaceOwner(row)
      if (!owner) return []
      return [{ ...row, hostId: owner, key: composeWorktreeHostIdentity(owner, row.worktreeId),
        displayName: text(row.displayName), branch: text(row.branch), repoId: text(row.repoId) || row.worktreeId,
        repo: [label, text(row.repo)].filter(Boolean).join(' / ') }]
    })
}

function presentWorkspace(row) {
  const executionHost = routeExecutionHostOf(row.hostId) ?? ''
  const identity = canonicalExecutionHostId(text(row.identity?.executionHostId)) === row.hostId ? text(row.identity.key) : ''
  return { id: row.worktreeId, key: row.key, repoId: row.workspaceKind !== 'folder-workspace' ? row.repoId : undefined,
    selector: !executionHost && identity ? `identity:${identity}` : `id:${row.worktreeId}`,
    name: row.displayName || text(row.branch) || row.worktreeId, repo: row.repo, branch: text(row.branch),
    status: text(row.sidebarStatus) || text(row.status), executionHost,
    pinned: row.isPinned === true,
    canSleep: row.hasHostSidebarActivity !== false,
    canRemove: row.isMainWorktree !== true,
    displayName: row.displayName, unread: row.unread === true, path: text(row.path),
    canEdit: row.workspaceKind !== 'folder-workspace' && folderIdOfSelector(row.worktreeId) === undefined }
}

function projectTabs(snapshot) {
  return array(snapshot?.tabs).map(projectTab).filter(Boolean)
}

function projectTab(row) {
  if (!row || typeof row.id !== 'string' || !['terminal', 'agent-session', 'markdown', 'file', 'browser'].includes(row.type)) return null
  return {
    id: row.id, type: row.type, title: text(row.title) || row.type, active: row.isActive === true,
    terminal: text(row.terminal), incarnationId: text(row.incarnationId), sessionId: text(row.sessionId), agent: text(row.agent),
    browserPageId: text(row.browserPageId), relativePath: text(row.relativePath), url: text(row.url),
    loading: row.loading === true, loadError: text(row.loadError?.description), certificate: row.certificateFailure,
    cliAgent: text(row.agentStatus?.agentType), providerSessionId: text(row.agentStatus?.providerSession?.id),
    ...(row.type === 'terminal' ? { agentStatus: row.agentStatus, launchAgent: row.launchAgent, startupCwd: row.startupCwd,
      launchDraft: row.launchDraft, launchDraftCreatedAt: row.launchDraftCreatedAt } : {}),
    cliPaneKey: text(row.agentStatus?.paneKey), parentTabId: text(row.parentTabId),
    paneKey: sessionTabPaneKey(row) ?? '', smartKeys: terminalSmartKeys(row)
  }
}
