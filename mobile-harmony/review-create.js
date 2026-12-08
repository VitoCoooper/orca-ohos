import { resolveMobileHostedReviewPrefill, createMobileHostedReview, shouldPushBeforeMobileHostedReviewCreate } from 'orca-upstream/mobile/src/source-control/review/creation/mobile-hosted-review-service'
import { getMobilePrCreateBlockMessage, getMobilePrCreateSuccessWarning } from 'orca-upstream/mobile/src/source-control/review/creation/mobile-pr-create'
import { getMobilePrEligibilityReadiness } from 'orca-upstream/mobile/src/source-control/review/creation/mobile-open-pr-prefill'
import { gitStatusHostPayloadRead } from 'orca-upstream/mobile/src/source-control/git/mobile-git-read-operations'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'

export function openReviewCreate(client, worktreeId) {
  let inspected
  let disposed = false
  let writing = false
  const generation = client.getGeneration()
  const guard = () => {
    if (disposed || client.getState() !== 'connected' || client.getGeneration() !== generation) {
      throw new Error('连接已变更，请重新打开创建页面。')
    }
  }
  const port = { sendRequest(method, params, options) {
    guard()
    return client.sendRequest(method, params, { ...options, failWhenDisconnected: true, beforeSend() {
      guard()
      options?.beforeSend?.()
    } })
  } }
  async function status() {
    const value = gitStatusHostPayloadRead.interpret(await gitStatusHostPayloadRead.request(port, { worktree: `id:${worktreeId}` }))
    guard()
    if (value.readError) throw new Error(value.readError)
    return value
  }
  function readPrefill(value, title, base) {
    return resolveMobileHostedReviewPrefill(port, worktreeId, {
      branch: value.branch, title, base, ...getMobilePrEligibilityReadiness(value)
    })
  }
  const block = (prefill) => ['github', 'gitlab'].includes(prefill.provider) ?
    getMobilePrCreateBlockMessage(prefill, translate) : '当前代码托管平台不支持从手机创建评审。'
  return {
    async load() {
      const value = await status()
      const prefill = await readPrefill(value, value.branch ?? '', undefined)
      guard()
      inspected = { branch: value.branch, head: value.head, provider: prefill.provider }
      return { provider: prefill.provider, branch: value.branch ?? '', base: prefill.base, title: prefill.title,
        body: prefill.body, reason: block(prefill) ?? '', push: shouldPushBeforeMobileHostedReviewCreate(prefill) }
    },
    async save(fields) {
      guard()
      if (!inspected || writing || !fields.base.trim() || !fields.title.trim()) throw new Error('请填写目标分支与标题。')
      writing = true
      try {
        const value = await status()
        if (value.branch !== inspected.branch || value.head !== inspected.head) throw new Error('当前分支或提交已变更，请重新打开创建页面。')
        const prefill = await readPrefill(value, fields.title, fields.base)
        guard()
        const reason = block(prefill)
        if (reason) throw new Error(reason)
        const push = shouldPushBeforeMobileHostedReviewCreate(prefill)
        if (prefill.provider !== inspected.provider || (push && !fields.allowPush)) {
          throw new Error('创建条件已变更，请刷新后确认。')
        }
        const result = await createMobileHostedReview(port, worktreeId, { provider: prefill.provider, head: value.branch,
          base: fields.base, title: fields.title, body: fields.body, draft: fields.draft, pushBeforeCreate: push })
        if (!result.ok) throw new Error(result.error)
        return { url: result.url, warning: getMobilePrCreateSuccessWarning(result, prefill.provider) ?? '' }
      } finally { writing = false }
    },
    dispose() { disposed = true }
  }
}
