import manager from '@ohos.notificationManager'
import wantAgent from '@ohos.app.ability.wantAgent'
import { loadNotificationDeliveryPreferences } from 'orca-upstream/mobile/src/notifications/delivery-policy/notification-delivery-preferences'
import { loadPushNotificationsEnabled } from 'orca-upstream/mobile/src/storage/preferences'
import { getNotificationNavigationTarget } from 'orca-upstream/mobile/src/notifications/navigation/notification-routing'
import { hostStackRouteHref } from 'orca-upstream/mobile/src/navigation/host-stack-navigation'
import { allowsMobilePushDelivery, mobilePushAlertContent } from 'orca-upstream/src/shared/notifications/mobile-push-alert'
import { reserveNotificationCooldown } from 'orca-upstream/src/shared/notifications/notification-burst-cooldown'
import { parseExecutionHostId } from 'orca-upstream/src/shared/execution-host/execution-host'

let sequentialId = (Date.now() % 1000000000) + 1000

function notificationRoute(event, hostId) {
  const target = getNotificationNavigationTarget({ ...event, hostId })
  if (!target?.sessionTarget) return `/h/${encodeURIComponent(hostId)}`
  const { pathname, params } = hostStackRouteHref(target.sessionTarget)
  const query = { ...params }
  const rendered = pathname.replace(/\[([^\]]+)\]/g, (_, key) => {
    const value = query[key] ?? ''
    delete query[key]
    return encodeURIComponent(value)
  })
  const search = Object.entries(query).map(([key, value]) => `${encodeURIComponent(key)}=${encodeURIComponent(value)}`).join('&')
  return search ? `${rendered}?${search}` : rendered
}

