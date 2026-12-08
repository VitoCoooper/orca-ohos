import { randomUUID } from './platform/crypto.js'
import storage from './platform/storage.js'
import { createDictation } from './dictation.js'
import { chatFileLinks } from './chat-file-links.js'
import { pickAndUploadChatAttachment, toRow } from './chat.js'
import { projectTerminalChatRows } from './chat-tools.js'
import { chatImage } from './markdown.js'
import { buildNativeChatSubscriptionId } from 'orca-upstream/src/shared/native-chat/transcript/streaming/native-chat-stream-unsubscribe'
import { createNativeChatMerger, replaceList, mergeNativeChatMessages, boundNativeChatWindow } from 'orca-upstream/src/shared/native-chat/transcript/streaming/native-chat-merge'
import { applyMobileNativeChatStreamFrame } from 'orca-upstream/mobile/src/session/native-chat/transcript/ingestion/mobile-native-chat-stream-frame'
import { nativeChatSessionPageRead } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-native-chat-page-read-operations'
import { mergeNativeChatLiveSession, resolveNativeChatHookState, nativeChatHookHasWorkingSubagents } from 'orca-upstream/src/shared/native-chat/transcript/streaming/native-chat-live-status'
import { deriveNativeChatStreamingText, nativeChatStreamingMessage } from 'orca-upstream/src/shared/native-chat/transcript/streaming/native-chat-streaming'
import { buildNativeChatPasteBytes } from 'orca-upstream/src/shared/native-chat/input/composer/native-chat-paste-bytes'
import { nativeChatAskRequiresTerminal, nativeChatStopSendsSecondEscape, resolveNativeChatTranscriptAgent, shouldStepNativeChatAskAnswer } from 'orca-upstream/src/shared/native-chat/native-chat-agent-support'
import { NATIVE_CHAT_QUESTION_STEP_MS } from 'orca-upstream/src/shared/native-chat/input/questions/native-chat-answer-stepping'
import { buildAskAnswerKeys, buildCodexAskAnswerKeys, formatAskAnswer, hasAskAnswer } from 'orca-upstream/src/shared/native-chat/input/questions/native-chat-ask-answer'
import { resolveNativeChatInteractivePromptCard } from 'orca-upstream/src/shared/native-chat/input/native-chat-interactive-prompt'
import { isSlashCommandDraft } from 'orca-upstream/src/shared/native-chat/input/commands/native-chat-slash-commands'
import { getAgentAnsweredNativeChatCommands, nativeChatCommandOpensTerminal } from 'orca-upstream/src/shared/native-chat/input/commands/native-chat-agent-profiles'
import { classifyMobileNativeChatSend } from 'orca-upstream/mobile/src/session/native-chat/composer/delivery/mobile-native-chat-send-classification'
import { pendingSendsAsMessages, prunePendingSends, NATIVE_CHAT_PENDING_SEND_LIMIT } from 'orca-upstream/src/shared/native-chat/transcript/pending-sends/native-chat-pending-sends'
import { mobileNativeChatTerminalCapabilities } from 'orca-upstream/mobile/src/session/native-chat/conversation/mobile-native-chat-terminal-stream'
import { clearMobileNativeChatInput, openMobileNativeChatSendBudget, readMobileNativeChatInputClear,
  sendMobileNativeChatMessageWithOutcome, typeMobileNativeChatCommandWithOutcome } from 'orca-upstream/mobile/src/session/native-chat/composer/delivery/mobile-native-chat-send'
