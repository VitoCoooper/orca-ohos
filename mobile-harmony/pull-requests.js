import { gitStatusHostPayloadRead } from 'orca-upstream/mobile/src/source-control/git/mobile-git-read-operations'
import { loadPrBranchReview } from 'orca-upstream/mobile/src/source-control/review/pull-request/mobile-pr-sidebar-state'
import { presentPrMerge } from 'orca-upstream/mobile/src/source-control/review/pull-request/actions/pr-actions-state'
import { buildReplyParams, canAddRootComment, canEditComment } from 'orca-upstream/mobile/src/source-control/review/pull-request/comments/pr-comment-actions'
import { presentCheckDetail } from 'orca-upstream/mobile/src/source-control/review/pull-request/checks/pr-check-detail-content'
import { clearMobileWorktreeReviewLink, fetchWorktreeGitHubPRLink, linkMobilePr, unlinkMobilePr } from 'orca-upstream/mobile/src/source-control/review/creation/mobile-pr-link'
import { fetchAssignableUsers, fetchHostedReviewForBranch, fetchPRForBranch, fetchPRChecks,
  fetchPRCheckDetails, fetchWorkItemDetails } from 'orca-upstream/mobile/src/source-control/review/github-operations/github-pr-rpc'
import { fetchMarkPRDraft, fetchMarkPRReadyForReview } from 'orca-upstream/mobile/src/source-control/review/github-operations/github-pr-draft-mutations'
import { fetchAddIssueComment, fetchAddPRReviewCommentReply, fetchDeleteIssueComment, fetchMergePR,
  fetchRemovePRReviewers, fetchRequestPRReviewers, fetchRerunPRChecks, fetchResolveReviewThread, fetchSetPRAutoMerge,
  fetchUpdateIssueComment, fetchUpdatePRBody, fetchUpdatePRState, fetchUpdatePRTitle } from 'orca-upstream/mobile/src/source-control/review/github-operations/github-pr-mutations'
import { fetchAddPRReviewComment, fetchSetPRFileViewed } from 'orca-upstream/mobile/src/source-control/review/github-operations/github-pr-review-line-mutations'
import { githubPrCommentsRead } from 'orca-upstream/mobile/src/source-control/review/github-operations/github-pr-read-operations'
import { githubPrRequestParams } from 'orca-upstream/mobile/src/source-control/review/github-operations/github-pr-repo-slug'
import { githubPullRequestFileContentsRead } from 'orca-upstream/mobile/src/tasks/item-detail/mobile-task-item-state-operations'
import { buildMobileDiffLines } from 'orca-upstream/mobile/src/source-control/review/diff-state/mobile-diff-lines'
import { githubWorkItemTargetKey, matchesGitHubWorkItemTarget, resolveGitHubWorkItemTarget } from 'orca-upstream/src/shared/github/work-items/work-item-target'
import { groupPRComments } from 'orca-upstream/src/shared/source-control/review-comments/pr-comment-groups'
import { isRpcDeliveryUnknown } from 'orca-upstream/mobile/src/transport/rpc/rpc-delivery-ambiguity'
import { isLogicalClientCutoverError } from 'orca-upstream/mobile/src/transport/connection/logical-client-cutover-error'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'

const value = (outcome) => {
  if (!outcome.ok) throw new Error(outcome.error)
  return outcome.result
}
const stateNames = { open: '开启', draft: '草稿', merged: '已合并', closed: '已关闭' }
const mergeMethods = [{ id: 'merge', title: '创建合并提交' }, { id: 'squash', title: '压缩合并' }, { id: 'rebase', title: '变基合并' }]

