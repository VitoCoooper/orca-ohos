import { projectStructuredAgentStartItem } from 'orca-upstream/src/shared/native-chat/transcript/messages/structured-agent-start-projection'
import { isToolCallBlock, isToolResultBlock } from 'orca-upstream/src/shared/native-chat/native-chat-types'
import { pairNativeChatToolResults } from 'orca-upstream/src/shared/native-chat/tools/native-chat-tool-pairing'
import { nativeChatToolRunSentence } from 'orca-upstream/src/shared/native-chat/tools/native-chat-tool-run-sentence'
import { nativeChatToolRunOutcome } from 'orca-upstream/src/shared/native-chat/tools/native-chat-tool-run-outcome'
import { nativeChatToolCategory } from 'orca-upstream/src/shared/native-chat/tools/native-chat-tool-icon'
import { nativeChatFullCommand, nativeChatToolInputText } from 'orca-upstream/src/shared/native-chat/tools/native-chat-tool-input-text'
import { buildEditCards, nativeChatEditFilePatchText } from 'orca-upstream/src/shared/native-chat/tools/native-chat-edit-cards'
import { agentJournalItemSubagentId } from 'orca-upstream/src/shared/agent-session/journal/agent-session-journal-producer'
import { truncateToolDetail } from 'orca-upstream/src/shared/native-chat/tools/native-chat-tool-summary'
import { selectStructuredAgentSettledTurns } from 'orca-upstream/src/shared/agent-session/view/structured-agent-session-turn-timing'
import { nativeChatTurnMembership } from 'orca-upstream/src/shared/native-chat/transcript/turns/native-chat-turn-membership'
import { nativeChatTurnFold, nativeChatTurnFoldRow } from 'orca-upstream/src/shared/native-chat/transcript/folding/native-chat-turn-fold'
import { describeNativeChatTurnStatus } from 'orca-upstream/src/shared/native-chat/transcript/turns/native-chat-turn-status'
import { nativeChatQuietTurns } from 'orca-upstream/src/shared/native-chat/transcript/turns/native-chat-quiet-turns'
import { nativeChatEventPlan } from 'orca-upstream/src/shared/native-chat/transcript/events/native-chat-event-plan'
import { nativeChatRowRunsPullRequestCreate } from 'orca-upstream/src/shared/native-chat/tools/native-chat-opened-pull-requests'
import { nativeChatTurnDiffs } from 'orca-upstream/src/shared/native-chat/tools/native-chat-turn-diffs'
import { nativeChatTranscriptSettledTurns } from 'orca-upstream/src/shared/native-chat/transcript/turns/native-chat-terminal-turn'

const words = {
  read: ['正在读取', '已读取', '个文件'], search: ['正在搜索', '已搜索', '次'], listFiles: ['正在列出', '已列出', '个目录'],
  unknown: ['正在运行', '已运行', '条命令'], fileChange: ['正在编辑', '已编辑', '个文件'], webSearch: ['正在联网搜索', '已联网搜索', '次'],
  browser: ['正在使用浏览器', '已使用浏览器', '次'], mcpToolCall: ['正在调用', '已调用', '次集成'],
  subAgentActivity: ['正在运行', '已运行', '个子智能体'], todoList: ['正在更新', '已更新', '次计划'], other: ['正在调用', '已调用', '个工具']
}
const sentenceWords = {
  clause(category, count, live) {
    const [running, settled, unit] = words[category]
    return `${live ? running : settled} ${count} ${unit}`
  },
  pair: (first, second) => `${first}和${second}`,
  list: (leading, last) => `${leading.join('、')}和${last}`
}

