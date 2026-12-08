import { SESSION_TABS_CONTINUE_TERMINAL_IN_CHAT_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/remote-runtime/protocol/session-tabs-runtime-capabilities'
import { STRUCTURED_AGENT_SESSION_CLI_SOURCE_RUNTIME_CAPABILITY, STRUCTURED_AGENT_SESSION_RESUME_HISTORY_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/capabilities/structured-agent-session-surface-capabilities'
import { AGENT_SESSION_CREATE_TAB_PLACEMENT_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/lifecycle/operations/agent-session-create-capabilities'
import { adoptsCliConversations, CLI_CONVERSATION_ADOPTING_AGENTS } from 'orca-upstream/src/shared/agent-session/view/structured-agent-cli-conversation-adoption'
import { cliChatResumeCloseFromProbe } from 'orca-upstream/src/shared/agent-session/view/cli-chat-resume-close-verdict'
import { probePtyRunningWorkWithInspection } from 'orca-upstream/src/shared/terminal/pty/lifecycle/pty-running-work-probe'
import { terminalExitWait, terminalProcessInspect } from 'orca-upstream/mobile/src/terminal/host-operations/mobile-terminal-operations'
import { sessionTabClose } from 'orca-upstream/mobile/src/session/tabs/mobile-session-tab-write-operations'
import { preflightMobileStructuredAgentResume, resumeMobileStructuredAgentSession } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-agent-session-launch'
import { isNativeChatAgentAvailable } from 'orca-upstream/src/shared/native-chat/native-chat-availability'

export function canContinueTerminalChat(tab, capabilities) {
  return tab?.type === 'terminal' && !!tab.terminal && adoptsCliConversations(tab.cliAgent) && !!tab.providerSessionId && !!tab.cliPaneKey &&
    !isNativeChatAgentAvailable(tab.cliAgent, true) &&
    capabilities?.includes(SESSION_TABS_CONTINUE_TERMINAL_IN_CHAT_RUNTIME_CAPABILITY) === true &&
    capabilities.includes(STRUCTURED_AGENT_SESSION_RESUME_HISTORY_RUNTIME_CAPABILITY)
}

export async function continueTerminalChat(port, worktreeId, source, capabilities, readTabs, showing) {
  if (!canContinueTerminalChat(source, capabilities)) throw new Error('此终端无法在聊天中继续。')
  const generation = port.getGeneration()
  const guard = () => {
    if (!showing() || generation !== port.getGeneration() || port.getState() !== 'connected') throw new Error('页面或连接已变更。')
  }
  const client = Object.create(port)
  client.sendRequest = (method, params, options) => {
    guard()
    return port.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend: () => { guard(); options?.beforeSend?.() } })
  }
  const current = async () => {
    const tab = (await readTabs(client)).find((row) => row.id === source.id)
    guard()
    if (!canContinueTerminalChat(tab, capabilities) || tab.terminal !== source.terminal || tab.incarnationId !== source.incarnationId ||
      tab.cliAgent !== source.cliAgent || tab.cliPaneKey !== source.cliPaneKey || tab.providerSessionId !== source.providerSessionId) {
      throw new Error('终端会话已变更，请重试。')
    }
    return tab
  }
  const probe = async () => {
    const [result] = await probePtyRunningWorkWithInspection([source.terminal], { timeoutMs: 5000 }, async (terminal) => {
      const inspection = terminalProcessInspect.interpret(await terminalProcessInspect.request(client, { terminal, scanChildProcesses: true }, { timeoutMs: 5000 }))
      if (!inspection) throw new Error('无法检查终端。')
      return inspection
    })
    guard()
    if (!result || result.verdict === 'unverifiable' || (result.verdict === 'live' && !result.foregroundProcess)) {
      throw new Error('无法确认终端正在运行什么，请重试。')
    }
    if (cliChatResumeCloseFromProbe(result, source.cliAgent) === 'ask') {
      throw new Error(`终端正在运行 ${result.foregroundProcess}。请先退出该程序。`)
    }
    return result.verdict === 'live'
  }
  await current()
  const closes = await probe()
  const providerSessionId = source.providerSessionId
  let agent
  for (const candidate of CLI_CONVERSATION_ADOPTING_AGENTS[source.cliAgent]) {
    const refusal = await preflightMobileStructuredAgentResume(client, worktreeId, candidate, {
      providerSessionId, ...(closes ? { closingPaneKeys: [source.cliPaneKey] } : {})
    })
    if (!refusal) { agent = candidate; break }
    if (refusal.refusal && refusal.refusal.code !== 'structured_agent_session_unsupported') throw new Error(refusal.refusal.message || '桌面不允许继续此对话。')
    if (!refusal.refusal && !refusal.reason) throw new Error('桌面未确认可以继续对话，请重试。')
  }
  if (!agent) throw new Error('这台电脑不支持把此 Agent 的终端会话转成聊天。')
  const live = await current()
  if (closes !== await probe()) throw new Error('终端进程已变更，请重试。')
  if (closes) {
    const exited = terminalExitWait.request(client, { terminal: source.terminal, for: 'exit', timeoutMs: 10000 }, { timeoutMs: 12000 }).catch(() => null)
    const reply = await sessionTabClose.request(client, { worktree: `id:${worktreeId}`, tabId: source.id, terminal: source.terminal, reason: 'user' }, { timeoutMs: 12000 })
    const closed = sessionTabClose.interpret(reply)
    if (!closed.accepted || closed.value.refused || reply.result?.closed !== true) throw new Error('桌面未确认关闭此终端，请刷新后核对。')
    await exited
  }
  const placement = live.parentTabId && capabilities.includes(AGENT_SESSION_CREATE_TAB_PLACEMENT_RUNTIME_CAPABILITY) ? { afterTabId: live.parentTabId } : undefined
  const resume = { providerSessionId, ...(!closes && capabilities.includes(STRUCTURED_AGENT_SESSION_CLI_SOURCE_RUNTIME_CAPABILITY)
    ? { cliSource: { workspaceId: worktreeId, paneKey: source.cliPaneKey } } : {}) }
  try {
    guard()
    let result = await resumeMobileStructuredAgentSession(client, worktreeId, agent, resume, placement)
    if (closes && result.kind === 'failed' && result.refusal?.code === 'agent_session_identity_required' && result.refusal.details?.reason === 'transcriptNotFound') {
      result = await resumeMobileStructuredAgentSession(client, worktreeId, agent, undefined, placement)
    }
    if (result.kind === 'created') return result.sessionId
    if (result.kind === 'unknown') throw new Error('无法确认聊天已打开，请检查标签后再试。')
    throw new Error(result.message || '无法在聊天中继续。')
  } catch (error) {
    throw new Error(`${error.message || '无法在聊天中继续。'}${closes ? ' 终端已关闭，可在 Agent 历史中检查原对话。' : ''}`)
  }
}
