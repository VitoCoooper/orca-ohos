import { desktopRevision, desktopVersion } from '../mobile-harmony/upstream.js'
import { ChatTail } from '../entry/src/main/ets/orca/ChatTail.ts'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { runInNewContext, runInThisContext } from 'node:vm'
import { build, buildSync, transformSync } from 'esbuild'

class Base64Helper {
  decodeSync(text) { return Buffer.from(text, 'base64') }
  encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64') }
}

const platform = new Map([
  ['@ohos.hilog', { error() {} }],
  ['@ohos.data.relationalStore', { SecurityLevel: { S1: 1 },
    getRdbStore: async () => { throw new Error('fixture database unavailable') } }],
  ['@ohos.url', { URL, URLSearchParams }],
  ['@ohos.systemDateTime', { TimeType: { ACTIVE: 1 }, getUptime: (type) => {
    assert.equal(type, 1)
    return performance.now()
  } }],
  ['@ohos.util', { Base64Helper, generateRandomUUID: randomUUID, TextEncoder: { create: () => ({
    encodeInto: (text) => text === '' ? undefined : new TextEncoder().encode(text)
  }) }, TextDecoder: { create: () => ({ decodeToString: (bytes) => new TextDecoder().decode(bytes) }) } }]
])
const bundle = { exports: {} }
const { code } = transformSync(readFileSync(new URL('../entry/src/main/ets/orca/mobile.js', import.meta.url), 'utf8'), { format: 'cjs' })
const loadRuntime = `(function(module, exports, require) {${code}\n})`
const requirePlatform = (name) => platform.get(name) ?? {}
runInThisContext(loadRuntime)(bundle, bundle.exports, requirePlatform)
const { homeAgentSections, writeHomeAgentActivity, projectHomeBots, markdownBlocks, openHomeUsage, openWorkspaceOperations, pairCodeValid, readNotificationLink } = bundle.exports

test('native runtime loads with Harmony string encoding and without browser or Node globals', () => {
  const native = { exports: {} }
  runInNewContext(loadRuntime, { setTimeout, clearTimeout })(native, native.exports, requirePlatform)
  assert.equal(typeof native.exports.startMobile, 'function')
  assert.equal(native.exports.desktopRevision, desktopRevision)
  assert.equal(native.exports.desktopVersion, desktopVersion)
})

test('startup reaches native storage when Function.apply requires an argument array', async () => {
  const native = { exports: {} }
  const setup = `
    const originalApply = Function.prototype.apply
    Function.prototype.apply = function (receiver, args) {
      if (args === null) throw new TypeError('Type of target is not Object')
      return Reflect.apply(originalApply, this, [receiver, args])
    }
  `
  runInNewContext(`${setup}\n;${loadRuntime}`, { setTimeout, clearTimeout })(native, native.exports, requirePlatform)
  const steps = []
  await assert.rejects(native.exports.startMobile({}, (step) => steps.push(step)), /fixture database unavailable/)
  assert.deepEqual(steps, ['读取本机设置'])
})

test('native startup loads home data and can dial without a browser clock', async () => {
  const values = new Map()
  const nativePlatform = new Map(platform)
  nativePlatform.set('@ohos.data.relationalStore', {
    SecurityLevel: { S1: 1 },
    getRdbStore: async () => ({
      async executeSql(sql, args) {
        if (args?.length === 2) values.set(args[0], args[1])
        else if (sql.startsWith('DELETE FROM settings')) values.delete(args[0])
      },
      async querySql(_sql, args = []) {
        return { goToFirstRow: () => values.has(args[0]), getString: () => values.get(args[0]), close() {} }
      }
    })
  })
  nativePlatform.set('@ohos.data.preferences', {
    getPreferences: async () => ({ getAll: async () => ({ 'orca:appearance': 'dark' }) })
  })
  nativePlatform.set('@ohos.file.fs', {
    statSync: () => ({ isDirectory: () => true }), listFileSync: () => []
  })
  let latest = 'v0.3.1'
  let released = 0
  nativePlatform.set('@ohos.net.http', { createHttp: () => ({
    request: async () => ({ responseCode: 200, result: JSON.stringify({ draft: false, prerelease: false,
      tag_name: latest, assets: [{ name: 'preview.hap' }] }) }),
    destroy: () => { released++ }
  }) })
  const notices = []
  nativePlatform.set('@ohos.notificationManager', {
    SlotType: { SOCIAL_COMMUNICATION: 1, SERVICE_INFORMATION: 2 }, ContentType: { NOTIFICATION_CONTENT_BASIC_TEXT: 1 },
    isNotificationEnabled: async () => true, publish: async (notice) => notices.push(notice.content.normal.title), cancel: async () => {}
  })
  nativePlatform.set('@ohos.app.ability.wantAgent', {
    OperationType: { START_ABILITY: 1 }, WantAgentFlags: { CONSTANT_FLAG: 1 }, getWantAgent: async () => ({})
  })
  let reportDial
  const dial = new Promise((resolve) => { reportDial = resolve })
  nativePlatform.set('@ohos.net.webSocket', { createWebSocket: () => ({
    on() {}, off() {}, async connect(address) { reportDial(address); return true },
    async close() { return false }
  }) })
  const native = { exports: {} }
  runInNewContext(loadRuntime, { setTimeout, clearTimeout })(native, native.exports, (name) => nativePlatform.get(name) ?? {})
  const steps = []
  await native.exports.startMobile({ cacheDir: '/sandbox/cache', filesDir: '/sandbox/files' }, (step) => steps.push(step))
  assert.deepEqual(steps, ['读取本机设置', '准备本机文件目录', '准备会话缓存'])
  assert.equal((await native.exports.pairedHosts()).length, 0)
  const settings = await native.exports.readSettings()
  assert.equal(settings.appearance, 'dark')
  assert.equal(native.exports.settingsLocale('system'), 'zh')
  assert.ok(settings.locales.some(item => item.value === 'en'))
  for (const { value, label } of settings.locales) {
    assert.ok(label)
    assert.equal(native.exports.settingsLocale(value), value)
    if (value === 'zh') continue
    const labels = JSON.parse(readFileSync(`entry/src/main/resources/rawfile/orca-mobile/labels/${value}.json`))
    for (const title of ['设置', '语言', '已配对的电脑', '外观', '通知', '动态', '智能体默认视图', '终端布局', 'systemWithCurrent']) assert.ok(labels[title])
    if (value === 'en') assert.equal(labels['设置'], 'Settings')
  }
  assert.equal(settings.defaultSessionView, 'terminal')
  await native.exports.saveSetting({}, 'language', 'en')
  assert.equal((await native.exports.readSettings()).language, 'en')
  await native.exports.saveSetting({}, 'language', 'system')
  assert.equal((await native.exports.readSettings()).language, 'system')
  await native.exports.saveSetting({}, 'compactFolders', 'true')
  assert.equal((await native.exports.readSettings()).compactFolders, true)
  for (const [font, face] of [['fira-code', 'FiraCode'], ['geist-mono', 'GeistMono'], ['jetbrains-mono', 'JetBrainsMono']]) {
    await native.exports.saveSetting({}, 'terminal-font', font)
    assert.equal((await native.exports.readSettings()).terminalFontFace, face)
    assert.equal(readFileSync(`entry/src/main/resources/rawfile/fonts/${face}.ttf`).readUInt32BE(), 0x10000)
  }
  await native.exports.saveSetting({}, 'terminalSize', '20')
  await native.exports.saveSetting({}, 'terminal-reset', 'true')
  assert.notEqual((await native.exports.readSettings()).terminalSize, 20)
  await native.exports.saveSetting({}, 'defaultSessionView', 'chat')
  const preferences = native.exports.openWorkspaceOperations({}, '', {}, 'host-a')
  const workspace = { id: 'repo::topic', executionHost: 'runtime:a' }
  await preferences.setTerminalChatView(workspace, 'tab', 'terminal')
  const view = await preferences.terminalChatViews(workspace)
  assert.equal(view.defaultView, 'chat')
  assert.equal(view.tabs.length, 1)
  assert.equal(view.tabs[0].id, 'tab')
  assert.equal(view.tabs[0].view, 'terminal')
  assert.equal((await preferences.terminalChatViews({ ...workspace, executionHost: 'runtime:b' })).tabs.length, 0)
  await checkChatDraftRecovery(native.exports.openWorkspaceOperations)
  await checkNotificationCatchup(native.exports.subscribeLiveNotifications, values, notices)
  assert.equal(await native.exports.sendTestNotification(), true)
  assert.equal(notices.at(-1), 'Orca')
  assert.equal(await native.exports.checkHarmonyUpdate('0.3.0'), 'v0.3.1')
  assert.equal(await native.exports.checkHarmonyUpdate('0.3.1'), '')
  latest = 'unrecognized'
  await assert.rejects(native.exports.checkHarmonyUpdate('0.3.0'), /Invalid release/)
  assert.equal(released, 3)
  const saveKey = (input) => native.exports.saveSetting({}, 'terminalKeys', JSON.stringify(input))
  assert.equal((await native.exports.readSettings()).smartRail, true)
  await saveKey({ action: 'smartRail', visible: false })
  assert.equal((await native.exports.readSettings()).smartRail, false)
  await saveKey({ action: 'smartRail', visible: true })
  await saveKey({ action: 'add', mode: 'combo', key: 'arrowUp', modifiers: ['ctrl'] })
  await saveKey({ action: 'add', mode: 'text', label: 'Hello', text: 'hello', enter: true })
  let keys = (await native.exports.readSettings()).terminalKeys
  const combo = keys.find((key) => key.custom && key.label === 'Ctrl+↑') ?? keys.find((key) => key.custom && key.bytes === '\u001b[1;5A')
  assert.equal(combo.bytes, '\u001b[1;5A')
  const macro = keys.find((key) => key.label === 'Hello')
  assert.equal(macro.enter, true)
  await saveKey({ action: 'visible', id: 'ctrlC', visible: false })
  await saveKey({ action: 'move', id: macro.id, direction: -1 })
  keys = (await native.exports.readSettings()).terminalKeys
  assert.equal((await native.exports.readSettings()).smartRail, true)
  assert.equal(keys.find((key) => key.id === 'ctrlC').visible, false)
  assert.equal(keys.filter((key) => key.custom)[0].id, macro.id)
  await saveKey({ action: 'remove', id: combo.id })
  assert.equal((await native.exports.readSettings()).terminalKeys.some((key) => key.id === combo.id), false)
  const endpoint = 'ws://192.0.2.30:8000'
  const offer = { v: 2, scope: 'mobile', endpoint, deviceToken: 'synthetic-fixture',
    publicKeyB64: Buffer.alloc(32, 3).toString('base64') }
  const statuses = []
  const attempt = native.exports.startPairCode(Buffer.from(JSON.stringify(offer)).toString('base64url'),
    (status) => statuses.push(status))
  try {
    assert.equal(await Promise.race([dial, attempt.result]), endpoint)
    assert.deepEqual(statuses, ['正在连接桌面'])
  } finally {
    attempt.cancel()
    await attempt.result.catch(() => {})
  }
})

test('the native pairing screen recognizes desktop codes and deep links', () => {
  const offer = { v: 2, endpoint: 'ws://192.0.2.30:8000', deviceToken: 'synthetic-fixture',
    publicKeyB64: Buffer.alloc(32, 3).toString('base64') }
  const encoded = (fields) => Buffer.from(JSON.stringify({ ...offer, ...fields })).toString('base64url')
  const lan = encoded({})
  assert.equal(pairCodeValid(` ${lan}\n`), true)
  assert.equal(pairCodeValid(`orca://pair?code=${lan}`), true)
  assert.equal(pairCodeValid(`orca://pair#${lan}`), true)
  assert.equal(pairCodeValid(`orca://other?code=${lan}`), false)
  assert.equal(pairCodeValid(encoded({ v: 1 })), false)
  assert.equal(pairCodeValid(encoded({ relay: { v: 1 } })), false)
})

test('Harmony writes one frame at a time and drops queued frames when disconnected', async () => {
  const { outputFiles: [adapter] } = buildSync({
    stdin: {
      resolveDir: process.cwd(),
      contents: `export { WebSocket } from './mobile-harmony/platform/globals.js'
        export { createWsOutboundBackpressureQueue } from './.upstream/${desktopRevision}/src/shared/network/websocket/ws-outbound-backpressure-queue.ts'`
    },
    bundle: true, format: 'cjs', external: ['@ohos.*'], write: false
  })
  const fixture = { exports: {} }
  const sent = []
  let complete
  const handlers = new Map()
  const nativeSocket = {
    on: (event, handler) => handlers.set(event, handler),
    off: (event) => handlers.delete(event),
    async connect() { handlers.get('open')(undefined, {}); return true },
    send(frame) { sent.push(frame); return new Promise((resolve) => { complete = resolve }) }
  }
  runInThisContext(`(function(module, exports, require) {${adapter.text}\n})`)(fixture, fixture.exports,
    (name) => name === '@ohos.net.webSocket' ? { createWebSocket: () => nativeSocket } : requirePlatform(name))
  const { WebSocket, createWsOutboundBackpressureQueue } = fixture.exports
  const socket = new WebSocket('ws://192.0.2.30:8000')
  const queue = createWsOutboundBackpressureQueue({
    send: (frame) => socket.send(frame), byteLengthOf: (frame) => frame.length,
    getBufferedAmount: () => socket.bufferedAmount,
    isWritable: () => socket.readyState === socket.OPEN,
    onOverflow: () => assert.fail('unexpected queue overflow')
  })
  try {
    await new Promise((resolve) => socket.addEventListener('open', resolve))
    queue.enqueue('fixture authentication frame')
    const bytes = new Uint8Array([1, 2])
    socket.send(bytes.buffer)
    bytes[0] = 3
    socket.send('old connection')
    assert.deepEqual(sent, ['fixture authentication frame'])
    complete(true)
    await new Promise(setImmediate)
    assert.deepEqual([...new Uint8Array(sent[1])], [1, 2])
    assert.equal(socket.bufferedAmount, 2 + 'old connection'.length)
    handlers.get('close')(null, { code: 1006 })
    complete(true)
    await new Promise(setImmediate)
    assert.equal(sent.length, 2)
    assert.equal(socket.bufferedAmount, 0)
  } finally {
    queue.dispose()
  }
})

test('local notification links preserve the exact paired desktop and workspace', () => {
  const intent = (route) => `orca://notification?${new URLSearchParams({ route })}`
  assert.deepEqual(readNotificationLink(intent('/h/machine%2Fone/session/tree%3Fone?paneKey=agent%3A1')), {
    hostId: 'machine/one', worktreeId: 'tree?one', groupId: '', executionHost: '', paneKey: 'agent:1'
  })
  assert.equal(readNotificationLink(intent('/h/a/unrecognized/b')), null)
  assert.equal(readNotificationLink(intent('/h/%GG')), null)
})

test('native Markdown keeps links and code separate from display text', () => {
  const blocks = markdownBlocks('# 中文标题\n\n[参考文档](https://example.test/docs) [不要打开](javascript:alert%281%29)\n\n```js\nlet x = 1\n```', false)
  assert.equal(blocks[0].runs[0].text, '中文标题')
  assert.equal(blocks[0].kind, 'heading')
  assert.deepEqual(blocks.flatMap((block) => block.runs).filter((run) => run.url).map((run) => run.url), ['https://example.test/docs'])
  assert.equal(blocks.find((block) => block.kind === 'code').runs[0].text.trim(), 'let x = 1')
})

test('chat file links resolve through the owning workspace and only confirmed paths are detected', async () => {
  const workspace = { id: 'topic', path: '/repo/topic', executionHost: 'runtime:example' }
  const { desktop, calls, reconnect } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {},
    'files.pathsExist': ({ relativePaths }) => relativePaths.map((path) => ({ exists: path === 'src/a.ts' }))
  })
  const chat = desktop.chat(workspace, { sessionId: 'files-chat' }, () => {}, assert.fail)
  try {
    assert.deepEqual(await Promise.all(['src/a.ts:7', '/repo/topic/src/a.ts:10', 'src/missing.ts', '../outside.ts', '/repo/other/src/a.ts']
      .map((location) => chat.checkFileLink(location))), ['src/a.ts', 'src/a.ts', '', '', ''])
    const checks = calls.filter(({ method }) => method === 'files.pathsExist')
    assert.equal(checks.length, 1)
    assert.equal(checks[0].envelope.executionHost, workspace.executionHost)
    assert.deepEqual(checks[0].params, { worktree: 'id:topic', relativePaths: ['src/a.ts', 'src/missing.ts'] })
    const found = markdownBlocks('Open `src/a.ts:7`, not `src/missing.ts`. [docs](README.md#L2) [web](https://example.test)',
      true, false, (location) => location === 'src/a.ts:7').flatMap((block) => block.runs)
    assert.deepEqual(found.filter((run) => run.file).map((run) => run.file), ['src/a.ts:7', 'README.md:2'])
    const { scrollOffsetForPreviewLine } = bundle.exports
    const target = await chat.resolveFileLink('src/a.ts:7:4')
    assert.deepEqual([target.path, target.line, target.column], ['src/a.ts', 7, 4])
    assert.equal((await chat.resolveFileLink('src/a.ts:99999999999999999999')).line, 0)
    assert.equal((await chat.resolveFileLink('src/a.ts')).line, 0)
    assert.equal(scrollOffsetForPreviewLine(target.line), 114)
    assert.equal(found.find((run) => run.url)?.url, 'https://example.test/')
    const stale = chat.checkFileLink('src/a.ts')
    reconnect()
    assert.equal(await stale, '')
  } finally { chat.dispose() }
})

test('chat links use desktop grants for outside files and retain the resolved workspace and position', async () => {
  const workspace = { id: 'topic', path: '/repo/topic', executionHost: 'runtime:example' }
  const preview = 'first\nsecond\n'
  const external = '/outside/notes.md'
  const sibling = '/repo/other/readme.md'
  const { desktop, calls, reconnect } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {},
    'files.resolveTerminalPath': ({ pathText }) => pathText === external ? {
      exists: true, isDirectory: false, worktree: workspace.id,
      openTarget: { kind: 'absolute-file', absolutePath: external, grantId: 'test-grant' }
    } : pathText === sibling ? {
      exists: true, isDirectory: false, worktree: 'other', openTarget: { kind: 'worktree-file', relativePath: 'readme.md' }
    } : { exists: true, isDirectory: false, worktree: workspace.id, openTarget: { kind: 'absolute-file', absolutePath: external } },
    'files.readTerminalArtifact': { content: preview, truncated: false },
    'files.read': { content: preview, truncated: false }
  })
  const chat = desktop.chat(workspace, { id: 'chat-tab', sessionId: 'chat-session' }, () => {}, assert.fail)
  try {
    assert.ok(await chat.checkFileLink(`${external}:2:3`))
    assert.ok(!calls.some(({ method }) => method === 'files.resolveTerminalPath'))
    const target = await chat.resolveFileLink(`${external}:2:3`)
    const resolution = calls.find(({ method }) => method === 'files.resolveTerminalPath')
    assert.equal(resolution.envelope.executionHost, workspace.executionHost)
    assert.deepEqual(resolution.params.nativeChatContext, { tabId: 'chat-tab', sessionId: 'chat-session' })
    assert.equal(resolution.params.crossWorkspace, true)
    const file = await desktop.file(workspace, target.path, undefined, target)
    assert.equal(file.content, preview)
    assert.equal(file.version, '')
    assert.equal(bundle.exports.textOffsetForLineColumn(file.content, target), 8)
    assert.deepEqual(calls.at(-1).params, { worktree: 'id:topic', absolutePath: external, grantId: 'test-grant' })
    const other = await chat.resolveFileLink(sibling)
    await desktop.file(workspace, other.path, undefined, other)
    assert.deepEqual(calls.at(-1).params, { worktree: 'id:other', relativePath: 'readme.md' })
    assert.equal(await chat.resolveFileLink('/outside/no-grant.md'), null)
    await assert.rejects(desktop.file({ ...workspace, executionHost: 'runtime:other' }, target.path, undefined, target), /连接已变更/)
    reconnect()
    await assert.rejects(desktop.file(workspace, target.path, undefined, target), /连接已变更/)
    assert.equal(calls.filter(({ method }) => method === 'files.readTerminalArtifact').length, 1)
  } finally { chat.dispose() }
})

function desktopStub(replies, device = {}, pairedHostId, deviceStore) {
  const calls = []
  const streamCalls = []
  const subscriptions = new Map()
  let generation = 1
  let state = 'connected'
  const stateListeners = new Set()
  const client = {
    getState: () => state, getGeneration: () => generation, getLastConnectedAt: () => 1,
    onStateChange(listener) { stateListeners.add(listener); return () => stateListeners.delete(listener) },
    subscribe(method, params, listener, options) {
      streamCalls.push({ method, params, options })
      subscriptions.set(method, listener)
      return () => subscriptions.delete(method)
    },
    async sendRequest(method, params, options) {
      options?.beforeSend?.()
      calls.push({ method, params, envelope: options?.envelope })
      if (!Object.hasOwn(replies, method)) return { ok: false, error: { code: 'method_not_found', message: method } }
      const reply = replies[method]
      return { ok: true, result: typeof reply === 'function' ? reply(params, options?.envelope) : reply }
    }
  }
  return { calls, streamCalls, client, desktop: openWorkspaceOperations(client, '', device, pairedHostId, deviceStore), reconnect: () => generation++,
    cutover() {
      generation++
      for (const listener of stateListeners) listener(state)
    },
    setState(next) {
      if (next === 'connected' && state !== 'connected') generation++
      state = next
      for (const listener of stateListeners) listener(next)
    },
    publish: (method, event) => subscriptions.get(method)?.(event) }
}

async function checkChatDraftRecovery(openOperations) {
  let confirm
  let mode = 'pending'
  const requests = []
  const bodies = []
  const chats = []
  function open(sessionId, host = 'desktop-a', recorded) {
    const { client, publish, setState } = desktopStub({
      'agentSession.hold': {}, 'agentSession.release': {}, 'agentSession.options': {},
      'status.get': { capabilities: ['agent-session.send-skills.v1', 'agent-session.send-recorded.v1'] },
      'agentSession.sendRecorded': ({ clientMessageId }) => ({ recorded: clientMessageId === recorded }),
      'agentSession.commands': { commands: [{ kind: 'skill', name: 'review', path: '/repo/review/SKILL.md' }] }
    })
    const send = client.sendRequest
    client.sendRequest = async (method, params, options) => {
      if (method !== 'agentSession.send') return send(method, params, options)
      options.beforeSend()
      const { clientOperationId } = params.envelope
      requests.push(clientOperationId)
      bodies.push(params.body)
      if (mode === 'unknown') return { ok: true, result: { ok: true, value: {} } }
      if (mode === 'pending') await new Promise((resolve) => { confirm = resolve })
      return { ok: true, result: { ok: true, value: { clientMessageId: clientOperationId,
        submission: { dispatchState: 'dispatched' } } } }
    }
    const chat = openOperations(client, '', {}, host)
      .chat({ id: 'workspace' }, { sessionId, agent: 'codex' }, () => {}, () => {})
    chats.push(chat)
    const ready = async (submissions = []) => {
      await new Promise(setImmediate)
      publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
        page: { sessionId, epoch: 'draft', items: [], submissions, removedItemIds: [], hasOlder: false,
          window: { oldest: null, newest: null, nextCursor: null } } })
    }
    return { chat, ready, setState }
  }
  try {
    const first = open('A')
    await first.ready()
    await first.chat.saveDraft('A 中文')
    const inFlight = first.chat.send('A 中文')
    await new Promise(setImmediate)
    assert.equal(requests.length, 1)
    first.chat.dispose()
    const other = open('B').chat
    assert.equal(await other.readDraft(), '')
    await other.saveDraft('B 中文')
    assert.equal(await open('A', 'desktop-b').chat.readDraft(), '')

    const back = open('A')
    await back.ready()
    let cleared = 0
    assert.equal(await back.chat.readDraft(() => { cleared++ }), 'A 中文')
    await assert.rejects(back.chat.send('A 中文'), /正在发送/)
    assert.equal(requests.length, 1)
    await back.chat.saveDraft('新草稿')
    await back.chat.saveDraft('A 中文')
    confirm()
    await inFlight
    assert.equal(cleared, 0)
    assert.equal(await back.chat.readDraft(), 'A 中文')

    mode = 'unknown'
    await assert.rejects(back.chat.send('A 中文'), /未确认/)
    const uncertainId = requests.at(-1)
    assert.notEqual(uncertainId, requests[0])
    back.chat.dispose()
    const retry = open('A')
    await retry.ready()
    assert.equal(await retry.chat.readDraft(), 'A 中文')
    mode = 'accepted'
    await retry.chat.send('A 中文')
    assert.equal(requests.at(-1), uncertainId)
    assert.equal(await retry.chat.readDraft(), '')

    await retry.chat.saveDraft('稍后确认')
    mode = 'pending'
    const late = retry.chat.send('稍后确认')
    await new Promise(setImmediate)
    retry.chat.dispose()
    const visible = open('A')
    await visible.ready()
    assert.equal(await visible.chat.readDraft(() => { cleared++ }), '稍后确认')
    confirm()
    await late
    assert.equal(cleared, 1)
    assert.equal(await visible.chat.readDraft(), '')

    const { appendNativeChatQuote, formatNativeChatQuote } = bundle.exports
    const note = appendNativeChatQuote('请检查', formatNativeChatQuote('第一行\n第二行'))
    const trigger = '/ ' + note
    const [skill] = await visible.chat.skills(trigger, 1)
    const { draft } = visible.chat.pickSkill(trigger, 1, skill.id)
    assert.equal(draft, '$review 请检查\n\n> 第一行\n> 第二行\n\n')
    await visible.chat.saveDraft(draft)
    mode = 'unknown'
    await assert.rejects(visible.chat.send(draft), /未确认/)
    const quotedId = requests.at(-1)
    const quotedBody = bodies.at(-1)
    assert.equal(quotedBody.blocks[0].text, draft.trimEnd())
    assert.deepEqual(structuredClone(quotedBody.skills), [{ name: 'review', path: '/repo/review/SKILL.md' }])
    visible.chat.dispose()
    const restored = open('A')
    await restored.ready()
    await new Promise(setImmediate)
    assert.equal(await restored.chat.readDraft(), draft)
    mode = 'accepted'
    await restored.chat.send(draft)
    assert.equal(requests.at(-1), quotedId)
    assert.deepEqual(bodies.at(-1), quotedBody)
    assert.equal(await restored.chat.readDraft(), '')
    const [again] = await restored.chat.skills('$rev', 4)
    const selected = restored.chat.pickSkill('$rev', 4, again.id)
    await restored.chat.saveDraft(selected.draft)
    await restored.chat.saveDraft('已移除技能')
    await restored.chat.saveDraft(draft)
    await restored.chat.send(draft)
    assert.equal(bodies.at(-1).skills, undefined)
    assert.equal(await other.readDraft(), 'B 中文')

    mode = 'unknown'
    const lost = open('lost')
    await lost.ready()
    await lost.chat.saveDraft('回执丢失')
    let settled = 0
    await assert.rejects(lost.chat.send('回执丢失', [], () => { settled++ }), /未确认/)
    const count = requests.length
    const row = { clientMessageId: requests.at(-1), dispatchState: 'accepted', fence: 7,
      payloadFingerprint: 'fingerprint', reason: null, submittedAt: 1, resolvedAt: 2 }
    lost.setState('reconnecting')
    lost.setState('connected')
    await lost.ready([{ ...row, reason: 'durable_send_submission_missing' }])
    assert.equal(settled, 0)
    await lost.ready([row])
    assert.equal(settled, 1)
    assert.equal(await lost.chat.readDraft(), '')
    assert.equal(requests.length, count)

    await lost.chat.saveDraft('同文')
    await assert.rejects(lost.chat.send('同文'), /未确认/)
    const next = { ...row, clientMessageId: requests.at(-1) }
    lost.chat.dispose()
    const matching = open('lost')
    await matching.ready([next])
    assert.equal(await matching.chat.readDraft(), '')
    assert.equal(await matching.chat.readDraft(), '')
    await matching.chat.saveDraft('同文')
    await assert.rejects(matching.chat.send('同文'), /未确认/)
    const edited = { ...row, clientMessageId: requests.at(-1) }
    matching.chat.dispose()
    const reopened = open('lost')
    assert.equal(await reopened.chat.readDraft(() => { settled++ }), '同文')
    await reopened.chat.saveDraft('同文')
    await reopened.ready([edited])
    assert.equal(settled, 1)
    assert.equal(await reopened.chat.readDraft(), '同文')
    await assert.rejects(reopened.chat.send('同文'), /未确认/)
    reopened.chat.dispose()
    const paged = open('lost', 'desktop-a', requests.at(-1))
    assert.equal(await paged.chat.readDraft(() => { settled++ }), '同文')
    await paged.ready()
    await new Promise(setImmediate)
    assert.equal(settled, 2)
    assert.equal(await paged.chat.readDraft(), '')
  } finally {
    confirm?.()
    chats.forEach((chat) => chat.dispose())
  }
}

async function checkNotificationCatchup(subscribe, values, delivered) {
  values.set('orca:pushServiceNotificationsEnabled', 'true')
  const epoch = 'fixture-notification-epoch'
  const event = (notificationSeq, type = 'notification', notificationId = `id-${notificationSeq}`) => ({
    type, notificationSeq, notificationEpoch: epoch, notificationId, source: 'terminal-bell', title: `Notice ${notificationSeq}`, body: 'fixture'
  })
  const replies = { 'notifications.getMissedSince': { epoch, notifications: [event(1)] } }
  const { client, calls, publish, reconnect } = desktopStub(replies)
  const fire = (value) => publish('notifications.subscribe', value)
  const ready = () => fire({ type: 'ready', epoch })
  const stop = subscribe({ abilityInfo: { bundleName: 'fixture' } }, client, 'host', () => null)
  try {
    ready()
    await new Promise(setImmediate)
    assert.deepEqual(delivered, [])
    fire(event(2))
    await new Promise(setImmediate)
    reconnect()
    replies['notifications.getMissedSince'] = { epoch, notifications: [event(3), event(4), event(5, 'dismiss', 'id-4'), event(6)] }
    ready()
    fire(event(6))
    await new Promise(setImmediate)
    assert.deepEqual(calls.filter(({ method }) => method === 'notifications.getMissedSince').map(({ params }) => params.lastSeenSeq), [0, 2])
    assert.deepEqual(delivered, ['Notice 2', 'Notice 3', 'Notice 6'])
  } finally { stop() }
}

test('chat resumes only the current interrupted turn and queries an ambiguous send without resending', async () => {
  const sessionId = 'continue-chat', epoch = 'continue-epoch'
  const turn = (itemId, sequence, body, turnScope = { kind: 'thread' }) => ({ itemId, sequence, revision: 1, observedAt: 1000, turnScope, body })
  let outcome = 'refused'
  let recorded = true
  const { desktop, calls, publish } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {}, 'agentSession.options': {},
    'status.get': { capabilities: ['agent-session.send-recorded.v1', 'agent-session.continue-interrupted.phone.v1'] },
    'agentSession.send': { ok: true, value: {} }, 'agentSession.sendRecorded': () => ({ recorded }),
    'agentSession.continueInterrupted': () => ({ sessionId, outcome })
  })
  const views = []
  const chat = desktop.chat({ id: 'workspace' }, { sessionId, agent: 'codex' }, (view) => views.push(view), assert.fail)
  const tick = () => new Promise((resolve) => setTimeout(resolve, 32))
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7, page: { sessionId, epoch, items: [
      turn('cut', 1, { kind: 'turn', turnId: 'turn', state: 'interrupted' }),
      turn('notice', 2, { kind: 'status', text: 'Orca stopped', orcaStop: { cause: 'quit' } }, { kind: 'turn', turnItemId: 'cut' })
    ], submissions: [], removedItemIds: [], window: { oldest: { epoch, sequence: 1 }, newest: { epoch, sequence: 2 }, nextCursor: null }, hasOlder: false } })
    await tick()
    assert.equal(views.at(-1).items.find((row) => row.id === 'notice')?.continueTurnId, 'cut')
    await assert.rejects(chat.continueInterrupted('wrong'), /变更/)
    await assert.rejects(chat.continueInterrupted('cut'), /未能继续/)
    outcome = 'continued'
    await chat.continueInterrupted('cut')
    await assert.rejects(chat.continueInterrupted('cut'), /变更/)
    await chat.send('已落盘')
    recorded = false
    await assert.rejects(chat.send('未落盘'), /未确认/)
    const writes = calls.filter(({ method }) => method === 'agentSession.send')
    const receipts = calls.filter(({ method }) => method === 'agentSession.sendRecorded')
    assert.equal(writes.length, 2)
    assert.deepEqual(receipts.map(({ params }) => params.clientMessageId), writes.map(({ params }) => params.envelope.clientOperationId))
  } finally { chat.dispose() }
})

test('session usage reads only a capable chat on its execution host', async () => {
  const sessionId = 'usage-chat'
  const hostId = 'runtime:usage-host'
  const capability = 'agent-session.account-usage.phone.v1'
  let relaySupportsUsage = false
  const { desktop, calls, publish, reconnect } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {}, 'agentSession.options': { accountUsage: true },
    'status.get': (_params, envelope) => ({ capabilities: envelope || relaySupportsUsage ? [capability] : [] }),
    'agentSession.accountUsage': { status: 'ok', account: { kind: 'managed', email: 'fixture@example.test' },
      rateLimits: { provider: 'codex', status: 'ok', error: null, updatedAt: 100,
        session: { usedPercent: 36, windowMinutes: 300, resetsAt: 500, resetDescription: null }, weekly: null } }
  })
  async function open() {
    const chat = desktop.chat({ id: 'workspace', executionHost: hostId }, { sessionId, agent: 'codex' }, () => {}, assert.fail)
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7, page: { sessionId, epoch: 'usage',
      items: [], submissions: [], removedItemIds: [], window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false } })
    await new Promise(setImmediate)
    return chat
  }
  const oldRelay = await open()
  try { await assert.rejects(oldRelay.accountUsage(), /不支持/) } finally { oldRelay.dispose() }
  relaySupportsUsage = true
  reconnect()
  const chat = await open()
  try {
    const view = await chat.accountUsage()
    assert.equal(view.account, 'fixture@example.test')
    assert.equal(view.meters[0].used, 36)
    const reads = calls.filter(({ method }) => method === 'agentSession.accountUsage')
    assert.equal(reads.length, 1)
    assert.deepEqual(reads[0].params, { sessionId })
    assert.equal(reads[0].envelope.executionHost, hostId)
  } finally { chat.dispose() }
})

test('clipboard images reuse the scoped attachment upload and release the staged bytes', async () => {
  const sessionId = 'paste-image'
  const bytes = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lF8AAAAASUVORK5CYII=', 'base64')
  let released = 0
  let selected
  const { desktop, calls, publish } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {}, 'agentSession.options': {}, 'status.get': { capabilities: [] },
    'agentSessionAttachment.uploadStart': () => {
      assert.equal(selected?.previewUri, `data:image/png;base64,${bytes.toString('base64')}`)
      assert.equal(selected?.image, true)
      assert.equal(selected?.path, undefined)
      return { uploadId: 'clipboard-upload' }
    }, 'agentSessionAttachment.uploadAppend': {},
    'agentSessionAttachment.uploadCommit': { path: '/attachments/paste.png', name: 'paste.png', byteLength: bytes.length },
    'agentSession.send': ({ envelope }) => ({ ok: true, value: { clientMessageId: envelope.clientOperationId, submission: { dispatchState: 'dispatched' } } })
  }, { async serve(method, args) {
    if (method === 'native.media.pick') {
      assert.equal(args.source, 'clipboard')
      return { items: [{ handle: 'paste', byteLength: bytes.length }] }
    }
    if (method === 'native.media.name') return { name: 'paste.png' }
    if (method === 'native.media.read') return { base64: bytes.toString('base64'), eof: true }
    if (method === 'native.media.release') { released++; return {} }
    assert.fail(method)
  } })
  const chat = desktop.chat({ id: 'workspace', executionHost: 'runtime:example' }, { sessionId, agent: 'codex' }, () => {}, assert.fail)
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7, page: { sessionId, epoch: 'paste-epoch',
      items: [], submissions: [], removedItemIds: [], window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false } })
    const file = await chat.attach('clipboard', (item) => { selected = item })
    assert.equal(file.name, 'paste.png')
    assert.equal(file.id, selected.id)
    assert.equal(file.previewUri, selected.previewUri)
    assert.equal(released, 1)
    await chat.send('', [file.id])
    const send = calls.find(({ method }) => method === 'agentSession.send')
    assert.equal(send.envelope.executionHost, 'runtime:example')
    assert(send.params.body.blocks.some((block) => block.type === 'image-ref' && block.path === '/attachments/paste.png'))
  } finally { chat.dispose() }
})

