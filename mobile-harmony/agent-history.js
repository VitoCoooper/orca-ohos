import { AI_VAULT_AGENTS, aiVaultAgentLabel, isAiVaultAgent } from 'orca-upstream/src/shared/ai-vault/contracts/ai-vault-types'
import { aiVaultScanNoticeIssues, blockingAiVaultScanIssue, skippedAiVaultTranscriptIssues } from 'orca-upstream/src/shared/ai-vault/scanning/ai-vault-scan-issue-state'
import { terminalTabPaneKey } from 'orca-upstream/src/shared/remote-runtime/session-graph/session-tab-pane-key'
import { worktreeCatalogRead } from 'orca-upstream/mobile/src/worktree/catalog/worktree-catalog-operations'
import { agentHistoryCapabilityRead, agentHistoryHostStatusRead, agentHistoryProjectSetupsRead,
  agentHistorySessionScan } from 'orca-upstream/mobile/src/agent-history/mobile-agent-history-operations'
import { buildMobileAgentHistorySections } from 'orca-upstream/mobile/src/agent-history/agent-history-sections'
import { deriveMobileAiVaultScopePaths, mobileAiVaultScanScopeArgs } from 'orca-upstream/mobile/src/agent-history/agent-history-scope-paths'
import { MOBILE_AI_VAULT_CAPABILITY } from 'orca-upstream/mobile/src/agent-history/agent-history-capability'
import { launchMobileHistoryHandoff, prepareMobileHistoryHandoff, supportsMobileHistoryHandoff } from 'orca-upstream/mobile/src/agent-history/mobile-history-session-handoff'
import { preflightDetectAgentsRead } from 'orca-upstream/mobile/src/session/agent-launch/mobile-agent-detection-operations'
import { newTabSettingsRead } from 'orca-upstream/mobile/src/session/agent-launch/mobile-new-tab-settings-operations'
import { buildMobileNewTabAgentOptions } from 'orca-upstream/mobile/src/session/agent-launch/mobile-new-tab-agent-options'
import { prepareMobileHistoryResumeTarget } from 'orca-upstream/mobile/src/agent-history/mobile-history-resume-target-preparation'
import { aiVaultResumeRefusalText, prepareMobileAiVaultSessionResume } from 'orca-upstream/mobile/src/agent-history/ai-vault-resume-preparation'
import { buildMobileAiVaultResumeLaunch, readMobileAiVaultResumeHost, readMobileRuntimeTerminalWindowsShell,
  resumeAiVaultSessionInTerminal } from 'orca-upstream/mobile/src/agent-history/ai-vault-resume-launch'
import { openMobileStructuredSession } from 'orca-upstream/mobile/src/session/native-chat/agent-session/open-mobile-structured-session'
import { mobileStructuredSessionOpenMessage } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-session-open-message'
import { mobileStructuredSessionStatusFeed } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-session-status-feed'
import { mobileChatShownName } from 'orca-upstream/mobile/src/session/fork/mobile-fork-marked-name'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'
import { randomUUID } from './platform/crypto.js'
import { workspaceOwner } from './workspace-owner.js'

const readOptions = { timeoutMs: 15000, budgetSpansConnect: true, failWhenDisconnected: true }
const rowText = (value) => typeof value === 'string' ? value : ''

async function read(operation, client, params) {
  const reply = await operation.request(client, params, readOptions)
  return operation.interpret(reply)
}

export async function supportsAgentHistory(client) {
  const status = await read(agentHistoryCapabilityRead, client)
  return status.capabilities?.includes(MOBILE_AI_VAULT_CAPABILITY) === true
}

export async function supportsHistoryHandoff(client) {
  const status = await read(agentHistoryCapabilityRead, client)
  return status.capabilities?.includes(MOBILE_AI_VAULT_CAPABILITY) === true && supportsMobileHistoryHandoff(status.capabilities)
}

function historyOwnership(client, owner, generation = client.getGeneration?.()) {
  const current = () => owner() && client.getState() === 'connected' && client.getGeneration?.() === generation
  function assertCurrent() { if (!current()) throw new Error('连接已变化，请重新打开 Agent 历史。') }
  const port = {
    getState: () => client.getState(),
    onStateChange: (listener) => client.onStateChange(listener),
    getGeneration: () => client.getGeneration?.(),
    sendRequest(method, params, options) {
      assertCurrent()
      return client.sendRequest(method, params, { ...options, budgetSpansConnect: true, failWhenDisconnected: true,
        beforeSend: () => { assertCurrent(); options?.beforeSend?.() } })
    }
  }
  return { current, assertCurrent, port }
}

