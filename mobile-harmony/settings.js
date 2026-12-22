import { changeTerminalKeys, readTerminalShortcuts } from './terminal-shortcuts.js'
import hilog from '@ohos.hilog'
import i18n from '@ohos.i18n'
import notificationManager from '@ohos.notificationManager'
import storage from './platform/storage.js'
import { getIpAddressAsync, getNetworkStateAsync } from './platform/network.js'
import { loadLinkOpenMode, saveLinkOpenMode, loadPushNotificationsEnabled, savePushNotificationsEnabled,
  loadTerminalTextScale, saveTerminalTextScale, loadTerminalFontStyle, saveTerminalFontStyle,
  loadTerminalSplitLayout, saveTerminalSplitLayout } from 'orca-upstream/mobile/src/storage/preferences'
import { DEFAULT_TERMINAL_FONT_STYLE, readTerminalFontStyle } from 'orca-upstream/mobile/src/terminal/preferences/terminal-font-style'
import { terminalTextScaleForPx, terminalFontPxForScale } from 'orca-upstream/mobile/src/terminal/preferences/terminal-text-scales'
import { loadNotificationDeliveryPreferences, saveNotificationDeliveryPreferences } from 'orca-upstream/mobile/src/notifications/delivery-policy/notification-delivery-preferences'
import { normalizeUsagePercentageDisplay } from 'orca-upstream/src/shared/agent-usage/display/usage-percentage-display'
import { detectUiLanguage, SUPPORTED_UI_LOCALES } from 'orca-upstream/src/shared/i18n/ui-locale'
import { loadDefaultSessionView, saveDefaultSessionView } from 'orca-upstream/mobile/src/storage/session-view-preferences'
import { isNativeSpeechAvailable } from './platform/speech.js'

export function settingsLocale(value) {
  if (SUPPORTED_UI_LOCALES.includes(value)) return value
  return detectUiLanguage([i18n.System.getAppPreferredLanguage(), i18n.System.getSystemLanguage()], 'native').locale
}

function chatText(raw) {
  let fields
  try { fields = JSON.parse(raw ?? '{}') ?? {} } catch { fields = {} }
  return {
    v: 2,
    size: Number.isFinite(fields.size) ? Math.min(28, Math.max(11, Math.round(fields.size))) : 14,
    font: ['system', 'serif', 'mono'].includes(fields.font) ? fields.font : 'system',
    lineSpacing: ['compact', 'default', 'relaxed'].includes(fields.lineSpacing) ? fields.lineSpacing : 'default'
  }
}

export async function readSettings() {
  try {
    return await readSettingsInner()
  } catch (error) {
    hilog.error(0x0000, 'OrcaMobile', 'readSettings name=%{public}s msg=%{public}s stack=%{public}s',
      error?.name ?? 'Error', String(error?.message ?? error), String(error?.stack ?? ''))
    throw error
  }
}

async function readSettingsInner() {
  const [appearance, language, terminalScale, terminalFont, split, browser, chat, notifications, delivery, usageDisplay, shortcuts, defaultSessionView, dictationEngine] = await Promise.all([
    storage.getItem('orca:appearance'), storage.getItem('orca:uiLanguage'), loadTerminalTextScale(1),
    loadTerminalFontStyle(DEFAULT_TERMINAL_FONT_STYLE), loadTerminalSplitLayout(), loadLinkOpenMode(),
    storage.getItem('orca:nativeChatText'), loadPushNotificationsEnabled(), loadNotificationDeliveryPreferences(),
    storage.getItem('orca:usagePercentageDisplay'), readTerminalShortcuts(), loadDefaultSessionView(),
    storage.getItem('orca:dictationEngine')
  ])
  return {
    appearance: ['light', 'dark'].includes(appearance) ? appearance : 'system',
    language: SUPPORTED_UI_LOCALES.includes(language) ? language : 'system',
    terminalSize: terminalFontPxForScale(terminalScale), terminalFont, ...shortcuts, split, browser,
    chat: chatText(chat), chatCustom: chat !== null, notifications, delivery, defaultSessionView,
    dictationEngine: ['auto', 'phone', 'computer'].includes(dictationEngine) ? dictationEngine : 'auto',
    nativeSpeechAvailable: isNativeSpeechAvailable(),
    usageDisplay: normalizeUsagePercentageDisplay(usageDisplay)
  }
}

