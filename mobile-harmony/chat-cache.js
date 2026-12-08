import { sha256 } from '@noble/hashes/sha256'
import { bytesToHex } from '@noble/hashes/utils'
import { processDeviceStore } from 'orca-upstream/mobile/src/device-store/device-store'
import { decodeDeviceStoreValue, encodeDeviceStoreValue, DEVICE_STORE_MAX_VALUE_LENGTH } from 'orca-upstream/mobile/src/device-store/device-store-value-codec'

export function chatCache(hostId, scope, getStore = processDeviceStore) {
  if (!hostId) return undefined
  const key = `native-chat:${bytesToHex(sha256(JSON.stringify(scope)))}`
  return {
    async read() {
      try {
        const reply = await getStore().read(hostId, 'cache', [key])
        const value = reply.values?.[0] && decodeDeviceStoreValue(reply.values[0])
        return value?.v === 1 ? value.data : undefined
      } catch { return undefined }
    },
    async write(data) {
      try {
        const encoded = encodeDeviceStoreValue({ v: 1, data })
        if (encoded.length <= DEVICE_STORE_MAX_VALUE_LENGTH) await getStore().write(hostId, 'cache', [{ key, value: encoded }])
      } catch {}
    },
    async clear() {
      try { await getStore().write(hostId, 'cache', [{ key, value: null }]) } catch {}
    }
  }
}
