import { githubProjectListRead, githubProjectRefResolve, githubProjectViewListRead, githubProjectViewTableRead,
  githubProjectRowDetailRead, githubProjectCommentWrite, githubProjectIssueUpdate, githubProjectPullRequestUpdate,
  githubProjectRepoSlugRead } from 'orca-upstream/mobile/src/tasks/project-board/mobile-task-project-board-operations'
import { parseGitHubProjectInput } from 'orca-upstream/mobile/src/tasks/project-board/github-project-reference'
import { editableProjectFields, normalizeProjectTableForMobileSort, projectFieldDisplayLabel } from 'orca-upstream/mobile/src/tasks/project-board/mobile-tasks-project-fields'
import { githubProjectHost, githubProjectIdentityKey } from 'orca-upstream/src/shared/github/projects/project-identity'
import { groupRows, sortRows } from 'orca-upstream/src/shared/github/projects/project-group-sort'
import { mapWithConcurrency, splitRepositorySlug } from 'orca-upstream/mobile/src/tasks/item-detail/mobile-tasks-item-mapping'
import { listHostRepos } from 'orca-upstream/mobile/src/worktree/repositories/server-repos'
import { isHostedTaskRepo } from 'orca-upstream/mobile/src/tasks/repositories/hosted-repo-selection'
import { findRepoForGitHubProjectRepository } from 'orca-upstream/mobile/src/tasks/project-board/github-project-repo-match'
import { matchesGitHubWorkItemTarget } from 'orca-upstream/src/shared/github/work-items/work-item-target'
import { githubPullRequestMerge } from 'orca-upstream/mobile/src/tasks/item-detail/mobile-task-item-state-operations'
import { openWorkspaceCreation } from './workspace-creation.js'
import { getPRCommentGroupId, groupPRComments } from 'orca-upstream/src/shared/source-control/review-comments/pr-comment-groups'
import { isRpcDeliveryUnknown } from 'orca-upstream/mobile/src/transport/rpc/rpc-delivery-ambiguity'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'

async function read(operation, client, params, options, requireOk = true) {
  const result = operation.interpret(await operation.request(client, params, options))
  if (result.ok === false || (requireOk && result.ok !== true)) {
    throw new Error((typeof result.error === 'string' ? result.error : result.error?.message) || 'GitHub 未完成这项操作。')
  }
  return result
}

function displayField(row, field) {
  const label = projectFieldDisplayLabel(translate, row, field)
  return label === 'Empty' ? '' : label
}

function projectOption(project) {
  return { ...project, host: githubProjectHost(project.host), id: githubProjectIdentityKey(project),
    title: project.title || `${project.owner}/${project.number}`, detail: `${project.owner} · #${project.number}` }
}

function discussionComment(comment) {
  const line = Number.isSafeInteger(comment.line) ? `:${comment.line}` : ''
  const location = comment.path ? `${comment.path}${line}` : ''
  const source = comment.path || comment.threadId ? (comment.isResolved ? '已解决的评审' : '评审') : '留言'
  const date = comment.createdAt && Number.isFinite(Date.parse(comment.createdAt))
    ? new Date(comment.createdAt).toLocaleDateString() : ''
  return { id: String(comment.id), title: comment.author || '评论', detail: comment.body,
    source: [source, location].filter(Boolean).join(' · '), date }
}

function projectTarget(table, row) {
  const slug = splitRepositorySlug(row.content.repository)
  const type = row.itemType === 'ISSUE' ? 'issue' : row.itemType === 'PULL_REQUEST' ? 'pr' : ''
  const number = row.content.number
  return slug && type && Number.isSafeInteger(number) && number > 0 ? { repository: { ...slug, host: table.host }, type, number } : null
}

