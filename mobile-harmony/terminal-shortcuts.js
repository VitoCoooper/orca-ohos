import { randomUUID } from './platform/crypto.js'
import { buildTerminalShortcutKey } from 'orca-upstream/mobile/src/terminal/key-input/terminal-accessory-keys'
import { TERMINAL_ACCESSORY_KEY_DEFINITIONS, TERMINAL_SHORTCUT_SPECIAL_KEY_DEFINITIONS } from 'orca-upstream/mobile/src/terminal/key-input/terminal-key-definitions'
import { loadCustomKeys, updateStoredCustomKeys } from 'orca-upstream/mobile/src/terminal/key-input/terminal-custom-keys'
import { loadTerminalAccessoryLayout, saveTerminalAccessoryLayout, setTerminalAccessoryBuiltInVisible,
  reorderTerminalAccessoryBuiltInIds } from 'orca-upstream/mobile/src/terminal/key-input/terminal-accessory-layout'
import { resolveMobileTerminalTabSmartKeys } from 'orca-upstream/mobile/src/session/tabs/mobile-terminal-tab-agent'
export { AGENT_SMART_KEY_STEP_MS } from 'orca-upstream/src/shared/terminal/input/agent-smart-keys'

export const terminalSpecialKeys = TERMINAL_SHORTCUT_SPECIAL_KEY_DEFINITIONS

const smartNames = { stop: '停止', sendNow: '立即发送', background: '后台运行', mode: '切换模式', yes: '允许', always: '始终允许',
  no: '拒绝', cancel: '取消', history: '历史', rewind: '回退', queue: '加入队列', edit: '编辑', answer: '回答',
  skip: '跳过', confirm: '确认', reject: '拒绝' }

export function terminalSmartKeys(tab) {
  if (tab?.type !== 'terminal' || tab.agentStatus?.restoredUnconfirmed) return []
  const set = resolveMobileTerminalTabSmartKeys(tab, [])
  return set?.keys.map((key) => ({ id: `${set.agentId}:${set.state}:${key.id}`, label: smartNames[key.name] ?? key.combo,
    combo: key.combo, writes: key.writes, primary: key.primary === true })) ?? []
}

export async function readTerminalShortcuts() {
  const [layout, custom] = await Promise.all([loadTerminalAccessoryLayout(), loadCustomKeys()])
  const terminalKeys = layout.orderedBuiltInIds.flatMap((id) => {
    const key = TERMINAL_ACCESSORY_KEY_DEFINITIONS.find((item) => item.id === id)
    return key ? [{ ...key, visible: layout.visibleBuiltInIds.includes(id), custom: false, enter: false }] : []
  }).concat(custom.map((key) => ({ ...key, visible: key.visible !== false, custom: true })))
  return { terminalKeys, smartRail: layout.smartRail === true }
}

export async function changeTerminalKeys(input) {
  if (input.action === 'smartRail') {
    const layout = await loadTerminalAccessoryLayout()
    return saveTerminalAccessoryLayout({ ...layout, smartRail: input.visible === true })
  }
  if (input.action === 'add') {
    const shortcut = input.mode === 'combo' ? buildTerminalShortcutKey({ key: input.key, modifiers: input.modifiers }) : null
    const bytes = input.mode === 'combo' ? shortcut?.bytes : input.mode === 'text' ? input.text : undefined
    if (typeof bytes !== 'string' || !bytes.trim() && input.mode === 'text' || bytes.length > 4096) {
      throw new Error('请输入有效的按键组合或发送文本。')
    }
    const label = shortcut?.label ?? (input.label.trim() || bytes.trim().slice(0, 12))
    if (label.length > 60) throw new Error('快捷键名称最多 60 个字符。')
    return updateStoredCustomKeys((keys) => [...keys, { id: randomUUID(), label, bytes, enter: input.mode === 'text' && input.enter }])
  }
  if (!['visible', 'remove', 'move'].includes(input.action)) throw new Error('无效的快捷键操作。')
  if (TERMINAL_ACCESSORY_KEY_DEFINITIONS.some((key) => key.id === input.id)) {
    const layout = await loadTerminalAccessoryLayout()
    if (input.action === 'visible') {
      return saveTerminalAccessoryLayout(setTerminalAccessoryBuiltInVisible(layout, input.id, input.visible))
    }
    if (input.action === 'move') {
      const ids = layout.orderedBuiltInIds.slice()
      const index = ids.indexOf(input.id)
      const target = index + input.direction
      if (index >= 0 && target >= 0 && target < ids.length) {
        ids.splice(target, 0, ids.splice(index, 1)[0])
        await saveTerminalAccessoryLayout(reorderTerminalAccessoryBuiltInIds(layout, ids))
      }
    }
    return
  }
  return updateStoredCustomKeys((keys) => {
    const index = keys.findIndex((key) => key.id === input.id)
    if (index < 0) return keys
    if (input.action === 'remove') return keys.filter((key) => key.id !== input.id)
    if (input.action === 'visible') return keys.map((key, at) => at === index ? { ...key, visible: input.visible } : key)
    const target = index + input.direction
    if (target < 0 || target >= keys.length) return keys
    keys.splice(target, 0, keys.splice(index, 1)[0])
    return keys
  })
}