test('assistant visual directives are read as static SVG with a session-scoped revision', async () => {
  const directive = '::orca-visual{file="chart.html" title="用量"}'
  const content = ['Before', directive, 'After', '```md', directive, '```'].join('\n')
  assert.deepEqual(markdownBlocks(content, true, true).filter(({ visual }) => visual).map(({ visual }) => visual),
    [{ file: 'chart.html', title: '用量' }])
  assert.equal(markdownBlocks(content, true).some(({ visual }) => visual), false)
  const revision = 'a'.repeat(32)
  const svg = '<svg viewBox="0 0 320 180"><rect width="320" height="180" fill="#123"/><text x="20" y="30">用量</text></svg>'
  const { desktop, calls } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {},
    'agentSession.readVisual': ({ file, knownRevision }) => knownRevision === revision
      ? { ok: true, unchanged: true, revision }
      : { ok: true, revision, html: file === 'chart.html' ? `<!doctype html><html><body>${svg}</body></html>`
        : file === 'active.html' ? `<html><body><script>customChart()</script>${svg}</body></html>`
        : svg.replace('fill="#123"', 'onload="customChart()"') }
  })
  const chat = desktop.chat({ id: 'repo::topic', executionHost: 'runtime:example' }, { sessionId: 'session-visual', agent: 'codex' }, () => {}, () => {})
  try {
    const chart = await chat.readVisual('chart.html')
    assert.equal(chart.width, 320)
    assert.equal(chart.height, 180)
    assert.match(Buffer.from(chart.uri.split(',')[1], 'base64').toString('utf8'), /用量/)
    assert.deepEqual(await chat.readVisual('chart.html'), chart)
    const reads = calls.filter(({ method }) => method === 'agentSession.readVisual')
    assert.equal(reads[1].params.knownRevision, revision)
    assert.equal(reads[1].params.sessionId, 'session-visual')
    assert.equal(reads[1].envelope.executionHost, 'runtime:example')
    assert.equal(await chat.readVisual('active.html'), null)
    assert.equal(await chat.readVisual('event.html'), null)
    assert.equal(await chat.readVisual('../chart.html'), null)
    assert.equal(calls.filter(({ method }) => method === 'agentSession.readVisual').length, 4)
  } finally { chat.dispose() }
})

test('webhook chat card copies a URL only from the owning bot workspace', async () => {
  const hookId = 'wh_1234567890abcdef'
  const marker = `::orca-webhook{hook="${hookId}"}`
  assert.equal(markdownBlocks(marker, true, true)[0].webhook, hookId)
  assert.equal(markdownBlocks('```md\n' + marker + '\n```', true, true).some((row) => row.webhook), false)
  assert.equal(markdownBlocks(marker, true, false).some((row) => row.webhook), false)
  const bot = { id: 'bot', name: 'Hook Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null }
  let clipboardWrites = 0
  const { desktop, calls } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {},
    'bots.list': { bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'webhooks.card': { hookId, botId: bot.id, state: 'live', url: 'https://example.test/hook', automationName: 'Build' },
    'webhooks.reveal': { url: 'https://example.test/test-url' }
  }, { serve: async (method) => { assert.equal(method, 'native.clipboard.write'); clipboardWrites++; return {} } })
  const tab = { sessionId: 'session-1', agent: 'claude' }
  const elsewhere = desktop.chat({ id: 'folder:other' }, tab, () => {}, () => {})
  const owner = desktop.chat({ id: 'folder:home' }, tab, () => {}, () => {})
  try {
    const card = await elsewhere.readWebhookCard(hookId)
    assert.equal(card.canCopy, false)
    assert.equal(Object.hasOwn(card, 'url'), false)
    assert.equal(await elsewhere.copyWebhookCard(hookId, () => true), false)
    assert.equal(calls.filter(({ method }) => method === 'webhooks.reveal').length, 0)
    assert.equal(await owner.copyWebhookCard(hookId, () => true), true)
    assert.equal(clipboardWrites, 1)
  } finally { elsewhere.dispose(); owner.dispose() }
})

test('Harmony terminal starts and resets without a system structuredClone', async () => {
  const native = { exports: {} }
  runInNewContext(loadRuntime, { setTimeout, clearTimeout, structuredClone: undefined })(native, native.exports, requirePlatform)
  const { client, publish } = desktopStub({})
  const desktop = native.exports.openWorkspaceOperations(client, '', {})
  let rendered
  const terminal = desktop.terminal({ id: 'repo::main' }, { terminal: 'term-harmony' }, 24, 4, () => rendered?.())
  try {
    await new Promise((resolve) => {
      rendered = resolve
      publish('terminal.subscribe', { type: 'scrollback', streamId: 1, cols: 24, rows: 4,
        serialized: '\x1b[?1hbefore\x1bc鸿蒙终端' })
    })
    const frame = terminal.frame(0, 4)
    assert.equal(frame.outputError, '')
    assert.equal(frame.lines[0].runs.map((run) => run.text).join('').trim(), '鸿蒙终端')
  } finally { terminal.dispose() }
})

test('terminal selection copies wide cells, follows scrollback and clears on a new snapshot', async () => {
  const { desktop, publish } = desktopStub({})
  let rendered
  const terminal = desktop.terminal({ id: 'repo::main' }, { terminal: 'term-1' }, 12, 4,
    () => rendered?.())
  const output = (event) => new Promise((resolve) => {
    rendered = resolve
    publish('terminal.subscribe', event)
  })
  try {
    await output({ type: 'scrollback', streamId: 1, cols: 12, rows: 4, serialized: '甲乙 abcde0123456789\r\nfinal' })
    assert.equal(terminal.selectWord(0, 1), true)
    assert.deepEqual(terminal.frame(0, 4).selection, { start: { row: 0, col: 0 }, end: { row: 0, col: 3 } })
    assert.equal(terminal.selectionText(), '甲乙')
    assert.equal(terminal.moveSelection(false, 1, 5), false)
    assert.equal(terminal.selectionText(), '甲乙 abcde01234567')
    await output({ type: 'data', chunk: '\r\nlast\r\nnew line' })
    assert.equal(terminal.selectionText(), '甲乙 abcde01234567')
    terminal.selectAll()
    assert.equal(terminal.selectionText(), '甲乙 abcde0123456789\nfinal\nlast\nnew line')
    await output({ type: 'resized', cols: 16, rows: 4, serialized: 'fresh' })
    assert.equal(terminal.frame(0, 4).selection, null)
    assert.equal(terminal.selectionText(), '')
  } finally { terminal.dispose() }
})

test('terminal layout respects phone width, orientation and the explicit layout', () => {
  const { terminalPaneDirection, windowFitsSideBySide } = bundle.exports
  assert.equal(windowFitsSideBySide(599), false)
  assert.equal(terminalPaneDirection({ width: 380, height: 760 }, 'side-by-side'), 'column')
  assert.equal(terminalPaneDirection({ width: 640, height: 800 }, 'auto'), 'column')
  assert.equal(terminalPaneDirection({ width: 800, height: 640 }, 'auto'), 'row')
  assert.equal(terminalPaneDirection({ width: 800, height: 640 }, 'stacked'), 'column')
})

test('terminal predicts only after a confirmed key and never copies speculative text', async () => {
  const replies = { 'terminal.send': { send: { accepted: true, writeSettlement: { outcome: 'accepted' } } } }
  const { desktop, publish } = desktopStub(replies)
  const terminal = desktop.terminal({ id: 'repo::main' }, { terminal: 'term-1' }, 40, 10, () => {})
  const predicted = () => terminal.frame(0, 10).lines.flatMap(row => row.runs).filter(run => run.predicted).map(run => run.text).join('')
  try {
    terminal.setEcho('always', 'underline')
    publish('terminal.subscribe', { type: 'scrollback', streamId: 1, cols: 40, rows: 10, serialized: '$ ' })
    await new Promise(resolve => setTimeout(resolve, 30))
    await terminal.send('a', false)
    assert.equal(predicted(), '')
    publish('terminal.subscribe', { type: 'data', chunk: 'a' })
    await new Promise(resolve => setTimeout(resolve, 30))
    await terminal.send('b', false)
    assert.equal(predicted(), 'b')
    terminal.selectAll()
    assert.equal(terminal.selectionText().trim(), '$ a')
    terminal.clearSelection()
    replies['terminal.send'] = { send: { accepted: true, writeSettlement: { outcome: 'unverifiable' } } }
    await assert.rejects(terminal.send('c', false), /没有确认/)
    assert.equal(predicted(), '')
    assert.equal(predicted(), '')
  } finally { terminal.dispose() }
})

test('terminal reconnects output and requires desktop settlement before accepting typed input', async () => {
  const replies = { 'terminal.send': { send: { accepted: true, writeSettlement: { outcome: 'accepted' } } } }
  const { desktop, publish, calls, streamCalls, setState, cutover } = desktopStub(replies)
  const workspace = { id: 'repo::main', executionHost: 'runtime:example' }
  let rendered
  const terminal = desktop.terminal(workspace, { terminal: 'term-1', incarnationId: 'instance-1' }, 24, 4, () => rendered?.())
  const output = (event) => new Promise((resolve) => {
    rendered = resolve
    publish('terminal.subscribe', event)
  })
  const lines = () => terminal.frame(0, 4).lines.map(({ runs }) => runs.map(({ text }) => text).join('').trimEnd())
  try {
    assert.equal(streamCalls.at(-1).params.capabilities.terminalBinaryStream, 1)
    await output({ type: 'scrollback', streamId: 1, cols: 24, rows: 4, serialized: 'ready\r\n' })
    await terminal.send('echo 中文', true)
    assert.equal(calls[0].params.text, 'echo 中文')
    assert.equal(calls[0].params.enter, true)
    assert.equal(calls[0].params.expectedIncarnationId, 'instance-1')
    assert.equal(calls[0].envelope.executionHost, workspace.executionHost)
    replies['terminal.send'] = { send: { accepted: true, writeSettlement: { outcome: 'unverifiable' } } }
    await assert.rejects(terminal.send('ambiguous', true), /没有确认/)
    await output({ type: 'end' })
    assert.match(terminal.frame(0, 4).outputError, /中断/)
    terminal.retryOutput()
    await output({ type: 'scrollback', streamId: 1, cols: 24, rows: 4, serialized: 'retried\r\n' })
    assert.equal(terminal.frame(0, 4).outputError, '')
    assert(lines().includes('retried'))
    setState('disconnected')
    assert(lines().includes('retried'))
    await assert.rejects(terminal.send('do not queue', true), /未发送/)
    setState('connected')
    await output({ type: 'scrollback', streamId: 1, cols: 24, rows: 4, serialized: 'reconnected\r\n' })
    await output({ type: 'data', chunk: '实时输出' })
    assert.deepEqual(lines().slice(0, 2), ['reconnected', '实时输出'])
    cutover()
    await output({ type: 'scrollback', streamId: 1, cols: 24, rows: 4, serialized: 'relay' })
    assert.equal(lines()[0], 'relay')
    assert.equal(streamCalls.at(-1).params.capabilities.terminalBinaryStream, 1)
    replies['terminal.send'] = { send: { accepted: true, writeSettlement: { outcome: 'accepted' } } }
    await terminal.send('中文', false, false, '\u001b[D')
    assert.equal(calls.at(-1).params.text, '中文\u001b[D')
    assert.equal(calls.at(-1).params.enter, false)
    assert.equal(calls.length, 3)
  } finally { terminal.dispose() }
})

test('workspace tab updates preserve the valid delta base and can retry after stream failure', () => {
  const { desktop, publish, cutover } = desktopStub({})
  const workspace = { id: 'repo::main', executionHost: 'runtime:example' }
  const received = []
  const errors = []
  const read = () => desktop.watchTabs(workspace, (tabs) => received.push(tabs), (error) => errors.push(error))
  const emit = (event) => publish('session.tabs.subscribe', { worktree: 'id:repo::main', publicationEpoch: 'host-1', ...event })
  const terminal = { id: 'tab-1', type: 'terminal', terminal: 'term-1' }
  const chat = { id: 'tab-2', type: 'agent-session', sessionId: 'session-2' }
  let stop = read()
  try {
    emit({ type: 'snapshot', snapshotVersion: 2, tabsRevision: 2, tabs: [terminal] })
    emit({ type: 'updated', snapshotVersion: 1, tabsRevision: 1, tabs: [] })
    emit({ type: 'updated', snapshotVersion: 3, tabsRevision: 3, tabsDelta: { baseRevision: 2, tabs: [0, chat] } })
    assert.deepEqual(received.map((tabs) => tabs.map(({ id }) => id)), [['tab-1'], ['tab-1', 'tab-2']])
    cutover()
    emit({ type: 'snapshot', snapshotVersion: 1, tabsRevision: 1, tabs: [chat] })
    emit({ type: 'updated', snapshotVersion: 2, tabsRevision: 2, tabsDelta: { baseRevision: 1, tabs: [0, terminal] } })
    assert.deepEqual(received.slice(2).map((tabs) => tabs.map(({ id }) => id)), [['tab-2'], ['tab-2', 'tab-1']])
    emit({ type: 'error', message: '会话列表连接中断' })
    assert.deepEqual(errors, ['会话列表连接中断'])
    stop()
    stop = read()
    emit({ type: 'snapshot', publicationEpoch: 'host-2', snapshotVersion: 1, tabsRevision: 1, tabs: [chat, terminal] })
    assert.deepEqual(received.at(-1).map(({ id }) => id), ['tab-2', 'tab-1'])
  } finally { stop() }
})

test('Home Usage reads live account quota per desktop and discards stale refresh replies', async () => {
  const snapshot = (usedPercent) => ({ claude: { accounts: [], activeAccountId: null },
    codex: { accounts: [], activeAccountId: null }, rateLimits: {
      claude: { provider: 'claude', status: 'ok', error: null, updatedAt: 100,
        session: { usedPercent, windowMinutes: 300, resetsAt: 500, resetDescription: null }, weekly: null },
      codex: null, inactiveClaudeAccounts: [], inactiveCodexAccounts: []
    } })
  let totalAgents = 4
  let usageFails = false
  let invalidUsage = false
  const { calls, client, publish, setState } = desktopStub({
    'stats.summary': () => ({ totalAgentsSpawned: totalAgents, totalPRsCreated: 'invalid', totalAgentTimeMs: 60000 }),
    'accounts.list': ({ refreshUsage }) => {
      if (refreshUsage && invalidUsage) return { invalid: true }
      if (usageFails) throw new Error('fixture refresh failed')
      return snapshot(refreshUsage ? 20 : 10)
    }
  })
  const views = []
  const usage = openHomeUsage(client, 'mac', (view) => views.push(view))
  const percentage = () => views.at(-1).sections[0]?.cards[0]?.meters[0].used
  try {
    await new Promise(setImmediate)
    assert.deepEqual(views.at(-1).stats, { totalAgentsSpawned: 4, totalPRsCreated: 0, totalAgentTimeMs: 60000 })
    assert.equal(views.at(-1).id, 'mac')
    publish('accounts.subscribe', { type: 'error' })
    await new Promise(setImmediate)
    assert.equal(percentage(), 10)
    totalAgents = 6
    const refresh = usage.refresh()
    assert.equal(views.at(-1).refreshing, true)
    publish('accounts.subscribe', { type: 'snapshot', snapshot: snapshot(60) })
    await refresh
    assert.equal(percentage(), 60)
    assert.equal(views.at(-1).refreshing, false)
    assert.equal(views.at(-1).stats.totalAgentsSpawned, 6)
    assert.deepEqual(calls.at(-1).params, { refreshUsage: true })
    usageFails = true
    await usage.refresh()
    assert.equal(views.at(-1).refreshFailed, true)
    assert.equal(percentage(), 60)
    usageFails = false
    invalidUsage = true
    await usage.refresh()
    assert.equal(views.at(-1).refreshFailed, true)
    assert.equal(percentage(), 60)
    publish('accounts.subscribe', { type: 'snapshot', snapshot: snapshot(70) })
    assert.equal(views.at(-1).refreshFailed, false)
    assert.equal(percentage(), 70)
    invalidUsage = false
    const stale = usage.refresh()
    setState('disconnected')
    assert.equal(percentage(), undefined)
    assert.equal(views.at(-1).state, 'offline')
    setState('connected')
    await stale
    assert.equal(views.at(-1).state, 'loading')
    publish('accounts.subscribe', { type: 'ready', snapshot: snapshot(0) })
    assert.equal(percentage(), 0)
  } finally { usage.dispose() }
})

test('Home Agents respects desktop verdicts, worker lineage, search, and owning hosts', async () => {
  const lead = { paneKey: 'lead', prompt: '', agentType: 'claude', activity: { listed: true, title: 'Review', sortAt: 2,
    status: 'working', unread: false, clearable: false } }
  const worker = { paneKey: 'worker', prompt: '', agentType: 'codex', activity: { listed: true, title: 'Tests', sortAt: 1,
    status: 'done', unread: true, clearable: true, childOf: 'lead', foldedChild: true } }
  const worktree = { worktreeId: 'work', hostId: 'runtime:example', agents: [lead, worker] }
  const info = { agents: worktree.agents.map((agent) => ({ agent, worktreeId: 'work', workspaceName: 'Topic', repo: 'app' })), rows: [worktree] }
  const views = new Map([['mac', { live: true, info }]])
  const hosts = [{ id: 'mac', name: 'Mac' }]
  const list = (overrides = {}, query = '') => homeAgentSections(hosts, views, { hostFilter: '', query,
    view: { groupBy: 'status', showWorkers: true, unreadOnly: false, ...overrides } })
  const rows = list().sections.flatMap((section) => section.rows)
  assert.deepEqual(rows.map((row) => [row.title, row.depth, row.executionHost]), [['Review', 0, 'runtime:example'], ['Tests', 0, 'runtime:example']])
  assert.deepEqual(list({ groupBy: 'desktop' }).sections[0].rows.map((row) => [row.title, row.depth, row.executionHost]), [['Review', 0, 'runtime:example'], ['Tests', 1, 'runtime:example']])
  assert.deepEqual(list({ showWorkers: false }).sections.flatMap((section) => section.rows).map((row) => row.paneKey), ['lead'])
  assert.equal(list({ unreadOnly: true }, 'tests').sections[0].rows[0].clearable, true)
  views.set('mac', { live: false, info })
  const stale = list().sections[0].rows[0]
  assert.equal(stale.offline, true)
  assert.equal(stale.unread, undefined)
  assert.equal(stale.clearable, false)

  const { client, calls } = desktopStub({ 'agentActivity.setRead': { applied: true }, 'agentActivity.clear': { applied: true } })
  await writeHomeAgentActivity(client, ['worker'], 'read', () => true)
  await assert.rejects(writeHomeAgentActivity(client, ['worker'], 'clear', () => false), /连接已变更/)
  assert.deepEqual(calls.map(({ method, params }) => ({ method, params })), [
    { method: 'agentActivity.setRead', params: { paneKeys: ['worker'], read: true } }
  ])
})

test('Accounts switches a WSL Codex login with its dedicated RPC and rejects writes after disconnect', async () => {
  const target = { runtime: 'wsl', wslDistro: 'Ubuntu' }
  const account = { id: 'codex-wsl', email: 'codex@example.test', managedHomeRuntime: 'wsl', wslDistro: 'Ubuntu', updatedAt: 10 }
  const snapshot = { claude: { accounts: [], activeAccountId: null }, codex: {
    accounts: [account], activeAccountId: null, activeAccountIdsByRuntime: { host: null, wsl: { Ubuntu: 'codex-wsl' } }
  }, rateLimits: { claude: null, codexTarget: target, inactiveClaudeAccounts: [], inactiveCodexAccounts: [],
    codex: { provider: 'codex', session: null, weekly: null, status: 'ok', error: null, updatedAt: 20,
      rateLimitResetCredits: { availableCount: 1 } } } }
  const { desktop, publish, setState, calls } = desktopStub({ 'accounts.list': snapshot,
    'status.get': { capabilities: ['accounts.codex-reset-credit.v1'] }, 'accounts.selectCodexForTarget': {},
    'accounts.consumeCodexResetCredit': ({ expectedScope }) => ({ outcome: 'reset', scope: expectedScope, snapshot }) })
  const views = []
  const session = desktop.accounts((view) => views.push(view))
  try {
    publish('accounts.subscribe', { type: 'ready', snapshot })
    await new Promise(setImmediate)
    assert.equal(views.at(-1).sections[1].cards[1].active, true)
    assert.equal(views.at(-1).target, 'Ubuntu')
    assert.equal(views.at(-1).resetCount, 1)
    session.prepareReset()
    await session.consumeReset()
    const reset = calls.find(({ method }) => method === 'accounts.consumeCodexResetCredit')
    assert.equal(reset.params.expectedScope.accountRevision, 10)
    assert.deepEqual(reset.params.expectedScope.target, target)
    await session.select('codex', '')
    assert.deepEqual(calls.find(({ method }) => method === 'accounts.selectCodexForTarget').params, { accountId: null, target })
    session.prepareReset()
    setState('disconnected')
    assert.equal(views.at(-1).resetCount, 0)
    await assert.rejects(session.consumeReset(), /重新确认/)
    assert.equal(calls.filter(({ method }) => method === 'accounts.consumeCodexResetCredit').length, 1)
  } finally { session.dispose() }
})

test('MCP limits workspace changes to the current host inventory and requires a matching add preview', async () => {
  const all = { later: true, on: [], off: [] }
  const server = { id: 'one', name: 'Docs', detail: '', transport: 'http', workspaces: all }
  const { desktop, calls, reconnect } = desktopStub({
    'mcpServers.list': { servers: [server] },
    'preflight.detectAgents': ['codex'],
    'folderWorkspace.list': { folderWorkspaces: [{ id: 'docs', folderPath: '/docs', name: 'Docs' }] },
    'mcpServers.setWorkspaces': ({ workspaces }) => ({ server: { ...server, workspaces } }),
    'mcpServers.previewPaste': { servers: [{ name: 'Docs', transport: 'http', detail: '' }] },
    'mcpServers.add': { server }
  })
  const session = desktop.mcp()
  await session.list()
  assert.deepEqual((await session.inventory()).choices.map(({ id }) => id), ['folder:docs'])
  const scoped = await session.workspace('one', 'folder:docs')
  assert.deepEqual(scoped.workspaces, { later: false, on: ['folder:docs'], off: [] })
  assert.deepEqual(calls.at(-1).params.base, all)
  const source = 'https://mcp.example.test/docs'
  await session.preview(source)
  await assert.rejects(session.add('https://mcp.example.test/other'), /重新预览/)
  await session.add(source)
  await session.preview(source)
  await assert.rejects(session.add(source, [{ key: 'X-Demo', value: 'a\nb' }]), /请求头/)
  await session.add(source, [{ key: 'X-Demo', value: 'fixture' }])
  assert.equal(calls.at(-1).params.config.url, source)
  assert.deepEqual(calls.at(-1).params.config.headers, [{ key: 'X-Demo', value: 'fixture' }])
  reconnect()
  await assert.rejects(async () => session.workspace('one', 'folder:docs'), /连接已变更/)
  assert.equal(calls.filter(({ method }) => method === 'mcpServers.setWorkspaces').length, 1)
})

test('MCP catalog opens installed apps and requires their configured inputs before adding', async () => {
  const installed = { id: 'installed', name: 'linear', detail: 'https://mcp.linear.app/mcp', transport: 'http' }
  const { desktop, calls } = desktopStub({ 'mcpServers.list': { servers: [installed] },
    'mcpServers.add': ({ source, name }) => ({ server: { id: 'new', detail: source, transport: 'http', name } }) })
  const session = desktop.mcp()
  await session.list()
  assert.equal(session.catalog().find(({ id }) => id === 'linear').addedId, installed.id)
  assert.equal((await session.addApp('linear', '', '')).id, installed.id)
  await assert.rejects(session.addApp('github', '', ''), /访问令牌/)
  assert(!calls.some(({ method }) => method === 'mcpServers.add'))
  assert.equal((await session.addApp('vercel', '', '')).id, 'new')
  assert.deepEqual(calls.at(-1).params, { source: 'https://mcp.vercel.com', name: 'vercel' })
})

test('MCP diagnostics only project statuses for listed services and coalesce matching reads', async () => {
  const { desktop, calls } = desktopStub({
    'mcpServers.list': { servers: [{ id: 'docs', name: 'Docs', transport: 'http', detail: '' }] },
    'mcpServers.problems': { problems: { docs: { kind: 'failed', detail: 'process output' }, gone: { kind: 'sign-in' } } }
  })
  const session = desktop.mcp()
  try {
    await session.list()
    const [first, second] = await Promise.all([session.problems(), session.problems()])
    assert.deepEqual(first, [{ id: 'docs', kind: 'failed' }])
    assert.deepEqual(second, first)
    assert.equal(calls.filter(({ method }) => method === 'mcpServers.problems').length, 1)
  } finally { session.dispose() }
})

test('MCP imports only the displayed source and rechecks the count of sessions to restart', async () => {
  let count = 2
  const server = { id: 'imported', name: 'Docs', detail: '', transport: 'http' }
  const { desktop, calls } = desktopStub({
    'mcpServers.list': { servers: [] },
    'mcpServers.discover': { servers: [{ key: 'docs', name: 'Docs', detail: '', removesFrom: ['codex'], movable: true }] },
    'mcpServers.move': { server },
    'mcpServers.sessions.stale': () => ({ count, restartable: count }),
    'mcpServers.sessions.restart': { restarted: 1, skipped: 0 }
  })
  const session = desktop.mcp()
  try {
    await session.list()
    const [row] = await session.discover()
    await assert.rejects(session.importServer(row.id, true, ['claude']), /重新读取/)
    await session.importServer(row.id, true, row.agents)
    assert.deepEqual(calls.at(-1).params, { key: 'docs', agents: ['codex'] })
    assert.equal(await session.staleSessions(), 2)
    count = 1
    await assert.rejects(session.restartSessions(2), /已变更/)
    assert(!calls.some(({ method }) => method === 'mcpServers.sessions.restart'))
    assert.equal(await session.staleSessions(), 1)
    assert.deepEqual(await session.restartSessions(1), { restarted: 1, skipped: 0 })
  } finally { session.dispose() }
})

test('MCP login accepts only the callback for its current desktop attempt and cancels when closed', async () => {
  const signIn = { state: 'waiting', flowId: 'sample-flow', revision: 1, expiresAt: Date.now() + 60_000,
    authorizationUrl: 'https://mcp.example.test/authorize?state=sample-state', redirectUri: 'http://127.0.0.1:8080/callback' }
  const { desktop, calls } = desktopStub({
    'mcpServers.list': { servers: [{ id: 'docs', name: 'Docs', detail: '', signIn: { state: 'signed-out' } }] },
    'mcpServers.signIn.start': signIn,
    'mcpServers.signIn.finish': { ...signIn, revision: 2, state: 'done' },
    'mcpServers.signIn.cancel': {}
  })
  const mcp = desktop.mcp()
  try {
    await mcp.list()
    const views = []
    const attempt = mcp.signIn('docs', (view) => views.push(view))
    await new Promise(setImmediate)
    assert.equal(views.at(-1).state, 'waiting')
    await assert.rejects(attempt.finish('http://127.0.0.1:8080/callback?state=wrong'), /不匹配/)
    assert(!calls.some(({ method }) => method === 'mcpServers.signIn.finish'))
    await attempt.finish('http://127.0.0.1:8080/callback?state=sample-state&code=sample-code')
    assert.equal(views.at(-1).state, 'done')
    assert.deepEqual(calls.at(-1).params, { flowId: 'sample-flow', query: 'state=sample-state&code=sample-code' })
    const pending = mcp.signIn('docs', () => {})
    await new Promise(setImmediate)
    pending.dispose()
    assert.deepEqual(calls.at(-1).params, { flowId: 'sample-flow' })
    assert.equal(calls.at(-1).method, 'mcpServers.signIn.cancel')
  } finally { mcp.dispose() }
})

test('chat tail follows reader intent across long replies, paging, and layout corrections', () => {
  const tail = new ChatTail()
  tail.measure(350, false)
  assert.equal(tail.following, true)
  tail.measure(2, true)
  assert.equal(tail.following, false)
  assert.equal(tail.showLatest, false)
  tail.measure(80, false)
  assert.equal(tail.showLatest, false)
  tail.measure(81, false)
  assert.equal(tail.showLatest, true)
  tail.measure(0, false)
  assert.equal(tail.following, false)
  tail.measure(1, true)
  assert.equal(tail.following, true)
  tail.measure(Infinity, true)
  assert.equal(tail.showLatest, true)
  tail.jump()
  assert.equal(tail.following, true)
  assert.equal(tail.showLatest, false)
})

test('chat groups consecutive shell and edit activity and keeps raw output out of the transcript', async () => {
  const sessionId = 'session-tools'
  const turnScope = { kind: 'turn', turnItemId: 'turn-1' }
  const payload = (head, truncated = false) => ({ head, byteLength: Buffer.byteLength(head), digest: 'a'.repeat(64), truncated })
  const item = (itemId, sequence, body, fields = {}) => ({ itemId, sequence, revision: 1, observedAt: 1000, turnScope, body, ...fields })
  const message = (text) => ({ kind: 'message', role: 'assistant', blocks: [{ type: 'text', text }] })
  const shell = (command, output) => ({ kind: 'tool-call', name: 'shell', input: { command }, state: 'completed', exitCode: 0, durationMs: 123, output })
  const patch = 'diff --git a/notes.md b/notes.md\n--- a/notes.md\n+++ b/notes.md\n@@ -1 +1 @@\n-old\n+new\n'
  const cursor = (sequence) => ({ epoch: 'epoch-tools', sequence })
  const { desktop, publish, calls } = desktopStub({
    'agentSession.hold': {},
    'agentSession.release': {},
    'agentSession.item': ({ itemId }) => ({ item: item(itemId, 2, shell('rg notes', payload('full shell output'))) })
  })
  let receiveView
  const nextView = (event) => new Promise((resolve) => { receiveView = resolve; publish('agentSession.subscribe', event) })
  const chat = desktop.chat({ id: 'repo::topic' }, { sessionId, agent: 'codex' }, (view) => receiveView?.(view), assert.fail)
  try {
    await new Promise(setImmediate)
    const clipped = { ...payload('long output from rg', true), byteLength: 90 }
    const view = await nextView({ type: 'snapshot', sessionId, fence: 7,
      page: { sessionId, epoch: 'epoch-tools', direction: 'before', items: [item('start', 1, message('先查文件。')),
        item('search', 2, shell('rg notes', clipped), { shortened: true }),
        item('check', 3, shell('git diff --check', payload('check output'))),
        item('diff', 4, { kind: 'diff', path: 'notes.md', patch: payload(patch) }),
        item('reply', 5, message('文件已更新。'))], submissions: [], removedItemIds: [],
      window: { oldest: cursor(1), newest: cursor(5), nextCursor: cursor(1) }, hasOlder: false, hasNewer: false } })
    assert.deepEqual(view.items.map(({ kind, text }) => [kind, text]), [['message', '先查文件。'], ['tools', ''], ['message', '文件已更新。']])
    const run = view.items[1]
    assert.equal(run.title, '已运行 2 条命令和已编辑 1 个文件')
    assert.deepEqual(run.tools.map(({ title }) => title), ['rg notes', 'git diff --check', 'notes.md'])
    assert.match(run.tools[0].status, /退出码 0 · 123 毫秒/)
    assert.match(run.tools[0].preview, /^long output from rg/)
    assert.equal(run.tools[2].added, 1)
    assert.equal(run.tools[2].removed, 1)
    assert.equal(run.tools[2].output, '-old\n+new')
    assert.deepEqual(await chat.readToolOutput(run.tools[0].fullId), { text: 'full shell output', note: '' })
    assert.deepEqual(calls.find(({ method }) => method === 'agentSession.item').params, { sessionId, itemId: 'search' })
    const next = await nextView({ type: 'batch', sessionId, batch: { cursor: cursor(6), items: [item('check', 3, shell('git diff --check', payload('revised output')), { revision: 2 })], submissions: [], removedItemIds: [] } })
    assert.equal(next.items[1].id, run.id)
    assert.notEqual(next.items[1].toolKey, run.toolKey)
    const settled = await nextView({ type: 'reset', sessionId, fence: 7, page: { sessionId, epoch: 'epoch-tools', direction: 'before',
      items: [item('user', 1, { ...message('改一下文件'), role: 'user' }, { turnScope: { kind: 'thread' } }),
        item('turn-1', 2, { kind: 'turn', turnId: 'provider-turn', state: 'completed', outcome: 'success', userItemId: 'user',
          startedAt: 1000, completedAt: 143000 }, { turnScope: { kind: 'thread' } }),
        item('progress', 3, message('先查文件。')), item('command', 4, shell('rg notes', payload('raw output'))),
        item('answer', 5, message('文件已更新。'))], submissions: [], removedItemIds: [],
      window: { oldest: cursor(1), newest: cursor(5), nextCursor: cursor(1) }, hasOlder: false, hasNewer: false } })
    assert.deepEqual(settled.items.filter(({ folded }) => !folded).map(({ id }) => id), ['user', 'turn:user', 'answer'])
    assert.equal(settled.items[1].title, '工作了 2m 22s')
    assert.equal(settled.items[1].collapsible, true)
    assert.deepEqual(settled.items.filter(({ folded }) => folded).map(({ kind }) => kind), ['message', 'tools'])
  } finally { chat.dispose() }
})

test('structured chat renders history and sends Chinese text using a desktop-valid operation ID', async () => {
  const sessionId = 'session-send'
  const epoch = 'epoch-send'
  const workspace = { id: 'repo::topic', executionHost: 'runtime:example' }
  const prompt = '用中文回复我'
  const message = (role, text) => ({ kind: 'message', role, blocks: [{ type: 'text', text }] })
  const item = (itemId, sequence, body, revision = 1) => ({ itemId, sequence, revision, observedAt: 1000,
    turnScope: { kind: 'thread' }, body })
  const first = { epoch, sequence: 3 }
  const replies = {
    'agentSession.hold': {}, 'agentSession.release': {}, 'agentSession.options': {},
    'status.get': { capabilities: [] },
    'agentSession.history': ({ cursor, direction }) => {
      assert.deepEqual(cursor, { epoch, sequence: 2 })
      assert.equal(direction, 'before')
      const oldest = { epoch, sequence: 1 }
      return { ok: true, page: { sessionId, epoch, direction, items: [item('earliest', 1, message('user', '更早的消息'))],
        submissions: [], removedItemIds: [], window: { oldest, newest: oldest, nextCursor: oldest }, hasOlder: false, hasNewer: true } }
    },
    'agentSession.send': ({ envelope }) => {
      assert.match(envelope.clientOperationId, /^\d{13}-[0-9a-f]{32}$/)
      assert.equal(envelope.expectedRuntimeFence, 7)
      return { ok: true, value: { clientMessageId: envelope.clientOperationId,
        submission: { dispatchState: 'dispatched' } } }
    }
  }
  const { client, desktop, calls, publish, setState, cutover } = desktopStub(replies)
  const sendRequest = client.sendRequest
  const delayedText = '连接切换前尚未发出的消息'
  let allowDispatch
  const dispatchGate = new Promise((resolve) => { allowDispatch = resolve })
  let holdHistory = false
  let allowHistory
  const historyGate = new Promise((resolve) => { allowHistory = resolve })
  client.sendRequest = async (method, params, options) => {
    if (method === 'agentSession.send' && params.body.blocks[0]?.text === delayedText) await dispatchGate
    if (method === 'agentSession.history' && holdHistory) await historyGate
    return sendRequest(method, params, options)
  }
  const views = []
  const chat = desktop.chat(workspace, { sessionId, agent: 'codex' }, (view) => views.push(view), assert.fail)
  const publishView = async (event) => {
    publish('agentSession.subscribe', { sessionId, ...event })
    await new Promise((resolve) => setTimeout(resolve, 30))
    return views.at(-1)
  }
  try {
    await assert.rejects(chat.send(prompt), /正在同步/)
    await new Promise(setImmediate)
    const snapshot = { type: 'snapshot', fence: 7, page: { sessionId, epoch, direction: 'before',
      items: [item('earlier', 2, message('assistant', '**已有回复**')),
        item('diff', 3, { kind: 'diff', path: 'notes.md', patch: { head: '+说明', byteLength: 7, truncated: false } })],
      submissions: [], removedItemIds: [], window: { oldest: { epoch, sequence: 2 }, newest: first, nextCursor: first },
      hasOlder: true, hasNewer: false } }
    const refused = await publishView({ type: 'error', message: '桌面暂时无法读取消息' })
    assert.equal(refused.readError, '桌面暂时无法读取消息')
    assert.equal(refused.canSend, false)
    chat.retryRead()
    const view = await publishView(snapshot)
    assert.equal(view.readError, '')
    assert.equal(view.canSend, true)
    assert.deepEqual(view.items.map(({ text }) => text), ['**已有回复**', ''])
    assert.equal(view.items[1].tools[0].output, '+说明')
    assert.equal(view.hasOlder, true)
    await chat.older()
    await chat.send(prompt)
    const writes = calls.filter(({ method }) => method === 'agentSession.send')
    assert.equal(writes.length, 1)
    assert.equal(writes[0].envelope.executionHost, workspace.executionHost)
    assert.deepEqual(writes[0].params.body, message('user', prompt))
    const live = await publishView({ type: 'batch', batch: { cursor: { epoch, sequence: 6 },
      items: [item('status', 4, { kind: 'status', tone: 'warning', text: '上一次运行失败' }),
        item('echo', 5, message('user', prompt)), item('reply', 6, message('assistant', '收到'))],
      submissions: [], removedItemIds: [] } })
    assert.deepEqual(live.items.slice(0, 4).map(({ text }) => text), ['更早的消息', '**已有回复**', '', '上一次运行失败'])
    assert.deepEqual(live.items.slice(-2).map(({ role, text }) => ({ role, text })), [
      { role: 'user', text: prompt }, { role: 'assistant', text: '收到' }
    ])
    const revised = await publishView({ type: 'batch', batch: { cursor: { epoch, sequence: 7 },
      items: [item('reply', 6, message('assistant', '收到，我会用中文回复。'), 2)], submissions: [], removedItemIds: [] } })
    assert.equal(revised.items.at(-1).text, '收到，我会用中文回复。')
    replies['agentSession.send'] = { ok: true, value: { queued: { state: 'waiting' } } }
    await chat.send('排队的后续消息')
    const ids = calls.filter(({ method }) => method === 'agentSession.send').map(({ params }) => params.envelope.clientOperationId)
    assert.equal(new Set(ids).size, 2)
    const delayed = assert.rejects(chat.send(delayedText), /消息未发送/)
    setState('disconnected')
    await assert.rejects(chat.send(prompt), /正在同步/)
    assert.equal(calls.filter(({ method }) => method === 'agentSession.send').length, 2)
    setState('connected')
    await new Promise(setImmediate)
    assert.equal((await publishView({ ...snapshot, fence: 8 })).canSend, true)
    allowDispatch()
    await delayed
    assert.equal(calls.filter(({ method }) => method === 'agentSession.send').length, 2)
    holdHistory = true
    const staleHistory = chat.older()
    cutover()
    await new Promise(setImmediate)
    assert.equal((await publishView({ ...snapshot, fence: 9 })).canSend, true)
    allowHistory()
    await staleHistory
    await new Promise((resolve) => setTimeout(resolve, 30))
    assert.equal(views.at(-1).items.some(({ id }) => id === 'earliest'), false)
  } finally { chat.dispose() }
})

