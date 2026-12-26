import { AGENT_SESSION_CREATE_FORK_RUNTIME_CAPABILITY, AGENT_SESSION_CREATE_FORK_ORIGINAL_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/lifecycle/operations/agent-session-create-capabilities'
import { AGENT_SESSION_AGENTS_METHOD, decodeAgentSessionAgentsResult } from 'orca-upstream/src/shared/agent-session/agent-discovery/agent-session-registered-agents'
import { nativeChatForkInventory, nativeChatForkSupport, nativeChatRowOffersFork } from 'orca-upstream/src/shared/native-chat/transcript/turns/native-chat-fork-offer'
import { nativeChatTurnMembership } from 'orca-upstream/src/shared/native-chat/transcript/turns/native-chat-turn-membership'
import { latestAgentSessionContextClearSequence } from 'orca-upstream/src/shared/agent-session/conversation-context/agent-session-context-clear'
import { projectStructuredAgentSessionMessages } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-message-projection'
import { projectStructuredItemToNativeChat } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-projection'
import { isAdmissibleAgentJournalRenderItem } from 'orca-upstream/src/shared/agent-session/journal/agent-session-journal-schemas'
import { createAgentSessionCurrentRequestsReader } from 'orca-upstream/src/shared/agent-session/requests/agent-session-current-requests-reader'
import { structuredAgentSessionSettledSends } from 'orca-upstream/src/shared/agent-session/requests/structured-agent-session-send-settlement'
import { nativeChatToolFullPayload, nativeChatToolOutputPartialSizes } from 'orca-upstream/src/shared/native-chat/tools/native-chat-tool-output'
import { projectChatRows } from './chat-tools.js'
import { chatFileLinks } from './chat-file-links.js'
import { agentMessageHeading, agentMessageSenderCanOpen } from 'orca-upstream/src/shared/agent-session/view/messages/agent-message-presentation'
import { agentMessageTranscriptText } from 'orca-upstream/src/shared/agent-session/view/messages/agent-message-display-text'
import { agentMessagePreviewLine } from 'orca-upstream/src/shared/agent-session/view/messages/agent-message-preview-line'
import { createWaitingAgentMailRows, composerQueuedCards } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-waiting-agent-mail'
import { openMobileStructuredSession } from 'orca-upstream/mobile/src/session/native-chat/agent-session/open-mobile-structured-session'
import { openMobileAgentMessageTerminal } from 'orca-upstream/mobile/src/session/tabs/mobile-agent-message-terminal'
import { mobileStructuredSessionStatusFeed } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-session-status-feed'
import { AGENT_SESSION_STATUS_FEED_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/view/agent-session-attention-capabilities'
import storage from './platform/storage.js'
import { createStructuredAgentSessionOperationId } from 'orca-upstream/src/shared/agent-session/lifecycle/operations/structured-agent-session-mutation'
import { isTuiAgent } from 'orca-upstream/src/shared/agent-launch/catalog/tui-agent-config'
import { forkMobileStructuredAgentSession } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-agent-session-launch'
import { randomUUID } from './platform/crypto.js'
import { reduceStructuredAgentSession, EMPTY_STRUCTURED_AGENT_SESSION, oldestStructuredAgentSessionCursor } from 'orca-upstream/src/shared/agent-session/view/live-read/structured-agent-session-reducer'
import { sendMobileStructuredAgentSessionMessage } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-agent-session-send'
import { callAgentSession, requestStructuredAgentSessionMutation } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-agent-session-rpc'
import { actionableStructuredPrompts } from 'orca-upstream/mobile/src/session/native-chat/input/prompts/mobile-structured-actionable-prompt'
import { agentSessionPromptQuestions, isValidAgentSessionQuestionAnswers, legacyAgentSessionSelectedOptionId,
  AGENT_SESSION_RESPONSE_OPTION_ID_MAX_LENGTH } from 'orca-upstream/src/shared/agent-session/requests/prompts/agent-session-question-answer'
import { runningStructuredAgentSessionTurnId } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-live-turn'
import { structuredAgentSessionHolderId } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-holder'
import { isTextBlock } from 'orca-upstream/src/shared/native-chat/native-chat-types'
import { readStagedMediaItem, releaseAllStagedMedia } from 'orca-upstream/mobile/src/mobile-web-shell/bridge/native-capabilities/staged-media-bytes'
import { uploadMobileAgentSessionAttachment } from 'orca-upstream/mobile/src/files/attachments/mobile-agent-session-attachment-upload'
import { nativeChatTextWithFileReferences } from 'orca-upstream/mobile/src/session/native-chat/composer/attachments/mobile-native-chat-file-attachment'
import { decodeCanonicalBase64Bytes } from 'orca-upstream/mobile/src/transport/encryption/base64-byte-codec'
import { detectImageFileSignature } from 'orca-upstream/src/shared/file-content/image-file-signature'
import { assertRasterImagePreviewWithinLimits, RASTER_IMAGE_PREVIEW_HEADER_MAX_BYTES } from 'orca-upstream/src/shared/file-preview/raster-image-preview-limits'
import { structuredAgentSessionHostSupport } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-agent-session-host-support'
import { structuredAgentSessionSeedCatalog } from 'orca-upstream/src/shared/agent-session/options/model-catalog/structured-agent-session-seed-catalog'
import { applyStructuredAgentSessionModelCatalog, applyStructuredAgentSessionOptions, commitStructuredAgentSessionOption,
  commitStructuredAgentSessionOptionValues, createStructuredAgentSessionOptionState } from 'orca-upstream/src/shared/agent-session/options/structured-agent-session-options'
import { structuredAgentSessionMessageSelection, structuredAgentSessionSendSelection,
  structuredAgentSessionShownSnapshot } from 'orca-upstream/src/shared/agent-session/options/view/structured-agent-session-option-view'
import { encodeStructuredAgentSessionOptionValue } from 'orca-upstream/src/shared/agent-session/options/selection/structured-agent-session-option-codec'
import { decodeHostStatusReply, readHostStatusReply } from 'orca-upstream/mobile/src/query/host-status-query'
import { createDictation } from './dictation.js'
import { dispatchStructuredAgentSessionComposerCommand } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-composer'
import { structuredSessionSlashCommands } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-slash-menu'
import { agentSessionConversationCommandFields, AGENT_SESSION_CONVERSATION_COMMAND_TIMEOUT_MS,
  isAgentSessionConversationCommandResult } from 'orca-upstream/src/shared/agent-session/conversation-context/agent-session-conversation-command'
import { agentOwnedThreadGoalCommand, agentSessionThreadGoalReport } from 'orca-upstream/src/shared/agent-session/thread-goals/agent-session-thread-goal-report'
import { AGENT_SESSION_THREAD_GOAL_OBJECTIVE_MAX_LENGTH } from 'orca-upstream/src/shared/agent-session/thread-goals/agent-session-thread-goal-wire'
import { getNativeChatAgentProfile } from 'orca-upstream/src/shared/native-chat/input/commands/native-chat-agent-profiles'
import { agentSessionMcpServerDisplayName } from 'orca-upstream/src/shared/agent-session/view/agent-session-mcp-server-presentation'
import { readHostChatImage } from 'orca-upstream/mobile/src/session/native-chat/visual/mobile-native-chat-image-preview'
import { chatImage } from './markdown.js'
import { openChatVisuals } from './chat-visuals.js'
import { applyPickerSuggestion, LEADING_SLASH_TRIGGER, matchSkillSigil, MID_PROMPT_SLASH_TRIGGER } from 'orca-upstream/src/shared/native-chat/input/composer/native-chat-picker-triggers'
import { buildNativeChatPickerItems } from 'orca-upstream/src/shared/native-chat/input/composer/native-chat-picker-items'
import { MAX_SKILL_REFS } from 'orca-upstream/src/shared/rpc-contract/structured-agent-session/structured-agent-session-message-params'
import { isNativeChatSkillForAgent, nativeChatPickerCommands, nativeChatSessionSkills } from 'orca-upstream/src/shared/native-chat/input/commands/native-chat-skill-visibility'
import { nativeChatSkillDiscoveryRead } from 'orca-upstream/mobile/src/session/native-chat/composer/skills/mobile-native-chat-skill-operations'
import { matchMentionTrigger, applyMentionSuggestion, nativeChatPickerScannedSkills } from 'orca-upstream/src/shared/native-chat/input/composer/native-chat-composer-autocomplete'
import { nativeChatFileSearchRead } from 'orca-upstream/mobile/src/files/explorer/native-chat-file-search-operations'
import { withFolderPaths } from 'orca-upstream/src/shared/quick-open/quick-open-folder-paths'
import { getPreparedQuickOpenFiles, rankQuickOpenFiles } from 'orca-upstream/src/shared/quick-open/quick-open-path-search'
import { projectQueuedMessageCards, queuedMessageCardSteers } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-queued-cards'
import {
  QUEUE_BATCH_METHOD,
  createQueueBatchOffer,
  queueBatchAttempt,
  queueBatchClientBlock,
  queueBatchLive
} from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-queue-batch'
import { queuedEditInput, queuedEditKeptImages, queuedEditTextForKeptImages, queuedMessageEditableText, queuedMessageWithEdit } from 'orca-upstream/src/shared/native-chat/input/queued-messages/queued-message-edit'
import { agentSessionSendBodyFingerprint, pickedSkillsInText } from 'orca-upstream/src/shared/agent-session/requests/structured-agent-session-send-mutation'
import { startMobileQueuedEditLease } from 'orca-upstream/mobile/src/session/native-chat/input/queued-messages/mobile-queued-message-edit-lease'
import { GOOGLE_SETUP_CARD_PRESENTATION, googleSetupCardOf, isNewestGoogleSetupCard } from 'orca-upstream/src/shared/google/google-setup-card'
import { GOOGLE_SETUP_MODES, googleSetupRunActive } from 'orca-upstream/src/shared/google/google-setup-run'
import { googleSetupChoiceChangeable, googleSetupFoldedSteps, googleSetupProgressView,
  googleSetupShownStepStatus, googleSetupStepCardView } from 'orca-upstream/src/shared/google/google-setup-card-view'
import { GOOGLE_SERVICE_CHOICES } from 'orca-upstream/src/shared/google/google-scopes'
import { googleSetupAnswer, googleSetupRead, webhookCardRead, webhookKeyReveal } from 'orca-upstream/mobile/src/session/native-chat/transcript/bot-cards/mobile-bot-card-operations'
import { botChatsRead, botsListRead } from 'orca-upstream/mobile/src/bots/host-bots-operations'
import { BOTS_MOBILE_RUNTIME_CAPABILITY, BOTS_CHAT_MENTIONS_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/bot-runtime-capabilities'
import { botMentionChatsMatching, botMentionOffersChat, botMentionToken } from 'orca-upstream/src/shared/bots/bot-mention-context'
import { nativeChatRoomNameMatches, rankNativeChatRoomMembers } from 'orca-upstream/src/shared/native-chat/input/native-chat-room-mentions'
import { WEBHOOK_HOOK_ID_PATTERN } from 'orca-upstream/src/shared/connector-webhook-contract'
import { appendNativeChatQuote, formatNativeChatQuote } from 'orca-upstream/src/shared/native-chat/input/quotes/native-chat-quote-selection'
import { latestNativeChatUsageLimitCut, NATIVE_CHAT_USAGE_LIMIT_CONTINUE_MESSAGE } from 'orca-upstream/src/shared/native-chat/transcript/continuation/native-chat-usage-limit-cut'
import {
  nativeChatUsageLimitAutoContinueKind,
  usageLimitContinueAtForCut,
  usageLimitContinueResetForCut,
  usageLimitContinueStateForCut,
  usageLimitLimitedAccountForCut
} from 'orca-upstream/src/shared/native-chat/transcript/continuation/native-chat-usage-limit-auto-continue'
export { appendNativeChatQuote, formatNativeChatQuote }
import { botHomeWorktreeId } from 'orca-upstream/mobile/src/bots/host-bots-read'
import { AGENT_SESSION_PHONE_CONTINUE_INTERRUPTED_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/lifecycle/stopping/agent-session-continue-interrupted-capability'
import { latestNativeChatOrcaStopCut, orcaStopCauseOfRow } from 'orca-upstream/src/shared/native-chat/transcript/continuation/native-chat-orca-stop-cut'
import { nativeChatInterruptedContinueAccepted } from 'orca-upstream/src/shared/native-chat/transcript/continuation/native-chat-interrupted-continue'
import { AGENT_SESSION_PHONE_ACCOUNT_USAGE_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/capabilities/agent-session-runtime-capabilities'
import { ProviderRateLimitsSchema } from 'orca-upstream/mobile/src/accounts/accounts-snapshot'
import { meters } from './accounts.js'

const setupChoices = {
  'do-it-for-me': ['替我完成', '由 Bot 在 Orca 中操作'],
  'guide-here': ['在 Orca 中指导我', '由你在 Orca 中操作'],
  'guide-browser': ['在我的浏览器中指导我', '由你在自己的浏览器中操作'],
  'not-now': ['暂不设置', ''],
  import: ['导入团队设置文件', ''],
  gmail: ['Gmail', '搜索和阅读邮件、撰写草稿，按你的指示发送'],
  calendar: ['日历', '查看、创建和移动日程'],
  files: ['云端硬盘、文档和表格', '查找、读取和编辑文件']
}

const setupStepTitles = { account: '登录 Google', project: '创建项目', apis: '启用服务', branding: '设置 Google 登录界面',
  links: '添加应用链接', publish: '发布应用', client: '创建应用密钥', connect: '连接并检查' }
const setupStepStates = { pending: '未开始', active: '进行中', 'needs-user': '等待你操作', done: '已完成', failed: '失败', skipped: '已跳过' }

function setupChoiceCard(body) {
  const card = googleSetupCardOf(body)
  return card && (['path', 'account', 'services', 'progress'].includes(card.card) || card.card === 'step' && card.step) ? card : null
}

function projectSetupChoice(card, run) {
  const title = { path: '你希望怎样设置？', account: '使用哪个 Google 账户？', services: '使用哪些 Google 服务？',
    progress: '正在设置 Google', step: setupStepTitles[card.step] }[card.card]
  if (!run || run.id !== card.runId || run.botId !== card.botId) {
    return { title, revision: -1, choices: [], picked: [], receipt: '此 Google 设置已结束。', open: false, canChange: false }
  }
  if (card.card === 'progress') {
    const view = googleSetupProgressView(run, null, isNewestGoogleSetupCard(run, card))
    const collapsed = googleSetupFoldedSteps(run, view.steps)
    return { title, revision: run.revision, open: googleSetupRunActive(run), canChange: false, picked: [],
      receipt: { working: '进行中', waiting: '等待你操作', done: '已完成', stopped: '已停止' }[view.state] ?? '',
      before: collapsed.before, after: collapsed.after,
      steps: view.steps.map((step) => ({ id: step, label: setupStepTitles[step], detail: run.steps[step]?.note ?? '',
        status: setupStepStates[googleSetupShownStepStatus(run, step)] })),
      choices: [view.switchAccount ? { id: 'other', label: '切换账户', detail: '' } : null,
        view.letMe ? { id: `let-me:${view.letMe}`, label: '这一步我来操作', detail: '' } : null].filter(Boolean) }
  }
  if (card.card === 'step') {
    const step = googleSetupStepCardView(run, card.step, isNewestGoogleSetupCard(run, card))
    return { title, revision: run.revision, open: googleSetupRunActive(run), canChange: false, picked: [],
      receipt: step.done ? '已完成' : step.handedBack ? 'Bot 将从这里接手' : step.ended ? '设置已结束' : step.acts ? '' : '请查看后续卡片。',
      note: step.acts ? run.steps[card.step]?.note || '在电脑上的 Google Cloud 中完成此步骤。' : '',
      choices: step.acts ? [{ id: `done:${card.step}`, label: '完成', detail: '' },
        ...(step.takeOver ? [{ id: `take-over:${card.step}`, label: '让 Bot 从这里接手', detail: '' }] : [])] : [] }
  }
  const input = card.card === 'path' ? [...GOOGLE_SETUP_MODES, 'not-now'] : card.card === 'account' ? run.accounts ?? [] : GOOGLE_SERVICE_CHOICES
  const answered = run.answers[card.card]?.values ?? []
  const open = googleSetupRunActive(run) && isNewestGoogleSetupCard(run, card)
  return { title, revision: run.revision, open, canChange: open && googleSetupChoiceChangeable(run),
    choices: input.map((id) => {
      const [label, detail] = card.card === 'account'
        ? [id, /@(gmail|googlemail)\.com$/i.test(id) ? '个人账户' : '工作账户'] : setupChoices[id]
      return { id, label, detail }
    }),
    picked: card.card === 'services' ? (answered.length ? answered : ['gmail']) : answered,
    receipt: answered.map((id) => (card.card === 'account' ? id : setupChoices[id]?.[0] ?? id)).join('、') }
}

export function chatFileMention(draft, caret) {
  return matchMentionTrigger(draft.slice(0, caret))?.query ?? null
}

export function insertChatFileMention(draft, caret, path) {
  return applyMentionSuggestion(draft, caret, path)
}

export function chatSkillTrigger(agent, text, caret) {
  const profile = getNativeChatAgentProfile(agent)
  if (!profile) return null
  const before = text.slice(0, caret)
  const dollar = profile.skillPrefix === '$' ? matchSkillSigil(before) : null
  if (dollar !== null) return { query: dollar, prefix: '$', sigil: profile.skillPrefix }
  const slash = (LEADING_SLASH_TRIGGER.exec(before) ?? MID_PROMPT_SLASH_TRIGGER.exec(before))?.[1]
  return slash === undefined ? null : { query: slash, prefix: '/', sigil: profile.skillPrefix }
}

const draftStorage = new Map()
const sendingDrafts = new Map()

export { botMentionDisplay, draftOffset, shownOffset, draftAfterShownEdit } from 'orca-upstream/mobile/src/session/native-chat/composer/menus/mobile-native-chat-bot-mention-display'

export function pickChatAttachment(client, device, sessionId, source, imageOnly, check, onSelected) {
  return pickAndUploadChatAttachment(device, source, imageOnly, check, ({ name, base64 }) =>
    uploadMobileAgentSessionAttachment(client, { sessionId, name, base64 }), onSelected)
}

export async function pickAndUploadChatAttachment(device, source, imageOnly, check, upload, onSelected) {
  const media = {
    readMedia: (handle, offset, length) => device.serve('native.media.read', { handle, offset, length }),
    releaseMedia: (handle) => device.serve('native.media.release', { handle })
  }
  check()
  const { items } = await device.serve('native.media.pick', { source, multiple: false })
  try {
    const item = items[0]
    if (!item) return null
    check()
    const [base64, title] = await Promise.all([
      readStagedMediaItem(media, item), device.serve('native.media.name', { handle: item.handle })
    ])
    check()
    const header = decodeCanonicalBase64Bytes(base64.slice(0, 48))
    const signature = header && detectImageFileSignature(header)
    if (imageOnly && !signature) throw new Error('请选择支持的图片格式。')
    const name = title.name || (signature ? `image.${signature.extension}` : 'attachment')
    let previewUri = ''
    if (signature) {
      try {
        const headerBytes = decodeCanonicalBase64Bytes(base64.slice(0, Math.floor(RASTER_IMAGE_PREVIEW_HEADER_MAX_BYTES / 3) * 4))
        assertRasterImagePreviewWithinLimits(headerBytes, signature.mimeType)
        previewUri = `data:${signature.mimeType};base64,${base64}`
      } catch {}
    }
    const selected = { id: randomUUID(), name, image: !!signature, previewUri, byteLength: item.byteLength }
    onSelected?.(selected)
    check()
    const stored = await upload({ name, base64 })
    check()
    return { ...selected, name: stored.name, path: stored.path }
  } finally { await releaseAllStagedMedia(media, items) }
}

export function createStructuredChat(client, sessionId, worktreeId, agent, device, publish, report, draftScope, intermediary, cache, revoked, workspacePath, groupSupport, fileContext) {
  const draftKey = draftScope && `orca:chat-draft:${JSON.stringify(draftScope)}`
  let draftRecord
  let unresolvedDraft
  let pickedSkills = []
  let leadingSkill = ''
  let catalogRead
  let discoveryRead
  let skillMenu
  function withDraftStorage(action) {
    const pending = draftStorage.get(draftKey)
    const next = Promise.resolve(pending).catch(() => {}).then(action)
    draftStorage.set(draftKey, next)
    return next.finally(() => {
      if (draftStorage.get(draftKey) === next) draftStorage.delete(draftKey)
    })
  }
  function writeDraft(record, expected) {
    return withDraftStorage(async () => {
      if (expected !== undefined && await storage.getItem(draftKey) !== expected) return false
      if (record) await storage.setItem(draftKey, record)
      else await storage.removeItem(draftKey)
      return true
    })
  }
  let state = EMPTY_STRUCTURED_AGENT_SESSION
  let timer
  let readTimeout
  let readError = ''
  let closed = false
  let confirmed = false
  let receivedLive = false
  const waitingMail = createWaitingAgentMailRows()
  const queueBatchOffer = createQueueBatchOffer()
  let lastQueueBatchOffer
  let queueBatchAttemptState = null
  let lastUsageLimitFeed
  let usageLimitProbeKey = ''
  let usageLimitAnswer = null
  let mailTargets = new Map()
  let launchDirectory = ''
  let stopFileStatus
  let fileRevision = 0
  const fileLinks = chatFileLinks(client, { id: worktreeId, path: workspacePath, executionHost: fileContext?.executionHost }, () => launchDirectory,
    () => !closed && !revoked?.(), fileContext?.tabId ? { tabId: fileContext.tabId, sessionId } : undefined)
  let cached
  let cacheTimer
  let pendingCache
  const flushCache = () => {
    clearTimeout(cacheTimer)
    cacheTimer = undefined
    if (pendingCache && !revoked?.()) void cache.write(pendingCache)
    pendingCache = undefined
  }
  let confirmedGeneration
  let answered = ''
  const attachments = new Map()
  const imageReadLifetime = new AbortController()
  const dictation = createDictation(client, device, worktreeId, report)
  const holderId = structuredAgentSessionHolderId('mobile-chat')
  let hold = null
  let holdGeneration
  let unsubscribe = null
  let readAttempt = 0
  let optionsState
  let optionsFence = null
  let optionsGeneration
  let readingOptions = 0
  let changingOption = false
  let forkCapability
  let forkProbe
  let forking = false
  let goalProbe
  let goalOptions
  let goalWritable = false
  let mcpOffered = false
  let changingGoal = false
  let changingQueue = false
  let continuedCut = null
  let canContinue = false
  let canReadUsage = false
  let mentionListing
  let mentionLoading
  let mentionsRevision = 0
  let mentionRows = new Map()
  const mentionTrigger = (text, caret, prefix) => matchMentionTrigger(text.slice(0, caret), (query) =>
    prefix !== undefined ? query.startsWith(prefix) : nativeChatRoomNameMatches(mentionListing?.members ?? [], query))
  let queueEdit
  let sessionMcp = new Map()
  let mcpSignIn
  const agentResumesGoal = getNativeChatAgentProfile(agent)?.resumesOwnGoal === true
  const seed = agent ? structuredAgentSessionSeedCatalog(agent) : null
  let hostSupport = structuredAgentSessionHostSupport([])

  function forkableResponses() {
    const support = forkCapability
    if (support?.kind !== 'known' || !confirmed || confirmedGeneration !== client.getGeneration()) return []
    const { items, submissions } = state
    const messages = projectStructuredAgentSessionMessages(items, [], submissions)
    const { turnKeys, liveTurnKey } = nativeChatTurnMembership(messages, { items, submissions })
    let lastTurnIndex = turnKeys.length - 1
    while (lastTurnIndex >= 0 && turnKeys[lastTurnIndex] === undefined) lastTurnIndex--
    const latest = turnKeys[lastTurnIndex]
    const forkContext = { support, ...nativeChatForkInventory(items), contextFloorSequence: latestAgentSessionContextClearSequence(items) }
    const working = Boolean(runningStructuredAgentSessionTurnId(state))
    return messages.filter((message, index) => nativeChatRowOffersFork({ message, inSubagentSection: false,
      turnWorking: working && (turnKeys[index] === undefined || turnKeys[index] === liveTurnKey),
      inLatestTurn: turnKeys[index] !== undefined && turnKeys[index] === latest
    }, forkContext)).map(({ id }) => id)
  }

  function probeFork() {
    if (forkProbe || !agent || !isTuiAgent(agent)) return
    const generation = client.getGeneration()
    const pending = (async () => {
      const reply = await readHostStatusReply(client, { timeoutMs: 6000, failWhenDisconnected: true })
      const status = decodeHostStatusReply(reply)?.status
      if (!status?.capabilities?.includes(AGENT_SESSION_CREATE_FORK_RUNTIME_CAPABILITY)) return { kind: 'none' }
      const [registered, options] = await Promise.all([
        callAgentSession(client, AGENT_SESSION_AGENTS_METHOD, {}, 6000, { failWhenDisconnected: true }),
        callAgentSession(client, 'agentSession.options', { sessionId }, 6000, { failWhenDisconnected: true })
      ])
      return nativeChatForkSupport('supported', decodeAgentSessionAgentsResult(registered)?.find((row) => row.agent === agent),
        options?.forkSupport, status.capabilities.includes(AGENT_SESSION_CREATE_FORK_ORIGINAL_RUNTIME_CAPABILITY) ? 'supported' : 'unsupported')
    })()
    forkProbe = pending
    void pending.then((support) => {
      if (closed || forkProbe !== pending || generation !== client.getGeneration()) return
      forkCapability = support
      schedule()
    }).catch(() => { if (forkProbe === pending) forkProbe = undefined })
  }

  function emit() {
    timer = undefined
    if (!closed) {
      const available = confirmed && confirmedGeneration === client.getGeneration() && state.fence !== null && !revoked?.()
      const canCancel = groupSupport ? groupSupport() : hostSupport.promptCancel === true
      const prompt = available ? actionableStructuredPrompts(state).filter((row) => `${row.itemId}:${row.revision}` !== answered)
        .map((row) => ({ ...projectPrompt(row), canCancel }))[0] ?? null : null
      if (groupSupport) { publish({ prompt, journal: state, available, queued: available ? queueCards() : [] }); return }
      const forkIds = new Set(forkableResponses())
      const working = available && Boolean(runningStructuredAgentSessionTurnId(state))
      const cut = available ? offeredCut() : null
      const journal = revoked?.() ? EMPTY_STRUCTURED_AGENT_SESSION : cached ?? state
      const targets = new Map()
      const items = projectChatRows(journal.items, (item, message) => {
        const row = toRow(item, message)
        if (available && row?.mail && message?.from) targets.set(row.id, message.from)
        return row?.notice && cut && item.turnScope?.turnItemId === cut.turnItemId
          ? { ...row, continueTurnId: cut.turnItemId, folded: false } : row
      }, forkIds, journal.submissions)
      const cards = available ? queueCards() : []
      const composed = composerQueuedCards(cards, available ? waitingMail(state.queuedMessages, state.submissions) : [], queueEdit?.id)
      for (const message of composed.agentMail) {
        const card = cards.find((row) => row.messageId === message.queuedMessageId && row.hold !== 'sending')
        if (!card) continue
        const row = mailRow({ id: `waiting:${message.id}`, revision: 1, role: '', canFork: false }, message)
        const queueId = message.queuedMessageId
        row.mail = { ...row.mail, queueId, canSend: !card.waitsForAgent, canEdit: hostSupport.queuedMessageEdit === true && !card.notEditable }
        items.push(row)
        targets.set(row.id, message.from)
      }
      mailTargets = targets
      const queue = composed.cards.filter((row) => row.hold !== 'sending').map((row) => ({
        id: row.messageId, text: row.displayText ?? row.text, images: (row.images ?? []).map(chatImage),
        hold: row.hold, canSend: !row.waitsForAgent, steer: working && queuedMessageCardSteers(row),
        canEdit: hostSupport.queuedMessageEdit === true && !row.notEditable
      }))
      const liveBatch = queueBatchLive(hostSupport.queueBatchLive === true, runningStructuredAgentSessionTurnId(state), false)
      const batchBlock = queueBatchClientBlock({
        stopping: false,
        prompt: prompt !== null,
        editing: Boolean(queueEdit),
        working: working && !liveBatch,
        unavailable: !available
      })
      lastQueueBatchOffer = hostSupport.queueBatch === true && cards.length >= 2
        ? queueBatchOffer(state.queuedMessages, cards, batchBlock, liveBatch)
        : queueBatchOffer.clear()
      const report = goalReport()
      const goal = report?.goal ? { ...report.goal, editable: available && goalWritable && report.hostChanges,
        clearable: available && (report.hostChanges ? goalWritable : !runningStructuredAgentSessionTurnId(state)),
        canResume: available && (report.hostChanges ? goalWritable : agentResumesGoal && !runningStructuredAgentSessionTurnId(state)) } : null
      const limitCut = available && !working
        ? latestNativeChatUsageLimitCut(state.items, state.submissions, undefined, state.latestTurn)
        : null
      if (limitCut) probeUsageLimit(limitCut.turnItemId)
      const feedLimit = limitCut && hostSupport.statusFeed === true && hostSupport.usageLimitAutoContinue
        ? mobileStructuredSessionStatusFeed(client).getSnapshot().get(sessionId)?.usageLimitContinue
        : undefined
      const resolvedReset = limitCut
        ? (feedLimit ? usageLimitContinueResetForCut(feedLimit, limitCut) : limitCut.resetsAt)
        : undefined
      const limitWithReset = limitCut && resolvedReset !== limitCut.resetsAt ? { ...limitCut, resetsAt: resolvedReset } : limitCut
      const limitState = limitWithReset && feedLimit ? usageLimitContinueStateForCut(feedLimit, limitWithReset) : undefined
      const limitKind = nativeChatUsageLimitAutoContinueKind(limitState, { schedulable: true, localHost: false })
      const limitContinueAt = limitWithReset && feedLimit ? usageLimitContinueAtForCut(feedLimit, limitWithReset) : undefined
      const limitedAccount = limitWithReset && feedLimit ? usageLimitLimitedAccountForCut(feedLimit, limitWithReset) : undefined
      const usageLimit = limitWithReset ? {
        turnItemId: limitWithReset.turnItemId,
        resetsAt: typeof limitWithReset.resetsAt === 'number' && Number.isFinite(limitWithReset.resetsAt) ? limitWithReset.resetsAt : 0,
        continueAt: typeof limitContinueAt === 'number' && Number.isFinite(limitContinueAt) ? limitContinueAt : 0,
        limitedAccount: limitedAccount ?? '',
        autoContinue: limitKind === 'off' ? '' : limitKind,
        canSwitchAccount: usageLimitAnswer?.turnItemId === limitWithReset.turnItemId
          ? (usageLimitAnswer.canSwitch || usageLimitAnswer.canSwitchAntigravity)
          : (goalOptions?.canSwitchAccount === true || goalOptions?.canSwitchAntigravityAccount === true)
      } : null
      publish({ items, canSend: available, readError, working, fileRevision, cachedAt: cached && !revoked?.() ? cached.savedAt : 0,
        queue, queuePaused: available && !!state.queuePause,
        canMoveQueue: available && hostSupport.queuedMessageReorder === true,
        canSendAllQueue: Boolean(lastQueueBatchOffer?.buildBatch),
        queueSendAllBlock: lastQueueBatchOffer?.block ?? '',
        hasOlder: available && state.hasOlder, canFork: available && forkCapability?.kind === 'known',
        canSetGoal: available && goalWritable && report?.hostChanges === true, goal,
        canUseMcp: available && mcpOffered, canReadUsage: available && canReadUsage,
        usageLimit,
        prompt })
    }
  }

  function schedule() { timer ??= setTimeout(emit, 24) }

  function applyRequests(action) {
    if (closed || !confirmed || confirmedGeneration !== client.getGeneration()) return
    state = reduceStructuredAgentSession(state, action)
    schedule()
  }

  const requestReader = createAgentSessionCurrentRequestsReader({
    read: (params) => callAgentSession(client, 'agentSession.currentRequests', params, 8000, { failWhenDisconnected: true }),
    complete: (marker, items) => applyRequests({ type: 'requests-complete', marker, items }),
    replaceMarker: (marker) => applyRequests({ type: 'requests-marker', marker }),
    error: () => { if (!closed && confirmed) { readError = '无法读取待处理的审批或提问，请重试。'; schedule() } }
  })

  function offeredCut() {
    if (!canContinue || runningStructuredAgentSessionTurnId(state)) return null
    const cut = latestNativeChatOrcaStopCut(state.items, state.submissions)
    return cut && (continuedCut?.epoch !== state.epoch || continuedCut?.id !== cut.turnItemId) ? cut : null
  }

  async function sendRecorded(clientMessageId) {
    if (!hostSupport.sendRecorded || closed || client.getState() !== 'connected') return false
    const generation = client.getGeneration()
    const reply = await callAgentSession(client, 'agentSession.sendRecorded', { sessionId, clientMessageId }, 10000,
      { failWhenDisconnected: true }).catch(() => null)
    return generation === client.getGeneration() && reply?.recorded === true
  }

  function inJournal(id) {
    const { cards, recorded } = structuredAgentSessionSettledSends(state.submissions,
      (state.queuedMessages ?? []).map((message) => message.messageId))
    return cards.has(id) || recorded.has(id)
  }

  function clearSentDraft(record) {
    if (draftRecord === record) {
      unresolvedDraft = undefined
      draftRecord = null
      pickedSkills = []
      leadingSkill = ''
    }
    return writeDraft(null, record).catch(() => { if (!closed) report('消息已发送，未能清除本机草稿。') })
  }

  // 只用当前桌面的操作 ID 对账，同文的新草稿也不能清除。
  async function reconcileDraft() {
    const pending = unresolvedDraft
    if (!pending || closed || !confirmed || revoked?.() || pending.record !== draftRecord ||
        confirmedGeneration !== client.getGeneration() || client.getState() !== 'connected') return
    if (!inJournal(pending.id)) {
      if (!hostSupport.sendRecorded || pending.checked === confirmedGeneration) return
      pending.checked = confirmedGeneration
      if (!await sendRecorded(pending.id) || closed || !confirmed || revoked?.() ||
          pending !== unresolvedDraft || pending.record !== draftRecord) return
    }
    for (const id of pending.files) attachments.delete(id)
    void clearSentDraft(pending.record)
    pending.onSent?.()
  }

  function queueCards() {
    return projectQueuedMessageCards(state.queuedMessages, state.submissions, {
      queuePaused: !!state.queuePause, agentWorking: Boolean(runningStructuredAgentSessionTurnId(state))
    })
  }

  function closeQueueEdit() {
    const edit = queueEdit
    queueEdit = undefined
    edit?.lease.end()
    if (edit && !closed) schedule()
  }

  function queueEditView(edit, text) {
    return { text, canEditImages: hostSupport.queuedMessageImageEdit === true,
      images: [...edit.kept.map(({ id, block }) => ({ id, ...chatImage(block) })),
        ...edit.added.map(({ id, path, name, previewUri }) => ({ id, path, uri: previewUri, label: name }))] }
  }

  function currentQueueEdit(id) {
    const edit = queueEdit
    if (!edit || edit.id !== id || changingQueue || fence() !== edit.runtimeFence || client.getGeneration() !== edit.generation) {
      throw new Error('编辑已失效，请重新打开消息。')
    }
    return edit
  }

  const pickAttachment = (source, imageOnly, check, onSelected) => pickChatAttachment(client, device, sessionId, source, imageOnly, check, onSelected)

  function goalReport() {
    return agentSessionThreadGoalReport({ journalItems: state.items, journalEpoch: state.epoch,
      support: goalOptions?.threadGoal, reported: goalOptions?.reportedThreadGoal })
  }

  function probeUsageLimit(turnItemId) {
    const key = `${turnItemId}:${state.cursor?.sequence ?? ''}:${client.getGeneration()}`
    if (usageLimitProbeKey === key || closed || client.getState() !== 'connected') return
    usageLimitProbeKey = key
    const generation = client.getGeneration()
    callAgentSession(client, 'agentSession.options', { sessionId }, 6000, { failWhenDisconnected: true }).then(
      (result) => {
        if (closed || usageLimitProbeKey !== key || client.getGeneration() !== generation) return
        usageLimitAnswer = {
          turnItemId,
          canSwitch: result?.canSwitchAccount === true,
          canSwitchAntigravity: result?.canSwitchAntigravityAccount === true
        }
        schedule()
      },
      () => {
        if (closed || usageLimitProbeKey !== key || client.getGeneration() !== generation) return
        usageLimitAnswer = { turnItemId, canSwitch: false, canSwitchAntigravity: false }
        schedule()
      }
    )
  }

  function probeGoal() {
    if (goalProbe) return goalProbe
    const generation = client.getGeneration()
    const runtimeFence = state.fence
    const pending = Promise.all([
      readCommandOptions().catch(() => null),
      readHostStatusReply(client, { timeoutMs: 6000, failWhenDisconnected: true }).then((reply) => decodeHostStatusReply(reply)?.status).catch(() => null),
      intermediary ? readHostStatusReply(intermediary, { timeoutMs: 6000, failWhenDisconnected: true })
        .then((reply) => decodeHostStatusReply(reply)?.status).catch(() => null) : null
    ]).then(async ([options, status, relayStatus]) => {
      const capabilities = structuredAgentSessionHostSupport(status?.capabilities ?? [])
      const registered = capabilities.mcp && agent ? await callAgentSession(client, AGENT_SESSION_AGENTS_METHOD, {}, 6000,
        { failWhenDisconnected: true }).catch(() => null) : null
      if (closed || pending !== goalProbe || !confirmed || confirmedGeneration !== generation || client.getGeneration() !== generation || state.fence !== runtimeFence) return
      hostSupport = capabilities
      void reconcileDraft()
      if (!stopFileStatus && status?.capabilities?.includes(AGENT_SESSION_STATUS_FEED_RUNTIME_CAPABILITY)) {
        const feed = mobileStructuredSessionStatusFeed(client)
        const refresh = () => {
          if (client.getState() !== 'connected') return
          const snap = feed.getSnapshot().get(sessionId)
          const folder = snap?.launchDirectory ?? ''
          const nextLimit = snap?.usageLimitContinue
          const changed = launchDirectory !== folder || lastUsageLimitFeed !== nextLimit
          if (!changed) return
          if (launchDirectory !== folder) {
            launchDirectory = folder
            fileRevision += 1
          }
          lastUsageLimitFeed = nextLimit
          schedule()
        }
        stopFileStatus = feed.subscribe(refresh)
        refresh()
      }
      canContinue = capabilities.continueInterrupted === true && (!intermediary ||
        relayStatus?.capabilities?.includes(AGENT_SESSION_PHONE_CONTINUE_INTERRUPTED_RUNTIME_CAPABILITY) === true)
      canReadUsage = options?.accountUsage === true && capabilities.phoneAccountUsage === true && (!intermediary ||
        relayStatus?.capabilities?.includes(AGENT_SESSION_PHONE_ACCOUNT_USAGE_RUNTIME_CAPABILITY) === true)
      goalOptions = options
      goalWritable = capabilities.phoneThreadGoal === true
      mcpOffered = decodeAgentSessionAgentsResult(registered)?.some((row) => row.agent === agent && row.capabilities.mcpServers === true) === true
      schedule()
    })
    goalProbe = pending
    return pending
  }

  function receive(event) {
    if (closed || !event) return
    if (event.type === 'end' || event.type === 'error') {
      confirmed = false
      requestReader.invalidate()
      closeQueueEdit()
      clearTimeout(readTimeout)
      readError = event.error?.message || event.message || '聊天连接已中断，请重试。'
      schedule()
      return
    }
    if (event.sessionId !== sessionId || !['snapshot', 'reset', 'batch'].includes(event.type)) return
    if (!confirmed && event.type === 'batch') return
    try {
      if (event.type !== 'batch') requestReader.invalidate()
      const previousFence = state.fence
      state = reduceStructuredAgentSession(state, { type: 'event', event, opensSubscription: !confirmed })
      receivedLive = true
      cached = undefined
      if (state.fence !== previousFence) {
        closeQueueEdit()
        canContinue = false
        canReadUsage = false
        goalProbe = undefined; goalOptions = undefined; goalWritable = false; mcpOffered = false
        sessionMcp.clear(); mcpSignIn = undefined
      }
      if (optionsFence !== state.fence) optionsState = undefined
      confirmedGeneration = client.getGeneration()
      confirmed = true
      void reconcileDraft()
      clearTimeout(readTimeout)
      readError = ''
      const marker = event.currentRequests
      if (marker?.sessionId === sessionId && marker.epoch === state.epoch) requestReader.observe(marker)
      if (cache && !revoked?.()) {
        const items = state.items.slice(-500)
        pendingCache = { items, submissions: state.submissions, savedAt: Date.now() }
        cacheTimer ??= setTimeout(flushCache, 1200)
      }
      if (!groupSupport) {
        void probeGoal()
        if (state.items.some((item) => item.body.kind === 'message' && item.body.role === 'assistant')) probeFork()
      }
      schedule()
    } catch {
      confirmed = false
      requestReader.invalidate()
      closeQueueEdit()
      hostSupport = structuredAgentSessionHostSupport([])
      optionsState = undefined
      clearTimeout(readTimeout)
      readError = '桌面返回了无法读取的聊天数据。'
      schedule()
    }
  }

  function readTranscript() {
    const attempt = ++readAttempt
    const generation = client.getGeneration()
    unsubscribe?.()
    requestReader.invalidate()
    confirmed = false
    mentionListing = undefined
    mentionLoading = undefined
    mentionsRevision += 1
    mentionRows.clear()
    clearTimeout(readTimeout)
    readError = ''
    readTimeout = setTimeout(() => {
      readAttempt += 1
      unsubscribe?.()
      unsubscribe = null
      readError = '桌面未返回聊天记录，请重试。'
      schedule()
    }, 12000)
    unsubscribe = client.subscribe('agentSession.subscribe', { sessionId }, (event) => {
      if (attempt === readAttempt && generation === client.getGeneration()) receive(event)
    })
    schedule()
  }

  function beginRead() {
    if (closed || hold || client.getState() !== 'connected') return
    holdGeneration = client.getGeneration()
    const pending = callAgentSession(client, 'agentSession.hold', { sessionId, holderId }, 5000, { failWhenDisconnected: true })
    hold = pending
    void pending.catch(() => {}).then(() => {
      if (!closed && hold === pending && client.getState() === 'connected') {
        readTranscript()
      }
    })
  }

  const offState = client.onStateChange((phase) => {
    if (phase === 'connected' && hold && holdGeneration === client.getGeneration()) return
    closeQueueEdit()
    requestReader.invalidate()
    readAttempt += 1
    unsubscribe?.()
    unsubscribe = null
    clearTimeout(readTimeout)
    readError = ''
    hold = null
    forkCapability = undefined
    forkProbe = undefined
    goalProbe = undefined
    goalOptions = undefined
    goalWritable = false
    mcpOffered = false
    sessionMcp.clear()
    mcpSignIn = undefined
    confirmed = false
    launchDirectory = ''
    fileRevision += 1
    mentionListing = undefined
    mentionLoading = undefined
    mentionsRevision += 1
    mentionRows.clear()
    canContinue = false
    canReadUsage = false
    hostSupport = structuredAgentSessionHostSupport([])
    optionsState = undefined
    schedule()
    if (phase === 'connected') beginRead()
  })
  if (cache) void cache.read().then((saved) => {
    if (!closed && !revoked?.() && !receivedLive && Array.isArray(saved?.items) &&
      Array.isArray(saved?.submissions) && Number.isFinite(saved.savedAt) && saved.items.length) {
      cached = saved
      schedule()
    }
  })
  beginRead()

  function fence() {
    if (closed || revoked?.() || !confirmed || confirmedGeneration !== client.getGeneration() || state.fence === null || client.getState() !== 'connected') {
      throw new Error('聊天正在同步，请稍后再试。')
    }
    return state.fence
  }

  async function readWebhook(hookId) {
    if (!WEBHOOK_HOOK_ID_PATTERN.test(hookId) || !worktreeId.startsWith('folder:')) return null
    const generation = client.getGeneration()
    const current = () => {
      if (closed || generation !== client.getGeneration() || client.getState() !== 'connected') throw new Error('聊天已变更。')
    }
    const policy = { failWhenDisconnected: true, timeoutMs: 8000, beforeSend: current }
    const [list, hook] = await Promise.all([
      botsListRead.request(client, {}, policy).then((reply) => botsListRead.interpret(reply)),
      webhookCardRead.request(client, { hookId }, policy).then((reply) => webhookCardRead.interpret(reply))
    ])
    current()
    if (!list.accepted || hook.hookId !== hookId) return null
    const bot = list.value.bots.find((row) => row.id === hook.botId)
    const owned = !!bot && botHomeWorktreeId(bot) === worktreeId
    return { hook, bot, owned, current, policy }
  }

  async function readSetupChoice(itemId) {
    const expected = fence()
    const generation = client.getGeneration()
    const item = state.items.find((row) => row.itemId === itemId)
    const card = item && setupChoiceCard(item.body)
    if (!card || !worktreeId.startsWith('folder:')) throw new Error('此 Google 设置卡片已不可用。')
    const current = () => {
      if (fence() !== expected || generation !== client.getGeneration() || !state.items.includes(item)) {
        throw new Error('Google 设置已变更，请刷新。')
      }
    }
    const policy = { failWhenDisconnected: true, timeoutMs: 8000, beforeSend: current }
    const list = botsListRead.interpret(await botsListRead.request(client, {}, policy))
    current()
    if (!list.accepted || !list.value.bots.some((bot) => bot.id === card.botId && botHomeWorktreeId(bot) === worktreeId)) {
      throw new Error('无法确认此 Google 设置所属的 Bot。')
    }
    const reading = googleSetupRead.interpret(await googleSetupRead.request(client, { botId: card.botId }, policy))
    current()
    return { card, view: projectSetupChoice(card, reading.run), policy, current }
  }

  async function mutate(method, fingerprintMethod, fields, guard, clientOperationId) {
    const expectedRuntimeFence = fence()
    const port = guard ? { sendRequest: (method, params, options) => client.sendRequest(method, params, {
      ...options, failWhenDisconnected: true, beforeSend: () => {
        if (fence() !== expectedRuntimeFence) throw new Error('聊天已变更。')
        guard()
        options?.beforeSend?.()
      }
    }) } : client
    const result = await requestStructuredAgentSessionMutation({ client: port, method, fingerprintMethod, sessionId,
      expectedRuntimeFence, fields, ...(clientOperationId ? { clientOperationId } : {}) })
    if (result.status !== 'accepted') {
      throw new Error(result.status === 'unknown' ? '桌面未确认，请先核对对话再重试。' : result.message)
    }
    return result.value
  }

  function optionRows() {
    if (!optionsState) return []
    return structuredAgentSessionShownSnapshot(optionsState).map(({ id, label, kind, settable, disabledReason, fallbackModel }) => {
      const choices = kind.type === 'select' ? kind.choices.filter((row) => !row.hidden).map((row) =>
        ({ id: row.value, title: row.label, detail: row.description ?? '' }))
        : [{ id: 'true', title: '开启', detail: '' }, { id: 'false', title: '关闭', detail: '' }]
      const value = kind.currentValue === undefined ? '' : String(kind.currentValue)
      return { id, title: label, detail: fallbackModel || disabledReason || kind.placeholder || '', value, choices, enabled: settable && choices.length > 0 }
    })
  }

  async function loadOptions() {
    const readFence = fence()
    if (!seed) throw new Error('桌面没有返回此对话所用的 Agent。')
    const generation = client.getGeneration?.()
    const revision = ++readingOptions
    const current = () => !closed && confirmed && state.fence === readFence && generation === client.getGeneration?.() && revision === readingOptions
    const [result, status] = await Promise.all([
      callAgentSession(client, 'agentSession.options', { sessionId }, 15000, { failWhenDisconnected: true }),
      readHostStatusReply(client, { timeoutMs: 6000, failWhenDisconnected: true }).then((reply) => decodeHostStatusReply(reply)?.status).catch(() => null)
    ])
    if (!Array.isArray(result?.models) || !result.current || !current()) throw new Error('对话选项已变更，请重新读取。')
    hostSupport = structuredAgentSessionHostSupport(status?.capabilities ?? [])
    const coherentCatalog = hostSupport.coherentModelCatalog === true
    let next = optionsState ?? createStructuredAgentSessionOptionState(agent, seed)
    if (coherentCatalog || result.modelsKnown === false || hostSupport.modelEffortDiscovery) {
      const params = { agent, sessionId, ...(hostSupport.modelEffortDiscovery && result.current.model ? { selectedModel: result.current.model } : {}) }
      const catalog = await callAgentSession(client, 'agentSession.modelCatalog', params, 8000, { failWhenDisconnected: true }).catch(() => null)
      if (!current()) throw new Error('对话选项已变更，请重新读取。')
      if (Array.isArray(catalog?.models)) next = applyStructuredAgentSessionModelCatalog(next, seed, catalog, { newLaunch: false, coherentCatalog })
    }
    next = applyStructuredAgentSessionOptions(next, seed, result, { newLaunch: false, coherentCatalog })
    optionsState = { ...next, permissionOwnSupported: status ? hostSupport.permissionOwn === true : null }
    optionsFence = readFence
    optionsGeneration = generation
    return optionRows()
  }

  function currentPrompt(itemId, expectedRevision, kind) {
    const item = actionableStructuredPrompts(state).find((row) => row.itemId === itemId && row.revision === expectedRevision && row.body.kind === kind)
    if (!item || `${itemId}:${expectedRevision}` === answered) throw new Error('这条请求已更新，请核对后再答复。')
    return item.body
  }

  // 同一轮输入共用目录请求，重连或切换会话后不能沿用旧结果。
  function readCatalog() {
    const expected = fence()
    const generation = client.getGeneration()
    if (catalogRead?.fence === expected && catalogRead.generation === generation && Date.now() - catalogRead.at < 60000) {
      return catalogRead.pending
    }
    const pending = Promise.all([
      readCommandOptions().catch(() => null),
      callAgentSession(client, 'agentSession.commands', { sessionId }, 30000, { failWhenDisconnected: true }).catch(() => null)
    ]).then(([support, reply]) => {
      if (fence() !== expected || client.getGeneration() !== generation) throw new Error('对话已变更，请重新读取命令。')
      const reported = Array.isArray(reply?.commands) ? reply.commands.filter((row) =>
        typeof row?.name === 'string' && /^\S+$/.test(row.name) && ['command', 'skill'].includes(row.kind)) : undefined
      const commands = structuredSessionSlashCommands(agent, support?.conversationCommands, reported, {
        compactInstructions: support?.compactInstructions === true,
        interactionModeSupported: support?.current?.interactionMode !== undefined
      })
      if (!reply && catalogRead?.pending === pending) catalogRead = undefined
      return { commands, reported }
    })
    catalogRead = { fence: expected, generation, at: Date.now(), pending }
    return pending
  }

  async function discoverSkills() {
    if (!hostSupport.discoverWorkspaceSkills) return []
    const expected = fence()
    const generation = client.getGeneration()
    if (discoveryRead?.fence === expected && discoveryRead.generation === generation && Date.now() - discoveryRead.at < 60000) {
      return discoveryRead.pending
    }
    const pending = nativeChatSkillDiscoveryRead.request(client, { worktreeId }, { failWhenDisconnected: true, timeoutMs: 8000 })
      .then((reply) => {
        if (fence() !== expected || client.getGeneration() !== generation) throw new Error('对话已变更，请重新读取技能。')
        const decoded = nativeChatSkillDiscoveryRead.interpret(reply)
        if (!decoded.accepted) throw new Error('无法读取工作区技能。')
        return decoded.value.skills.filter((row) => isNativeChatSkillForAgent(agent, row, decoded.value))
      })
    discoveryRead = { fence: expected, generation, at: Date.now(), pending }
    try { return await pending }
    catch (error) {
      if (discoveryRead?.pending === pending) discoveryRead = undefined
      throw error
    }
  }

  function readCommandOptions() {
    return callAgentSession(client, 'agentSession.options', { sessionId }, 15000, { failWhenDisconnected: true })
  }

  async function changeGoal(change, send) {
    const expectedRuntimeFence = fence()
    if (changingGoal) throw new Error('正在更新目标。')
    const generation = client.getGeneration()
    const beforeSend = () => {
      if (fence() !== expectedRuntimeFence || client.getGeneration() !== generation) throw new Error('会话已变更，请重新核对目标。')
    }
    changingGoal = true
    try {
      await probeGoal()
      beforeSend()
      const report = goalReport()
      if (change.kind === 'set' && (!change.objective || change.objective.length > AGENT_SESSION_THREAD_GOAL_OBJECTIVE_MAX_LENGTH)) {
        throw new Error('请输入 1 至 4000 字符的目标。')
      }
      if (report?.hostChanges && goalWritable) {
        const port = { sendRequest(method, params, options) {
          beforeSend()
          return client.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend })
        } }
        const result = await requestStructuredAgentSessionMutation({ client: port, sessionId, expectedRuntimeFence,
          method: 'agentSession.threadGoal', fingerprintMethod: 'agentSession.threadGoal', fields: { change } })
        if (result.status !== 'accepted' || result.value?.change !== change.kind) throw new Error(result.message || '桌面未确认目标变更。')
        return true
      }
      const agentCommand = report?.goal && !report.hostChanges && agentOwnedThreadGoalCommand(change, agentResumesGoal)
      if (agentCommand && !runningStructuredAgentSessionTurnId(state)) { await send(agentCommand); return true }
      throw new Error('当前会话无法执行此目标操作。')
    } finally { changingGoal = false }
  }

  return {
    dictation,
    async accountUsage() {
      const expectedFence = fence()
      if (!canReadUsage) throw new Error('当前会话不支持查询用量。')
      const generation = client.getGeneration()
      const reply = await callAgentSession(client, 'agentSession.accountUsage', { sessionId }, 45000, { failWhenDisconnected: true })
      if (generation !== client.getGeneration() || expectedFence !== fence()) throw new Error('会话已变更，请重新查询。')
      if (reply?.status === 'unsupported' && reply.reason === 'apiKeyAuth') {
        return { account: '', meters: [], note: '此会话使用 API 密钥，无法查询 Codex 订阅额度。' }
      }
      if (reply?.status === 'unsupported' && reply.reason === 'codexVersion') {
        return { account: '', meters: [], note: '桌面 Codex 版本不支持用量查询，请更新 Codex。' }
      }
      const limits = ProviderRateLimitsSchema.safeParse(reply?.rateLimits)
      const account = reply?.account
      if (reply?.status !== 'ok' || !limits.success || limits.data.provider !== 'codex' ||
          !['managed', 'system', 'shared'].includes(account?.kind)) throw new Error('无法读取 Codex 用量，请重试。')
      const label = account.kind === 'system' ? '系统默认' : [account.displayName, account.email]
        .filter((value, index, values) => typeof value === 'string' && value && values.indexOf(value) === index).join(' · ')
      return { account: label || (account.kind === 'shared' ? '当前共享账户' : 'Codex 账户'), meters: meters(limits.data, false, false),
        note: limits.data.error ?? '' }
    },
    readDraft(onSent) {
      if (!draftKey) return Promise.resolve('')
      const previous = draftRecord
      return withDraftStorage(async () => {
        const record = await storage.getItem(draftKey)
        const saved = record ? JSON.parse(record) : null
        if (draftRecord === previous) {
          pickedSkills = saved?.skills ?? []
          leadingSkill = saved?.leadingSkill ?? ''
          draftRecord = record
        }
        if (!saved) return ''
        const { id, text } = saved
        const delivery = sendingDrafts.get(id)
        const restore = (accepted) => {
          if (closed || draftRecord !== record) return
          if (accepted) {
            draftRecord = null
            pickedSkills = []
            leadingSkill = ''
            onSent?.()
          } else if (saved.operation) {
            unresolvedDraft = { record, id: saved.operation.id, files: [], onSent }
            void reconcileDraft()
          }
        }
        if (delivery) void delivery.then(restore)
        else restore(false)
        return draftRecord === record ? text : ''
      })
    },
    saveDraft(text) {
      if (closed) return Promise.resolve()
      unresolvedDraft = undefined
      pickedSkills = pickedSkillsInText(text, pickedSkills)
      if (!this.isSkillMessage(text)) leadingSkill = ''
      if (!draftKey) return Promise.resolve()
      draftRecord = text ? JSON.stringify({ id: randomUUID(), text,
        ...(pickedSkills.length ? { skills: pickedSkills } : {}), ...(leadingSkill ? { leadingSkill } : {}) }) : null
      return writeDraft(draftRecord).then(() => {})
    },
    async readToolOutput(itemId) {
      const expectedFence = fence()
      const generation = client.getGeneration()
      if (!state.items.some((item) => item.itemId === itemId && item.shortened)) throw new Error('工具记录已变更。')
      const { item } = await callAgentSession(client, 'agentSession.item', { sessionId, itemId }, 30000, { failWhenDisconnected: true })
      if (generation !== client.getGeneration() || expectedFence !== fence() || item?.itemId !== itemId ||
        !isAdmissibleAgentJournalRenderItem(item)) throw new Error('无法读取完整工具输出。')
      const output = nativeChatToolFullPayload(item.body)
      if (!output) throw new Error('无法读取完整工具输出。')
      const partial = nativeChatToolOutputPartialSizes(output)
      return { text: output.head, note: partial ? `已显示 ${partial.shown}，共 ${partial.total}` : '' }
    },
    retryRead() {
      if (!closed && readError && client.getState() === 'connected') readTranscript()
    },
    readVisual: openChatVisuals(client, sessionId, () => !closed),
    async readWebhookCard(hookId) {
      const context = await readWebhook(hookId)
      if (!context) return null
      const { hook, bot, owned } = context
      return { title: hook.automationName, botName: bot?.name ?? '', state: hook.state, lastAt: hook.lastCall?.at ?? 0, canCopy: owned }
    },
    async copyWebhookCard(hookId, wanted) {
      const context = await readWebhook(hookId)
      if (!context?.owned || !wanted()) return false
      const reveal = webhookKeyReveal.interpret(await webhookKeyReveal.request(client, { hookId }, context.policy))
      context.current()
      if (!wanted() || !reveal.url) return false
      await device.serve('native.clipboard.write', { value: reveal.url })
      return true
    },
    async actOnImage(uri, operation, isCurrent) {
      const result = await device.actOnImage(uri, operation, () => !closed && isCurrent())
      return !result?.cancelled
    },
    async beginQueueEdit(id) {
      const runtimeFence = fence()
      if (queueEdit || changingQueue || !hostSupport.queuedMessageEdit || !queueCards().some((row) => row.messageId === id && row.hold !== 'sending')) {
        throw new Error('这条排队消息暂时无法编辑。')
      }
      const body = state.queuedMessages?.find((row) => row.messageId === id)?.body
      const text = body ? queuedMessageEditableText(body) : null
      if (text === null) throw new Error('这条排队消息不可编辑。')
      const fingerprint = agentSessionSendBodyFingerprint(sessionId, body)
      const generation = client.getGeneration()
      const lease = startMobileQueuedEditLease({ sessionId, messageId: id, expectedBodyFingerprint: fingerprint,
        getClient: () => client.getGeneration() === generation ? client : null,
        onLost: () => {
          if (queueEdit?.lease === lease) {
            closeQueueEdit()
            report('排队消息已变更，编辑未保存。')
          }
        } })
      const edit = { id, body, fingerprint, runtimeFence, generation, lease, kept: queuedEditKeptImages(body), added: [], skills: body.skills ?? [], skillMatches: new Map() }
      queueEdit = edit
      try {
        const result = await lease.acquired
        if (result.status !== 'held' || result.fingerprint !== fingerprint || queueEdit !== edit || fence() !== runtimeFence) {
          throw new Error('排队消息已变更，请重新打开。')
        }
        schedule()
        return queueEditView(edit, text)
      } catch (error) {
        if (queueEdit === edit) closeQueueEdit()
        throw error
      }
    },
    cancelQueueEdit: closeQueueEdit,
    async googleSetup(itemId) {
      return (await readSetupChoice(itemId)).view
    },
    async answerGoogleSetup(itemId, revision, values) {
      const { card, view, policy, current } = await readSetupChoice(itemId)
      const selected = [...new Set(values)]
      const choiceLocked = ['path', 'account', 'services'].includes(card.card) && view.receipt && !view.canChange
      if (!view.open || view.revision !== revision || choiceLocked || !selected.length ||
        (card.card !== 'services' && selected.length !== 1) || selected.some((id) => !view.choices.some((choice) => choice.id === id))) {
        throw new Error('Google 设置已变更，请刷新后重试。')
      }
      let answerCard = card.card
      let answerValues = selected
      if (card.card === 'progress' || card.card === 'step') {
        answerCard = selected[0] === 'other' ? 'account' : 'step'
        answerValues = selected[0].split(':')
      }
      const reading = googleSetupAnswer.interpret(await googleSetupAnswer.request(client,
        { botId: card.botId, card: answerCard, values: answerValues }, policy))
      current()
      return projectSetupChoice(card, reading.run)
    },
    removeQueueImage(id, imageId, text) {
      const edit = currentQueueEdit(id)
      if (!hostSupport.queuedMessageImageEdit || edit.uploading) throw new Error('暂时无法移除排队图片。')
      const before = edit.kept.map((image) => image.id)
      edit.kept = edit.kept.filter((image) => image.id !== imageId)
      edit.added = edit.added.filter((image) => image.id !== imageId)
      return queueEditView(edit, queuedEditTextForKeptImages(text, before, edit.kept.map((image) => image.id)))
    },
    async addQueueImage(id, source, text) {
      const edit = currentQueueEdit(id)
      const check = () => {
        if (currentQueueEdit(id) !== edit || !hostSupport.queuedMessageImageEdit) throw new Error('排队消息已变更，请重新打开。')
      }
      check()
      if (edit.uploading) throw new Error('正在添加图片。')
      if (edit.kept.length + edit.added.length >= 8) throw new Error('每条消息最多可附加 8 张图片。')
      if (source !== 'library' && source !== 'files') throw new Error('请选择图片来源。')
      edit.uploading = true
      try {
        const image = await pickAttachment(source, true, check)
        if (image) edit.added.push(image)
        return queueEditView(edit, text)
      } finally { edit.uploading = false }
    },
    queueSkillQuery(text, caret) {
      if (!hostSupport.discoverWorkspaceSkills) return null
      const trigger = chatSkillTrigger(agent, text, caret)
      return trigger ? trigger.prefix + trigger.query : null
    },
    async queueSkills(id, text, caret) {
      const edit = currentQueueEdit(id)
      const trigger = chatSkillTrigger(agent, text, caret)
      if (!trigger || !hostSupport.discoverWorkspaceSkills) return []
      const at = (edit.skillRead ?? 0) + 1
      edit.skillRead = at
      const scanned = await discoverSkills()
      if (currentQueueEdit(id) !== edit || edit.skillRead !== at) return []
      const items = buildNativeChatPickerItems([], nativeChatPickerScannedSkills(getNativeChatAgentProfile(agent), scanned),
        trigger.query, trigger.sigil, undefined, 12, trigger.prefix)
      edit.skillMatches = new Map(items.filter((item) => item.kind === 'skill').map((item) => [item.id, item]))
      return [...edit.skillMatches.values()].map((item) => ({ id: item.id, title: item.token, detail: item.description ?? '' }))
    },
    pickQueueSkill(id, text, caret, itemId) {
      const edit = currentQueueEdit(id)
      const item = edit.skillMatches.get(itemId)
      if (!item || !chatSkillTrigger(agent, text, caret)) throw new Error('技能选择已变更。')
      const path = item.path ?? item.sources[0]?.skillFilePath
      if (path && hostSupport.queuedMessageSkillsEdit) {
        edit.skills = [...edit.skills.filter((skill) => skill.name !== item.name), { name: item.name, path }]
      }
      return applyPickerSuggestion(text, caret, item)
    },
    async saveQueueEdit(id, text) {
      const edit = currentQueueEdit(id)
      if (edit.uploading) throw new Error('请等图片添加完成。')
      const imagesCapable = hostSupport.queuedMessageImageEdit === true
      if (!imagesCapable && (edit.added.length || edit.kept.length !== queuedEditKeptImages(edit.body).length)) {
        throw new Error('桌面 Orca 暂不支持保存修改后的图片。')
      }
      const fields = queuedEditInput(edit.body, { text, kept: edit.kept, added: edit.added }, imagesCapable)
      if (hostSupport.queuedMessageSkillsEdit) fields.skills = pickedSkillsInText(fields.text, edit.skills, ['$', '/'])
      const desired = queuedMessageWithEdit(edit.body, fields)
      if (!desired.ok) throw new Error('请输入有效的消息内容。')
      if (desired.body === edit.body) { closeQueueEdit(); return }
      changingQueue = true
      try {
        const method = 'agentSession.queuedMessageUpdate'
        const result = await mutate(method, method, { messageId: id, expectedBodyFingerprint: edit.fingerprint, ...fields })
        if (result.messageId !== id || !['updated', 'unchanged'].includes(result.status)) throw new Error('排队消息已变更，编辑未保存。')
        if (queueEdit === edit) closeQueueEdit()
      } finally { changingQueue = false }
    },
    async queueAction(action, id, neighbor) {
      fence()
      if (changingQueue || queueEdit) throw new Error('正在处理排队消息。')
      const cards = queueCards()
      const row = cards.find((card) => card.messageId === id && card.hold !== 'sending')
      let method, fields, clientOperationId
      if (action === 'resume' && state.queuePause) {
        method = 'agentSession.queuedMessagesResume'
        fields = {}
      } else if (action === 'sendAll') {
        const liveBatch = queueBatchLive(hostSupport.queueBatchLive === true, runningStructuredAgentSessionTurnId(state), false)
        const activePrompt = actionableStructuredPrompts(state).some((row) => `${row.itemId}:${row.revision}` !== answered)
        const block = queueBatchClientBlock({
          stopping: false,
          prompt: activePrompt,
          editing: Boolean(queueEdit),
          working: Boolean(runningStructuredAgentSessionTurnId(state)) && !liveBatch,
          unavailable: !confirmed
        })
        const offer = hostSupport.queueBatch === true && cards.length >= 2
          ? queueBatchOffer(state.queuedMessages, cards, block, liveBatch)
          : queueBatchOffer.clear()
        const batch = offer?.buildBatch?.()
        if (!batch) throw new Error('当前无法全部发送排队消息。')
        const attempt = queueBatchAttempt(batch, queueBatchAttemptState, () => createStructuredAgentSessionOperationId(randomUUID))
        queueBatchAttemptState = attempt
        method = QUEUE_BATCH_METHOD
        fields = { batch }
        clientOperationId = attempt.operationId
      } else if (action === 'send' && row && !row.waitsForAgent) {
        method = 'agentSession.queuedMessageSend'
        fields = { messageId: id }
      } else if (action === 'delete' && row) {
        method = 'agentSession.queuedMessageDelete'
        fields = { messageId: id }
      } else if ((action === 'up' || action === 'down') && hostSupport.queuedMessageReorder && row &&
        cards.some((card) => card.messageId === neighbor && card.messageId !== id && card.hold !== 'sending')) {
        method = 'agentSession.queuedMessageMove'
        fields = { messageId: id, ...(action === 'up' ? { beforeMessageId: neighbor } : { afterMessageId: neighbor }) }
      } else throw new Error('排队消息已变更。')
      changingQueue = true
      try {
        const result = await mutate(method, method, fields, undefined, clientOperationId)
        if (action === 'sendAll') queueBatchAttemptState = null
        if (action === 'delete' && !result.deleted && result.disposition === 'dispatched') throw new Error('这条消息已发送。')
        if ((action === 'up' || action === 'down') && !['moved', 'unchanged'].includes(result.status)) throw new Error('队列已变更，请重新操作。')
      } finally { changingQueue = false }
    },
    mentionQuery(text, caret, prefix) { return mentionTrigger(text, caret, prefix)?.query ?? null },
    async mentionBots(query, botId, prefix) {
      const revision = ++mentionsRevision
      mentionRows.clear()
      const generation = client.getGeneration()
      const check = () => {
        if (closed || revoked?.() || generation !== client.getGeneration() || client.getState() !== 'connected') throw new Error('聊天连接已变更。')
      }
      check()
      if (mentionListing?.generation !== generation) {
        if (mentionLoading?.generation !== generation) {
          const pending = { generation, read: (async () => {
            const policy = { failWhenDisconnected: true, timeoutMs: 6000, beforeSend: check }
            const caps = decodeHostStatusReply(await readHostStatusReply(client, policy))?.status?.capabilities ?? []
            const read = caps.includes(BOTS_MOBILE_RUNTIME_CAPABILITY) ? botsListRead.interpret(await botsListRead.request(client, {}, policy)) : null
            if (read && !read.accepted) throw new Error('无法读取 Bots。')
            const picks = caps.includes(BOTS_CHAT_MENTIONS_RUNTIME_CAPABILITY)
            const bots = (read?.value.enabled ? read.value.bots : []).map((bot) => ({ ...bot, own: botHomeWorktreeId(bot) === worktreeId }))
              .filter((bot) => !bot.own || picks).sort((first, second) => Number(second.own) - Number(first.own))
            return { generation, picks, bots, members: bots.map((bot) => ({ key: bot.id, name: bot.name })) }
          })() }
          mentionLoading = pending
        }
        const pending = mentionLoading
        try {
          const listing = await pending.read
          check()
          if (revision !== mentionsRevision) return []
          mentionListing = listing
        } finally { if (mentionLoading === pending) mentionLoading = undefined }
      }
      const { bots, picks, members } = mentionListing
      if (botId) {
        const bot = bots.find((entry) => entry.id === botId && !entry.paused)
        if (!picks || !bot) throw new Error('此 Bot 对话不可用。')
        const read = botChatsRead.interpret(await botChatsRead.request(client, { botId, callerSessionId: sessionId },
          { failWhenDisconnected: true, timeoutMs: 6000, beforeSend: check }))
        check()
        if (revision !== mentionsRevision) return []
        if (!read?.accepted) throw new Error('无法读取 Bot 对话。')
        return botMentionChatsMatching(read.value.chats.filter(botMentionOffersChat)
          .sort((a, b) => Number(b.home) - Number(a.home) || b.lastActivityAt - a.lastActivityAt)
          .map((chat) => ({ chat, title: chat.home ? '主聊天' : chat.title || '新聊天',
            search: `${chat.home ? '主聊天 Home Chat' : chat.title || '新聊天'}\n${chat.lastSaid ?? chat.lastAsked ?? ''}` })), query.slice(prefix.length)).slice(0, 8)
          .map(({ chat, title }) => {
            const id = JSON.stringify([botId, chat.id])
            mentionRows.set(id, botMentionToken(bot, chat.home && !bot.own ? undefined : chat.id))
            return { id, title, detail: chat.lastSaid ?? chat.lastAsked ?? '', enabled: true, chats: false, own: false }
          })
      }
      return rankNativeChatRoomMembers(members, query).matches.slice(0, 8).map(({ value }) => {
        const bot = bots.find((row) => row.id === value)
        const id = JSON.stringify([bot.id])
        if (!bot.paused && !bot.own) mentionRows.set(id, botMentionToken(bot))
        return { id, title: bot.name, detail: bot.paused ? '已暂停' : bot.own ? '你的其他对话' : '', enabled: !bot.paused,
          chats: picks && !bot.paused, own: bot.own, botId: bot.id }
      })
    },
    pickMention(text, caret, id, prefix) {
      fence()
      if (mentionListing?.generation !== client.getGeneration()) return { draft: text, caret }
      const token = mentionRows.get(id)
      return token ? applyMentionSuggestion(text, caret, '', token, (query) =>
        prefix !== undefined ? query.startsWith(prefix) : nativeChatRoomNameMatches(mentionListing?.members ?? [], query)) : { draft: text, caret }
    },
    checkFileLink: fileLinks.checked,
    resolveFileLink: fileLinks.resolve,
    async openMailSender(itemId, index, showing) {
      fence()
      const from = mailTargets.get(itemId)
      const sender = from?.senders[index]
      if (!sender || !agentMessageSenderCanOpen(sender) || index >= 3) throw new Error('找不到发件人的会话。')
      const generation = client.getGeneration()
      const deadline = Date.now() + 15000
      const current = () => !closed && !revoked?.() && showing() && client.getState() === 'connected' &&
        generation === client.getGeneration() && Date.now() < deadline
      if (!current()) throw new Error('会话已变更。')
      const messageIds = from.orchestration?.message === 'mail-notice' ? from.orchestration.messages
        .filter((message) => message.from === sender.party.address).map((message) => message.messageId) : []
      const result = await openMobileStructuredSession({ client, current, source: { kind: 'sender', party: sender.party, displayName: sender.name ?? undefined, messageIds } })
      if (current() && result.kind === 'opened') return { worktreeId: result.target.worktreeId, paneKey: result.target.sessionId }
      if (current() && result.kind === 'terminal') {
        const target = await openMobileAgentMessageTerminal(client, result.handle, current, deadline)
        if (current() && !('failure' in target)) return { worktreeId: target.worktreeId, paneKey: target.paneKey }
      }
      throw new Error('无法打开该发件人的会话。')
    },
    async findFiles(query) {
      if (closed) return []
      const generation = client.getGeneration()
      const normalized = query.trim().toLowerCase().slice(0, 256)
      const reply = await nativeChatFileSearchRead.request(client, {
        worktree: `id:${worktreeId}`, query: normalized, limit: 16
      }, { failWhenDisconnected: true, timeoutMs: 8000 })
      if (closed || generation !== client.getGeneration()) return []
      const result = nativeChatFileSearchRead.interpret(reply)
      if (!result.accepted) throw new Error(reply.error?.message || '无法读取工作区文件。')
      return rankQuickOpenFiles(normalized, getPreparedQuickOpenFiles(withFolderPaths(result.value)), 12)
        .map(({ path }) => ({ id: path, title: path, detail: '' }))
    },
    async readImage(path) {
      if (closed || typeof path !== 'string' || !path.trim()) return ''
      const generation = client.getGeneration()
      const uri = await readHostChatImage({ client, worktreeId }, path, imageReadLifetime.signal)
      if (closed || generation !== client.getGeneration()) return ''
      return uri ? chatImage({ url: uri }).uri : ''
    },
    options: loadOptions,
    async mcp(action, server, value) {
      const expected = fence()
      const generation = client.getGeneration()
      await probeGoal()
      if (fence() !== expected || generation !== client.getGeneration()) throw new Error('会话已变更，请重新加载 MCP。')
      if (!mcpOffered) throw new Error('当前桌面或 Agent 不支持会话内 MCP。')
      const previous = sessionMcp.get(server)
      const allowed = action === 'status' || action === 'toggle' && previous?.canToggle && ['true', 'false'].includes(value) ||
        action === 'reconnect' && previous?.canReconnect || action === 'signIn' && previous?.canSignIn ||
        action === 'finishSignIn' && mcpSignIn?.server === server && mcpSignIn?.finish === 'callback'
      if (!allowed) throw new Error('此 MCP 操作已不可用，请刷新。')
      const operation = { action, ...(action !== 'status' ? { server } : {}) }
      if (action === 'toggle') operation.enabled = value === 'true'
      if (action === 'finishSignIn') {
        if (!/^https?:\/\/[^\s]+$/i.test(value)) throw new Error('请粘贴浏览器跳转后的地址。')
        operation.callbackUrl = value
      }
      const result = await callAgentSession(client, 'agentSession.mcp', { sessionId, operation }, 90000, { failWhenDisconnected: true })
      if (fence() !== expected || generation !== client.getGeneration()) throw new Error('会话已变更，请重新加载 MCP。')
      if (result?.status === 'unsupported') throw new Error('当前桌面或 Agent 不支持会话内 MCP。')
      if (!['ok', 'not-running'].includes(result?.status)) throw new Error('无法读取或更新会话的 MCP 服务。')
      const rows = Array.isArray(result.servers) ? result.servers.filter((row) => typeof row?.name === 'string' && row.name) : []
      sessionMcp = new Map(rows.map((row) => [row.name, row]))
      const signIn = result.signIn
      if (signIn?.server === server && ['callback', 'external'].includes(signIn?.finish) && /^https?:\/\/[^\s]+$/i.test(signIn?.url)) {
        mcpSignIn = { server, finish: signIn.finish, url: signIn.url }
      } else if (action === 'finishSignIn' || action === 'signIn') mcpSignIn = undefined
      return { rows: rows.map((row) => ({ id: row.name, title: agentSessionMcpServerDisplayName(row), status: row.status,
        detail: [row.source, Number.isSafeInteger(row.toolCount) ? `${row.toolCount} 个工具` : ''].filter(Boolean).join(' · '),
        canSignIn: row.canSignIn === true, canReconnect: row.canReconnect === true, canToggle: row.canToggle === true })),
        idle: result.status === 'not-running', signIn: mcpSignIn ?? null }
    },
    goal(action, text) {
      const change = action === 'set' ? { kind: 'set', objective: text.trim() } : action === 'clear' ? { kind: 'clear' }
        : ['pause', 'resume'].includes(action) ? { kind: 'status', status: action === 'pause' ? 'paused' : 'active' } : null
      if (!change) throw new Error('此目标操作不可用。')
      return changeGoal(change, (value) => this.send(value))
    },
    async commands() {
      const { commands } = await readCatalog()
      return commands.map((row) => ({ id: row.name, title: `/${row.name}`,
        detail: [row.argumentHint, row.description].filter((value) => typeof value === 'string').join(' · ') }))
    },
    skillQuery(text, caret) {
      const trigger = chatSkillTrigger(agent, text, caret)
      return trigger ? trigger.prefix + trigger.query : null
    },
    async skills(text, caret) {
      const trigger = chatSkillTrigger(agent, text, caret)
      if (!trigger) return []
      const menu = { fence: fence(), generation: client.getGeneration(), query: trigger.prefix + trigger.query }
      skillMenu = menu
      const catalog = readCatalog()
      const [{ commands, reported }, scanned] = await Promise.all([catalog, discoverSkills().catch(async (error) => {
        // 桌面已上报的技能可独立使用，扫描失败时仍允许选择。
        if (nativeChatSessionSkills(agent, (await catalog).reported)?.length) return []
        throw error
      })])
      if (menu !== skillMenu || menu.fence !== fence() || menu.generation !== client.getGeneration()) return []
      const items = buildNativeChatPickerItems(nativeChatPickerCommands(agent, commands, scanned),
        nativeChatPickerScannedSkills(getNativeChatAgentProfile(agent), scanned), trigger.query, trigger.sigil,
        nativeChatSessionSkills(agent, reported), 10, trigger.prefix)
      menu.matches = new Map(items.filter((item) => item.kind === 'skill').map((item) => [item.id, item]))
      return [...menu.matches.values()].map((item) => ({ id: item.id, title: item.token, enabled: !item.unavailableReason,
        detail: [item.location, item.unavailableReason || item.description].filter(Boolean).join(' · ') }))
    },
    pickSkill(text, caret, id) {
      const item = skillMenu?.matches?.get(id)
      if (!item || item.unavailableReason || skillMenu.fence !== fence() || skillMenu.generation !== client.getGeneration() ||
          skillMenu.query !== this.skillQuery(text, caret)) throw new Error('技能选择已变更，请重新打开。')
      const next = applyPickerSuggestion(text, caret, item)
      if (!next.insertedToken) throw new Error('技能选择已变更，请重新打开。')
      skillMenu = undefined
      if (next.caret === item.token.length + 1) {
        leadingSkill = item.token
        next.draft = `${item.token} ${next.draft.slice(next.caret).trimStart()}`
      }
      const path = item.path ?? item.sources[0]?.skillFilePath
      pickedSkills = pickedSkills.filter((skill) => skill.name !== item.name)
      if (path && hostSupport.sendSkills) pickedSkills.push({ name: item.name, path })
      return next
    },
    isSkillMessage(text) {
      return !!leadingSkill && text.startsWith(leadingSkill) && (text.length === leadingSkill.length ||
        /\s/.test(text.charAt(leadingSkill.length)))
    },
    pickCommand() { leadingSkill = '' },
    async command(text, hasAttachments) {
      if (this.isSkillMessage(text)) return { handled: false, picker: false, sessionId: '' }
      const token = /^\/([^\s]+)/.exec(text)?.[1]?.toLowerCase()
      const conversation = token === 'clear' || token === 'compact' || token === 'new' && agent === 'codex'
      const option = token === 'model' || token === 'effort' || token === 'plan' || token === 'default'
      const goal = token === 'goal'
      if (!conversation && !option && !goal) return { handled: false, picker: false, sessionId: '' }
      const expected = fence()
      const generation = client.getGeneration()
      const check = () => {
        if (fence() !== expected || client.getGeneration() !== generation) throw new Error('对话已变更，请重新执行命令。')
      }
      if (option) await loadOptions()
      if (goal) await probeGoal()
      const support = conversation ? await readCommandOptions() : null
      check()
      if (goal && (!goalWritable || !goalReport()?.hostChanges)) return { handled: false, picker: false, sessionId: '' }
      const snapshot = option && optionsState ? structuredAgentSessionShownSnapshot(optionsState) : []
      if (!conversation && (token === 'plan' || token === 'default') && !snapshot.some((entry) => entry.id === 'interactionMode')) {
        return { handled: false, picker: false, sessionId: '' }
      }
      if (hasAttachments) throw new Error('请先移除附件，再执行会话命令。')
      let picker = false
      let replacement = ''
      const outcome = await dispatchStructuredAgentSessionComposerCommand(text, {
        agent, snapshot, conversationCommands: support?.conversationCommands,
        compactInstructions: support?.compactInstructions === true,
        changeThreadGoal: goal ? (change) => changeGoal(change, (value) => this.send(value)) : undefined,
        invokeAction: async () => { picker = true; return true },
        setOption: async (id, value) => { check(); await this.chooseOption(id, String(value)); return true },
        runConversationCommand: async (command, instructions) => {
          check()
          if (runningStructuredAgentSessionTurnId(state) || actionableStructuredPrompts(state).some((row) => `${row.itemId}:${row.revision}` !== answered)) {
            return { accepted: false, error: '请等智能体完成当前工作或回答请求后再执行。' }
          }
          const port = { sendRequest(method, params, options) {
            check()
            return client.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend: check })
          } }
          const result = await requestStructuredAgentSessionMutation({ client: port, sessionId, expectedRuntimeFence: expected,
            method: 'agentSession.conversationCommand', fingerprintMethod: 'agentSession.conversationCommand',
            fields: agentSessionConversationCommandFields(command, { instructions }), timeoutMs: AGENT_SESSION_CONVERSATION_COMMAND_TIMEOUT_MS })
          if (result.status !== 'accepted' || !isAgentSessionConversationCommandResult(result.value) || result.value.state !== 'completed') {
            return { accepted: false, error: result.message || '桌面未确认会话命令，请核对后再试。' }
          }
          if (result.value.command !== command || result.value.error) {
            return { accepted: false, error: result.value.error || '桌面返回了另一个命令的结果。' }
          }
          replacement = result.value.replacementSessionId ?? ''
          return { accepted: true, error: null }
        }
      })
      if (outcome.handled && (!outcome.accepted || outcome.error)) throw new Error(outcome.error || '无法执行此会话命令。')
      return { handled: outcome.handled, picker, sessionId: replacement }
    },
    async fork(itemId) {
      const expectedFence = fence()
      const generation = client.getGeneration()
      const eligible = forkableResponses()
      const throughItemId = itemId || eligible.at(-1)
      if (forking || !isTuiAgent(agent) || !throughItemId || !eligible.includes(throughItemId)) {
        throw new Error('当前没有可分叉的回复。')
      }
      const beforeSend = () => {
        if (fence() !== expectedFence || client.getGeneration() !== generation || !forkableResponses().includes(throughItemId)) {
          throw new Error('对话已变更，请重新选择回复。')
        }
      }
      const port = { sendRequest(method, params, options) {
        beforeSend()
        return client.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend })
      } }
      forking = true
      try {
        const result = await forkMobileStructuredAgentSession(port, worktreeId, agent, { sessionId, throughItemId })
        if (result.kind !== 'created') throw new Error(result.message)
        return result.sessionId
      } finally { forking = false }
    },
    async chooseOption(id, choice) {
      if (changingOption || optionsFence !== fence() || optionsGeneration !== client.getGeneration?.() || !optionsState) {
        throw new Error('请先读取此对话的当前选项。')
      }
      const row = structuredAgentSessionShownSnapshot(optionsState).find((entry) => entry.id === id)
      const kind = row?.kind
      const acceptable = kind?.type === 'select' ? kind.choices.some((value) => !value.hidden && value.value === choice)
        : kind?.type === 'boolean' && ['true', 'false'].includes(choice)
      if (!row?.settable || !acceptable) throw new Error('此选项当前不可用。')
      const value = encodeStructuredAgentSessionOptionValue(id, kind.type === 'boolean' ? choice === 'true' : choice)
      if (value === null) throw new Error('这个值无法发送给桌面。')
      const snapshot = optionsState
      const at = optionsFence
      const generation = optionsGeneration
      const revision = ++readingOptions
      changingOption = true
      try {
        const result = await mutate('agentSession.setOption', 'agentSession.setOption', { key: id, value })
        if (closed || state.fence !== at || client.getGeneration?.() !== generation || readingOptions !== revision) {
          throw new Error('对话已变更，请重新读取选项。')
        }
        if (result?.key === id && typeof result.value === 'string') {
          optionsState = commitStructuredAgentSessionOption(snapshot, id, result.value)
          if (result.options) optionsState = commitStructuredAgentSessionOptionValues(optionsState, result.options)
        }
        catalogRead = undefined
        skillMenu = undefined
        return await loadOptions()
      } catch (error) {
        optionsState = undefined
        throw error
      } finally { changingOption = false }
    },
    async attach(source, onSelected) {
      const expectedFence = fence()
      if (!['library', 'files', 'clipboard'].includes(source)) throw new Error('请选择附件来源。')
      if (attachments.size >= 8) throw new Error('每条消息最多可附加 8 个文件。')
      const generation = client.getGeneration()
      const check = () => {
        if (generation !== client.getGeneration() || fence() !== expectedFence) throw new Error('聊天已变更，请重新选择附件。')
      }
      const file = await pickAttachment(source, source !== 'files', check, onSelected)
      if (!file) return null
      const { path, ...preview } = file
      attachments.set(file.id, { path, name: file.name, image: file.image })
      return preview
    },
    removeAttachment(id) { attachments.delete(id) },
    async send(text, attachmentIds = [], onSent) {
      const expectedRuntimeFence = fence()
      const generation = client.getGeneration()
      const draft = draftRecord ? JSON.parse(draftRecord) : null
      const sentDraft = draft?.text === text ? draft : null
      const skills = hostSupport.sendSkills ? pickedSkillsInText(text, pickedSkills) : []
      if (skills.length > MAX_SKILL_REFS) throw new Error(`每条消息最多可选择 ${MAX_SKILL_REFS} 个技能文件。`)
      let sentRecord = sentDraft ? draftRecord : null
      const clientMessageId = sentDraft?.operation?.id ?? createStructuredAgentSessionOperationId(randomUUID)
      let cancelledBeforeSend = false
      let submitted = false
      let draftError = ''
      const beforeSend = () => {
        if (closed || !confirmed || client.getState() !== 'connected' ||
            generation !== client.getGeneration() || expectedRuntimeFence !== state.fence) {
          cancelledBeforeSend = true
          throw new Error('聊天连接已变更，消息未发送。')
        }
      }
      const port = { async sendRequest(method, params, options) {
        beforeSend()
        if (sentDraft) {
          const { payloadFingerprint: fingerprint } = params.envelope
          if (sentDraft.operation && sentDraft.operation.fingerprint !== fingerprint) {
            draftError = '上一条发送尚未确认，发送内容或设置已变更。请先核对桌面对话，再编辑草稿后发送。'
            throw new Error(draftError)
          }
          if (!sentDraft.operation) {
            // Persist the operation ID before handing the request to the transport.
            const next = JSON.stringify({ ...sentDraft, operation: { id: clientMessageId, fingerprint } })
            try {
              if (!await writeDraft(next, sentRecord)) draftError = '草稿已变更，请重新发送。'
            } catch {
              draftError = '无法保存本次发送记录，消息未发送。'
            }
            if (draftError) throw new Error(draftError)
            if (draftRecord === sentRecord) draftRecord = next
            sentRecord = next
          }
          beforeSend()
        }
        return client.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend: () => {
          beforeSend()
          submitted = true
        } })
      } }
      const files = attachmentIds.map((id) => attachments.get(id))
      if (files.some((file) => !file)) throw new Error('附件已不可用，请重新选择。')
      const images = files.filter((file) => file.image).map((file) => ({ path: file.path, previewUri: '' }))
      let refusal = ''
      if (changingOption) throw new Error('正在更新对话选项。')
      const choices = optionsState && optionsFence === state.fence && optionsGeneration === client.getGeneration?.()
        ? hostSupport.sendSelection ? { selection: structuredAgentSessionMessageSelection(optionsState) }
          : hostSupport.sendOptions ? { options: structuredAgentSessionSendSelection(optionsState) } : {} : {}
      if (sentDraft && sendingDrafts.has(sentDraft.id)) throw new Error('这条草稿正在发送，请等待桌面确认。')
      if (sentDraft) unresolvedDraft = undefined
      let settleDraft
      if (sentDraft) sendingDrafts.set(sentDraft.id, new Promise((resolve) => { settleDraft = resolve }))
      let accepted = false
      try {
        const outcome = await sendMobileStructuredAgentSessionMessage({
          client: port, sessionId, expectedRuntimeFence, ...choices,
          ...(hostSupport.queuedMessages ? { delivery: 'queue-if-active' } : {}),
          text: nativeChatTextWithFileReferences(text, files.filter((file) => !file.image)),
          attachments: images, clientMessageId,
          skills,
          onError: (message) => { refusal = message }
        })
        accepted = outcome === 'accepted' || outcome === 'queued' ||
          (outcome === 'unknown' && submitted && !cancelledBeforeSend &&
            generation === client.getGeneration() && (inJournal(clientMessageId) || await sendRecorded(clientMessageId)))
        if (cancelledBeforeSend) throw new Error('聊天连接已变更，消息未发送。')
        if (!accepted) throw new Error(draftError || refusal || '桌面未确认消息，请核对对话。')
        for (const id of attachmentIds) attachments.delete(id)
        if (sentDraft) await clearSentDraft(sentRecord)
      } finally {
        if (sentDraft) {
          sendingDrafts.delete(sentDraft.id)
          settleDraft(accepted)
          if (!accepted && submitted && !closed && draftRecord === sentRecord) {
            unresolvedDraft = { record: sentRecord, id: clientMessageId, files: attachmentIds, onSent, checked: generation }
            void reconcileDraft()
          }
        }
      }
    },
    async approve(itemId, expectedRevision, optionId) {
      const body = currentPrompt(itemId, expectedRevision, 'approval')
      if (!body.options.some((option) => option.id === optionId)) throw new Error('这个选项已不可用。')
      await mutate('agentSession.respondToApproval', 'agentSession.respondTo:approval', { itemId, expectedRevision, optionId },
        () => currentPrompt(itemId, expectedRevision, 'approval'))
      answered = `${itemId}:${expectedRevision}`
      schedule()
    },
    async answer(itemId, expectedRevision, answers) {
      const body = currentPrompt(itemId, expectedRevision, 'question')
      if (!isValidAgentSessionQuestionAnswers(agentSessionPromptQuestions(body), answers)) throw new Error('请回答所有必填问题。')
      const optionId = legacyAgentSessionSelectedOptionId(body, answers)
      await mutate('agentSession.respondToQuestion', 'agentSession.respondTo:question', { itemId, expectedRevision,
        ...(optionId && optionId.length <= AGENT_SESSION_RESPONSE_OPTION_ID_MAX_LENGTH ? { optionId } : { answers }) },
      () => currentPrompt(itemId, expectedRevision, 'question'))
      answered = `${itemId}:${expectedRevision}`
      schedule()
    },
    async cancelPrompt(itemId, expectedRevision, kind) {
      const turnId = runningStructuredAgentSessionTurnId(state)
      const check = () => {
        currentPrompt(itemId, expectedRevision, kind)
        if (!(groupSupport ? groupSupport() : hostSupport.promptCancel) || runningStructuredAgentSessionTurnId(state) !== turnId) {
          throw new Error('无法取消这条请求，请核对当前对话。')
        }
      }
      check()
      await mutate('agentSession.cancel', 'agentSession.cancel', { ...(turnId ? { turnId } : {}), prompt: { itemId, expectedRevision } }, check)
      answered = `${itemId}:${expectedRevision}`
      schedule()
    },
    async stop() {
      const turnId = runningStructuredAgentSessionTurnId(state)
      if (turnId) await mutate('agentSession.cancel', 'agentSession.cancel', { turnId })
    },
    async continueInterrupted(turnItemId) {
      const expectedFence = fence()
      if (offeredCut()?.turnItemId !== turnItemId) throw new Error('这轮对话已变更，无法继续。')
      const attempt = { id: turnItemId, epoch: state.epoch }
      const generation = client.getGeneration()
      continuedCut = attempt
      schedule()
      const request = client.sendRequest('agentSession.continueInterrupted', { sessionId, turnItemId }, {
        timeoutMs: 15000, failWhenDisconnected: true, beforeSend: () => {
          if (generation !== client.getGeneration() || expectedFence !== fence() ||
              continuedCut !== attempt || latestNativeChatOrcaStopCut(state.items, state.submissions)?.turnItemId !== turnItemId) {
            throw new Error('这轮对话已变更，无法继续。')
          }
        }
      }).then((reply) => ({ outcome: reply?.ok && reply.result ? reply.result.outcome : 'refused' }))
      if (!await nativeChatInterruptedContinueAccepted(request)) {
        if (continuedCut === attempt) continuedCut = null
        schedule()
        throw new Error('未能继续这轮对话。')
      }
    },
    async continueUsageLimit(turnItemId) {
      if (closed || client.getState() !== 'connected') throw new Error('聊天尚未连接。')
      const expectedRuntimeFence = fence()
      const clientMessageId = createStructuredAgentSessionOperationId(randomUUID)
      let refusal = ''
      const outcome = await sendMobileStructuredAgentSessionMessage({
        client, sessionId, expectedRuntimeFence,
        text: NATIVE_CHAT_USAGE_LIMIT_CONTINUE_MESSAGE,
        attachments: [], clientMessageId,
        ...(hostSupport.sendUsageLimitContinuation === true ? { usageLimitContinuationOfTurnItemId: turnItemId } : {}),
        onError: (message) => { refusal = message }
      })
      if (outcome !== 'accepted' && outcome !== 'queued') {
        throw new Error(refusal || '未能继续这轮对话。')
      }
    },
    async older() {
      const cursor = oldestStructuredAgentSessionCursor(state)
      if (closed || !state.hasOlder || !cursor) return
      const attempt = readAttempt
      const generation = client.getGeneration()
      const result = await callAgentSession(client, 'agentSession.history', { sessionId, direction: 'before', cursor, limit: 80 },
        undefined, { failWhenDisconnected: true })
      if (closed || attempt !== readAttempt || generation !== client.getGeneration()) return
      if (!result.ok) throw new Error('桌面无法返回这段历史。')
      state = reduceStructuredAgentSession(state, { type: 'older-page', requestedCursor: cursor, page: result.page })
      schedule()
    },
    dispose() {
      if (closed) return
      closed = true
      requestReader.invalidate()
      flushCache()
      closeQueueEdit()
      imageReadLifetime.abort()
      void dictation.cancel()
      attachments.clear()
      clearTimeout(timer)
      clearTimeout(readTimeout)
      offState()
      stopFileStatus?.()
      unsubscribe?.()
      void hold?.then(() => callAgentSession(client, 'agentSession.release', { sessionId, holderId }, 5000,
        { failWhenDisconnected: true })).catch(() => {})
    }
  }
}