// The desktop's APNs/FCM registration contract cannot address Harmony Push Kit.
export function subscribeLiveNotifications(context, client, hostId, viewedRoute) {
  let disposed = false
  let running = Promise.resolve()
  const delivered = new Map()
  const cooldowns = new Map()
  let cursor

  async function receive(event) {
    if (disposed || !event || typeof event.notificationId !== 'string' || event.notificationId.length > 256) return
    const key = `${event.notificationEpoch}:${event.notificationId}`
    if (event.type === 'dismiss') {
      const id = delivered.get(key)
      if (id !== undefined) {
        delivered.delete(key)
        await manager.cancel(id).catch(() => {})
      }
      return
    }
    if (!Number.isSafeInteger(event.notificationSeq) || typeof event.notificationEpoch !== 'string' ||
      event.notificationEpoch.length > 128 || event.type !== 'notification' || delivered.has(key)) return
    const content = mobilePushAlertContent(event)
    if (!content || !await loadPushNotificationsEnabled()) return
    const delivery = await loadNotificationDeliveryPreferences()
    if (disposed || !allowsMobilePushDelivery(delivery, event)) return
    const route = notificationRoute(event, hostId)
    if (delivery.suppressWhileViewing && viewedRoute()?.split('?')[0] === route.split('?')[0]) return
    if (Number.isFinite(event.emittedAt) && !reserveNotificationCooldown(cooldowns, event.attentionKey ?? event.worktreeId ?? 'global', event.emittedAt)) return
    const id = ++sequentialId
    const launch = await wantAgent.getWantAgent({
      wants: [{ bundleName: context.abilityInfo.bundleName, abilityName: 'EntryAbility',
        uri: `orca://notification?${new URLSearchParams({ route }).toString()}` }],
      operationType: wantAgent.OperationType.START_ABILITY,
      requestCode: id,
      wantAgentFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG]
    })
    if (disposed || !await manager.isNotificationEnabled()) return
    await manager.publish({
      id, wantAgent: launch, notificationSlotType: delivery.sound ? manager.SlotType.SOCIAL_COMMUNICATION : manager.SlotType.SERVICE_INFORMATION,
      content: { notificationContentType: manager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title: content.title, text: content.body } }
    })
    delivered.set(key, id)
    if (delivered.size > 256) delivered.delete(delivered.keys().next().value)
  }

  function enqueue(events, generation) {
    running = running.then(async () => {
      const dismissed = new Set(events.filter((event) => event?.type === 'dismiss')
        .map((event) => `${event.notificationEpoch}:${event.notificationId}`))
      for (const event of events) {
        if (disposed || generation !== client.getGeneration()) return
        if (!event || !['notification', 'dismiss'].includes(event.type) || !Number.isSafeInteger(event.notificationSeq) ||
            event.notificationSeq < 1 || typeof event.notificationEpoch !== 'string' ||
            !event.notificationEpoch || event.notificationEpoch.length > 128) continue
        if (cursor?.epoch === event.notificationEpoch && event.notificationSeq <= cursor.seq) continue
        cursor = { epoch: event.notificationEpoch, seq: event.notificationSeq }
        if (event.type === 'dismiss' || !dismissed.has(`${event.notificationEpoch}:${event.notificationId}`)) {
          await receive(event).catch(() => {})
        }
      }
    }).catch(() => {})
  }

  let catchup
  const unsubscribe = client.subscribe('notifications.subscribe', { includeDesktopSuppressed: true }, (event) => {
    const generation = client.getGeneration()
    if (event?.type === 'ready' && typeof event.epoch === 'string' && event.epoch.length > 0 && event.epoch.length <= 128) {
      if (catchup?.generation === generation) return
      const pending = { generation, queued: [] }
      catchup = pending
      running = running.then(async () => {
        if (disposed || generation !== client.getGeneration()) return
        const prior = cursor
        const reply = await client.sendRequest('notifications.getMissedSince', {
          lastSeenSeq: prior?.epoch === event.epoch ? prior.seq : 0,
          epoch: event.epoch, includeDesktopSuppressed: true
        }, { failWhenDisconnected: true, timeoutMs: 5000 }).catch(() => null)
        if (disposed || generation !== client.getGeneration() || catchup !== pending) return
        catchup = undefined
        const valid = reply?.ok && reply.result?.epoch === event.epoch && Array.isArray(reply.result.notifications)
        const replay = valid ? reply.result.notifications.slice(-256).filter((row) => row?.notificationEpoch === event.epoch) : []
        const events = [...(prior ? replay : []), ...pending.queued].sort((left, right) => left.notificationSeq - right.notificationSeq)
        if (!prior && valid && !events.length) {
          cursor = { epoch: event.epoch, seq: Math.max(0, ...replay.map((row) => Number.isSafeInteger(row.notificationSeq) ? row.notificationSeq : 0)) }
        }
        enqueue(events, generation)
      }).catch(() => {})
    } else if (event?.type === 'notification' || event?.type === 'dismiss') {
      if (catchup?.generation === generation) {
        catchup.queued.push(event)
        if (catchup.queued.length > 256) catchup.queued.shift()
      } else enqueue([event], generation)
    }
  })
  return () => { disposed = true; unsubscribe() }
}

export function readNotificationLink(value) {
  try {
    const url = new URL(value)
    if (url.protocol !== 'orca:' || url.hostname !== 'notification') return null
    const href = url.searchParams.get('route')
    if (!href || href.length > 4096) return null
    const [path, search] = href.split('?')
    const match = /^\/h\/([^/#]+)(?:\/(session|group)\/([^/#]+))?$/.exec(path)
    if (!match) return null
    const params = new URLSearchParams(search ?? '')
    const executionHost = parseExecutionHostId(params.get('executionHost'))
    return {
      hostId: decodeURIComponent(match[1]),
      worktreeId: match[2] === 'session' ? decodeURIComponent(match[3]) : '',
      groupId: match[2] === 'group' ? decodeURIComponent(match[3]) : '',
      executionHost: executionHost?.kind === 'runtime' ? executionHost.id : '',
      paneKey: params.get('paneKey') ?? ''
    }
  } catch { return null }
}