test('structured chat forks only a confirmed assistant response on its owning connection', async () => {
  const sessionId = 'session-1'
  const { desktop, publish, calls, reconnect } = desktopStub({
    'agentSession.hold': {},
    'agentSession.release': {},
    'status.get': { capabilities: ['agentSession.create.fork.v1'] },
    'agentSession.options': { forkSupport: 'supported' },
    'agentSession.agents': { agents: [{ agent: 'codex', capabilities: { fork: 'checkpoint' } }] },
    'agentSession.create': { ok: true, value: { sessionId: 'forked' } }
  })
  const views = []
  const chat = desktop.chat({ id: 'repo::topic', executionHost: 'runtime:example' }, { sessionId, agent: 'codex' },
    (view) => views.push(view), () => {})
  try {
    await new Promise(setImmediate)
    const cursor = { epoch: 'epoch-1', sequence: 5 }
    const reply = { itemId: 'reply', revision: 1, sequence: 5, observedAt: 1000,
      turnScope: { kind: 'turn', turnItemId: 'turn' }, body: { kind: 'message', role: 'assistant', blocks: [{ type: 'text', text: 'Reply' }] } }
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 1, page: { sessionId, epoch: cursor.epoch, direction: 'before',
      items: [{ itemId: 'turn', revision: 1, sequence: 4, observedAt: 900, turnScope: { kind: 'thread' },
        body: { kind: 'turn', turnId: 'turn', state: 'completed' } }, reply],
      submissions: [], removedItemIds: [], window: { oldest: null, newest: cursor, nextCursor: cursor }, hasOlder: false, hasNewer: false } })
    await new Promise((resolve) => setTimeout(resolve, 30))
    assert.equal(views.at(-1).items.find((row) => row.id === reply.itemId).canFork, true)
    await assert.rejects(chat.fork('turn'), /没有可分叉/)
    assert.equal(await chat.fork('reply'), 'forked')
    const created = calls.find(({ method }) => method === 'agentSession.create')
    assert.equal(created.envelope.executionHost, 'runtime:example')
    assert.deepEqual(created.params.forkFrom, { sessionId, throughItemId: 'reply' })
    reconnect()
    await assert.rejects(chat.fork('reply'))
    assert.equal(calls.filter(({ method }) => method === 'agentSession.create').length, 1)
  } finally { chat.dispose() }
})

test('slash menu reads real commands and clear dispatches a fenced session operation', async () => {
  const sessionId = 'session-commands'
  const { desktop, calls, publish, reconnect } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {},
    'agentSession.options': { conversationCommands: ['clear'] },
    'agentSession.commands': { commands: [{ name: 'notes', kind: 'command', description: 'Show notes' }] },
    'agentSession.conversationCommand': { ok: true, value: { state: 'completed', command: 'clear', replacementSessionId: 'new-session' } }
  })
  const worktree = { id: 'repo::topic', executionHost: 'runtime:example' }
  const chat = desktop.chat(worktree, { sessionId, agent: 'codex' }, () => {}, () => {})
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      page: { sessionId, epoch: 'epoch-1', direction: 'before', items: [], submissions: [], removedItemIds: [],
        window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false, hasNewer: false } })
    assert((await chat.commands()).some(({ title }) => title === '/notes'))
    assert.equal((await chat.command('/notes', false)).handled, false)
    await assert.rejects(chat.command('/clear', true), /移除附件/)
    await assert.rejects(chat.command('/compact', false), /support/i)
    assert.equal((await chat.command('/clear', false)).sessionId, 'new-session')
    const write = calls.find(({ method }) => method === 'agentSession.conversationCommand')
    assert.equal(write.params.command, 'clear')
    assert.equal(write.params.envelope.expectedRuntimeFence, 7)
    assert.equal(write.envelope.executionHost, worktree.executionHost)
    reconnect()
    await assert.rejects(chat.command('/clear', false), /正在同步/)
    assert.equal(calls.filter(({ method }) => method === 'agentSession.conversationCommand').length, 1)
  } finally { chat.dispose() }
})

test('chat keeps image-only messages and reads image paths from the owning workspace', async () => {
  const sessionId = 'session-images'
  const worktree = { id: 'repo::topic', executionHost: 'runtime:example' }
  const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lF8AAAAASUVORK5CYII='
  const path = '/workspace/screen.png'
  const { desktop, calls, publish } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {}, 'files.readChatImage': { isImage: true, mimeType: 'image/png', content: png }
  })
  const views = []
  const chat = desktop.chat(worktree, { sessionId, agent: 'codex' }, (view) => views.push(view), () => {})
  try {
    await new Promise(setImmediate)
    const message = { itemId: 'image', revision: 1, sequence: 1, observedAt: 1000, turnScope: { kind: 'thread' },
      body: { kind: 'message', role: 'assistant', blocks: [{ type: 'image-ref', path, alt: 'Screenshot' }] } }
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      page: { sessionId, epoch: 'epoch-1', direction: 'before', items: [message], submissions: [], removedItemIds: [],
        window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false, hasNewer: false } })
    await new Promise((resolve) => setTimeout(resolve, 35))
    assert.deepEqual(views.at(-1).items.find((row) => row.id === 'image').images, [{ uri: '', path, label: 'Screenshot' }])
    assert.equal(await chat.readImage(path), `data:image/png;base64,${png}`)
    const read = calls.find(({ method }) => method === 'files.readChatImage')
    assert.deepEqual(read.params, { worktree: 'id:repo::topic', path })
    assert.equal(read.envelope.executionHost, worktree.executionHost)
    const blocks = markdownBlocks('Before ![Screenshot](https://example.test/screen.png) after', true)
    assert.deepEqual(blocks.map((row) => row.kind), ['paragraph', 'image', 'paragraph'])
    assert.equal(blocks[1].image.uri, 'https://example.test/screen.png')
    assert(!markdownBlocks('![Unsafe](file:///screen.png)', true).some((row) => row.kind === 'image' && row.image.uri.startsWith('file:')))
  } finally { chat.dispose() }
})

test('Bot chat answers a current Google setup choice on its owning host and rejects stale choices', async () => {
  const sessionId = 'session-setup'
  const executionHost = 'runtime:server'
  const bot = { id: 'bot', name: 'Google Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'codex', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null, google: false }
  let run = { id: 'run', botId: 'bot', state: 'running', mode: 'unchosen', startedAt: 900, updatedAt: 1000,
    revision: 1, steps: {}, answers: {} }
  const { desktop, publish, calls } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {},
    'bots.list': { bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'bots.googleSetup.read': () => ({ run, blocker: null }),
    'bots.googleSetup.answer': ({ card, values }) => ({
      run: run = { ...run, revision: run.revision + 1, answers: { ...run.answers, [card]: { values, at: 1001 } } }, blocker: null
    }) })
  const views = []
  const chat = desktop.chat({ id: 'folder:home', executionHost }, { sessionId, agent: 'codex' }, (view) => views.push(view), () => {})
  try {
    await new Promise(setImmediate)
    const text = 'Google setup: choose how to set it up in Orca on your computer.'
    const item = { itemId: 'setup-start', revision: 1, sequence: 1, observedAt: 1000, turnScope: { kind: 'thread' },
      body: { kind: 'status', presentation: 'google-setup', text,
        googleSetup: { botId: 'bot', runId: 'run', card: 'path' } } }
    const progress = { ...item, itemId: 'setup-progress', sequence: 2,
      body: { ...item.body, googleSetup: { ...item.body.googleSetup, card: 'progress' } } }
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      page: { sessionId, epoch: 'epoch-1', direction: 'before', items: [item, progress], submissions: [], removedItemIds: [],
        window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false, hasNewer: false } })
    await new Promise((resolve) => setTimeout(resolve, 35))
    assert.equal(views.at(-1).items.find((row) => row.id === 'setup-start')?.text, text)
    assert.equal(views.at(-1).items[0].googleChoice, 'path')
    const shown = await chat.googleSetup(item.itemId)
    assert.deepEqual(shown.choices.map(({ id }) => id), ['do-it-for-me', 'guide-here', 'guide-browser', 'not-now'])
    await assert.rejects(chat.answerGoogleSetup(item.itemId, shown.revision, ['gmail']), /已变更/)
    const answer = await chat.answerGoogleSetup(item.itemId, shown.revision, ['guide-here'])
    assert.equal(answer.receipt, '在 Orca 中指导我')
    assert.equal(calls.at(-1).envelope.executionHost, executionHost)
    await assert.rejects(chat.answerGoogleSetup(item.itemId, shown.revision, ['guide-browser']), /已变更/)
    assert.equal(calls.filter(({ method }) => method === 'bots.googleSetup.answer').length, 1)
    run = { ...run, revision: 3, cardCopies: { path: 1 } }
    assert.equal((await chat.googleSetup(item.itemId)).open, false)
    run = { ...run, revision: 4, mode: 'do-it-for-me', steps: { account: { status: 'done' }, project: { status: 'active' } } }
    const progressView = await chat.googleSetup(progress.itemId)
    assert.equal(progressView.steps.find((step) => step.id === 'project').status, '进行中')
    await chat.answerGoogleSetup(progress.itemId, progressView.revision, ['let-me:project'])
    assert.deepEqual(calls.at(-1).params, { botId: 'bot', card: 'step', values: ['let-me', 'project'] })
  } finally { chat.dispose() }
})

test('chat searches the owning workspace and inserts a quoted file mention at the caret', async () => {
  const { chatFileMention, insertChatFileMention } = bundle.exports
  const worktree = { id: 'repo::topic', executionHost: 'runtime:example' }
  const path = 'docs/Release Notes.md'
  const { desktop, calls } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {}, 'files.searchPaths': { files: [{ relativePath: path }] }
  })
  const chat = desktop.chat(worktree, { sessionId: 'mentions', agent: 'codex' }, () => {}, () => {})
  try {
    const draft = '看一下 @Release 然后继续'
    const caret = '看一下 @Release'.length
    const query = chatFileMention(draft, caret)
    assert.equal(query, 'Release')
    const [file] = await chat.findFiles(query)
    assert.equal(file.id, path)
    assert.deepEqual(insertChatFileMention(draft, caret, path), {
      draft: '看一下 @"docs/Release Notes.md" 然后继续', caret: '看一下 @"docs/Release Notes.md" '.length
    })
    const request = calls.find(({ method }) => method === 'files.searchPaths')
    assert.deepEqual(request.params, { worktree: 'id:repo::topic', query: 'release', limit: 16 })
    assert.equal(request.envelope.executionHost, worktree.executionHost)
  } finally { chat.dispose() }
})

test('file explorer searches across folders on the owning execution host', async () => {
  const workspace = { id: 'repo::topic', executionHost: 'runtime:example' }
  const files = [{ relativePath: 'docs/Guide.md' }, { relativePath: 'packages/docs/Setup.md' }]
  const { desktop, calls, reconnect } = desktopStub({ 'files.searchPaths': () => ({ files }) })
  assert.deepEqual(await desktop.searchFiles(workspace, ' '), [])
  assert.equal(calls.length, 0)
  const rows = await desktop.searchFiles(workspace, ' Docs ')
  assert(rows.some((row) => row.path === 'docs' && row.isDirectory))
  assert(rows.some((row) => row.path === 'packages/docs/Setup.md' && row.folder === 'packages/docs' && !row.isDirectory))
  assert.deepEqual(calls[0].params, { worktree: 'id:repo::topic', query: 'docs', limit: 16 })
  assert.equal(calls[0].envelope.executionHost, workspace.executionHost)
  const pending = desktop.searchFiles(workspace, 'guide')
  reconnect()
  await assert.rejects(pending, /连接已变化/)

  const legacy = desktopStub({ 'files.list': { files } })
  const [guide] = await legacy.desktop.searchFiles(workspace, 'guide')
  assert.deepEqual(guide, { name: 'Guide.md', path: 'docs/Guide.md', isDirectory: false, folder: 'docs',
    previewable: true, icon: 'markdown' })
  assert.equal(legacy.calls[1].method, 'files.list')
  assert.deepEqual(legacy.calls[1].params, { worktree: 'id:repo::topic' })
  assert.equal(legacy.calls[1].envelope.executionHost, workspace.executionHost)
})

test('file explorer expands only opened folders and keeps independent directory cursors', async () => {
  const { fileTreeRows, fileSearchRows } = bundle.exports
  const row = (name, isDirectory = false) => ({ name, isDirectory })
  const workspace = { id: 'repo::topic', executionHost: 'runtime:example' }
  const { desktop, calls } = desktopStub({
    'files.readDir': ({ relativePath, after }) => relativePath === ''
      ? { entries: [row('docs', true), row('README.md')], total: 2, hasMore: false }
      : { entries: [row(after ? 'Setup.md' : 'Guide.md')], total: 2, hasMore: !after }
  })
  const root = await desktop.directory(workspace, '')
  const page = await desktop.directory(workspace, 'docs')
  const folders = new Map([['', root], ['docs', page]])
  const [cached] = fileSearchRows(folders, 'guide', [])
  assert.deepEqual(cached, { name: 'Guide.md', path: 'docs/Guide.md', isDirectory: false, folder: 'docs',
    previewable: true, icon: 'markdown' })
  assert.deepEqual(fileSearchRows(folders, 'guide', [cached]), [cached])
  assert.deepEqual(fileTreeRows(folders, []).map(({ path }) => path), ['docs', 'README.md'])
  assert.deepEqual(fileTreeRows(folders, ['docs']).map(({ id, depth }) => [id, depth]),
    [['dir:docs', 0], ['file:docs/Guide.md', 1], ['more:docs', 1], ['file:README.md', 0]])
  const chain = new Map([['', root], ['docs', { entries: [row('ref', true)] }]])
  assert.deepEqual(fileTreeRows(chain, ['docs'], true).map(({ path, name }) => [path, name]),
    [['docs/ref', 'docs/ref'], ['docs/ref', ''], ['README.md', 'README.md']])
  chain.get('docs').hasMore = true
  assert.equal(fileTreeRows(chain, [], true)[0].path, 'docs')
  const next = await desktop.directory(workspace, 'docs', page.entries[0])
  assert.equal(next.entries[0].path, 'docs/Setup.md')
  assert.deepEqual(calls.at(-1).params, { worktree: 'id:repo::topic', relativePath: 'docs',
    after: { name: 'Guide.md', isDirectory: false }, limit: 500 })
  assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
  const mixed = new Map([['', { entries: [row('image.png'), row('archive.zip'), { ...row('alias.txt'), isSymlink: true }] }]])
  assert.deepEqual(fileTreeRows(mixed, []).map(({ path, icon, previewable }) => [path, icon, previewable]),
    [['alias.txt', 'link', true], ['archive.zip', 'file', false], ['image.png', 'image', true]])
})

test('file explorer can build its tree and search its loaded paths when the desktop lacks readDir', async () => {
  const { fileTreeRows, fileSearchRows } = bundle.exports
  const workspace = { id: 'repo::topic', executionHost: 'runtime:example' }
  const { desktop, calls } = desktopStub({
    'files.list': { files: [{ relativePath: 'docs/Guide.md' }, { relativePath: 'README.md' }], truncated: true }
  })
  const page = await desktop.directory(workspace, '')
  assert.equal(page.truncated, true)
  const folders = new Map(page.legacyFolders.map((folder) => [folder.path, folder]))
  assert.deepEqual(fileTreeRows(folders, ['docs']).map(({ path }) => path), ['docs', 'docs/Guide.md', 'README.md'])
  assert.deepEqual(fileSearchRows(folders, 'guide', []).map(({ path }) => path), ['docs/Guide.md'])
  assert.deepEqual(calls.map(({ method }) => method), ['files.readDir', 'files.list'])
  assert(calls.every(({ envelope }) => envelope.executionHost === workspace.executionHost))
})

test('SVG previews preserve Unicode source and skip image decoding for truncated replies', async () => {
  const content = '<svg xmlns="http://www.w3.org/2000/svg"><text>图</text></svg>'
  const { desktop, calls } = desktopStub({ 'files.read': ({ relativePath }) => ({ content, truncated: relativePath === 'partial.svg' }) })
  const workspace = { id: 'repo::topic', executionHost: 'runtime:example' }
  const svg = await desktop.file(workspace, 'drawing.svg')
  assert.equal(svg.uri, `data:image/svg+xml;base64,${Buffer.from(content).toString('base64')}`)
  assert.equal(svg.content, content)
  assert.equal(svg.vector, true)
  const partial = await desktop.file(workspace, 'partial.svg')
  assert.equal(partial.uri, '')
  assert.equal(partial.truncated, true)
  assert(calls.every(({ envelope }) => envelope.executionHost === workspace.executionHost))
})

test('image preview fits the viewport, zooms around the touch point and bounds panning', () => {
  const { getFittedPanZoomView, getPanZoomFitScale, getPanZoomViewOffset, panView, zoomViewAt } = bundle.exports
  const content = { width: 800, height: 400 }
  const viewport = { width: 432, height: 332 }
  const fitScale = getPanZoomFitScale(content, viewport, 16, false)
  const fitted = getFittedPanZoomView(content)
  assert.equal(fitScale, 0.5)
  const anchor = { x: 250, y: 166 }
  const zoomed = zoomViewAt({ view: fitted, nextZoom: 2, anchor, viewport, fitScale, content, contain: true })
  const offset = getPanZoomViewOffset(zoomed, viewport, fitScale * zoomed.zoom)
  assert.equal((anchor.x - offset.x) / (fitScale * zoomed.zoom), (anchor.x - 16) / fitScale)
  const panned = panView(zoomed, { x: 2000, y: 2000 }, 1, content, viewport)
  assert.deepEqual(getPanZoomViewOffset(panned, viewport, 1), { x: 0, y: 0 })
})

test('file explorer rolls up Git changes, dims ignored rows and revalidates only on matching desktop events', async () => {
  const workspace = { id: 'repo::topic' }
  const remote = { ...workspace, executionHost: 'runtime:example' }
  const rows = [{ path: 'docs', isDirectory: true }, { path: 'docs/Guide.md' }, { path: 'cache', isDirectory: true }, { path: 'cache/notes' }]
  const stream = 'runtime.clientEvents.subscribe'
  const { desktop, calls, publish, reconnect } = desktopStub({
    'git.status': { entries: [{ path: 'docs/Guide.md', status: 'modified', area: 'unstaged' },
      { path: 'docs/deleted', status: 'deleted', area: 'staged' }] },
    'git.checkIgnored': ['cache', 'docs/Guide.md', 'not-requested']
  })
  const result = await desktop.fileDecorations(remote, rows)
  assert.deepEqual(result.map(({ path, letter, ignored }) => [path, letter, ignored]), [
    ['docs', 'M', false], ['docs/Guide.md', 'M', false], ['cache', '', true], ['cache/notes', '', true]
  ])
  assert.deepEqual(calls[0].params, { worktree: 'id:repo::topic', includeLineStats: false })
  assert(calls.every((call) => call.envelope.executionHost === remote.executionHost))
  assert.deepEqual(await desktop.fileDecorations({ id: 'folder:/example' }, rows), [])
  assert.equal(calls.length, 2)
  const stale = desktop.fileDecorations(remote, rows)
  reconnect()
  await assert.rejects(stale)
  let updates = 0
  const stop = desktop.watchFileStatus(workspace, () => updates++)
  const stopRemote = desktop.watchFileStatus(remote, () => assert.fail('remote must not use the desktop Git stream'))
  publish(stream, { type: 'gitStatusChanged', repoId: 'other' })
  publish(stream, { type: 'gitStatusChanged', repoId: 'repo', worktreeIds: ['repo::other'] })
  assert.equal(updates, 0)
  publish(stream, { type: 'gitStatusChanged', repoId: 'repo', worktreeIds: ['repo::topic'] })
  stopRemote()
  stop()
  publish(stream, { type: 'gitStatusChanged', repoId: 'repo' })
  assert.equal(updates, 1)
})

test('queued messages use the subscribed IDs, order, and session fence', async () => {
  const sessionId = 'session-queue'
  const workspace = { id: 'repo::topic', executionHost: 'runtime:example' }
  const { desktop, calls, publish, reconnect } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {}, 'agentSession.options': {},
    'status.get': { capabilities: ['agent-session.queued-message-reorder.v1', 'agent-session.queued-message-edit.v1', 'agent-session.queue-batch.v1'] },
    'agentSession.queuedMessageMove': ({ messageId }) => ({ ok: true, value: { messageId, status: 'moved' } }),
    'agentSession.queuedMessageDelete': ({ messageId }) => ({ ok: true, value: { messageId, deleted: true } }),
    'agentSession.queuedMessagesResume': { ok: true, value: { resumed: true } },
    'agentSession.queuedMessagesSendAll': ({ batch }) => ({ ok: true, value: { accepted: true, messageIds: batch.messageIds } }),
    'agentSession.queuedMessageEditHold': ({ action, expectedBodyFingerprint }) => action === 'acquire'
      ? { status: 'held', fingerprint: expectedBodyFingerprint, leaseDurationMs: 120000, remainingMs: 120000 } : { status: 'released' },
    'agentSession.queuedMessageUpdate': ({ messageId }) => ({ ok: true, value: { messageId, status: 'updated' } })
  })
  const views = []
  const chat = desktop.chat(workspace, { sessionId, agent: 'codex' }, (view) => views.push(view), () => {})
  try {
    await new Promise(setImmediate)
    const queued = (messageId, position, extra = {}) => ({ messageId, position, state: 'waiting',
      body: { kind: 'message', role: 'user', blocks: [{ type: 'text', text: `Text for ${messageId}` }] }, ...extra })
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      queuedMessages: [queued('second', 2), queued('first', 1)], queuePause: { reason: 'stopped' },
      page: { sessionId, epoch: 'epoch-1', direction: 'before', items: [], submissions: [], removedItemIds: [],
        window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false, hasNewer: false } })
    await new Promise((resolve) => setTimeout(resolve, 35))
    assert.deepEqual(views.at(-1).queue.map(({ id }) => id), ['first', 'second'])
    assert.equal(views.at(-1).queuePaused, true)
    assert.equal(views.at(-1).canMoveQueue, true)
    assert.equal(views.at(-1).canSendAllQueue, false)
    assert.equal(views.at(-1).queue[0].canEdit, true)
    await assert.rejects(chat.queueAction('delete', 'other', ''), /已变更/)
    const edit = await chat.beginQueueEdit('first')
    assert.equal(edit.text, 'Text for first')
    assert.equal(edit.canEditImages, false)
    const hold = calls.at(-1).params
    await assert.rejects(chat.queueAction('delete', 'first', ''), /正在处理/)
    await chat.saveQueueEdit('first', 'Edited')
    const update = calls.find(({ method }) => method === 'agentSession.queuedMessageUpdate').params
    assert.equal(update.expectedBodyFingerprint, hold.expectedBodyFingerprint)
    assert.equal(update.text, 'Edited')
    assert.equal(Object.hasOwn(update, 'images'), false)
    await new Promise(setImmediate)
    assert(calls.some(({ method, params }) => method === 'agentSession.queuedMessageEditHold' && params.action === 'release' && params.editId === hold.editId))
    await chat.queueAction('up', 'second', 'first')
    assert.equal(calls.at(-1).params.beforeMessageId, 'first')
    await chat.queueAction('delete', 'second', '')
    assert.equal(calls.at(-1).params.messageId, 'second')
    await chat.queueAction('resume', '', '')
    assert.equal(calls.at(-1).params.envelope.expectedRuntimeFence, 7)
    assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      queuedMessages: [queued('first', 1, { batchRevision: 'rev-1' }), queued('second', 2)], queuePause: null,
      page: { sessionId, epoch: 'epoch-1', direction: 'before', items: [], submissions: [], removedItemIds: [],
        window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false, hasNewer: false } })
    await new Promise((resolve) => setTimeout(resolve, 35))
    assert.equal(views.at(-1).canSendAllQueue, true)
    await chat.queueAction('sendAll', '', '')
    const sendAllCall = calls.find(({ method }) => method === 'agentSession.queuedMessagesSendAll')
    assert.deepEqual(sendAllCall.params.batch, { revision: 'rev-1', messageIds: ['first', 'second'] })
    assert.equal(typeof sendAllCall.params.envelope.clientOperationId, 'string')
    reconnect()
    await assert.rejects(chat.queueAction('delete', 'second', ''), /正在同步/)
  } finally { chat.dispose() }
})

test('agent mail uses attributed rows and waiting mail is not duplicated in the composer queue', async () => {
  const sessionId = 'mail-chat'
  const from = { kind: 'agent', senders: [{ name: 'Review Bot', party: { address: 'dispatch:review', terminalHandle: null, orcaSessionId: null } }] }
  const message = (text) => ({ kind: 'message', role: 'user', from, blocks: [{ type: 'text', text }] })
  const { desktop, publish, calls } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {},
    'agentSession.queuedMessageDelete': ({ messageId }) => ({ ok: true, value: { messageId, deleted: true } }) })
  let view
  const chat = desktop.chat({ id: 'workspace' }, { sessionId }, (value) => { view = value }, assert.fail)
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      queuedMessages: [{ messageId: 'waiting-mail', position: 1, state: 'waiting', body: message('**Pending update**\nFull details') }],
      page: { sessionId, epoch: 'mail-epoch', items: [{ itemId: 'delivered', revision: 1, sequence: 1, observedAt: 1,
        body: message('Delivered update') }], submissions: [], removedItemIds: [], hasOlder: false,
        window: { oldest: 1, newest: 1, nextCursor: null } } })
    await new Promise((resolve) => setTimeout(resolve, 40))
    assert.deepEqual(view.queue, [])
    assert.deepEqual(view.items.map(({ kind }) => kind), ['agent-mail', 'agent-mail'])
    assert.equal(view.items[0].title, '消息 · Review Bot')
    assert.equal(view.items[1].mail.preview, 'Pending update')
    assert.equal(view.items[1].mail.queueId, 'waiting-mail')
    await assert.rejects(chat.openMailSender('delivered', 0, () => true), /找不到/)
    await chat.queueAction('delete', 'waiting-mail', '')
    assert.equal(calls.at(-1).params.messageId, 'waiting-mail')
  } finally { chat.dispose() }
})

test('agent mail keeps merged history and hides only successful unattended quiet turns', async () => {
  const sessionId = 'quiet-mail'
  const sender = { name: 'Review Bot', party: { address: 'dispatch:review', terminalHandle: null, orcaSessionId: null } }
  const message = (role, text, extra = {}) => ({ kind: 'message', role, blocks: [{ type: 'text', text }], ...extra })
  const from = { kind: 'agent', senders: [sender] }
  const { desktop, publish } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {} })
  let view
  const chat = desktop.chat({ id: 'workspace' }, { sessionId }, (value) => { view = value }, assert.fail)
  const turn = (id, userItemId, outcome) => ({ kind: 'turn', turnId: id, state: 'completed', outcome,
    userItemId, startedAt: 1000, completedAt: 3000 })
  const render = async (entries) => {
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7, page: { sessionId, epoch: 'mail',
      items: entries.map(([itemId, body, turnItemId], index) => ({ itemId, body, sequence: index + 1, revision: 1,
        observedAt: 1000, turnScope: turnItemId ? { kind: 'turn', turnItemId } : { kind: 'thread' } })),
      submissions: [], removedItemIds: [], hasOlder: false, window: { oldest: null, newest: null, nextCursor: null } } })
    await new Promise((resolve) => setTimeout(resolve, 40))
    return view.items
  }
  try {
    await new Promise(setImmediate)
    const start = ['started', { kind: 'agent-start', dispatchId: 'review', worker: sender, task: 'Review' }]
    const mail = ['mail', message('user', 'Review done', { from })]
    const marker = ['marker', message('assistant', 'NO_REPLY'), 'run']
    const rows = await render([start, mail, ['run', turn('run', 'mail', 'success')], marker])
    assert.deepEqual(rows.map(({ id }) => id), ['mail'])
    assert.deepEqual(rows[0].mergedEvents.map(({ id, text }) => [id, text]), [['started', 'Review']])
    const failed = await render([mail, ['run', turn('run', 'mail', 'failure')], marker])
    assert.ok(failed.some(({ title }) => title === '工作后失败 2s'))
    assert.ok(failed.some(({ id }) => id === 'marker'))
    const asked = await render([['user', message('user', 'Reply please')], ['run', turn('run', 'user', 'success')], marker])
    assert.ok(asked.some(({ id }) => id === 'marker'))
    const edited = await render([mail, ['run', turn('run', 'mail', 'success')],
      ['diff', { kind: 'diff', path: 'notes.md', patch: { head: '@@ -1 +1 @@\n-old\n+new', byteLength: 20 } }, 'run'], marker])
    assert.ok(edited.some(({ tools }) => tools?.some(({ path }) => path === 'notes.md')))
  } finally { chat.dispose() }
})

test('chat skills use the current catalog and distinguish a picked skill from a same-name command', async () => {
  const sessionId = 'slash-skill'
  const { desktop, publish, reconnect, calls } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {},
    'agentSession.options': { current: { interactionMode: 'default' }, compactInstructions: true, conversationCommands: ['compact'] },
    'agentSession.commands': { commands: [{ kind: 'skill', name: 'plan', description: 'Custom plan' },
      { kind: 'skill', name: 'review', path: '/repo/review/SKILL.md' }] },
    'agentSession.send': ({ envelope }) => ({ ok: true, value: { clientMessageId: envelope.clientOperationId,
      submission: { dispatchState: 'dispatched' } } })
  })
  const workspace = { id: 'repo::topic', executionHost: 'runtime:abc' }
  const chat = desktop.chat(workspace, { sessionId, agent: 'claude' }, () => {}, assert.fail)
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 12,
      page: { sessionId, epoch: 'skills', items: [], submissions: [], removedItemIds: [], hasOlder: false,
        window: { oldest: null, newest: null, nextCursor: null } } })
    const commands = await chat.commands()
    assert(commands.some((row) => row.id === 'plan'))
    assert.match(commands.find((row) => row.id === 'compact').detail, /instructions/)
    assert.equal(chat.skillQuery('请检查 /pl', 7), '/pl')
    assert.equal(chat.skillQuery('$plan', 5), null)
    const [plan] = await chat.skills('/pl', 3)
    assert.equal(plan.title, '/plan')
    assert.throws(() => chat.pickSkill('/rev', 4, plan.id), /已变更/)
    const picked = chat.pickSkill('/pl', 3, plan.id)
    assert.equal(picked.draft, '/plan ')
    await chat.saveDraft(picked.draft)
    assert.equal((await chat.command(picked.draft, false)).handled, false)
    await chat.send(picked.draft)
    const sent = calls.find(({ method }) => method === 'agentSession.send')
    assert.equal(sent.envelope.executionHost, workspace.executionHost)
    assert.equal(sent.params.body.blocks[0].text, '/plan')
    assert.equal(sent.params.body.skills, undefined)
    chat.pickCommand()
    await chat.saveDraft('/plan ')
    assert.equal(chat.isSkillMessage('/plan '), false)
    const [review] = await chat.skills('/rev', 4)
    reconnect()
    assert.throws(() => chat.pickSkill('/rev', 4, review.id), /同步|变更/)
    assert.equal(calls.filter(({ method }) => method === 'agentSession.commands').length, 1)
    assert.equal(calls.some(({ method }) => method === 'skills.discover'), false)
  } finally { chat.dispose() }
})

