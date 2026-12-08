import { openMcpSignIn } from './mcp-sign-in.js'
import { mcpServerAdd, mcpServerPreviewPaste, mcpServerRemove, mcpServersListRead, mcpServerDetailsRead,
  mcpServerSetSharedProcess, mcpServerSetAgentEnabled, mcpServerSetWorkspaces, mcpFolderWorkspacesRead,
  mcpServerAgentFilesAllow, mcpServersDiscoverRead, mcpServerCopy, mcpServerMove, mcpSessionsStaleRead, mcpSessionsRestart, mcpServerSignOut,
  mcpServerProblemsRead, mcpServerProblemsCancel, isMcpMethodNotYet } from 'orca-upstream/mobile/src/mcp-servers/mcp-server-operations'
import { ALL_MCP_WORKSPACES, mcpCatalogEntryOf, toggleMcpWorkspace } from 'orca-upstream/mobile/src/mcp-servers/mcp-server-words'
import { MCP_SERVER_CATALOG, MCP_SERVER_CATALOG_CATEGORIES } from 'orca-upstream/src/shared/mcp-servers/mcp-server-catalog'
import { botMcpAppHost, botMcpAppUrl } from 'orca-upstream/src/shared/bots/bot-mcp-apps'
import { botMcpAppLine } from 'orca-upstream/src/shared/bots/bot-app-lines'
import { botToolNameFrom, freeBotToolName } from 'orca-upstream/src/shared/bot-tools'
import { McpServerAdd } from 'orca-upstream/src/shared/rpc-contract/mcp-servers-params'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'
import { MOBILE_AGENT_CATALOG } from 'orca-upstream/mobile/src/agents/mobile-agent-catalog'
import { preflightDetectAgentsRead } from 'orca-upstream/mobile/src/session/agent-launch/mobile-agent-detection-operations'
import { hostRepoCatalogQuery, HOST_LIST_TARGET, NO_HOST_LIST_INPUT } from 'orca-upstream/mobile/src/host-screen/catalog/host-list-queries'
import { getRepoExecutionHostId, LOCAL_EXECUTION_HOST_ID } from 'orca-upstream/src/shared/execution-host/execution-host'
import { getRuntimePathBasename } from 'orca-upstream/src/shared/file-access/cross-platform-path'

const policy = { failWhenDisconnected: true, timeoutMs: 30000 }
const fileAgents = new Set(['grok', 'cursor', 'droid'])
const read = async (operation, client, params, options = policy) => operation.interpret(await operation.request(client, params, options))
const project = (row) => ({ id: row.id, name: row.name, detail: row.detail, transport: row.transport,
  plugin: row.plugin?.name ?? '', shared: row.sharedProcess, agentsOff: row.agentsOff,
  workspaces: row.workspaces, signIn: row.signIn?.state ?? '' })

