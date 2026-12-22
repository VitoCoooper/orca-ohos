import hilog from '@ohos.hilog'
import { startPreferences } from './platform/storage.js'
import { startFiles } from './platform/file-system.js'
import { updateAppState } from './platform/react-native.js'
import { parsePairingCode } from 'orca-upstream/mobile/src/pairing/pairing'
import { startPreProfilePairing } from 'orca-upstream/mobile/src/pairing/pre-profile-pairing-coordinator'
import { PairingCodeRejectedError } from 'orca-upstream/mobile/src/pairing/pairing-candidate-race'
import { RuntimeAccessLinkError } from 'orca-upstream/mobile/src/pairing/mobile-pairing-offer-scope'
import { recoverMobileRelayPairing } from 'orca-upstream/mobile/src/pairing/mobile-relay-pairing-recovery'
import { loadHostCatalog, loadHosts, removeHost, updateHostNameAndEndpoint } from 'orca-upstream/mobile/src/host-catalog/host-store'
import { openHostLogicalClient } from 'orca-upstream/mobile/src/transport/connection/host-logical-client'
import { subscribeConnectionRevivalTriggers } from 'orca-upstream/mobile/src/diagnostics/connection/connection-revival-triggers'
import { startRuntimeStatusProbe } from 'orca-upstream/mobile/src/transport/connection/runtime-status-probe'
import { classifyConnection, isConnectionOutage } from 'orca-upstream/mobile/src/transport/connection/connection-health'
import { recordHostDescriptorFromStatus } from 'orca-upstream/mobile/src/host-descriptors/host-descriptor-recorder'
import { readBridgeExternalLinkUrl } from 'orca-upstream/mobile/src/mobile-web-shell/bridge/protocol/bridge-caps'
import { processDeviceStore, startDeviceStore } from 'orca-upstream/mobile/src/device-store/device-store'
import { createDeviceVerbs, openDeviceLink } from './device.js'
import { openWorkspaceOperations } from './workspaces.js'
import { homeAgentSections, projectHomeBots, readHomeBots, readHomeOverview, writeHomeAgentActivity } from './home.js'
import { openAutomations } from './automations.js'
import { openHomeUsage } from './home-usage.js'
import { subscribeLiveNotifications } from './notifications.js'
import { connectionLogStore, recordConnectionClientSessionStart, recordConnectionRevival } from 'orca-upstream/mobile/src/diagnostics/connection/persisted-connection-log-store'
import { formatConnectionLogHistory } from 'orca-upstream/mobile/src/diagnostics/connection-diagnostics-report'
import { nativeVoiceSettingsOperations } from 'orca-upstream/mobile/src/settings/native-voice-settings-operations'
import { dictationShortcutModeSettings } from 'orca-upstream/src/shared/speech/dictation/dictation-shortcut-mode'
import { readTerminalAutoRestoreFitMs, saveTerminalAutoRestoreFitMs } from 'orca-upstream/mobile/src/terminal/viewport/terminal-auto-restore-fit-state'
import { updaterStatusRead, updaterCheck, updaterDownload, updaterInstall } from 'orca-upstream/mobile/src/host-screen/identity/updates/host-orca-update-operations'
import { scrollOffsetForPreviewLine as scrollOffsetForPreviewLineAt, textOffsetForLineColumn } from 'orca-upstream/mobile/src/files/preview/mobile-file-preview-line-column'

export { AGENT_SMART_KEY_STEP_MS, terminalSpecialKeys } from './terminal-shortcuts.js'
export { fileSearchRows, fileTreeRows, gitTreeRows } from './workspaces.js'
export { textOffsetForLineColumn }
export function scrollOffsetForPreviewLine(line, options) {
  return scrollOffsetForPreviewLineAt(line, options ?? { topInset: 0, viewportHeight: 19, lineHeight: 19 })
}
export { containPanZoomView, getFittedPanZoomView, getPanZoomFitScale, getPanZoomViewOffset,
  panView, zoomViewAt } from 'orca-upstream/src/shared/document-preview/pan-zoom-view'