function projectPrompt({ itemId, revision, body }) {
  const option = ({ id, label, description, preview }) => ({ id, label, detail: [description, preview].filter(Boolean).join('\n') })
  if (body.kind === 'approval') return { itemId, revision, kind: body.kind, title: body.title,
    text: [body.description, body.detail, body.blockedPath].filter(Boolean).join('\n'),
    choices: body.options.map(option), questions: [] }
  return { itemId, revision, kind: body.kind, title: '需要回答', text: '', choices: [],
    questions: agentSessionPromptQuestions(body).map((question) => ({ id: question.id, title: question.question,
      choices: question.options.map(option), multi: question.multiSelect, other: Boolean(question.freeTextQuestionId),
      placeholder: question.freeTextInput?.placeholder ?? '', initialValue: question.freeTextInput?.initialValue ?? '' })) }
}

function mailRow(fields, message) {
  const from = message.from
  const text = agentMessageTranscriptText(message.blocks, from, message.shortened)
  const heading = agentMessageHeading(from, message)
  const kind = { started: '已启动', 'started-agent': '已启动', 'reopened-worker': '已重新打开', 'followed-up-worker': '跟进',
    'handed-off': '已交接', task: '任务', coordinator: '消息', worker: '更新', generic: '消息' }[heading]
  const senders = from.senders.slice(0, 3).map((sender, index) => ({ id: String(index), title: sender.name || 'Agent',
    detail: sender.host ?? '', enabled: agentMessageSenderCanOpen(sender) }))
  return { ...fields, kind: 'agent-mail', role: '', title: `${kind} · ${senders[0]?.title ?? 'Agent'}${from.senders.length > 1 ? ` +${from.senders.length - 1}` : ''}`,
    text, images: message.blocks.filter((block) => block.type === 'image-ref').map(chatImage),
    mail: { preview: agentMessagePreviewLine(text).line, senders, at: message.timestamp ?? 0, queueId: '', canSend: false, canEdit: false } }
}

