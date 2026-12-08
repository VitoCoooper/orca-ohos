import util from '@ohos.util'

const base64 = new util.Base64Helper()
export const TextEncoder = class {
  encode(text = '') {
    return text === '' ? new Uint8Array(0) : util.TextEncoder.create().encodeInto(text)
  }
}
export const TextDecoder = class {
  decode(bytes) { return util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(bytes) }
}
export function atob(text) {
  let result = ''
  for (const byte of base64.decodeSync(text)) result += String.fromCharCode(byte)
  return result
}
export function btoa(text) {
  return base64.encodeToStringSync(Uint8Array.from(text, char => char.charCodeAt(0)))
}