test('queued edits preserve image order and send only skills selected in the current session', async () => {
  const sessionId = 'queue-images'
  const image = (path) => ({ type: 'image-ref', path })
  const bytes = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lF8AAAAASUVORK5CYII=', 'base64')
  const options = { id: 'repo::topic', executionHost: 'runtime:example' }
  const rootPath = '/repo/.agents/skills'
  const skill = { id: 'review', name: 'review', description: 'Review the changes', providers: ['agent-skills'],
    sourceKind: 'repo', sourceLabel: 'Workspace', rootPath, directoryPath: `${rootPath}/review`,
    skillFilePath: `${rootPath}/review/SKILL.md`, installed: true, updatedAt: null }
  const { desktop, calls, publish, reconnect } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {}, 'agentSession.options': {},
    'status.get': { capabilities: ['agent-session.queued-message-edit.v1', 'agent-session.queued-message-image-edit.v1',
      'agent-session.queued-message-skills-edit.v1', 'skills.discover-workspace.v1'] },
    'skills.discover': { skills: [skill], sources: [{ id: 'source', label: 'Workspace', path: rootPath, sourceKind: 'repo',
      providers: ['agent-skills'], owner: null, exists: true }] },
    'agentSession.queuedMessageEditHold': ({ action, expectedBodyFingerprint }) => action === 'acquire'
      ? { status: 'held', fingerprint: expectedBodyFingerprint, leaseDurationMs: 120000, remainingMs: 120000 } : { status: 'released' },
    'agentSessionAttachment.uploadStart': { uploadId: 'test-under-edit' },
    'agentSessionAttachment.uploadAppend': {},
    'agentSessionAttachment.uploadCommit': { path: '/attachments/new.png', name: 'new.png', byteLength: bytes.length },
    'agentSession.queuedMessageUpdate': ({ messageId }) => ({ ok: true, value: { messageId, status: 'updated' } })
  }, { async serve(method) {
    switch (method) {
      case 'native.media.pick': return { items: [{ handle: 'image', byteLength: bytes.length }] }
      case 'native.media.name': return { name: 'new.png' }
      case 'native.media.read': return { base64: bytes.toString('base64'), eof: true }
      case 'native.media.release': return {}
      default: assert.fail(`unexpected device operation ${method}`)
    }
  } })
  const chat = desktop.chat(options, { sessionId, agent: 'codex' }, () => {}, () => {})
  try {
    await new Promise(setImmediate)
    const text = 'Compare [Image #1] and [Image #2]'
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      queuedMessages: [{ messageId: 'queued', position: 1, state: 'waiting', body: { kind: 'message', role: 'user',
        blocks: [{ type: 'text', text }, image('/attachments/a.png'), image('/attachments/b.png')] } }],
      page: { sessionId, epoch: 'epoch-1', direction: 'before', items: [], submissions: [], removedItemIds: [],
        window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false, hasNewer: false } })
    await new Promise(setImmediate)
    assert.equal(chat.skillQuery('看 $HOME', 7), null)
    const prompt = '请检查 $rev 然后继续'
    const caret = prompt.indexOf(' 然后')
    const [choice] = await chat.skills(prompt, caret)
    assert.equal(choice.title, '$review')
    assert.equal(chat.pickSkill(prompt, caret, choice.id).draft, '请检查 $review 然后继续')
    const edit = await chat.beginQueueEdit('queued')
    assert.equal(edit.canEditImages, true)
    assert.equal(edit.images.length, 2)
    const removed = chat.removeQueueImage('queued', edit.images[0].id, edit.text)
    assert.deepEqual(removed.text.match(/\[Image #\d+\]/g), ['[Image #1]'])
    const added = await chat.addQueueImage('queued', 'library', removed.text)
    assert.deepEqual(added.images.map(({ path }) => path), ['/attachments/b.png', '/attachments/new.png'])
    const draft = `${added.text} $rev`
    const matches = await chat.queueSkills('queued', draft, draft.length)
    assert.equal(matches[0].title, '$review')
    const picked = chat.pickQueueSkill('queued', draft, draft.length, matches[0].id)
    assert.match(picked.draft, /\$review $/)
    await chat.saveQueueEdit('queued', picked.draft)
    const update = calls.find(({ method }) => method === 'agentSession.queuedMessageUpdate')
    assert.deepEqual(update.params.images, [image('/attachments/b.png'), image('/attachments/new.png')])
    assert.deepEqual(update.params.skills, [{ name: 'review', path: skill.skillFilePath }])
    assert.equal(calls.find(({ method }) => method === 'skills.discover').params.worktreeId, options.id)
    assert.equal(calls.filter(({ method }) => method === 'skills.discover').length, 1)
    assert.deepEqual(update.params.text.match(/\[Image #\d+\]/g), ['[Image #1]', '[Image #2]'])
    assert.equal(update.params.envelope.expectedRuntimeFence, 7)
    assert.equal(update.envelope.executionHost, options.executionHost)
    await chat.beginQueueEdit('queued')
    reconnect()
    await assert.rejects(chat.addQueueImage('queued', 'library', 'new'), /正在同步|已失效/)
    assert.equal(calls.filter(({ method }) => method === 'agentSessionAttachment.uploadStart').length, 1)
  } finally { chat.dispose() }
})

test('chat goals use the desktop capability and the subscribed session fence', async () => {
  const sessionId = 'session-goal'
  const worktree = { id: 'repo::topic', executionHost: 'runtime:example' }
  const { desktop, calls, publish, reconnect } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {},
    'status.get': { capabilities: ['agent-session.thread-goal.phone.v1'] }, 'agentSession.options': { threadGoal: { current: null } },
    'agentSession.threadGoal': ({ change }) => ({ ok: true, value: { change: change.kind } }) })
  const chat = desktop.chat(worktree, { sessionId, agent: 'codex' }, () => {}, () => {})
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      page: { sessionId, epoch: 'epoch-1', direction: 'before', items: [], submissions: [], removedItemIds: [],
        window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false, hasNewer: false } })
    await assert.rejects(chat.goal('set', '   '), /请输入/)
    assert.equal((await chat.command('/goal review changes', false)).handled, true)
    await chat.goal('pause', '')
    const writes = calls.filter(({ method }) => method === 'agentSession.threadGoal')
    assert.deepEqual(writes.map(({ params }) => params.change), [{ kind: 'set', objective: 'review changes' }, { kind: 'status', status: 'paused' }])
    assert(writes.every(({ params, envelope }) => params.envelope.expectedRuntimeFence === 7 && envelope.executionHost === worktree.executionHost))
    reconnect()
    await assert.rejects(chat.goal('clear', ''), /正在同步/)
  } finally { chat.dispose() }
})

test('session MCP only changes servers listed by the selected chat', async () => {
  const sessionId = 'session-mcp'
  const worktree = { id: 'repo::topic', executionHost: 'runtime:example' }
  const server = { name: 'docs', status: 'connected', source: 'project', toolCount: 2, canToggle: true }
  const { desktop, calls, publish, reconnect } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {},
    'status.get': { capabilities: ['agent-session.mcp.v1'] }, 'agentSession.options': {},
    'agentSession.agents': { agents: [{ agent: 'codex', capabilities: { mcpServers: true } }] },
    'agentSession.mcp': ({ operation }) => ({ status: 'ok', servers: [operation.action === 'toggle' ? { ...server, status: 'disabled' } : server] }) })
  const chat = desktop.chat(worktree, { sessionId, agent: 'codex' }, () => {}, () => {})
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7,
      page: { sessionId, epoch: 'epoch-1', direction: 'before', items: [], submissions: [], removedItemIds: [],
        window: { oldest: null, newest: null, nextCursor: null }, hasOlder: false, hasNewer: false } })
    await assert.rejects(chat.mcp('toggle', 'docs', 'false'), /请刷新/)
    assert.equal((await chat.mcp('status', '', '')).rows[0].status, 'connected')
    await assert.rejects(chat.mcp('toggle', 'other', 'false'), /请刷新/)
    assert.equal((await chat.mcp('toggle', 'docs', 'false')).rows[0].status, 'disabled')
    assert.deepEqual(calls.at(-1).params, { sessionId, operation: { action: 'toggle', server: 'docs', enabled: false } })
    assert.equal(calls.at(-1).envelope.executionHost, worktree.executionHost)
    reconnect()
    await assert.rejects(chat.mcp('toggle', 'docs', 'true'), /正在同步/)
  } finally { chat.dispose() }
})

test('workspace actions target the owning server and reject folder workspaces', async () => {
  const { calls, desktop } = desktopStub({ 'worktree.set': {} })
  const row = { id: 'project::topic', executionHost: 'runtime:example' }
  await desktop.renameWorkspace(row, '  New name  ')
  await desktop.renameWorkspace(row, '')
  await desktop.setWorkspacePinned(row, true)
  await desktop.setWorkspaceUnread(row, false)
  await desktop.setWorkspaceUnread(row, true)
  assert.deepEqual(calls.map(({ params }) => params), [
    { worktree: 'id:project::topic', displayName: 'New name' },
    { worktree: 'id:project::topic', displayName: '' },
    { worktree: 'id:project::topic', isPinned: true },
    { worktree: 'id:project::topic', isUnread: false, acknowledgeAttention: true },
    { worktree: 'id:project::topic', isUnread: true }
  ])
  assert(calls.every(({ envelope }) => envelope.executionHost === row.executionHost))
  await assert.rejects(desktop.renameWorkspace({ id: 'folder:bot-home' }, 'Other'), /不支持重命名/)
  assert.equal(calls.length, 5)
})

test('workspace removal warns about local changes, fences confirmation, and routes by workspace owner', async () => {
  const { desktop, calls, reconnect } = desktopStub({
    'ui.get': { ui: { trustedOrcaHooks: {} } },
    'worktree.ps': { worktrees: [
      { worktreeId: 'repo::topic', repoId: 'repo', displayName: 'Local', hostId: 'local' },
      { worktreeId: 'repo::topic', repoId: 'repo', displayName: 'Remote', hostId: 'runtime:server', worktreeInstanceId: 'instance' },
      { worktreeId: 'repo::main', isMainWorktree: true, repoId: 'repo', displayName: 'Main' },
      { worktreeId: 'folder:notes', workspaceKind: 'folder-workspace', displayName: 'Notes' }
    ] },
    'git.status': { entries: [{ path: 'draft.txt', status: 'modified', area: 'unstaged' }] },
    'git.atRiskLocalFiles': { count: 2, complete: true },
    'repo.hooks': ({ repo }) => repo === 'id:repo' ? { archiveTrust: { contentHash: 'archive-hash', scriptContent: 'echo archive' } } : {},
    'worktree.rm': { removed: true },
    'folderWorkspace.delete': { removed: true }
  })
  const { rows } = await desktop.workspaces()
  assert.throws(() => desktop.workspaceRemoval(rows.find((row) => row.name === 'Main')), /无法移除/)
  const remote = rows.find((row) => row.executionHost === 'runtime:server')
  const removal = await desktop.workspaceRemoval(remote)
  assert.equal(removal.changes, 1)
  assert.equal(removal.ignored, 2)
  const cancelled = await removal.remove(async (script) => { assert.equal(script, 'echo archive'); return 'cancel' }, false, () => true)
  assert.equal(cancelled.state, 'cancelled')
  assert.equal(calls.filter(({ method }) => method === 'worktree.rm').length, 0)
  assert.equal((await removal.remove(async () => 'skip', false, () => true)).state, 'accepted')
  assert.deepEqual(calls.at(-1), { method: 'worktree.rm', params: { worktree: 'id:repo::topic', force: true,
    runHooks: false, waitForBackgroundRemoval: true }, envelope: { executionHost: 'runtime:server' } })
  const folder = await desktop.workspaceRemoval(rows.find((row) => row.name === 'Notes'))
  await folder.remove(() => assert.fail('unexpected script'), false, () => true)
  assert.deepEqual(calls.at(-1).params, { folderWorkspaceId: 'notes', requireUniqueId: true, runHooks: false })
  const fresh = await desktop.workspaceRemoval(remote)
  reconnect()
  await assert.rejects(fresh.remove(() => assert.fail('unexpected script'), false, () => true), /连接已变更/)
})

test('a workspace sleep updates only the selected host’s card after the host accepts it', async () => {
  const { desktop, calls } = desktopStub({
    'ui.get': { ui: { groupBy: 'none' } },
    'worktree.ps': { worktrees: [
      { worktreeId: 'topic', displayName: 'Local', hostId: 'local', status: 'active', hasHostSidebarActivity: true, liveTerminalCount: 1 },
      { worktreeId: 'topic', displayName: 'Relay', hostId: 'runtime:server', status: 'active', hasHostSidebarActivity: true, liveTerminalCount: 2 }
    ] },
    'worktree.sleep': { worktreeId: 'topic' }
  })
  const { rows } = await desktop.workspaces()
  await desktop.sleepWorkspace(rows.find((row) => row.executionHost === 'runtime:server'))
  assert.deepEqual(calls.at(-1), { method: 'worktree.sleep', params: { worktree: 'id:topic' }, envelope: { executionHost: 'runtime:server' } })
  const cards = desktop.workspaceSections('', [], []).flatMap((section) => section.rows)
  assert.deepEqual(cards.map((card) => [card.name, card.canSleep, card.card.terminals]), [['Local', true, 1], ['Relay', false, 0]])
})

function agentHistoryFixture(overrides = {}) {
  return { id: 'claude:one', executionHostId: 'local', agent: 'claude', sessionId: 'session-one',
    title: 'Fix search', cwd: '/repo/topic', branch: '', model: null, filePath: '/history/one.jsonl', codexHome: null,
    modifiedAt: '2026-06-29T00:00:00.000Z', messageCount: 2, totalTokens: 10,
    previewMessages: [{ role: 'assistant', text: 'Search fixed', timestamp: null }],
    queuedMessageCount: 0, subagentTranscriptCount: 0, resumeCommand: '', subagent: null, ...overrides }
}

test('Agent history gates unsupported hosts and scopes search to the selected server workspace', async () => {
  const legacy = desktopStub({ 'status.get': { capabilities: [] } })
  assert.equal((await legacy.desktop.agentHistory({ id: 'topic', executionHost: '' }).load('all', false)).supported, false)
  assert(!legacy.calls.some(({ method }) => method === 'aiVault.listSessions'))

  const { desktop, calls } = desktopStub({ 'status.get': { capabilities: ['aiVault.v1'] },
    'worktree.ps': { worktrees: [{ worktreeId: 'topic', repoId: 'repo', hostId: 'local', path: '/repo/topic' }] },
    'projectHostSetup.list': { setups: [] },
    'aiVault.listSessions': { sessions: [agentHistoryFixture(), agentHistoryFixture({ id: 'claude:two', cwd: '/different', title: 'Review' })], issues: [] } })
  const history = desktop.agentHistory({ id: 'topic', executionHost: 'runtime:server' })
  await history.load('workspace', false)
  assert.deepEqual(history.sections('', [], 'updated').flatMap((section) => section.rows.map(({ id }) => id)), ['claude:one'])
  assert.equal(history.sections('absent', [], 'updated').length, 0)
  assert.equal(history.sections('', ['claude'], 'updated').length, 0)
  await history.load('all', true)
  const scans = calls.filter(({ method }) => method === 'aiVault.listSessions')
  assert.deepEqual(scans[0].params.scopePaths, ['/repo/topic'])
  assert.equal(scans[0].params.scopeOnly, true)
  assert.equal(scans[1].params.force, true)
  assert.equal(scans[1].params.scopeOnly, undefined)
  assert(calls.every(({ envelope }) => envelope?.executionHost === 'runtime:server'))
})

test('resuming history prepares on the owning host and fences stale session owners', async () => {
  const { desktop, calls } = desktopStub({
    'status.get': { capabilities: ['aiVault.v1'], hostPlatform: 'darwin' },
    'worktree.ps': { worktrees: [{ worktreeId: 'topic', repoId: 'repo', hostId: 'local', path: '/repo/topic' }] },
    'repo.list': { repos: [{ id: 'repo', path: '/repo', displayName: 'Repo' }] },
    'aiVault.listSessions': { sessions: [agentHistoryFixture()], issues: [] },
    'aiVault.prepareSessionResume': {},
    'session.tabs.createTerminal': { tab: { type: 'terminal', id: 'resumed-tab', terminal: 'terminal-handle' } },
    'terminal.send': { send: { accepted: true } }
  })
  const row = { id: 'topic', name: 'Topic', executionHost: 'runtime:server' }
  const history = desktop.agentHistory(row)
  await history.load('workspace', false)
  await assert.rejects(history.resume('claude:one', () => false), /连接已变化/)
  assert(!calls.some(({ method }) => method === 'session.tabs.createTerminal'))
  const result = await history.resume('claude:one', () => true)
  assert.equal(result.workspace.id, row.id)
  assert.equal(result.workspace.executionHost, row.executionHost)
  assert.equal(result.paneKey, 'resumed-tab')
  const mutations = calls.filter(({ method }) => ['aiVault.prepareSessionResume', 'session.tabs.createTerminal', 'terminal.send'].includes(method))
  assert.deepEqual(mutations.map(({ method }) => method), ['aiVault.prepareSessionResume', 'session.tabs.createTerminal', 'terminal.send'])
  assert(mutations.every(({ envelope }) => envelope?.executionHost === row.executionHost))
  assert.equal(mutations[2].params.terminal, 'terminal-handle')
  assert.match(mutations[2].params.text, /--resume.*session-one/)
})

test('Agent history handoff launches only after an Agent is selected and retains undelivered context', async () => {
  const { desktop, calls, reconnect } = desktopStub({
    'status.get': { hostPlatform: 'darwin', capabilities: ['aiVault.v1', 'aiVault.session-handoff.v1',
      'agent.launch.v2', 'agent.launch.replay-required.v1'] },
    'worktree.ps': { worktrees: [{ worktreeId: 'topic', repoId: 'repo', hostId: 'local', path: '/repo/topic' }] },
    'repo.list': { repos: [{ id: 'repo', path: '/repo', displayName: 'Repo' }] },
    'aiVault.listSessions': { sessions: [agentHistoryFixture()], issues: [] },
    'aiVault.prepareSessionHandoffPrompt': { focused: 'Latest status', full: 'Full transcript' },
    'preflight.detectAgents': ['codex'],
    'agent.launchReplay': { worktreeId: 'topic', outcome: { kind: 'terminal', handle: 'terminal-handle', paneKey: 'launched-pane' },
      receipt: { mode: 'terminal', preferred: 'terminal', reason: 'user_default', detail: '' },
      prompt: { delivery: 'submit', outcome: 'not-delivered' } }
  })
  const row = { id: 'topic', name: 'Topic', executionHost: 'runtime:server' }
  assert.equal(await desktop.supportsHistoryHandoff(row), true)
  const history = desktop.agentHistory(row)
  await history.load('workspace', false)
  const draft = await history.prepareHandoff('claude:one', () => true)
  assert.equal(draft.full, true)
  assert.deepEqual(draft.agents.map(({ id }) => id), ['codex'])
  assert(!calls.some(({ method }) => method === 'agent.launchReplay'))
  reconnect()
  await assert.rejects(history.handoff('codex', 'full', () => true), /连接已变化/)
  assert(!calls.some(({ method }) => method === 'agent.launchReplay'))
  await history.prepareHandoff('claude:one', () => true)
  const result = await history.handoff('codex', 'full', () => true)
  assert.equal(result.unsentPrompt, 'Full transcript')
  assert.equal(result.target.paneKey, 'launched-pane')
  assert.equal(result.target.workspace.executionHost, row.executionHost)
  const writes = calls.filter(({ method }) => method === 'agent.launchReplay')
  assert.equal(writes.length, 1)
  assert.deepEqual(writes[0].params.prompt, { text: 'Full transcript', delivery: 'submit' })
  assert.equal(writes[0].envelope.executionHost, row.executionHost)
})

test('Agent history opens an owned structured session without creating a terminal', async () => {
  const row = { id: 'topic', name: 'Topic', executionHost: '' }
  const { desktop, calls, publish } = desktopStub({
    'status.get': { capabilities: ['aiVault.v1'] },
    'worktree.ps': { worktrees: [{ worktreeId: 'topic', repoId: 'repo', path: '/repo/topic' }] },
    'aiVault.listSessions': { sessions: [agentHistoryFixture({ structuredSession: { sessionId: 'chat-session', workspaceId: 'topic' } })],
      issues: [{ path: '/history/skipped.jsonl', message: 'Unreadable transcript' }] },
    'orchestration.partyLocation': { location: { kind: 'chat', worktreeId: 'topic', sessionId: 'chat-session' } },
    'session.tabs.list': { tabs: [{ type: 'agent-session', id: 'chat-tab', agent: 'claude', sessionId: 'chat-session' }] },
    'session.tabs.activate': {}
  })
  const history = desktop.agentHistory(row)
  let updates = 0
  const stopWatching = history.watch(() => { updates++ })
  const loaded = await history.load('workspace', false)
  assert.deepEqual(loaded.skipped, [{ path: '/history/skipped.jsonl', message: 'Unreadable transcript' }])
  publish('agentSession.subscribeStatus', { type: 'snapshot', sessions: [], conversationNames: [
    { sessionId: 'chat-session', conversationName: 'Renamed', conversationNameSource: 'user', forkedFrom: { sessionId: 'parent-chat' } }
  ] })
  assert(updates > 0)
  const [card] = history.sections('', [], 'updated').flatMap(({ rows }) => rows)
  assert.equal(card.title, 'Renamed')
  assert.equal(card.forked, true)
  stopWatching()
  const result = await history.resume('claude:one', () => true)
  assert.equal(result.workspace.id, row.id)
  assert.equal(result.paneKey, 'chat-session')
  assert(calls.some(({ method, params }) => method === 'session.tabs.activate' && params.tabId === 'chat-tab'))
  assert(!calls.some(({ method }) => method === 'session.tabs.createTerminal'))
})

test('desktop catalog preserves same-id rows and wires each edit to its owner', async () => {
  const worktreeId = 'project::topic'
  const runtimeHost = 'runtime:test%3Aserver'
  const sshIdentity = { executionHostId: 'ssh:machine', key: 'wt2:ssh%3Amachine:instance-1' }
  const { desktop, calls } = desktopStub({
    'worktree.ps': { worktrees: [
      { worktreeId, displayName: 'Local' },
      { worktreeId, displayName: 'Remote', hostId: 'runtime:test:server' },
      { worktreeId, displayName: 'SSH', identity: sshIdentity },
      { worktreeId, displayName: 'Ambiguous', hostId: 'runtime:unresolved-owner' }
    ] },
    'mobileRelay.hosts.list': { hosts: [{ hostId: runtimeHost, label: 'Server', relay: 'ready', health: 'available' }] },
    'mobileRelay.hosts.worktrees': { worktrees: [{ worktreeId, displayName: 'Relayed', hostId: runtimeHost }] },
    'worktree.set': {}
  })
  const { rows } = await desktop.workspaces()
  assert.deepEqual(rows.map(({ key, name }) => [key, name]), [
    [`local|${worktreeId}`, 'Local'], [`${runtimeHost}|${worktreeId}`, 'Relayed'], [`ssh:machine|${worktreeId}`, 'SSH']
  ])
  for (const row of rows) await desktop.renameWorkspace(row, 'Renamed')
  assert.deepEqual(calls.filter(({ method }) => method === 'worktree.set').map(({ params, envelope }) =>
    [params.worktree, envelope?.executionHost]), [
    [`id:${worktreeId}`, undefined], [`id:${worktreeId}`, runtimeHost], [`identity:${sshIdentity.key}`, undefined]
  ])
})

test('Bots with the same id open and update on the computer selected in the list', async () => {
  const hostId = 'runtime:server'
  const bot = { id: 'bot', name: 'Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: true },
    members: [], slack: null, linear: null, github: null }
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [
      { hostId, label: 'Server', relay: 'ready', health: 'available' },
      { hostId: 'runtime:offline', label: 'Offline', relay: 'unavailable', health: 'disconnected' }
    ] },
    'bots.list': (_params, envelope) => ({ bots: [{ ...bot, ...(envelope ? {} : { chatSessionId: 'local-chat' }) }],
      botsEnabled: true, hideBotCreatedWorkspaces: false }),
    'bots.chat.open': (_params, envelope) => ({ sessionId: envelope ? 'remote-chat' : 'local-home' }),
    'bots.update': { bot: { ...bot, paused: true } }
  })
  const [local, remote] = await desktop.catalog('bots')
  assert.equal(remote.detail, 'Server · claude')
  assert.notEqual(local.id, remote.id)
  assert.equal((await desktop.openBot(local.id)).sessionId, 'local-home')
  const opened = await desktop.openBot(remote.id)
  assert.equal(opened.sessionId, 'remote-chat')
  assert.equal(opened.workspace.id, 'folder:home')
  assert.equal(opened.workspace.executionHost, hostId)
  await desktop.toggleBot(remote.id, false)
  assert.deepEqual(calls.filter(({ method }) => method.startsWith('bots.')).map(({ method, envelope }) =>
    [method, envelope?.executionHost]), [
    ['bots.list', undefined], ['bots.list', hostId], ['bots.chat.open', undefined], ['bots.chat.open', hostId], ['bots.update', hostId]
  ])
})

test('Bot items page, comment and status stay on the selected Bot host', async () => {
  const hostId = 'runtime:server'
  const bot = { id: 'bot', name: 'Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: true },
    members: [], slack: null, linear: null, github: null }
  const item = (uid, botId = 'bot') => ({ uid, number: 1, owner: { botId, name: 'Bot' }, title: uid,
    description: 'Description', doneMeans: null, status: 'planned', chat: { id: 'chat', title: 'Home', kind: 'home' },
    madeBy: null, question: null, closeNote: null, wait: null, links: [], version: 1, lastEventId: 'e2',
    othersLastEventId: 'e2', lastActivityAt: 10, createdAt: 9, updatedAt: 10, closedAt: null, snoozedUntil: null })
  let lost = true
  let partial = false
  let question = ''
  let decisions
  let commentImage = false
  let history = []
  const skill = { id: 'review', name: 'review', description: 'Review changes', providers: ['claude'],
    sourceKind: 'repo', sourceLabel: 'Workspace', rootPath: '/bot/.claude/skills', directoryPath: '/bot/.claude/skills/review',
    skillFilePath: '/bot/.claude/skills/review/SKILL.md', installed: true, updatedAt: null }
  const path = '/agent-session-attachments/photo.png'
  const base64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lF8AAAAASUVORK5CYII='
  const bytes = Buffer.from(base64, 'base64').length
  const { desktop, calls, reconnect, client } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': { bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'status.get': { capabilities: ['bots.items.v1', 'bots.item-waiting.v1', 'bots.item-comment-request-id.v1',
      'bots.item-comment-question-id.v1', 'bots.item-comment-plain.v1', 'bots.item-comment-attachments.v1', 'bots.item-attachment-staging.v1',
      'bots.item-comment-skipped.v1', 'skills.discover-workspace.v1', 'bots.item-comment-skills.v1'] },
    'skills.discover': { skills: [skill], sources: [{ id: 'source', label: 'Workspace', path: skill.rootPath, sourceKind: 'repo',
      providers: ['claude'], owner: 'claude', exists: true }] },
    'bots.items.owner.list': ({ closedOnly }) => ({ items: closedOnly ? [{ ...item('closed'), status: 'done' }] : [item('open'), item('foreign', 'other')],
      counts: {}, seenEventId: 'e0', ...(closedOnly ? {} : { nextClosedCursor: 'page-2' }) }),
    'bots.items.owner.opened': {},
    'bots.items.owner.show': ({ item: uid }) => ({ item: question ? { ...item(uid), status: 'needs_you', question: { eventId: question, text: 'Proceed?', decisions } } : item(uid),
      events: commentImage ? [{ id: 'e3', kind: 'commented', actor: { kind: 'owner' }, at: 1, data: { text: '[Image #1]', images: [{ path, name: 'photo.png', bytes }] } }] : history,
      earlierCursor: 'earlier' }),
    'bots.items.owner.comment': ({ images }) => { commentImage = !!images?.length; return { eventId: 'e3' } },
    'agentSessionAttachment.uploadStart': { uploadId: 'item-upload' }, 'agentSessionAttachment.uploadAppend': {},
    'agentSessionAttachment.uploadCommit': { path, name: 'photo.png', byteLength: bytes },
    'agentSessionAttachment.read': { isImage: true, mimeType: 'image/png', content: base64 },
    'bots.items.owner.status': ({ items }) => ({ items: (partial ? items.slice(0, 1) : items).map((uid) => ({ uid, eventId: 'e4' })) }),
    'bots.items.owner.snooze': { items: [{ uid: 'open', eventId: 'e5' }] }
  }, { async serve(method) {
    if (method === 'native.media.pick') return { items: [{ handle: 'photo', byteLength: bytes }] }
    if (method === 'native.media.name') return { name: 'photo.png' }
    if (method === 'native.media.read') return { base64, eof: true }
    if (method === 'native.media.release') return {}
    assert.fail(method)
  } }, 'item-test-desktop')
  const request = client.sendRequest
  client.sendRequest = async (method, params, options) => {
    const reply = await request(method, params, options)
    if (method === 'bots.items.owner.comment' && lost) { lost = false; throw new Error('reply lost') }
    return reply
  }
  const [local, remote] = await desktop.catalog('bots')
  const session = desktop.botItems(remote.id)
  const first = await session.list('')
  assert.deepEqual(first.items.map(({ uid }) => uid), ['open'])
  await assert.rejects(session.show('foreign', ''), /不在当前 Bot/)
  assert.equal((await session.list(first.next)).items[0].uid, 'closed')
  assert.equal((await session.show('open', '')).earlier, 'earlier')
  await assert.rejects(session.comment('open', 'Ready'), /未确认/)
  await session.comment('open', 'Ready')
  const comments = calls.filter(({ method }) => method === 'bots.items.owner.comment')
  assert(comments[0].params.requestId)
  assert.equal(comments[0].params.requestId, comments[1].params.requestId)
  await assert.rejects(session.status('open', 'waiting', ''), /等待事项/)
  await session.status('open', 'waiting', 'Waiting for review')
  await assert.rejects(session.move(['open', 'foreign'], 'waiting', 'Review'), /重新选择/)
  partial = true
  await assert.rejects(session.move(['open', 'closed'], 'working', ''), /未确认所有/)
  partial = false
  await session.move(['open', 'closed', 'open'], 'working', '')
  assert.deepEqual(calls.at(-1).params, { items: ['open', 'closed'], status: 'working' })
  await session.snooze('open', Date.now() + 3600000)
  assert.deepEqual(calls.find(({ method }) => method === 'bots.items.owner.snooze').params.items, [{ item: 'open', othersLastEventId: 'e2' }])
  question = 'ask-2'
  const ask = await session.show('open', '')
  assert.equal(ask.questionId, question)
  assert.equal(ask.canAttach, true)
  await assert.rejects(session.comment('open', 'Yes', 'ask-1'), /提问已变更/)
  await session.comment('open', 'Note')
  assert.equal(calls.at(-1).params.plain, true)
  const photo = await session.attach('open')
  assert.equal(calls.find(({ method }) => method === 'agentSessionAttachment.uploadStart').params.item, 'open')
  await assert.rejects(session.comment('open', 'Yes', question, ['foreign-photo']), /重新选择/)
  await session.comment('open', 'Yes', question, [photo.id])
  assert.equal(calls.at(-1).params.questionId, question)
  assert.deepEqual(calls.at(-1).params.images, [path])
  assert.equal((await session.show('open', '')).events[0].images[0].path, path)
  assert.equal(await session.readImage('open', '/agent-session-attachments/other.png'), '')
  assert.equal(await session.readImage('open', path), `data:image/png;base64,${base64}`)
  question = 'e10'
  decisions = [
    { question: 'When?', replies: [{ label: 'Today', detail: 'Before noon', recommended: true }] },
    { question: 'Where?', multi: true, replies: [{ label: 'East' }, { label: 'West' }] },
    { question: 'Why?', replies: [] }
  ]
  const card = await session.show('open', '')
  assert.deepEqual(card.questions.map(({ index, multi }) => [index, multi]), [[0, false], [1, true], [2, false]])
  assert.deepEqual(card.questions[0].options[0], { index: 0, title: 'Today', detail: 'Before noon', recommended: true })
  const draft = [{ index: 1, picks: [0, 1], other: '' }, { index: 2, picks: [], other: 'Review' }]
  session.saveAnswerDraft('open', question, '', draft)
  const reopened = desktop.botItems(remote.id)
  await reopened.list('')
  assert.deepEqual((await reopened.show('open', '')).selections, draft)
  const other = desktop.botItems(local.id)
  await other.list('')
  assert.deepEqual((await other.show('open', '')).selections, [])
  question = 'e11'
  assert.deepEqual((await reopened.show('open', '')).selections, [])
  assert.equal(session.skillQuery('/rev', 4), '/rev')
  const [choice] = await session.skills('open', '/rev', 4)
  const picked = session.pickSkill('open', '/rev', 4, choice.id)
  assert.equal(picked.draft, '/review ')
  await session.comment('open', `${picked.draft}please`)
  assert.deepEqual(calls.at(-1).params.skills, [{ name: 'review', path: skill.skillFilePath }])
  assert.equal(calls.find(({ method }) => method === 'skills.discover').envelope.executionHost, hostId)
  await session.comment('open', '/review without picking')
  assert.equal(calls.at(-1).params.skills, undefined)
  await session.show('open', '')
  await assert.rejects(session.answer('open', 'ask-2', []), /提问已变更/)
  await assert.rejects(session.answer('open', question, [{ index: 0, picks: [0], other: 'Tomorrow' }]), /选项无效/)
  await assert.rejects(session.answer('open', question, []), /至少回答/)
  await session.answer('open', question, draft)
  assert.equal(calls.at(-1).params.questionId, question)
  assert.equal(calls.at(-1).params.text, 'Where? → East, West\nWhy? → Review')
  assert.deepEqual(calls.at(-1).params.skipped, [0])
  history = [{ id: 'e11', kind: 'commented', actor: { kind: 'bot', botId: bot.id, chatId: 'chat' }, at: 11,
    data: { ask: { questions: [{ prompt: 'Proceed?', options: [{ label: 'Yes' }] }] } } },
  { id: 'e12', kind: 'commented', actor: { kind: 'owner' }, at: 12, data: { text: 'Yes', answers: 'e11' } }]
  question = ''
  const activity = (await session.show('open', '')).events
  assert.deepEqual(activity.map(({ id }) => id), ['e11', 'e12'])
  assert.deepEqual(activity[0].answers, [{ index: 0, question: 'Proceed?', answer: 'Yes' }])
  assert(calls.filter(({ method, envelope }) => method.startsWith('bots.items.owner.') && envelope).every(({ envelope }) => envelope.executionHost === hostId))
  reconnect()
  await assert.rejects(session.status('open', 'done', ''), /连接已变更/)
})

test('Bot chat tree searches and pages workers on its owner without opening another host', async () => {
  const hostId = 'runtime:server'
  const bot = { id: 'bot', name: 'Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null, paused: false, agent: 'claude',
    notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false }, members: [], slack: null, linear: null, github: null }
  const worker = (key, at) => ({ key, title: key, startedAt: at, state: 'done', worktreeId: key, paneKey: `${key}:pane`, hostId: 'runtime:other' })
  const home = { chatId: 'home-chat', title: '', origin: 'home', live: 'idle', lastActiveAt: 5, unread: false, closed: false,
    running: [], runningTotal: 0, finished: [worker('one', 4), worker('two', 3)], finishedTotal: 3, failedTotal: 0 }
  const side = { ...home, origin: 'chat', chatId: 'side-chat', title: 'Side', finished: [], finishedTotal: 0 }
  let refused = true
  const { desktop, calls, setState } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': { bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'status.get': { capabilities: ['agent-session.delete.phone.v1'] },
    'bots.chatTree': ({ finishedAfter }) => ({ chats: finishedAfter ? [{ ...home, finished: [worker('three', 2)] }] : [home, side], workspaceChats: {} }),
    'bots.chats.search': { chats: [home], matches: [{ chatId: home.chatId, workerKeys: ['two'] }], more: 0 },
    'bots.chat.open': { sessionId: 'live-home' },
    'agentSession.delete': () => refused ? { outcome: 'refused', reason: 'workers' } : { outcome: 'deleted' }
  })
  const [, remote] = await desktop.catalog('bots')
  const tree = desktop.botChats(remote.id)
  const first = await tree.list('')
  assert.equal(first.rows[0].title, '主聊天')
  assert.equal(first.rows[0].earlier, 1)
  assert.equal((await tree.open(home.chatId, '', () => true)).sessionId, 'live-home')
  assert.deepEqual((await tree.expand(home.chatId, 'earlier')).rows[0].workers.map(({ id }) => id), ['one', 'two', 'three'])
  assert.deepEqual(calls.at(-1).params.finishedAfter, { at: 3, key: 'two' })
  assert.deepEqual((await tree.list('Two')).rows[0].workers.map(({ id }) => id), ['two'])
  await assert.rejects(tree.open(home.chatId, 'one', () => true), /找不到/)
  assert.equal((await tree.open(home.chatId, 'two', () => true)).workspace.executionHost, hostId)
  const refreshed = await tree.list('')
  assert.equal(refreshed.rows.find(({ id }) => id === home.chatId).canDelete, false)
  assert.equal(refreshed.rows.find(({ id }) => id === side.chatId).canDelete, true)
  await assert.rejects(tree.remove(home.chatId, () => true), /变更/)
  await assert.rejects(tree.remove(side.chatId, () => false), /变更/)
  await assert.rejects(tree.remove(side.chatId, () => true), /仍有任务/)
  refused = false
  assert.deepEqual((await tree.remove(side.chatId, () => true)).rows.map(({ id }) => id), [home.chatId])
  assert.deepEqual(calls.filter(({ method }) => method === 'agentSession.delete').map(({ params }) => params), [
    { sessionId: side.chatId }, { sessionId: side.chatId }
  ])
  assert(calls.filter(({ method }) => method !== 'mobileRelay.hosts.list' && method !== 'bots.list').every(({ envelope }) => envelope.executionHost === hostId))
  setState('disconnected')
  await assert.rejects(tree.open(home.chatId, 'two', () => true), /连接/)
})

