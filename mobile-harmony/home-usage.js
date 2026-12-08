import { decodeAccountsSnapshot } from 'orca-upstream/mobile/src/accounts/accounts-snapshot'
import { selectHomeUsageSections } from 'orca-upstream/mobile/src/home/tabs/home-usage-cards'
import { getUsageBarState } from 'orca-upstream/mobile/src/accounts/usage/usage-selectors'
import { getManagedAccountPrimaryLabel } from 'orca-upstream/src/shared/agent-accounts/managed-account-display-names'
import { formatResetDuration } from 'orca-upstream/src/shared/agent-usage/rate-limits/rate-limit-reset-format'
import { totalHomeStats } from 'orca-upstream/mobile/src/stats/home-stats-total'

function usageSections(snapshot) {
  return selectHomeUsageSections(snapshot).map(({ provider, updatedAt, cards }) => ({
    provider, updatedAt: updatedAt ?? 0,
    cards: cards.map((card) => {
      const title = card.email == null ? '系统默认' : getManagedAccountPrimaryLabel(card)
      const subtitle = card.email == null ? '使用智能体自己的登录' :
        [title !== card.email ? card.email : null, card.subtitle].filter(Boolean).join(' · ')
      return { id: card.accountId ?? '', title, subtitle, active: card.active,
        meters: card.metered ? ['session', 'weekly'].map((key) => {
          const window = card.limits?.[key] ?? null
          const bar = getUsageBarState(card.limits, window, card.fetching)
          return { label: key === 'session' ? '5h' : '7d', used: bar.usedPercent == null ? -1 : Math.round(bar.usedPercent),
            resetAt: window?.resetsAt ?? 0, loading: bar.loading }
        }) : [] }
    })
  }))
}

export function homeUsageResetLabel(at, now) {
  if (at <= 0) return ''
  if (at <= now) return '现在重置'
  return `${formatResetDuration(at - now, (value, unit) => `${value}${{ minute: '分钟', hour: '小时', day: '天' }[unit]}`)}后重置`
}

export function openHomeUsage(client, id, publish, project = usageSections, loadStats = true) {
  let view = { id, state: 'offline', refreshing: false, sections: [], stats: null, refreshFailed: false }
  let active
  const emit = (patch) => { view = { ...view, ...patch }; publish(view) }
  const current = (session) => active === session && client.getState() === 'connected' &&
    session.generation === client.getGeneration()
  function accept(value) {
    try {
      const sections = project(decodeAccountsSnapshot(value))
      emit({ sections, state: 'ready', refreshFailed: false })
      return true
    } catch {
      if (view.state === 'ready') emit({ refreshFailed: true })
      else emit({ sections: [], state: 'invalid' })
      return false
    }
  }
  async function list(session, refreshUsage, manual = false) {
    const version = session.streamVersion
    try {
      const reply = await client.sendRequest('accounts.list', { refreshUsage }, { failWhenDisconnected: true })
      if (!current(session) || session.streamVersion !== version) return
      if (reply.ok) accept(reply.result)
      else if (view.state !== 'ready') emit({ state: 'error' })
      else if (manual) emit({ refreshFailed: true })
    } catch {
      if (!current(session) || session.streamVersion !== version) return
      if (view.state !== 'ready') emit({ state: 'error' })
      else if (manual) emit({ refreshFailed: true })
    }
  }
  async function readStats(session) {
    const revision = ++session.statsRevision
    const reply = await client.sendRequest('stats.summary', undefined, { failWhenDisconnected: true }).catch(() => null)
    if (!current(session) || revision !== session.statsRevision || !reply?.ok) return
    const stats = totalHomeStats({ [id]: reply.result }, [id])
    if (stats) emit({ stats })
  }
  function update() {
    const connected = client.getState() === 'connected'
    const generation = client.getGeneration()
    if (connected && active?.generation === generation) return
    const previous = active
    active = undefined
    clearTimeout(previous?.timer)
    previous?.stop?.()
    if (!connected) { emit({ state: 'offline', sections: [], refreshing: false, refreshFailed: false }); return }
    const session = { generation, streamVersion: 0, fallback: false, statsRevision: 0 }
    active = session
    emit({ state: 'loading', sections: [], refreshing: false })
    const fallback = () => {
      if (!current(session) || session.fallback) return
      session.fallback = true
      void list(session, false)
    }
    try {
      session.stop = client.subscribe('accounts.subscribe', null, (payload) => {
        if (!current(session)) return
        if (payload?.type === 'ready' || payload?.type === 'snapshot') {
          if (accept(payload.snapshot)) {
            clearTimeout(session.timer)
            session.streamVersion++
          } else if (view.state !== 'ready') fallback()
        } else if (payload?.type === 'error') fallback()
      })
    } catch { fallback() }
    // Older hosts may never acknowledge the stream. A one-shot list ends the loading state in that case.
    session.timer = setTimeout(() => { if (view.state === 'loading') fallback() }, 3500)
    if (loadStats) void readStats(session)
  }
  const offState = client.onStateChange(update)
  update()
  return {
    async refresh(refreshUsage = true) {
      if (!active || !current(active) || view.refreshing) return
      const session = active
      emit({ refreshing: true, refreshFailed: false })
      try { await Promise.all([loadStats ? readStats(session) : undefined, list(session, refreshUsage, true)]) }
      finally { if (current(session)) emit({ refreshing: false }) }
    },
    dispose() {
      const previous = active
      active = undefined
      clearTimeout(previous?.timer)
      previous?.stop?.()
      offState()
    }
  }
}
