import { canonicalExecutionHostId, LOCAL_EXECUTION_HOST_ID, UNRESOLVED_OWNER_HOST_ID } from 'orca-upstream/src/shared/execution-host/execution-host'

export function workspaceOwner(row) {
  const reported = row.hostId ?? row.identity?.executionHostId
  if (reported == null) return LOCAL_EXECUTION_HOST_ID
  const owner = typeof reported === 'string' ? canonicalExecutionHostId(reported) : null
  return owner === UNRESOLVED_OWNER_HOST_ID ? null : owner
}
