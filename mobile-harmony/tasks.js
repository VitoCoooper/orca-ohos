import { githubWorkItemSearchRead, gitlabWorkItemSearchRead, linearAssignedIssueListRead, linearIssueSearchRead } from 'orca-upstream/mobile/src/tasks/providers/mobile-task-source-search-operations'
import { githubItemDetailRead, gitlabItemDetailRead, linearIssueRead, linearIssueCommentsRead,
  linearTeamStateListRead, linearComposerTeamListRead } from 'orca-upstream/mobile/src/tasks/item-detail/mobile-task-item-detail-operations'
import { githubIssueCommentWrite, gitlabIssueCommentWrite, gitlabMergeRequestCommentWrite,
  linearIssueCommentWrite } from 'orca-upstream/mobile/src/tasks/item-detail/mobile-task-item-comment-operations'
import { githubIssueCreate, gitlabIssueCreate, linearIssueCreate, githubIssueUpdate,
  githubPullRequestStateUpdate, gitlabIssueUpdate, gitlabMergeRequestStateUpdate,
  githubPullRequestMerge, gitlabMergeRequestMerge,
  linearIssueUpdate } from 'orca-upstream/mobile/src/tasks/item-detail/mobile-task-item-state-operations'
import { withGitHubTargetOperation } from 'orca-upstream/mobile/src/source-control/review/github-operations/github-work-item-operation'
import { githubWorkItemTargetKey, matchesGitHubWorkItemTarget, resolveGitHubWorkItemTarget } from 'orca-upstream/src/shared/github/work-items/work-item-target'
import { isRpcDeliveryUnknown } from 'orca-upstream/mobile/src/transport/rpc/rpc-delivery-ambiguity'
import { groupSortedLinearIssues, sortLinearIssues } from 'orca-upstream/mobile/src/tasks/item-detail/mobile-tasks-reviewer-linear'
import { fetchJiraIssueDetail, fetchJiraTaskIssues } from 'orca-upstream/mobile/src/tasks/providers/jira/mobile-jira-task-source'
import { jiraSiteLabel, readJiraConnection } from 'orca-upstream/mobile/src/tasks/providers/jira/jira-mobile-connection'
import { normalizeJiraFilter } from 'orca-upstream/mobile/src/tasks/providers/jira/mobile-jira-issue-filters'
import { gitlabTodoListRead, linearAccountStatusRead, linearWorkspaceTeamListRead } from 'orca-upstream/mobile/src/tasks/task-list/mobile-task-list-operations'
import { createGitLabTodoTask, mapWithConcurrency, taskTime } from 'orca-upstream/mobile/src/tasks/item-detail/mobile-tasks-item-mapping'
import { getTaskPresetQuery } from 'orca-upstream/src/shared/work-items/task-preset-query'
import { scopeGitHubTaskSearch } from 'orca-upstream/src/shared/work-items/task-github-search'
import { summarizeProviderChecks } from 'orca-upstream/src/shared/source-control/checks/provider-check-summary'
import { openWorkspaceCreation } from './workspace-creation.js'

const PAGE_SIZE = 50

async function read(operation, client, params, options) {
  return operation.interpret(await operation.request(client, params, options))
}

function comments(rows) {
  return (rows ?? []).map((row) => ({ id: String(row.id), title: row.author || row.user?.displayName || '评论', detail: row.body,
    location: row.path ? `${row.path}${row.line ? `:${row.line}` : ''}` : undefined }))
}