export { vibrate } from './device.js'
export { chatFileMention, insertChatFileMention, botMentionDisplay, draftOffset, shownOffset, draftAfterShownEdit, appendNativeChatQuote, formatNativeChatQuote } from './chat.js'
export { insertGroupMention } from './bot-groups.js'
export { createTerminalAccessoryRepeatController, TERMINAL_ACCESSORY_REPEAT_DELAY_MS } from 'orca-upstream/mobile/src/terminal/key-input/terminal-accessory-repeat'
export { readSettings, saveSetting, settingsLocale, readNotificationPermission, openNotificationSettings, readNetworkSummary } from './settings.js'
export { readNotificationLink, subscribeLiveNotifications } from './notifications.js'
export { markdownBlocks } from './markdown.js'
export { openWorkspaceOperations, openHomeUsage, homeAgentSections, projectHomeBots, writeHomeAgentActivity }
export { loadAgentListView, saveAgentListView } from 'orca-upstream/mobile/src/agents/agent-list-preferences'
export { homeUsageResetLabel } from './home-usage.js'
export const desktopVersion = __ORCA_DESKTOP_VERSION__

function logStartupFailure(step, error) {
  hilog.error(0x0000, 'OrcaMobile', 'step=%{public}s name=%{public}s msg=%{public}s',
    step, error?.name ?? 'Error', String(error?.message ?? error))
}

export async function startMobile(context, progress = () => {}) {
  progress('读取本机设置')
  try {
    await startPreferences(context)
  } catch (error) { logStartupFailure('preferences', error); throw error }
  progress('准备本机文件目录')
  try {
    startFiles(context)
  } catch (error) { logStartupFailure('files', error); throw error }
  progress('准备会话缓存')
  try {
    startDeviceStore()
  } catch (error) { logStartupFailure('device-store', error); throw error }
  void recoverMobileRelayPairing().catch((error) => logStartupFailure('relay-recovery', error))
}

export function pairCodeValid(code) { return parsePairingCode(code) !== null }

const pairingDetails = new Map([
  ['Direct: Opening WebSocket', '正在连接桌面'],
  ['Direct: WebSocket open', '已建立直连，正在验证桌面'],
  ['Direct: Authenticated', '桌面直连验证成功'],
  ['Relay: pairing candidate started', '正在尝试 Relay'],
  ['Relay: cell socket open', '已建立 Relay 连接，正在验证桌面'],
  ['Relay: cell dial failed', 'Relay 连接失败'],
  ['Relay: authenticated', 'Relay 验证成功'],
  ['Pairing path selected', '已选择可用连接，正在完成配对']
])

export function startPairCode(code, report = () => {}) {
  const offer = parsePairingCode(code)
  if (!offer) throw new Error('配对码无效，请从桌面 Orca 重新复制。')
  let stage = 'prepare'
  let cancelled = false
  const attempt = startPreProfilePairing({
    offer, timeoutMs: 25000,
    connectOptions: { onLog({ message }) {
      if (message === 'Pairing path selected') stage = 'finish'
      else if (stage === 'prepare') stage = 'connect'
      // Only fixed status labels reach the UI. Upstream details may contain connection information.
      const text = pairingDetails.get(message)
      if (text && !cancelled) report(text)
    } }
  })
  const result = attempt.result.then(({ hostId }) => hostId, (error) => {
    const code = Number.isInteger(error?.code) ? error.code : 0
    const kind = error instanceof ReferenceError ? 'reference-error'
      : error instanceof TypeError ? 'type-error' : 'error'
    if (!cancelled) {
      hilog.error(0x0000, 'OrcaMobile', 'pairing stage=%{public}s kind=%{public}s code=%{public}d', stage, kind, code)
    }
    if (error instanceof RuntimeAccessLinkError) throw new Error('请使用桌面 Orca「设置 → 移动端」里的配对码。')
    if (error instanceof PairingCodeRejectedError) throw new Error('桌面拒绝了此配对码。请在桌面生成新码。')
    if (attempt.timedOut) throw new Error('配对超时。请确认桌面 Orca 正在运行，且手机能连接到电脑。')
    if (stage === 'finish') throw new Error('已连接桌面，但未能完成配对。')
    if (stage === 'connect') throw new Error('未能连通桌面 Orca。请检查手机和电脑的网络连接。')
    throw new Error('手机未能准备配对，请重试。')
  })
  return { result, cancel: () => { cancelled = true; attempt.dispose() } }
}

