import { callAgentSession } from 'orca-upstream/mobile/src/session/native-chat/agent-session/mobile-structured-agent-session-rpc'
import { agentPickerEntryOptions, agentPickerModels } from 'orca-upstream/src/shared/agent-launch/picker/agent-launch-picker-catalog'
import { keptSetupCatalog } from 'orca-upstream/src/shared/agent-launch/picker/agent-launch-kept-setup-catalog'
import { parseStructuredLaunchSeedOptions } from 'orca-upstream/src/shared/native-chat/input/session-options/native-chat-session-option-defaults'
import { botHomeWorktreeId } from 'orca-upstream/mobile/src/bots/host-bots-read'
import { isTuiAgent } from 'orca-upstream/src/shared/agent-launch/catalog/tui-agent-config'

export async function loadBotModelChoices(client, bot) {
  const { agent, launch } = bot
  if (!isTuiAgent(agent)) return { models: [], model: '', effort: '', efforts: [] }
  const worktree = `id:${botHomeWorktreeId(bot)}`
  const read = (waitForListing) => callAgentSession(client, 'agentSession.modelCatalog',
    { agent, worktree, ...(waitForListing ? { waitForListing } : {}) }, 35000, { failWhenDisconnected: true })
  const [initial, support] = await Promise.all([read(false),
    callAgentSession(client, 'agentSession.createSupport', { agent, worktree }, 5000, { failWhenDisconnected: true }).catch(() => null)])
  let catalog = initial
  for (let wait = 0; catalog?.listingInProgress && wait < 3; wait += 1) catalog = await read(true)
  if (!Array.isArray(catalog?.models)) throw new Error('桌面未返回模型列表。')
  const entry = { agent, catalog: keptSetupCatalog(agent, catalog), defaultSurface: 'chat', coherentCatalog: true, terminal: {} }
  const listed = agentPickerModels(entry, 'chat')
  const seed = parseStructuredLaunchSeedOptions(support?.seedOptions)
  const model = launch?.model ?? seed?.model ?? listed.find((row) => row.isDefault)?.id
  const effort = agentPickerEntryOptions(entry, model, 'chat').find((row) => row.id === 'effort' && row.kind.type === 'select')?.kind
  return { model: model ?? '',
    models: listed.filter((row) => !row.hidden || row.id === model).map((row) => ({ id: row.id, title: row.label, detail: row.description ?? '' })),
    effort: launch?.options?.effort ?? (!launch?.model ? seed?.effort : undefined) ?? effort?.defaultValue ?? '',
    efforts: (effort?.choices ?? []).map((row) => ({ id: row.value, title: row.label, detail: '' })) }
}