export function toRow(item, message = projectStructuredItemToNativeChat(item)) {
  const { itemId, revision, body } = item
  const fields = { id: itemId, revision, kind: body.kind, role: '', title: '', text: '' }
  if (body.kind === 'approval') return { ...fields, title: body.title, text: body.description ?? body.detail ?? '' }
  if (body.kind === 'question') return { ...fields, title: body.question }
  if (body.kind === 'status' && body.presentation === GOOGLE_SETUP_CARD_PRESENTATION && body.text) {
    return { ...fields, title: 'Google 设置', text: body.text, googleChoice: setupChoiceCard(body)?.card ?? '' }
  }
  if (!message) return null
  if (message.from) return mailRow(fields, message)
  if (message.automationRunNotStarted) {
    const { error } = message.automationRunNotStarted
    return { ...fields, kind: 'event', title: '自动化未启动', text: error ?? '' }
  }
  const { blocks, role } = message
  const text = message.drawnMarkdown ?? blocks.filter(isTextBlock).map((block) => block.text).join('\n')
  const images = blocks.filter((block) => block.type === 'image-ref').map(chatImage)
  const title = role === 'user' ? '你' : role === 'reasoning' ? '思考' : ''
  return text || images.length || title ? { ...fields, text, images, role, title,
    ...(orcaStopCauseOfRow(item) ? { notice: true } : {}) } : null
}
