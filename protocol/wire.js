import nacl from 'tweetnacl'
import { PairedE2EEV2ClientSession } from './upstream/paired-e2ee-v2-client-session.ts'
import { derivePairedE2EEV2KeySchedule } from './upstream/paired-e2ee-v2-key-schedule.ts'

const encode = bytes => btoa(Array.from(bytes, byte => String.fromCharCode(byte)).join(''))
const decode = value => Uint8Array.from(atob(value), char => char.charCodeAt(0))
const utf8 = bytes => new TextDecoder().decode(bytes)

export function parsePairing(input) {
  const text = input.trim()
  if (!text || text.length > 132096) throw new Error('请输入有效的 Orca 配对码')
  try {
    let code = text
    if (/^orca:\/\//i.test(text)) {
      const link = /^orca:\/\/pair\/?(?:\?([^#]*))?(?:#(.+))?$/i.exec(text)
      if (!link) throw new Error()
      const query = (link[1] ?? '').split('&').find(item => item.startsWith('code='))
      code = query ? decodeURIComponent(query.slice(5)) : link[2]
    }
    if (!/^[A-Za-z0-9+/_-]+={0,2}$/.test(code)) throw new Error()
    const normalized = code.replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '')
    const offer = JSON.parse(utf8(decode(normalized.padEnd(Math.ceil(normalized.length / 4) * 4, '='))))
    if (offer?.v !== 2 || (offer.scope !== undefined && offer.scope !== 'mobile') ||
        typeof offer.deviceToken !== 'string' || !offer.deviceToken || offer.deviceToken.length > 65536 ||
        !/^[A-Za-z0-9+/]{43}=$/.test(offer.publicKeyB64) ||
        encode(decode(offer.publicKeyB64)) !== offer.publicKeyB64) throw new Error()
    const endpoint = offer.endpoint
    if (typeof endpoint !== 'string' || endpoint.length > 16384 ||
        !/^wss?:\/\/(?:[a-z0-9.-]+|\[[a-f0-9:.]+\])(?::\d{1,5})?(?:\/[^\s#\\]*)?$/i.test(endpoint)) {
      throw new Error('endpoint')
    }
    return { endpoint, deviceToken: offer.deviceToken, publicKeyB64: offer.publicKeyB64 }
  } catch (error) {
    throw new Error(error.message === 'endpoint' ? '配对码没有可用的直连地址，请选择局域网配对' : '无法识别 Orca 移动端配对码')
  }
}

export class WireSession {
  constructor(offer, random) {
    const primitives = {
      generateKeyPair: () => nacl.box.keyPair.fromSecretKey(random(32)),
      deriveSharedKey: (secret, peer) => nacl.box.before(peer, secret),
      randomBytes: random,
      encodeBase64: encode,
      decodeBase64: decode,
      publicKeyFromBase64: decode,
      publicKeyToBase64: encode,
      decodeUtf8: utf8,
      openSecretbox: nacl.secretbox.open,
      sealSecretbox: nacl.secretbox,
      deriveV2KeySchedule: derivePairedE2EEV2KeySchedule
    }
    this.token = offer.deviceToken
    this.session = PairedE2EEV2ClientSession.create({ primitives, desktopPublicKeyB64: offer.publicKeyB64, transport: 'direct' })
  }

  hello() { return JSON.stringify(this.session.hello) }

  auth(ready) {
    if (!this.session.acceptReady(JSON.parse(ready))) throw new Error('桌面身份验证失败，请重新配对')
    const deviceToken = this.token
    this.token = ''
    return this.session.sealText(JSON.stringify({
      type: 'e2ee_auth', v: 2, transcriptHashB64: this.session.transcriptHashB64, deviceToken
    }))
  }

  confirm(frame) {
    const reply = JSON.parse(this.open(frame))
    if (!reply || Object.keys(reply).sort().join(',') !== 'transcriptHashB64,type,v' ||
        reply.type !== 'e2ee_authenticated' || reply.v !== 2 || reply.transcriptHashB64 !== this.session.transcriptHashB64) {
      throw new Error('桌面拒绝了配对，请生成新的配对码')
    }
  }

  open(frame) {
    const text = this.session.openText(frame)
    if (text === null) throw new Error('加密消息校验失败')
    return text
  }

  seal(text) { return this.session.sealText(text) }
}
