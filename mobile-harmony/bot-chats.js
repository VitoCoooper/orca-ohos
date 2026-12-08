import { botChatOffersDelete, botOwnChatTree, orderBotChats, CHAT_TREE_CAPS } from 'orca-upstream/src/shared/bots/bot-chat-tree'
import { botChatTreeCursor, mergeShownFinished } from 'orca-upstream/src/shared/bots/bot-chat-tree-model'
import { botChatSearchHits, botChatTreeSlice, BOT_CHAT_TREE_FIRST_SHOWN, nextFinishedStep } from 'orca-upstream/src/shared/bots/bot-chat-tree-view'
import { BotChatTreeReadSchema, BotChatSearchResultSchema } from 'orca-upstream/src/shared/bots/bot-chat-tree-schema'
import { botHomeWorktreeId } from 'orca-upstream/mobile/src/bots/host-bots-read'
import { openMobileStructuredSession } from 'orca-upstream/mobile/src/session/native-chat/agent-session/open-mobile-structured-session'
import { openMobileAgentMessageTerminal } from 'orca-upstream/mobile/src/session/tabs/mobile-agent-message-terminal'
import { parseExecutionHostId } from 'orca-upstream/src/shared/execution-host/execution-host'
import { AGENT_SESSION_PHONE_DELETE_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/agent-session/chat-deletion/orca-chat-delete'
import { decodeHostStatusReply, readHostStatusReply } from 'orca-upstream/mobile/src/query/host-status-query'

const states = { running: '运行中', 'needs-you': '需要你处理', 'asking-bot': '正在询问 Bot', unreachable: '无法连接', done: '已完成', failed: '失败' }

export function openBotChats(port, bot, executionHost, openHome, forgetSession) {
  const worktree = botHomeWorktreeId(bot)
  let chats = []
  let hits = []
  let query = ''
  let more = 0
  let attempt = 0
  let listedGeneration
  let deletionGeneration
  const limits = new Map()
  const alive = (generation) => port.getGeneration() === generation && port.getState() === 'connected'
  async function read(method, params, schema, current) {
    const guard = () => { if (!current()) throw new Error('连接或页面已变更，请重试。') }
    guard()
    const reply = await port.sendRequest(method, { botId: bot.id, ...params }, { failWhenDisconnected: true, beforeSend: guard, timeoutMs: 12000 })
    guard()
    if (!reply.ok) throw new Error(reply.error?.code === 'method_not_found' ? '这台电脑的 Orca 不支持此功能。' : reply.error?.message || '无法读取对话。')
    const parsed = schema.safeParse(reply.result)
    if (!parsed.success) throw new Error('无法读取桌面返回的对话。')
    return parsed.data
  }
  function view() {
    const rows = hits.map(({ chat, matches }) => {
      const slice = botChatTreeSlice(chat, limits.get(chat.chatId) ?? BOT_CHAT_TREE_FIRST_SHOWN, matches)
      const workers = [...slice.running, ...slice.finished].map((worker) => ({ id: worker.key, title: worker.title,
        detail: [states[worker.state], worker.branch, worker.summary].filter(Boolean).join(' · '), enabled: !!worker.worktreeId }))
      return { id: chat.chatId, title: chat.origin === 'home' ? '主聊天' : chat.title || '新聊天',
        detail: [chat.live === 'replying' ? '正在回复…' : chat.live === 'needs-you' ? '等待你处理' : '',
          chat.originLabel, chat.closed ? '已关闭' : '', chat.preview].filter(Boolean).join(' · '),
        unread: chat.unread, lastActiveAt: chat.lastActiveAt, enabled: chat.run ? !!chat.run.worktreeId : !!chat.chatId,
        canDelete: listedGeneration === deletionGeneration && !!chat.chatId && botChatOffersDelete(chat),
        workers, foldable: !query && chat.runningTotal + chat.finishedTotal > 0,
        moreRunning: Math.min(slice.moreRunning, chat.running.length - slice.running.length), earlier: slice.earlier, stepped: slice.stepped }
    })
    return { rows, more, searching: !!query }
  }
  return {
    async list(input) {
      const serial = ++attempt
      const generation = port.getGeneration()
      const current = () => alive(generation) && serial === attempt
      const checkDelete = deletionGeneration === generation ? Promise.resolve(true) : readHostStatusReply(port, {
        failWhenDisconnected: true, timeoutMs: 6000
      }).then((reply) => decodeHostStatusReply(reply)?.status?.capabilities.includes(AGENT_SESSION_PHONE_DELETE_RUNTIME_CAPABILITY) === true)
        .catch(() => false)
      const next = input.trim().slice(0, 200)
      if (next) {
        const [result, canDelete] = await Promise.all([read('bots.chats.search', { query: next }, BotChatSearchResultSchema, current), checkDelete])
        if (!current()) throw new Error('连接或页面已变更，请重试。')
        deletionGeneration = canDelete ? generation : undefined
        hits = botChatSearchHits(result, chats.find((chat) => chat.origin === 'home' && !chat.closed) ?? null)
        more = result.more
      } else {
        const [tree, canDelete] = await Promise.all([read('bots.chatTree', {}, BotChatTreeReadSchema, current), checkDelete])
        if (!current()) throw new Error('连接或页面已变更，请重试。')
        deletionGeneration = canDelete ? generation : undefined
        chats = orderBotChats(botOwnChatTree(tree).chats)
        hits = chats.map((chat) => ({ chat, matches: null }))
        limits.clear()
        more = 0
      }
      listedGeneration = generation
      query = next
      return view()
    },
    async expand(chatId, part) {
      const chat = !query && hits.find((hit) => hit.chat.chatId === chatId)?.chat
      if (!chat) throw new Error('请刷新对话。')
      const shown = limits.get(chatId) ?? BOT_CHAT_TREE_FIRST_SHOWN
      const generation = port.getGeneration()
      const serial = attempt
      if (part === 'earlier') {
        const step = nextFinishedStep(chat, shown.finished)
        const last = chat.finished.at(-1)
        if (step.read && last) {
          const result = await read('bots.chatTree', { chatId, finishedAfter: botChatTreeCursor(last) }, BotChatTreeReadSchema,
            () => alive(generation) && serial === attempt)
          const page = result.chats.find((entry) => entry.chatId === chatId)
          if (!page || !page.finished.length) throw new Error('桌面没有返回更早的记录。')
          chat.finished = mergeShownFinished(chat.finished, page.finished, new Set(chat.running.map((worker) => worker.key)))
        }
        limits.set(chatId, { ...shown, finished: step.shown })
      } else if (part === 'running') limits.set(chatId, { ...shown, running: shown.running + CHAT_TREE_CAPS.step })
      else limits.delete(chatId)
      return view()
    },
    async open(chatId, workerId, showing) {
      const hit = hits.find((entry) => entry.chat.chatId === chatId)
      const generation = port.getGeneration()
      const current = () => alive(generation) && showing()
      if (!hit || !current()) throw new Error('连接或对话已变更。')
      const { chat, matches } = hit
      const destination = (id, paneKey, host = executionHost) => ({ sessionId: paneKey ?? '',
        workspace: { id, name: id === worktree ? bot.name : id, repo: '', branch: '', status: '', executionHost: host, botHome: id === worktree } })
      if (workerId) {
        const worker = [...chat.running, ...chat.finished].find((entry) => entry.key === workerId && (!matches || matches.has(entry.key)))
        if (!worker?.worktreeId) throw new Error('找不到此子任务的工作区。')
        const workerHost = parseExecutionHostId(worker.hostId)
        const host = !executionHost && workerHost?.kind === 'runtime' ? workerHost.id : executionHost
        if (worker.paneKey || !worker.dispatchId) return destination(worker.worktreeId, worker.paneKey, host)
        const result = await openMobileStructuredSession({ client: port, current, source: { kind: 'sender',
          party: { address: `dispatch:${worker.dispatchId}`, terminalHandle: null, orcaSessionId: null }, messageIds: [] } })
        if (current() && result.kind === 'opened') return destination(result.target.worktreeId, result.target.sessionId, host)
        if (current() && result.kind === 'terminal') {
          const found = await openMobileAgentMessageTerminal(port, result.handle, current, Date.now() + 15000)
          if (current() && !('failure' in found)) return destination(found.worktreeId, found.paneKey, host)
        }
      } else if (chat.run?.worktreeId) return destination(chat.run.worktreeId, chat.run.paneKey)
      else if (!chat.run && chat.origin === 'home') {
        const session = await openHome(bot.id, bot.chatSessionId)
        if (current() && session) return destination(worktree, session)
      } else if (!chat.run) {
        const result = await openMobileStructuredSession({ client: port, current,
          source: { kind: 'history', structuredSession: { sessionId: typeof chat.liveSessionId === 'string' && chat.liveSessionId || chatId,
            workspaceId: worktree } } })
        if (current() && result.kind === 'opened') return destination(result.target.worktreeId, result.target.sessionId)
      }
      throw new Error('无法打开此对话或子任务，请在电脑上确认其状态。')
    },
    async remove(chatId, showing) {
      const generation = port.getGeneration()
      const serial = attempt
      const chat = hits.find((entry) => entry.chat.chatId === chatId)?.chat
      const guard = () => {
        if (!showing() || !alive(generation) || generation !== listedGeneration || generation !== deletionGeneration || serial !== attempt ||
          !chat || !chatId || !botChatOffersDelete(chat)) throw new Error('连接或对话已变更，请刷新后重试。')
      }
      guard()
      const reply = await port.sendRequest('agentSession.delete', { sessionId: chatId }, {
        failWhenDisconnected: true, beforeSend: guard, timeoutMs: 120000
      })
      const result = reply.ok ? reply.result : undefined
      if (result?.outcome !== 'deleted' && !(result?.outcome === 'refused' && result.reason === 'not-found')) {
        const refusal = { group: '不能删除群聊的成员会话。', home: '不能删除 Bot 正在使用的主聊天。', workers: '仍有任务在等待此对话，暂时无法删除。' }
        throw new Error(result?.outcome === 'refused' && Object.hasOwn(refusal, result.reason) ? refusal[result.reason] : '无法确认是否已删除，请刷新后核对。')
      }
      await forgetSession(worktree, chatId, bot.agent)
      guard()
      chats = chats.filter((entry) => entry.chatId !== chatId)
      hits = hits.filter((entry) => entry.chat.chatId !== chatId)
      limits.delete(chatId)
      return view()
    }
  }
}