export function openTaskProjects(client) {
  let snapshot
  let request = 0
  const scope = (project) => ({ owner: project.owner, host: githubProjectHost(project.host),
    ownerType: project.ownerType, projectNumber: project.number })
  function selected(rowId) {
    const table = snapshot
    const row = table?.rows.get(rowId)
    if (!row || table.generation !== client.getGeneration() || client.getState() !== 'connected') {
      throw new Error('请重新加载项目视图。')
    }
    return { table, row }
  }
  async function projectRepo(table, row, check) {
    const repos = (await listHostRepos(client) ?? []).filter((repo) => isHostedTaskRepo(repo) && typeof repo.path === 'string')
    check()
    const identities = await mapWithConcurrency(repos, 4, async (repo) => {
      try {
        const repository = githubProjectRepoSlugRead.interpret(await githubProjectRepoSlugRead.request(client,
          { repo: `id:${repo.id}` }, { timeoutMs: 10000, failWhenDisconnected: true, beforeSend: check }))
        return [repo.id, { path: repo.path, repository }]
      } catch { return [repo.id, { path: repo.path, repository: null }] }
    })
    check()
    const byId = Object.fromEntries(identities)
    const repo = findRepoForGitHubProjectRepository(row.content.repository,
      repos.filter((entry) => byId[entry.id]?.repository), byId, table.host)
    return repo
  }
  const isOpenPr = (target, row) => target?.type === 'pr' && !['CLOSED', 'MERGED'].includes(row.content.state)
  return {
    async list() {
      const result = await read(githubProjectListRead, client, {})
      return { projects: result.projects.filter((project) => project.owner && Number.isSafeInteger(project.number) && project.number > 0)
        .map(projectOption), notice: (result.partialFailures ?? []).map((entry) => [entry.owner, entry.message].filter(Boolean).join(' · ')).join('\n') }
    },
    async resolve(input) {
      const parsed = parseGitHubProjectInput(input)
      if (!parsed) throw new Error('请填写 GitHub 项目链接或 owner/编号。')
      const result = await read(githubProjectRefResolve, client, { input: input.trim(), host: githubProjectHost(parsed.host) })
      return { project: projectOption({ ...result, host: result.host ?? parsed.host }), viewNumber: result.viewNumber ?? parsed.viewNumber ?? 0 }
    },
    async views(project) {
      const result = await read(githubProjectViewListRead, client, scope(project))
      return result.views.map((view) => ({ id: view.id, title: view.name ?? view.id, number: view.number ?? 0, supported: view.layout === 'TABLE_LAYOUT' }))
    },
    async table(project, view, query) {
      const serial = ++request
      snapshot = undefined
      const generation = client.getGeneration()
      const result = await read(githubProjectViewTableRead, client, { ...scope(project), viewId: view,
        ...(query !== undefined ? { queryOverride: query } : {}) }, { timeoutMs: 60000 })
      const data = result.data
      if (serial !== request || generation !== client.getGeneration() || client.getState() !== 'connected') throw new Error('项目视图已切换。')
      if (data.selectedView.id !== view || data.selectedView.layout !== 'TABLE_LAYOUT' || !data.project.id || !Array.isArray(data.rows)) {
        throw new Error('桌面未返回所选项目的表格视图。')
      }
      const rows = data.rows.filter((row) => typeof row.content?.title === 'string')
        .map((row) => ({ ...row, content: { ...row.content, labels: row.content.labels ?? [], assignees: row.content.assignees ?? [] } }))
      const sorted = normalizeProjectTableForMobileSort(data, rows, null)
      const fields = editableProjectFields(data)
      snapshot = { generation, host: scope(project).host, rows: new Map(rows.map((row) => [row.id, row])),
        details: new Map() }
      return { query: query ?? data.selectedView.filter ?? '', url: data.project.url || '', sections:
        groupRows(sorted, sortRows(sorted, sorted.rows)).map((group) => ({ id: group.key, title: group.label,
          rows: group.rows.map((row) => ({ id: row.id, title: row.content.title,
            detail: [row.content.repository, row.content.number ? `#${row.content.number}` : '', row.content.state,
              ...fields.map((field) => displayField(row, field))].filter(Boolean).join(' · ') })) })) }
    },
    async detail(rowId) {
      const { table, row } = selected(rowId)
      const load = {}
      table.details.set(rowId, load)
      const check = () => {
        if (selected(rowId).table !== table || table.details.get(rowId) !== load) throw new Error('条目已变更，请刷新。')
      }
      const target = projectTarget(table, row)
      const detail = target ? (await read(githubProjectRowDetailRead, client,
        { ...target.repository, number: target.number, type: target.type }, { timeoutMs: 30000 })).details : null
      check()
      if (detail?.item && target && !matchesGitHubWorkItemTarget(detail.item, target)) throw new Error('GitHub 返回了另一个条目。')
      const showMerge = isOpenPr(target, row)
      const repo = showMerge ? await projectRepo(table, row, check) : null
      check()
      load.detail = detail
      load.mergeRepoId = repo?.id
      const comments = detail?.comments ?? []
      return { title: row.content.title, body: detail?.body ?? row.content.body ?? '', url: row.content.url ?? '',
        canComment: Boolean(detail), commentCount: comments.length,
        discussion: groupPRComments(comments).map((group) => {
          const root = group.kind === 'thread' ? group.root : group.comment
          return { id: getPRCommentGroupId(group), root: discussionComment(root), resolved: root.isResolved === true,
            replies: group.kind === 'thread' ? group.replies.map(discussionComment) : [] }
        }),
        canStartWorkspace: !!target && matchesGitHubWorkItemTarget({ ...target, url: row.content.url, apiHost: table.host }, target),
        stateAction: !target || row.content.state === 'MERGED' ? '' : row.content.state === 'CLOSED' ? 'open' : 'closed',
        showMerge, canMerge: showMerge && !!repo }
    },
    async state(rowId, state) {
      const { table, row } = selected(rowId)
      const target = projectTarget(table, row)
      const expected = row.content.state
      if (!target || expected === 'MERGED' || state !== (expected === 'CLOSED' ? 'open' : 'closed')) {
        throw new Error('此条目的状态已变更，请刷新。')
      }
      const beforeSend = () => {
        if (selected(rowId).table !== table || row.content.state !== expected) throw new Error('条目已变更，请刷新。')
      }
      const operation = target.type === 'issue' ? githubProjectIssueUpdate : githubProjectPullRequestUpdate
      try {
        await read(operation, client, { ...target.repository, number: target.number, updates: { state } },
          { timeoutMs: 30000, failWhenDisconnected: true, beforeSend }, false)
        row.content.state = state === 'closed' ? 'CLOSED' : 'OPEN'
        return ''
      } catch (error) {
        if (isRpcDeliveryUnknown(error)) return 'GitHub 未确认状态更新，请刷新项目视图后核对。'
        throw error
      } finally { table.details.delete(rowId) }
    },
    async merge(rowId, method) {
      const { table, row } = selected(rowId)
      const target = projectTarget(table, row)
      const loaded = table.details.get(rowId)
      if (!isOpenPr(target, row) || !loaded?.mergeRepoId || !['merge', 'squash', 'rebase'].includes(method)) {
        throw new Error('请核对这条 PR 及其所属仓库。')
      }
      const check = () => {
        if (selected(rowId).table !== table || table.details.get(rowId) !== loaded || !isOpenPr(target, row)) {
          throw new Error('PR 内容已变更，请刷新。')
        }
      }
      const repo = await projectRepo(table, row, check)
      if (repo?.id !== loaded.mergeRepoId) throw new Error('PR 所属仓库已变更，请刷新。')
      try {
        await read(githubPullRequestMerge, client, { repo: `id:${repo.id}`, prNumber: target.number,
          prRepo: target.repository, method, expectedHeadSha: loaded.detail?.headSha },
        { timeoutMs: 60000, failWhenDisconnected: true, beforeSend: check }, false)
        row.content.state = 'MERGED'
        return ''
      } catch (error) {
        if (isRpcDeliveryUnknown(error)) return 'GitHub 未确认合并结果，请刷新后核对。'
        throw error
      } finally { if (table.details.get(rowId) === loaded) table.details.delete(rowId) }
    },
    async workspace(rowId) {
      const { table, row } = selected(rowId)
      const check = () => { if (selected(rowId).table !== table) throw new Error('项目视图已切换。') }
      const target = projectTarget(table, row)
      const url = row.content.url
      if (!target || !matchesGitHubWorkItemTarget({ ...target, url, apiHost: table.host }, target)) throw new Error('此项目条目没有可用的工作区起点。')
      const repo = await projectRepo(table, row, check)
      if (!repo) throw new Error('请先在电脑 Orca 添加此条目的仓库。')
      const { type, number, repository } = target
      const task = { id: `github-project:${row.id}`, title: row.content.title, detail: `${row.content.repository} #${number}`,
        provider: 'github', kind: type, number, repoId: repo.id, workspaceId: '', url }
      return openWorkspaceCreation(client, { row: task, check, source: { ...task, type, apiHost: table.host,
        ...(type === 'pr' ? { prRepo: repository } : {}) } })
    },
    async comment(rowId, text) {
      const { table, row } = selected(rowId)
      const target = projectTarget(table, row)
      const loaded = table.details.get(rowId)
      if (!target || !loaded?.detail) throw new Error('请重新载入此条目的讨论。')
      const body = text.trim()
      if (!body) throw new Error('请输入评论。')
      const beforeSend = () => {
        if (selected(rowId).table !== table || table.details.get(rowId) !== loaded) throw new Error('讨论已变更，请刷新。')
      }
      try {
        await read(githubProjectCommentWrite, client, { ...target.repository, number: target.number, body },
          { timeoutMs: 30000, failWhenDisconnected: true, beforeSend })
        return ''
      } catch (error) {
        if (isRpcDeliveryUnknown(error)) return 'GitHub 未确认评论操作，请核对刷新后的详情。'
        throw error
      }
    }
  }
}
