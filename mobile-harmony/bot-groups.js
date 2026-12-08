import { AppState } from './platform/react-native.js'
import { randomUUID } from './platform/crypto.js'
import { groupList, groupRead, groupSend, groupStop, groupNewThread, groupCreate, groupUpdate, groupDelete, groupReorder } from 'orca-upstream/mobile/src/bots/bot-group-operations'
import { botUpdate } from 'orca-upstream/mobile/src/bots/bot-sheet-operations'
import { botsListRead } from 'orca-upstream/mobile/src/bots/host-bots-operations'
import { BOT_NAME_MAX_LENGTH, isBotAgent } from 'orca-upstream/src/shared/bot-types'
import { sortBotsBySidebarOrder } from 'orca-upstream/src/shared/bots/bot-homes'
import { startHostBotRefresh } from 'orca-upstream/mobile/src/bots/host-bot-refresh'
import { botGroupRoomConcerned } from 'orca-upstream/src/shared/bots/bot-change-scope'
import { botGroupDraftAudience, botGroupReplyDraft, formatBotGroupAudience, remoteMemberKey } from 'orca-upstream/src/shared/bots/bot-group-mentions'
import { botGroupOperationAdmitted, indexBotGroupJournal, withBotGroupTurnAnswer, botGroupTurnReplyText } from 'orca-upstream/src/shared/bots/bot-group'
import { botGroupRoomOrder } from 'orca-upstream/src/shared/bots/bot-group-room-order'
import { describeNativeChatTurnStatus } from 'orca-upstream/src/shared/native-chat/transcript/turns/native-chat-turn-status'
import { stripSentImagePromptMarkers } from 'orca-upstream/src/shared/native-chat/transcript/images/native-chat-sent-image-prompt-markers'
import { oldestStructuredAgentSessionCursor } from 'orca-upstream/src/shared/agent-session/view/live-read/structured-agent-session-reducer'
import { AGENT_SESSION_PROMPT_CANCEL_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/lifecycle/stopping/agent-session-stop-capabilities'
import { applyMentionSuggestion, matchMentionTrigger } from 'orca-upstream/src/shared/native-chat/input/composer/native-chat-composer-autocomplete'
import { nativeChatRoomNameMatches, rankNativeChatRoomMembers } from 'orca-upstream/src/shared/native-chat/input/native-chat-room-mentions'
import { BOTS_GROUP_ATTACHMENTS_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/bot-runtime-capabilities'
import { AGENT_SESSION_MESSAGE_IMAGE_MAX_COUNT, isAgentSessionAttachmentStorePath } from 'orca-upstream/src/shared/agent-session/agent-session-attachments'
import { readHostStatusReply } from 'orca-upstream/mobile/src/query/host-status-query'
import { readProbedHostCapabilities } from 'orca-upstream/mobile/src/transport/connection/host-status-probe-operations'
import { readHostChatImage } from 'orca-upstream/mobile/src/session/native-chat/visual/mobile-native-chat-image-preview'
import { createStructuredChat, pickChatAttachment, toRow } from './chat.js'
import { projectChatRows } from './chat-tools.js'

const options = { failWhenDisconnected: true, timeoutMs: 15000 }
const remoteRows = (group) => (group.remoteMembers ?? []).map((member) => ({
  id: remoteMemberKey(member), title: member.name, detail: member.computer
}))
export function insertGroupMention(draft, caret, name) {
  return applyMentionSuggestion(draft, caret, name, `@${name}`, (query) => nativeChatRoomNameMatches([{ name }], query))
}

function roomRow(group) {
  return { id: group.id, title: group.name, detail: group.latest?.text ?? '', revision: group.revision,
    bots: group.members.map((row) => row.botId), remoteMembers: remoteRows(group),
    reply: group.replyMode.kind, defaultBot: group.replyMode.botId ?? '' }
}

export function manageBotGroups(client) {
  let generation
  let bots = new Set()
  let groups = new Map()
  let disposed = false
  const current = () => !disposed && client.getState() === 'connected' && generation === client.getGeneration()
  const beforeSend = () => { if (!current()) throw new Error('连接已变更，请刷新群聊列表。') }
  const write = { ...options, beforeSend }
  const session = {
    async load() {
      const started = client.getGeneration()
      const [rooms, listing] = await Promise.all([
        groupList.request(client, {}, options).then(groupList.interpret),
        botsListRead.request(client, {}, options).then(botsListRead.interpret)
      ])
      if (!listing.accepted || !listing.value.enabled) throw new Error('此电脑的 Bots 当前不可用。')
      if (disposed || client.getState() !== 'connected' || started !== client.getGeneration()) throw new Error('连接已变更，请刷新群聊。')
      generation = started
      groups = new Map(rooms.groups.map((group) => [group.id, group]))
      bots = new Set(listing.value.bots.map((bot) => bot.id))
      const ordered = sortBotsBySidebarOrder([
        ...listing.value.bots.map((bot) => ({ ...bot, kind: 'bot', key: `bot:${bot.id}` })),
        ...rooms.groups.map((group) => ({ ...group, kind: 'group', key: `group:${group.id}` }))
      ])
      const order = listing.value.view.sortBy === 'manual' ? ordered.map((entry) => ({ id: entry.key, title: entry.name,
        detail: entry.kind === 'group' ? '群聊' : '', rank: entry.sidebarOrder ?? null })) : []
      return { rooms: rooms.groups.map(roomRow), bots: listing.value.bots.map((bot) => ({ id: bot.id, title: bot.name, detail: '' })), order }
    },
    async reorder(shown, moved) {
      beforeSend()
      const started = generation
      const { order } = await session.load()
      if (generation !== started) throw new Error('连接已变更，请刷新群聊列表。')
      if (order.length < 2 || order.length !== shown.length || order.length !== moved.length ||
        new Set(moved).size !== order.length || order.some(({ id, rank }, index) => id !== shown[index].id || rank !== shown[index].rank) ||
        order.some(({ id }) => !moved.includes(id))) throw new Error('Bot 排序已变更，请刷新。')
      const knownRanks = order.flatMap(({ rank }) => rank === null ? [] : [rank])
      const slots = new Set(knownRanks).size === order.length ? knownRanks.sort((a, b) => a - b) : order.map((_, index) => index)
      const results = await Promise.allSettled(moved.map(async (key, index) => {
        const sidebarOrder = slots[index]
        if (key.startsWith('bot:')) {
          const botId = key.slice(4)
          const result = botUpdate.interpret(await botUpdate.request(client, { botId, updates: { sidebarOrder } }, write))
          if (result.bot.id !== botId || result.bot.sidebarOrder !== sidebarOrder) throw new Error('桌面未确认 Bot 顺序。')
        } else {
          groupReorder.interpret(await groupReorder.request(client, { groupId: key.slice(6), sidebarOrder }, write))
        }
      }))
      if (results.some(({ status }) => status === 'rejected')) throw new Error('部分排序未确认，请核对刷新后的顺序。')
      return session.load()
    },
    async save(input) {
      beforeSend()
      const group = groups.get(input.id)
      if (input.id && group?.revision !== input.revision) throw new Error('群聊已修改，请刷新。')
      const name = input.name.trim()
      const botIds = [...new Set(input.bots)]
      if (!name || name.length > BOT_NAME_MAX_LENGTH || botIds.length < (group ? 1 : 2) || botIds.some((id) => !bots.has(id))) {
        throw new Error('请检查群聊名称和成员。')
      }
      const result = group ? groupUpdate.interpret(await groupUpdate.request(client, {
        groupId: group.id, revision: input.revision, name, botIds
      }, write)) : groupCreate.interpret(await groupCreate.request(client, { name, botIds }, write))
      beforeSend()
      groups.set(result.group.id, result.group)
      return roomRow(result.group)
    },
    async reply(id, revision, kind, botId) {
      beforeSend()
      const group = groups.get(id)
      if (group?.revision !== revision) throw new Error('群聊已修改，请刷新。')
      if (!['all', 'mentions', 'bot'].includes(kind) || (kind === 'bot' && !group.members.some((row) => row.botId === botId))) {
        throw new Error('请选择群聊内的 Bot。')
      }
      const replyMode = kind === 'bot' ? { kind, botId } : { kind }
      const result = groupUpdate.interpret(await groupUpdate.request(client, { groupId: id, revision, replyMode }, write))
      beforeSend()
      groups.set(id, result.group)
      return roomRow(result.group)
    },
    async remove(id) {
      beforeSend()
      if (!groups.has(id)) throw new Error('群聊已不可用，请刷新。')
      groupDelete.interpret(await groupDelete.request(client, { groupId: id }, write))
      if (current()) groups.delete(id)
    },
    dispose() { disposed = true }
  }
  return session
}

export function openBotGroup(client, groupId, threadId, publish, report, device) {
  const route = { groupId, ...(threadId ? { threadId } : {}) }
  let closed = false
  let listed = false
  let group
  let bots = []
  let messages = []
  let hasOlder = false
  let sequence = 0
  let mediaGeneration
  let mediaSession
  let pending
  let roomGeneration
  let canCancel = false
  let visibleImages = new Set()
  const readers = new Map()
  const attachments = new Map()
  const imageReads = new AbortController()

  function memberTurn(turn) {
    const candidate = readers.get(turn.sessionId)
    const reader = candidate?.botId === turn.botId && !turn.revoked ? candidate : undefined
    const items = turn.frozenItems ?? reader?.turnItems?.(turn.operationId, turn.workerDispatchIds) ?? []
    const clock = items.find((item) => item.body.kind === 'turn')?.body
    const working = clock?.state === 'running' && !turn.revoked
    const done = clock ? !working : turn.reply !== undefined
    const queued = reader?.queued?.some((row) => row.messageId === turn.operationId || row.clientMessageId === turn.operationId)
    const { key, duration } = describeNativeChatTurnStatus({
      workedSeconds: working ? null : (clock?.durationMs ?? ((clock?.completedAt ?? 0) - (clock?.startedAt ?? 0))) / 1000,
      verdict: clock?.outcome, elapsedSeconds: 0
    })
    const status = turn.revoked && clock?.state !== 'completed' ? '成员已移除' : clock ?
      working ? '正在工作' : `${{ workedFor: '工作了', failedAfter: '工作后失败', interruptedAfter: '工作后中断' }[key]} ${duration}` :
      queued ? '排队中' : turn.error ? '未启动' : done ? '已完成' : '正在启动…'
    const rows = projectChatRows(items, toRow, new Set(), [], { id: turn.operationId, settled: done })
    const replyRow = (id, text) => ({ id, revision: 0, kind: 'message', role: 'assistant', title: '', text, canFork: false })
    if (!rows.length && turn.reply) {
      const text = botGroupTurnReplyText(turn.reply)
      if (text) rows.push(replyRow(`${turn.operationId}:saved`, text))
    }
    const insertAnswer = (list) => withBotGroupTurnAnswer(list.filter((row) => row.role === 'assistant').map(({ id, text }) =>
      ({ id, role: 'assistant', blocks: [{ type: 'text', text }] })), turn).filter((row) => row.id === `${turn.operationId}:answer`)
      .map(({ id, blocks }) => replyRow(id, blocks[0].text))
    const sample = reader?.journal?.hostClock
    const startedAt = working && clock.startedAt && sample ? sample.receivedAt - Math.max(0, sample.hostNow - clock.startedAt) : 0
    return { id: turn.operationId, botId: turn.botId, name: turn.botName, status, error: turn.error ?? '',
      startedAt, at: clock?.completedAt ?? 0,
      canStop: !!reader && currentMember(reader) && !turn.error && (working || !done),
      canReply: !!reader && !working && (done || !!turn.error || rows.length > 0),
      rows, answer: insertAnswer(rows), foldedAnswer: insertAnswer(rows.filter((row) => !row.folded)) }
  }

  function loadMissingTurns() {
    for (const reader of readers.values()) {
      const journal = reader.journal
      const cursor = journal && oldestStructuredAgentSessionCursor(journal)
      if (!reader.available || !currentMember(reader) || !journal?.hasOlder || !cursor || reader.loading ||
        (reader.lastCursor?.epoch === cursor.epoch && reader.lastCursor.sequence === cursor.sequence)) continue
      if (!messages.some((post) => post.turns.some((turn) => turn.sessionId === reader.sessionId && turn.botId === reader.botId &&
        !turn.revoked && !turn.frozenItems && botGroupOperationAdmitted(journal, turn.operationId) && !reader.turnItems(turn.operationId).length))) continue
      reader.lastCursor = cursor
      reader.loading = true
      void reader.chat.older().catch((error) => { if (currentMember(reader)) report(error.message) })
        .finally(() => { reader.loading = false })
    }
  }

  function emit() {
    if (closed || !group) return
    const rows = botGroupRoomOrder(messages).map((row) => ({ id: row.id, title: row.author.kind === 'owner' ? '你' : row.author.name,
      detail: stripSentImagePromptMarkers(row.text, row.images?.length ?? 0), owner: row.author.kind === 'owner', at: row.createdAt,
      images: (row.images ?? []).map(({ path, name }) => ({ path, label: name, uri: '' })),
      turns: row.turns.map(memberTurn), remote: (row.remoteAsks ?? []).map((ask) => ({ id: ask.requestId, title: ask.name,
        status: ask.reply?.kind === 'answer' ? '已答复' : ask.reply?.kind === 'notice' ? '不会答复' : ask.stopped ? '已停止等待' :
          { sent: '等待答复', sending: '正在发送…', failed: '发送失败', unknown: '发送未确认' }[ask.state],
        detail: ask.reply?.kind === 'answer' ? ask.reply.text : ask.error ?? '', shortened: ask.reply?.truncated === true })) }))
    const paths = (row) => [...(row.images ?? []).map((image) => image.path), ...(row.mergedEvents ?? []).flatMap(paths)]
    visibleImages = new Set(rows.flatMap((post) => [...paths(post), ...post.turns.flatMap((turn) => turn.rows.flatMap(paths))]))
    publish({ name: group.name, messages: rows, hasOlder, canAttach: listed && !!mediaSession,
      prompts: group.members.flatMap(({ sessionId }) => {
        const reader = readers.get(sessionId)
        return reader?.prompt && currentMember(reader) ? [{ sessionId, name: reader.name, prompt: reader.prompt }] : []
      }),
      threads: (group.threads ?? []).map(({ id, title }) => ({ id, title: title || '对话', detail: '' })) })
    loadMissingTurns()
  }

  function currentMember(reader) {
    return !closed && listed && client.getState() === 'connected' && roomGeneration === client.getGeneration() &&
      readers.get(reader.sessionId) === reader && group.members.some((member) => member.botId === reader.botId && member.sessionId === reader.sessionId)
  }

  function reconcileReaders() {
    for (const [id, reader] of readers) {
      if (currentMember(reader) && bots.some((bot) => bot.id === reader.botId && bot.agent === reader.agent)) continue
      readers.delete(id)
      reader.chat.dispose()
    }
    if (closed || !listed || client.getState() !== 'connected' || roomGeneration !== client.getGeneration()) return
    for (const member of group.members) {
      const bot = bots.find((row) => row.id === member.botId)
      if (!bot || !isBotAgent(bot.agent)) continue
      const existing = readers.get(member.sessionId)
      if (existing) { existing.name = bot.name; continue }
      const reader = { ...member, name: bot.name, agent: bot.agent, prompt: null }
      readers.set(member.sessionId, reader)
      reader.chat = createStructuredChat(client, member.sessionId, '', bot.agent, device, ({ prompt, journal, available, queued }) => {
        if (!currentMember(reader)) return
        if (reader.journal?.items !== journal.items || reader.journal?.submissions !== journal.submissions) {
          reader.turnItems = indexBotGroupJournal(journal)
          if (reader.journal?.epoch !== journal.epoch) reader.lastCursor = undefined
        }
        reader.journal = journal
        reader.available = available
        reader.queued = queued
        reader.prompt = prompt
        emit()
      }, report, undefined, undefined, undefined, () => !currentMember(reader), undefined, () => canCancel)
    }
  }

  function promptChat(sessionId, itemId, revision, kind) {
    const reader = readers.get(sessionId)
    if (!reader || !currentMember(reader) || reader.prompt?.itemId !== itemId || reader.prompt.revision !== revision || reader.prompt.kind !== kind) {
      throw new Error('这条群聊请求已变更，请核对后再答复。')
    }
    return reader.chat
  }

  function merge(newMessages) {
    const byId = new Map(messages.map((row) => [row.id, row]))
    for (const row of newMessages) byId.set(row.id, row)
    messages = [...byId.values()].sort((a, b) => a.sequence - b.sequence)
  }

  async function refresh(changed) {
    if (closed || changed && !botGroupRoomConcerned(changed, groupId)) return
    const request = ++sequence
    try {
      const generation = client.getGeneration()
      const [page, listing, status] = await Promise.all([
        groupRead.request(client, route).then(groupRead.interpret),
        botsListRead.request(client, {}, options).then(botsListRead.interpret).catch(() => null),
        readHostStatusReply(client, options).then(readProbedHostCapabilities).catch(() => null)
      ])
      if (closed || request !== sequence || generation !== client.getGeneration() || client.getState() !== 'connected') return
      if (page.group.id !== groupId) throw new Error('桌面返回了其他群聊。')
      group = page.group
      canCancel = status?.includes(AGENT_SESSION_PROMPT_CANCEL_RUNTIME_CAPABILITY) === true
      mediaSession = status?.includes(BOTS_GROUP_ATTACHMENTS_RUNTIME_CAPABILITY) ? group.members[0]?.sessionId : undefined
      mediaGeneration = generation
      if (listing?.accepted) bots = listing.value.bots
      if (!messages.length || page.messages[0]?.sequence <= messages[0]?.sequence) hasOlder = page.hasEarlier
      merge(page.messages)
      listed = true
      roomGeneration = generation
      reconcileReaders()
      report('')
      emit()
    } catch (error) {
      if (!closed && request === sequence) {
        listed = false
        reconcileReaders()
        emit()
        report(error.message || '无法读取 Bots 群聊。')
      }
    }
  }

  const stopRefresh = startHostBotRefresh({ client, appState: AppState, refresh, listed: () => listed,
    interest: () => ({ kinds: ['groups'] }) })
  const offState = client.onStateChange((state) => {
    if (state === 'connected' && roomGeneration === client.getGeneration()) return
    listed = false
    reconcileReaders()
    emit()
  })
  return {
    async approve(sessionId, itemId, revision, optionId) {
      await promptChat(sessionId, itemId, revision, 'approval').approve(itemId, revision, optionId)
    },
    async answer(sessionId, itemId, revision, answers) {
      await promptChat(sessionId, itemId, revision, 'question').answer(itemId, revision, answers)
    },
    async cancelPrompt(sessionId, itemId, revision, kind) {
      await promptChat(sessionId, itemId, revision, kind).cancelPrompt(itemId, revision, kind)
    },
    replyDraft(botId, draft) {
      return !closed && listed && group ? botGroupReplyDraft(botId, draft, group, bots) : draft
    },
    mentions(draft, caret) {
      if (closed || !group) return []
      const local = bots.filter((bot) => group.members.some((member) => member.botId === bot.id))
        .map((bot) => ({ id: bot.id, title: bot.name, detail: '' }))
      const members = [...local, ...remoteRows(group), { id: '@everyone', title: 'everyone', detail: '所有成员' }]
      const names = members.map((member) => ({ key: member.id, name: member.title }))
      const trigger = matchMentionTrigger(draft.slice(0, caret), (query) => nativeChatRoomNameMatches(names, query))
      if (!trigger) return []
      const byId = new Map(members.map((member) => [member.id, member]))
      return rankNativeChatRoomMembers(names, trigger.query).matches.map((match) => byId.get(match.value))
    },
    audience(draft) {
      if (closed || !group) return ''
      return formatBotGroupAudience(botGroupDraftAudience(draft, group, bots), group, bots, (key, fallback, values) => ({
        'bots.groups.correctMention': '请确认提及的成员', 'bots.groups.allBots': '所有成员',
        'bots.groups.onlyWhenMentioned': '仅被提及的成员', 'bots.groups.unavailableBot': '成员不可用',
        'bots.groups.allBotsCount': `所有成员 · ${values?.count}`, 'bots.groups.mentionedCount': `已提及 ${values?.count} 人`
      })[key] ?? fallback)
    },
    async attach() {
      const sessionId = mediaSession
      const generation = mediaGeneration
      const check = () => {
        if (closed || !sessionId || mediaSession !== sessionId || generation !== client.getGeneration() || client.getState() !== 'connected') {
          throw new Error('此群聊或桌面连接已变更，无法添加图片。')
        }
      }
      if (attachments.size >= AGENT_SESSION_MESSAGE_IMAGE_MAX_COUNT) throw new Error('已达到图片数量上限。')
      const item = await pickChatAttachment(client, device, sessionId, 'library', true, check)
      if (!item) return null
      attachments.set(item.id, item.path)
      return { id: item.id, name: item.name }
    },
    remove(id) { attachments.delete(id) },
    async readImage(path) {
      if (closed || !listed || !isAgentSessionAttachmentStorePath(path) || !visibleImages.has(path)) return ''
      const generation = client.getGeneration()
      const source = await readHostChatImage({ client, worktreeId: '' }, path, imageReads.signal)
      return !closed && listed && visibleImages.has(path) && generation === client.getGeneration() ? source ?? '' : ''
    },
    async send(text, selected = []) {
      if (closed || !group) throw new Error('群聊尚未就绪。')
      text = text.trim()
      if ((!text && !selected.length) || text.length > 100000) throw new Error('消息为空或太长。')
      if (new Set(selected).size !== selected.length || selected.some((id) => !attachments.has(id)) || (selected.length && !mediaSession)) {
        throw new Error('此群聊不支持所选图片，请移除后重试。')
      }
      const revision = group.revision
      const generation = client.getGeneration()
      const current = () => {
        if (closed || group?.revision !== revision || generation !== client.getGeneration() || client.getState() !== 'connected') {
          throw new Error('连接或群聊成员已变更，请核对后重试。')
        }
      }
      current()
      const images = selected.map((id) => attachments.get(id))
      const fingerprint = JSON.stringify([text, images])
      if (pending?.fingerprint !== fingerprint) pending = { fingerprint, id: randomUUID() }
      const messageId = pending.id
      const reply = await groupSend.request(client, { ...route, revision, messageId, text,
        ...(images.length ? { images } : {}) }, { ...options, beforeSend: current })
      if (closed) return
      if (!reply.ok) pending = undefined
      const { message } = groupSend.interpret(reply)
      if (message.id !== messageId || message.groupId !== groupId || (message.threadId ?? '') !== (threadId ?? '')) {
        throw new Error('桌面未确认这条消息，请先核对。')
      }
      pending = undefined
      selected.forEach((id) => attachments.delete(id))
      merge([message])
      emit()
    },
    async older() {
      const beforeSequence = messages[0]?.sequence
      const generation = roomGeneration
      if (closed || !listed || !hasOlder || beforeSequence === undefined) return
      const page = groupRead.interpret(await groupRead.request(client, { ...route, beforeSequence }))
      if (closed || !listed || generation !== client.getGeneration() || page.group.id !== groupId || messages[0]?.sequence !== beforeSequence) return
      hasOlder = page.hasEarlier
      merge(page.messages)
      emit()
    },
    async stop(operationId) {
      const generation = roomGeneration
      const check = () => {
        if (closed || !listed || generation !== client.getGeneration() || client.getState() !== 'connected') throw new Error('群聊已变更。')
        const turn = operationId && messages.flatMap((post) => post.turns).find((row) => row.operationId === operationId)
        if (operationId && (!turn || !memberTurn(turn).canStop)) throw new Error('该成员回合已变更。')
        return turn?.botId
      }
      const botId = check()
      const result = groupStop.interpret(await groupStop.request(client, { ...route, ...(botId ? { botId } : {}) }, { ...options, beforeSend: check }))
      const refused = result.results.find((entry) => !entry.ok)
      if (refused) throw new Error(refused.refusal?.message || '桌面没有确认停止。')
    },
    async newThread() {
      const result = groupNewThread.interpret(await groupNewThread.request(client, { groupId }, options))
      return result.threadId
    },
    dispose() {
      if (closed) return
      closed = true
      imageReads.abort()
      stopRefresh()
      offState()
      reconcileReaders()
    }
  }
}