export function openPullRequest(client, worktreeId) {
  let active
  let revision = 0
  let previous
  let disposed = false

  async function load(refresh = false) {
    if (disposed) throw new Error('PR 页面已关闭。')
    active = undefined
    const token = ++revision
    const generation = client.getGeneration?.()
    const status = gitStatusHostPayloadRead.interpret(await gitStatusHostPayloadRead.request(client, { worktree: `id:${worktreeId}` }))
    if (status.readError) throw new Error(status.readError)
    const branch = status.branch?.replace(/^refs\/heads\//, '') ?? ''
    if (!branch || branch === 'HEAD') throw new Error('当前工作区没有可查看 PR 的分支。')
    const read = await loadPrBranchReview({
      fetchForBranch: (id, args) => fetchHostedReviewForBranch(client, id, args),
      fetchWorktreeGitHubPRLink: (id) => fetchWorktreeGitHubPRLink(client, id),
      clearWorktreeReviewLink: (id, shouldApply) => clearMobileWorktreeReviewLink(client, id, shouldApply),
      fetchPRForBranch: (id, args) => fetchPRForBranch(client, id, args)
    }, { worktreeId, branch, headSha: status.head, refresh, previous: previous?.branch === branch ? previous.read : undefined })
    let result = { token, branch, review: null }
    let context = { token, generation, branch }
    if (read.kind === 'found') {
      const pr = read.pr
      const target = resolveGitHubWorkItemTarget({ ...pr, type: 'pr' })
      if (!target || !matchesGitHubWorkItemTarget({ ...pr, type: 'pr' }, target)) throw new Error('无法确认 PR 属于哪个仓库。')
      const params = { prNumber: pr.number, prRepo: target.repository, headSha: pr.headSha, refresh }
      const [detailResult, checksResult] = await Promise.all([
        fetchWorkItemDetails(client, worktreeId, params), fetchPRChecks(client, worktreeId, params)
      ])
      const details = detailResult.ok ? detailResult.result : null
      const checks = checksResult.ok ? checksResult.result : []
      const headMatches = !details?.headSha || !pr.headSha || details.headSha === pr.headSha
      const methods = mergeMethods.filter(({ id }) => !pr.mergeMethodSettings || pr.mergeMethodSettings.allowedMethods[id])
      const merge = presentPrMerge(pr, pr.mergeMethodSettings?.defaultMethod ?? 'merge', translate)
      context = { ...context, pr, target, details, checks, headMatches, methods, merge }
      result.review = {
        number: pr.number, title: pr.title, state: pr.state, stateLabel: stateNames[pr.state], url: pr.url,
        repo: [target.repository.host, `${target.repository.owner}/${target.repository.repo}`].filter(Boolean).join(' · '),
        refs: [pr.headRefName || branch, pr.baseRefName || details?.item.baseRefName].filter(Boolean).join(' → '),
        linked: read.linkedPRNumber === pr.number, body: details?.body ?? '', hasDetails: details !== null,
        detailsError: detailResult.ok ? (headMatches ? '' : 'PR 分支已更新，请刷新后再评审文件。') : detailResult.error,
        checksError: checksResult.ok ? '' : checksResult.error,
        comments: groupPRComments(details?.comments ?? []).map((group) => {
          const root = group.kind === 'thread' ? group.root : group.comment
          return { id: root.id, author: root.author, body: root.body, time: root.createdAt, path: root.path ?? '',
            line: root.line ?? 0, thread: root.threadId ?? '', resolved: root.isResolved === true, outdated: root.isOutdated === true,
            editable: root.viewerDidAuthor === true && canEditComment(root, target.repository),
            replies: (group.kind === 'thread' ? group.replies : []).map(({ id, author, body }) => ({ id: String(id), title: author, detail: body })) }
        }),
        checks: checks.map((check, index) => ({ id: String(index), title: check.name,
          detail: check.conclusion ?? check.status, url: check.url ?? '' })),
        files: (headMatches ? details?.files ?? [] : []).map((file) => ({ path: file.path, status: file.status,
          added: file.additions, removed: file.deletions, viewed: file.viewerViewedState ?? '', canView: !!details.pullRequestId && !!file.viewerViewedState })),
        filesError: details?.filesUnavailable ? '桌面未能读取 PR 文件。' : '',
        reviewers: (details?.item.reviewRequests ?? []).map(({ login, name }) => ({ id: login, title: login, detail: name ?? '' })),
        reviews: (details?.item.latestReviews ?? []).map(({ login, state }) => ({ id: login, title: login, detail: state ?? '' })),
        mergeMethods: methods.map((method) => ({ ...method, detail: '' })), mergeHint: merge.hint ?? '',
        canMerge: merge.enabled && !!pr.headSha && headMatches, canAutoMerge: merge.showAutoMerge,
        autoMerge: pr.autoMergeEnabled === true, canComment: canAddRootComment(pr.state)
      }
    }
    if (disposed || revision !== token || client.getGeneration?.() !== generation) throw new Error('PR 页面或连接已变更，请刷新。')
    previous = { branch, read }
    active = context
    return result
  }

  function current(token, needsReview = true) {
    if (disposed || active?.token !== token || client.getGeneration?.() !== active.generation || client.getState() !== 'connected') {
      throw new Error('PR 页面或连接已变更，请刷新。')
    }
    if (needsReview && !active.target) throw new Error('当前分支没有已确认的 PR。')
    return active
  }

  return {
    load,
    dispose() { disposed = true; active = undefined },
    async file(token, path) {
      const { pr, target, details, headMatches } = current(token)
      const file = details?.files?.find((row) => row.path === path)
      if (!file || !headMatches) throw new Error('PR 文件已变更，请刷新。')
      if (file.isBinary) return { lines: [], message: '这是二进制文件。' }
      if (!details.headSha || !details.baseSha) throw new Error('桌面没有返回完整的 PR 提交信息。')
      const params = githubPrRequestParams('github.prFileContents', worktreeId, {
        prNumber: pr.number, path, oldPath: file.oldPath, status: file.status, headSha: details.headSha, baseSha: details.baseSha
      }, { prRepo: target.repository })
      const contents = githubPullRequestFileContentsRead.interpret(await githubPullRequestFileContentsRead.request(client, params, { timeoutMs: 30000 }))
      if (contents.originalTooLarge || contents.modifiedTooLarge) return { lines: [], message: '文件过大，不能在手机上预览差异。' }
      if (contents.originalIsBinary || contents.modifiedIsBinary) return { lines: [], message: '这是二进制文件。' }
      const allowed = new Set(file.reviewCommentLineNumbers)
      const { lines } = buildMobileDiffLines(contents.original, contents.modified)
      return { lines: lines.map((line) => ({ text: line.text, kind: line.kind, oldLine: line.oldLineNumber ?? 0,
        newLine: line.newLineNumber ?? 0, commentable: !!details.headSha && canAddRootComment(pr.state) && allowed.has(line.newLineNumber) })), message: '' }
    },
    async check(token, key) {
      const { checks, target } = current(token)
      const check = checks[Number(key)]
      if (!check) throw new Error('找不到这个检查。')
      const info = value(await fetchPRCheckDetails(client, worktreeId, { ...check, checkName: check.name, prRepo: target.repository }))
      if (!info) return '桌面没有返回检查详情。'
      const content = presentCheckDetail(info, translate)
      return [...content.summaryLines, info.text, ...content.annotations.map((row) => `${row.locator} ${row.title ?? ''}\n${row.message}`),
        ...content.jobs.map((job) => `${job.name} · ${job.state}\n${job.failedSteps.map((step) => `${step.name} · ${step.state}`).join('\n')}\n${job.logTail ?? ''}`),
        content.annotationsTruncated || content.jobsTruncated ? '部分检查详情已省略。' : ''].filter(Boolean).join('\n\n')
    },
    async people(token) {
      const { target } = current(token)
      return value(await fetchAssignableUsers(client, worktreeId, target.repository))
        .map(({ login, name }) => ({ id: login, title: login, detail: name ?? '' }))
    },
    async write(token, input) {
      const action = input.action
      const state = current(token, action !== 'link')
      const { pr, target, details } = state
      let lost = false
      const port = { sendRequest(method, params, options) {
        return client.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend: () => {
          current(token, action !== 'link')
          options?.beforeSend?.()
        } }).catch((error) => {
          lost = isRpcDeliveryUnknown(error) || isLogicalClientCutoverError(error)
          throw error
        })
      } }
      const args = { prRepo: target?.repository, prNumber: pr?.number, headSha: pr?.headSha }
      const body = (input.text ?? '').trim()
      const comment = details?.comments.find((row) => row.id === input.commentId)
      const file = details?.files?.find((row) => row.path === input.path)
      const method = state.methods?.some((row) => row.id === input.method) ? input.method : undefined
      let result
      switch (action) {
        case 'link': {
          const number = Number(body)
          if (!/^\d+$/.test(body) || !Number.isSafeInteger(number) || number < 1) throw new Error('请输入正整数 PR 编号。')
          result = await linkMobilePr(port, worktreeId, number)
          break
        }
        case 'unlink': result = await unlinkMobilePr(port, worktreeId, pr.number); break
        case 'merge':
          if (!method || !state.merge.enabled || !pr.headSha || !state.headMatches) throw new Error('当前 PR 无法使用这个合并方式。')
          result = await fetchMergePR(port, worktreeId, { ...args, method, expectedHeadSha: pr.headSha })
          break
        case 'auto':
          if (!state.merge.showAutoMerge || (!pr.autoMergeEnabled && !method)) throw new Error('当前 PR 无法使用这个自动合并方式。')
          result = await fetchSetPRAutoMerge(port, worktreeId, { ...args, method, enabled: !pr.autoMergeEnabled }); break
        case 'close': case 'reopen':
          result = await fetchUpdatePRState(port, worktreeId, { ...args, state: action === 'close' ? 'closed' : 'open' }); break
        case 'ready': result = await fetchMarkPRReadyForReview(port, worktreeId, args); break
        case 'draft': result = await fetchMarkPRDraft(port, worktreeId, args); break
        case 'rerun': case 'rerun-failed':
          result = await fetchRerunPRChecks(port, worktreeId, { ...args, failedOnly: action === 'rerun-failed' }); break
        case 'title':
          if (!body) throw new Error('请输入标题。')
          result = await fetchUpdatePRTitle(port, worktreeId, { ...args, title: body }); break
        case 'body': result = await fetchUpdatePRBody(port, worktreeId, { ...args, body: input.text ?? '' }); break
        case 'request': case 'remove-reviewer':
          if (!body) throw new Error('请选择审阅者。')
          result = await (action === 'request' ? fetchRequestPRReviewers : fetchRemovePRReviewers)(port, worktreeId, { ...args, reviewers: [body] }); break
        case 'comment':
          if (!body || !canAddRootComment(pr.state)) throw new Error('当前无法添加这条评论。')
          result = await fetchAddIssueComment(port, worktreeId, { ...args, body }); break
        case 'reply':
          if (!body || !comment?.threadId) throw new Error('找不到要回复的评审线程。')
          result = await fetchAddPRReviewCommentReply(port, worktreeId, { ...buildReplyParams(pr.number, comment, body), prRepo: args.prRepo }); break
        case 'resolve':
          if (!comment?.threadId) throw new Error('找不到这个评审线程。')
          result = await fetchResolveReviewThread(port, worktreeId, { ...args, threadId: comment.threadId, resolve: !comment.isResolved }); break
        case 'edit-comment': case 'delete-comment':
          if (!comment?.viewerDidAuthor || !canEditComment(comment, args.prRepo) || (action === 'edit-comment' && !body)) throw new Error('无法修改这条评论。')
          result = await (action === 'edit-comment' ? fetchUpdateIssueComment : fetchDeleteIssueComment)(port, { ...args.prRepo, commentId: comment.id, body }); break
        case 'viewed':
          if (!file?.viewerViewedState || !details.pullRequestId || !state.headMatches) throw new Error('无法更新这个文件的已看状态。')
          result = await fetchSetPRFileViewed(port, worktreeId, { ...args, pullRequestId: details.pullRequestId,
            path: file.path, viewed: file.viewerViewedState !== 'VIEWED' }); break
        case 'line': {
          const lines = new Set(file?.reviewCommentLineNumbers)
          const line = input.line
          const startLine = input.startLine ?? line
          if (!body || !canAddRootComment(pr.state) || !details?.headSha || !state.headMatches ||
            !Number.isSafeInteger(line) || !Number.isSafeInteger(startLine) || startLine > line || line - startLine >= lines.size) {
            throw new Error('只能在 PR 变更范围内评论。')
          }
          for (let number = startLine; number <= line; number += 1) {
            if (!lines.has(number)) throw new Error('只能在 PR 变更范围内评论。')
          }
          result = await fetchAddPRReviewComment(port, worktreeId, { ...args, commitId: details.headSha, path: file.path, line, startLine, body })
          break
        }
        default: throw new Error('无法执行此 PR 操作。')
      }
      if (!result.ok && !lost) throw new Error(result.error)
      if (lost && ['resolve', 'edit-comment', 'delete-comment'].includes(action)) {
        const params = githubPrRequestParams('github.prComments', worktreeId, { prNumber: pr.number, noCache: true }, args)
        try {
          const comments = githubPrCommentsRead.interpret(await githubPrCommentsRead.request(client, params, { failWhenDisconnected: true }))
          if (action === 'resolve' && comments.some((row) => row.id === comment.id && !!row.isResolved !== !!comment.isResolved)) lost = false
          if (action === 'edit-comment' && comments.some((row) => row.id === comment.id && row.body === body)) lost = false
          if (action === 'delete-comment' && comments.length && !comments.some((row) => row.id === comment.id)) lost = false
        } catch { /* The write still has no confirmed outcome. */ }
      }
      if (!lost) return ''
      const updated = await load(true).catch(() => null)
      if (action === 'merge' && updated?.review?.state === 'merged' && active?.target &&
        githubWorkItemTargetKey(active.target) === githubWorkItemTargetKey(target)) return ''
      return '桌面回复中断，暂时无法确定操作结果。请核对 PR 后再操作。'
    }
  }
}
