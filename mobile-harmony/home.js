import { homeWorktreeCountsQuery } from 'orca-upstream/mobile/src/worktree/catalog/home-host-worktree-fetch'
import { HOST_LIST_TARGET, NO_HOST_LIST_INPUT } from 'orca-upstream/mobile/src/host-screen/catalog/host-list-queries'
import { botHomeWorktreeId, hostBotsKey, readHostBots } from 'orca-upstream/mobile/src/bots/host-bots-read'
import { botRow, agentsByHome } from 'orca-upstream/mobile/src/home/bots/home-bot-row-views'
import { homeBotsQuery } from 'orca-upstream/mobile/src/home/bots/home-bots-query'
import { homeBotRows, homeNewBotComputers, compareHomeBotRows } from 'orca-upstream/mobile/src/home/bots/home-bot-rows'
import { mobileBotAvatarSource } from 'orca-upstream/mobile/src/bots/host-bot-row-facts'
import { agentStatusGroup, selectActiveAgents } from 'orca-upstream/mobile/src/agents/agent-list-rows'
import { buildAgentList } from 'orca-upstream/mobile/src/agents/agent-list-model'
import { formatAgentTypeLabel } from 'orca-upstream/src/shared/agent-status/presentation/agent-type-label'
import { agentListPreview } from 'orca-upstream/mobile/src/agents/agent-list-row-text'
import { formatTimeAgo } from 'orca-upstream/mobile/src/worktree/agent-lineage/agent-row-display'
import { LOCAL_EXECUTION_HOST_ID } from 'orca-upstream/src/shared/execution-host/execution-host'
import { routeExecutionHostOf } from 'orca-upstream/mobile/src/worktree/row-presentation/host-list-highlight'
import { workspaceOwner } from './workspace-owner.js'
import { composeWorktreeHostIdentity } from 'orca-upstream/src/shared/worktree/host-qualified-identity'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'

export async function readHomeOverview(client, host, previous) {
  const key = hostBotsKey(host.id)
  const [counts, answer] = await Promise.all([
    homeWorktreeCountsQuery.fetch(client, HOST_LIST_TARGET, NO_HOST_LIST_INPUT, previous,
      { live: false, previousFromStore: false, hostId: host.id }),
    readHostBots(client, key)
  ])
  const now = Date.now()
  const info = { hostId: host.id, ...counts, rows: counts.catalog?.worktrees }
  const byHome = agentsByHome(info)
  const bots = answer.kind === 'bots' && answer.enabled ? answer.bots.map((bot) => botRow(
    { placeKey: key, computerKey: key, pairedHostId: host.id, executionHost: LOCAL_EXECUTION_HOST_ID, hostLabel: host.name },
    answer, bot, byHome.get(botHomeWorktreeId(bot)) ?? [], now, { access: [] }, translate
  )).sort(compareHomeBotRows).map(mobileBotRow) : []
  const project = agentProjection(info, host, now)
  const agents = selectActiveAgents({ hosts: [host], hostStates: { [host.id]: 'connected' }, worktreeInfo: { [host.id]: info }, now })
    .flatMap(project)
  return { counts, info, view: { id: host.id, connected: true, worktreeCount: counts.totalWorktrees,
    activeCount: counts.activeCount, machine: host.lastKnownMachineName ?? '', bots, agents } }
}

function mobileBotRow(row) {
  const bot = row.kind === 'bot' ? row.bot : null
  const face = bot ? mobileBotAvatarSource(bot) : row.faces?.[0]?.avatar
  return { key: row.key, hostId: row.pairedHostId, executionHost: routeExecutionHostOf(row.executionHost) ?? '',
    worktreeId: bot ? botHomeWorktreeId(bot) : '', botId: bot?.id, paneKey: bot?.chatSessionId ?? '',
    groupId: row.kind === 'group' ? row.group.id : '', placeKey: row.placeKey, hostLabel: row.hostLabel,
    title: row.title, preview: row.preview, age: row.age ?? '', activityAt: row.activityAt,
    needsYou: row.needsYou, unread: row.unread, offline: row.offline === true,
    avatar: face?.kind === 'mascot' ? face.id : '', avatarColor: face?.kind === 'mascot' ? face.color ?? '#AED6E8' : '',
    status: row.dot ?? '', agent: '' }
}

export function readHomeBots(client, hostId) {
  return homeBotsQuery.fetch(client, HOST_LIST_TARGET, NO_HOST_LIST_INPUT, undefined, { hostId })
}

