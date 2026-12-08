import { getWorktreeCardDetails } from 'orca-upstream/src/shared/worktree/row-display/card-properties'
import { getWorktreeMetaGlyphPresence } from 'orca-upstream/mobile/src/worktree/row-presentation/worktree-meta-glyph-presence'
import { flattenAgentRowLineage } from 'orca-upstream/mobile/src/worktree/agent-lineage/agent-row-lineage'
import { collapsedChildrenSignalState, partitionIdleChildren } from 'orca-upstream/mobile/src/worktree/agent-lineage/agent-child-disclosure'
import { agentDisplayLabel, agentDotState, agentRowTimeAt, formatTimeAgo } from 'orca-upstream/mobile/src/worktree/agent-lineage/agent-row-display'
import { mobileAgentChildRowText } from 'orca-upstream/mobile/src/worktree/agent-lineage/mobile-agent-child-row-text'
import { worktreeAgentChildRows } from 'orca-upstream/mobile/src/worktree/agent-lineage/worktree-agent-child-rows'
import { withoutNativeChatVisualDirectiveLines } from 'orca-upstream/src/shared/native-chat/visuals/native-chat-visual-directive'
import { agentNoUpdateLabel } from 'orca-upstream/src/shared/agent-status/presentation/agent-row-decay-state'
import { formatAgentTypeLabel } from 'orca-upstream/src/shared/agent-status/presentation/agent-type-label'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'

export function workspaceCard(row, occurrence, view, groupedByProject, now) {
  const details = getWorktreeCardDetails(view.worktreeCardProperties, view)
  const folder = row.workspaceKind === 'folder-workspace'
  const meta = getWorktreeMetaGlyphPresence({ ...row, comment: typeof row.comment === 'string' ? row.comment : '' }, details)
  const host = details.host ? [occurrence.hostContextLabel, occurrence.hostContextHealthLabel].filter(Boolean).join(' · ') : ''
  const showProject = !groupedByProject || occurrence.showProjectName === true
  const agents = details.inlineAgents && Array.isArray(row.agents)
    ? row.agents.filter((agent) => typeof agent?.paneKey === 'string' && agent.paneKey) : []
  const agentNodes = flattenAgentRowLineage(agents)
  function projectAgent({ row: agent, children }, depth, parentKey) {
    const providerChildren = worktreeAgentChildRows(agent, true)
    const status = agentDotState(agent, now)
    const reply = typeof agent.lastAssistantMessage === 'string' ? withoutNativeChatVisualDirectiveLines(agent.lastAssistantMessage) : ''
    const childItems = [
      ...providerChildren.map((child) => ({ dotState: child.displayState, child })),
      ...children.map((node) => ({ dotState: agentDotState(node.row, now), node }))
    ]
    const { activeChildren, idleChildren } = partitionIdleChildren(childItems)
    const projectChild = ({ node, child }, key) => {
      if (node) return projectAgent(node, depth + 1, key)
      const { lead, trail } = mobileAgentChildRowText(child, now, translate)
      return [{ key: `${agent.paneKey}:child:${child.id}`, paneKey: agent.paneKey, status: child.displayState,
        depth: depth + 1, parentKey: key, label: [lead, trail].filter(Boolean).join(' · '), provider: '', unread: false,
        age: child.firstObservedAt > 0 ? formatTimeAgo(child.firstObservedAt, now, translate) : '', childCount: 0 }]
    }
    const visibleChildren = activeChildren.flatMap((item) => projectChild(item, agent.paneKey))
    const idleKey = `${agent.paneKey}:idle`
    const idleRows = idleChildren.flatMap((item) => projectChild(item, idleKey))
    const descendants = [...visibleChildren, ...idleRows]
    return [{ key: agent.paneKey, paneKey: agent.paneKey, status, depth, parentKey,
      label: agentDisplayLabel({ ...agent, lastAssistantMessage: reply }, now, translate),
      provider: agent.agentType ? formatAgentTypeLabel(agent.agentType) : '', unread: agent.activity?.unread === true,
      age: status === 'unverifiable' ? agentNoUpdateLabel(agent, now) : formatTimeAgo(agentRowTimeAt(agent), now, translate),
      childCount: childItems.length, hiddenUnread: descendants.some((entry) => entry.unread),
      hiddenStatus: collapsedChildrenSignalState(descendants.map((entry) => ({ dotState: entry.status }))) ?? '' },
      ...visibleChildren,
      ...(idleRows.length ? [{ key: idleKey, paneKey: '', status: 'idle', depth: depth + 1,
        parentKey: agent.paneKey, label: `${idleChildren.length} 个空闲 Agent`, provider: '', unread: false,
        age: '', childCount: idleChildren.length, hiddenUnread: idleRows.some((entry) => entry.unread) }, ...idleRows] : [])]
  }
  const agentRows = agentNodes.filter(({ depth }) => depth === 0).flatMap((node) => projectAgent(node, 0, ''))
  const marks = []
  if (meta.notes) marks.push('notes')
  if (meta.automation) marks.push('automation')
  if (meta.cli) marks.push('cli')
  if (meta.issue) marks.push('issue')
  if (meta.linear) marks.push('linear')
  if (meta.jira) marks.push('jira')
  if (meta.gitLabMR) marks.push('mergeRequest')
  const comment = typeof row.comment === 'string' ? row.comment.trim() : ''
  const identity = folder ? (comment || row.path || '文件夹') : row.branch.replace(/^refs\/heads\//, '')
  return { folder, host, marks, agents: agentRows, fullAgentList: view.agentActivityDisplayMode === 'full',
    projectInTitle: details.repoInTitle && showProject && !folder,
    project: !details.repoInTitle && showProject ? row.repo : '',
    remoteGlyph: !details.metaRow && row.hostId !== 'local',
    childBadge: details.metaRow && (occurrence.lineageDepth ?? 0) > 0,
    identity: details.identity ? identity : '',
    pr: details.pr && Number.isSafeInteger(row.linkedPR?.number) ? `#${row.linkedPR.number}` : '',
    prState: typeof row.linkedPR?.state === 'string' ? row.linkedPR.state.toLowerCase() : '',
    terminals: Number.isSafeInteger(row.liveTerminalCount) && row.liveTerminalCount > 0 ? row.liveTerminalCount : 0 }
}