function toolGroup(entries, live) {
  const blocks = entries.map(({ block }) => block)
  const { resultByCall, pairedResults } = pairNativeChatToolResults(blocks)
  const { editCards } = buildEditCards(blocks)
  const tools = entries.flatMap(({ id, block }) => {
    if (pairedResults.has(block)) return []
    const call = isToolCallBlock(block) ? block : null
    const result = call ? resultByCall.get(call) : block
    const category = call && nativeChatToolCategory(call.name, call.mcpIdentity, call.input)
    const command = call ? nativeChatFullCommand(call.input) ?? '' : ''
    const output = result?.output ?? ''
    const fullId = result?.fullOutputItemId ?? ''
    const files = editCards.get(call)?.files ?? []
    const path = category === 'fileChange' || category === 'read' ? nativeChatToolInputText(call.input, 'path') : null
    const failed = call?.state === 'failed' && call.endedAs !== 'interrupted' || result?.isError === true
    const status = [call?.state === 'running' && live ? '运行中' : call?.endedAs === 'interrupted' ? '已中断' : failed ? '失败' : '',
      Number.isFinite(call?.exitCode) ? `退出码 ${call.exitCode}` : '',
      Number.isFinite(call?.durationMs) ? `${call.durationMs} 毫秒` : ''].filter(Boolean).join(' · ')
    const detail = { command, output, preview: truncateToolDetail(output), fullId, status, failed,
      kind: category === 'fileChange' ? 'edit' : command ? 'command' : 'tool' }
    if (files.length) return files.map((file, index) => {
      const patch = nativeChatEditFilePatchText(file.lines)
      return { ...detail, id: `${id}:${index}`, title: file.path.split(/[\\/]/).at(-1) || file.path,
        path: file.path, verb: { edited: '编辑了', added: '新增了', deleted: '删除了', renamed: '重命名了' }[file.changeKind],
        added: file.added, removed: file.removed, output: patch,
        preview: truncateToolDetail(patch), note: file.truncated ? '差异内容已截断' : '' }
    })
    return [{ ...detail, id, title: command || path || call?.name || '工具输出', path: path ?? '', verb: '', added: 0, removed: 0 }]
  })
  const { failedCallCount, interruptedCallCount } = nativeChatToolRunOutcome(blocks, { activeTurnIsWorking: live })
  const summary = nativeChatToolRunSentence(blocks, { live }, sentenceWords) ?? '工具输出'
  const title = [summary, failedCallCount ? `${failedCallCount} 项失败` : '', interruptedCallCount ? `${interruptedCallCount} 项中断` : '']
    .filter(Boolean).join(' · ')
  return { id: `tools:${entries[0].id}`, revision: 0, kind: 'tools', role: '', title, text: '', canFork: false,
    toolKey: JSON.stringify([live, entries.map(({ id, revision }) => [id, revision])]), tools }
}

export function projectChatRows(items, toRow, forkIds, submissions, roomTurn) {
  const settled = roomTurn ? new Map() : selectStructuredAgentSettledTurns(items, submissions)
  const messages = items.map(projectStructuredAgentStartItem).filter(Boolean)
  const { turnKeys } = roomTurn ? { turnKeys: messages.map(() => roomTurn.id) } : nativeChatTurnMembership(messages, { items, submissions })
  return projectRows(items, messages, turnKeys, settled, toRow, forkIds, roomTurn)
}

export function projectTerminalChatRows(messages, toRow, revision) {
  const items = messages.map((message) => ({ itemId: message.id, revision: revision(message), body: { kind: 'message' } }))
  const { turnKeys } = nativeChatTurnMembership(messages)
  return projectRows(items, messages, turnKeys, nativeChatTranscriptSettledTurns(messages), toRow, new Set())
}