export function projectHomeBots(hosts, reads, states, agentViews) {
  const ids = hosts.map((host) => host.id)
  const model = homeBotRows({ hosts, now: Date.now(), t: translate, kept: {}, hydrated: new Set(ids),
    hostStates: Object.fromEntries(states), unreachableHosts: new Set(ids.filter((id) => states.get(id) === 'disconnected')),
    botsByHost: Object.fromEntries(reads), freshHosts: new Set(reads.keys()),
    worktreeInfo: Object.fromEntries([...agentViews].flatMap(([id, value]) => value.live ? [[id, value.info]] : [])) })
  const createKeys = new Set(homeNewBotComputers(model, translate).filter((row) => !row.refusal).map((row) => row.id))
  const unreadable = model.computers.filter((entry) => entry.answer.kind === 'unreadable' && reads.has(entry.pairedHostId))
    .map((entry) => ({ key: entry.key, label: model.labels.get(entry.key) || hosts.find((host) => host.id === entry.pairedHostId)?.name || '', reason: 'unreachable' }))
  return { rows: model.rows.map(mobileBotRow), awaiting: model.awaiting, unavailable: [...model.unavailable, ...unreadable],
    createHosts: [...new Set(model.computers.filter((computer) => createKeys.has(computer.key)).map((computer) => computer.pairedHostId))] }
}

function agentProjection(info, host, now) {
  const worktreeByAgent = new Map((info.rows ?? []).flatMap((row) =>
    (Array.isArray(row.agents) ? row.agents : []).map((agent) => [agent, row])))
  return (row) => {
    const workspace = worktreeByAgent.get(row.entry.agent)
    const owner = workspace && workspaceOwner(workspace)
    if (!owner) return []
    const group = agentStatusGroup(row.dotState)
    return [{ key: row.key, hostId: host.id, title: row.title,
      preview: agentListPreview(row.entry.agent, row.stale ? null : group, row.title),
      age: row.timeAt > 0 ? formatTimeAgo(row.timeAt, now, translate) : '',
      activityAt: row.timeAt, needsYou: Number(group === 'needs-you'), status: row.dotState,
      worktreeId: row.entry.worktreeId, paneKey: row.entry.agent.paneKey,
      worktreeKey: composeWorktreeHostIdentity(owner, row.entry.worktreeId),
      executionHost: routeExecutionHostOf(owner) ?? '', agent: row.entry.workspaceName, avatar: '', avatarColor: '',
      agentType: formatAgentTypeLabel(row.entry.agent.agentType), depth: row.depth,
      offline: row.offline, stale: row.stale, unread: row.unread, clearable: row.clearable, forked: row.forked }]
  }
}

export function homeAgentSections(hosts, views, options) {
  const now = Date.now()
  const input = { hosts, now, hostStates: {}, worktreeInfo: {} }
  const projectByHost = new Map()
  for (const host of hosts) {
    const view = views.get(host.id)
    input.hostStates[host.id] = view?.live ? 'connected' : 'disconnected'
    if (!view?.info) continue
    input.worktreeInfo[host.id] = view.info
    projectByHost.set(host.id, agentProjection(view.info, host, now))
  }
  const { sections, anyLive } = buildAgentList(input, { ...options, hostFilter: options.hostFilter || null })
  const projectRows = (rows) => rows.flatMap((row) => [row, ...row.workers]
    .flatMap((entry) => projectByHost.get(entry.hostId)?.(entry) ?? []))
  return { anyLive, sections: sections.map((section) => ({
    key: section.key, kind: section.kind, title: section.title ?? hosts.find((host) => host.id === section.hostId)?.name ?? '',
    offline: section.lastSeen?.offline ?? false, rows: projectRows(section.rows), idle: projectRows(section.idleRows ?? [])
  })) }
}

export async function writeHomeAgentActivity(client, paneKeys, action, current) {
  const beforeSend = () => {
    if (!current()) throw new Error('连接已变更，请刷新智能体。')
  }
  for (let start = 0; start < paneKeys.length; start += 500) {
    const keys = paneKeys.slice(start, start + 500)
    beforeSend()
    const reply = await client.sendRequest(action === 'clear' ? 'agentActivity.clear' : 'agentActivity.setRead',
      action === 'clear' ? { paneKeys: keys } : { paneKeys: keys, read: action === 'read' },
      { beforeSend, failWhenDisconnected: true, timeoutMs: 5000 })
    if (!reply.ok || reply.result?.applied !== true) throw new Error('桌面未确认智能体列表更新。')
  }
}