export function openTasks(client) {
  let sources = new Map()
  let teams = new Map()
  let teamGeneration
  let listing = 0
  let pageState

  function current() {
    const generation = client.getGeneration?.()
    return () => {
      if (client.getState() !== 'connected' || client.getGeneration?.() !== generation) throw new Error('连接已变更，请重新打开任务。')
    }
  }

  function selected(task) {
    const entry = sources.get(task.id)
    if (!entry || entry.generation !== client.getGeneration?.() || entry.row.provider !== task.provider ||
      entry.row.repoId !== task.repoId || entry.row.url !== task.url || entry.row.kind !== task.kind || entry.row.number !== task.number) {
      throw new Error('请重新从任务列表打开此条目。')
    }
    return entry
  }

  async function deliver(action) {
    try {
      const result = await action()
      if (result?.ok === false) throw new Error(result.error || '任务服务未接受这项操作。')
      return ''
    } catch (error) {
      if (isRpcDeliveryUnknown(error)) return '任务服务未确认结果。请刷新列表或任务详情核对。'
      throw error
    }
  }

  async function detail(task, reload = false) {
    const { source, target } = selected(task)
    if (task.provider === 'linear') return read(linearIssueRead, client, { id: source.id, workspaceId: source.workspaceId })
    const repo = `id:${task.repoId}`
    if (task.provider === 'gitlab') return read(gitlabItemDetailRead, client, {
      repo, iid: task.number, type: task.kind, projectRef: source.projectRef, markViewerComments: true
    }, { timeoutMs: 30000 })
    const args = { repo, number: task.number, type: task.kind }
    if (!target) return read(githubItemDetailRead, client, args)
    const reply = await withGitHubTargetOperation({ client, params: { repo }, ownerRepo: target.repository, read: true, canonical: reload,
      send: (port, exact, options) => githubItemDetailRead.request(port, { ...args, ...exact }, options) })
    return githubItemDetailRead.interpret(reply)
  }

  async function taskDetail(task, reload = false) {
    const entry = selected(task)
    entry.verified = false
    entry.canMerge = false
    entry.reviewHead = undefined
    if (task.provider === 'jira') {
      const { source } = entry
      const { issue, comments: issueComments } = await fetchJiraIssueDetail(client, { key: source.key, siteId: source.siteId })
      if (selected(task) !== entry || issue.id !== source.id || issue.key !== source.key || issue.siteId !== source.siteId) {
        throw new Error('桌面返回了另一个 Jira 任务。')
      }
      entry.verified = true
      return { title: issue.title, state: issue.status.name, body: issue.description ?? '', comments: comments(issueComments),
        labels: issue.labels, assignees: issue.assignee ? [issue.assignee.displayName] : [], canWrite: false, statusChoices: [] }
    }
    const result = await detail(task, reload)
    if (!result) throw new Error('找不到这个任务。')
    if (task.provider === 'linear') {
      const { source } = entry
      if (result.id !== source.id || (result.workspaceId && source.workspaceId && result.workspaceId !== source.workspaceId)) {
        throw new Error('桌面返回了另一个 Linear 任务。')
      }
      const [reply, states] = await Promise.all([
        read(linearIssueCommentsRead, client, { issueId: source.id, workspaceId: source.workspaceId }),
        read(linearTeamStateListRead, client, { teamId: result.team.id, workspaceId: source.workspaceId }).catch(() => null)
      ])
      if (selected(task) !== entry) throw new Error('任务列表已切换。')
      entry.verified = true
      entry.linearDetail = result
      entry.states = states?.accepted ? states.value : []
      return { body: result.description ?? '', comments: comments(reply.accepted ? reply.value : []), canWrite: true,
        title: result.title, state: result.state.name, labels: result.labels, assignees: result.assignee ? [result.assignee.displayName] : [],
        statusChoices: entry.states.map((row) => ({ id: row.id, title: row.name, detail: '' })),
        children: (result.subIssues ?? []).map((row) => ({ id: row.id, title: row.title, detail: row.identifier })) }
    }
    const item = result.item
    const exact = task.provider === 'github' ? !!entry.target && matchesGitHubWorkItemTarget(item, entry.target)
      : !!task.url && item?.url === task.url && item.number === task.number && item.type === task.kind
    if (item?.url && task.url && !exact && (task.provider === 'gitlab' || entry.target || item.url !== task.url)) {
      throw new Error('桌面返回的任务与所选仓库不符。')
    }
    if (selected(task) !== entry) throw new Error('任务列表已切换。')
    entry.verified = exact
    const state = item?.state ?? entry.source.state ?? ''
    const open = task.provider === 'gitlab' ? 'opened' : 'open'
    const statusChoices = exact && [open, 'closed', 'draft'].includes(state)
      ? [{ id: state === 'closed' ? open : 'closed', title: state === 'closed' ? '重新打开' : '关闭任务', detail: '' }] : []
    entry.states = statusChoices
    const gitlabMr = task.provider === 'gitlab' && task.kind === 'mr'
    const githubPr = task.provider === 'github' && task.kind === 'pr'
    const conflict = githubPr && (item?.mergeable ?? entry.source.mergeable) === 'CONFLICTING'
    entry.canMerge = exact && (gitlabMr && state === 'opened' || githubPr && state === 'open' && !conflict && !!result.headSha)
    if (exact && githubPr) entry.reviewHead = result.headSha
    const review = gitlabMr || githubPr ? {
      showMerge: state === open, canMerge: entry.canMerge,
      checkState: githubPr ? summarizeProviderChecks(result.checks ?? []).state : '',
      notice: conflict ? 'GitHub 报告存在合并冲突。' : '',
      jobs: githubPr ? (result.checks ?? []).map((check, index) => ({ id: String(index), title: check.name,
        detail: [check.status, check.conclusion].filter(Boolean).join(' · '), url: check.url ?? '' })) : []
    } : undefined
    return { body: result.body ?? '', comments: comments(result.comments),
      title: item?.title ?? task.title, state, canWrite: exact, statusChoices, labels: item?.labels ?? entry.source.labels ?? [],
      assignees: result.assignees ?? [], review }
  }

  return {
    async tasks(provider, repoId, search, options) {
      const assertCurrent = current()
      const serial = ++listing
      const query = search.trim()
      let notice = ''
      const more = options?.more === true
      const previous = pageState
      if (more && (!previous?.hasMore || previous.provider !== provider || previous.repoId !== repoId ||
        previous.generation !== client.getGeneration())) throw new Error('任务列表已切换，请重新搜索。')
      if (!more) pageState = undefined
      const rows = more ? new Map(sources) : new Map()
      let nextPage
      const add = (source, row, target) => {
        rows.set(row.id, { source, target, row, generation: client.getGeneration?.() })
      }
      if (provider === 'jira') {
        const { issues, jqlRejection } = await fetchJiraTaskIssues(client, { query, filter: normalizeJiraFilter(options?.filter), siteId: options?.site || null })
        if (jqlRejection) {
          if (!issues.length) throw new Error(jqlRejection.reason || 'Jira 无法执行这条 JQL。')
          notice = 'Jira 无法执行这条 JQL，正在显示按文字搜索的结果。'
        }
        for (const row of issues) {
          add(row, { id: JSON.stringify([row.siteId, row.id]), title: row.title, number: 0, kind: 'issue', url: row.url,
            detail: [row.key, row.siteName, row.status.name, row.priority?.name].filter(Boolean).join(' · '),
            workspaceId: row.siteId ?? '', repoId: '', provider })
        }
      } else if (provider === 'linear') {
        const filter = ['assigned', 'created', 'completed', 'all'].includes(options?.filter) ? options.filter : 'assigned'
        const order = ['updated', 'priority', 'identifier'].includes(options?.order) ? options.order : 'updated'
        const group = options?.group || 'none'
        const scope = { limit: 50, ...(options?.site ? { workspaceId: options.site } : {}) }
        const issues = query
          ? await read(linearIssueSearchRead, client, { ...scope, query })
          : await read(linearAssignedIssueListRead, client, { ...scope, filter })
        const selectedTeams = new Set(options?.teamIds ?? [])
        const visible = selectedTeams.size ? issues.filter((issue) => selectedTeams.has(issue.team.id)) : issues
        const sections = groupSortedLinearIssues(sortLinearIssues(visible, order), group, (_key, fallback) => fallback,
          { accentBlue: '', statusRed: '' })
        for (const section of sections) {
          for (const row of section.issues) {
            add(row, { id: JSON.stringify([row.workspaceId, row.id]), title: row.title, number: 0, kind: 'issue', url: row.url,
              detail: [row.identifier, row.state.name, row.team.name, row.assignee?.displayName].filter(Boolean).join(' · '),
              workspaceId: row.workspaceId ?? '', repoId: '', provider, group: section.key, groupTitle: section.label })
          }
        }
      } else if (provider === 'gitlab' && options?.view === 'todos') {
        if (!repoId) throw new Error('请选择 GitLab 仓库。')
        const todos = await read(gitlabTodoListRead, client, { repo: `id:${repoId}` })
        for (const item of (todos ?? []).map(createGitLabTodoTask).sort((a, b) => taskTime(b.updatedAt) - taskTime(a.updatedAt))) {
          const row = item.source
          if (!/^https?:\/\//i.test(row.targetUrl)) continue
          add(row, { id: item.key, title: item.title, number: row.targetIid ?? 0, kind: 'link', url: row.targetUrl,
            detail: `${item.subtitle} · ${item.status}`, workspaceId: '', repoId, provider })
        }
      } else {
        const repositories = more ? previous.repositories : new Map((repoId ? [{ id: repoId }] : options?.repositories ?? [])
          .filter((repo) => repo.id).map((repo) => [repo.id, { ...repo, page: 1 }]))
        if (!repositories.size || !['github', 'gitlab'].includes(provider)) throw new Error('请选择任务对应的仓库。')
        const preset = ['issues', 'my-issues', 'prs', 'my-prs', 'review'].includes(options?.preset) ? options.preset : 'issues'
        const state = more ? previous.state : ['opened', 'closed', 'merged', 'all'].includes(options?.filter) ? options.filter : query ? 'all' : 'opened'
        const applied = more ? previous.query : provider === 'github' ? scopeGitHubTaskSearch(query || getTaskPresetQuery(preset),
          ['prs', 'my-prs', 'review'].includes(preset) ? 'prs' : 'issues') : query
        const size = more ? previous.size : Math.min(PAGE_SIZE, Math.max(10, Math.floor(100 / repositories.size)))
        const failures = []
        const next = new Map()
        await mapWithConcurrency([...repositories.values()], 4, async (repository) => {
          if (serial !== listing) return
          const { id, title, page } = repository
          const repo = `id:${id}`
          try {
            const result = provider === 'github'
              ? await read(githubWorkItemSearchRead, client, { repo, limit: size, page, query: applied })
              : await read(gitlabWorkItemSearchRead, client, { repo, perPage: size, page, query: applied, state })
            const issueError = result.errors?.issues?.message
            if (result.error?.message || (!result.items.length && typeof issueError === 'string')) {
              throw new Error(result.error?.message || issueError)
            }
            let added = 0
            for (const row of result.items) {
              if (!Number.isSafeInteger(row.number) || row.number < 1 || typeof row.title !== 'string' ||
                !['issue', provider === 'github' ? 'pr' : 'mr'].includes(row.type)) continue
              const parsed = provider === 'github' && row.url ? resolveGitHubWorkItemTarget(row) : null
              const target = parsed && matchesGitHubWorkItemTarget(row, parsed) ? parsed : null
              const identity = target ? githubWorkItemTargetKey(target) : row.url || row.id || `${row.type}:${row.number}`
              const key = JSON.stringify([provider, id, identity])
              if (rows.has(key)) continue
              add(row, { id: key, number: row.number, title: row.title, kind: row.type, url: row.url ?? '',
                detail: [title, `#${row.number}`, row.state, ...row.labels].filter(Boolean).join(' · '), workspaceId: '', repoId: id, provider }, target)
              added += 1
            }
            if (result.items.length >= size && added) next.set(id, { ...repository, page: page + 1 })
          } catch (error) {
            failures.push(error)
            next.set(id, repository)
          }
        })
        if (failures.length === repositories.size) throw failures[0]
        if (failures.length) notice = `${failures.length} 个仓库未能加载。`
        nextPage = { provider, repoId, repositories: next, size, state, query: applied, generation: client.getGeneration(), hasMore: next.size > 0 }
      }
      assertCurrent()
      if (serial !== listing) throw new Error('任务列表已切换。')
      sources = rows
      pageState = nextPage
      const entries = [...rows.values()]
      if (nextPage && !repoId) entries.sort((a, b) => taskTime(b.source.updatedAt) - taskTime(a.source.updatedAt))
      return { rows: entries.map(({ row }) => row), notice, hasMore: nextPage?.hasMore === true }
    },
    async jiraSites() {
      const assertCurrent = current()
      const result = await readJiraConnection(client)
      assertCurrent()
      if (!result.connected) throw new Error(result.credentialError || result.unavailableReason || '请在桌面 Orca 连接 Jira。')
      return { sites: [{ id: 'all', title: '所有站点', detail: '' },
        ...result.sites.map((site) => ({ id: site.id, title: jiraSiteLabel(site), detail: '' }))], selected: result.selection ?? 'all' }
    },
    async linearWorkspaces() {
      const assertCurrent = current()
      const result = await read(linearAccountStatusRead, client, undefined)
      assertCurrent()
      if (result.connected !== true) throw new Error('请先在桌面 Orca 连接 Linear。')
      const sites = [{ id: 'all', title: '所有工作区', detail: '' }, ...(result.workspaces ?? []).map((row) => ({
        id: row.id, title: row.organizationName || row.displayName || row.id, detail: ''
      }))]
      const preferred = result.selectedWorkspaceId ?? result.activeWorkspaceId ?? sites[1]?.id
      return { sites, selected: sites.some((row) => row.id === preferred) ? preferred : 'all' }
    },
    async linearTeams(workspaceId) {
      const assertCurrent = current()
      const rows = await read(linearWorkspaceTeamListRead, client, { workspaceId })
      assertCurrent()
      return rows.map((row) => ({ id: row.id, title: row.name, detail: row.workspaceName ?? '' }))
    },
    taskDetail,
    taskWorkspace(task) {
      const entry = selected(task)
      if (!entry.verified || task.kind === 'link' || !/^https?:\/\//i.test(task.url)) throw new Error('请先确认任务详情。')
      const source = { ...entry.source, ...entry.linearDetail, provider: task.provider, type: task.kind, title: task.title,
        url: task.url, number: task.number, repoId: task.repoId || undefined, linearIdentifier: entry.source.identifier,
        linearWorkspaceId: entry.source.workspaceId, jiraIdentifier: entry.source.key }
      const check = () => { if (selected(task) !== entry) throw new Error('任务已变更，请重新打开。') }
      return openWorkspaceCreation(client, { row: task, source, check })
    },
    linearChild(task, childId) {
      const entry = selected(task)
      const child = entry.linearDetail?.subIssues?.find((row) => row.id === childId && row.id !== entry.source.id)
      if (task.provider !== 'linear' || !child || !entry.verified) throw new Error('请重新载入 Linear 子任务。')
      const source = { ...child, workspaceId: entry.source.workspaceId }
      const row = { id: JSON.stringify([source.workspaceId, child.id]), title: child.title, detail: child.identifier,
        provider: 'linear', repoId: '', number: 0, kind: 'issue', workspaceId: source.workspaceId ?? '', url: child.url }
      sources.set(row.id, { source, row, generation: entry.generation })
      return row
    },
    async taskTeams() {
      const assertCurrent = current()
      const result = await read(linearComposerTeamListRead, client, {})
      assertCurrent()
      if (!result.accepted) throw new Error('无法读取 Linear 团队。')
      teamGeneration = client.getGeneration?.()
      teams = new Map(result.value.map((team) => [JSON.stringify([team.workspaceId, team.id]), team]))
      return [...teams].map(([id, team]) => ({ id, title: team.name, detail: team.workspaceName ?? '' }))
    },
    createTask(provider, repoId, teamKey, title, body) {
      const beforeSend = current()
      beforeSend()
      title = title.trim()
      if (!title) throw new Error('请输入任务标题。')
      const options = { timeoutMs: 30000, failWhenDisconnected: true, beforeSend }
      if (provider === 'linear') {
        const team = teams.get(teamKey)
        if (!team || teamGeneration !== client.getGeneration?.()) throw new Error('请重新选择 Linear 团队。')
        return deliver(() => read(linearIssueCreate, client, { teamId: team.id, workspaceId: team.workspaceId,
          title, description: body.trim() || undefined }, options))
      }
      if (!repoId || !['github', 'gitlab'].includes(provider)) throw new Error('请选择项目。')
      return deliver(() => read(provider === 'github' ? githubIssueCreate : gitlabIssueCreate, client,
        { repo: `id:${repoId}`, title, body }, options))
    },
    changeTask(task, action, value, body) {
      const entry = selected(task)
      const assertCurrent = current()
      const beforeSend = () => {
        assertCurrent()
        if (selected(task) !== entry) throw new Error('任务已切换，请重新打开。')
      }
      beforeSend()
      if (!entry.verified) throw new Error('未确认任务来源。')
      if (!['comment', 'state', 'subtask', 'merge'].includes(action)) throw new Error('无法执行此任务操作。')
      if (action === 'state' && !entry.states?.some((row) => row.id === value)) throw new Error('选定的任务状态已变更，请刷新。')
      const options = { timeoutMs: 30000, failWhenDisconnected: true, beforeSend }
      if (action === 'merge') {
        if (!entry.canMerge || !['merge', 'squash', 'rebase'].includes(value)) throw new Error('当前合并请求不支持这项操作。')
        return deliver(async () => {
          const result = task.provider === 'github' ? await read(githubPullRequestMerge, client, {
            repo: `id:${task.repoId}`, prNumber: task.number, prRepo: entry.target.repository,
            expectedHeadSha: entry.reviewHead, method: value
          }, { ...options, timeoutMs: 60000 }) : await read(gitlabMergeRequestMerge, client, {
            repo: `id:${task.repoId}`, iid: task.number, projectRef: entry.source.projectRef, method: value
          }, { ...options, timeoutMs: 60000 })
          if (result.ok !== false) entry.canMerge = false
          return result
        })
      }
      const title = value.trim()
      if ((action === 'subtask' && !title) || (action === 'comment' && !body.trim())) throw new Error('请填写要保存的内容。')
      const { source, target } = entry
      if (task.provider === 'linear') {
        const workspaceId = source.workspaceId
        if (action === 'subtask') return deliver(async () => {
          if (!entry.linearDetail) throw new Error('请重新载入父任务。')
          const result = await read(linearIssueCreate, client, { workspaceId, parentIssueId: source.id, title,
            teamId: entry.linearDetail.team.id, projectId: entry.linearDetail.project?.id ?? null }, options)
          if (result.ok !== false && (!result.id || !result.identifier)) throw new Error('Linear 未确认创建结果。')
          return result
        })
        if (action === 'comment') return deliver(() => read(linearIssueCommentWrite, client, { issueId: source.id, workspaceId, body: body.trim() }, options))
        return deliver(() => read(linearIssueUpdate, client, { id: source.id, workspaceId, updates: { stateId: value } }, options))
      }
      if (action === 'subtask') throw new Error('此来源不支持新建子任务。')
      const repo = `id:${task.repoId}`
      const number = task.number
      const updates = { state: value }
      if (task.provider === 'gitlab') {
        const scope = { repo, projectRef: source.projectRef }
        if (task.kind === 'mr') {
          if (action === 'comment') return deliver(() => read(gitlabMergeRequestCommentWrite, client, { ...scope, iid: number, body: body.trim() }, options))
          return deliver(() => read(gitlabMergeRequestStateUpdate, client, { ...scope, iid: number, state: value }, options))
        }
        if (action === 'comment') return deliver(() => read(gitlabIssueCommentWrite, client, { ...scope, number, body: body.trim() }, options))
        return deliver(() => read(gitlabIssueUpdate, client, { ...scope, number, updates }, options))
      }
      if (action === 'comment') return deliver(() => read(githubIssueCommentWrite, client,
        { repo, number, type: task.kind, prRepo: target.repository, body: body.trim() }, options))
      if (task.kind === 'pr') return deliver(() => read(githubPullRequestStateUpdate, client,
        { repo, prNumber: number, prRepo: target.repository, updates }, options))
      const params = { repo, number, updates }
      return deliver(async () => githubIssueUpdate.interpret(await withGitHubTargetOperation({ client, params, ownerRepo: target.repository,
        issueTarget: target, send: (port, exact, scoped) => githubIssueUpdate.request(port, { ...params, ...exact },
          { ...scoped, beforeSend: () => { beforeSend(); scoped.beforeSend?.() } }) })))
    }
  }
}
