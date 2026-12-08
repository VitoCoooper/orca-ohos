import { folderIdOfSelector } from 'orca-upstream/src/shared/workspace/identity/workspace-scope'
import { decideArchiveHookRun } from 'orca-upstream/mobile/src/host-screen/workspace-actions/archive-hook-run-decision'
import { requestWorktreeRemove } from 'orca-upstream/mobile/src/host-screen/workspace-actions/worktree-remove-request'
import { persistOrcaHookTrustApproval } from 'orca-upstream/mobile/src/new-workspace/creation/setup-hook-trust'
import { ARCHIVE_HOOK_FAILED_REMOVAL_CODE } from 'orca-upstream/src/shared/worktree/removal/archive-hook-removal-gate'
import { gitStatusHostPayloadRead } from 'orca-upstream/mobile/src/source-control/git/mobile-git-read-operations'

export async function prepareWorkspaceRemoval({ row, selector, rowClient, desktopClient, current }) {
  const generation = rowClient.getGeneration()
  const guard = () => {
    if (rowClient.getState() !== 'connected' || rowClient.getGeneration() !== generation || !current()) {
      throw new Error('工作区或连接已变更，请重新确认。')
    }
  }
  guard()
  const folder = folderIdOfSelector(row.worktreeId) !== undefined
  const params = { worktree: selector }
  const options = { timeoutMs: 12000, failWhenDisconnected: true }
  const [status, risk] = folder ? [null, null] : await Promise.all([
    gitStatusHostPayloadRead.request(rowClient, params, options).then(gitStatusHostPayloadRead.interpret).catch(() => null),
    rowClient.sendRequest('git.atRiskLocalFiles', params, options).then((reply) => reply.ok ? reply.result : null).catch(() => null)
  ])
  guard()
  let failure = ''
  let approvedArchiveHash
  let running = false
  let removed = false
  return {
    folder,
    environment: row.recipeEnvironment?.name ?? '',
    destroysEnvironment: !!row.recipeEnvironment && row.recipeEnvironment.destroys !== false,
    changes: !status || status.readError ? -1 : status.entries.length,
    ignored: Number.isSafeInteger(risk?.count) && risk.count >= 0 ? risk.count : -1,
    checkedIgnored: risk?.complete === true,
    async remove(consent, waive, visible) {
      guard()
      if (!visible() || running || removed || (waive && !failure)) throw new Error('请重新确认移除工作区。')
      const beforeSend = () => {
        guard()
        if (!visible()) throw new Error('删除确认已关闭。')
      }
      const guarded = (client) => ({ sendRequest(method, params, options) {
        beforeSend()
        const target = method === 'worktree.rm' ? { ...params, worktree: selector, waitForBackgroundRemoval: true } : params
        return client.sendRequest(method, target, { ...options, failWhenDisconnected: true, beforeSend })
      } })
      running = true
      try {
        const args = { rowClient, desktopClient, item: row, repos: null, approvedArchiveHash }
        const decision = await decideArchiveHookRun(args)
        guard()
        let runHooks = decision.kind === 'run'
        if (decision.kind === 'ask') {
          const answer = await consent(decision.prompt.scriptContent)
          if (answer === 'cancel') return { state: 'cancelled', message: '' }
          guard()
          if (!visible()) return { state: 'cancelled', message: '' }
          runHooks = answer === 'run'
          if (runHooks) {
            const again = await decideArchiveHookRun({ ...args, approvedArchiveHash: undefined })
            if (again.kind !== 'ask' || again.prompt.contentHash !== decision.prompt.contentHash) {
              throw new Error('归档脚本已变更，请重新确认。')
            }
            guard()
            if (!visible()) return { state: 'cancelled', message: '' }
            const { repoId, contentHash } = decision.prompt
            await persistOrcaHookTrustApproval({ client: guarded(desktopClient), trust: again.trust, repos: again.repos,
              repoId, contentHash, alwaysTrust: false, kind: 'archive' })
            approvedArchiveHash = contentHash
          }
        }
        guard()
        if (!visible()) return { state: 'cancelled', message: '' }
        const result = await requestWorktreeRemove(guarded(rowClient), row, { runHooks, ...(waive ? { allowFailedArchiveHook: true } : {}) })
        if (result.accepted) {
          removed = true
          return { state: 'accepted', message: '' }
        }
        if (result.refusal?.code === ARCHIVE_HOOK_FAILED_REMOVAL_CODE) {
          failure = result.refusal.message || '归档脚本执行失败。'
          return { state: 'hook-failed', message: failure }
        }
        throw new Error(result.refusal?.message || '桌面未确认移除工作区。')
      } finally { running = false }
    }
  }
}
