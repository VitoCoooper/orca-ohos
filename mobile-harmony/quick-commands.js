import { quickCommandsRead, quickCommandsWrite } from 'orca-upstream/mobile/src/terminal/quick-commands/mobile-quick-command-operations'
import { buildMobileQuickCommandLaunch, getQuickCommandAgentLabel } from 'orca-upstream/mobile/src/terminal/quick-commands/quick-commands'
import { draftToQuickCommand } from 'orca-upstream/mobile/src/terminal/quick-commands/quick-command-draft'
import { getTerminalQuickCommandAction, getTerminalQuickCommandBody, getTerminalQuickCommandScope,
  parseNormalizedTerminalQuickCommands, supportsTerminalAgentQuickCommand } from 'orca-upstream/src/shared/terminal/quick-commands/terminal-quick-commands'

function terminalQuickCommandMatchesRepo(command, repoId) {
  const scope = getTerminalQuickCommandScope(command)
  return scope.type === 'global' || (repoId !== null && scope.repoId === repoId)
}
import { requestMobileSessionTerminalCreate } from 'orca-upstream/mobile/src/terminal/session/creation/mobile-session-terminal-create-request'
import { sessionTabCreateTerminal } from 'orca-upstream/mobile/src/session/tabs/mobile-session-tab-write-operations'
import { buildTerminalSendParams } from 'orca-upstream/mobile/src/terminal/input-delivery/terminal-send-request'
import { randomUUID } from './platform/crypto.js'

export function openQuickCommands(client, workspace, deviceToken, readAgents, projectTab) {
  const generation = client.getGeneration()
  const beforeSend = () => {
    if (client.getGeneration() !== generation || client.getState() !== 'connected') throw new Error('连接已变更，请重新打开快速命令。')
  }
  const port = { ...client, sendRequest(method, params, options) {
    beforeSend()
    return client.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend })
  } }
  const repoId = workspace.repoId || null
  let listed
  let editing = false

  async function read(operation, args) {
    const result = operation.interpret(await operation.request(port, args))
    beforeSend()
    const commands = parseNormalizedTerminalQuickCommands(result)
    if (!commands) throw new Error('桌面未返回有效的快速命令列表。')
    listed = new Map(commands.filter((command) => terminalQuickCommandMatchesRepo(command, repoId)).map((command) => [command.id, command]))
    return [...listed.values()].map((command) => ({ id: command.id, label: command.label, kind: getTerminalQuickCommandAction(command),
      body: getTerminalQuickCommandBody(command), repoOnly: getTerminalQuickCommandScope(command).type === 'repo',
      agent: command.agent ?? '', appendEnter: command.appendEnter === true }))
  }

  return {
    canUseRepo: !!repoId,
    list: () => read(quickCommandsRead),
    async agents() {
      beforeSend()
      const rows = await readAgents()
      beforeSend()
      return rows.filter((row) => supportsTerminalAgentQuickCommand(row.id))
        .map((row) => ({ ...row, title: getQuickCommandAgentLabel(row.id) }))
    },
    async save(change, remove = false) {
      if (!listed || editing || (change.id && !listed.has(change.id))) throw new Error('请重新读取快速命令。')
      const command = remove ? null : draftToQuickCommand({ id: change.id || randomUUID(), label: change.label,
        action: change.kind, command: change.body, prompt: change.body, agent: change.agent, appendEnter: change.appendEnter,
        scope: change.repoOnly && repoId ? { type: 'repo', repoId } : { type: 'global' } })
      if ((!remove && !command) || (remove && !change.id)) throw new Error('请填写名称和命令内容。')
      editing = true
      try {
        return await read(quickCommandsWrite, { mutation: remove ? { type: 'delete', id: change.id } : { type: 'upsert', command } })
      } catch (error) {
        listed = undefined
        throw error
      } finally { editing = false }
    },
    async run(id, afterTabId) {
      const command = listed?.get(id)
      const launch = command && buildMobileQuickCommandLaunch(command)
      if (!launch || editing) throw new Error('请重新读取快速命令。')
      const reply = await requestMobileSessionTerminalCreate({ client: port, worktreeId: workspace.id, afterTabId: afterTabId || undefined,
        clientMutationId: randomUUID(), agent: launch.agent, options: launch.options })
      const tab = projectTab(sessionTabCreateTerminal.interpret(reply))
      beforeSend()
      if (!tab) throw new Error('桌面未返回新会话。')
      let notice = ''
      if (launch.options.initialPrompt && tab.terminal) {
        try {
          const params = buildTerminalSendParams({ terminal: tab.terminal, text: launch.options.initialPrompt, enter: false, deviceToken })
          const input = await port.sendRequest('terminal.send', { ...params, expectedIncarnationId: tab.incarnationId || undefined })
          if (!input.ok || input.result?.send?.accepted === false) notice = '终端已创建，请核对命令是否已插入。'
        } catch { notice = '终端已创建，请核对命令是否已插入。' }
      } else if (launch.options.initialPrompt) notice = '终端已创建，但尚未就绪。'
      return { tab, notice }
    }
  }
}
