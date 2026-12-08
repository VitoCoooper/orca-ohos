import { openHomeUsage } from './home-usage.js'
import { getActiveProviderRateLimits, getInactiveProviderUsage, getOtherUsageProviders,
  getSystemDefaultProviderUsage, getUsageBarState, hasActiveProviderUsage } from 'orca-upstream/mobile/src/accounts/usage/usage-selectors'
import { getActiveCodexAccountIdForRateLimitTarget, getCodexResetCreditOutcomeCopy,
  getCodexResetCreditScope, requestCodexResetCredit } from 'orca-upstream/mobile/src/accounts/usage/codex-reset-credit'
import { getProviderDisplayName, getUsageWindowSections } from 'orca-upstream/src/shared/agent-usage/display/usage-provider-windows'
import { formatWindowLabel } from 'orca-upstream/src/shared/agent-usage/rate-limits/rate-limit-window-label'
import { getCodexAccountDisplayDetail, getCodexAccountDisplayLabel } from 'orca-upstream/src/shared/agent-accounts/codex-account-display-label'
import { getManagedAccountPrimaryLabel } from 'orca-upstream/src/shared/agent-accounts/managed-account-display-names'
import { CODEX_RESET_CREDIT_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/remote-runtime/protocol/account-runtime-capabilities'
import { readHostStatusReply } from 'orca-upstream/mobile/src/query/host-status-query'
import { readProbedHostCapabilities } from 'orca-upstream/mobile/src/transport/connection/host-status-probe-operations'

const providers = ['claude', 'codex']
const emptyWindows = [{ kind: 'session', window: null }, { kind: 'weekly', window: null }]

export function meters(limits, fetching, showEmpty) {
  return (limits ? getUsageWindowSections(limits) : emptyWindows).filter((row) => showEmpty || row.window).map((row) => {
    let label = formatWindowLabel(row.window?.windowMinutes ?? (row.kind === 'session' ? 300 : 10080))
    if (row.kind === 'bucket') label = row.name
    else if (row.kind === 'fableWeekly') label = 'Fable'
    else if (row.kind === 'mcp') label = 'MCP'
    const bar = getUsageBarState(limits, row.window, fetching)
    return { label, used: bar.usedPercent == null ? -1 : Math.round(bar.usedPercent),
      resetAt: row.window?.resetsAt ?? 0, loading: bar.loading, wide: row.kind === 'bucket' }
  })
}

function activeAccount(snapshot, provider) {
  return provider === 'codex' && snapshot.codex.activeAccountIdsByRuntime
    ? getActiveCodexAccountIdForRateLimitTarget(snapshot) : snapshot[provider].activeAccountId
}

function accountSections(snapshot) {
  const sections = providers.map((provider) => {
    const activeId = activeAccount(snapshot, provider)
    const system = getSystemDefaultProviderUsage(snapshot, provider, activeId)
    const accounts = snapshot[provider].accounts
    const cards = accounts.map((row) => {
      const active = row.id === activeId
      const inactive = active ? null : getInactiveProviderUsage(snapshot, provider, row.id)
      const limits = active ? getActiveProviderRateLimits(snapshot, provider) : inactive?.rateLimits ?? null
      const title = getManagedAccountPrimaryLabel(row)
      const detail = provider === 'codex' ? getCodexAccountDisplayDetail(row, accounts) : null
      return { id: row.id, title, active, selectable: !active,
        subtitle: [title === row.email ? null : row.email, detail].filter(Boolean).join(' · '),
        meters: meters(limits, active ? limits?.status === 'fetching' : inactive?.isFetching, true), note: limits?.error ?? '' }
    })
    cards.unshift({ id: '', title: '系统默认', subtitle: '使用智能体自己的登录', active: activeId === null,
      selectable: activeId !== null, note: '', meters: hasActiveProviderUsage(system.limits) ? meters(system.limits, system.isFetching, true) : [] })
    return { provider, title: getProviderDisplayName(provider), cards }
  })
  const other = getOtherUsageProviders(snapshot)
  if (other.length) sections.push({ provider: 'other', title: '其他智能体', cards: other.map((limits) => ({
    id: limits.provider, title: getProviderDisplayName(limits.provider), subtitle: '', active: false, selectable: false,
    meters: meters(limits, undefined, false), note: limits.error ?? ''
  })) })
  return sections
}

export function openAccounts(client, publish) {
  let snapshot
  let supported = false
  let generation
  let disposed = false
  let busy = false
  let latest
  let confirmedReset
  const live = () => !disposed && client.getState() === 'connected' && generation === client.getGeneration() && !!snapshot
  const emit = () => {
    if (!latest || disposed) return
    const scope = supported && live() ? getCodexResetCreditScope(snapshot) : null
    const credits = scope && snapshot.rateLimits.codex?.rateLimitResetCredits
    const account = credits && snapshot.codex.accounts.find((row) => row.id === scope.accountId)
    const label = account && getCodexAccountDisplayLabel(account, snapshot.codex.accounts)
    publish({ state: latest.state, refreshing: latest.refreshing, sections: latest.sections,
      target: snapshot?.rateLimits.codexTarget.wslDistro ?? '', resetCount: credits?.availableCount ?? 0,
      resetExpiry: credits?.nextExpiresAt ?? 0, resetLabel: label ?
        (scope.target.wslDistro ? `${label} · WSL ${scope.target.wslDistro}` : label) : '' })
  }
  const stream = openHomeUsage(client, '', (view) => {
    latest = view
    if (view.state !== 'ready') snapshot = undefined
    if (view.state === 'loading') {
      supported = false
      const current = client.getGeneration()
      void readHostStatusReply(client).then((reply) => {
        if (disposed || client.getState() !== 'connected' || current !== client.getGeneration()) return
        supported = readProbedHostCapabilities(reply)?.includes(CODEX_RESET_CREDIT_RUNTIME_CAPABILITY) === true
        emit()
      }).catch(() => {})
    }
    emit()
  }, (value) => {
    const sections = accountSections(value)
    generation = client.getGeneration()
    snapshot = value
    return sections
  }, false)

  return {
    refresh: () => stream.refresh(false),
    async select(provider, id) {
      if (!live() || busy || !providers.includes(provider)) throw new Error('账户数据已失效，请刷新。')
      if (id && !snapshot[provider].accounts.some((row) => row.id === id)) throw new Error('此账户已不可用。')
      const capturedGeneration = generation
      const target = snapshot.rateLimits.codexTarget
      const wsl = provider === 'codex' && target.runtime === 'wsl'
      const beforeSend = () => {
        const currentTarget = snapshot?.rateLimits.codexTarget
        if (!live() || generation !== capturedGeneration || (provider === 'codex' && (currentTarget.runtime !== target.runtime || currentTarget.wslDistro !== target.wslDistro))) {
          throw new Error('账户目标已变更，请重试。')
        }
      }
      busy = true
      try {
        beforeSend()
        const method = provider === 'claude' ? 'accounts.selectClaude' : wsl ? 'accounts.selectCodexForTarget' : 'accounts.selectCodex'
        const reply = await client.sendRequest(method, { accountId: id || null, ...(wsl ? { target } : {}) },
          { failWhenDisconnected: true, beforeSend })
        if (!reply.ok) throw new Error(reply.error?.message || '桌面未确认账户切换。')
        if (live() && generation === capturedGeneration) await stream.refresh(false)
      } finally { busy = false }
    },
    prepareReset() {
      if (!supported || !live() || busy || !latest) throw new Error('重置额度已失效，请刷新。')
      const scope = getCodexResetCreditScope(snapshot)
      if (!scope) throw new Error('当前账户没有可用的重置额度。')
      confirmedReset = { scope, generation }
    },
    async consumeReset() {
      const confirmation = confirmedReset
      confirmedReset = undefined
      if (!supported || !live() || busy || confirmation?.generation !== generation) throw new Error('请重新确认重置额度。')
      const current = generation
      busy = true
      try {
        const result = await requestCodexResetCredit({ sendRequest: (method, params, options) => client.sendRequest(method, params, {
          ...options, failWhenDisconnected: true, beforeSend: () => {
            if (!live() || generation !== current) throw new Error('连接已变更，请重新确认重置额度。')
          }
        }) }, confirmation.scope)
        if (live() && generation === current) void stream.refresh(false)
        if ('status' in result) return '账户或额度已变更，请查看更新后的信息。'
        return getCodexResetCreditOutcomeCopy(result.outcome).title
      } finally { busy = false }
    },
    dispose() { disposed = true; confirmedReset = undefined; stream.dispose() }
  }
}