export function openMcp(client) {
  let servers = new Map()
  let discovered = new Map()
  let restartable = 0
  let agents = new Set()
  let workspaces = new Set()
  let agentFiles = {}
  let generation
  let disposed = false
  let previewed
  let signIn
  let checking
  const current = () => !disposed && client.getState() === 'connected' && generation === client.getGeneration()
  const guard = () => { if (!current()) throw new Error('连接已变更，请刷新 MCP 服务。') }
  const options = { ...policy, beforeSend: guard }
  function find(id) {
    guard()
    const server = servers.get(id)
    if (!server) throw new Error('此服务已不可用，请刷新。')
    return server
  }
  async function change(operation, params) {
    find(params.id)
    const { server } = await read(operation, client, params, options)
    guard()
    servers.set(server.id, server)
    return project(server)
  }
  return {
    async list() {
      const started = client.getGeneration()
      const result = await read(mcpServersListRead, client, {})
      if (disposed || client.getState() !== 'connected' || started !== client.getGeneration()) throw new Error('连接已变更，请刷新。')
      if (generation !== started) {
        previewed = undefined
        agents.clear()
        workspaces.clear()
        discovered.clear()
        restartable = 0
      }
      generation = started
      servers = new Map(result.servers.map((row) => [row.id, row]))
      agentFiles = result.agentFiles
      return result.servers.map(project)
    },
    async problems() {
      guard()
      const ids = [...servers.values()].filter((server) => !server.signIn).map((server) => server.id).sort().join('\n')
      if (!ids) return []
      if (checking?.generation === generation && checking.ids === ids) return checking.result
      const check = { generation, ids }
      check.result = read(mcpServerProblemsRead, client, {}, { ...options, timeoutMs: 120000 })
        .then(({ problems }) => {
          guard()
          if (checking !== check) return []
          return Object.entries(problems).filter(([id]) => servers.has(id)).map(([id, problem]) => ({ id, kind: problem.kind }))
        }).finally(() => { if (checking === check) checking = undefined })
      checking = check
      return check.result
    },
    async discover() {
      guard()
      try {
        const result = await read(mcpServersDiscoverRead, client, {}, options)
        guard()
        discovered = new Map(result.servers.map((row) => [row.key, row]))
        return result.servers.map((row) => ({ id: row.key, title: row.name, detail: row.detail,
          agents: row.removesFrom ?? row.agents, movable: row.movable && !!row.removesFrom?.length }))
      } catch (error) {
        discovered.clear()
        if (isMcpMethodNotYet(error)) return []
        throw error
      }
    },
    async importServer(id, move, agentsToRemove) {
      guard()
      const row = discovered.get(id)
      if (!row || (move && (!row.movable || !row.removesFrom?.length || JSON.stringify(row.removesFrom) !== JSON.stringify(agentsToRemove)))) throw new Error('请重新读取可导入的服务。')
      const params = move ? { key: id, agents: row.removesFrom } : { key: id }
      const { server } = await read(move ? mcpServerMove : mcpServerCopy, client, params, options)
      guard()
      discovered.delete(id)
      servers.set(server.id, server)
      return project(server)
    },
    async staleSessions() {
      guard()
      restartable = 0
      const result = await read(mcpSessionsStaleRead, client, {}, options)
      guard()
      restartable = result.restartable
      return result.restartable
    },
    async restartSessions(count) {
      guard()
      if (restartable <= 0 || count !== restartable) throw new Error('请重新确认需要重启的会话。')
      const currentCount = (await read(mcpSessionsStaleRead, client, {}, options)).restartable
      if (currentCount !== count) throw new Error('待重启会话已变更，请刷新。')
      restartable = 0
      return read(mcpSessionsRestart, client, {}, options)
    },
    async inventory() {
      guard()
      const started = generation
      const [installed, repos, folders] = await Promise.all([
        read(preflightDetectAgentsRead, client, { configuredWindowsRuntime: true }).catch(() => null),
        hostRepoCatalogQuery.fetch(client, HOST_LIST_TARGET, NO_HOST_LIST_INPUT, undefined, { live: true }).catch(() => null),
        read(mcpFolderWorkspacesRead, client, undefined).catch(() => null)
      ])
      guard()
      if (started !== generation) throw new Error('连接已变更，请刷新。')
      agents = new Set(installed ?? [])
      const choices = [
        ...(repos?.catalog ?? []).filter((row) => getRepoExecutionHostId(row) === LOCAL_EXECUTION_HOST_ID)
          .map((row) => ({ id: row.id, title: row.displayName, detail: '' })),
        ...(folders?.folderWorkspaces ?? []).filter((row) => !row.connectionId && !row.executionHostId && !row.isArchived)
          .map((row) => ({ id: `folder:${row.id}`, title: row.name || getRuntimePathBasename(row.folderPath), detail: '' }))
      ]
      workspaces = new Set(choices.map((row) => row.id))
      return { choices, agents: MOBILE_AGENT_CATALOG.filter((row) => agents.has(row.id))
        .map((row) => ({ id: row.id, title: row.label ?? row.id, detail: '', enabled: !fileAgents.has(row.id) || agentFiles[row.id] === true })),
        partial: !installed || !folders || !repos }
    },
    async details(id) {
      const row = find(id)
      if (row.plugin || row.signIn) return []
      const { server } = await read(mcpServerDetailsRead, client, { id }, options)
      guard()
      return [...(server.headers ?? []), ...(server.env ?? [])].map(({ key, configured }) => ({
        id: key, title: key, detail: configured ? '已配置' : '未配置'
      }))
    },
    async preview(source) {
      guard()
      previewed = undefined
      const { servers: preview } = await read(mcpServerPreviewPaste, client, { source: source.trim() }, options)
      guard()
      if (preview.length) previewed = source.trim()
      return preview.map((row, i) => ({ id: String(i), title: row.name, detail: row.transport }))
    },
    catalog() {
      return MCP_SERVER_CATALOG_CATEGORIES.flatMap((category) => MCP_SERVER_CATALOG.filter((entry) => entry.category === category)
        .map((entry) => ({ id: entry.id, title: entry.name, detail: botMcpAppLine(entry, translate), category,
          addedId: [...servers.values()].find((server) => mcpCatalogEntryOf(server)?.id === entry.id)?.id ?? '',
          header: entry.headers?.[0]?.key ?? '', placeLabel: entry.variable?.label ?? '', placeDefault: entry.variable?.default ?? '',
          places: (entry.variable?.choices ?? []).map((site) => ({ id: site.value, title: site.name, detail: site.place })) })))
    },
    async addApp(id, place, token) {
      guard()
      const entry = MCP_SERVER_CATALOG.find((entry) => entry.id === id)
      if (!entry) throw new Error('找不到这个 MCP 应用。')
      const existing = [...servers.values()].find((server) => mcpCatalogEntryOf(server)?.id === id)
      if (existing) return project(existing)
      let site
      if (entry.variable) {
        site = entry.variable.choices
          ? entry.variable.choices.find((choice) => choice.value === place)?.value
          : botMcpAppHost(place)
        if (site == null) throw new Error('请检查服务地址。')
      }
      const url = botMcpAppUrl(entry, site)
      if (entry.headers && (!token.trim() || /[\r\n]/.test(token))) throw new Error('请填写访问令牌。')
      const params = entry.headers ? { config: { name: id, url, transport: 'http',
        headers: entry.headers.map(({ key, value }) => ({ key, value: `${value}${token.trim()}` })) } } : { source: url, name: id }
      const { server } = await read(mcpServerAdd, client, params, options)
      guard()
      servers.set(server.id, server)
      return project(server)
    },
    async add(source, headers = []) {
      guard()
      const text = source.trim()
      if (!text || text !== previewed) throw new Error('请重新预览这份配置。')
      let params = { source: text }
      if (headers.length) {
        const keys = new Set()
        for (const header of headers) {
          const key = header.key.toLowerCase()
          if (!/^[!#$%&'*+.^_`|~0-9A-Za-z-]+$/.test(header.key) || keys.has(key) ||
            !header.value.trim() || /[\r\n\0]/.test(header.value)) throw new Error('请检查请求头的名称和值。')
          keys.add(key)
        }
        const url = new URL(text)
        if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password) throw new Error('请求头只适用于 HTTP 服务地址。')
        const name = freeBotToolName(botToolNameFrom(text), new Set([...servers.values()].map((server) => server.name)))
        params = { config: { name, url: text, transport: 'http', headers } }
      }
      const parsed = McpServerAdd.safeParse(params)
      if (!parsed.success) throw new Error('请检查服务地址和配置。')
      previewed = undefined
      await read(mcpServerAdd, client, parsed.data, options)
    },
    async remove(id) {
      if (find(id).plugin) throw new Error('请在插件中管理此服务。')
      await read(mcpServerRemove, client, { id }, options)
      if (current()) servers.delete(id)
    },
    async agent(id, agent, enabled, allowFile) {
      find(id)
      if (!agents.has(agent)) throw new Error('此智能体当前不可用。')
      if (enabled && fileAgents.has(agent) && !agentFiles[agent]) {
        if (!allowFile) throw new Error('请确认允许 Orca 更新智能体的 MCP 设置。')
        const allowed = await read(mcpServerAgentFilesAllow, client, { agent, allowed: true }, options)
        guard()
        agentFiles = allowed.agentFiles
      }
      return change(mcpServerSetAgentEnabled, { id, agent, enabled })
    },
    workspace(id, key) {
      const server = find(id)
      if (key && !workspaces.has(key)) throw new Error('此工作区当前不可用。')
      const base = server.workspaces
      return change(mcpServerSetWorkspaces, { id, base, workspaces: key ? toggleMcpWorkspace(base, key) : ALL_MCP_WORKSPACES })
    },
    shared(id, enabled) {
      if (find(id).transport !== 'command') throw new Error('只有命令服务可以共享进程。')
      return change(mcpServerSetSharedProcess, { id, enabled })
    },
    signIn(id, publish) {
      const server = find(id)
      if (!server.signIn || server.signIn.state === 'signed-in' || server.plugin) throw new Error('此服务当前无法登录。')
      signIn?.dispose()
      signIn = openMcpSignIn(client, id, publish)
      return signIn
    },
    signOut(id) {
      if (find(id).signIn?.state !== 'signed-in') throw new Error('此服务当前未登录。')
      return change(mcpServerSignOut, { id })
    },
    dispose() {
      if (checking && current() && checking.generation === generation) {
        void mcpServerProblemsCancel.request(client, {}, { failWhenDisconnected: true }).catch(() => {})
      }
      checking = undefined
      disposed = true
      signIn?.dispose()
    }
  }
}
