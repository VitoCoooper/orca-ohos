import { relativePathInsideRoot } from 'orca-upstream/src/shared/file-access/cross-platform-path'
import { normalizeAbsolutePath, joinAbsolutePath } from 'orca-upstream/src/shared/file-links/file-link-path-normalization'
import { parseFileLinkLocation } from 'orca-upstream/src/shared/file-links/file-link-location'
import { nativeChatPathBase } from 'orca-upstream/src/shared/native-chat/file-access/native-chat-path-base'
import { createPathExistenceBatch, requirePathExistenceResults } from 'orca-upstream/src/shared/file-access/path-existence-batch'
import { isMobileMethodUnavailableError } from 'orca-upstream/mobile/src/transport/rpc/mobile-method-unavailable'
import { isFilePathCodeSpan } from 'orca-upstream/mobile/src/components/markdown/links/markdown-file-path-detection'
import { terminalArtifactPathResolve } from 'orca-upstream/mobile/src/files/preview/mobile-file-preview-operations'

export function chatFileLinks(client, workspace, launchDirectory, alive, nativeChatContext) {
  const root = normalizeAbsolutePath(workspace.path ?? '')?.normalized
  const worktree = `id:${workspace.id}`
  const reads = createPathExistenceBatch({ groupKey: (generation) => String(generation), async run(generation, relativePaths) {
    const guard = () => {
      if (!alive() || client.getState() !== 'connected' || client.getGeneration() !== generation) throw new Error('连接已变更。')
    }
    guard()
    const reply = await client.sendRequest('files.pathsExist', { worktree, relativePaths }, { timeoutMs: 6000, failWhenDisconnected: true, beforeSend: guard })
    guard()
    if (!reply.ok && isMobileMethodUnavailableError(reply.error.code, reply.error.message)) {
      return relativePaths.map((path) => ({ exists: isFilePathCodeSpan(path) }))
    }
    return requirePathExistenceResults(reply.result, relativePaths.length)
  } })
  const relative = (location) => {
    if (typeof location !== 'string' || location.length > 2048 || /[\x00-\x1f]/.test(location)) return null
    const parsed = parseFileLinkLocation(location)
    if (!parsed || /^~[\\/]|[\\/]$/.test(parsed.pathText)) return null
    const name = parsed.pathText
    if (!root) {
      if (/^[/\\]|^[a-z]:/i.test(name) || name.split(/[\\/]/).includes('..')) return null
      return name.replace(/^\.[\\/]/, '').replace(/\\/g, '/') || null
    }
    const base = nativeChatPathBase(root, launchDirectory()) ?? root
    const absolute = normalizeAbsolutePath(name)?.normalized ?? joinAbsolutePath(base, name)
    return absolute ? relativePathInsideRoot(root, absolute) || null : null
  }
  async function checked(location) {
    const path = relative(location)
    if (!path || !alive() || client.getState() !== 'connected') return ''
    const generation = client.getGeneration()
    const exists = await reads(generation, path).catch(() => false)
    return exists && alive() && client.getState() === 'connected' && generation === client.getGeneration() && relative(location) === path ? path : ''
  }
  async function resolve(location) {
    if (typeof location !== 'string' || location.length > 2048 || /[\x00-\x1f]/.test(location)) return null
    const parsed = parseFileLinkLocation(location)
    if (!parsed || /[\\/]$/.test(parsed.pathText)) return null
    const generation = client.getGeneration()
    const current = () => alive() && client.getState() === 'connected' && generation === client.getGeneration()
    const position = { line: Number.isSafeInteger(parsed.line) ? parsed.line : 0, column: Number.isSafeInteger(parsed.column) ? parsed.column : 0,
      sourceWorkspaceId: workspace.id, executionHost: workspace.executionHost ?? '' }
    const path = await checked(location)
    if (!current()) return null
    if (path) return { ...position, path, worktreeId: workspace.id, generation }
    if (relative(location) || !nativeChatContext) return null
    const cwd = root ? nativeChatPathBase(root, launchDirectory()) : undefined
    const reply = await terminalArtifactPathResolve.request(client, {
      worktree, pathText: parsed.pathText, crossWorkspace: true, nativeChatContext, ...(cwd ? { cwd } : {})
    }, { timeoutMs: 10000, failWhenDisconnected: true, beforeSend: () => { if (!current()) throw new Error('连接已变更。') } })
    if (!current() || !reply.ok) return null
    const outcome = terminalArtifactPathResolve.interpret(reply)
    const result = outcome.accepted ? outcome.value : null
    if (!result?.exists || result.isDirectory !== false) return null
    const target = result.openTarget
    if (target?.kind === 'absolute-file' && result.worktree === workspace.id && normalizeAbsolutePath(target.absolutePath ?? '') && target.grantId) {
      return { ...position, path: target.absolutePath, worktreeId: workspace.id, generation,
        artifact: { source: 'terminalArtifact', worktreeId: workspace.id, absolutePath: target.absolutePath,
          grantId: target.grantId, pathText: parsed.pathText, cwd, nativeChatContext, readOnly: true } }
    }
    if (target?.kind === 'worktree-file' && typeof result.worktree === 'string' && result.worktree &&
      typeof target.relativePath === 'string' && !/^[a-z]:|[\x00-\x1f]/i.test(target.relativePath) &&
      target.relativePath.split(/[\\/]/).every((part) => part && part !== '.' && part !== '..')) {
      return { ...position, path: target.relativePath, worktreeId: result.worktree, generation }
    }
    return null
  }
  return { async checked(location) {
    if (nativeChatContext && alive() && client.getState() === 'connected' && !relative(location) &&
      typeof location === 'string' && location.length <= 2048 && !/[\x00-\x1f]/.test(location)) {
      const name = parseFileLinkLocation(location)?.pathText
      if (name && !/[\\/]$/.test(name) && isFilePathCodeSpan(name)) return name
    }
    return checked(location)
  }, resolve }
}