function projectRows(items, messages, turnKeys, settled, toRow, forkIds, roomTurn) {
  const rows = []
  const settledKeys = new Set([...settled].filter(([, timing]) => timing !== null).map(([key]) => key))
  if (roomTurn?.settled) settledKeys.add(roomTurn.id)
  const byId = new Map(items.map((item) => [item.itemId, item]))
  const messageIndexes = new Map(messages.map(({ id }, index) => [id, index]))
  const changedTurns = new Set(nativeChatTurnDiffs(messages, turnKeys).keys())
  messages.forEach((message, index) => {
    if (turnKeys[index] !== undefined && nativeChatRowRunsPullRequestCreate(message)) changedTurns.add(turnKeys[index])
  })
  const quiet = roomTurn ? undefined : nativeChatQuietTurns(messages, turnKeys, Object.fromEntries(settled), (key) => changedTurns.has(key))
  const workers = messages.flatMap((message) => message.agentStartDispatchId ? [{ dispatchId: message.agentStartDispatchId,
    address: null, chatSessionId: null }] : [])
  const planned = nativeChatEventPlan(messages, { turnKeys, workers, quiet, turnEndsDrawing: (key) => changedTurns.has(key) })
  const projections = new Map(planned.map((message, index) => [message.id, { message,
    hidden: quiet?.rows.has(index) || (roomTurn && message.role === 'user') }]))
  const ownership = new Map()
  if (settledKeys.size) {
    const { foldedRows } = nativeChatTurnFold({
      rows: planned.map((message, index) => nativeChatTurnFoldRow(message, turnKeys[index], undefined)),
      settledTurnKeys: settledKeys, expandedTurnKeys: new Set()
    })
    messages.forEach(({ id }, index) => {
      const key = turnKeys[index]
      if (settledKeys.has(key) && !quiet?.turns.has(key)) ownership.set(id, { turnKey: key, folded: foldedRows.has(index) })
    })
  }
  let entries = []
  let runScope = ''
  const flush = (trailing = false) => {
    if (!entries.length) return
    rows.push({ ...toolGroup(entries, trailing && entries.some(({ block }) => isToolCallBlock(block) && block.state === 'running')),
      ...entries[0].owner })
    entries = []
  }
  for (const item of items) {
    const projected = projections.get(item.itemId)
    if (projected?.hidden || projected?.message.mergedInto !== undefined) continue
    const message = projected?.message ?? null
    const owner = ownership.get(item.itemId)
    const scope = JSON.stringify([item.turnScope, agentJournalItemSubagentId(item), owner, turnKeys[message && messageIndexes.get(message.id)]])
    if (entries.length && (runScope !== scope || item.body.kind === 'turn')) flush()
    const blocks = message?.blocks ?? []
    if (!blocks.some((block) => isToolCallBlock(block) || isToolResultBlock(block))) {
      const row = toRow(item, message)
      if (row) {
        flush()
        if (message?.mergedEvents?.length) row.mergedEvents = message.mergedEvents.flatMap((earlier) => {
          const event = toRow(byId.get(earlier.id), earlier)
          return event ? [event] : []
        })
        if (row.mergedEvents?.length) row.eventKey = JSON.stringify(row.mergedEvents.map(({ id, revision }) => [id, revision]))
        rows.push({ ...owner, ...row, canFork: forkIds.has(row.id) })
      }
      continue
    }
    runScope = scope
    let prose = []
    let proseIndex = 0
    const flushProse = () => {
      if (!prose.length) return
      flush()
      const row = toRow(item, { ...message, blocks: prose })
      if (row) rows.push({ ...row, id: proseIndex === 0 ? row.id : `${row.id}:part:${proseIndex}`,
        canFork: proseIndex === 0 && forkIds.has(row.id), ...owner })
      proseIndex += 1
      prose = []
    }
    for (const [index, block] of blocks.entries()) {
      if (isToolCallBlock(block) || isToolResultBlock(block)) {
        flushProse()
        const toolOwner = owner && { turnKey: owner.turnKey, folded: true }
        if (entries.length && entries[0].owner?.folded !== toolOwner?.folded) flush()
        entries.push({ id: `${item.itemId}:${index}`, revision: item.revision, block, owner: toolOwner })
      } else prose.push(block)
    }
    flushProse()
  }
  flush(true)
  const collapsible = new Set(rows.filter((row) => row.folded).map((row) => row.turnKey))
  const bars = new Set()
  return rows.flatMap((row) => {
    const timing = settled.get(row.turnKey)
    if (!timing || bars.has(row.turnKey)) return [row]
    bars.add(row.turnKey)
    const { key, duration } = describeNativeChatTurnStatus({ ...timing, elapsedSeconds: 0 })
    const label = { workedFor: '工作了', interruptedAfter: '工作后中断', failedAfter: '工作后失败' }[key]
    const bar = { id: `turn:${row.turnKey}`, turnKey: row.turnKey, kind: 'turn-status', role: '', title: `${label} ${duration}`,
      text: '', revision: timing.workedSeconds, canFork: false, collapsible: collapsible.has(row.turnKey) }
    return row.id === row.turnKey && row.role === 'user' ? [row, bar] : [bar, row]
  })
}
