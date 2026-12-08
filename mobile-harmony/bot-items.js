import { BotItemShowReadSchema, BotItemsListReadSchema } from 'orca-upstream/src/shared/bots/bot-item-schema'
import { BotChatTreeReadSchema } from 'orca-upstream/src/shared/bots/bot-chat-tree-schema'
import { botItemCommentImages, botItemPickerStatuses, BOT_ITEM_LIMITS } from 'orca-upstream/src/shared/bots/bot-items'
import { AGENT_SESSION_MESSAGE_IMAGE_MAX_COUNT, botItemAttachmentTarget, isAgentSessionAttachmentStorePath } from 'orca-upstream/src/shared/agent-session/agent-session-attachments'
import { stripSentImagePromptMarkers } from 'orca-upstream/src/shared/native-chat/transcript/images/native-chat-sent-image-prompt-markers'
import { readHostChatImage } from 'orca-upstream/mobile/src/session/native-chat/visual/mobile-native-chat-image-preview'
import { botItemStatusFields } from 'orca-upstream/src/shared/bots/bot-item-status-fields'
import { botItemAnswersText, botItemAnswerWords } from 'orca-upstream/src/shared/bots/bot-item-answer-lines'
import { botItemQuestionShape } from 'orca-upstream/src/shared/bots/bot-item-ask'
import { botItemActivity, botItemWaitEntryKey, botItemWorkerStopReason } from 'orca-upstream/src/shared/bots/bot-item-activity'
import { botItemAskCardKey, botItemAskCardDraftsClock, readBotItemAskCardDraft, saveBotItemAskCardDraft,
  retireBotItemAskCardDraft, retireClosedBotItemAskCardDrafts } from 'orca-upstream/mobile/src/bots/items/bot-item-ask-card-drafts'
