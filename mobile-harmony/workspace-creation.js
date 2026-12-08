import { createBlankWorkspace } from 'orca-upstream/mobile/src/new-workspace/creation/blank-workspace-create'
import { composerSetupHooksCreateSource, createWorkspaceFromComposerSource } from 'orca-upstream/mobile/src/new-workspace/creation/source-workspace-create'
import { readNewWorktreeRuntimeCapabilities } from 'orca-upstream/mobile/src/new-workspace/creation/worktree-create-capability'
import { resolveComposerHostedItemBase, toComposerBaseState } from 'orca-upstream/mobile/src/new-workspace/source-selection/composer-source-base-resolve'
import { searchBranches, searchGitHubItems, searchGitLabItems, searchJiraIssues,
  searchLinearIssues } from 'orca-upstream/mobile/src/new-workspace/source-selection/smart-source-search-requests'
import { resolveComposerBranchSelection } from 'orca-upstream/mobile/src/new-workspace/source-selection/mobile-composer-branch-selection'
import { resolveComposerBranchReuse } from 'orca-upstream/src/shared/new-workspace/composer-branch-selection'
import { approvedCreateSetup, persistSetupHookTrustApproval, resolveCreateSetupApproval } from 'orca-upstream/mobile/src/new-workspace/creation/setup-hook-trust'
import { runReviewedCreatedSetup } from 'orca-upstream/mobile/src/new-workspace/creation/created-worktree-setup-review'
import { newWorkspaceUiStateRead } from 'orca-upstream/mobile/src/new-workspace/creation/runtime/new-workspace-operations'
import { sshRepoConnectRun, sshRepoStateRead, remoteAgentDetectionRead } from 'orca-upstream/mobile/src/new-workspace/creation/mobile-workspace-source-operations'
import { getNewWorkspaceDialogEligibleRepos } from 'orca-upstream/src/shared/new-workspace/new-workspace-dialog-repo'
import { pickerRepos } from 'orca-upstream/src/shared/project/catalog/hidden-projects'
import { suggestCreatureNameForPaths } from 'orca-upstream/src/shared/worktree/naming/worktree-name-suggestion'
import { getRepoMainWorktreeId } from 'orca-upstream/src/shared/worktree/id'
import { listHostRepos, listServerRepos } from 'orca-upstream/mobile/src/worktree/repositories/server-repos'
import { relayHostsListRead } from 'orca-upstream/mobile/src/worktree/execution-hosts/server-workspace-operations'
import { scopeRpcClientToExecutionHost } from 'orca-upstream/mobile/src/worktree/execution-hosts/execution-host-scoped-rpc-client'
import { preflightDetectAgentsRead } from 'orca-upstream/mobile/src/session/agent-launch/mobile-agent-detection-operations'
import { newTabSettingsRead } from 'orca-upstream/mobile/src/session/agent-launch/mobile-new-tab-settings-operations'
import { buildMobileNewTabAgentOptions } from 'orca-upstream/mobile/src/session/agent-launch/mobile-new-tab-agent-options'
import { isRpcDeliveryUnknown } from 'orca-upstream/mobile/src/transport/rpc/rpc-delivery-ambiguity'
import { isLogicalClientCutoverError } from 'orca-upstream/mobile/src/transport/connection/logical-client-cutover-error'
import { isTuiAgent } from 'orca-upstream/src/shared/agent-launch/catalog/tui-agent-config'
import { EMPTY_ORCA_HOOK_CONTENT_HASH } from 'orca-upstream/src/shared/hashing/orca-hook-content-hash'
import { isOrcaHookRepoTrusted } from 'orca-upstream/src/shared/workspace-setup/hooks/orca-hook-trust-entries'

const read = async (operation, client, params, options) => operation.interpret(await operation.request(client, params, options))

