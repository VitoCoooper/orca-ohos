import { automationCreateWrite, automationDeleteWrite, automationListRead, automationShowRead,
  automationRunWrite, automationRunsRead, automationUpdateWrite } from 'orca-upstream/mobile/src/automations/automation-operations'
import { automationCreateParams, automationDraftChanged, automationUpdateParams, newAutomationDraft,
  validateAutomationDraft } from 'orca-upstream/mobile/src/automations/automation-draft'
import { automationSetupKey, loadAutomationAgents, loadAutomationTargets,
  workspaceMatchesSetup } from 'orca-upstream/mobile/src/automations/automation-target-inventory'
import { prepareAutomationSetup } from 'orca-upstream/mobile/src/automations/automation-setup-preparation'
import { persistSetupHookTrustApproval } from 'orca-upstream/mobile/src/new-workspace/creation/setup-hook-trust'
import { AUTOMATION_CREATE_IDEMPOTENCY_RUNTIME_CAPABILITY } from 'orca-upstream/src/shared/automations/automation-runtime-capabilities'
import { toAutomationOwnerPrecondition } from 'orca-upstream/src/shared/automations/ownership/automation-owner-precondition'
import { relayHostsListRead } from 'orca-upstream/mobile/src/worktree/execution-hosts/server-workspace-operations'
import { scopeRpcClientToExecutionHost } from 'orca-upstream/mobile/src/worktree/execution-hosts/execution-host-scoped-rpc-client'
import { decodeHostStatusReply, readHostStatusReply } from 'orca-upstream/mobile/src/query/host-status-query'
import { isRpcDeliveryUnknown } from 'orca-upstream/mobile/src/transport/rpc/rpc-delivery-ambiguity'
import { isLogicalClientCutoverError } from 'orca-upstream/mobile/src/transport/connection/logical-client-cutover-error'
import { randomUUID } from './platform/crypto.js'

import { automationScheduleText } from 'orca-upstream/mobile/src/automations/automation-schedule-label'
import { automationOrphanIssueText } from 'orca-upstream/mobile/src/automations/automation-orphan-issue-copy'
import { automationRunErrorText, automationRunStatusLabel } from 'orca-upstream/mobile/src/automations/automation-run-presentation'
import { compareAutomationRunsNewestFirst } from 'orca-upstream/src/shared/automations/history/automation-run-cursor'
import { getRuntimePathBasename } from 'orca-upstream/src/shared/file-access/cross-platform-path'
import { translate } from 'orca-upstream/mobile/src/i18n/mobile-i18n'

const options = { failWhenDisconnected: true, timeoutMs: 30000 }
const unknownCreate = '还无法确认自动化是否创建成功，请查阅列表。'
const refusedCreate = new Set(['forbidden', 'method_not_found', 'method_not_supported', 'invalid_argument',
  'automation_destination_invalid', 'selector_not_found', 'selector_ambiguous'])
const read = async (operation, client, params, requestOptions) =>
  operation.interpret(await operation.request(client, params, requestOptions))
const draftFor = (saved) => ({ ...newAutomationDraft(saved), agentId: saved?.agentId ?? '', enabled: saved?.enabled ?? true })
const ownerKey = (host, id) => JSON.stringify([host, id])
const lostAnswer = (error) => isRpcDeliveryUnknown(error) || isLogicalClientCutoverError(error)