test('chat @Bot picks only its host and visible chats and edits the label as one token', async () => {
  const { botMentionDisplay, draftAfterShownEdit, draftOffset, shownOffset } = bundle.exports
  const host = 'runtime:server'
  const sessionId = 'caller'
  const bot = (id, name, folderWorkspaceId, paused = false) => ({ id, name, folder: id, folderWorkspaceId, paused,
    avatar: null, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null })
  const row = (id, title, fields = {}) => ({ id, title, home: false, closed: false, lastActivityAt: 5, lastAsked: null, lastSaid: null,
    self: false, ...fields })
  let chats = true
  const { desktop, calls, publish, reconnect } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {},
    'status.get': () => ({ capabilities: ['bots.mobile.v1', ...(chats ? ['bots.chat-mentions.v1'] : [])] }),
    'bots.list': { bots: [bot('helper', 'Review [Helper]', 'helper'), bot('own', 'Mine', 'home'), bot('paused', 'Paused', 'paused', true)],
      botsEnabled: true, hideBotCreatedWorkspaces: false },
    'bots.chats': { chats: [row('home', '', { home: true }), row('plan', 'Release plan'), row('closed', 'Closed', { closed: true }),
      row('caller', 'This chat', { self: true })] } })
  const workspace = { id: 'folder:home', executionHost: host }
  const chat = desktop.chat(workspace, { sessionId, agent: 'claude' }, () => {}, assert.fail)
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 1, page: { sessionId, epoch: 'e', items: [],
      submissions: [], removedItemIds: [], hasOlder: false, window: { oldest: null, newest: null, nextCursor: null } } })
    const roots = await chat.mentionBots('', '', '')
    assert.equal(roots.find(({ botId }) => botId === 'own').own, true)
    assert.equal(roots.find(({ botId }) => botId === 'paused').enabled, false)
    assert.equal(chat.mentionQuery('@Review [H', 10), 'Review [H')
    const helper = roots.find(({ botId }) => botId === 'helper')
    const mention = chat.pickMention('@Review [H', 10, helper.id)
    assert.equal(mention.draft, '[Bot: Review \\[Helper\\]](bot:helper) ')
    const display = botMentionDisplay(mention.draft)
    assert.equal(display.text, '@Review [Helper] ')
    assert.equal(draftOffset(display, 4), mention.caret - 1)
    assert.equal(shownOffset(display, mention.caret), display.text.length)
    assert.equal(draftAfterShownEdit(mention.draft, display, '@Revie [Helper] ', { start: 7, end: 7 }).draft, ' ')
    const children = await chat.mentionBots('Rev plan', 'helper', 'Rev')
    assert.deepEqual(children.map(({ title }) => title), ['Release plan'])
    assert.equal(chat.pickMention('@Rev plan', 9, children[0].id, 'Rev').draft, '[Bot: Review \\[Helper\\]](bot-chat:helper/plan) ')
    assert.deepEqual((await chat.mentionBots('Mine', 'own', 'Mine')).map(({ title }) => title), ['主聊天', 'Release plan'])
    const reads = calls.filter(({ method }) => ['bots.list', 'bots.chats'].includes(method))
    assert(reads.every(({ envelope }) => envelope?.executionHost === host))
    assert.equal(reads.at(-1).params.callerSessionId, sessionId)
    chats = false
    reconnect()
    const old = await chat.mentionBots('', '', '')
    assert(!old.some(({ own, chats: supportsChats }) => own || supportsChats))
    await assert.rejects(chat.mentionBots('Rev', 'helper', 'Rev'), /不可用/)
  } finally { chat.dispose() }
})

test('cached chat survives a new desktop instance, stays read-only offline, and yields to live history', async () => {
  const values = new Map()
  const store = () => ({
    async read(host, table, keys) { return { values: keys.map((key) => values.get(JSON.stringify([host, table, key]))) } },
    async write(host, table, entries) {
      for (const { key, value } of entries) values.set(JSON.stringify([host, table, key]), value)
    }
  })
  const workspace = { id: 'repo::topic', executionHost: 'runtime:server' }
  const tab = { id: 'tab', type: 'agent-session', sessionId: 'chat', agent: 'codex' }
  const fixture = (host = 'host-a') => desktopStub({ 'session.tabs.list': { tabs: [tab] },
    'agentSession.hold': {}, 'agentSession.release': {}, 'status.get': { capabilities: [] } }, {}, host, store)
  const snapshot = (text) => ({ type: 'snapshot', sessionId: tab.sessionId, fence: 7, page: { sessionId: tab.sessionId,
    epoch: 'epoch', items: [{ itemId: 'message', revision: 1, sequence: 1, observedAt: 1000, turnScope: { kind: 'thread' },
      body: { kind: 'message', role: 'assistant', blocks: [{ type: 'text', text }] } }],
    submissions: [], removedItemIds: [], hasOlder: false, window: { oldest: null, newest: null, nextCursor: null } } })
  const first = fixture()
  await first.desktop.tabs(workspace)
  const live = first.desktop.chat(workspace, tab, () => {}, assert.fail)
  await new Promise(setImmediate)
  first.publish('agentSession.subscribe', snapshot('已保存的回复'))
  live.dispose()
  const second = fixture()
  second.setState('disconnected')
  assert.equal((await second.desktop.cachedChatTabs(workspace))[0].sessionId, tab.sessionId)
  assert.deepEqual(await second.desktop.cachedChatTabs({ ...workspace, executionHost: 'runtime:other' }), [])
  assert.deepEqual(await fixture('host-b').desktop.cachedChatTabs(workspace), [])
  const views = []
  const chat = second.desktop.chat(workspace, tab, (view) => views.push(view), assert.fail)
  try {
    await new Promise((resolve) => setTimeout(resolve, 35))
    assert.equal(views.at(-1).items[0].text, '已保存的回复')
    assert(views.at(-1).cachedAt > 0)
    assert.equal(views.at(-1).canSend, false)
    assert.equal(views.at(-1).prompt, null)
    await assert.rejects(chat.send('不能离线发送'), /正在同步/)
    second.setState('connected')
    await new Promise(setImmediate)
    second.publish('agentSession.subscribe', snapshot('桌面的新回复'))
    await new Promise((resolve) => setTimeout(resolve, 35))
    assert.equal(views.at(-1).items[0].text, '桌面的新回复')
    assert.equal(views.at(-1).cachedAt, 0)
    assert.equal(views.at(-1).canSend, true)
    second.client.isPairingRejected = () => true
    assert.deepEqual(await second.desktop.cachedChatTabs(workspace), [])
  } finally { chat.dispose() }
})

test('terminal rename checks the desktop receipt and routes the selected terminal', async () => {
  const workspace = { id: 'work', executionHost: 'runtime:server' }
  const terminal = { type: 'terminal', terminal: 'handle' }
  let handle = terminal.terminal
  const { desktop, calls } = desktopStub({ 'terminal.rename': ({ title }) => ({ rename: { handle, title: title || null } }) })
  await desktop.renameTerminal(workspace, terminal, '  Build  ')
  assert.deepEqual(calls.at(-1).params, { terminal: 'handle', title: 'Build' })
  assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
  await desktop.renameTerminal(workspace, terminal, ' ')
  handle = 'different-terminal'
  await assert.rejects(desktop.renameTerminal(workspace, terminal, 'Build'), /未确认/)
})

test('terminal chat pages and streams the CLI transcript and fences PTY writes across reconnects', async () => {
  const workspace = { id: 'repo::topic', executionHost: 'runtime:server' }
  const raw = { id: 'tab', type: 'terminal', title: 'Claude', terminal: 'pty', incarnationId: 'first',
    agentStatus: { agentType: 'claude', state: 'done', updatedAt: Date.now(),
      providerSession: { id: 'cli-history', transcriptPath: '/workspace/history.jsonl' } } }
  const message = (order, text) => ({ id: `row-${order}`, role: 'assistant', source: 'transcript',
    timestamp: order, transcriptOrder: order, blocks: [{ type: 'text', text }] })
  const values = new Map()
  const store = () => ({
    async read(host, table, keys) { return { values: keys.map((key) => values.get(JSON.stringify([host, table, key]))) } },
    async write(host, table, entries) { for (const { key, value } of entries) values.set(JSON.stringify([host, table, key]), value) }
  })
  const fixture = () => desktopStub({ 'session.tabs.list': { tabs: [raw] },
    'nativeChat.readSession': { messages: [message(1, 'older')], hasMore: false, beforeOffset: 0 },
    'terminal.read': { terminal: { draft: '' } },
    'terminal.send': { send: { accepted: true, writeSettlement: { outcome: 'accepted' } } }
  }, {}, 'paired-host', store)
  const first = fixture()
  const [tab] = await first.desktop.tabs(workspace)
  assert.equal(tab.sessionId, '')
  assert.equal(tab.terminalChat.sessionId, 'cli-history')
  const views = []
  const chat = first.desktop.terminalTranscript(workspace, tab, (view) => views.push(view), assert.fail)
  const emit = (event) => first.publish('nativeChat.subscribe', event)
  const lease = () => first.publish('terminal.subscribe', { type: 'subscribed' })
  const ready = () => views.at(-1).canSend
  const text = () => views.at(-1).items.map((row) => row.text).filter(Boolean)
  try {
    await new Promise(setImmediate)
    lease()
    assert.equal(ready(), false)
    emit({ type: 'snapshot', messages: [message(2, 'newer')], hasMore: true, beforeOffset: 50 })
    assert.equal(ready(), true)
    assert.equal(first.streamCalls[0].params.capabilities.mobileInputLeaseOnly, 1)
    assert.equal(first.streamCalls[0].params.viewport, undefined)
    assert.equal(first.streamCalls[1].params.transcriptPath, raw.agentStatus.providerSession.transcriptPath)
    assert.equal(first.streamCalls[1].options.envelope.executionHost, workspace.executionHost)
    await chat.older()
    assert.deepEqual(text(), ['older', 'newer'])
    assert.equal(first.calls.at(-1).params.beforeOffset, 50)
    emit({ type: 'appended', messages: [message(3, 'live')] })
    assert.deepEqual(text(), ['older', 'newer', 'live'])
    await chat.send('两个\n句子')
    const written = first.calls.filter(({ method }) => method === 'terminal.send')
    assert.equal(written.length, 2)
    assert.equal(written[0].params.enter, false)
    assert.equal(written[1].params.enter, true)
    assert.equal(written[1].params.text, '\u001b[200~两个\r句子\u001b[201~')
    assert(written.every(({ params, envelope }) => params.terminal === 'pty' && params.expectedIncarnationId === 'first' && envelope.executionHost === workspace.executionHost))
    first.setState('disconnected')
    assert.equal(ready(), false)
    await assert.rejects(chat.send('no'), /准备/)
    first.setState('connected')
    assert.equal(first.streamCalls.at(-1).params.resumeAfter.id, 'row-3')
    lease()
    emit({ type: 'snapshot', pending: true, messages: [] })
    assert(text().includes('older'))
    emit({ type: 'snapshot', resumed: true, messages: [message(3, 'live'), message(4, 'after reconnect')], hasMore: true })
    assert(text().includes('older'))
    assert.equal(ready(), false)
    chat.updateTab((await first.desktop.tabs(workspace))[0])
    assert.equal(ready(), true)
    const wait = { ...raw.agentStatus, state: 'waiting', toolName: 'AskUserQuestion', stateStartedAt: Date.now(),
      interactivePrompt: JSON.stringify({ questions: [{ question: '选哪个？', options: [{ label: '甲' }, { label: '乙' }] }] }) }
    const current = (await first.desktop.tabs(workspace))[0]
    chat.updateTab({ ...current, agentStatus: wait })
    const prompt = views.at(-1).prompt
    assert.equal(prompt.kind, 'question')
    assert.equal(ready(), false)
    chat.updateTab({ ...current, agentStatus: { ...wait, stateStartedAt: wait.stateStartedAt + 1 } })
    const choices = [{ questionId: '0', optionIds: ['1'] }]
    await assert.rejects(chat.answer(prompt.itemId, prompt.revision, choices), /变更/)
    await chat.answer(prompt.itemId, views.at(-1).prompt.revision, choices)
    assert.equal(first.calls.at(-1).params.text, '2')
    assert.equal(first.calls.at(-1).params.enter, false)
    chat.updateTab(current)
    first.publish('terminal.subscribe', { type: 'end' })
    assert.equal(ready(), false)
    await assert.rejects(chat.send('still no'), /准备/)
    assert.equal(first.calls.filter(({ method }) => method === 'terminal.send').length, 3)
    assert(!first.calls.some(({ method }) => method.startsWith('agentSession.') || method === 'terminal.close'))
  } finally { chat.dispose() }
  const second = fixture()
  second.setState('disconnected')
  const [cached] = await second.desktop.cachedChatTabs(workspace)
  assert.equal(cached.terminalChat.agentConfirmed, false)
  assert.equal(cached.agentStatus, undefined)
  const snapshots = []
  const readOnly = second.desktop.terminalTranscript(workspace, cached, (view) => snapshots.push(view), assert.fail)
  try {
    await new Promise(setImmediate)
    assert(snapshots.at(-1).cachedAt > 0)
    assert(snapshots.at(-1).items.some((row) => row.text === 'after reconnect'))
    assert.equal(snapshots.at(-1).canSend, false)
    assert.equal(snapshots.at(-1).prompt, null)
    assert.equal(second.streamCalls.length, 0)
    assert.deepEqual(await second.desktop.cachedChatTabs({ ...workspace, executionHost: 'runtime:other' }), [])
  } finally { readOnly.dispose() }
})

test('terminal chat attaches images on the owning host and pastes only when submitted', async () => {
  const workspace = { id: 'repo::topic', executionHost: 'runtime:server' }
  const raw = { id: 'tab', type: 'terminal', title: 'Codex', terminal: 'pty', incarnationId: 'first', launchAgent: 'codex' }
  const bytes = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC0lEQVR42mP8/x8AAwMCAO+/lF8AAAAASUVORK5CYII=', 'base64')
  const path = '/tmp/Photo.png'
  let released = 0
  const { desktop, client, calls, publish } = desktopStub({ 'session.tabs.list': { tabs: [raw] },
    'repo.list': { repos: [{ id: 'repo', connectionId: 'ssh-target' }] },
    'clipboard.startImageUpload': { uploadId: 'image-upload' }, 'clipboard.appendImageUploadChunk': {}, 'clipboard.commitImageUpload': path,
    'terminal.read': { terminal: { draft: '' } }, 'terminal.send': { send: { accepted: true } }
  }, { async serve(method) {
    switch (method) {
      case 'native.media.pick': return { items: [{ handle: 'image', byteLength: bytes.length }] }
      case 'native.media.name': return { name: 'Photo.png' }
      case 'native.media.read': return { base64: bytes.toString('base64'), eof: true }
      case 'native.media.release': released += 1; return {}
      default: assert.fail(method)
    }
  } })
  const [tab] = await desktop.tabs(workspace)
  const chat = desktop.terminalTranscript(workspace, tab, () => {}, assert.fail)
  try {
    await new Promise(setImmediate)
    publish('terminal.subscribe', { type: 'subscribed' })
    assert((await chat.commands()).some(({ id }) => id === 'compact'))
    const file = await chat.attach('library')
    assert.equal(file.name, 'Photo.png')
    assert.equal(released, 1)
    assert.equal(calls.find(({ method }) => method === 'clipboard.startImageUpload').params.connectionId, 'ssh-target')
    assert(calls.filter(({ method }) => method.startsWith('clipboard.')).every(({ envelope }) => envelope.executionHost === workspace.executionHost))
    assert(!calls.some(({ method }) => method === 'terminal.send'))
    await assert.rejects(chat.send('/clear', [file.id]), /移除图片/)
    const request = client.sendRequest
    client.sendRequest = async (method, params, options) => {
      const reply = await request(method, params, options)
      if (method === 'terminal.send' && params.text.includes(path)) chat.updateTab()
      return reply
    }
    await assert.rejects(chat.send('不要跨页提交', [file.id]), /终端输入/)
    assert(!calls.some(({ method, params }) => method === 'terminal.send' && params.enter))
    client.sendRequest = request
    chat.updateTab(tab)
    assert.equal(await chat.send('', [file.id]), false)
    const writes = calls.filter(({ method }) => method === 'terminal.send')
    assert(writes.at(-2).params.text.includes(path))
    assert.equal(writes.at(-1).params.enter, true)
    await assert.rejects(chat.send('', [file.id]), /图片已变更/)
    assert.equal(await chat.send('/permissions'), true)
    chat.updateTab({ ...tab, agentStatus: { agentType: 'codex', model: 'gpt-5.5', state: 'done', updatedAt: Date.now() } })
    const model = (await chat.options()).find(({ id }) => id === 'model')
    assert.equal(model.value, 'gpt-5.5')
    assert.equal(model.action, '在终端选择')
    const writesBeforeOption = calls.length
    await assert.rejects(chat.setOption('model', 'not-an-option'), /未提供/)
    assert.equal(calls.length, writesBeforeOption)
    assert.equal((await chat.setOption('model', '')).showTerminal, true)
    const keys = calls.slice(writesBeforeOption).filter(({ method }) => method === 'terminal.send')
    assert(keys.every(({ params, envelope }) => params.terminal === 'pty' && params.expectedIncarnationId === 'first' && envelope.executionHost === workspace.executionHost))
    assert.equal(keys.slice(-7, -1).map(({ params }) => params.text).join(''), '/model')
  } finally { chat.dispose() }
})

test('pending approval outside the transcript comes from the live request marker', async () => {
  const sessionId = 'request-session'
  const marker = { sessionId, epoch: 'epoch', publisher: 'host', owner: 'owner', revision: 1, version: 'v1',
    contract: 'agent-session.current-requests.v1' }
  const approval = { itemId: 'approval', revision: 1, sequence: 1, observedAt: 1,
    body: { kind: 'approval', title: 'Confirm action', detail: null, options: [],
      resolution: { state: 'pending', selectedOptionId: null, resolvedBy: null, resolvedAt: null } } }
  const { desktop, publish, calls } = desktopStub({ 'agentSession.hold': {}, 'agentSession.release': {},
    'agentSession.currentRequests': () => ({ marker, json: JSON.stringify([approval]), nextCursor: null }) })
  const views = []
  const chat = desktop.chat({ id: 'workspace' }, { sessionId }, (view) => views.push(view), assert.fail)
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7, currentRequests: marker, page: {
      sessionId, epoch: marker.epoch, items: [], submissions: [], removedItemIds: [], hasOlder: false,
      window: { oldest: null, newest: null, nextCursor: null } } })
    await new Promise((resolve) => setTimeout(resolve, 35))
    assert.deepEqual(calls.find(({ method }) => method === 'agentSession.currentRequests').params, { sessionId, version: 'v1', cursor: 0 })
    assert.equal(views.at(-1).prompt?.itemId, 'approval')
    assert.deepEqual(views.at(-1).items, [])
  } finally { chat.dispose() }
})

test('Bot settings and event switches are scoped to the Bot on its selected server', async () => {
  const hostId = 'runtime:server'
  const bot = { id: 'bot', name: 'Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: 'mascot:orca',
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null }
  const automation = { id: 'automation', name: 'New message', rrule: 'FREQ=DAILY;BYHOUR=0;BYMINUTE=0', dtstart: Date.UTC(9999, 0, 1), nextRunAt: 0, updatedAt: 1,
    workspaceId: null, enabled: true, on: [{ source: 'webhook', event: 'received' }] }
  const { desktop, calls, reconnect } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': { bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'bots.update': ({ updates }) => ({ bot: { ...bot, ...updates } }),
    'bots.chat.open': { sessionId: 'bot-chat' },
    'bots.activity': { activity: { workers: [], inProgress: [], completed: [], waits: [],
      automations: [{ key: automation.id, failing: false, needsSignIn: false, automation }] } },
    'automation.update': { automation: { ...automation, enabled: false } }
  })
  const [, remote] = await desktop.catalog('bots')
  const session = desktop.botSettings(remote.id)
  assert.equal((await session.load()).name, 'Bot')
  await session.change('taskComplete', 'false')
  assert.deepEqual(calls.at(-1).params.updates.notifications,
    { needsPermission: true, taskComplete: false, couldNotFinish: false })
  assert.equal(calls.at(-1).envelope.executionHost, hostId)
  const [row] = await session.automations()
  assert.equal(row.scheduled, false)
  assert.equal(row.events.length, 1)
  await assert.rejects(session.automationDraft('different-automation'), /已变更/)
  assert(!calls.some(({ method }) => method === 'bots.chat.open'))
  const destination = await session.automationDraft(row.id)
  assert.equal(destination.sessionId, 'bot-chat')
  assert.match(destination.draft, /New message/)
  assert.equal(calls.at(-1).envelope.executionHost, hostId)
  const addEvent = await session.automationDraft(row.id, 'add-event')
  assert.match(addEvent.draft, /New message.*事件发生时运行/)
  assert.equal(addEvent.sessionId, destination.sessionId)
  assert.equal(calls.at(-1).method, 'bots.chat.open')
  assert.equal(calls.at(-1).envelope.executionHost, hostId)
  await assert.rejects(session.automation(row.id, 'run'), /已变更/)
  await session.automation(row.id, 'enabled', false)
  assert.deepEqual(calls.at(-1).params, { id: row.id, updates: { enabled: false } })
  assert.equal(calls.at(-1).envelope.executionHost, hostId)
  reconnect()
  await assert.rejects(session.change('name', 'After reconnect'), /重新打开/)
})

test('Bot automation editor preserves triggers, sends only edited fields, and rejects a changed draft basis', async () => {
  const hostId = 'runtime:server'
  const bot = { id: 'bot', name: 'Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null }
  const selector = { kind: 'self' }
  const on = [{ id: 'event', source: 'slack', event: 'message' }]
  let automation = { id: 'rule', name: 'Notes', prompt: 'Make notes', rrule: '0 9 * * *', timezone: 'Asia/Shanghai',
    projectId: '', workspaceMode: 'existing', workspaceId: null, dtstart: 1, nextRunAt: 0, updatedAt: 1, enabled: true,
    agentId: 'claude', baseBranch: null, reuseSession: false, precheck: null, missedRunGraceMinutes: 0, on,
    bot: { botId: 'bot', runsIn: 'new', resultsTo: 'chat' } }
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': { bots: [bot, { ...bot, id: 'other-bot', name: 'Other Bot', folderWorkspaceId: 'other-home' }],
      botsEnabled: true, hideBotCreatedWorkspaces: false, threadReplies: true },
    'bots.agentChoices': { agents: ['claude', 'codex'] },
    'bots.activity': () => ({ activity: { workers: [], inProgress: [], completed: [], waits: [],
      automations: [{ key: automation.id, failing: false, automation }] } }),
    'automation.list': () => ({ automations: [automation], items: [{ automationId: automation.id, selector }] }),
    'automation.show': () => ({ automation }),
    'automation.update': ({ updates }) => ({ automation: automation = { ...automation, ...updates } })
  })
  const remote = (await desktop.catalog('bots')).find((row) => row.title === 'Bot' && row.detail.startsWith('Server'))
  const settings = desktop.botSettings(remote.id)
  const editor = await settings.automationEditor('rule')
  assert.equal(editor.canThread, true)
  await assert.rejects(editor.save({ ...editor.draft, resultKind: 'thread' }), /运行位置/)
  await assert.rejects(editor.save({ ...editor.draft, rrule: 'invalid' }), /有效的排程/)
  await editor.save({ ...editor.draft, name: 'Weekly notes' })
  const write = calls.at(-1)
  assert.deepEqual(write.params, { id: 'rule', expectedOwner: { selector }, updates: { name: 'Weekly notes' } })
  assert.equal(write.envelope.executionHost, hostId)
  assert.deepEqual(automation.on, on)
  await assert.rejects(editor.save({ ...editor.draft, prompt: 'Draft a summary' }), /已变更/)
  assert.equal(calls.filter(({ method }) => method === 'automation.update').length, 1)
  const fresh = await settings.automationEditor('rule')
  await assert.rejects(fresh.save({ ...fresh.draft, botId: 'not-a-listed-bot' }), /运行位置/)
  await fresh.save({ ...fresh.draft, eventsOnly: true, resultKind: 'thread', botId: 'other-bot', agent: 'codex' })
  assert.deepEqual(JSON.parse(JSON.stringify(calls.at(-1).params.updates.bot)),
    { botId: 'other-bot', runsIn: 'new', resultsTo: 'thread', agentSetup: { agent: 'codex' } })
  assert.equal(Object.hasOwn(calls.at(-1).params.updates, 'on'), false)
  assert.deepEqual(automation.on, on)
})

test('Bot model settings use the host catalog and switching agents starts a new home chat', async () => {
  const hostId = 'runtime:server'
  let bot = { id: 'bot', name: 'Model Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null }
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': () => ({ bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false }),
    'bots.agentChoices': { agents: ['claude', 'codex'] },
    'agentSession.modelCatalog': { origin: 'unknown', models: [] }, 'agentSession.createSupport': {},
    'bots.update': ({ updates }) => ({ bot: bot = { ...bot, ...updates, launch: updates.launch ?? undefined } }),
    'bots.chat.open': { sessionId: 'new-home' }
  })
  const [, remote] = await desktop.catalog('bots')
  const settings = desktop.botSettings(remote.id)
  const options = await settings.modelOptions()
  assert.deepEqual(options.agents.map(({ id }) => id), ['claude', 'codex'])
  assert.deepEqual(calls.find(({ method }) => method === 'agentSession.modelCatalog').params,
    { agent: 'claude', worktree: 'id:folder:home' })
  await assert.rejects(settings.change('model', 'never-offered'), /未提供/)
  assert(!calls.some(({ method }) => method === 'bots.update'))
  const model = options.models[0]
  assert(model)
  await settings.change('model', model.id)
  assert.deepEqual(calls.at(-1).params.updates, { launch: { model: model.id } })
  await assert.rejects(settings.change('agent', 'codex'), /已变更/)
  await settings.modelOptions()
  assert.equal((await settings.change('agent', 'codex')).agentId, 'codex')
  assert.deepEqual(calls.filter(({ method }) => method === 'bots.update').at(-1).params.updates, { agent: 'codex', launch: null })
  assert.equal(calls.at(-1).method, 'bots.chat.open')
  assert.equal(calls.at(-1).envelope.executionHost, hostId)
})

test('Google access checks the Bot membership shown at confirmation and stays on its host', async () => {
  const hostId = 'runtime:server'
  let bot = { id: 'bot', name: 'Google Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null, google: false }
  const account = 'demo@example.test'
  let connectedAccount = true
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': () => ({ bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false }),
    'google.status': () => ({ client: { clientId: 'test-client' }, accounts: connectedAccount ? [{ email: account, services: [] }] : [] }),
    'google.bot.set': ({ on }) => ({ bot: bot = { ...bot, google: on } }),
    'google.default.set': ({ account }) => ({ defaultAccount: account }),
    'google.disconnect': ({ account }) => { connectedAccount = false; return { removed: account, revoked: false } }
  })
  const [, remote] = await desktop.catalog('bots')
  const session = desktop.botSettings(remote.id)
  assert.equal((await session.google()).canEnable, true)
  bot = { ...bot, members: [{ name: 'Colleague', id: 'member', source: 'slack' }] }
  await assert.rejects(session.updateGoogle('access', 'true'), /重新确认/)
  assert(!calls.some(({ method }) => method === 'google.bot.set'))
  const view = await session.google()
  assert.deepEqual(view.askers, ['Colleague'])
  await session.updateGoogle('access', 'true')
  assert.deepEqual(calls.at(-1).params, { botId: 'bot', on: true, confirmedAskers: ['slack::member'] })
  assert.equal(calls.at(-1).envelope.executionHost, hostId)
  assert.equal((await session.google()).allowed, true)
  await session.updateGoogle('default', account)
  assert.deepEqual(calls.at(-1).params, { account })
  await session.google()
  await assert.rejects(session.disconnectGoogle('unknown@example.test', false), /刷新/)
  connectedAccount = false
  await assert.rejects(session.disconnectGoogle(account, true), /重新确认/)
  assert(!calls.some(({ method }) => method === 'google.disconnect'))
  connectedAccount = true
  assert.match(await session.disconnectGoogle(account, true), /未确认撤销/)
  assert.deepEqual(calls.at(-1).params, { account, revoke: true })
  assert.equal(calls.at(-1).envelope.executionHost, hostId)
  assert.deepEqual((await session.google()).accounts, [])
})

test('Bot webhooks scope reads and actions to the owning host and current hook', async () => {
  const hostId = 'runtime:server'
  const bot = { id: 'bot', name: 'Hook Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null }
  let hook = { hookId: 'hook-1', botId: bot.id, host: 'online', state: 'live', url: 'https://example.test/hook', adapter: null,
    lastCall: null, automationName: 'On update', resultsTo: 'chat', filters: { textContains: 'updated' }, pendingCalls: 0, keyGeneration: 1 }
  const copied = []
  let viewing = true
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': { bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'bots.chat.open': { sessionId: 'home-chat' },
    'webhooks.list': () => ({ hooks: [hook, { ...hook, botId: 'other', hookId: 'wrong' }] }),
    'webhooks.calls': { calls: [{ kind: 'call', callId: 'call', receivedAt: 100, state: 'delivered', sample: true }] },
    'webhooks.sample': { callId: 'call' },
    'webhooks.pause': ({ paused }) => { hook = { ...hook, state: paused ? 'paused' : 'live' }; return { paused, pending: false } },
    'webhooks.delete': { removed: true, pending: false },
    'webhooks.reveal': () => { viewing = false; return { url: 'https://example.test/copy' } },
    'webhooks.rotate': () => { hook = { ...hook, keyGeneration: 2 }; return { cancelledCalls: 0 } },
    'webhooks.secret': { secret: 'fixture-only' }
  }, { serve: async (method, params) => { assert.equal(method, 'native.clipboard.write'); copied.push(params.value); return {} } })
  const [, remote] = await desktop.catalog('bots')
  const session = desktop.botSettings(remote.id)
  const [shown] = await session.webhooks()
  assert.equal(shown.filters, 'updated')
  assert.equal(Object.hasOwn(shown, 'url'), false)
  assert.equal((await session.webhooks()).length, 1)
  await assert.rejects(session.webhookCalls('wrong'), /已变更/)
  assert.equal((await session.webhookCalls(shown.id))[0].title, '示例调用')
  const draft = await session.webhookDraft(shown.id)
  assert.equal(draft.sessionId, 'home-chat')
  assert.match(draft.draft, /On update/)
  await session.webhookAction(shown.id, 'sample', shown.state, false)
  assert.match(calls.at(-1).params.operationId, /^[\da-f-]{36}$/)
  await session.webhookAction(shown.id, 'pause', shown.state, false)
  assert.deepEqual(calls.at(-1).params, { hookId: shown.id, paused: true })
  await assert.rejects(session.webhookAction(shown.id, 'sample', shown.state, false), /状态已变更/)
  hook = { ...hook, deletesAutomation: true }
  await assert.rejects(session.webhookAction(shown.id, 'delete', 'paused', false), /状态已变更/)
  assert(!calls.some(({ method }) => method === 'webhooks.delete'))
  assert.equal(await session.copyWebhookKey(shown.id, 1, 'url', () => viewing), false)
  assert.deepEqual(copied, [])
  await session.rotateWebhookKey(shown.id, 1, false)
  await assert.rejects(session.copyWebhookKey(shown.id, 1, 'url', () => true), /密钥已变更/)
  await assert.rejects(session.setWebhookSecret(shown.id, 2, 'stripe', null), /服务方/)
  assert.equal(await session.setWebhookSecret(shown.id, 2, 'github', null), 'fixture-only')
  assert.equal(calls.at(-1).params.generate, true)
  assert(calls.filter(({ method }) => method.startsWith('webhooks.')).every(({ envelope }) => envelope.executionHost === hostId))
})

test('Bot Linear link, default, and removal stay on the owning desktop and workspace', async () => {
  const hostId = 'runtime:server'
  let bot = { id: 'bot', name: 'Linear Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null, google: false }
  const authorizeUrl = 'https://linear.app/oauth/authorize?state=fixture'
  const linked = { workspaceId: 'w1', name: 'Team', urlKey: 'team', installed: true, userId: 'u1', userName: 'Owner', defaultBotId: null }
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': () => ({ bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false }),
    'bots.linear.state': { ok: true, value: { installUrl: 'https://linear.app/apps/orca', workspaces: [linked] } },
    'bots.connect.start': { ok: true, value: { tripId: 'fixture', authorizeUrl } },
    'bots.connect.wait': { state: 'done', result: { ok: true, value: { workspace: { id: linked.workspaceId } } } },
    'browser.tabCreate': { browserPageId: 'sign-in-page' },
    'bots.linear.setDefaultBot': { ok: true },
    'bots.update': ({ updates }) => {
      if (updates.removeMember) bot = { ...bot, members: bot.members.filter((row) => row.workspaceId !== updates.removeMember.workspaceId) }
      else bot = { ...bot, ...updates }
      return { bot }
    }
  })
  const [, remote] = await desktop.catalog('bots')
  const session = desktop.botSettings(remote.id)
  const pages = []
  const signedIn = await session.connectLinear(true, (page) => pages.push(page))
  assert.equal(signedIn.enabled, false)
  assert.equal(pages[0].workspace.executionHost, hostId)
  assert.equal(calls.find(({ method }) => method === 'browser.tabCreate').params.url, authorizeUrl)
  assert.equal((await session.linear()).rows[0].attached, false)
  await assert.rejects(session.updateLinear('enable', 'other'), /状态已变更/)
  assert.equal((await session.updateLinear('enable', linked.workspaceId)).linear[0].title, 'Team')
  assert.equal((await session.linear()).rows[0].attached, true)
  assert.deepEqual((await session.linearDefaults(linked.workspaceId)).map(({ id }) => id), ['bot'])
  await assert.rejects(session.updateLinear('default', linked.workspaceId, 'other'), /默认 Bot/)
  await session.updateLinear('default', linked.workspaceId, bot.id)
  assert.deepEqual(calls.at(-1).params, { workspaceId: linked.workspaceId, botId: bot.id })
  bot = { ...bot, members: [{ id: 'm1', source: 'linear', workspaceId: linked.workspaceId, name: 'Member' },
    { id: 'm2', source: 'linear', workspaceId: 'other', name: 'Other' }] }
  assert.deepEqual((await session.updateLinear('remove', linked.workspaceId)).linear, [])
  assert.deepEqual(bot.members.map(({ id }) => id), ['m2'])
  const attached = await session.connectLinear(false, () => {})
  assert.equal(attached.enabled, true)
  assert.equal(attached.view.rows[0].attached, true)
  assert(calls.filter(({ method }) => method.startsWith('bots.connect.') || method.startsWith('bots.linear.') || method === 'bots.update')
    .every(({ envelope }) => envelope.executionHost === hostId))
})

test('Bot GitHub enable, default and organization removal follow its account and host', async () => {
  const hostId = 'runtime:server'
  let bot = { id: 'bot', name: 'GitHub Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null, google: false }
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': () => ({ bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false }),
    'bots.github.state': { ok: true, value: { installUrl: 'https://github.com/apps/orca/installations/new',
      account: { userId: '10', login: 'owner' }, accounts: [{ userId: '10', login: 'owner', installations: ['21', '22'], defaultBotId: null }],
      installations: [{ installationId: '21', accountLogin: 'one', repositories: null },
        { installationId: '22', accountLogin: 'two', repositories: [{ fullName: 'two/repo' }] }], defaultBotId: null } },
    'bots.connect.start': { ok: true, value: { tripId: 'fixture', authorizeUrl: 'https://github.com/login/oauth/authorize?state=fixture' } },
    'bots.connect.wait': { state: 'done', result: { ok: true, value: { install: '21' } } },
    'browser.tabCreate': { browserPageId: 'sign-in-page' },
    'bots.github.setDefaultBot': { ok: true },
    'bots.update': ({ updates }) => {
      if (updates.removeMember) bot = { ...bot, members: bot.members.filter((row) => row.id !== updates.removeMember.id) }
      else bot = { ...bot, ...updates }
      return { bot }
    }
  })
  const [, remote] = await desktop.catalog('bots')
  const session = desktop.botSettings(remote.id)
  assert.equal((await session.github()).enabled, false)
  const signedIn = await session.connectGitHub(false, (page) => assert.equal(page.workspace.executionHost, hostId))
  assert.equal(signedIn.enabled, true)
  assert.deepEqual(signedIn.view.orgs[1].repositories, ['two/repo'])
  assert.deepEqual((await session.githubDefaults('10')).map(({ id }) => id), ['bot'])
  await assert.rejects(session.updateGitHub('default', '11', 'bot'), /已变更/)
  await session.updateGitHub('default', '10', 'bot')
  assert.deepEqual(calls.at(-1).params, { userId: '10', botId: 'bot' })
  bot = { ...bot, members: [{ id: '31', source: 'github', workspaceId: '21', name: 'One' },
    { id: '32', source: 'github', workspaceId: '22', name: 'Two' }] }
  const view = await session.github()
  const [firstPerson] = view.orgs[0].people
  await assert.rejects(session.removeConnectorPerson('github', '22', firstPerson.id), /成员已变更/)
  await session.removeConnectorPerson('github', '21', firstPerson.id)
  assert.deepEqual(bot.members.map(({ id }) => id), ['32'])
  assert.equal((await session.updateGitHub('remove', '21')).github, true)
  assert.deepEqual(bot.members.map(({ id }) => id), ['32'])
  assert.deepEqual((await session.github()).orgs.map(({ id }) => id), ['22'])
  assert.equal((await session.updateGitHub('remove', '22')).github, false)
  assert.deepEqual(bot.members, [])
  assert(calls.filter(({ method }) => method.startsWith('bots.connect.') || method.startsWith('bots.github.') || method === 'bots.update')
    .every(({ envelope }) => envelope.executionHost === hostId))
})