export function openWorkspaceCreation(client, task) {
  const projects = new Map()
  let allRepos = []
  let generation = client.getGeneration?.()
  let disposed = false
  let writing = false
  let uncertain = false
  let inspected
  function current() {
    return !disposed && client.getState() === 'connected' && generation === client.getGeneration?.()
  }
  function selected(key) {
    const row = projects.get(key)
    if (!current() || !row) throw new Error('当前项目或连接已变更，请刷新。')
    return row
  }
  async function checkSsh(repo, connect = false) {
    if (!repo.connectionId) return ''
    const value = await read(connect ? sshRepoConnectRun : sshRepoStateRead, client, { targetId: repo.connectionId },
      { timeoutMs: connect ? 120000 : 10000, failWhenDisconnected: true })
    if (value?.targetId === repo.connectionId && value.status === 'connected') return ''
    return value?.error || '请先连接项目的 SSH 主机。'
  }
  return {
    task: task?.row,
    dispose() { disposed = true },
    async list() {
      task?.check()
      generation = client.getGeneration?.()
      projects.clear()
      inspected = undefined
      const [local, result] = await Promise.all([listHostRepos(client), read(relayHostsListRead, client, {}).catch(() => null)])
      const hosts = result?.accepted ? result.value.filter((row) => row.relay === 'ready' && !row.stoppedOnDesktop) : []
      const hostRepos = await Promise.all(hosts.map(async ({ hostId, label }) => {
        const port = scopeRpcClientToExecutionHost(client, hostId)
        return { hostId, label, port, repos: await listServerRepos(hostId, port) ?? [] }
      }))
      if (!current()) throw new Error('连接已变更，请刷新。')
      if (!local && !hostRepos.some((host) => host.repos.length)) throw new Error('无法读取项目。')
      const groups = [{ hostId: '', label: '', port: client, repos: local ?? [] }, ...hostRepos]
      allRepos = groups.flatMap((host) => host.repos)
      return groups.flatMap(({ hostId, label, port, repos }) => pickerRepos(getNewWorkspaceDialogEligibleRepos(repos)).map((repo) => {
        if (task?.row.repoId && (hostId || repo.id !== task.row.repoId)) return null
        const id = JSON.stringify([hostId, repo.id])
        projects.set(id, { repo, port, hostId })
        return { id, title: repo.displayName || repo.id, detail: label || (repo.connectionId ? 'SSH' : ''), folder: repo.kind === 'folder' }
      }).filter(Boolean))
    },
    async agents(key, connect = false) {
      const { repo, port } = selected(key)
      const ssh = await checkSsh(repo, connect)
      if (ssh) return { ssh, agents: [] }
      const [detected, settings] = await Promise.all([
        repo.connectionId
          ? read(remoteAgentDetectionRead, port, { targetId: repo.connectionId }).then((result) => result.accepted ? result.value : [])
          : read(preflightDetectAgentsRead, port, { worktreeId: getRepoMainWorktreeId(repo) }),
        read(newTabSettingsRead, port).then((finish) => finish()).catch(() => undefined)
      ])
      selected(key)
      return { ssh: '', agents: buildMobileNewTabAgentOptions(settings, detected).map(({ agent, label }) => ({ id: agent, title: label, detail: '' })) }
    },
    async sources(key, type, query) {
      const { repo, port } = selected(key)
      if (repo.kind === 'folder' && ['branch', 'github', 'gitlab'].includes(type)) throw new Error('文件夹项目没有 Git 分支。')
      const scope = { key, type, rows: new Map() }
      inspected = scope
      if (task) {
        task.check()
        if (type !== task.row.provider || !selected(key)) throw new Error('请选择任务的目标项目。')
        scope.rows.set(task.row.id, task.source)
        return [{ id: task.row.id, title: task.row.title, detail: task.row.detail }]
      }
      let rows
      if (type === 'branch') {
        const refs = await searchBranches(port, repo.id, query)
        rows = refs.map((row) => ({ id: row.refName, title: row.refName, detail: row.localBranchName, source: row,
          enabled: !!resolveComposerBranchReuse({ ...row, branchCheckedOutElsewhere: false }).reuseEligibleBranch }))
      } else if (type === 'github' || type === 'gitlab') {
        const items = type === 'github' ? await searchGitHubItems(port, repo.id, query) : await searchGitLabItems(port, repo.id, query, 'all')
        rows = items.filter((row) => row.url && row.title && Number.isSafeInteger(row.number) && row.number > 0 &&
          (row.type === 'issue' || row.type === (type === 'github' ? 'pr' : 'mr'))).map((row) => ({
          id: `${row.type}:${row.number}`, title: row.title, detail: `#${row.number} · ${row.state}`, source: { ...row, provider: type }
        }))
      } else if (type === 'linear' || type === 'jira') {
        const items = type === 'linear' ? await searchLinearIssues(port, query) : await searchJiraIssues(port, query)
        rows = items.map((row) => ({ id: row.id, title: row.title ?? row.summary, detail: row.identifier ?? row.key,
          source: { ...row, provider: type, type: 'issue', title: row.title ?? row.summary,
            linearIdentifier: row.identifier, linearWorkspaceId: row.workspaceId, jiraIdentifier: row.key } }))
      } else throw new Error('请选择可用的工作区起点。')
      if (!current() || inspected !== scope) throw new Error('搜索起点已变更。')
      for (const row of rows) scope.rows.set(row.id, row.source)
      return rows.map(({ id, title, detail, enabled }) => ({ id, title, detail, enabled }))
    },
    async create(form, consent, visible) {
      const { repo, port, hostId } = selected(form.project)
      task?.check()
      if (task && (form.type !== task.row.provider || form.source !== task.row.id)) throw new Error('起点已改变，请重新打开任务。')
      if (writing || uncertain) throw new Error('请先在工作区列表确认上一次创建结果。')
      writing = true
      const assertCurrent = () => {
        if (!current() || !visible()) throw new Error('新建页面或连接已变更。')
        task?.check()
      }
      let attempted = false
      try {
        if (form.agent && !isTuiAgent(form.agent)) throw new Error('请选择此版本支持的 Agent。')
        const ssh = await checkSsh(repo)
        if (ssh) throw new Error(ssh)
        const caps = await readNewWorktreeRuntimeCapabilities(port)
        const name = form.name.trim()
        const note = form.note.trim() || undefined
        let selection
        if (form.type === 'named-branch') {
          if (!form.branchName.trim() || repo.kind === 'folder') throw new Error('请输入 Git 分支名。')
          selection = { kind: 'new-branch', branchName: form.branchName.trim() }
        } else if (form.type !== 'blank') {
          const source = inspected?.key === form.project && inspected.type === form.type ? inspected.rows.get(form.source) : null
          if (!source) throw new Error('请搜索并选择工作区起点。')
          if (form.type === 'branch') {
            const branch = resolveComposerBranchReuse({ ...source, branchCheckedOutElsewhere: false })
            selection = { kind: 'branch', refName: source.refName, localBranchName: source.localBranchName,
              reuse: form.reuse && !!branch.reuseEligibleBranch,
              ...resolveComposerBranchSelection({ ...source, currentName: name, lastAutoName: '' }) }
          } else {
            const base = await resolveComposerHostedItemBase({ client: port, repoId: repo.id, provider: source.provider,
              type: source.type, number: source.number, branchName: source.branchName, baseRefName: source.baseRefName,
              isCrossRepository: source.isCrossRepository })
            selection = { kind: 'work-item', item: source, ...(base ? toComposerBaseState(base) : {}) }
          }
        }
        let setupDecision = form.setup === 'run' ? 'run' : 'skip'
        let approvedSetupHash
        let trust = {}
        const consentFor = async (prompt) => {
          assertCurrent()
          const choice = await consent({ repo: prompt.repoName, script: prompt.scriptContent, versionOnly: prompt.versionOnly || !!hostId })
          if (choice !== 'run' && choice !== 'skip') return 'cancel'
          assertCurrent()
          return choice
        }
        if (setupDecision === 'run') {
          const state = await read(newWorkspaceUiStateRead, port).catch(() => null)
          if (state?.accepted) trust = state.value?.trustedOrcaHooks ?? {}
          const repoView = { id: repo.id, displayName: repo.displayName || repo.id }
          const setup = await resolveCreateSetupApproval({ client: port, trust, repos: allRepos, repo: repoView,
            createSource: selection ? composerSetupHooksCreateSource(selection) : { kind: 'base' } })
          if ('ask' in setup) {
            const choice = await consentFor(setup.ask)
            if (choice === 'cancel') return null
            setupDecision = choice
            if (choice === 'run') {
              if (!hostId) await persistSetupHookTrustApproval({ client: port, trust, repos: allRepos, repoId: repo.id,
                contentHash: setup.ask.contentHash, alwaysTrust: false })
              approvedSetupHash = approvedCreateSetup(allRepos, setup.ask, false).approvedSetupHash
            }
          } else if (setup.approved.approvedSetupHash) approvedSetupHash = setup.approved.approvedSetupHash
          else if (!isOrcaHookRepoTrusted(trust, allRepos, repo.id)) approvedSetupHash = EMPTY_ORCA_HOOK_CONTENT_HASH
        }
        assertCurrent()
        attempted = true
        const common = { client: port, setupDecision, approvedSetupHash, worktreeCreateIdempotency: caps?.worktreeCreateIdempotency ?? false,
          agentLaunchSupported: caps?.agentLaunch ?? false }
        const result = selection ? await createWorkspaceFromComposerSource({ ...common, selection, targetRepoId: repo.id,
          workspaceName: name || undefined, note, agent: { choice: form.agent || 'blank' },
          branchIntentSupported: selection.reuse ? caps?.branchIntentV2Request === true : caps?.branchIntentV2 === true })
          : await createBlankWorkspace({ ...common, repoId: repo.id, baseName: name || suggestCreatureNameForPaths([]),
            comment: note, nameWasGenerated: !name, createdWithAgentId: form.agent || undefined })
        if ('error' in result) {
          if (result.replayed) uncertain = true
          throw new Error(uncertain ? '创建结果暂时无法确认，请先查看工作区列表。' : result.error)
        }
        const warning = [result.warning]
        if (result.setupTrustMismatch) {
          let setupWarning = '新工作区的初始化脚本与已审核内容不同。'
          if (current() && visible()) {
            try {
              const choice = await consentFor({ repoName: repo.displayName || repo.id, scriptContent: result.setupTrustMismatch.scriptContent, versionOnly: true })
              if (choice === 'run') setupWarning = await runReviewedCreatedSetup(port, result.worktreeId, result.setupTrustMismatch.contentHash) ?? ''
            } catch { /* The workspace exists even when its setup could not start. */ }
          }
          warning.push(setupWarning)
        }
        return { id: result.worktreeId, executionHost: hostId, warning: warning.filter(Boolean).join(' ') }
      } catch (error) {
        if (attempted && (isRpcDeliveryUnknown(error) || isLogicalClientCutoverError(error))) {
          uncertain = true
          throw new Error('创建结果暂时无法确认，请先查看工作区列表。')
        }
        throw error
      } finally { writing = false }
    }
  }
}