import { botItemWaitingAsk, botItemHostWaitingAsk } from 'orca-upstream/src/shared/bots/bot-item-question-answers'
import { BOTS_ITEMS_RUNTIME_CAPABILITY, BOTS_ITEM_WAITING_CAPABILITY, BOTS_ITEM_CANCEL_NO_REASON_CAPABILITY,
  BOTS_ITEM_COMMENT_REQUEST_ID_RUNTIME_CAPABILITY, BOTS_ITEM_COMMENT_QUESTION_ID_RUNTIME_CAPABILITY,
  BOTS_ITEM_COMMENT_PLAIN_RUNTIME_CAPABILITY, BOTS_ITEM_COMMENT_ATTACHMENTS_RUNTIME_CAPABILITY,
  BOTS_ITEM_ATTACHMENT_STAGING_RUNTIME_CAPABILITY, BOTS_ITEM_COMMENT_SKIPPED_RUNTIME_CAPABILITY,
  BOTS_ITEM_COMMENT_SKILLS_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/bot-runtime-capabilities'
import { SKILL_DISCOVER_WORKSPACE_CAPABILITY } from 'orca-upstream/src/shared/skills/capabilities/skill-install-capability'
import { nativeChatSkillDiscoveryRead } from 'orca-upstream/mobile/src/session/native-chat/composer/skills/mobile-native-chat-skill-operations'
import { isNativeChatSkillForAgent } from 'orca-upstream/src/shared/native-chat/input/commands/native-chat-skill-visibility'
import { buildNativeChatPickerItems } from 'orca-upstream/src/shared/native-chat/input/composer/native-chat-picker-items'
import { applyPickerSuggestion } from 'orca-upstream/src/shared/native-chat/input/composer/native-chat-picker-triggers'
import { pickedSkillsInText } from 'orca-upstream/src/shared/agent-session/requests/structured-agent-session-send-mutation'
import { readProbedHostCapabilities } from 'orca-upstream/mobile/src/transport/connection/host-status-probe-operations'
import { botHomeWorktreeId } from 'orca-upstream/mobile/src/bots/host-bots-read'
import { randomUUID } from './platform/crypto.js'
import { chatSkillTrigger, pickChatAttachment } from './chat.js'

const labels = { needs_you: '需要你处理', working: '进行中', waiting: '等待中', planned: '计划中', done: '已完成', canceled: '已取消' }
const eventLabels = { made: '创建', edited: '编辑', status: '更新状态', commented: '留言', linked: '添加关联', snoozed: '稍后提醒', unsnoozed: '恢复提醒' }

export function openBotItems(port, bot, executionHost, device, pairedHostId) {
  const generation = port.getGeneration()
  let caps
  let visible = new Map()
  let detail
  let activity = []
  let ask
  let loaded = false
  const hostKey = JSON.stringify([pairedHostId, executionHost ?? ''])
  const draftKey = (uid) => botItemAskCardKey(hostKey, bot.id, uid)
  let skillCatalog
  let skillMatches
  const pickedSkills = new Map()
  const pendingComments = new Map()
  const attachments = new Map()
  const visibleImages = new Set()
  let imageReads = new AbortController()
  const guard = () => {
    if (port.getState() !== 'connected' || port.getGeneration() !== generation) throw new Error('连接已变更，请重新打开待办。')
  }
  async function request(method, params, schema, write = false) {
    guard()
    const reply = await port.sendRequest(method, params, { failWhenDisconnected: true, beforeSend: guard, timeoutMs: 12000 })
      .catch((error) => { throw new Error(write ? '桌面未确认操作，请刷新后核对。' : error.message) })
    guard()
    if (!reply.ok) {
      if (method === 'bots.items.owner.comment') pendingComments.delete(params.item)
      throw new Error(reply.error?.message || '桌面拒绝了此操作。')
    }
    if (!schema) return reply.result
    const parsed = schema.safeParse(reply.result)
    if (!parsed.success) throw new Error('无法读取桌面返回的待办数据。')
    return parsed.data
  }
  const project = (item) => ({ uid: item.uid, number: item.number, title: item.title, status: item.status, label: labels[item.status],
    description: item.description ?? '', doneMeans: item.doneMeans ?? '', closeNote: item.closeNote ?? '', wait: item.wait?.text ?? '',
    question: item.question?.text ?? '', chat: item.chat.title ?? '', snoozedUntil: item.snoozedUntil ?? 0 })
  const selected = (uid) => {
    if (!visible.has(uid) || detail?.uid !== uid) throw new Error('待办已变更，请重新打开。')
    return detail
  }
  function confirmWrite(reply, uid) {
    if (!Array.isArray(reply?.items) || !reply.items.some((item) => item?.uid === uid)) {
      throw new Error('桌面未确认操作，请刷新后核对。')
    }
  }
  const statuses = () => botItemPickerStatuses(caps?.includes(BOTS_ITEM_WAITING_CAPABILITY) === true)
    .map((id) => ({ id, title: labels[id], detail: '' }))
  const currentQuestion = (item) => ask?.id ?? (item.status === 'needs_you' ? item.question?.eventId || '' : '')
  const openAsk = (item) => {
    if (item.status === 'done' || item.status === 'canceled') return undefined
    const waiting = botItemWaitingAsk(item, activity)
    const id = waiting?.askId ?? botItemHostWaitingAsk(item)
    const stored = !waiting && id && item.question?.eventId === id && !activity.some((event) => event.id === id)
      ? item.question.decisions : undefined
    const shape = waiting?.shape ?? (Array.isArray(stored) && stored.length && stored.every((decision) =>
      typeof decision?.question === 'string' && Array.isArray(decision.replies) && decision.replies.every((reply) => typeof reply?.label === 'string'))
      ? { body: '', decisions: stored } : undefined)
    if (!id || !shape) return undefined
    const open = shape.decisions.flatMap((_, index) => !waiting?.answers[index] ? [index] : [])
    if (open.length) return { id, shape, open }
  }
  async function comment(uid, text, questionId, selectedImages, skipped) {
    const item = selected(uid)
    if (questionId && questionId !== currentQuestion(item)) throw new Error('提问已变更，请刷新后再回答。')
    const plain = !questionId && caps.includes(BOTS_ITEM_COMMENT_PLAIN_RUNTIME_CAPABILITY)
    if (!questionId && currentQuestion(item) && !plain) throw new Error('此电脑不支持在提问期间单独留言。')
    const value = text.trim()
    if ((!value && !selectedImages.length) || value.length > BOT_ITEM_LIMITS.text) throw new Error('留言为空或太长。')
    if (selectedImages.length && (!attachmentTarget(item) || selectedImages.length > AGENT_SESSION_MESSAGE_IMAGE_MAX_COUNT ||
      new Set(selectedImages).size !== selectedImages.length || selectedImages.some((id) => !attachments.has(id)))) throw new Error('请重新选择此待办的图片。')
    const images = selectedImages.map((id) => attachments.get(id))
    const skills = !questionId && caps.includes(BOTS_ITEM_COMMENT_SKILLS_RUNTIME_CAPABILITY)
      ? pickedSkillsInText(value, pickedSkills.get(uid) ?? [], ['$', '/']) : []
    const fingerprint = JSON.stringify([value, questionId, plain, images, skipped, skills])
    let entry = pendingComments.get(uid)
    if (!entry || entry.fingerprint !== fingerprint) {
      entry = { fingerprint, id: randomUUID() }
      pendingComments.set(uid, entry)
    } else if (!caps.includes(BOTS_ITEM_COMMENT_REQUEST_ID_RUNTIME_CAPABILITY)) {
      throw new Error('上一条留言未获确认，请先核对活动记录。')
    }
    const result = await request('bots.items.owner.comment', { item: uid, text: value,
      ...(images.length ? { images } : {}),
      ...(skills.length ? { skills } : {}),
      ...(questionId && caps.includes(BOTS_ITEM_COMMENT_QUESTION_ID_RUNTIME_CAPABILITY) ? { questionId } : {}),
      ...(plain ? { plain: true } : {}),
      ...(skipped.length && caps.includes(BOTS_ITEM_COMMENT_SKIPPED_RUNTIME_CAPABILITY) ? { skipped } : {}),
      ...(caps.includes(BOTS_ITEM_COMMENT_REQUEST_ID_RUNTIME_CAPABILITY) ? { requestId: entry.id } : {}) }, null, true)
    if (result?.eventId === null) { pendingComments.delete(uid); throw new Error('桌面未添加留言，请刷新后核对。') }
    if (typeof result?.eventId !== 'string' || !result.eventId) throw new Error('桌面未确认留言，请刷新后核对。')
    pendingComments.delete(uid)
    selectedImages.forEach((id) => attachments.delete(id))
    if (!questionId) pickedSkills.delete(uid)
    else if (pairedHostId) saveBotItemAskCardDraft(draftKey(uid), questionId, {})
  }
  const attachmentTarget = (item) => !caps.includes(BOTS_ITEM_COMMENT_ATTACHMENTS_RUNTIME_CAPABILITY) ? ''
    : caps.includes(BOTS_ITEM_ATTACHMENT_STAGING_RUNTIME_CAPABILITY) ? botItemAttachmentTarget(item.uid)
    : item.chat.gone ? '' : item.chat.id
  const clearAttachments = () => {
    attachments.clear()
    visibleImages.clear()
    imageReads.abort()
    imageReads = new AbortController()
  }
  async function move(uids, status, note) {
    const unique = [...new Set(uids)]
    if (!unique.length || unique.length > 200 || unique.some((uid) => !visible.has(uid))) throw new Error('请重新选择此 Bot 的待办。')
    if (!statuses().some((row) => row.id === status)) throw new Error('此状态不可用。')
    note = note.trim()
    if (status === 'waiting' && (!note || note.length > BOT_ITEM_LIMITS.wait)) throw new Error('请输入等待事项。')
    if (note.length > BOT_ITEM_LIMITS.text) throw new Error('说明太长。')
    const items = unique.filter((uid) => (detail?.uid === uid ? detail.status : visible.get(uid).status) !== status)
    if (!items.length) return
    const reply = await request('bots.items.owner.status', { items, ...botItemStatusFields(status, note,
      caps.includes(BOTS_ITEM_CANCEL_NO_REASON_CAPABILITY)) }, null, true)
    const confirmed = new Set(Array.isArray(reply?.items) ? reply.items.map((row) => row?.uid) : [])
    if (!items.every((uid) => confirmed.has(uid))) throw new Error('桌面未确认所有待办，请刷新后核对。')
  }
  const canPickSkills = () => caps?.includes(BOTS_ITEM_COMMENT_SKILLS_RUNTIME_CAPABILITY) && caps.includes(SKILL_DISCOVER_WORKSPACE_CAPABILITY)
  function activityRows(item) {
    const entries = botItemActivity(item, activity)
    const waiting = botItemWaitEntryKey(item, entries)
    visibleImages.clear()
    return entries.flatMap((entry) => {
      if (entry.key === waiting || entry.onAsk) return []
      if (entry.kind === 'worker') {
        const { link, phase } = entry
        return [{ id: entry.key, at: entry.at, images: [], quote: '', answers: [],
          title: `${phase === 'started' ? '助手已启动' : link.state === 'failed' || link.state === 'stopped' ? '助手已停止' : '助手已完成'} · ${link.title ?? link.ref}`,
          detail: phase === 'finished' ? link.report?.subject ?? botItemWorkerStopReason(link) ?? '' : '' }]
      }
      const { event } = entry
      const images = botItemCommentImages(event.data).filter(({ path }) => isAgentSessionAttachmentStorePath(path))
        .map(({ path, name }) => { visibleImages.add(path); return { path, label: name, uri: '' } })
      const shape = entry.answers ? botItemQuestionShape(event.data) : undefined
      const body = entry.beside ?? shape?.body ?? event.data.text
      const actor = event.actor.kind === 'owner' ? '你' : event.actor.kind === 'orca' ? 'Orca' :
        event.actor.botId === bot.id ? bot.name : ''
      return [{ id: entry.key, at: entry.at, images, quote: entry.replyTo?.text ?? '',
        title: [actor, entry.answers ? '提问' : entry.replyTo || entry.beside ? '回答' : eventLabels[event.kind]].filter(Boolean).join(' · '),
        detail: [typeof body === 'string' && stripSentImagePromptMarkers(body, images.length), event.data.note, labels[event.data.to]]
          .filter((part) => typeof part === 'string' && part).join(' · '),
        answers: (shape?.decisions ?? []).map(({ question }, index) => ({ index, question, answer: entry.answers[index]
          ? botItemAnswerWords(shape, index, entry.answers[index].data) ?? ''
          : entry.ended === 'skipped' ? '已跳过' : entry.ended === 'replaced' ? '已被新问题替换' : entry.waiting ? '等待回答' : '' })) }]
    })
  }
  return {
    async list(cursor) {
      if (!caps) caps = readProbedHostCapabilities(await port.sendRequest('status.get', {}, {
        failWhenDisconnected: true, beforeSend: guard, timeoutMs: 6000
      }))
      if (!caps?.includes(BOTS_ITEMS_RUNTIME_CAPABILITY)) throw new Error('此电脑的 Orca 未启用 Bot 待办。')
      const askedAt = botItemAskCardDraftsClock()
      const result = await request('bots.items.owner.list', { botId: bot.id, ...(cursor ? { closedOnly: true, closedCursor: cursor } : {}) }, BotItemsListReadSchema)
      const owned = result.items.filter((item) => item.owner.botId === bot.id)
      if (pairedHostId) retireClosedBotItemAskCardDrafts(hostKey, bot.id, owned, askedAt)
      visible = new Map([...(cursor ? visible : []), ...owned.map((item) => [item.uid, item])])
      if (!cursor) { detail = undefined; activity = []; ask = undefined }
      if (!loaded) {
        loaded = true
        void request('bots.items.owner.opened', { botId: bot.id }).catch(() => {})
      }
      return { items: owned.map(project), next: result.nextClosedCursor ?? '', statuses: statuses(),
        groups: Object.entries(labels).map(([id, title]) => ({ id, title, detail: '' })) }
    },
    async show(uid, before) {
      if (!visible.has(uid)) throw new Error('此待办不在当前 Bot 中。')
      const result = await request('bots.items.owner.show', { item: uid, newest: true, ...(before ? { before } : {}) }, BotItemShowReadSchema)
      if (result.item.uid !== uid || result.item.owner.botId !== bot.id) throw new Error('桌面返回了其他待办。')
      const earlier = before && detail?.uid === uid
      if (detail?.uid !== uid) clearAttachments()
      detail = result.item
      activity = earlier ? [...result.events.filter((event) => !activity.some((row) => row.id === event.id)), ...activity] : result.events
      ask = openAsk(detail)
      if (pairedHostId) retireBotItemAskCardDraft(draftKey(uid), detail, activity)
      const questionId = currentQuestion(detail)
      const saved = pairedHostId && questionId ? readBotItemAskCardDraft(draftKey(uid), questionId) : undefined
      return { item: project(detail), earlier: result.earlierCursor ?? '',
        canAttach: !!attachmentTarget(detail),
        questionId, canCommentSeparately: !questionId || caps.includes(BOTS_ITEM_COMMENT_PLAIN_RUNTIME_CAPABILITY),
        answerDraft: saved?.text?.other ?? '', selections: (ask?.open ?? []).flatMap((index) => saved?.[index]
          ? [{ index, picks: saved[index].picks.filter((pick) => !!ask.shape.decisions[index].replies[pick]), other: saved[index].other }] : []),
        questions: ask ? ask.open.map((index) => {
          const decision = ask.shape.decisions[index]
          return { index, title: decision.question, multi: decision.multi === true,
            options: decision.replies.map((reply, index) => ({ index, title: reply.label,
              detail: typeof reply.detail === 'string' ? reply.detail : '', recommended: reply.recommended === true })) }
        }) : [],
        statuses: statuses(), events: activityRows(detail) }
    },
    saveAnswerDraft(uid, questionId, text, selections) {
      if (!pairedHostId || detail?.uid !== uid || !questionId || currentQuestion(detail) !== questionId) return
      const draft = Object.fromEntries(selections.filter(({ index }) => ask?.open.includes(index))
        .map(({ index, picks, other }) => [index, { picks: picks.slice(), other }]))
      if (!ask && text) draft.text = { picks: [], other: text }
      saveBotItemAskCardDraft(draftKey(uid), questionId, draft)
    },
    skillQuery(text, caret) {
      const trigger = canPickSkills() && chatSkillTrigger(bot.agent, text, caret)
      return trigger ? trigger.prefix + trigger.query : null
    },
    async skills(uid, text, caret) {
      const item = selected(uid)
      const trigger = canPickSkills() && chatSkillTrigger(bot.agent, text, caret)
      if (!trigger) return []
      const match = { item, text, caret, rows: new Map() }
      skillMatches = match
      skillCatalog ??= request('skills.discover', { worktreeId: botHomeWorktreeId(bot) }).then((result) => {
        const decoded = nativeChatSkillDiscoveryRead.interpret({ ok: true, result })
        if (!decoded.accepted) throw new Error('无法读取 Bot 的技能。')
        return decoded.value.skills.filter((row) => isNativeChatSkillForAgent(bot.agent, row, decoded.value))
      }).catch((error) => { skillCatalog = undefined; throw error })
      const entries = await skillCatalog
      if (skillMatches !== match || detail !== item) return []
      for (const row of buildNativeChatPickerItems([], entries, trigger.query, trigger.sigil, undefined, 12, trigger.prefix)) {
        if (row.kind === 'skill') match.rows.set(row.id, row)
      }
      return [...match.rows.values()].map(({ id, token, description }) => ({ id, title: token, detail: description ?? '' }))
    },
    pickSkill(uid, text, caret, id) {
      guard()
      const match = skillMatches
      const row = match?.rows.get(id)
      if (!row || match.item !== selected(uid) || match.text !== text || match.caret !== caret) throw new Error('技能选择已变更。')
      const path = row.path ?? row.sources[0]?.skillFilePath
      if (path) pickedSkills.set(uid, [...(pickedSkills.get(uid) ?? []).filter(({ name }) => name !== row.name), { name: row.name, path }])
      skillMatches = undefined
      return applyPickerSuggestion(text, caret, row)
    },
    async attach(uid) {
      const target = attachmentTarget(selected(uid))
      if (!target || attachments.size >= AGENT_SESSION_MESSAGE_IMAGE_MAX_COUNT) throw new Error('无法再添加图片。')
      const scope = imageReads
      const check = () => {
        guard()
        if (imageReads !== scope || attachmentTarget(selected(uid)) !== target) throw new Error('待办已变更。')
      }
      const image = await pickChatAttachment(port, device, target, 'library', true, check)
      if (!image) return null
      attachments.set(image.id, image.path)
      return { id: image.id, name: image.name }
    },
    removeAttachment(id) { attachments.delete(id) },
    clearAttachments,
    async readImage(uid, path) {
      guard()
      selected(uid)
      if (!visibleImages.has(path)) return ''
      const scope = imageReads
      const uri = await readHostChatImage({ client: port, worktreeId: '' }, path, scope.signal)
      guard()
      return imageReads === scope && visibleImages.has(path) ? uri ?? '' : ''
    },
    comment(uid, text, questionId = '', selectedImages = []) {
      if (questionId && ask?.id === questionId) throw new Error('请在问题卡片中回答。')
      return comment(uid, text, questionId, selectedImages, [])
    },
    async answer(uid, questionId, selections, images = []) {
      selected(uid)
      if (!ask || ask.id !== questionId) throw new Error('提问已变更，请刷新后再回答。')
      const { shape, open } = ask
      const answers = shape.decisions.map(() => null)
      const seen = new Set()
      for (const { index, picks, other } of selections) {
        if (!open.includes(index) || seen.has(index)) throw new Error('问题已更新，请刷新后再回答。')
        seen.add(index)
        const decision = shape.decisions[index]
        if (new Set(picks).size !== picks.length || (!decision.multi && picks.length + Number(!!other.trim()) > 1) ||
          picks.some((pick) => !Number.isInteger(pick) || !decision.replies[pick])) throw new Error('问题选项无效。')
        answers[index] = [...picks.map((pick) => decision.replies[pick].label), other.trim()].filter(Boolean).join(', ') || null
      }
      const text = shape.decisions.length === 1 ? answers[0] : botItemAnswersText(shape, answers)
      if (!text) throw new Error('请至少回答一个问题。')
      await comment(uid, text, questionId, images, open.filter((index) => !answers[index]))
    },
    async status(uid, status, note) {
      selected(uid)
      await move([uid], status, note)
    },
    move,
    async snooze(uid, until) {
      const item = selected(uid)
      if ((until !== null && (!Number.isSafeInteger(until) || until <= Date.now())) || !item.othersLastEventId) throw new Error('无法设置提醒时间。')
      confirmWrite(await request('bots.items.owner.snooze', { items: [{ item: uid, othersLastEventId: item.othersLastEventId }], until }, null, true), uid)
    },
    async chat(uid) {
      const item = selected(uid)
      const tree = await request('bots.chatTree', { botId: bot.id }, BotChatTreeReadSchema)
      const chat = tree.chats.find((row) => row.chatId === item.chat.id && !row.run)
      if (!chat) throw new Error('无法找到关联对话。')
      return { sessionId: chat.liveSessionId ?? chat.chatId,
        workspace: { id: botHomeWorktreeId(bot), name: bot.name, repo: '', branch: '', status: '', executionHost, botHome: true } }
    }
  }
}