test('Bot Google sign-in opens the scoped desktop browser and cancels only its own flow', async () => {
  const hostId = 'runtime:server'
  const bot = { id: 'bot', name: 'Google Bot', folder: 'bot', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null, google: false }
  const authorizeUrl = 'https://accounts.google.com/o/oauth2/v2/auth?state=fixture'
  let configured = true
  let chosen = null
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'bots.list': { bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'google.status': () => ({ client: configured ? { clientId: 'fixture-id' } : null, accounts: [] }),
    'status.get': { capabilities: ['bots.google-phone-sign-in.v1'] },
    'google.signIn.start': { flowId: 'flow', phase: 'waiting', revision: 1, prompt: { authorizeUrl } },
    'google.signIn.wait': { flowId: 'flow', phase: 'signedIn', revision: 2 },
    'google.signIn.cancel': {},
    'browser.tabCreate': { browserPageId: 'page' },
    'bots.googleSetup.start': { run: { id: 'run-1', state: 'running', steps: {} } }, 'bots.chat.open': { sessionId: 'chat' },
    'google.client.import': () => { configured = true; return { client: { clientId: 'fixture-id' } } }
  }, { pickTextFile: async (maxBytes) => { assert.equal(maxBytes, 65536); return chosen } })
  const [, remote] = await desktop.catalog('bots')
  const session = desktop.botSettings(remote.id)
  assert.equal((await session.google()).configured, true)
  const pages = []
  assert.equal(await session.connectGoogle('', (page) => pages.push(page)), null)
  assert.equal(pages[0].workspace.executionHost, hostId)
  assert.equal(pages[0].tab.browserPageId, 'page')
  assert.equal(pages[0].tab.url, 'https://accounts.google.com')
  const creation = calls.find(({ method }) => method === 'browser.tabCreate')
  assert.equal(creation.params.url, authorizeUrl)
  assert.equal(creation.envelope.executionHost, hostId)
  assert.deepEqual(calls.at(-1).params, { flowId: 'flow', afterRevision: 1 })
  assert(!calls.some(({ method }) => method === 'google.bot.set' || method === 'google.signIn.cancel'))
  assert.equal(await session.connectGoogle('', () => session.cancelGoogle()), null)
  assert.equal(calls.filter(({ method }) => method === 'google.signIn.cancel').length, 1)
  assert.deepEqual(calls.find(({ method }) => method === 'google.signIn.cancel').params, { flowId: 'flow' })
  configured = false
  assert.equal((await session.google()).configured, false)
  assert.equal((await session.connectGoogle('', () => assert.fail('No host app is configured'))).sessionId, 'chat')
  assert.deepEqual(calls.find(({ method }) => method === 'bots.googleSetup.start').params, { botId: 'bot', from: 'add-connector' })
  assert.equal(await session.importGoogle(() => true), false)
  assert(!calls.some(({ method }) => method === 'google.client.import'))
  chosen = '{"fixture":true}'
  assert.equal(await session.importGoogle(() => true), true)
  assert.equal(calls.at(-1).envelope.executionHost, hostId)
  assert.equal(calls.at(-1).method, 'google.client.import')
  assert.equal((await session.google()).configured, true)
})

test('Bot import preserves the chosen computer and only accepts folders returned by its picker', async () => {
  const executionHost = 'runtime:server'
  const bot = { id: 'new-bot', name: 'Imported', folder: 'imported', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'codex', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null }
  const { desktop, calls, reconnect } = desktopStub({
    'bots.import.sources': { sources: [{ app: 'hermes', bots: [{ name: 'Old', agent: 'old', absolutePath: '/home/local/hermes' }] }] },
    'files.browseServerDir': ({ path }) => ({ resolvedPath: path === '~' ? '/home/local' : path, pathFlavor: 'posix',
      entries: path === '/home/local/Downloads' ? [{ name: 'example-export', isDirectory: true }] : [] }),
    'bots.create': { bot }, 'bots.chat.open': { sessionId: 'chat' }
  })
  const [choice] = await desktop.botImportChoices(executionHost)
  const root = await desktop.botImportDirectory(executionHost, '')
  assert.equal(root.detail, '/home/local/Downloads')
  await assert.rejects(desktop.botImportDirectory(executionHost, '/unknown'), /请选择|电脑文件夹/)
  const folder = await desktop.botImportDirectory(executionHost, root.folders[0].id)
  const mascot = desktop.shuffleBotMascot('')
  await assert.rejects(desktop.createBot('', 'Imported', '', 'codex', mascot, '', choice.id), /重新选择/)
  await desktop.createBot(executionHost, 'Imported', '', 'codex', mascot, '', folder.id, 'Example notes')
  const write = calls.find(({ method }) => method === 'bots.create')
  assert.equal(write.envelope.executionHost, executionHost)
  assert.deepEqual(write.params.importFrom, { app: 'export', path: '/home/local/Downloads/example-export',
    name: 'Imported', reply: 'Example notes' })
  reconnect()
  await assert.rejects(desktop.createBot(executionHost, 'Imported', '', 'codex', mascot, '', choice.id), /已变更/)
  assert.equal(calls.filter(({ method }) => method === 'bots.create').length, 1)
})

test('reimport opens the existing Bot on the selected host and only returns a draft', async () => {
  const executionHost = 'runtime:server'
  const bot = { id: 'prior', name: 'Imported', folder: 'imported', folderWorkspaceId: 'home', avatar: null,
    paused: false, agent: 'codex', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: false },
    members: [], slack: null, linear: null, github: null }
  const { desktop, calls, reconnect } = desktopStub({
    'bots.import.sources': { sources: [{ app: 'hermes', bots: [{ name: 'Old', agent: 'old',
      absolutePath: '/home/local/hermes', importedAs: { botId: 'prior', name: 'Imported' } }] }] },
    'bots.list': { botsEnabled: true, hideBotCreatedWorkspaces: false, bots: [bot] }, 'bots.chat.open': { sessionId: 'chat' }
  })
  const [choice] = await desktop.botImportChoices(executionHost)
  assert.equal(choice.enabled, false)
  await assert.rejects(desktop.continueBotImport('', choice.id), /已变更/)
  const result = await desktop.continueBotImport(executionHost, choice.id)
  assert.equal(result.sessionId, 'chat')
  assert.match(result.draft, /Hermes.*Old/)
  assert.deepEqual(calls.at(-1).params, { botId: 'prior' })
  assert(calls.every(({ envelope }) => envelope.executionHost === executionHost))
  assert.deepEqual(calls.map(({ method }) => method), ['bots.import.sources', 'bots.list', 'bots.chat.open'])
  reconnect()
  await assert.rejects(desktop.continueBotImport(executionHost, choice.id), /已变更/)
})

test('Home Bots groups rooms with their desktop and deduplicates a server shared by two relays', () => {
  const bot = { id: 'bot', name: 'Server Bot', folderWorkspaceId: 'home', chatSessionId: 'chat', avatar: null,
    paused: false, agent: 'codex' }
  const group = { id: 'room', name: 'Group', members: [], remoteMembers: [], updatedAt: 200 }
  const answer = (bots) => ({ kind: 'bots', bots, enabled: true, takesCreate: true, waits: {}, needsYou: {} })
  const hosts = [{ id: 'a', name: 'First' }, { id: 'b', name: 'Second' }]
  const read = (id, groups) => ({ readAt: 100, groupsByKey: { [`${id}\nlocal`]: groups }, accessRequests: {}, answers: [
    { key: `${id}\nlocal`, pairedHostId: id, executionHost: 'local', answer: answer([]) },
    { key: `${id}\nruntime:server`, pairedHostId: id, executionHost: 'runtime:server', installationId: 'server-install',
      serverLabel: 'Server', answer: answer([bot]) }
  ] })
  const result = projectHomeBots(hosts, new Map([['a', read('a', [group])], ['b', read('b', [])]]),
    new Map([['a', 'connected'], ['b', 'connected']]), new Map())
  assert.equal(result.rows.length, 2)
  assert.equal(result.rows.find((row) => row.botId === 'bot').executionHost, 'runtime:server')
  const room = result.rows.find((row) => row.groupId === 'room')
  assert.equal(room.hostId, 'a')
  assert.equal(room.executionHost, '')
  assert.deepEqual(result.createHosts.sort(), ['a', 'b'])
})

test('group edits preserve the current room revision and reject a stale update after reconnect', async () => {
  const bot = { id: 'one', name: 'Bot 1', folder: 'one', folderWorkspaceId: 'one', avatar: null, paused: false,
    agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: true },
    members: [], slack: null, linear: null, github: null }
  const remote = { environmentId: 'computer-b', botId: 'one', chatSessionId: 'remote-chat', computer: 'Second Mac',
    joinedAfter: 0, name: 'Remote Helper', avatar: null, agent: 'claude' }
  const room = { id: 'room', name: 'Group', hostId: 'local', revision: 1, folder: 'room', folderWorkspaceId: 'room',
    createdAt: 10, members: [{ botId: 'one', sessionId: 'chat-1' }], replyMode: { kind: 'mentions' }, remoteMembers: [remote] }
  const { desktop, calls, reconnect } = desktopStub({
    'bots.list': { bots: [bot, { ...bot, id: 'two', name: 'Bot 2' }], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'bots.groups.list': { groups: [room] },
    'bots.groups.read': { group: room, messages: [], hasEarlier: false },
    'bots.groups.update': (params) => ({ group: { ...room, name: params.name ?? room.name, revision: params.revision + 1,
      replyMode: params.replyMode ?? room.replyMode } })
  })
  const manager = desktop.botGroups()
  const result = await manager.load()
  assert.equal(result.rooms[0].revision, 1)
  const remoteRows = [{ id: 'remote:computer-b:one', title: 'Remote Helper', detail: 'Second Mac' }]
  assert.deepEqual(result.rooms[0].remoteMembers, remoteRows)
  const edited = await manager.save({ id: 'room', revision: 1, name: 'Updated name', bots: ['one'] })
  assert.deepEqual(edited.remoteMembers, remoteRows)
  assert.deepEqual(calls.at(-1).params, { groupId: 'room', revision: 1, name: 'Updated name', botIds: ['one'] })
  let roomReady
  const ready = new Promise((resolve) => { roomReady = resolve })
  const group = desktop.group('room', '', roomReady, () => {})
  try {
    await ready
    assert.deepEqual(group.mentions('@Remote H', 9), remoteRows)
    const next = bundle.exports.insertGroupMention('@Remote H please check', 9, 'Remote Helper')
    assert.equal(next.draft, '@Remote Helper please check')
    assert.deepEqual(group.mentions(next.draft, next.caret), [])
    assert.equal(group.audience(next.draft), 'Remote Helper')
  } finally { group.dispose() }
  await assert.rejects(manager.reply('room', 2, 'bot', 'two'), /请选择群聊内/)
  const row = await manager.reply('room', 2, 'bot', 'one')
  assert.equal(row.defaultBot, 'one')
  assert.deepEqual(calls.at(-1).params, { groupId: 'room', revision: 2, replyMode: { kind: 'bot', botId: 'one' } })
  reconnect()
  await assert.rejects(manager.reply('room', row.revision, 'all'), /连接已变更/)
  assert.equal(calls.filter(({ method }) => method === 'bots.groups.update').length, 2)
})

test('group prompts respond or cancel only on the owning member and current revision', async () => {
  const bot = (id) => ({ id, name: `Bot ${id}`, folder: id, folderWorkspaceId: id, avatar: null, paused: false,
    agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: true },
    members: [], slack: null, linear: null, github: null })
  const room = { id: 'room', name: 'Group', hostId: 'local', revision: 1, folder: 'room', folderWorkspaceId: 'room',
    createdAt: 10, members: ['one', 'two'].map((botId) => ({ botId, sessionId: `chat-${botId}` })), replyMode: { kind: 'all' } }
  const { desktop, client, calls, setState } = desktopStub({
    'status.get': { capabilities: ['agent-session.prompt-cancel.v1'] },
    'bots.list': { bots: ['one', 'two'].map(bot), botsEnabled: true, hideBotCreatedWorkspaces: false },
    'bots.groups.read': { group: room, messages: [], hasEarlier: false },
    'agentSession.hold': {}, 'agentSession.release': {},
    'agentSession.respondToApproval': { ok: true, value: {} },
    'agentSession.respondToQuestion': { ok: true, value: {} },
    'agentSession.cancel': { ok: true, value: {} }
  })
  const subscribe = client.subscribe
  const listeners = new Map()
  client.subscribe = (method, params, listener, options) => {
    if (method !== 'agentSession.subscribe') return subscribe(method, params, listener, options)
    listeners.set(params.sessionId, listener)
    return () => listeners.delete(params.sessionId)
  }
  let ready, failed, both, snapshot
  const loaded = new Promise((resolve, reject) => { ready = resolve; failed = reject })
  const pending = new Promise((resolve) => { both = resolve })
  const group = desktop.group('room', '', (value) => { snapshot = value; ready(); if (value.prompts.length === 2) both() },
    (message) => { if (message) failed(new Error(message)) })
  const response = { state: 'pending', selectedOptionId: null, resolvedBy: null, resolvedAt: null }
  const publish = (sessionId, body) => listeners.get(sessionId)?.({ type: 'snapshot', sessionId, fence: 7, page: {
    sessionId, epoch: 'epoch', items: [{ itemId: 'prompt', revision: 1, sequence: 1, observedAt: 1, body }],
    submissions: [], removedItemIds: [], hasOlder: false, window: { oldest: null, newest: null, nextCursor: null }
  } })
  try {
    await loaded
    await new Promise(setImmediate)
    assert.deepEqual([...listeners.keys()], ['chat-one', 'chat-two'])
    publish('chat-one', { kind: 'approval', title: 'Confirm', detail: null, options: [{ id: 'yes', label: 'Yes' }], resolution: response })
    publish('chat-two', { kind: 'question', question: 'Which?', options: [{ id: 'a', label: 'A' }], resolution: response })
    await Promise.race([pending, new Promise((resolve) => setTimeout(resolve, 150))])
    assert.deepEqual(snapshot.prompts.map(({ sessionId, prompt }) => [sessionId, prompt.kind]), [['chat-one', 'approval'], ['chat-two', 'question']])
    await assert.rejects(group.approve('chat-two', 'prompt', 1, 'yes'), /已变更/)
    await assert.rejects(group.approve('chat-one', 'prompt', 2, 'yes'), /已变更/)
    await group.approve('chat-one', 'prompt', 1, 'yes')
    const question = snapshot.prompts[1].prompt.questions[0]
    await group.answer('chat-two', 'prompt', 1, [{ questionId: question.id, optionIds: ['a'] }])
    assert.deepEqual(calls.filter(({ method }) => method.startsWith('agentSession.respondTo'))
      .map(({ method, params }) => [method, params.envelope.sessionId, params.optionId]), [
      ['agentSession.respondToApproval', 'chat-one', 'yes'], ['agentSession.respondToQuestion', 'chat-two', 'a']
    ])
    const approval = { kind: 'approval', title: 'New approval', detail: null, options: [{ id: 'yes', label: 'Yes' }], resolution: response }
    listeners.get('chat-one')({ type: 'snapshot', sessionId: 'chat-one', fence: 8, page: {
      sessionId: 'chat-one', epoch: 'new', items: [{ itemId: 'prompt', revision: 2, sequence: 1, observedAt: 1, body: approval }],
      submissions: [], removedItemIds: [], hasOlder: false, window: { oldest: null, newest: null, nextCursor: null }
    } })
    await new Promise((resolve) => setTimeout(resolve, 40))
    assert.equal(snapshot.prompts[0].prompt.canCancel, true)
    await assert.rejects(group.cancelPrompt('chat-one', 'prompt', 1, 'approval'), /已变更/)
    await group.cancelPrompt('chat-one', 'prompt', 2, 'approval')
    assert.equal(calls.at(-1).params.envelope.sessionId, 'chat-one')
    assert.deepEqual(calls.at(-1).params.prompt, { itemId: 'prompt', expectedRevision: 2 })
    setState('disconnected')
    assert.deepEqual(snapshot.prompts, [])
    assert.equal(listeners.size, 0)
    await assert.rejects(group.approve('chat-one', 'prompt', 1, 'yes'), /已变更/)
    await assert.rejects(group.cancelPrompt('chat-one', 'prompt', 2, 'approval'), /已变更/)
    assert.equal(calls.filter(({ method }) => method === 'agentSession.cancel').length, 1)
  } finally { group.dispose() }
  const before = calls.filter(({ method }) => method === 'agentSession.hold').length
  setState('connected')
  let reopen
  const reopened = new Promise((resolve) => { reopen = resolve })
  const next = desktop.group('room', '', reopen, () => {})
  try {
    await reopened
    await new Promise(setImmediate)
    assert.equal(listeners.size, 2)
  } finally { next.dispose() }
  await new Promise(setImmediate)
  assert.equal(listeners.size, 0)
  assert.equal(calls.filter(({ method }) => method === 'agentSession.hold').length, before + 2)
})

test('group posts attribute live member turns, preserve revoked history and stop the right bot', async () => {
  const sessionId = 'member-chat'
  const bot = { id: 'one', name: 'Renamed Bot', folder: 'one', folderWorkspaceId: 'one', avatar: null, paused: false,
    agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: true },
    members: [], slack: null, linear: null, github: null }
  const group = { id: 'room', name: 'Group', hostId: 'local', revision: 1, folder: 'room', folderWorkspaceId: 'room',
    createdAt: 10, members: [{ botId: bot.id, sessionId }], replyMode: { kind: 'all' } }
  const turn = (operationId) => ({ operationId, botId: bot.id, botName: 'Original Bot', sessionId, avatar: null, agent: 'claude' })
  const entry = (itemId, sequence, body, turnItemId = 'run') => ({ itemId, sequence, revision: 1, observedAt: 1,
    turnScope: { kind: 'turn', turnItemId }, body })
  const message = (role, text) => ({ kind: 'message', role, blocks: [{ type: 'text', text }] })
  const old = { ...turn('old'), revoked: true, frozenItems: [entry('archived', 1, message('assistant', 'Archived reply'))] }
  const post = { id: 'post', groupId: group.id, sequence: 1, author: { kind: 'owner' }, text: 'Prompt', createdAt: 11,
    turns: [{ ...turn('operation'), answer: 'Direct answer' }, old] }
  const { desktop, publish, calls, setState } = desktopStub({ 'status.get': { capabilities: [] },
    'bots.list': { bots: [bot], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'bots.groups.read': { group, messages: [post], hasEarlier: false }, 'bots.groups.stop': { results: [{ ok: true }] },
    'agentSession.hold': {}, 'agentSession.release': {} })
  let ready, view
  const loaded = new Promise((resolve) => { ready = resolve })
  const room = desktop.group(group.id, '', (value) => { view = value; ready() }, (message) => { if (message) assert.fail(message) })
  try {
    await loaded
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7, page: { sessionId, epoch: 'group',
      items: [entry('input', 1, message('user', 'Do not repeat the prompt')),
        entry('run', 2, { kind: 'turn', turnId: 'provider', state: 'running', startedAt: 1000 }),
        entry('reply', 3, message('assistant', 'Live reply')), entry('unrelated', 4, message('assistant', 'Unrelated'), 'other')],
      submissions: [{ clientMessageId: 'operation', providerItemId: 'input', dispatchState: 'accepted', fence: 7,
        payloadFingerprint: 'fingerprint', reason: null, submittedAt: 1, resolvedAt: 2 }],
      removedItemIds: [], hasOlder: false, window: { oldest: null, newest: null, nextCursor: null } } })
    await new Promise((resolve) => setTimeout(resolve, 40))
    const [live, retained] = view.messages[0].turns
    assert.deepEqual(live.rows.map(({ text }) => text), ['Live reply'])
    assert.deepEqual(live.foldedAnswer.map(({ text }) => text), ['Direct answer'])
    assert.equal(live.status, '正在工作')
    assert.equal(retained.status, '成员已移除')
    assert.equal(retained.rows[0].text, 'Archived reply')
    assert.equal(room.replyDraft('one', 'follow-up'), '@Renamed Bot follow-up')
    await assert.rejects(room.stop('old'), /已变更/)
    await room.stop('operation')
    assert.deepEqual(calls.at(-1).params, { groupId: 'room', botId: 'one' })
    setState('disconnected')
    await assert.rejects(room.stop('operation'), /已变更/)
    assert.equal(calls.filter(({ method }) => method === 'bots.groups.stop').length, 1)
  } finally { room.dispose() }
})

test('group photos go through the member session and retry an unconfirmed post using its original ID', async () => {
  const room = { id: 'room', name: 'Group', hostId: 'local', revision: 1, folder: 'room', folderWorkspaceId: 'room',
    createdAt: 10, members: [{ botId: 'one', sessionId: 'member-chat' }], replyMode: { kind: 'all' } }
  const path = '/agent-session-attachments/photo.png'
  const image = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lF8AAAAASUVORK5CYII='
  const bytes = Buffer.from(image, 'base64').length
  let released = 0
  let dropReply = true
  const { desktop, calls, client } = desktopStub({
    'status.get': { capabilities: ['bots.group-attachments.v1'] },
    'bots.groups.read': { group: room, messages: [], hasEarlier: false },
    'agentSessionAttachment.uploadStart': { uploadId: 'group-upload' },
    'agentSessionAttachment.uploadAppend': {},
    'agentSessionAttachment.uploadCommit': { path, name: 'photo.png', byteLength: bytes },
    'agentSessionAttachment.read': { isImage: true, mimeType: 'image/png', content: image },
    'bots.groups.send': ({ messageId, groupId, text }) => ({ message: { id: messageId, groupId, text,
      author: { kind: 'owner' }, sequence: 1, createdAt: 11, turns: [], images: [{ path, name: 'photo.png', bytes }] } })
  }, { async serve(method, args) {
    if (method === 'native.media.pick') { assert.equal(args.source, 'library'); return { items: [{ handle: 'photo', byteLength: bytes }] } }
    if (method === 'native.media.name') return { name: 'photo.png' }
    if (method === 'native.media.read') return { base64: image, eof: true }
    if (method === 'native.media.release') { released++; return {} }
    assert.fail(method)
  } })
  const request = client.sendRequest
  client.sendRequest = async (method, params, options) => {
    const reply = await request(method, params, options)
    if (method === 'bots.groups.send' && dropReply) { dropReply = false; throw new Error('reply lost') }
    return reply
  }
  let ready
  let rejectRead
  const first = new Promise((resolve, reject) => { ready = resolve; rejectRead = reject })
  let snapshot
  const group = desktop.group('room', '', (value) => { snapshot = value; ready(value) }, (error) => {
    if (error) rejectRead(new Error(error))
  })
  try {
    assert.equal((await first).canAttach, true)
    const attachment = await group.attach()
    assert.equal(released, 1)
    assert.equal(calls.find(({ method }) => method === 'agentSessionAttachment.uploadStart').params.sessionId, 'member-chat')
    await assert.rejects(group.send('', [attachment.id]), /reply lost/)
    await group.send('', [attachment.id])
    const posts = calls.filter(({ method }) => method === 'bots.groups.send')
    assert.deepEqual(posts[0].params, posts[1].params)
    assert.deepEqual(posts[1].params.images, [path])
    assert.equal(snapshot.messages[0].images[0].path, path)
    assert.equal(await group.readImage(path), `data:image/png;base64,${image}`)
    assert.equal(await group.readImage('/unrelated.png'), '')
  } finally { group.dispose() }
})

test('manual Bot reordering moves a group and a local Bot into their saved sidebar slots', async () => {
  let bot = { id: 'bot', name: 'Bot', sidebarOrder: 3, folder: 'one', folderWorkspaceId: 'one', avatar: null, paused: false,
    agent: 'claude', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: true },
    members: [], slack: null, linear: null, github: null }
  let room = { id: 'room', name: 'Group', sidebarOrder: 8, hostId: 'local', revision: 1, folder: 'room', folderWorkspaceId: 'room',
    createdAt: 10, members: [{ botId: 'bot', sessionId: 'chat' }], replyMode: { kind: 'mentions' } }
  let sortBy = 'manual'
  const { desktop, calls } = desktopStub({
    'bots.list': () => ({ bots: [bot], botSidebarView: { sortBy }, botsEnabled: true, hideBotCreatedWorkspaces: false }),
    'bots.groups.list': () => ({ groups: [room] }),
    'bots.update': ({ updates }) => ({ bot: bot = { ...bot, ...updates } }),
    'bots.groups.reorder': ({ sidebarOrder }) => { room = { ...room, sidebarOrder }; return { ok: true } }
  })
  const manager = desktop.botGroups()
  const { order } = await manager.load()
  assert.deepEqual(order.map(({ id, rank }) => [id, rank]), [['bot:bot', 3], ['group:room', 8]])
  assert.deepEqual((await manager.reorder(order, ['group:room', 'bot:bot'])).order.map(({ id, rank }) => [id, rank]),
    [['group:room', 3], ['bot:bot', 8]])
  await assert.rejects(manager.reorder(order, ['group:room', 'bot:bot']), /排序已变更/)
  assert.equal(calls.filter(({ method }) => method === 'bots.groups.reorder' || method === 'bots.update').length, 2)
  sortBy = 'recent'
  assert.deepEqual((await manager.load()).order, [])
})

test('new Bot uses the selected server’s agents, purpose, avatar and Home Chat', async () => {
  const hostId = 'runtime:server'
  const bot = { id: 'bot', name: 'Build Helper', folder: 'build-helper', folderWorkspaceId: 'home', avatar: 'mascot:D1',
    paused: false, agent: 'codex', notifications: { needsPermission: true, taskComplete: true, couldNotFinish: true },
    members: [], slack: null, linear: null, github: null }
  const { desktop, calls } = desktopStub({
    'mobileRelay.hosts.list': { hosts: [{ hostId, label: 'Server', relay: 'ready', health: 'available' }] },
    'status.get': (_params, envelope) => ({ capabilities: envelope ? ['bots.create.v1', 'bots.templates.v2'] : ['bots.create.v1'] }),
    'bots.list': { bots: [], botsEnabled: true, hideBotCreatedWorkspaces: false },
    'bots.agentChoices': { agents: ['claude', 'codex'], defaultAgent: 'codex' },
    'bots.create': { bot },
    'bots.chat.open': { sessionId: 'home-chat' }
  })
  assert.deepEqual((await desktop.botComputers()).map(({ id }) => id), ['', hostId])
  const serverOptions = await desktop.botAgentOptions(hostId)
  assert.equal(serverOptions.defaultAgent, 'codex')
  const template = serverOptions.templates.find(({ id }) => id === 'pr-review')
  assert(template)
  assert(!(await desktop.botAgentOptions('')).templates.some(({ id }) => id === template.id))
  assert.notEqual(desktop.shuffleBotMascot('D1'), 'D1')
  await assert.rejects(desktop.createBot(hostId, '', '', 'codex', 'D1'), /名称/)
  const opened = await desktop.createBot(hostId, ' Build Helper ', ' Check builds. ', 'codex', 'D1')
  assert.equal(opened.workspace.id, 'folder:home')
  assert.equal(opened.workspace.executionHost, hostId)
  assert.equal(opened.sessionId, 'home-chat')
  const writes = calls.filter(({ method }) => method === 'bots.create' || method === 'bots.chat.open')
  assert.deepEqual(writes.map(({ params }) => params), [
    { name: 'Build Helper', agent: 'codex', seed: { purpose: 'Check builds.' }, avatar: 'mascot:D1' }, { botId: 'bot' }
  ])
  assert(writes.every(({ envelope }) => envelope?.executionHost === hostId))
  await desktop.createBot(hostId, template.name, '', 'codex', template.mascot, template.id)
  const templateWrite = calls.filter(({ method }) => method === 'bots.create').at(-1)
  assert.equal(templateWrite.params.seed.templateId, 'pr-review')
  assert.equal(templateWrite.params.fromTemplate.id, 'pr-review')
  assert(templateWrite.params.fromTemplate.skills.length > 0)
  assert.equal(templateWrite.envelope.executionHost, hostId)
  await assert.rejects(desktop.createBot('', template.name, '', 'codex', template.mascot, template.id), /不支持这个模板/)
  assert.equal(calls.filter(({ method }) => method === 'bots.create').length, 2)
})

test('workspace status choices come from the desktop and writes stay local to that desktop', async () => {
  const { calls, desktop } = desktopStub({ 'ui.get': { ui: { workspaceStatuses: [
    { id: 'queued', label: 'Queued' }
  ] } }, 'worktree.ps': { worktrees: [] }, 'worktree.set': {} })
  assert.deepEqual((await desktop.workspaces()).statuses, [{ id: 'queued', label: 'Queued' }])
  await desktop.setWorkspaceStatus({ id: 'project::topic' }, 'queued')
  assert.deepEqual(calls.at(-1).params, { worktree: 'id:project::topic', workspaceStatus: 'queued' })
  await assert.rejects(desktop.setWorkspaceStatus({ id: 'project::topic', executionHost: 'runtime:example' }, 'queued'), /不支持更改状态/)
  assert.equal(calls.filter(({ method }) => method === 'worktree.set').length, 1)
})

test('workspace mute patches the desktop’s fresh map and preserves other entries', async () => {
  let mutes = { existing: true }
  const { desktop, calls } = desktopStub({
    'ui.get': () => ({ ui: { notificationsMutedByWorktree: mutes } }),
    'ui.set': ({ notificationsMutedByWorktree }) => { mutes = notificationsMutedByWorktree; return {} }
  })
  const row = { id: 'topic', executionHost: 'runtime:server' }
  assert.equal(await desktop.workspaceNotificationMute(row), false)
  mutes = { ...mutes, addedByDesktop: true }
  await desktop.setWorkspaceNotificationMute(row, true)
  assert.deepEqual(mutes, { existing: true, addedByDesktop: true, topic: true })
  assert.equal(calls.at(-1).envelope, undefined)
  await desktop.setWorkspaceNotificationMute(row, false)
  assert.deepEqual(mutes, { existing: true, addedByDesktop: true })
})

test('workspace cards follow host layout, agent activity and property presets', async () => {
  const ui = { groupBy: 'none', worktreeCardProperties: ['pr', 'comment', 'inline-agents', 'ports', 'future-property'] }
  const settings = { compactWorktreeCards: false }
  const now = Date.now()
  const { desktop, calls } = desktopStub({
    'ui.get': () => ({ ui }),
    'settings.get': () => ({ settings }),
    'settings.update': (patch) => { Object.assign(settings, patch); return {} },
    'ui.set': (patch) => { Object.assign(ui, patch); return {} },
    'worktree.ps': { worktrees: [{ worktreeId: 'topic', displayName: 'Topic', branch: 'refs/heads/feature',
      comment: 'Details', linkedPR: { number: 14, state: 'open' }, agents: [
        { paneKey: 'root', parentPaneKey: null, agentType: 'codex', state: 'idle', stateStartedAt: now, prompt: 'Work' },
        { paneKey: 'worker', parentPaneKey: 'root', agentType: 'claude', state: 'idle', stateStartedAt: now, prompt: 'Check' },
        { paneKey: 'worker-2', parentPaneKey: 'root', agentType: 'claude', state: 'idle', stateStartedAt: now,
          prompt: 'Second check', activity: { unread: true } }
      ] }] }
  })
  const card = () => desktop.workspaceSections('', [], [])[0].rows[0].card
  const catalog = await desktop.workspaces()
  assert(!catalog.cardProperties.some(({ id }) => id === 'ports'))
  assert.equal(card().identity, 'feature')
  assert.equal(card().pr, '#14')
  assert.deepEqual(card().marks, ['notes'])
  assert.deepEqual(card().agents.map(({ paneKey, parentKey, childCount }) => [paneKey, parentKey, childCount]), [
    ['root', '', 2], ['', 'root', 2], ['worker', 'root:idle', 0], ['worker-2', 'root:idle', 0]
  ])
  assert.equal(card().agents[0].hiddenUnread, true)
  assert.equal(card().agents[1].hiddenUnread, true)
  await desktop.setWorkspaceView('agentActivityDisplayMode', 'full')
  assert.equal(card().fullAgentList, true)
  await desktop.setWorkspaceView('cardProperty', 'pr')
  assert.equal(card().pr, '')
  assert.deepEqual(calls.at(-1).params.worktreeCardProperties, ['comment', 'inline-agents', 'ports', 'future-property'])
  assert.equal(calls.at(-1).params._worktreeCardModeDefaulted, false)
  await desktop.setWorkspaceView('cardLayout', 'compact')
  assert.equal(calls.at(-2).method, 'settings.update')
  assert.deepEqual(calls.at(-1).params, { worktreeCardProperties: ['status'], _worktreeCardModeDefaulted: true })
  assert.equal(card().identity, '')
  assert.equal(card().agents.length, 0)
  settings.experimentalNewWorktreeCardStyle = true
  const experimental = await desktop.workspaces()
  assert.equal(experimental.cardStyle, 'display')
  assert(!experimental.options.some(({ id }) => id === 'cardLayout'))
  await desktop.setWorkspaceView('cardProperty', 'branch')
  assert.equal(card().identity, 'feature')
})

test('a refused settings update leaves card properties untouched', async () => {
  const { desktop, calls } = desktopStub({ 'worktree.ps': { worktrees: [] }, 'ui.set': {} })
  await desktop.workspaces()
  await assert.rejects(desktop.setWorkspaceView('cardLayout', 'compact'), /settings.update/)
  assert(!calls.some(({ method }) => method === 'ui.set'))
})

test('workspace collapse updates a single section and preserves fresh siblings on older hosts', async () => {
  const modern = desktopStub({ 'worktree.ps': { worktrees: [] }, 'ui.get': { ui: { collapsedGroups: ['other'] } },
    'ui.setCollapsed': ({ collapsed }) => ({ collapsed, applied: true }) })
  await modern.desktop.workspaces()
  assert.deepEqual(await modern.desktop.setWorkspaceCollapsed('bots', true), ['other', 'bots'])
  assert.deepEqual(await modern.desktop.setWorkspaceCollapsed('bots', false), ['other'])
  const writes = modern.calls.filter(({ method }) => method === 'ui.setCollapsed').map(({ params }) => params)
  assert.equal(writes[0].opId.writer, writes[1].opId.writer)
  assert.equal(writes[1].opId.seq, writes[0].opId.seq + 1)
  assert(!modern.calls.some(({ method }) => method === 'ui.set'))
  let groups = ['other']
  const legacy = desktopStub({ 'worktree.ps': { worktrees: [] }, 'ui.get': () => ({ ui: { collapsedGroups: groups } }), 'ui.set': {} })
  await legacy.desktop.workspaces()
  groups = [...groups, 'changed-on-desktop']
  await legacy.desktop.setWorkspaceCollapsed('bots', true)
  assert.deepEqual(legacy.calls.at(-1).params, { collapsedGroups: ['other', 'changed-on-desktop', 'bots'] })
})

test('catalog applies desktop grouping and sort, and saves only the chosen view field', async () => {
  const ui = { groupBy: 'pr-status', sortBy: 'recent', collapsedGroups: ['pr:done'] }
  const { desktop, calls } = desktopStub({
    'ui.get': () => ({ ui }),
    'ui.set': (patch) => { Object.assign(ui, patch); return {} },
    'worktree.ps': { worktrees: [
      { worktreeId: 'old', displayName: 'A', lastActivityAt: 1, linkedPR: { state: 'open' } },
      { worktreeId: 'new', displayName: 'Z', lastActivityAt: 2, sortedByStamps: true, linkedPR: { state: 'open' } },
      { worktreeId: 'merged', displayName: 'Done', linkedPR: { state: 'merged' } },
      { worktreeId: 'pinned', displayName: 'P', isPinned: true }
    ] }
  })
  const { collapsedGroups } = await desktop.workspaces()
  const sections = () => desktop.workspaceSections('', [], [])
  assert.deepEqual(sections().map(({ id, title, rows }) => [id, title, rows.map((row) => row.id)]), [
    ['pinned', 'Pinned', ['pinned']], ['pr:done', 'Done', ['merged']], ['pr:in-review', 'In review', ['new', 'old']]
  ])
  assert.deepEqual(collapsedGroups, ['pr:done'])
  await desktop.setWorkspaceView('sortBy', 'name')
  assert.deepEqual(calls.at(-1).params, { sortBy: 'name' })
  assert.deepEqual(sections().find(({ id }) => id === 'pr:in-review').rows.map(({ id }) => id), ['old', 'new'])
  await assert.rejects(desktop.setWorkspaceView('groupBy', 'invalid'), /无效/)
  assert.equal(calls.filter(({ method }) => method === 'ui.set').length, 1)
})

test('workspace filters narrow the sidebar without losing notification destinations', async () => {
  const { desktop, calls } = desktopStub({
    'ui.get': { ui: { groupBy: 'none', hideSleepingWorkspaces: true, filterRepoIds: ['repo'] } },
    'repo.list': { repos: [{ id: 'repo', path: '/repo', displayName: 'Project' }] },
    'ui.set': {},
    'worktree.ps': { worktrees: [
      { worktreeId: 'main', repoId: 'repo', displayName: 'Main', isMainWorktree: true, hasHostSidebarActivity: false },
      { worktreeId: 'sleeping', repoId: 'repo', displayName: 'Sleeping', hasHostSidebarActivity: false },
      { worktreeId: 'active', repoId: 'repo', displayName: 'Active', hasHostSidebarActivity: true },
      { worktreeId: 'folder:home', repoId: 'room', displayName: 'Folder', workspaceKind: 'folder-workspace' }
    ] }
  })
  const catalog = await desktop.workspaces()
  const listed = () => desktop.workspaceSections('', [], []).flatMap(({ rows }) => rows.map(({ id }) => id))
  assert(catalog.rows.some(({ id }) => id === 'sleeping'))
  assert.deepEqual(new Set(listed()), new Set(['main', 'active', 'folder:home']))
  assert.equal(catalog.filterCount, 2)
  await desktop.setWorkspaceView('alwaysShowDefaultBranchWorkspace', 'off')
  assert.deepEqual(calls.at(-1).params, { alwaysShowDefaultBranchWorkspace: false })
  assert(!listed().includes('main'))
  await desktop.setWorkspaceView('clear', '')
  assert.deepEqual(calls.at(-1).params, { hideSleepingWorkspaces: false, filterRepoIds: [], alwaysShowDefaultBranchWorkspace: true })
  assert(listed().includes('sleeping'))
})