import { readHostChatImage } from 'orca-upstream/mobile/src/session/native-chat/visual/mobile-native-chat-image-preview'
import { acquireMobileNativeChatTerminalWrite, releaseMobileNativeChatTerminalWrite } from 'orca-upstream/mobile/src/session/native-chat/composer/delivery/mobile-native-chat-terminal-write-lock'
import { saveMobileClipboardImageAsTempFile } from 'orca-upstream/mobile/src/files/attachments/mobile-clipboard-image'
import { MOBILE_NATIVE_CHAT_IMAGE_SETTLE_MS, pasteMobileNativeChatImagePaths } from 'orca-upstream/mobile/src/session/native-chat/composer/delivery/mobile-native-chat-image-send'
import { clearMobileNativeChatInputStale, healMobileNativeChatStaleInput, markMobileNativeChatInputStale } from 'orca-upstream/mobile/src/session/native-chat/composer/delivery/mobile-native-chat-stale-input'
import { normalizeAbsolutePath } from 'orca-upstream/src/shared/file-links/file-link-path-normalization'
import { createNativeChatPtySessionOptions } from 'orca-upstream/src/shared/native-chat/input/session-options/native-chat-pty-session-options'
import { getAgentSessionOptionCatalog } from 'orca-upstream/src/shared/agent-session/options/agent-session-option-catalog'
import { takeNativeChatStatusReport } from 'orca-upstream/src/shared/native-chat/input/session-options/native-chat-status-session-options'
import { catalogModelsFromModelDiscovery, mergeDiscoveredCatalogModels } from 'orca-upstream/src/shared/native-chat/input/session-options/native-chat-discovered-catalog-models'
import { sessionOptionDispatchUnconfirmed } from 'orca-upstream/src/shared/native-chat/input/native-chat-session-options'

const INITIAL = 40
const PAGE = 60
const MAX = 2000