export async function pairedHosts() {
  return (await loadHostCatalog()).map(({ id, name, personalName, endpoint, credentialStatus }) => ({
    id, name, personalName: personalName ?? '', endpoint, credentialStatus
  }))
}

export async function runHostUpdate(client, action) {
  if (!client || client.getState() !== 'connected') throw new Error('电脑当前未连接。')
  const policy = { failWhenDisconnected: true, timeoutMs: action === 'check' ? 20000 : 12000 }
  if (action === 'install') {
    const reply = await updaterInstall.request(client, undefined, policy)
    const installed = updaterInstall.interpret(reply)
    return {
      appVersion: installed.fromVersion,
      state: 'downloaded',
      version: installed.targetVersion,
      percent: 100,
      message: '',
      automatic: true,
      installing: true,
      reason: 'available'
    }
  }
  const op = action === 'check' ? updaterCheck : action === 'download' ? updaterDownload : updaterStatusRead
  const reply = await op.request(client, undefined, policy)
  const snapshot = op.interpret(reply)
  const status = snapshot.status
  return {
    appVersion: snapshot.appVersion,
    state: status.state,
    version: 'version' in status && status.version ? status.version : '',
    percent: 'percent' in status && Number.isFinite(status.percent) ? Math.round(status.percent) : 0,
    message: 'message' in status && status.message ? status.message : '',
    automatic: snapshot.support.automatic,
    installing: 'installing' in status && status.installing === true,
    reason: snapshot.support.reason
  }
}