export function openAutomations(client) {
  let servers = new Set()
  const owners = new Map()
  const pending = new Map()
  function portFor(host) {
    if (!host) return client
    if (!servers.has(host)) throw new Error('此远程主机已不可用，请刷新。')
    return scopeRpcClientToExecutionHost(client, host)
  }
  function owned(host, id) {
    const expectedOwner = owners.get(ownerKey(host, id))
    if (!expectedOwner) throw new Error('请刷新自动化列表。')
    return { id, expectedOwner }
  }
  async function listRows(host, port) {
    const rows = await read(automationListRead, port, {}, options)
    for (const { automation, item } of rows) {
      owners.set(ownerKey(host, automation.id), toAutomationOwnerPrecondition(item.selector))
    }
    return rows
  }
  async function reconcile(host, port, attempt) {
    const rows = await listRows(host, port).catch(() => [])
    const recorded = attempt.params.creationKey && rows.find(({ automation }) => automation.creationKey === attempt.params.creationKey)
    if (!recorded) return ''
    if (pending.get(host) === attempt) pending.delete(host)
    return recorded.automation.id
  }
  let homeGeneration
  return {
    async home() {
      const generation = client.getGeneration()
      const [rows, history] = await Promise.all([
        listRows('', client),
        read(automationRunsRead, client, { limit: 5, preview: true }, options).catch(() => null)
      ])
      if (client.getState() !== 'connected' || generation !== client.getGeneration()) throw new Error('连接已变更，请刷新。')
      homeGeneration = generation
      return {
        rows: rows.map(({ automation, item }) => ({ id: automation.id, title: automation.name,
          detail: item.selector.kind === 'orphan' ? automationOrphanIssueText(item.selector.issue, translate) :
            [automationScheduleText(automation, translate, 'zh-CN'),
              automation.runContext && getRuntimePathBasename(automation.runContext.path)].filter(Boolean).join(' · '),
          enabled: automation.enabled })),
        runs: (history?.runs ?? []).sort(compareAutomationRunsNewestFirst).slice(0, 5).map((run) => ({
          id: run.id, title: run.title,
          detail: [automationRunStatusLabel(run.status, translate), automationRunErrorText(run, translate)].filter(Boolean).join(' · '),
          at: run.startedAt ?? run.scheduledFor, status: run.status
        })),
        runsUnavailable: !history
      }
    },
    async setHomeEnabled(id, enabled) {
      const beforeSend = () => {
        if (client.getState() !== 'connected' || homeGeneration !== client.getGeneration()) {
          throw new Error('连接已变更，请刷新。')
        }
      }
      beforeSend()
      const result = await read(automationUpdateWrite, client, { ...owned('', id), updates: { enabled } }, { ...options, beforeSend })
      return result.automation.enabled
    },
    async hosts() {
      const result = await read(relayHostsListRead, client, {}).catch(() => null)
      const ready = result?.accepted ? result.value.filter((host) => host.relay === 'ready' && !host.stoppedOnDesktop) : []
      servers = new Set(ready.map(({ hostId }) => hostId))
      return [{ id: '', title: '已配对电脑', detail: '' }, ...ready.map(({ hostId, label }) => ({ id: hostId, title: label, detail: '' }))]
    },
    async list(host) {
      const port = portFor(host)
      const rows = await listRows(host, port)
      const attempt = pending.get(host)
      if (attempt?.params.creationKey && rows.some(({ automation }) => automation.creationKey === attempt.params.creationKey)) pending.delete(host)
      return rows.map(({ automation }) => ({ id: automation.id, title: automation.name,
        detail: [automation.enabled ? '已启用' : '已暂停', automation.agentId, automation.rrule].filter(Boolean).join(' · '),
        enabled: automation.enabled }))
    },
    async runs(host, id) {
      const { expectedOwner } = owned(host, id)
      const { runs } = await read(automationRunsRead, portFor(host), { automationId: id, expectedOwner, limit: 50, preview: true }, options)
      return runs.map((run) => ({ id: run.id, title: run.title, detail: [run.status, run.error, run.outputSnapshot?.content].filter(Boolean).join('\n') }))
    },
    async run(host, id) { await read(automationRunWrite, portFor(host), owned(host, id), options) },
    async remove(host, id) {
      const result = await read(automationDeleteWrite, portFor(host), owned(host, id), options)
      if (!result.removed) throw new Error('桌面未移除此自动化。')
      owners.delete(ownerKey(host, id))
    },
    async editor(host, id) {
      const port = portFor(host)
      const expected = id ? owned(host, id) : null
      const generation = port.getGeneration?.()
      let inventoryError = ''
      const [saved, targets] = await Promise.all([
        expected ? read(automationShowRead, port, expected, options).then(({ automation }) => automation) : null,
        loadAutomationTargets(port, 1000).catch((error) => {
          inventoryError = error.message || '无法读取目标工作区。'
          return { setups: [], workspaces: [], sshTargets: [] }
        })
      ])
      let disposed = false
      const current = () => !disposed && port.getState() === 'connected' && generation === port.getGeneration?.()
      const beforeSend = () => { if (!current()) throw new Error('连接已变更，请重新打开自动化。') }
      beforeSend()
      const original = draftFor(saved)
      const existingAttempt = !id ? pending.get(host) : null
      const setupFor = (setupId) => targets.setups.find((row) => automationSetupKey(row) === setupId)
      return {
        draft: { ...existingAttempt?.draft ?? original },
        pending: !!existingAttempt,
        inventoryError,
        setups: targets.setups.map((row) => ({ id: automationSetupKey(row), title: row.label, detail: row.hostId, folder: row.kind === 'folder' })),
        workspaces(setupId) {
          const setup = setupFor(setupId)
          return setup ? targets.workspaces.filter((row) => workspaceMatchesSetup(row, setup)).map((row) =>
            ({ id: row.worktreeId, title: row.displayName, detail: '' })) : []
        },
        async agents(setupId, workspaceId) {
          beforeSend()
          const setup = setupFor(setupId)
          if (!setup) return []
          const choices = await loadAutomationAgents(port, setup, workspaceId || undefined)
          beforeSend()
          return choices.map(({ agent, label }) => ({ id: agent, title: label, detail: '' }))
        },
        changed(draft) { return automationDraftChanged(original, draft) },
        dispose() { disposed = true },
        async save(draft, consent) {
          beforeSend()
          let attempt = !id ? pending.get(host) : null
          const first = !attempt
          if (attempt) {
            const found = await reconcile(host, port, attempt)
            if (found) return { id: found, notice: '', pending: false }
            if (!attempt.params.creationKey) return { id: '', notice: unknownCreate, pending: true }
          }
          const status = !id ? decodeHostStatusReply(await readHostStatusReply(port))?.status : null
          const runtimeId = status?.runtimeId
          if (attempt && (!status?.capabilities?.includes(AUTOMATION_CREATE_IDEMPOTENCY_RUNTIME_CAPABILITY) ||
            (attempt.runtimeId ? runtimeId !== attempt.runtimeId : generation !== attempt.generation))) {
            return { id: '', notice: unknownCreate, pending: true }
          }
          beforeSend()
          if (!attempt) {
            const invalid = validateAutomationDraft(draft, 2, saved ?? undefined)
            if (invalid) throw new Error(invalid)
            const prepared = await prepareAutomationSetup({ client: port, executionHost: host || undefined, draft,
              original: saved ? original : undefined, targets, current,
              confirm: async (prompt, trust, repos) => {
                const choice = await consent({ repo: prompt.repoName, script: prompt.scriptContent, versionOnly: prompt.versionOnly || !!host })
                if (!current()) return null
                if (choice === 'run' && !host) {
                  await persistSetupHookTrustApproval({ client: port, trust, repos, repoId: prompt.repoId,
                    contentHash: prompt.contentHash, alwaysTrust: !prompt.versionOnly })
                }
                return choice === 'run' || choice === 'skip' ? choice : null
              }
            })
            if (!prepared) return { id: '', notice: '', pending: false }
            beforeSend()
            if (saved) {
              const params = automationUpdateParams(id, prepared, original, targets)
              if (draft.enabled !== saved.enabled) params.updates.enabled = draft.enabled
              if (Object.keys(params.updates).length) await read(automationUpdateWrite, port, { ...params, ...expected }, { ...options, beforeSend })
              return { id, notice: '', pending: false }
            }
            const key = status?.capabilities?.includes(AUTOMATION_CREATE_IDEMPOTENCY_RUNTIME_CAPABILITY) ? randomUUID() : undefined
            attempt = { params: { ...automationCreateParams(prepared, targets, key), enabled: draft.enabled }, draft: { ...draft }, generation, runtimeId }
            pending.set(host, attempt)
          }
          let reply
          try {
            reply = await automationCreateWrite.request(port, attempt.params, { ...options, beforeSend })
          } catch (error) {
            if (first && !lostAnswer(error)) { pending.delete(host); throw error }
            const found = await reconcile(host, port, attempt)
            return { id: found, notice: found ? '' : unknownCreate, pending: !found }
          }
          if (first && !reply.ok && refusedCreate.has(reply.error.code)) {
            pending.delete(host)
            throw new Error(reply.error.message || '桌面没有接受创建请求。')
          }
          try {
            const result = automationCreateWrite.interpret(reply)
            pending.delete(host)
            return { id: result.automation.id, notice: '', pending: false }
          } catch {
            const found = await reconcile(host, port, attempt)
            return { id: found, notice: found ? '' : unknownCreate, pending: !found }
          }
        }
      }
    }
  }
}