test('nested workspaces preserve host identity, instance guards, and search visibility', async () => {
  const { desktop } = desktopStub({
    'ui.get': { ui: { groupBy: 'none', sortBy: 'name' } },
    'worktree.ps': { worktrees: [
      { worktreeId: 'parent', displayName: 'Local parent', worktreeInstanceId: 'local' },
      { worktreeId: 'parent', displayName: 'Remote parent', hostId: 'runtime:remote', worktreeInstanceId: 'remote' },
      { worktreeId: 'child', displayName: 'Worker', hostId: 'runtime:remote', parentWorktreeId: 'parent',
        worktreeInstanceId: 'child-1', lineageWorktreeInstanceId: 'child-1', parentWorktreeInstanceId: 'remote' },
      { worktreeId: 'stale', displayName: 'Stale', hostId: 'runtime:remote', parentWorktreeId: 'parent',
        worktreeInstanceId: 'stale-1', lineageWorktreeInstanceId: 'stale-1', parentWorktreeInstanceId: 'replaced' }
    ] }
  })
  await desktop.workspaces()
  const rows = (search = '', collapsed = []) => desktop.workspaceSections(search, collapsed, []).flatMap(({ rows }) => rows)
  const byName = new Map(rows().map((row) => [row.name, row]))
  assert.equal(byName.get('Local parent').childCount, 0)
  assert.equal(byName.get('Remote parent').childCount, 1)
  assert.equal(byName.get('Worker').depth, 1)
  assert.equal(byName.get('Stale').depth, 0)
  const key = byName.get('Remote parent').lineageKey
  assert(!rows('', [key]).some(({ id }) => id === 'child'))
  assert.equal(rows('Worker', [key])[0].id, 'child')
})

test('project headers follow the served project group tree, including empty projects', async () => {
  const { desktop } = desktopStub({
    'ui.get': { ui: { groupBy: 'repo' } },
    'worktree.ps': { worktrees: [{ worktreeId: 'child', repoId: 'repo', displayName: 'Work' }] },
    'mobileRelay.projectSections': { catalog: {
      repos: [{ id: 'repo', displayName: 'Checkout', path: '/repo', projectGroupId: 'group' },
        { id: 'empty', displayName: 'Empty', path: '/empty' }],
      projects: [], setups: [], projectOrderBy: 'manual',
      projectGroups: [{ id: 'group', name: 'Group', parentPath: null, parentGroupId: null,
        createdFrom: 'manual', tabOrder: 1, isCollapsed: false, color: null, createdAt: 1, updatedAt: 1 }]
    } }
  })
  await desktop.workspaces()
  const sections = desktop.workspaceSections('', [], [])
  assert(sections.some(({ id, title }) => id === 'project-group:group' && title === 'Group'))
  assert(sections.some(({ id, depth, rows }) => id === 'repo:repo' && depth === 1 && rows[0].id === 'child'))
  assert(sections.some(({ id, rows }) => id === 'repo:empty' && rows.length === 0))
  assert(!desktop.workspaceSections('', ['project-group:group'], []).some(({ id }) => id === 'repo:repo'))
})

test('Git history pages and renamed-file diffs stay on the selected workspace host', async () => {
  const commit = { id: 'abc', parentIds: ['first'], subject: 'Rename file', message: 'Rename file\n\nDetails', author: 'Dev' }
  const { desktop, calls } = desktopStub({
    'git.history': ({ skip }) => ({ items: skip ? [commit, { ...commit, id: 'previous' }] : [commit],
      skip: skip ?? 0, hasMore: !skip }),
    'git.commitCompare': { summary: { parentOid: 'actual-parent', status: 'ready' }, entries: [{ path: 'new.txt', oldPath: 'old.txt' }] },
    'git.remoteCommitUrl': 'https://example.test/commit/abc',
    'git.commitDiff': { kind: 'text', originalContent: 'old', modifiedContent: 'new' }
  })
  const history = desktop.history({ id: 'repo::work', executionHost: 'runtime:example' })
  assert.equal((await history.list(false)).hasMore, true)
  assert.deepEqual((await history.list(true)).rows.map((row) => row.id), ['abc', 'previous'])
  const detail = await history.detail('abc')
  assert.equal(detail.url, 'https://example.test/commit/abc')
  assert.match(await history.diff('abc', detail.parent, detail.files[0]), /\+ new/)
  assert.deepEqual(calls.at(-1).params, { worktree: 'id:repo::work', filePath: 'new.txt', oldPath: 'old.txt',
    commitOid: 'abc', parentOid: 'actual-parent' })
  assert(calls.every(({ envelope }) => envelope.executionHost === 'runtime:example'))
})

test('branch comparison uses the configured upstream and the same merge base for renamed-file diffs', async () => {
  const executionHost = 'runtime:example'
  const workspace = { id: 'repo::feature', executionHost }
  const { desktop, calls } = desktopStub({
    'settings.get': { settings: { sourceControlCompareAgainstUpstream: true } },
    'repo.list': { repos: [{ id: 'repo' }] }, 'worktree.show': { worktree: {} },
    'repo.baseRefDefault': { defaultBaseRef: 'origin/main' },
    'git.branchCompare': ({ baseRef }) => ({ summary: { baseRef, changedFiles: 2, status: 'ready',
      headOid: 'head', baseOid: 'base', mergeBase: 'common', commitsAhead: 2 },
      entries: [{ path: 'z.txt', status: 'modified' }, { path: 'a.txt', oldPath: 'old.txt', status: 'renamed' }] }),
    'git.branchDiff': { kind: 'text', originalContent: 'old', modifiedContent: 'new' }
  })
  const changes = await desktop.branchChanges(workspace, 'origin/feature')
  assert.equal(changes.baseRef, 'origin/feature')
  assert.deepEqual(changes.files.map(({ path }) => path), ['a.txt', 'z.txt'])
  await assert.rejects(desktop.branchDiff(workspace, changes, { path: 'missing.txt' }), /重新加载/)
  assert.match(await desktop.branchDiff(workspace, changes, changes.files[0]), /\+ new/)
  assert.deepEqual(calls.at(-1).params, { worktree: 'id:repo::feature', filePath: 'a.txt', oldPath: 'old.txt',
    compare: { baseRef: 'origin/feature', baseOid: 'base', headOid: 'head', mergeBase: 'common' } })
  assert(calls.every(({ envelope }) => envelope.executionHost === executionHost))
})

test('Git conflict writes recheck the original head and refuse completion when more conflicts may exist', async () => {
  const workspace = { id: 'repo::feature', executionHost: 'runtime:example' }
  const entry = { path: 'notes.md', area: 'unstaged', status: 'modified', conflictKind: 'deleted_by_them', conflictStatus: 'unresolved' }
  let status = { head: 'first', conflictOperation: 'merge', entries: [entry] }
  const { desktop, calls } = desktopStub({ 'git.status': () => status, 'git.resolveConflict': {},
    'git.completeMerge': { success: true } })
  const snapshot = await desktop.git(workspace)
  assert.deepEqual(snapshot.entries[0].resolutions, ['keep_file', 'keep_deletion'])
  status = { ...status, head: 'second' }
  await assert.rejects(desktop.gitConflict(workspace, snapshot, 'keep_file', snapshot.entries[0]), /状态已变更/)
  assert(!calls.some(({ method }) => method === 'git.resolveConflict'))
  status = { ...status, head: 'first' }
  assert.equal(await desktop.gitConflict(workspace, snapshot, 'keep_file', snapshot.entries[0]), '')
  assert.deepEqual(calls.at(-1).params, { worktree: 'id:repo::feature', filePath: 'notes.md', resolution: 'keep_file' })
  status = { ...status, entries: [], didHitLimit: true }
  await assert.rejects(desktop.gitConflict(workspace, snapshot, 'complete'), /无法执行/)
  assert(!calls.some(({ method }) => method === 'git.completeMerge'))
  status = { ...status, didHitLimit: false }
  assert.equal(await desktop.gitConflict(workspace, snapshot, 'complete'), '')
  assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
})

test('Git branch switching rechecks branch occupancy on the selected workspace host', async () => {
  const workspace = { id: 'repo::feature', executionHost: 'runtime:example' }
  let occupied = false
  const { desktop, calls } = desktopStub({ 'git.status': { branch: 'feature', head: 'head', entries: [] },
    'git.localBranches': () => ({ current: 'feature', branches: ['feature', 'topic'], worktreePaths: occupied ? { topic: '/other' } : {} }),
    'git.checkout': { ok: true, branch: 'topic' } })
  const snapshot = await desktop.git(workspace)
  assert.deepEqual((await desktop.localBranches(workspace)).map(({ enabled }) => enabled), [false, true])
  occupied = true
  await assert.rejects(desktop.checkoutBranch(workspace, snapshot, 'topic'), /不可切换/)
  assert(!calls.some(({ method }) => method === 'git.checkout'))
  occupied = false
  await desktop.checkoutBranch(workspace, snapshot, 'topic')
  assert.deepEqual(calls.at(-1).params, { worktree: 'id:repo::feature', branch: 'topic' })
  assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
})

test('bulk Git actions exclude unresolved conflicts and include both sides of a staged rename', async () => {
  const workspace = { id: 'repo::feature', executionHost: 'runtime:example' }
  const entries = [{ path: 'work.txt', status: 'modified', area: 'unstaged' },
    { path: 'unresolved.txt', status: 'modified', area: 'unstaged', conflictStatus: 'unresolved' },
    { path: 'new.txt', oldPath: 'old.txt', status: 'renamed', area: 'staged' }]
  const { desktop, calls } = desktopStub({ 'git.status': { head: 'head', entries }, 'git.bulkStage': {}, 'git.bulkUnstage': {} })
  const snapshot = await desktop.git(workspace)
  await desktop.bulkStage(workspace, snapshot, true)
  assert.deepEqual(calls.at(-1).params.filePaths, ['work.txt'])
  await desktop.bulkStage(workspace, snapshot, false)
  assert.deepEqual(calls.at(-1).params.filePaths, ['new.txt', 'old.txt'])
})

test('single-file discard rechecks the branch and discardable row on the workspace host', async () => {
  const workspace = { id: 'repo::feature', executionHost: 'runtime:example' }
  const file = { path: 'work.txt', status: 'modified', area: 'unstaged' }
  let status = { head: 'one', branch: 'feature', entries: [file] }
  const { desktop, calls } = desktopStub({ 'git.status': () => status, 'git.discard': { ok: true } })
  const snapshot = await desktop.git(workspace)
  assert.equal(snapshot.entries[0].canDiscard, true)
  status = { ...status, entries: [{ ...file, area: 'staged' }] }
  await assert.rejects(desktop.discard(workspace, snapshot, file), /状态已变更/)
  status = { ...status, head: 'two', entries: [file] }
  await assert.rejects(desktop.discard(workspace, snapshot, file), /状态已变更/)
  assert(!calls.some(({ method }) => method === 'git.discard'))
  status = { ...status, head: 'one' }
  assert.equal(await desktop.discard(workspace, snapshot, file), '')
  assert.deepEqual(calls.at(-1).params, { worktree: 'id:repo::feature', filePath: 'work.txt' })
  assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
})

test('new tab options follow desktop capabilities and send the selected terminal shell and browser profile', async () => {
  const workspace = { id: 'repo::feature', executionHost: 'runtime:example' }
  const tab = { id: 'terminal-tab', type: 'terminal', terminal: 'terminal-handle' }
  const { desktop, calls } = desktopStub({
    'status.get': { capabilities: ['agent-session.structured.v1', 'browser.screencast.v1', 'session-tabs.terminal-shell-choices.v1',
      'agent.launch.v2', 'agent.launch.replay-required.v1', 'agent.launch.placement.v1'] },
    'repo.list': { repos: [{ id: 'repo' }] },
    'settings.get': { settings: { defaultTuiAgent: 'codex', nativeChatDefaults: null } },
    'preflight.detectAgents': ['claude', 'codex'],
    'agentSession.agents': { agents: [{ agent: 'codex', capabilities: {} }] },
    'session.tabs.terminalShellChoices': { shells: ['wsl.exe', 'unknown', 'powershell.exe'] },
    'browser.profileList': { profiles: [{ id: 'primary', label: 'Primary' }, { id: 'work', label: 'Work' }] },
    'session.tabs.createTerminal': { tab }, 'browser.tabCreate': { browserPageId: 'page' },
    'agent.launchReplay': { worktreeId: workspace.id, outcome: { kind: 'structured', sessionId: 'new-chat', handle: 'chat-handle' },
      receipt: { mode: 'structured', preferred: 'structured', reason: 'user_default', detail: '' } }
  }, {}, 'paired-host')
  const options = await desktop.newTabOptions(workspace)
  assert.equal(options.agentError, '')
  assert.equal(options.showMode, true)
  assert.equal(options.mode, 'chat')
  assert.deepEqual(options.agents.map(({ id, cliOnly }) => [id, cliOnly]), [['codex', false], ['claude', true]])
  assert.equal(options.markdown, true)
  assert.equal(options.browser, true)
  assert.deepEqual(options.profiles.map(({ id }) => id), ['primary', 'work'])
  assert.deepEqual(options.shells.map(({ id }) => id), ['wsl.exe', 'powershell.exe'])
  assert.equal((await desktop.newAgent(workspace, 'previous', 'codex', true)).target, 'new-chat')
  assert.equal(calls.at(-1).method, 'agent.launchReplay')
  assert.match(calls.at(-1).params.operationId, /^\d{13}-[0-9a-f]{32}$/)
  assert.equal(calls.at(-1).params.nativeChatDefault, true)
  assert.deepEqual(calls.at(-1).params.placement, { afterTabId: 'previous' })
  assert.equal((await desktop.newTerminal(workspace, 'previous', 'wsl.exe')).id, tab.id)
  assert.equal(calls.at(-1).params.shell, 'wsl.exe')
  assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
  assert.equal(await desktop.newBrowser(workspace, 'about:blank', 'work'), 'page')
  assert.deepEqual(calls.at(-1).params, { worktree: 'id:repo::feature', url: 'about:blank', activate: true, profileId: 'work' })
  const floating = await desktop.newTabOptions({ ...workspace, id: 'global-floating-terminal' })
  assert.equal(floating.browser, false)
  assert.equal(floating.markdown, false)
  assert.deepEqual(floating.profiles, [])
})

test('new Markdown notes retry name collisions and open only the file they created', async () => {
  const { desktop, client, calls } = desktopStub({
    'status.get': { capabilities: ['files.mutation-ownership.v1'] },
    'worktree.show': { worktree: { hostId: 'local' } },
    'files.createFile': {}, 'files.open': {}
  })
  const send = client.sendRequest.bind(client)
  client.sendRequest = async (method, params, options) => {
    const reply = await send(method, params, options)
    if (method === 'files.createFile' && params.relativePath === 'untitled.md') {
      return { ok: false, error: { code: 'file_exists', message: 'File already exists' } }
    }
    return reply
  }
  const workspace = { id: 'repo::feature', executionHost: 'runtime:example' }
  assert.equal(await desktop.newMarkdownNote(workspace), 'untitled-2.md')
  assert.deepEqual(calls.slice(-3).map(({ method, params }) => [method, params.relativePath]), [
    ['files.createFile', 'untitled.md'], ['files.createFile', 'untitled-2.md'], ['files.open', 'untitled-2.md']
  ])
  assert.equal(calls.at(-2).params.expectedExecutionHostId, 'local')
  assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
})

test('quick commands preserve repository scope and launch a new terminal on the owning host', async () => {
  const workspace = { id: 'repo::feature', repoId: 'repo', executionHost: 'runtime:example' }
  const command = (id, repoId, appendEnter) => ({ id, label: id, action: 'terminal-command', command: 'pwd', appendEnter,
    scope: repoId ? { type: 'repo', repoId } : { type: 'global' } })
  let rows = [command('local', 'repo', true), command('foreign', 'other', true), command('insert', '', false)]
  const tab = { id: 'created', type: 'terminal', title: 'Shell', terminal: 'terminal-handle', incarnationId: 'terminal-instance' }
  const { desktop, calls, reconnect } = desktopStub({
    'status.get': { capabilities: [] },
    'settings.getTerminalQuickCommands': () => ({ terminalQuickCommands: rows }),
    'settings.updateTerminalQuickCommands': ({ mutation }) => {
      rows = [...rows.filter((row) => row.id !== (mutation.id ?? mutation.command.id)), ...(mutation.command ? [mutation.command] : [])]
      return { terminalQuickCommands: rows }
    },
    'session.tabs.createTerminal': { tab }, 'terminal.send': { send: { accepted: true } }
  })
  assert.equal((await desktop.newTerminal(workspace, '')).id, tab.id)
  assert.equal((await desktop.newAgent(workspace, '', 'codex', false)).target, tab.id)
  const session = desktop.quickCommands(workspace)
  const listed = await session.list()
  assert.deepEqual(listed.map((row) => row.id), ['local', 'insert'])
  await assert.rejects(session.run('foreign', ''), /重新读取/)
  await session.save({ ...listed[0], label: 'Current repo' })
  assert.deepEqual(calls.at(-1).params.mutation.command.scope, { type: 'repo', repoId: 'repo' })
  assert.equal(rows.find((row) => row.id === 'foreign').label, 'foreign')
  assert.equal((await session.run('local', 'previous')).tab.id, tab.id)
  assert.equal(calls.at(-1).params.command, 'pwd')
  assert.equal(calls.at(-1).params.startupCommandDelivery, 'shell-ready')
  assert.equal((await session.run('insert', '')).notice, '')
  assert.equal(calls.at(-1).method, 'terminal.send')
  assert.equal(calls.at(-1).params.enter, false)
  assert.equal(calls.at(-1).params.expectedIncarnationId, tab.incarnationId)
  assert.equal(calls.at(-1).envelope.executionHost, workspace.executionHost)
  reconnect()
  await assert.rejects(session.run('insert', ''), /连接已变更/)
})

test('terminal tabs expose smart keys only for a recognised live agent state', async () => {
  const terminal = { id: 'term', type: 'terminal', terminal: 'handle', title: 'Claude Code' }
  const agentStatus = { agentType: 'claude', state: 'working' }
  const { desktop } = desktopStub({ 'session.tabs.list': { tabs: [
    { ...terminal, agentStatus }, { ...terminal, id: 'shell', title: 'zsh' },
    { ...terminal, id: 'restored', agentStatus: { ...agentStatus, restoredUnconfirmed: true } },
    { ...terminal, id: 'idle', agentStatus: { ...agentStatus, state: 'done' } }
  ] } })
  const [working, shell, restored, idle] = await desktop.tabs({ id: 'repo::feature' })
  assert.deepEqual(working.smartKeys[0].writes, ['\x1b'])
  assert.deepEqual(shell.smartKeys, [])
  assert.deepEqual(restored.smartKeys, [])
  assert.deepEqual(idle.smartKeys.find((key) => key.id.endsWith(':rewind')).writes, ['\x1b', '\x1b'])
})

test('terminal continuation keeps an idle shell and closes only the confirmed agent on its host', async () => {
  const workspace = { id: 'repo::feature', executionHost: 'runtime:example' }
  const tab = { id: 'term', type: 'terminal', terminal: 'handle', incarnationId: 'incarnation',
    agentStatus: { agentType: 'droid', paneKey: 'terminal-pane', providerSession: { id: 'provider-session' } } }
  let foreground = null
  let providerSession = tab.agentStatus.providerSession
  let supported = true
  let drop = false
  const { desktop, calls, reconnect } = desktopStub({
    'status.get': { capabilities: ['session-tabs.continue-terminal-in-chat.v1', 'agent-session.structured.resume-history.v1',
      'agent-session.structured.cli-source.v1'] },
    'session.tabs.list': () => ({ tabs: [{ ...tab, agentStatus: { ...tab.agentStatus, providerSession } }] }),
    'terminal.inspectProcess': () => ({ process: { foregroundProcess: foreground, hasChildProcesses: !!foreground } }),
    'agentSession.createSupport': () => { if (drop) reconnect(); return { supported, reason: 'unsupported' } },
    'terminal.wait': {}, 'session.tabs.close': { closed: true },
    'agentSession.create': { ok: true, value: { sessionId: 'created-chat' } }
  })
  const [source] = await desktop.tabs(workspace)
  assert.equal(await desktop.terminalChatAvailable(workspace, { ...source, cliAgent: 'codex' }), false)
  assert.equal(await desktop.terminalChatAvailable(workspace, source), true)
  const act = () => desktop.continueTerminalChat(workspace, source, () => true)
  assert.equal(await act(), 'created-chat')
  const writes = () => calls.filter(({ method }) => ['session.tabs.close', 'agentSession.create'].includes(method))
  assert.deepEqual(writes().map(({ method }) => method), ['agentSession.create'])
  assert.deepEqual(writes()[0].params.resumeFrom.cliSource, { workspaceId: workspace.id, paneKey: 'terminal-pane' })
  foreground = 'vim'
  await assert.rejects(act(), /vim/)
  foreground = 'droid'
  supported = false
  await assert.rejects(act(), /不支持/)
  supported = true
  providerSession = { id: 'replaced' }
  await assert.rejects(act(), /终端会话已变更/)
  providerSession = tab.agentStatus.providerSession
  drop = true
  await assert.rejects(act(), /变更/)
  assert.equal(writes().length, 1)
  drop = false
  assert.equal(await act(), 'created-chat')
  assert.deepEqual(writes().slice(1).map(({ method }) => method), ['session.tabs.close', 'agentSession.create'])
  assert.deepEqual(writes()[1].params, { worktree: 'id:repo::feature', tabId: 'term', terminal: 'handle', reason: 'user' })
  assert.deepEqual(calls.findLast(({ method }) => method === 'agentSession.createSupport').params.resumeFrom.closingPaneKeys, ['terminal-pane'])
  assert(calls.every(({ envelope }) => envelope?.executionHost === workspace.executionHost))
})

test('task filters reach the provider and Linear board keeps stable grouped task identities', async () => {
  const issue = (id, status, priority) => ({ id, identifier: `DEMO-${id}`, title: `Task ${id}`,
    workspaceId: 'example', url: `https://linear.example/issue/${id}`, state: { type: 'started', name: status, color: '#888' },
    team: { id: 'team', name: 'Engineering', key: 'DEMO' }, labels: [], priority, updatedAt: '2026-10-12T00:00:00Z' })
  const { desktop, calls } = desktopStub({ 'linear.listIssues': [issue('2', 'Review', 4), issue('1', 'Working', 1)],
    'gitlab.listWorkItems': { items: [] } })
  const { rows } = await desktop.tasks('linear', '', '', { filter: 'created', group: 'status', order: 'priority' })
  assert.equal(calls.at(-1).params.filter, 'created')
  assert.deepEqual(rows.map(({ id, groupTitle }) => [id, groupTitle]), [
    ['["example","1"]', 'Working'], ['["example","2"]', 'Review']
  ])
  await desktop.tasks('gitlab', 'repo', 'sample', { filter: 'merged' })
  assert.equal(calls.at(-1).params.state, 'merged')
})

test('Linear filters use the selected workspace and subtask writes keep the parent and project', async () => {
  const issue = (id, teamId) => ({ id, identifier: `DEMO-${id}`, title: `Task ${id}`, workspaceId: 'example',
    url: `https://linear.example/issue/${id}`, team: { id: teamId, name: teamId, key: teamId },
    state: { type: 'started', name: 'Active', color: '#999' }, priority: 0, labels: [], updatedAt: '2026-10-12T00:00:00Z' })
  const parent = { ...issue('parent', 'core'), project: { id: 'project', name: 'Project' },
    subIssues: [{ id: 'child', identifier: 'DEMO-2', title: 'Child', url: 'https://linear.example/issue/child' }] }
  const { desktop, calls } = desktopStub({ 'linear.status': { connected: true, workspaces: [{ id: 'example' }] },
    'linear.listTeams': [{ id: 'core', name: 'Core', key: 'CORE' }], 'linear.listIssues': [parent, issue('unrelated', 'other')],
    'linear.getIssue': ({ id }) => id === 'parent' ? parent : issue(id, 'core'),
    'linear.issueComments': [], 'linear.teamStates': [], 'linear.createIssue': { id: 'new', identifier: 'DEMO-3' } })
  const { selected } = await desktop.linearWorkspaces()
  const [team] = await desktop.linearTeams(selected)
  const { rows: [row] } = await desktop.tasks('linear', '', '', { site: selected, teamIds: [team.id] })
  assert.equal(calls.at(-1).params.workspaceId, 'example')
  const detail = await desktop.taskDetail(row)
  const child = desktop.linearChild(row, detail.children[0].id)
  assert.equal((await desktop.taskDetail(child)).title, 'Task child')
  await desktop.changeTask(row, 'subtask', 'Follow up', '')
  assert.deepEqual(calls.at(-1).params, { workspaceId: 'example', parentIssueId: 'parent', title: 'Follow up', teamId: 'core', projectId: 'project' })
})

test('Jira keeps same-key tasks on the correct site and exposes details read-only', async () => {
  const issue = (siteId) => ({ id: '1', key: 'OPS-1', title: siteId, url: `https://${siteId}.example.test/browse/OPS-1`,
    siteId, siteName: siteId, createdAt: '2026-10-11T00:00:00Z', updatedAt: '2026-10-12T00:00:00Z', labels: [],
    project: { id: 'ops', key: 'OPS', name: 'Operations' }, issueType: { id: 'bug', name: 'Bug' },
    status: { id: 'open', name: 'Open', categoryKey: 'new', categoryName: 'To Do' } })
  const sites = ['first', 'second'].map((id) => ({ id, siteUrl: `https://${id}.example.test`, displayName: id }))
  const { desktop, calls } = desktopStub({ 'jira.status': { connected: true, sites, selectedSiteId: 'all' },
    'jira.listIssues': [issue('first'), issue('second')], 'jira.getIssue': ({ siteId }) => issue(siteId),
    'jira.issueComments': [{ id: 'reply', body: 'Test comment' }] })
  const setup = await desktop.jiraSites()
  assert.equal(setup.selected, 'all')
  const { rows } = await desktop.tasks('jira', '', '', { site: setup.selected, filter: 'reported' })
  assert.deepEqual(calls.at(-1).params, { siteId: 'all', filter: 'reported', limit: 50 })
  assert.notEqual(rows[0].id, rows[1].id)
  const detail = await desktop.taskDetail(rows[1])
  assert.equal(detail.canWrite, false)
  assert.equal(detail.comments[0].detail, 'Test comment')
  assert.deepEqual(calls.find(({ method }) => method === 'jira.getIssue').params, { key: 'OPS-1', siteId: 'second' })
})

test('GitLab todos use the chosen repository and return links in newest-first order', async () => {
  const todo = (id, date) => ({ id, actionName: 'mentioned', targetTitle: `Todo ${id}`, targetType: 'Issue', targetIid: id,
    targetUrl: `https://example.test/group/project/-/issues/${id}`, projectPath: 'group/project', updatedAt: date })
  const { desktop, calls } = desktopStub({ 'gitlab.todos': [todo(1, '2026-09-12'), todo(2, '2026-09-13')] })
  const { rows } = await desktop.tasks('gitlab', 'project', '', { view: 'todos' })
  assert.deepEqual(calls.at(-1).params, { repo: 'id:project' })
  assert.deepEqual(rows.map(({ id, kind }) => [id, kind]), [['gitlab-todo:2', 'link'], ['gitlab-todo:1', 'link']])
})

test('GitLab task actions merge only the verified project and MR', async () => {
  const projectRef = { host: 'gitlab.example', path: 'team/project' }
  const mr = { id: 'mr-7', type: 'mr', number: 7, title: 'Fix example', state: 'opened', labels: [], projectRef,
    branchName: 'topic', baseRefName: 'main', url: 'https://gitlab.example/team/project/-/merge_requests/7' }
  let item = mr
  const { desktop, calls } = desktopStub({ 'gitlab.listWorkItems': { items: [mr] },
    'gitlab.workItemDetails': () => ({ item, body: 'Description',
      comments: [{ id: 1, author: 'reviewer', body: 'Note', path: 'src.ts', line: 3 }],
      files: [{ path: 'src.ts', additions: 1, deletions: 1, diff: '@@ -3 +3 @@\n-old\n+new' }],
      pipeline: { id: 9, status: 'failed', checkStatus: 'failure', webUrl: 'https://gitlab.example/pipeline' },
      pipelineJobs: [{ id: 10, name: 'test', stage: 'test', status: 'success' }] }),
    'gitlab.mergeMR': { ok: true } })
  const { rows: [task] } = await desktop.tasks('gitlab', 'repo', '')
  assert.throws(() => desktop.changeTask(task, 'merge', 'squash', ''), /未确认/)
  const detail = await desktop.taskDetail(task)
  assert.deepEqual(calls.at(-1).params, { repo: 'id:repo', iid: 7, type: 'mr', projectRef, markViewerComments: true })
  assert.equal(detail.review.showMerge, true)
  assert.equal(detail.review.canMerge, true)
  assert.deepEqual(detail.review.jobs, [])
  assert.equal(detail.comments[0].location, 'src.ts:3')
  assert.equal(await desktop.changeTask(task, 'merge', 'squash', ''), '')
  assert.deepEqual(calls.at(-1).params, { repo: 'id:repo', iid: 7, method: 'squash', projectRef })
  item = { ...mr, url: mr.url.replace('team/project', 'team/other') }
  await assert.rejects(desktop.taskDetail(task, true), /仓库不符/)
  assert.throws(() => desktop.changeTask(task, 'merge', 'squash', ''), /未确认/)
  assert.equal(calls.filter(({ method }) => method === 'gitlab.mergeMR').length, 1)
})

test('a task-list PR displays check results and merges against the loaded head', async () => {
  const pr = { id: 'node', type: 'pr', number: 9, title: 'Example', state: 'open', labels: [],
    url: 'https://github.com/team/repo/pull/9' }
  const headSha = 'a'.repeat(40)
  const baseSha = 'b'.repeat(40)
  const { desktop, calls } = desktopStub({
    'github.listWorkItems': { items: [pr] },
    'status.get': { capabilities: ['github.exact-work-item-target.v1'], runtimeId: 'runtime-id', hostDescriptor: { installationId: 'host-id' } },
    'github.workItemDetails': { item: pr, headSha, baseSha, files: [{ path: 'test.txt', status: 'modified' }],
      checks: [{ name: 'CI', status: 'completed', conclusion: 'success' }] },
    'github.mergePR': { ok: true }
  })
  const { rows: [task] } = await desktop.tasks('github', 'repo', '', { preset: 'prs' })
  const detail = await desktop.taskDetail(task)
  assert.equal(detail.review.checkState, 'success')
  assert.equal(detail.review.canMerge, true)
  assert.deepEqual(detail.review.jobs.map(({ title }) => title), ['CI'])
  assert.equal(await desktop.changeTask(task, 'merge', 'squash', ''), '')
  assert.deepEqual(calls.at(-1).params, { repo: 'id:repo', prNumber: 9,
    prRepo: { host: 'github.com', owner: 'team', repo: 'repo' }, expectedHeadSha: headSha, method: 'squash' })
})

test('task pagination keeps the applied provider query while the search field changes', async () => {
  const pull = (number) => ({ id: `pull-${number}`, type: 'pr', number, labels: [], state: 'open',
    title: `Pull ${number}`, url: `https://github.com/team/repo/pull/${number}` })
  const { desktop, calls, reconnect } = desktopStub({
    'github.listWorkItems': ({ page }) => ({ items: page === 1 ? Array.from({ length: 50 }, (_, i) => pull(i + 1)) : [pull(50), pull(51)] })
  })
  const first = await desktop.tasks('github', 'repo', '', { preset: 'review' })
  assert.equal(first.hasMore, true)
  assert.equal(calls.at(-1).params.query, 'review-requested:@me is:pr is:open')
  const second = await desktop.tasks('github', 'repo', 'not yet submitted', { more: true })
  assert.equal(second.rows.length, 51)
  assert.equal(second.hasMore, false)
  assert.equal(calls.at(-1).params.page, 2)
  assert.equal(calls.at(-1).params.query, 'review-requested:@me is:pr is:open')
  await desktop.tasks('github', 'repo', '', { preset: 'review' })
  reconnect()
  await assert.rejects(desktop.tasks('github', 'repo', '', { more: true }), /重新搜索/)
})

test('cross-repository tasks keep their repository and retry a partial failure', async () => {
  const issue = (name) => ({ id: 'issue-23', type: 'issue', number: 23, labels: [], state: 'open', title: name,
    url: `https://github.com/team/${name}/issues/23` })
  let secondAvailable = false
  const { desktop, calls } = desktopStub({ 'github.listWorkItems': ({ repo }) => {
    if (repo === 'id:second' && !secondAvailable) throw new Error('This repository is temporarily unavailable')
    return { items: [issue(repo.slice(3))] }
  } })
  const repositories = ['first', 'second'].map((name) => ({ id: name, title: name }))
  const first = await desktop.tasks('github', '', '', { repositories })
  assert.deepEqual(first.rows.map(({ repoId }) => repoId), ['first'])
  assert.equal(first.hasMore, true)
  assert.match(first.notice, /1 个仓库/)
  secondAvailable = true
  const second = await desktop.tasks('github', '', '', { more: true })
  assert.deepEqual(second.rows.map(({ repoId }) => repoId).sort(), ['first', 'second'])
  assert.notEqual(second.rows[0].id, second.rows[1].id)
  assert.equal(second.hasMore, false)
  assert.equal(calls.at(-1).params.repo, 'id:second')
  assert.equal(calls.at(-1).params.page, 1)
})

test('GitHub project tables keep their project, view, host and field values when filtering', async () => {
  const project = { owner: 'team', ownerType: 'organization', number: 9, title: 'Planning', host: 'github.example.test' }
  const field = { id: 'status', name: 'Status', kind: 'single-select', dataType: 'SINGLE_SELECT',
    options: [{ id: 'ready', name: 'Ready', color: 'GREEN' }] }
  const table = { project: { id: 'project-node' }, selectedView: { id: 'view', name: 'Table', layout: 'TABLE_LAYOUT',
    filter: 'is:open', fields: [field] }, rows: [{ id: 'item', itemType: 'DRAFT_ISSUE', content: { title: 'Draft', body: 'Notes' },
      fieldValuesByFieldId: { status: { kind: 'single-select', optionId: 'ready', name: 'Ready' } } }] }
  const { desktop, calls, reconnect } = desktopStub({
    'github.project.listAccessible': { ok: true, projects: [project] },
    'github.project.listViews': { ok: true, views: [{ id: 'view', layout: 'TABLE_LAYOUT' }, { id: 'board', layout: 'BOARD_LAYOUT' }] },
    'github.project.viewTable': { ok: true, data: table }
  })
  const session = desktop.taskProjects()
  const [selected] = (await session.list()).projects
  assert.deepEqual((await session.views(selected)).map(({ supported }) => supported), [true, false])
  const result = await session.table(selected, 'view', '')
  assert.equal(result.sections[0].rows[0].title, 'Draft')
  assert.match(result.sections[0].rows[0].detail, /Ready/)
  assert.equal(calls.at(-1).params.queryOverride, '')
  assert.equal(calls.at(-1).params.host, project.host)
  assert.equal((await session.detail('item')).body, 'Notes')
  assert.equal((await session.detail('item')).stateAction, '')
  assert.equal(typeof session.field, 'undefined')
  reconnect()
  await assert.rejects(session.detail('item'), /重新加载/)
})