export function watchHomeFeed(publish, publishUsage, publishBots) {
  let disposed = false
  const stops = []
  const usageByHost = new Map()
  const automationsByHost = new Map()
  const feeds = new Map()
  const agentViews = new Map()
  const botReads = new Map()
  const states = new Map()
  void loadHosts().then((hosts) => {
    if (disposed) return
    const updateBots = () => { if (!disposed) publishBots(projectHomeBots(hosts, botReads, states, agentViews)) }
    for (const host of hosts) {
      const client = openHostLogicalClient(host, () => {})
      const usage = openHomeUsage(client, host.id, publishUsage)
      usageByHost.set(host.id, usage)
      automationsByHost.set(host.id, openAutomations(client))
      let pending
      let counts
      let readGeneration
      let botGeneration
      let view = { id: host.id, connected: false, worktreeCount: -1, activeCount: -1,
        machine: host.lastKnownMachineName ?? '', bots: [], agents: [] }
      function refresh(afterPending = false) {
        if (pending) return afterPending === true ? pending.then(() => refresh()) : pending
        if (disposed || client.getState() !== 'connected') return Promise.resolve()
        const generation = client.getGeneration()
        pending = (async () => {
          try {
            const result = await readHomeOverview(client, host, counts)
            if (!disposed && client.getState() === 'connected' && generation === client.getGeneration()) {
              counts = result.counts
              readGeneration = generation
              agentViews.set(host.id, { live: true, info: result.info })
              view = result.view
              publish(view)
            if (botReads.size) updateBots()
            }
          } catch {
            // Keep the last proven counts when a refresh fails.
          } finally { pending = undefined }
        })()
        return pending
      }
      feeds.set(host.id, { client, refresh, current: () => !disposed && client.getState() === 'connected' && readGeneration === client.getGeneration() })
      async function refreshBots() {
        if (disposed || client.getState() !== 'connected') return
        const generation = client.getGeneration()
        if (botGeneration === generation) return
        botGeneration = generation
        try {
          const result = await readHomeBots(client, host.id)
          if (!disposed && client.getState() === 'connected' && generation === client.getGeneration()) {
            states.set(host.id, 'connected')
            botReads.set(host.id, result)
            updateBots()
          }
        } catch {
          if (!disposed && generation === client.getGeneration()) {
            botReads.delete(host.id)
            updateBots()
          }
        } finally { if (botGeneration === generation) botGeneration = undefined }
      }
      const offState = client.onStateChange((state) => {
        if (disposed) return
        states.set(host.id, state)
        if (state === 'connected') { view = { ...view, connected: true }; void refresh(true); void refreshBots() }
        else {
          botReads.delete(host.id)
          const agents = agentViews.get(host.id)
          if (agents) agentViews.set(host.id, { ...agents, live: false })
          view = { ...view, connected: false, bots: [], agents: [] }
        }
        publish(view)
        updateBots()
      })
      states.set(host.id, client.getState())
      const interval = setInterval(() => { void refresh(); void refreshBots() }, 10000)
      const offRevival = subscribeConnectionRevivalTriggers((reason) => client.notifyForeground(reason))
      if (client.getState() === 'connected') { void refresh(); void refreshBots() }
      stops.push(() => { offState(); offRevival(); clearInterval(interval); usage.dispose(); client.close() })
    }
  }).catch(() => {})
  return {
    refreshUsage(id) { return usageByHost.get(id)?.refresh() },
    automations(id) { return automationsByHost.get(id) },
    terminalFit(id) {
      const feed = feeds.get(id)
      if (!feed || feed.client.getState() !== 'connected') return Promise.reject(new Error('offline'))
      return readTerminalAutoRestoreFitMs(feed.client)
    },
    setTerminalFit(id, ms) {
      const feed = feeds.get(id)
      if (!feed || feed.client.getState() !== 'connected') return Promise.reject(new Error('offline'))
      return saveTerminalAutoRestoreFitMs(feed.client, ms)
    },
    hostUpdate(id, action) {
      return runHostUpdate(feeds.get(id)?.client, action)
    },
    agents(hosts, options) { return homeAgentSections(hosts, agentViews, options) },
    async refreshAgents() { await Promise.all([...feeds.values()].map((feed) => feed.refresh())) },
    async setAgentActivity(rows, action) {
      const byHost = new Map()
      for (const row of rows) {
        const keys = byHost.get(row.hostId) ?? new Set()
        keys.add(row.paneKey)
        byHost.set(row.hostId, keys)
      }
      const outcomes = await Promise.allSettled([...byHost].map(async ([id, keys]) => {
        const feed = feeds.get(id)
        if (!feed?.current()) throw new Error('电脑当前未连接。')
        const generation = feed.client.getGeneration()
        try { await writeHomeAgentActivity(feed.client, [...keys], action, () => feed.current() && feed.client.getGeneration() === generation) }
        finally { void feed.refresh(true) }
      }))
      if (outcomes.some((outcome) => outcome.status === 'rejected')) throw new Error('部分智能体状态未获桌面确认。')
    },
    dispose() {
      disposed = true
      for (const stop of stops) stop()
      usageByHost.clear()
      automationsByHost.clear()
      feeds.clear()
      agentViews.clear()
      botReads.clear()
      states.clear()
    }
  }
}

export async function editHost(id, name, endpoint) {
  let url
  try { url = new URL(endpoint.trim()) } catch { throw new Error('桌面地址无效。') }
  if (!['ws:', 'wss:'].includes(url.protocol) || !url.hostname || url.username || url.password || url.hash) {
    throw new Error('请输入 ws:// 或 wss:// 格式的桌面地址。')
  }
  await updateHostNameAndEndpoint(id, { personalName: name.trim() || null, endpoint: url.href })
}
export { openDeviceLink }

