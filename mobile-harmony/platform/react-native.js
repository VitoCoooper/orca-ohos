export const Platform = {
  OS: 'harmony',
  Version: 24,
  select: (options) => options.harmony ?? options.native ?? options.default
}

const listeners = new Set()
export const AppState = {
  currentState: 'active',
  addEventListener(type, listener) {
    if (type === 'change') listeners.add(listener)
    return { remove: () => listeners.delete(listener) }
  }
}

export function updateAppState(active) {
  const state = active ? 'active' : 'background'
  if (state === AppState.currentState) return
  AppState.currentState = state
  for (const listener of [...listeners]) listener(state)
}