test('GitHub project discussion and confirmed state changes stay on their repository', async () => {
  const project = { owner: 'team', ownerType: 'organization', number: 9, title: 'Planning', host: 'github.example.test' }
  const table = { project: { id: 'project-node' }, selectedView: { id: 'view', layout: 'TABLE_LAYOUT' },
    rows: [{ id: 'item', itemType: 'ISSUE', content: { number: 7, repository: 'team/repo', title: 'Issue', state: 'OPEN' } }] }
  const { desktop, calls, reconnect } = desktopStub({ 'github.project.viewTable': { ok: true, data: table },
    'github.project.workItemDetailsBySlug': { ok: true, details: { comments: [
      { id: 1, body: 'mine', viewerDidAuthor: true }, { id: 2, body: 'other', viewerDidAuthor: false }] } },
    'github.project.updateIssueBySlug': { ok: true }, 'github.project.addIssueCommentBySlug': { ok: true } })
  const session = desktop.taskProjects()
  await session.table(project, 'view')
  const detail = await session.detail('item')
  assert.equal(detail.stateAction, 'closed')
  assert.deepEqual(detail.discussion.map(({ root }) => root.detail), ['mine', 'other'])
  await assert.rejects(session.comment('item', ' '), /请输入/)
  await session.comment('item', ' new ')
  assert.deepEqual(calls.at(-1).params, { owner: 'team', repo: 'repo', host: project.host, number: 7, body: 'new' })
  await assert.rejects(session.state('item', 'open'), /状态已变更/)
  await session.state('item', 'closed')
  assert.deepEqual(calls.at(-1).params, { owner: 'team', repo: 'repo', host: project.host, number: 7, updates: { state: 'closed' } })
  assert.equal((await session.detail('item')).stateAction, 'open')
  await session.state('item', 'open')
  assert.equal(calls.at(-1).params.updates.state, 'open')
  reconnect()
  await assert.rejects(session.state('item', 'closed'), /重新加载/)
})

test('starting work from a GitHub project row resolves the exact repository including its host', async () => {
  const host = 'github.example.test'
  const project = { owner: 'team', ownerType: 'organization', number: 9, title: 'Planning', host }
  const content = { number: 7, repository: 'team/repo', title: 'Issue', url: `https://${host}/team/repo/issues/7` }
  const table = { project: { id: 'project-node' }, selectedView: { id: 'view', layout: 'TABLE_LAYOUT' },
    rows: [{ id: 'item', itemType: 'ISSUE', content }, { id: 'wrong', itemType: 'ISSUE', content: { ...content, url: content.url.replace('/7', '/8') } }] }
  const { desktop, reconnect } = desktopStub({
    'github.project.viewTable': { ok: true, data: table },
    'github.project.workItemDetailsBySlug': { ok: true, details: { comments: [] } },
    'repo.list': { repos: ['enterprise', 'public'].map((id) => ({ id, kind: 'git', path: `/example/${id}`, displayName: id })) },
    'github.repoSlug': ({ repo }) => ({ owner: 'team', repo: 'repo', host: repo === 'id:enterprise' ? host : 'github.com' })
  })
  const session = desktop.taskProjects()
  await session.table(project, 'view')
  assert.equal((await session.detail('item')).canStartWorkspace, true)
  await assert.rejects(session.workspace('wrong'), /没有可用/)
  const workspace = await session.workspace('item')
  assert.equal(workspace.task.url, content.url)
  assert.equal(workspace.task.number, 7)
  assert.deepEqual((await workspace.list()).map(({ title }) => title), ['enterprise'])
  reconnect()
  await assert.rejects(workspace.list(), /重新加载/)
})

test('GitHub project PRs retain discussion and merge against the loaded commit on the selected forge', async () => {
  const host = 'github.example.test'
  const project = { owner: 'team', ownerType: 'organization', number: 9, host }
  const url = `https://${host}/team/repo/pull/7`
  const headSha = 'a'.repeat(40)
  let repoAvailable = false
  const table = { project: { id: 'project-node' }, selectedView: { id: 'view', layout: 'TABLE_LAYOUT' },
    rows: [{ id: 'item', itemType: 'PULL_REQUEST', content: { number: 7, repository: 'team/repo', title: 'PR', url } }] }
  const { desktop, calls } = desktopStub({
    'github.project.viewTable': { ok: true, data: table },
    'github.project.workItemDetailsBySlug': { ok: true, details: { item: { type: 'pr', number: 7, state: 'open', url },
      headSha, comments: [
        { id: 91, author: 'reviewer', body: 'thought', path: 'notes.md', line: 1, threadId: 'thread', isResolved: true },
        { id: 92, author: 'author', body: 'reply', path: 'notes.md', line: 1, threadId: 'thread' }
      ] } },
    'repo.list': () => ({ repos: repoAvailable ? [{ id: 'enterprise', kind: 'git', path: '/example/enterprise', displayName: 'Enterprise' }] : [] }),
    'github.repoSlug': { owner: 'team', repo: 'repo', host },
    'github.mergePR': { ok: true }
  })
  const session = desktop.taskProjects()
  await session.table(project, 'view')
  await assert.rejects(session.merge('item', 'merge'), /核对/)
  const unavailable = await session.detail('item')
  assert.equal(unavailable.showMerge, true)
  assert.equal(unavailable.canMerge, false)
  repoAvailable = true
  const review = await session.detail('item')
  assert.equal(review.canMerge, true)
  assert.equal(review.commentCount, 2)
  assert.equal(review.discussion[0].resolved, true)
  assert.match(review.discussion[0].root.source, /notes.md:1/)
  assert.equal(review.discussion[0].replies[0].detail, 'reply')
  assert.equal(typeof session.reviewComment, 'undefined')
  assert.equal(typeof session.reviewChecks, 'undefined')
  assert.equal(typeof session.file, 'undefined')
  await session.merge('item', 'merge')
  assert.deepEqual(calls.at(-1).params, { repo: 'id:enterprise', prNumber: 7, prRepo: { owner: 'team', repo: 'repo', host },
    method: 'merge', expectedHeadSha: headSha })
  const merged = await session.detail('item')
  assert.equal(merged.showMerge, false)
  assert.equal(merged.stateAction, '')
})

test('review creation rechecks the branch and lookup before writing to the owning host', async () => {
  let head = 'first'
  let lookup = 'not_found'
  const { desktop, calls } = desktopStub({
    'git.status': () => ({ entries: [], branch: 'feature', head }),
    'hostedReview.getCreationEligibility': () => ({ provider: 'gitlab', canCreate: true, reviewLookupOutcome: lookup,
      defaultBaseRef: 'main', title: 'Fix' }),
    'hostedReview.create': { ok: true, number: 9, url: 'https://example.test/merge_requests/9' },
    'worktree.set': {}
  })
  const session = desktop.reviewCreate({ id: 'repo::feature', executionHost: 'runtime:example' })
  const fields = { base: 'main', title: 'Fix', body: '', draft: true, allowPush: false }
  assert.equal((await session.load()).reason, '')
  head = 'changed'
  await assert.rejects(session.save(fields), /分支或提交已变更/)
  head = 'first'
  lookup = 'unavailable'
  await assert.rejects(session.save(fields))
  assert.equal(calls.filter(({ method }) => method === 'hostedReview.create').length, 0)
  lookup = 'not_found'
  assert.match((await session.save(fields)).url, /merge_requests\/9/)
  assert.deepEqual(calls.find(({ method }) => method === 'hostedReview.create').params, {
    repo: 'id:repo', worktree: 'id:repo::feature', provider: 'gitlab', base: 'main', head: 'feature', title: 'Fix', draft: true
  })
  assert(calls.every(({ envelope }) => envelope.executionHost === 'runtime:example'))
})

test('PR merge stays on the routed host, GitHub Enterprise repository and the reviewed head', async () => {
  const prRepo = { owner: 'fork', repo: 'orca', host: 'github.example.test' }
  const headSha = 'c'.repeat(40)
  const pr = { number: 17, title: 'Review', url: 'https://github.example.test/fork/orca/pull/17', prRepo,
    state: 'open', mergeable: 'MERGEABLE', mergeStateStatus: 'CLEAN', checksStatus: 'success', headSha }
  const { desktop, calls, reconnect } = desktopStub({
    'git.status': { branch: 'feature', head: headSha, entries: [] },
    'status.get': { capabilities: [] },
    'hostedReview.forBranch': null,
    'github.prForBranch': pr,
    'github.workItemDetails': { item: { ...pr, id: 'pr-node', type: 'pr' }, body: '', comments: [], headSha },
    'github.prChecks': [],
    'github.mergePR': { ok: true }
  })
  const executionHost = 'runtime:example'
  const review = desktop.pullRequest({ id: 'project::feature', executionHost })
  const snapshot = await review.load()
  assert.equal(snapshot.review.canMerge, true)
  assert.equal(await review.write(snapshot.token, { action: 'merge', method: 'squash' }), '')
  const merge = calls.find((call) => call.method === 'github.mergePR')
  assert.equal(merge.envelope.executionHost, executionHost)
  assert.deepEqual(merge.params.prRepo, prRepo)
  assert.equal(merge.params.expectedHeadSha, headSha)
  reconnect()
  await assert.rejects(review.write(snapshot.token, { action: 'merge', method: 'squash' }), /连接已变更/)
  assert.equal(calls.filter((call) => call.method === 'github.mergePR').length, 1)
})

test('saving a schedule sends only changed fields and fences the captured automation owner', async () => {
  const automation = { id: 'a1', name: 'Daily', prompt: 'Write a local summary', enabled: true, agentId: 'codex',
    projectId: 'p1', workspaceMode: 'new_per_run', workspaceId: null, timezone: 'Asia/Shanghai', rrule: '0 9 * * *',
    dtstart: 1, nextRunAt: 2, baseBranch: null, reuseSession: false, precheck: null, missedRunGraceMinutes: 720 }
  const selector = { kind: 'ssh', targetId: 'remote', targetGeneration: 2 }
  const { desktop, calls } = desktopStub({
    'automation.list': { automations: [automation], items: [{ automationId: automation.id, selector }] },
    'automation.show': { automation },
    'automation.update': { automation }
  })
  const session = desktop.automations()
  assert.equal((await session.list(''))[0].id, automation.id)
  const editor = await session.editor('', automation.id)
  const invalid = { ...editor.draft, rrule: 'garbage' }
  await assert.rejects(editor.save(invalid, () => assert.fail('unexpected setup approval')))
  const result = await editor.save({ ...editor.draft, rrule: '0 10 * * *' }, () => assert.fail('unexpected setup approval'))
  assert.equal(result.id, automation.id)
  const writes = calls.filter((call) => call.method === 'automation.update')
  assert.equal(writes.length, 1)
  assert.deepEqual(writes[0].params, { id: automation.id, expectedOwner: { selector }, updates: { rrule: '0 10 * * *' } })
})

test('Home Automations reads recent runs and sends the displayed owner with the switch update', async () => {
  const automation = { id: 'daily', name: 'Daily', prompt: 'Draft a summary', enabled: true, agentId: 'codex',
    projectId: 'project', workspaceMode: 'new_per_run', workspaceId: null, timezone: 'Asia/Shanghai', rrule: '0 9 * * *',
    dtstart: 1, nextRunAt: 2, baseBranch: null, reuseSession: false, precheck: null, missedRunGraceMinutes: 720 }
  const selector = { kind: 'ssh', targetId: 'remote', targetGeneration: 3 }
  const run = { id: 'run-1', automationId: 'daily', title: 'Daily', status: 'completed', trigger: 'schedule',
    scheduledFor: 10, createdAt: 10, startedAt: 11, dispatchedAt: 11, workspaceId: null, terminalPaneKey: null,
    terminalPtyId: null, error: null, outputSnapshot: null, precheckResult: null, usage: null }
  const { desktop, calls, reconnect } = desktopStub({
    'automation.list': { automations: [automation], items: [{ automationId: automation.id, selector }] },
    'automation.runs': { runs: [run] },
    'automation.update': (params) => ({ automation: { ...automation, enabled: params.updates.enabled } })
  })
  const session = desktop.automations()
  const view = await session.home()
  assert.equal(view.rows[0].enabled, true)
  assert.deepEqual(view.runs.map(({ id, at }) => [id, at]), [['run-1', 11]])
  assert.equal(await session.setHomeEnabled('daily', false), false)
  assert.deepEqual(calls.at(-1).params, { id: 'daily', expectedOwner: { selector }, updates: { enabled: false } })
  reconnect()
  await assert.rejects(session.setHomeEnabled('daily', true), /连接已变更/)
  assert.equal(calls.filter(({ method }) => method === 'automation.update').length, 1)
})

test('workspace creation preserves the selected existing branch and requires the host capability', async () => {
  const { desktop, calls } = desktopStub({
    'repo.list': { repos: [{ id: 'project', kind: 'git', displayName: 'Project', path: '/example/project' }] },
    'repo.searchRefs': { refDetails: [{ refName: 'refs/remotes/origin/feature/foo', localBranchName: 'feature/foo' }] },
    'status.get': { capabilities: ['worktree.open-existing-branch.v2-request.v1'] },
    'worktree.create': { worktree: { id: 'project::created', displayName: 'Review workspace' } }
  })
  const creation = desktop.workspaceCreation()
  const [project] = await creation.list()
  const [branch] = await creation.sources(project.id, 'branch', 'foo')
  assert.equal(branch.enabled, true)
  const request = { project: project.id, type: 'branch', source: branch.id, name: 'Review workspace', note: '',
    branchName: '', reuse: true, agent: '', setup: 'skip' }
  const consent = () => assert.fail('unexpected setup approval')
  await assert.rejects(creation.create({ ...request, source: 'refs/heads/other' }, consent, () => true), /请选择|选择工作区起点/)
  const created = await creation.create(request, consent, () => true)
  assert.equal(created.id, 'project::created')
  const writes = calls.filter((call) => call.method === 'worktree.create')
  assert.equal(writes.length, 1)
  assert.equal(writes[0].params.baseBranch, branch.id)
  assert.equal(writes[0].params.branchNameOverride, 'feature/foo')
  assert.equal(writes[0].params.branchIntent, 'open-existing-v2')
})

test('starting a workspace from a task retains its task identity and only offers its repository', async () => {
  const issue = { type: 'issue', number: 23, labels: [], state: 'open', title: 'Fix issue',
    url: 'https://github.com/team/project/issues/23' }
  const { desktop, calls } = desktopStub({
    'github.listWorkItems': { items: [issue] },
    'status.get': { capabilities: ['github.exact-work-item-target.v1'], runtimeId: 'runtime-id', hostDescriptor: { installationId: 'host-id' } },
    'github.workItemDetails': { item: issue, comments: [], body: '' },
    'repo.list': { repos: ['other', 'project'].map((id) => ({ id, kind: 'git', displayName: id, path: `/example/${id}` })) },
    'worktree.create': { worktree: { id: 'project::created', displayName: 'Issue workspace' } }
  })
  const { rows: [task] } = await desktop.tasks('github', 'project', '')
  assert.throws(() => desktop.taskWorkspace(task), /先确认任务详情/)
  await desktop.taskDetail(task)
  const session = desktop.taskWorkspace(task)
  const projects = await session.list()
  assert.deepEqual(projects.map(({ title }) => title), ['project'])
  const [source] = await session.sources(projects[0].id, 'github', '')
  const form = { project: projects[0].id, source: source.id, type: 'github', name: '', note: '', branchName: '', reuse: false, agent: '', setup: 'skip' }
  await session.create(form, () => assert.fail('unexpected approval'), () => true)
  const write = calls.find(({ method }) => method === 'worktree.create')
  assert.equal(write.params.repo, 'id:project')
  assert.equal(write.params.linkedIssue, issue.number)
  await desktop.tasks('github', 'project', '')
  await assert.rejects(session.create(form, () => assert.fail('unexpected approval'), () => true), /任务已变更/)
})

test('task writes retain the repository identity when GitHub issues share a number', async () => {
  const issue = (repo) => ({ type: 'issue', number: 23, labels: [], state: 'open', title: repo,
    url: `https://git.example.test/team/${repo}/issues/23`, apiHost: 'git.example.test' })
  const one = issue('one')
  const two = issue('two')
  const { desktop, calls } = desktopStub({
    'github.listWorkItems': { items: [one, two] },
    'status.get': { capabilities: ['github.exact-work-item-target.v1'], runtimeId: 'runtime-id', hostDescriptor: { installationId: 'host-id' } },
    'github.workItemDetails': ({ ownerRepo }) => ({ item: ownerRepo?.repo === 'two' ? two : one, comments: [], body: '' }),
    'github.updateIssue': { ok: true }
  })
  const { rows: [first, second] } = await desktop.tasks('github', 'project', '')
  assert.notEqual(first.id, second.id)
  await assert.rejects(async () => desktop.changeTask(second, 'state', 'closed', ''), /未确认任务来源/)
  assert.equal((await desktop.taskDetail(second)).canWrite, true)
  await assert.rejects(async () => desktop.changeTask({ ...second, number: 24 }, 'state', 'closed', ''), /重新从任务列表/)
  assert.equal(await desktop.changeTask(second, 'state', 'closed', ''), '')
  assert.throws(() => desktop.changeTask(second, 'labels', 'review', ''), /无法执行/)
  const writes = calls.filter((call) => call.method === 'github.updateIssue')
  assert.equal(writes.length, 1)
  assert.deepEqual(writes[0].params.updates, { state: 'closed' })
  assert.equal(writes[0].params.ownerRepo.repo, 'two')
  assert.equal(writes[0].params.ownerRepo.host, 'git.example.test')
  assert.deepEqual(writes[0].envelope.expectedRuntimeSource, { sourceId: 'host-id', runtimeId: 'runtime-id' })
})

test('native speech settings persist cleanly and speechRecognizer frames exact 1280/640 byte PCM chunks', async () => {
  const values = new Map()
  const native = { exports: {} }
  const nativePlatform = new Map(platform)
  nativePlatform.set('@ohos.data.relationalStore', {
    SecurityLevel: { S1: 1 },
    getRdbStore: async () => ({
      async executeSql(sql, args) {
        if (args?.length === 2) values.set(args[0], args[1])
        else if (sql.startsWith('DELETE FROM settings')) values.delete(args[0])
      },
      async querySql(_sql, args = []) {
        return { goToFirstRow: () => values.has(args[0]), getString: () => values.get(args[0]), close() {} }
      }
    })
  })
  nativePlatform.set('@ohos.data.preferences', {
    getPreferences: async () => ({ getAll: async () => ({}) })
  })
  nativePlatform.set('@ohos.file.fs', {
    statSync: () => ({ isDirectory: () => true }), listFileSync: () => []
  })
  nativePlatform.set('@ohos.i18n', { System: { getAppPreferredLanguage: () => 'zh-CN', getSystemLanguage: () => 'zh-CN' } })
  runInNewContext(loadRuntime, { setTimeout, clearTimeout })(native, native.exports, (name) => nativePlatform.get(name) ?? {})
  await native.exports.startMobile({ cacheDir: '/sandbox/cache', filesDir: '/sandbox/files' })
  const initial = await native.exports.readSettings()
  assert.equal(initial.dictationEngine, 'auto')
  assert.equal(initial.nativeSpeechAvailable, false)
  await native.exports.saveSetting({}, 'dictationEngine', 'phone')
  assert.equal((await native.exports.readSettings()).dictationEngine, 'phone')
  await native.exports.saveSetting({}, 'dictationEngine', 'computer')
  assert.equal((await native.exports.readSettings()).dictationEngine, 'computer')

  const written = []
  let listener
  let shutdownCount = 0
  let finishCount = 0
  const fakeEngine = {
    setListener: (cb) => { listener = cb },
    startListening: (params) => {
      assert.equal(params.audioInfo.audioType, 'pcm')
      assert.equal(params.audioInfo.sampleRate, 16000)
      assert.equal(params.audioInfo.soundChannel, 1)
      assert.equal(params.audioInfo.sampleBit, 16)
      assert.match(params.sessionId, /^[a-zA-Z0-9_-]+$/)
    },
    writeAudio: (sid, bytes) => {
      assert.ok(bytes.byteLength === 1280 || bytes.byteLength === 640, `unexpected chunk size ${bytes.byteLength}`)
      assert.equal(bytes.buffer.byteLength, bytes.byteLength)
      written.push({ sid, size: bytes.byteLength })
    },
    finish: (sid) => {
      finishCount += 1
      listener.onResult(sid, { isFinal: true, isLast: false, result: '你好' })
      listener.onResult(sid, { isFinal: false, isLast: false, result: '世界' })
      listener.onComplete(sid, 'recognize complete')
    },
    cancel: () => {},
    shutdown: () => { shutdownCount += 1 }
  }
  const speechOut = buildSync({
    entryPoints: [new URL('../mobile-harmony/platform/speech.js', import.meta.url).pathname],
    bundle: true, format: 'cjs', platform: 'node', write: false, external: ['@hms.ai.speechRecognizer', '@ohos.hilog']
  }).outputFiles[0].text
  const speechMod = { exports: {} }
  runInNewContext(`(function(module, exports, require) {${speechOut}\n})`, { setTimeout, clearTimeout, canIUse: () => true })(
    speechMod, speechMod.exports, (name) => name === '@hms.ai.speechRecognizer' ? { createEngine: async () => fakeEngine } : {}
  )
  assert.equal(speechMod.exports.isNativeSpeechAvailable(), true)
  const partials = []
  const session = await speechMod.exports.startNativeSpeechSession({
    id: 'id:with/invalid chars!',
    onPartial: (text) => partials.push(text)
  })
  session.write(new Uint8Array(1000))
  session.write(new Uint8Array(500))
  assert.deepEqual(written.map((item) => item.size), [1280])
  const text = await session.finish()
  assert.equal(text, '你好世界')
  assert.deepEqual(written.map((item) => item.size), [1280, 640])
  assert.equal(finishCount, 1)
  assert.equal(shutdownCount, 1)
  assert.ok(partials.includes('你好世界'))

  // Real-device regression: CoreSpeechKit may emit empty partial & empty final packets after speech.
  let listener2
  const fakeEngine2 = {
    setListener: (cb) => { listener2 = cb },
    startListening: () => {},
    writeAudio: () => {},
    finish: (sid) => {
      listener2.onResult(sid, { isFinal: false, isLast: false, result: '你' })
      listener2.onResult(sid, { isFinal: false, isLast: false, result: '你好' })
      listener2.onResult(sid, { isFinal: false, isLast: false, result: '' })
      listener2.onResult(sid, { isFinal: true, isLast: false, result: '' })
      listener2.onResult(sid, { isFinal: true, isLast: true, result: '' })
      listener2.onComplete(sid, 'recognize complete')
    },
    cancel: () => {},
    shutdown: () => {}
  }
  const speechMod2 = { exports: {} }
  runInNewContext(`(function(module, exports, require) {${speechOut}\n})`, { setTimeout, clearTimeout, canIUse: () => true })(
    speechMod2, speechMod2.exports, (name) => name === '@hms.ai.speechRecognizer' ? { createEngine: async () => fakeEngine2 } : {}
  )
  const partials2 = []
  const session2 = await speechMod2.exports.startNativeSpeechSession({
    id: 'empty-final-regression',
    onPartial: (value) => partials2.push(value)
  })
  assert.equal(await session2.finish(), '你好')
  assert.deepEqual(partials2, ['你', '你好'])
})

test('file explorer uploads stream chunks via upstream uploadStagedFile, resolve clashes, and release handles', async () => {
  const workspace = { id: 'repo::main', executionHost: '' }
  const sent = []
  const released = []
  let failExists = true
  const payload = Buffer.from('hello harmony upload')
  const device = {
    serve: async (verb, params) => {
      if (verb === 'native.media.pick') {
        assert.deepEqual(params, { source: 'files', multiple: true })
        return { items: [{ handle: 'h1', byteLength: payload.length, mime: 'text/plain' }] }
      }
      if (verb === 'native.media.name') return { name: 'note.txt' }
      if (verb === 'native.media.read') {
        const slice = payload.subarray(params.offset, params.offset + params.length)
        return { base64: slice.toString('base64'), eof: params.offset + slice.length >= payload.length }
      }
      if (verb === 'native.media.release') { released.push(params.handle); return { released: true } }
      throw new Error(`unexpected verb ${verb}`)
    }
  }
  const client = {
    getState: () => 'connected',
    getGeneration: () => 1,
    sendRequest: async (method, params) => {
      sent.push({ method, params })
      if (method === 'runtime.status' || method === 'status.get') {
        return { ok: true, result: { capabilities: ['files.upload.staged.v1', 'files.mutation-ownership.v1'] } }
      }
      if (method === 'worktree.show') {
        return { ok: true, result: { worktree: { hostId: 'local' } } }
      }
      if (method === 'files.uploadBegin') {
        if (failExists && params.relativePath === 'docs/note.txt') {
          return { ok: false, error: { message: 'EEXIST: file already exists' } }
        }
        return { ok: true, result: { saveId: 'save-1' } }
      }
      if (method === 'files.pathsExist') {
        return { ok: true, result: params.relativePaths.map((relativePath) => ({ relativePath, exists: relativePath === 'docs/note.txt' })) }
      }
      if (method === 'files.saveChunk') return { ok: true, result: {} }
      if (method === 'files.uploadCommit') return { ok: true, result: {} }
      if (method === 'files.saveAbort') return { ok: true, result: {} }
      return { ok: true, result: {} }
    }
  }
  const ops = openWorkspaceOperations(client, '', device, 'host-a')
  assert.equal(await ops.canUploadFiles(workspace), true)
  const picked = await ops.pickFilesToUpload()
  assert.equal(picked.length, 1)
  assert.equal(picked[0].name, 'note.txt')
  const clash = await ops.uploadPickedFile(workspace, picked[0].id, 'docs', false)
  assert.equal(clash.status, 'clash', clash.message)
  assert.equal(clash.copyName, 'note copy.txt')
  assert.equal(released.length, 0)
  failExists = false
  const progress = []
  const done = await ops.uploadPickedFile(workspace, picked[0].id, 'docs', true, (bytes) => progress.push(bytes))
  assert.equal(done.status, 'uploaded')
  assert.equal(done.path, 'docs/note copy.txt')
  assert.deepEqual(progress, [payload.length])
  assert.deepEqual(released, ['h1'])
  const chunk = sent.find((call) => call.method === 'files.saveChunk')
  assert.equal(chunk.params.contentBase64, payload.toString('base64'))
  const commit = sent.find((call) => call.method === 'files.uploadCommit')
  assert.equal(commit.params.saveId, 'save-1')
})

test('source control builds compacted git tree rows and sends forceWithLease, publish, fetch, and pull', async () => {
  const { gitTreeRows } = bundle.exports
  const entries = [
    { path: 'src/components/a.ts', area: 'unstaged', status: 'modified' },
    { path: 'src/components/b.ts', area: 'staged', status: 'added' },
    { path: 'src/components/a.ts', area: 'staged', status: 'modified' },
    { path: 'README.md', area: 'unstaged', status: 'modified' }
  ]
  const expanded = gitTreeRows(entries, [])
  assert.deepEqual(expanded.map((row) => [row.kind, row.name, row.depth, row.count]), [
    ['folder', 'src/components', 0, 3],
    ['file', 'a.ts', 1, 0],
    ['file', 'a.ts', 1, 0],
    ['file', 'b.ts', 1, 0],
    ['file', 'README.md', 0, 0]
  ])
  const collapsed = gitTreeRows(entries, ['src/components'])
  assert.deepEqual(collapsed.map((row) => [row.kind, row.name, row.collapsed]), [
    ['folder', 'src/components', true],
    ['file', 'README.md', false]
  ])
  const calls = []
  const client = {
    getState: () => 'connected',
    getGeneration: () => 1,
    sendRequest: async (method, params) => {
      calls.push({ method, params })
      if (method === 'git.status') {
        return { ok: true, result: {
          branch: 'feat/test', head: 'abc',
          entries: [{ path: 'README.md', area: 'unstaged', status: 'modified' }],
          upstreamStatus: { hasUpstream: true, upstreamName: 'origin/feat/test', ahead: 1, behind: 1, behindCommitsArePatchEquivalent: true }
        } }
      }
      return { ok: true, result: { success: true } }
    }
  }
  const ops = openWorkspaceOperations(client, '', { serve: async () => ({}) }, 'host-a')
  const workspace = { id: 'repo::main', executionHost: '' }
  const snapshot = await ops.git(workspace)
  assert.equal(snapshot.shouldForcePush, true)
  await ops.syncGit(workspace, 'force-push')
  await ops.syncGit(workspace, 'publish')
  await ops.syncGit(workspace, 'fetch')
  await ops.syncGit(workspace, 'pull')
  await ops.syncGit(workspace, true)
  await ops.syncGit(workspace, false)
  assert.deepEqual(calls.slice(1), [
    { method: 'git.push', params: { worktree: 'id:repo::main', forceWithLease: true } },
    { method: 'git.push', params: { worktree: 'id:repo::main', publish: true } },
    { method: 'git.fetch', params: { worktree: 'id:repo::main' } },
    { method: 'git.pull', params: { worktree: 'id:repo::main' } },
    { method: 'git.push', params: { worktree: 'id:repo::main' } },
    { method: 'git.fastForward', params: { worktree: 'id:repo::main' } }
  ])
})

test('native.media.read reads staged photo bytes asynchronously via readBytes (v1.4.318 contract)', async () => {
  const sample = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x01, 0x02, 0x03, 0x04])
  const files = new Map([['file://media/Photo/1/test.png', sample]])
  const fdMap = new Map()
  let nextFd = 10
  const devPlatform = new Map(platform)
  devPlatform.set('@ohos.file.fs', {
    OpenMode: { READ_ONLY: 0, WRITE_ONLY: 1, CREATE: 2, TRUNC: 4 },
    openSync: (path) => {
      const fd = nextFd++
      if (!files.has(path)) files.set(path, Buffer.alloc(0))
      fdMap.set(fd, path)
      return { fd }
    },
    statSync: (fd) => ({ size: files.get(fdMap.get(fd))?.length ?? 0 }),
    readSync: (fd, buf, opts) => {
      const src = files.get(fdMap.get(fd))
      const slice = src.subarray(opts.offset, opts.offset + buf.byteLength)
      new Uint8Array(buf).set(slice)
      return slice.length
    },
    read: async (fd, buf, opts) => {
      const src = files.get(fdMap.get(fd))
      const slice = src.subarray(opts.offset, opts.offset + buf.byteLength)
      new Uint8Array(buf).set(slice)
      return slice.length
    },
    writeSync: (fd, buf) => {
      const path = fdMap.get(fd)
      files.set(path, Buffer.concat([files.get(path), Buffer.from(buf)]))
      return buf.byteLength
    },
    closeSync: (file) => fdMap.delete(file.fd),
    unlinkSync: (path) => files.delete(path)
  })
  devPlatform.set('@ohos.file.photoAccessHelper', {
    PhotoSelectOptions: class {},
    PhotoViewMIMETypes: { IMAGE_TYPE: 'IMAGE_TYPE' },
    PhotoViewPicker: class { async select() { return { photoUris: ['file://media/Photo/1/test.png'] } } }
  })
  devPlatform.set('@ohos.file.picker', { DocumentSelectOptions: class {}, DocumentViewPicker: class {} })
  devPlatform.set('@ohos.pasteboard', { getSystemPasteboard: () => ({}) })
  devPlatform.set('@ohos.multimedia.image', {})
  devPlatform.set('@ohos.multimedia.audio', {})
  devPlatform.set('@ohos.abilityAccessCtrl', {})
  devPlatform.set('@ohos.file.fileuri', {})
  devPlatform.set('@ohos.net.http', {})
  devPlatform.set('@ohos.vibrator', { startVibration: async () => {} })
  devPlatform.set('@hms.collaboration.systemShare', {})
  const devOut = (await build({
    entryPoints: [new URL('../mobile-harmony/device.js', import.meta.url).pathname],
    bundle: true, format: 'cjs', platform: 'browser', write: false,
    external: ['@ohos.*', '@hms.*'],
    inject: [new URL('../mobile-harmony/platform/globals.js', import.meta.url).pathname],
    nodePaths: [new URL(`../.upstream/${desktopRevision}/mobile/node_modules`, import.meta.url).pathname],
    plugins: [{
      name: 'upstream-alias',
      setup(pluginBuild) {
        const upstream = new URL(`../.upstream/${desktopRevision}/`, import.meta.url).pathname
        const plat = new URL('../mobile-harmony/platform/', import.meta.url).pathname
        pluginBuild.onResolve({ filter: /^\.\/locales-compressed\/.*\.generated$/ }, (args) =>
          ({ path: args.path, namespace: 'orca-empty-locale' }))
        pluginBuild.onLoad({ filter: /.*/, namespace: 'orca-empty-locale' }, () =>
          ({ contents: 'export default ""', loader: 'js' }))
        pluginBuild.onResolve({ filter: /^orca-upstream\// }, (args) =>
          pluginBuild.resolve(upstream + args.path.slice('orca-upstream/'.length), { kind: args.kind, resolveDir: upstream }))
        pluginBuild.onResolve({ filter: /^expo-file-system$/ }, () => ({ path: plat + 'file-system.js' }))
        pluginBuild.onResolve({ filter: /^react-native$/ }, () => ({ path: plat + 'react-native.js' }))
        pluginBuild.onResolve({ filter: /^expo-localization$/ }, () => ({ path: plat + 'localization.js' }))
      }
    }]
  })).outputFiles[0].text
  const devMod = { exports: {} }
  runInNewContext(`(function(module, exports, require) {${devOut}\n})`, { setTimeout, clearTimeout, TextDecoder, TextEncoder, URL })(
    devMod, devMod.exports, (name) => devPlatform.get(name) ?? {}
  )
  const verbs = devMod.exports.createDeviceVerbs({ cacheDir: '/cache' }, { getGeneration: () => 1, getState: () => 'connected' }, () => {})
  const picked = await verbs.serve('native.media.pick', { source: 'library', multiple: false })
  assert.equal(picked.items.length, 1)
  const read = await verbs.serve('native.media.read', { handle: picked.items[0].handle, offset: 0, length: sample.length })
  assert.equal(read.base64, sample.toString('base64'))
  assert.equal(read.eof, true)
  const name = await verbs.serve('native.media.name', { handle: picked.items[0].handle })
  assert.equal(name.name, 'test.png')
  await verbs.serve('native.media.release', { handle: picked.items[0].handle })
  verbs.dispose()
})

test('quote reply helpers format multiline passages and append cleanly to draft', () => {
  const { formatNativeChatQuote, appendNativeChatQuote } = bundle.exports
  assert.equal(formatNativeChatQuote('line 1\n\nline 2\u2028line 3'), '> line 1\n>\n> line 2\n> line 3\n\n')
  assert.equal(appendNativeChatQuote('', '> hi\n\n'), '> hi\n\n')
  assert.equal(appendNativeChatQuote('my note   ', '> hi\n\n'), 'my note\n\n> hi\n\n')
})

test('structured chat detects usageLimitReached cut, probes canSwitchAccount, and continues with upstream message', async () => {
  const sessionId = '00000000-0000-4000-8000-000000000099'
  const epoch = 'epoch-ul-1'
  const now = Date.now()
  const resetsAt = now - 60_000
  const turn = (itemId, sequence, body, turnScope = undefined) => ({
    itemId, sequence, revision: 1, observedAt: sequence, producer: { kind: 'root' }, ...(turnScope ? { turnScope } : {}), body
  })
  const { desktop, calls, publish } = desktopStub({
    'agentSession.hold': {}, 'agentSession.release': {},
    'status.get': { capabilities: ['agent-session.send-usage-limit-continuation.v1'] },
    'agentSession.options': { canSwitchAccount: true },
    'agentSession.send': ({ envelope }) => ({ ok: true, value: { clientMessageId: envelope.clientOperationId, submission: { dispatchState: 'dispatched' } } })
  })
  const views = []
  const chat = desktop.chat({ id: 'workspace' }, { sessionId, agent: 'codex' }, (view) => views.push(view), assert.fail)
  const tick = () => new Promise((resolve) => setTimeout(resolve, 40))
  try {
    await new Promise(setImmediate)
    publish('agentSession.subscribe', { type: 'snapshot', sessionId, fence: 7, page: { sessionId, epoch, items: [
      turn('turn-1', 1, { kind: 'turn', turnId: 't1', state: 'completed', outcome: 'failure', completedAt: now - 120_000 }),
      turn('notice-1', 2, {
        kind: 'status', text: 'Usage limit reached',
        failure: { kind: 'usageLimitReached', usageLimit: { resetsAt } }
      }, { kind: 'turn', turnItemId: 'turn-1' })
    ], submissions: [], removedItemIds: [], window: { oldest: { epoch, sequence: 1 }, newest: { epoch, sequence: 2 }, nextCursor: null }, hasOlder: false } })
    await tick()
    await tick()
    const limit = views.at(-1)?.usageLimit
    assert.ok(limit, `expected usageLimit on snapshot, got ${JSON.stringify(limit)}`)
    assert.equal(limit.turnItemId, 'turn-1')
    assert.equal(limit.resetsAt, resetsAt)
    assert.equal(limit.canSwitchAccount, true)
    await chat.continueUsageLimit('turn-1')
    const sent = calls.find(({ method }) => method === 'agentSession.send')
    assert.ok(sent, 'expected agentSession.send call')
    assert.match(sent.params.body.blocks[0].text, /Continue where you left off/)
    assert.equal(sent.params.usageLimitContinuationOfTurnItemId, 'turn-1')
  } finally { chat.dispose() }
})