export async function removePairedHost(id) {
  await removeHost(id)
  const store = processDeviceStore()
  store.fenceHostCache(id, true)
  void store.wipeHost(id, ['cache']).catch(() => {})
  await connectionLogStore.discard(id)
}

export async function readConnectionLog(id) {
  await connectionLogStore.hydrate(id)
  return formatConnectionLogHistory(connectionLogStore.get(id))
}

export async function openDesktop(context, hostId, callbacks) {
  const host = (await loadHosts()).find((entry) => entry.id === hostId)
  if (!host) throw new Error('无法读取此电脑的配对凭据。')
  recordConnectionClientSessionStart(hostId)
  const client = openHostLogicalClient(host, (entry) => connectionLogStore.append(hostId, entry))
  const device = createDeviceVerbs(context, client, callbacks.keepScreenOn)
  const speech = nativeVoiceSettingsOperations(client)
  const operations = openWorkspaceOperations(client, host.deviceToken, device, hostId)
  let viewedHref = null
  let shown = true
  const stopNotifications = subscribeLiveNotifications(context, client, hostId, () => shown ? viewedHref : null)
  const offRevival = subscribeConnectionRevivalTriggers((reason) => {
    recordConnectionRevival(hostId, reason)
    client.notifyForeground(reason)
  })
  let stopStatus = () => {}
  let activeEpoch = ''
  let disposed = false
  function update() {
    if (disposed) return
    const state = client.getState()
    const verdict = classifyConnection({
      state, reconnectAttempts: client.getReconnectAttempt(), lastConnectedAt: client.getLastConnectedAt(),
      endpoint: host.endpoint, pendingPath: client.getPendingPath(), pairingRejected: client.isPairingRejected(),
      relayHostReachability: client.getRelayHostReachability()
    }, (_key, fallback) => fallback)
    callbacks.connection(verdict.kind === 'auth-failed' ? 'auth-failed' : state,
      client.getActivePath(), isConnectionOutage(verdict) || state === 'disconnected')
    const next = state === 'connected' ? String(client.getGeneration?.() ?? 0) : ''
    if (next !== activeEpoch) {
      activeEpoch = next
      stopStatus()
      if (next) stopStatus = startRuntimeStatusProbe(client, (status) => {
        if (!disposed && status) recordHostDescriptorFromStatus(hostId, status)
      })
    }
  }
  const offState = client.onStateChange(update)
  const offPath = client.onConnectionPathChange?.(update)
  update()
  return {
    ...operations,
    async overview() { return (await readHomeOverview(client, host)).view },
    retry() { client.notifyForeground('focus'); client.probeLivenessNow?.() },
    terminalFit: () => readTerminalAutoRestoreFitMs(client),
    setTerminalFit: (ms) => saveTerminalAutoRestoreFitMs(client, ms),
    hostUpdate: (action) => runHostUpdate(client, action),
    voice: () => speech.load(),
    setVoiceEnabled: (enabled) => speech.configure({ enabled }),
    setVoiceMode: (mode) => speech.configure(dictationShortcutModeSettings(mode)),
    voiceModel: (operation, modelId) => operation === 'download' ? speech.download(modelId)
      : operation === 'delete' ? speech.delete(modelId) : speech.configure({ modelId }),
    viewing(worktreeId) {
      viewedHref = worktreeId ? `/h/${encodeURIComponent(hostId)}/session/${encodeURIComponent(worktreeId)}` : null
    },
    setForeground(active) {
      shown = active
      if (!active) {
        device.background()
        void connectionLogStore.flush().catch(() => {})
      }
    },
    dispose() {
      if (disposed) return
      disposed = true
      offRevival()
      offState()
      offPath?.()
      stopStatus()
      stopNotifications()
      device.dispose()
      client.close()
    }
  }
}

export function setAppForeground(active) { updateAppState(active) }
export function visibleExternalLink(value) { return readBridgeExternalLinkUrl(value) }
