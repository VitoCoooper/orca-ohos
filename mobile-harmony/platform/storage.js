import asset from '@ohos.security.asset'
import preferences from '@ohos.data.preferences'
import relationalStore from '@ohos.data.relationalStore'
import { sha256 } from '@noble/hashes/sha256'
import { bytesToHex } from '@noble/hashes/utils'

let store
let starting

export function startPreferences(context) {
  starting ??= openStore(context).catch((error) => { starting = undefined; throw error })
  return starting
}

async function openStore(context) {
  const db = await relationalStore.getRdbStore(context, {
    name: 'orca_mobile.db', securityLevel: relationalStore.SecurityLevel.S1
  })
  await db.executeSql('CREATE TABLE IF NOT EXISTS settings (name TEXT PRIMARY KEY, value TEXT NOT NULL)')
  await db.executeSql('CREATE TABLE IF NOT EXISTS migrations (name TEXT PRIMARY KEY)')
  const migrated = await db.querySql("SELECT name FROM migrations WHERE name = 'preferences'")
  let done
  try { done = migrated.goToFirstRow() } finally { migrated.close() }
  if (!done) {
    const previous = await preferences.getPreferences(context, { name: 'orca_mobile' })
    const values = await previous.getAll()
    for (const [key, value] of Object.entries(values)) {
      if (typeof value === 'string') {
        await db.executeSql('INSERT OR IGNORE INTO settings (name, value) VALUES (?, ?)', [key, value])
      }
    }
    await db.executeSql("INSERT OR IGNORE INTO migrations (name) VALUES ('preferences')")
  }
  store = db
}

const asyncStorage = {
  async getItem(key) {
    const rows = await store.querySql('SELECT value FROM settings WHERE name = ?', [key])
    try { return rows.goToFirstRow() ? rows.getString(0) : null }
    finally { rows.close() }
  },
  async setItem(key, value) {
    await store.executeSql('INSERT OR REPLACE INTO settings (name, value) VALUES (?, ?)', [key, value])
  },
  async removeItem(key) {
    await store.executeSql('DELETE FROM settings WHERE name = ?', [key])
  },
  async getAllKeys() {
    const rows = await store.querySql('SELECT name FROM settings')
    try {
      const keys = []
      while (rows.goToNextRow()) keys.push(rows.getString(0))
      return keys
    } finally { rows.close() }
  },
  async multiGet(keys) { return await Promise.all(keys.map(async (key) => [key, await asyncStorage.getItem(key)])) },
  async multiSet(entries) {
    for (const [key, value] of entries) await asyncStorage.setItem(key, value)
  },
  async multiRemove(keys) {
    for (const key of keys) await asyncStorage.removeItem(key)
  }
}
export default asyncStorage

const encoder = new TextEncoder()
export const WHEN_UNLOCKED_THIS_DEVICE_ONLY = 0
function alias(key, options) {
  return encoder.encode(`orca:${bytesToHex(sha256(encoder.encode(`${options?.keychainService ?? ''}\0${key}`)))}`)
}

export async function getItemAsync(key, options) {
  try {
    const rows = await asset.query(new Map([
      [asset.Tag.ALIAS, alias(key, options)], [asset.Tag.RETURN_TYPE, asset.ReturnType.ALL]
    ]))
    const bytes = rows[0]?.get(asset.Tag.SECRET)
    if (!(bytes instanceof Uint8Array)) throw new Error('Asset Store did not return secret bytes')
    return new TextDecoder().decode(bytes)
  } catch (error) {
    if (error?.code === asset.ErrorCode.NOT_FOUND) return null
    throw error
  }
}

export async function setItemAsync(key, value, options) {
  await asset.add(new Map([
    [asset.Tag.ALIAS, alias(key, options)],
    [asset.Tag.SECRET, encoder.encode(value)],
    [asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED],
    [asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE]
  ]))
}

export async function deleteItemAsync(key, options) {
  try {
    await asset.remove(new Map([[asset.Tag.ALIAS, alias(key, options)]]))
  } catch (error) {
    if (error?.code !== asset.ErrorCode.NOT_FOUND) throw error
  }
}