function sessionRows(rows) {
  return rows.filter((row) => typeof row?.id === 'string' && row.id && isAiVaultAgent(row.agent)).map((row) => ({
    ...row, title: rowText(row.title), filePath: rowText(row.filePath), sessionId: rowText(row.sessionId),
    cwd: rowText(row.cwd) || null, cwdAliases: Array.isArray(row.cwdAliases) ? row.cwdAliases.filter((path) => typeof path === 'string') : undefined,
    codexHome: rowText(row.codexHome) || null,
    previewMessages: Array.isArray(row.previewMessages) ? row.previewMessages.filter((message) => typeof message?.text === 'string') : [],
    structuredSession: typeof row.structuredSession?.sessionId === 'string' && typeof row.structuredSession?.workspaceId === 'string'
      ? row.structuredSession : undefined
  }))
}

export function openAgentHistory(client, workspace, destination, mutationIds) {
  let worktrees = []
  let sessions = []
  let paths = []
  let activePath = null
  let scope = 'workspace'
  let scan = 0
  let busy = false
  let pendingHandoff
  const feed = mobileStructuredSessionStatusFeed(client)
  const sections = (query, excluded, sort) => {
    const names = feed.getNamingSnapshot()
    const listed = sessions.map((session) => {
      const note = names.get(session.structuredSession?.sessionId)
      if (!note) return session
      return { ...session, title: mobileChatShownName(names, note, session.agent) || session.title,
        forked: !!note.forkedFrom }
    })
    return buildMobileAgentHistorySections(listed, {
      query, agents: AI_VAULT_AGENTS.filter((agent) => !excluded.includes(agent)), sort,
      scope, scopeFilterPaths: paths, activeWorktreePath: activePath, now: Date.now()
    }, translate).map(({ key, label, data }) => ({ key, label, rows: data.map((card) => ({
      ...card, showWorkspace: scope !== 'workspace' && card.isCurrentWorktree
    })) }))
  }
  return {
    watch(publish) {
      let names = feed.getNamingSnapshot()
      let revision = feed.getAssociationRevision()
      return feed.subscribe(() => {
        const nextNames = feed.getNamingSnapshot()
        const nextRevision = feed.getAssociationRevision()
        if (names === nextNames && revision === nextRevision) return
        const changed = revision !== nextRevision
        names = nextNames
        revision = nextRevision
        publish(changed)
      })
    },
    async load(nextScope, force) {
      const reading = ++scan
      if (!await supportsAgentHistory(client)) return { supported: false, agents: [], notice: '', skipped: [] }
      const [catalog, setups] = await Promise.all([
        read(worktreeCatalogRead, client, { limit: 10000 }).catch(() => null),
        read(agentHistoryProjectSetupsRead, client, undefined).catch(() => null)
      ])
      const rows = catalog?.accepted && Array.isArray(catalog.value.worktrees)
        ? catalog.value.worktrees.filter((row) => typeof row?.worktreeId === 'string' && typeof row.path === 'string') : worktrees
      const matching = rows.filter((row) => row.worktreeId === workspace.id)
      const exact = workspace.owner ? matching.filter((row) => workspaceOwner(row) === workspace.owner) : matching
      // A relayed server can label its own checkout local inside its scoped catalog.
      const active = exact.length === 1 ? exact[0] : exact.length === 0 && workspace.executionHost &&
        matching.length === 1 && workspaceOwner(matching[0]) === 'local' ? matching[0] : null
      const filterPaths = deriveMobileAiVaultScopePaths(nextScope, active, rows, setups?.accepted ? setups.value.setups : [])
      const result = await read(agentHistorySessionScan, client, { limit: 500, includeAntigravityIdeSessions: true,
        force, ...mobileAiVaultScanScopeArgs(nextScope, filterPaths) })
      if (reading !== scan) return { supported: true, agents: [], notice: '', skipped: [] }
      worktrees = rows
      paths = filterPaths
      scope = nextScope
      activePath = active?.path ?? null
      sessions = sessionRows(result.sessions)
      const scanResult = { sessions, issues: result.issues.filter((issue) => typeof issue?.message === 'string') }
      const blocking = blockingAiVaultScanIssue(scanResult)
      const notices = blocking ? [blocking] : aiVaultScanNoticeIssues(scanResult)
      const skipped = notices.length ? [] : skippedAiVaultTranscriptIssues(scanResult).map(({ path, message }) => ({
        path: rowText(path), message
      }))
      const agents = [...new Set(sessions.map((row) => row.agent))].map((id) => ({ id, title: aiVaultAgentLabel(id), detail: '' }))
      return { supported: true, agents, notice: notices.map(({ message }) => message).join('\n'), skipped }
    },
    sections,
    async prepareHandoff(id, owner) {
      if (busy) throw new Error('正在处理另一个会话。')
      const session = sessions.find((item) => item.id === id)
      if (!session) throw new Error('此会话已经不在列表中，请刷新。')
      const generation = client.getGeneration?.()
      const { assertCurrent, port } = historyOwnership(client, owner, generation)
      pendingHandoff = undefined
      busy = true
      try {
        const status = await read(agentHistoryHostStatusRead, client)
        assertCurrent()
        const host = readMobileAiVaultResumeHost(status)
        if (!supportsMobileHistoryHandoff(host.capabilities)) throw new Error('请更新桌面 Orca 后再交接会话。')
        const target = await prepareMobileHistoryResumeTarget({ client: port, session, worktreeId: workspace.id,
          worktrees, hostPlatform: host.platform, assertCurrentOwner: assertCurrent,
          unknownPlatformMessage: () => '无法判断桌面的终端平台。' })
        if (target.status !== 'ready') throw new Error(target.message)
        const worktreeId = target.target.worktreeId
        const [handoff, available, settings] = await Promise.all([
          prepareMobileHistoryHandoff({ client: port, session, worktreeId }),
          read(preflightDetectAgentsRead, port, { worktreeId }),
          read(newTabSettingsRead, port).then((settingsRead) => settingsRead()).catch(() => undefined)
        ])
        assertCurrent()
        if (!handoff) throw new Error('这段会话没有可交接的上下文。')
        const options = buildMobileNewTabAgentOptions(settings, available)
        pendingHandoff = { generation, handoff, options, capabilities: host.capabilities }
        return { title: session.title, full: !!handoff.prompts.full,
          agents: options.map(({ agent, label }) => ({ id: agent, title: label, detail: '' })) }
      } finally { busy = false }
    },
    async handoff(agent, mode, owner) {
      const target = pendingHandoff
      if (busy || !target) throw new Error('请重新选择要交接的会话。')
      const option = target.options.find((choice) => choice.agent === agent)
      if (!option) throw new Error('此工作区不支持所选 Agent。')
      pendingHandoff = undefined
      const { assertCurrent, port } = historyOwnership(client, owner, target.generation)
      busy = true
      try {
        assertCurrent()
        const outcome = await launchMobileHistoryHandoff({ client: port, hostCapabilities: target.capabilities,
          handoff: target.handoff, mode: mode === 'full' && target.handoff.prompts.full ? 'full' : 'focused', option })
        assertCurrent()
        if (outcome.kind === 'not-started' || outcome.kind === 'unconfirmed') throw new Error(outcome.message)
        return { target: destination(outcome.opens.worktreeId, outcome.opens.paneKey ?? '', worktrees),
          warning: outcome.warning ?? '', unsentPrompt: outcome.kind === 'prompt-not-sent' ? outcome.prompt : '' }
      } finally { busy = false }
    },
    async resume(id, owner) {
      if (busy) throw new Error('正在恢复另一个会话。')
      const session = sessions.find((item) => item.id === id)
      if (!session) throw new Error('此会话已经不在列表中，请刷新。')
      const { current, assertCurrent, port: ownedClient } = historyOwnership(client, owner)
      busy = true
      try {
        assertCurrent()
        if (session.structuredSession) {
          const result = await openMobileStructuredSession({ client, current,
            source: { kind: 'history', structuredSession: session.structuredSession, agent: session.agent } })
          assertCurrent()
          if (result.kind === 'opened') return destination(result.target.worktreeId, result.target.sessionId, worktrees)
          if (result.kind !== 'failed' || result.failure.reason !== 'unsupported' || !result.failure.beforeEffects) {
            const failure = result.kind === 'failed' ? result.failure : undefined
            throw new Error(mobileStructuredSessionOpenMessage(failure?.reason ?? 'unknown', session.agent, undefined, failure?.workspaceKind))
          }
        }
        if (!session.sessionId) throw new Error('此会话缺少用于恢复的 ID。')
        const status = await read(agentHistoryHostStatusRead, client)
        assertCurrent()
        const host = readMobileAiVaultResumeHost(status)
        const prepared = await prepareMobileHistoryResumeTarget({ client: ownedClient, session, worktreeId: workspace.id,
          worktrees, hostPlatform: host.platform, assertCurrentOwner: assertCurrent,
          unknownPlatformMessage: () => '无法判断桌面的终端平台。' })
        if (prepared.status !== 'ready') throw new Error(prepared.message)
        const readySession = await prepareMobileAiVaultSessionResume(ownedClient, session)
        const launch = buildMobileAiVaultResumeLaunch({ session: readySession, workspacePlatform: prepared.platform,
          hostTerminalWindowsShell: readMobileRuntimeTerminalWindowsShell(status), settings: prepared.settings })
        const mutationKey = `${workspace.executionHost}:${prepared.target.worktreeId}:${session.id}`
        const clientMutationId = mutationIds.get(mutationKey) ?? `ai-vault-resume:${randomUUID()}`
        mutationIds.set(mutationKey, clientMutationId)
        const terminal = await resumeAiVaultSessionInTerminal(ownedClient, prepared.target.worktreeId,
          { ...launch, hostCapabilities: host.capabilities, clientMutationId }, assertCurrent)
        mutationIds.delete(mutationKey)
        assertCurrent()
        return destination(prepared.target.worktreeId, terminalTabPaneKey(terminal) ?? terminal.id, worktrees)
      } catch (error) {
        throw new Error(aiVaultResumeRefusalText(error.message, session.agent) ?? error.message)
      } finally { busy = false }
    }
  }
}