export async function readNotificationPermission() {
  try {
    return await notificationManager.isNotificationEnabled()
  } catch {
    return false
  }
}

export async function openNotificationSettings(context) {
  await notificationManager.openNotificationSettings(context)
}

export async function readNetworkSummary() {
  try {
    const state = await getNetworkStateAsync()
    let ip = ''
    if (state.isConnected) {
      try { ip = await getIpAddressAsync() } catch { ip = '' }
    }
    return { type: state.type, isConnected: state.isConnected, ip: ip && ip !== '0.0.0.0' ? ip : '' }
  } catch {
    return { type: 'UNKNOWN', isConnected: false, ip: '' }
  }
}

export async function saveSetting(context, key, value) {
  if (key === 'appearance' && ['system', 'light', 'dark'].includes(value)) return storage.setItem('orca:appearance', value)
  if (key === 'language' && (value === 'system' || SUPPORTED_UI_LOCALES.includes(value))) return storage.setItem('orca:uiLanguage', value)
  if (key === 'terminalKeys') return changeTerminalKeys(JSON.parse(value))
  if (key === 'usageDisplay' && ['used', 'remaining'].includes(value)) return storage.setItem('orca:usagePercentageDisplay', value)
  if (key === 'browser' && ['ask', 'phone-browser', 'orca-browser'].includes(value)) return saveLinkOpenMode(value)
  if (key === 'terminalSplit' && ['auto', 'side-by-side', 'stacked'].includes(value)) return saveTerminalSplitLayout(value)
  if (key === 'defaultSessionView' && (value === 'true' || value === 'false')) return saveDefaultSessionView(value === 'true' ? 'chat' : 'terminal')
  if (key === 'dictationEngine' && ['auto', 'phone', 'computer'].includes(value)) return storage.setItem('orca:dictationEngine', value)
  if (key === 'terminalSize' && Number.isFinite(Number(value))) return saveTerminalTextScale(terminalTextScaleForPx(Number(value)))
  if (key.startsWith('terminal-')) {
    const field = key.slice(9)
    const style = await loadTerminalFontStyle(DEFAULT_TERMINAL_FONT_STYLE)
    return saveTerminalFontStyle(readTerminalFontStyle({ ...style, [field]: field === 'font' ? value : Number(value) }, style))
  }
  if (key === 'chat-reset') return storage.removeItem('orca:nativeChatText')
  if (key.startsWith('chat-')) {
    const field = key.slice(5)
    const chat = chatText(await storage.getItem('orca:nativeChatText'))
    return storage.setItem('orca:nativeChatText', JSON.stringify(chatText(JSON.stringify({ ...chat, [field]: field === 'size' ? Number(value) : value }))))
  }
  if (key === 'notifications') {
    if (value === 'true') {
      const granted = await notificationManager.isNotificationEnabled().catch(() => false)
      if (!granted) {
        try {
          await notificationManager.requestEnableNotification(context)
        } catch (error) {
          if (error?.code === 1600004) {
            await notificationManager.openNotificationSettings(context).catch(() => {})
          }
        }
      }
      const allowed = await notificationManager.isNotificationEnabled().catch(() => false)
      return savePushNotificationsEnabled(allowed)
    }
    return savePushNotificationsEnabled(false)
  }
  const delivery = await loadNotificationDeliveryPreferences()
  if (Object.hasOwn(delivery, key) && (value === 'true' || value === 'false')) {
    return saveNotificationDeliveryPreferences({ ...delivery, [key]: value === 'true' })
  }
  throw new Error('Invalid preference')
}