export function openTerminalTranscript(port, workspace, tab, hostToken, device, cache, draftKey, publish, report, revoked, attachmentHost) {
  const { agent, sessionId, transcriptPath } = tab.terminalChat
  const { terminal, incarnationId } = tab
  const scope = { agent, sessionId, ...(transcriptPath ? { transcriptPath } : {}) }
  const mobileClient = { id: hostToken, type: 'mobile' }
  const merger = createNativeChatMerger()
  const lifetime = new AbortController()
  const dictation = createDictation(port, device, workspace.id, report)
  const fileLinks = chatFileLinks(port, workspace, () => tab.startupCwd, () => !closed && !revoked())
  let closed = false
  let hydrated = false
  let settled = false
  let seen = false
  let pendingTranscript = false
  let generation
  let attempt = 0
  let tabGeneration = tab.terminalChatGeneration
  let status = tab.agentStatus
  let confirmed = tab.terminalChat.agentConfirmed
  let readError = ''
  let lease = false
  let leaseError = ''
  let cachedAt
  let lifecycle
  let hasMore = false
  let beforeOffset = null
  let windowVersion = 0
  let readLimit = INITIAL
  let stopStream
  let stopLease
  let page
  let pending = []
  const attachments = new Map()
  let attaching = false
  let revision = 0
  const rowRevisions = new WeakMap()
  const rowRevision = (message) => {
    const known = rowRevisions.get(message)
    if (known !== undefined) return known
    const next = ++revision
    rowRevisions.set(message, next)
    return next
  }
  let saveTimer
  let saving
  let promptRevision = 0
  let promptKey = ''
  let dismissed = ''
  let draftRevision = 0
  let draft = tab.launchDraft ?? ''
  let draftWrites = Promise.resolve()
  let working = false
  let approval = null
  let question = null
  let waiting = false
  const catalog = getAgentSessionOptionCatalog(agent)
  const optionScope = JSON.stringify([draftKey ?? randomUUID(), agent, sessionId, transcriptPath])
  const modelReports = new Map()
  let models = catalog?.models
  let modelsAt
  let optionSurface
  let canSwitchOmp
  let returnToTerminal = false

  const connected = () => !closed && !revoked() && port.getState() === 'connected' && generation === port.getGeneration()
  const inputReady = () => connected() && tabGeneration === generation && confirmed && status?.restoredUnconfirmed !== true &&
    lease && (!sessionId || settled || pendingTranscript) && !readError && !leaseError
  const flush = () => {
    clearTimeout(saveTimer)
    if (saving && !revoked()) void cache?.write(saving)
    saving = undefined
  }
  const store = () => {
    if (!cache || !settled || revoked()) return
    const messages = boundNativeChatWindow(merger.list, 500)
    const cut = messages.length < merger.list.length
    saving = { messages, hasMore: cut || hasMore, beforeOffset: cut ? null : beforeOffset, savedAt: Date.now() }
    clearTimeout(saveTimer)
    saveTimer = setTimeout(flush, 300)
  }

  function draw() {
    if (closed || revoked()) return
    const hook = connected() && tabGeneration === generation ? status : null
    const messages = merger.list
    const live = mergeNativeChatLiveSession({ messages, agent, sessionId, hookState: resolveNativeChatHookState(hook),
      stateStartedAt: hook?.stateStartedAt, transcriptLifecycle: lifecycle, hookHasWorkingSubagents: nativeChatHookHasWorkingSubagents(hook) })
    working = live.hookWorking
    const card = hook && resolveNativeChatInteractivePromptCard({ interactivePrompt: hook.interactivePrompt,
      toolName: hook.toolName, agent, messages, transcriptSettled: settled })
    waiting = !!card || live.hookAwaitingInput || !!hook?.interactivePrompt
    approval = card?.kind === 'approval' ? card.approval : null
    question = card?.kind === 'question' && !nativeChatAskRequiresTerminal(agent) ? card.prompt : null
    const key = approval || question ? JSON.stringify([hook.stateStartedAt, hook.interactivePrompt, approval, question]) : ''
    if (key !== promptKey) { promptKey = key; promptRevision += 1; dismissed = '' }
    const prompt = !inputReady() || dismissed === key ? null : approval ? { itemId: 'terminal-approval', revision: promptRevision,
      kind: 'approval', title: approval.title, text: [approval.description, approval.subject?.kind === 'plan' && approval.subject.text,
        approval.detail].filter(Boolean).join('\n'),
      choices: approval.options.map((choice, index) => ({ id: String(index), label: choice.label, detail: '' })), questions: [] } : question ? {
      itemId: 'terminal-question', revision: promptRevision, kind: 'question', title: '需要回答', text: '', choices: [],
      questions: question.questions.map((entry, index) => ({ id: String(index), title: entry.question, multi: entry.multiSelect,
        other: true, placeholder: '其他回答', initialValue: '', choices: entry.options.map((option, position) => ({
          id: String(position), label: option.label, detail: option.description ?? '' })) }))
    } : null
    pending = prunePendingSends(pending, messages)
    const preview = deriveNativeChatStreamingText({ messages, previewText: hook?.lastAssistantMessage,
      previewIsToolOutput: hook?.lastAssistantMessageIsToolOutput, working })
    const projected = [...messages, ...pendingSendsAsMessages(pending, messages, working ? hook?.turnStartedAt ?? null : undefined),
      ...(preview ? [nativeChatStreamingMessage(preview)] : [])]
    publish({ items: projectTerminalChatRows(projected, toRow, rowRevision), canSend: inputReady() && !waiting,
      canStop: inputReady() && working, canConfigure: !!catalog, working, hasOlder: connected() && settled && hasMore && messages.length < MAX,
      canFork: false, prompt, readError: readError || leaseError, cachedAt,
      emptyLabel: !connected() ? '等待电脑连接…' : !lease ? '正在等待终端…' : !sessionId ? '开始对话' : !settled ? '正在同步对话…' : '开始对话',
      inputHint: waiting && !prompt ? '请切换到终端继续操作' : '' })
  }

  function reset() {
    attempt += 1
    settled = seen = lease = pendingTranscript = false
    lifecycle = undefined
    page = undefined
    stopStream?.()
    stopLease?.()
    stopStream = stopLease = undefined
  }

  function start() {
    reset()
    readError = leaseError = ''
    generation = port.getGeneration()
    if (!hydrated || !connected()) { draw(); return }
    const started = attempt
    const current = () => started === attempt && connected()
    try {
      stopLease = port.subscribe('terminal.subscribe', { terminal, client: mobileClient,
        capabilities: mobileNativeChatTerminalCapabilities(true) }, (frame) => {
        if (!current()) return
        if (frame?.type === 'subscribed') lease = true
        else if (frame?.type === 'error' || frame?.type === 'end') {
          lease = false
          leaseError = frame.message || frame.error?.message || '终端输入已断开。'
        } else return
        draw()
      })
    } catch (error) { leaseError = error.message || '无法连接终端。' }
    if (sessionId) {
      const last = merger.list.at(-1)
      const resumeAfter = last?.transcriptOrder === undefined ? null :
        { id: last.id, transcriptOrder: last.transcriptOrder, timestamp: last.timestamp ?? null }
      try {
        stopStream = port.subscribe('nativeChat.subscribe', { ...scope, limit: INITIAL,
          subscriptionId: buildNativeChatSubscriptionId(agent, sessionId, randomUUID()),
          capabilities: { transcriptPending: 1, transcriptSourceOrder: 1 }, ...(resumeAfter ? { resumeAfter } : {}) }, (frame) => {
          if (!current() || !frame || readError) return
          if (frame.type === 'snapshot' && frame.pending && !frame.error) { settled = false; pendingTranscript = true; draw(); return }
          if (!seen && frame.type === 'appended') return
          const result = applyMobileNativeChatStreamFrame({ merger, frame, limit: MAX, replaceSnapshot: !seen })
          if (result.kind === 'ignored') return
          if (result.kind === 'error') { settled = false; readError = result.error; draw(); return }
          settled = seen = true
          pendingTranscript = false
          cachedAt = undefined
          readError = ''
          if (result.windowReplaced) {
            windowVersion += 1
            readLimit = INITIAL
            beforeOffset = result.beforeOffset ?? null
            hasMore = result.hasMore ?? result.messages.length >= INITIAL
          } else {
            if (result.hasMore != null) hasMore = result.hasMore
            if (result.beforeOffset != null) beforeOffset = result.beforeOffset
          }
          if (result.cursorInvalidated) { windowVersion += 1; beforeOffset = null; hasMore = true }
          if (frame.type !== 'appended' || frame.lifecycle !== undefined) lifecycle = frame.lifecycle
          store()
          draw()
        })
      } catch (error) { readError = error.message || '无法读取终端对话。' }
    }
    draw()
  }

  function writeDraft(text) {
    draft = text
    draftRevision += 1
    if (!draftKey) return Promise.resolve()
    return draftWrites = draftWrites.catch(() => {}).then(() => storage.setItem(draftKey, text))
  }

  function guardedPort(check, requireAgent = false) {
    const client = Object.create(port)
    client.sendRequest = (method, params, options) => {
      check()
      return port.sendRequest(method, { ...params, ...((method === 'terminal.send' || method === 'terminal.read') && incarnationId
        ? { expectedIncarnationId: incarnationId } : {}), ...(requireAgent && method === 'terminal.send' ? { requireAgentStatus: 'sendable' } : {}) },
      { ...options, failWhenDisconnected: true, beforeSend: () => { check(); options?.beforeSend?.() } })
    }
    return client
  }

  async function write(action, promptGuard = () => !waiting, requireAgent = false) {
    if (attaching || !inputReady() || !promptGuard() || !acquireMobileNativeChatTerminalWrite(terminal)) throw new Error('终端尚未准备好。')
    const at = attempt
    const check = () => {
      if (at !== attempt || !inputReady() || !promptGuard()) throw new Error('终端或当前请求已变更。')
    }
    const client = guardedPort(check, requireAgent)
    try { return await action({ client, terminal, mobileClient, deadline: openMobileNativeChatSendBudget() }) }
    finally { releaseMobileNativeChatTerminalWrite(terminal) }
  }
  const accepted = (outcome) => {
    if (outcome === 'unknown') throw new Error('桌面未确认输入，请先在终端核对，不要直接重发。')
    if (outcome !== 'accepted') throw new Error('未能发送终端输入。')
  }

  function terminalOptions() {
    const omp = status?.modelSwitchCommand === 'orca-model'
    if (!optionSurface || canSwitchOmp !== omp) {
      canSwitchOmp = omp
      modelReports.clear()
      optionSurface = createNativeChatPtySessionOptions({ agent, scopeKey: optionScope, mode: 'live', modelLabel: '模型', canSwitchOmpModel: omp,
        dispatchCommand: async (command, options) => {
          const at = attempt
          const outcome = await write(async (args) => {
            if (!(await healMobileNativeChatStaleInput({ ...args, deviceToken: hostToken }))) return 'rejected'
            const clearInput = await readMobileNativeChatInputClear(args)
            if (!(await clearMobileNativeChatInput({ ...args, clearInput }))) return 'rejected'
            return agent === 'codex' || options?.delivery === 'type'
              ? typeMobileNativeChatCommandWithOutcome({ ...args, command })
              : sendMobileNativeChatMessageWithOutcome({ ...args, text: buildNativeChatPasteBytes(command), requireWriteSettlement: true })
          }, () => !waiting, true)
          accepted(outcome)
          if (!inputReady() || at !== attempt) throw new Error('终端已变更，请核对设置。')
        }, onAgentPicker: () => { returnToTerminal = true }
      })
      if (models && models !== catalog?.models) optionSurface?.replaceModels(models)
    }
    if (optionSurface && tabGeneration === generation && confirmed && status?.restoredUnconfirmed !== true) {
      const report = takeNativeChatStatusReport(modelReports, optionScope, agent, catalog, models, status)
      if (report) optionSurface.reportSessionOptions(report.values, report.forNewModel)
    }
    return optionSurface
  }

  function optionRows() {
    return (terminalOptions()?.getSnapshot() ?? []).map((row) => ({
      id: row.id, title: { effort: '推理强度', permissionMode: '权限', fastMode: '快速模式', serviceTier: '速度', thinking: '思考' }[row.id] ?? row.label,
      detail: sessionOptionDispatchUnconfirmed(row) ? '已发送，等待 Agent 确认' : row.disabledReason ? '当前会话不支持修改' : row.description ?? '',
      value: row.action?.type === 'toggle-command' ? '' : String(row.kind.currentValue ?? ''), enabled: row.settable,
      action: row.action?.type === 'agent-picker' ? '在终端选择' : row.action ? '切换' : '',
      choices: row.action ? [] : row.kind.type === 'select' ? row.kind.choices.filter((choice) => !choice.hidden)
        .map(({ value, label, description }) => ({ id: value, title: label, detail: description ?? '' })) :
        [{ id: 'true', title: '开启', detail: '' }, { id: 'false', title: '关闭', detail: '' }]
    }))
  }

  const offState = port.onStateChange((state) => {
    if (state !== 'connected' || generation !== port.getGeneration() || !stopLease) start()
  })
  void Promise.resolve(cache?.read()).catch(() => undefined).then((data) => {
    if (closed || revoked()) return
    if (Array.isArray(data?.messages) && Number.isFinite(data.savedAt)) {
      replaceList(merger, boundNativeChatWindow(data.messages, MAX))
      cachedAt = data.savedAt
      hasMore = data.hasMore === true
      beforeOffset = data.beforeOffset ?? null
    }
    hydrated = true
    start()
  })

  return {
    dictation,
    async options() {
      if (catalog?.listModels && catalog.discoveredModelsAreAuthoritative && inputReady() && modelsAt !== generation) {
        const at = attempt
        const check = () => {
          if (at !== attempt || !inputReady()) throw new Error('终端已变更。')
        }
        modelsAt = generation
        try {
          const reply = await guardedPort(check).sendRequest('git.discoverCommitMessageModels', { worktree: `id:${workspace.id}`, agentId: agent }, { timeoutMs: 12000 })
          check()
          const result = reply.result
          if (reply.ok && result?.success === true && result.catalogOrigin === 'probe' && Array.isArray(result.models)) {
            const valid = result.models.filter((model) => typeof model?.id === 'string' && model.id && typeof model.label === 'string')
              .map(({ id, label }) => ({ id, label }))
            const found = catalogModelsFromModelDiscovery(agent, { ...result, models: valid })
            if (found) { models = mergeDiscoveredCatalogModels(agent, catalog, found); optionSurface?.replaceModels(models) }
          }
        } catch {}
      }
      return optionRows()
    },
    async setOption(id, choice) {
      const surface = terminalOptions()
      const row = surface?.getSnapshot().find((entry) => entry.id === id)
      if (!row?.settable || !inputReady() || waiting) throw new Error('对话选项已变更，请重新读取。')
      returnToTerminal = false
      if (row.action && !choice) await surface.invokeAction(id)
      else if (!row.action && row.kind.type === 'boolean' && ['true', 'false'].includes(choice)) await surface.setOption(id, choice === 'true')
      else if (!row.action && row.kind.type === 'select' && row.kind.choices.some((entry) => entry.value === choice && !entry.hidden)) await surface.setOption(id, choice)
      else throw new Error('桌面未提供此选项。')
      return { options: optionRows(), showTerminal: returnToTerminal }
    },
    async commands() {
      return getAgentAnsweredNativeChatCommands(agent).map(({ name, description }) => ({ id: name, title: `/${name}`, detail: description ?? '' }))
    },
    async attach(source, onSelected) {
      if (!['library', 'clipboard'].includes(source) || attaching || !inputReady() || waiting || attachments.size >= 8) {
        throw new Error('暂时无法添加图片，或已达到 8 张上限。')
      }
      const at = attempt
      const check = () => {
        if (at !== attempt || !inputReady() || waiting) throw new Error('终端已变更，请重新选择图片。')
      }
      const client = guardedPort(check)
      attaching = true
      try {
        const file = await pickAndUploadChatAttachment(device, source, true, check, async ({ name, base64 }) => {
          const connectionId = await attachmentHost(client)
          const path = await saveMobileClipboardImageAsTempFile(client, base64, { connectionId })
          if (/[\x00-\x1f\x7f]/.test(path) || !normalizeAbsolutePath(path)) throw new Error('桌面未返回有效的图片路径。')
          return { path, name }
        }, onSelected)
        if (!file) return null
        const { path, ...preview } = file
        attachments.set(file.id, path)
        return preview
      } finally { attaching = false }
    },
    removeAttachment(id) { attachments.delete(id) },
    updateTab(next) {
      const same = next?.id === tab.id && next.terminal === terminal && next.incarnationId === incarnationId &&
        next.terminalChat?.sessionId === sessionId && next.terminalChat?.agent === agent && next.terminalChat?.transcriptPath === transcriptPath
      tabGeneration = same ? next.terminalChatGeneration : undefined
      status = same ? next.agentStatus : undefined
      confirmed = same && next.terminalChat.agentConfirmed
      draw()
    },
    async readDraft() {
      const at = draftRevision
      if (draftKey) {
        await draftWrites
        const saved = await storage.getItem(draftKey)
        if (!closed && at === draftRevision && saved !== null) draft = saved
      }
      return draft
    },
    saveDraft: writeDraft,
    retryRead: start,
    checkFileLink: fileLinks.checked,
    resolveFileLink: fileLinks.resolve,
    async readImage(path) {
      if (!connected()) return ''
      const at = generation
      const uri = await readHostChatImage({ client: port, worktreeId: workspace.id }, path, lifetime.signal)
      return connected() && at === generation && uri ? chatImage({ url: uri }).uri : ''
    },
    async actOnImage(uri, operation, current) { return device.actOnImage(uri, operation, () => !closed && !revoked() && current()) },
    async older() {
      if (!connected() || !settled || !hasMore || page) return
      const at = attempt
      const window = windowVersion
      const cursor = beforeOffset
      const limit = Math.min(MAX, Math.max(readLimit, merger.list.length) + PAGE)
      const count = limit - merger.list.length
      if (count <= 0) return
      const token = page = {}
      const current = () => at === attempt && window === windowVersion && cursor === beforeOffset && connected() && settled
      try {
        const reply = await nativeChatSessionPageRead.request(port, { ...scope, limit: cursor === null ? limit : Math.min(count, PAGE),
          capabilities: { transcriptSourceOrder: 1 }, ...(cursor === null ? {} : { beforeOffset: cursor }) },
        { timeoutMs: 12000, failWhenDisconnected: true })
        if (!current()) return
        const decoded = nativeChatSessionPageRead.interpret(reply)
        const data = decoded.accepted ? decoded.value : null
        if (!Array.isArray(data?.messages) || data.error) throw new Error(data?.error || reply.error?.message || '无法读取更早的消息。')
        const live = merger.list
        if (cursor === null) {
          const tail = live.findIndex(({ id }) => id === data.messages.at(-1)?.id)
          if (tail < 0 && live.length) throw new Error('消息已更新，请重试加载。')
          replaceList(merger, boundNativeChatWindow(mergeNativeChatMessages(data.messages, live.slice(tail + 1)), MAX))
        } else {
          replaceList(merger, boundNativeChatWindow(mergeNativeChatMessages(data.messages, live), MAX))
        }
        beforeOffset = data.beforeOffset ?? null
        readLimit = limit
        hasMore = data.hasMore ?? data.messages.length >= (cursor === null ? limit : Math.min(count, PAGE))
        store()
        draw()
      } finally { if (page === token) page = undefined }
    },
    async send(text, attachmentIds = []) {
      const body = text.trimEnd()
      if (!body && !attachmentIds.length) return false
      const imagePaths = [...new Set(attachmentIds)].map((id) => attachments.get(id))
      if (imagePaths.some((path) => !path)) throw new Error('图片已变更，请重新添加。')
      const at = draftRevision
      const last = merger.list.at(-1)
      const sentAt = Date.now()
      const command = classifyMobileNativeChatSend(agent, body) !== 'chat'
      if (command && imagePaths.length) throw new Error('请先移除图片，再发送命令。')
      const launch = tab.launchDraft && Number.isFinite(tab.launchDraftCreatedAt)
        ? { text: tab.launchDraft, createdAt: tab.launchDraftCreatedAt } : undefined
      const outcome = await write(async (args) => {
        if (imagePaths.length) {
          const pasted = await pasteMobileNativeChatImagePaths({ ...args, agent, imagePaths, deviceToken: hostToken,
            seededText: launch?.text, followedByText: !!body, onWriteStarted: () => markMobileNativeChatInputStale(terminal) })
          if (!pasted) return 'rejected'
          await new Promise((resolve) => setTimeout(resolve, MOBILE_NATIVE_CHAT_IMAGE_SETTLE_MS))
          args.deadline += MOBILE_NATIVE_CHAT_IMAGE_SETTLE_MS
        } else {
          if (!(await healMobileNativeChatStaleInput({ ...args, deviceToken: hostToken }))) return 'rejected'
          const clearInput = await readMobileNativeChatInputClear({ ...args, seededText: launch?.text })
          if (!(await clearMobileNativeChatInput({ ...args, clearInput }))) return 'rejected'
        }
        const result = agent === 'codex' && command && isSlashCommandDraft(body)
          ? typeMobileNativeChatCommandWithOutcome({ ...args, command: body, resolvedLaunchDraft: launch })
          : sendMobileNativeChatMessageWithOutcome({ ...args, text: buildNativeChatPasteBytes(body), requireWriteSettlement: true, resolvedLaunchDraft: launch })
        return result
      }, () => !waiting, true)
      if (outcome === 'accepted' && imagePaths.length) clearMobileNativeChatInputStale(terminal)
      accepted(outcome)
      for (const id of attachmentIds) attachments.delete(id)
      if (at === draftRevision && draft === text) void writeDraft('').catch(() => {})
      returnToTerminal = false
      if (command && inputReady()) terminalOptions()?.recordOutgoingCommand(body)
      if (!command) pending = [...pending, { id: randomUUID(), text: body, imagePaths, sentAt, afterMessageId: last?.id ?? null,
        afterMessageTimestamp: last?.timestamp, ...(working ? { queuedDuringWorkingEpoch: status?.turnStartedAt ?? null } : {}),
        ...(settled && sessionId && !last ? { afterEmptyTranscriptSessionId: sessionId } : {}) }].slice(-NATIVE_CHAT_PENDING_SEND_LIMIT)
      draw()
      return command && (returnToTerminal || nativeChatCommandOpensTerminal(agent, body))
    },
    async approve(itemId, expected, optionId) {
      if (itemId !== 'terminal-approval' || expected !== promptRevision || dismissed === promptKey) throw new Error('请求已变更。')
      const option = approval?.options[Number(optionId)]
      if (!option) throw new Error('桌面未提供此选项。')
      const dialog = approval.startupDialog
      accepted(await write((args) => sendMobileNativeChatMessageWithOutcome({ ...args, text: option.send, enter: false,
        requireWriteSettlement: true, requireStartupDialog: dialog }), () => expected === promptRevision && dismissed !== promptKey))
      if (!dialog && expected === promptRevision) dismissed = promptKey
      draw()
    },
    async answer(itemId, expected, answers) {
      const prompt = question
      const current = () => expected === promptRevision && dismissed !== promptKey && !!question
      if (itemId !== 'terminal-question' || !prompt || !current()) throw new Error('问题已变更。')
      const selections = prompt.questions.map((entry, index) => {
        const answer = answers.find((value) => value.questionId === String(index))
        const indices = [...new Set((answer?.optionIds ?? []).map(Number))]
        const other = answer?.other?.trim()
        if (indices.some((choice) => !Number.isSafeInteger(choice) || choice < 0 || choice >= entry.options.length) ||
          (!entry.multiSelect && indices.length + Number(!!other) > 1) || (entry.required && !indices.length && !other)) {
          throw new Error('请核对回答选项。')
        }
        return { indices, other }
      })
      if (!hasAskAnswer(prompt, selections)) throw new Error('请先回答问题。')
      const pasteAnswer = prompt.replyAsMessage || !shouldStepNativeChatAskAnswer(agent)
      const groups = pasteAnswer ? [{ text: formatAskAnswer(prompt, selections) }] : resolveNativeChatTranscriptAgent(agent) === 'codex'
        ? buildCodexAskAnswerKeys(prompt, selections) : buildAskAnswerKeys(prompt, selections)
      await write(async (args) => {
        for (const [index, group] of groups.entries()) {
          const outcome = await sendMobileNativeChatMessageWithOutcome({ ...args, enter: !!pasteAnswer, requireWriteSettlement: true,
            text: 'raw' in group ? group.raw : buildNativeChatPasteBytes(group.text), deadline: args.deadline + index * NATIVE_CHAT_QUESTION_STEP_MS })
          if (index > 0 && outcome !== 'accepted') throw new Error('答案可能只发了一部分，请先在终端核对。')
          accepted(outcome)
          if (index + 1 < groups.length) await new Promise((resolve) => setTimeout(resolve, NATIVE_CHAT_QUESTION_STEP_MS))
        }
      }, current)
      if (expected === promptRevision) dismissed = promptKey
      draw()
    },
    async stop() {
      const started = status?.stateStartedAt
      await write(async (args) => {
        const escape = () => sendMobileNativeChatMessageWithOutcome({ ...args, text: '\x1b', enter: false, requireWriteSettlement: true })
        const first = await escape()
        if (first === 'accepted' && nativeChatStopSendsSecondEscape(agent)) {
          await new Promise((resolve) => setTimeout(resolve, NATIVE_CHAT_QUESTION_STEP_MS))
          if (working && status?.stateStartedAt === started) await escape()
        }
        accepted(first)
      }, () => working && status?.stateStartedAt === started)
    },
    dispose() {
      if (closed) return
      closed = true
      lifetime.abort()
      offState()
      reset()
      flush()
      void dictation.cancel()
    }
  }
}
