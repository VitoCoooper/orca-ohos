import crypto from '@ohos.security.cryptoFramework'
import { sha256 } from '@noble/hashes/sha256'
import { bytesToHex, hexToBytes } from '@noble/hashes/utils'
import util from '@ohos.util'

const base64 = new util.Base64Helper()
export const AESKeySize = { AES256: 256 }
export const CryptoDigestAlgorithm = { SHA256: 'SHA-256' }
export function getRandomBytes(length) { return crypto.createRandom().generateRandomSync(length).data }
export function getRandomValues(array) {
  const bytes = getRandomBytes(array.byteLength)
  new Uint8Array(array.buffer, array.byteOffset, array.byteLength).set(bytes)
  return array
}
export function randomUUID() { return util.generateRandomUUID() }

export async function digest(algorithm, bytes) {
  if (algorithm !== CryptoDigestAlgorithm.SHA256) throw new Error('Unsupported digest algorithm')
  return sha256(new Uint8Array(bytes)).buffer
}

export class AESEncryptionKey {
  constructor(bytes) { this.bytes = bytes }
  static async import(value, encoding) {
    if (encoding !== 'hex' || value.length !== 64) throw new Error('Invalid AES key')
    return new AESEncryptionKey(hexToBytes(value))
  }
  static async generate(size) {
    if (size !== AESKeySize.AES256) throw new Error('Unsupported AES size')
    return new AESEncryptionKey(getRandomBytes(32))
  }
  async encoded(encoding) {
    if (encoding !== 'hex') throw new Error('Unsupported key encoding')
    return bytesToHex(this.bytes)
  }
}

export class AESSealedData {
  constructor(bytes) { this.bytes = bytes }
  static fromCombined(bytes) {
    if (bytes.length < 28) throw new Error('Invalid AES envelope')
    return new AESSealedData(bytes)
  }
  combined() { return this.bytes }
}

async function createGcm(mode, key, iv, aad, tag) {
  const symKey = await crypto.createSymKeyGenerator('AES256').convertKey({ data: key.bytes })
  const cipher = crypto.createCipher('AES256|GCM|NoPadding')
  await cipher.init(mode, symKey, {
    algName: 'GcmParamsSpec', iv: { data: iv }, aad: { data: aad }, authTag: { data: tag }
  })
  return cipher
}

export async function aesEncryptAsync(value, key, options) {
  const iv = getRandomBytes(12)
  const cipher = await createGcm(crypto.CryptoMode.ENCRYPT_MODE, key, iv, options.additionalData, new Uint8Array(16))
  // CryptoArchitectureKit returns the authentication tag at the end of doFinal.
  const { data } = await cipher.doFinal({ data: base64.decodeSync(value) })
  const combined = new Uint8Array(iv.length + data.length)
  combined.set(iv)
  combined.set(data, iv.length)
  return new AESSealedData(combined)
}

export async function aesDecryptAsync(sealed, key, options) {
  if (options.output !== 'base64') throw new Error('Unsupported AES output')
  const bytes = sealed.combined()
  const cipher = await createGcm(crypto.CryptoMode.DECRYPT_MODE, key, bytes.slice(0, 12),
    options.additionalData, bytes.slice(-16))
  const { data } = await cipher.doFinal({ data: bytes.slice(12, -16) })
  return base64.encodeToStringSync(data)
}
