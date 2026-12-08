import assert from 'node:assert/strict'
import { createHash, hkdfSync } from 'node:crypto'
import { test } from 'node:test'
import nacl from 'tweetnacl'
import { parsePairing, WireSession } from './wire.js'
import { encodeMobileE2EEV2Transcript, validateMobileE2EEV2Handshake } from './upstream/mobile-e2ee-v2-contract.ts'
import { openMobileE2EEV2Frame, sealMobileE2EEV2Frame } from './upstream/mobile-e2ee-v2-framing.ts'

const desktop = nacl.box.keyPair.fromSecretKey(new Uint8Array(32).fill(33))
const offer = { endpoint: 'ws://192.168.1.10:8050/', deviceToken: 'fixture', publicKeyB64: Buffer.from(desktop.publicKey).toString('base64') }
const pairing = data => Buffer.from(JSON.stringify({ v: 2, ...offer, ...data })).toString('base64url')
const fixtureRandom = length => new Uint8Array(length).fill(77)

function desktopReady(session) {
  const hello = JSON.parse(session.hello())
  const ready = {
    type: 'e2ee_ready', v: 2, desktopPublicKeyB64: offer.publicKeyB64,
    clientNonceB64: hello.clientNonceB64, desktopNonceB64: Buffer.alloc(32, 4).toString('base64'),
    selection: { framing: 2, payloadKinds: ['text', 'binary'] }, context: hello.context
  }
  return { hello, ready }
}

test('accepts LAN codes and links and rejects invalid scope, address, or key', () => {
  assert.deepEqual(parsePairing(pairing()), offer)
  assert.deepEqual(parsePairing(`orca://pair?code=${pairing({ scope: 'mobile' })}`), offer)
  assert.deepEqual(parsePairing(`orca://pair#${pairing()}`), offer)
  assert.throws(() => parsePairing(pairing({ endpoint: '' })), /直连/)
  assert.throws(() => parsePairing(pairing({ endpoint: 'ws://example.org@192.168.1.10' })), /直连/)
  assert.throws(() => parsePairing(pairing({ scope: 'runtime' })))
  assert.throws(() => parsePairing(pairing({ publicKeyB64: 'bad' })))
})

test('rejects a changed desktop key before sending the device token', () => {
  const client = new WireSession(offer, fixtureRandom)
  const { ready } = desktopReady(client)
  ready.desktopPublicKeyB64 = Buffer.alloc(32, 8).toString('base64')
  assert.throws(() => client.auth(JSON.stringify(ready)), /身份验证失败/)
})

test('v2 handshake and RPC frames interoperate with the desktop key schedule', () => {
  const client = new WireSession(offer, fixtureRandom)
  const { hello, ready } = desktopReady(client)
  const handshake = validateMobileE2EEV2Handshake(hello, ready)
  const hash = value => createHash('sha256').update(value).digest()
  const transcriptHash = hash(encodeMobileE2EEV2Transcript(handshake))
  const key = nacl.box.before(handshake.clientPublicKey, desktop.secretKey)
  const salt = hash(Buffer.concat([Buffer.from('orca-mobile-e2ee/v2/salt\0'), handshake.clientNonce, handshake.desktopNonce]))
  const info = Buffer.concat([Buffer.from('orca-mobile-e2ee/v2/session\0'), transcriptHash])
  const keys = Buffer.from(hkdfSync('sha256', key, salt, info, 96))
  const sessionId = keys.subarray(64)
  const read = (frame, counter) => {
    const payload = openMobileE2EEV2Frame({
      frame: Buffer.from(frame, 'base64'), key: keys.subarray(0, 32), sessionId,
      direction: 'mobile-to-desktop', payloadKind: 'text', expectedCounter: counter
    })
    return JSON.parse(Buffer.from(payload).toString())
  }
  const reply = (body, counter) => Buffer.from(sealMobileE2EEV2Frame({
    payload: Buffer.from(JSON.stringify(body)), key: keys.subarray(32, 64), sessionId,
    direction: 'desktop-to-mobile', payloadKind: 'text', counter
  })).toString('base64')

  assert.deepEqual(read(client.auth(JSON.stringify(ready)), 0n), {
    type: 'e2ee_auth', v: 2, transcriptHashB64: transcriptHash.toString('base64'), deviceToken: offer.deviceToken
  })
  client.confirm(reply({ type: 'e2ee_authenticated', v: 2, transcriptHashB64: transcriptHash.toString('base64') }, 0n))
  const request = { id: '1', method: 'terminal.send', params: { text: '继续 🐋' } }
  assert.deepEqual(read(client.seal(JSON.stringify(request)), 1n), request)
  const response = { id: '1', ok: true, result: { text: '收到' } }
  const responseFrame = reply(response, 1n)
  const damaged = Buffer.from(responseFrame, 'base64')
  damaged[damaged.length - 1] ^= 1
  assert.throws(() => client.open(damaged.toString('base64')), /校验失败/)
  assert.deepEqual(JSON.parse(client.open(responseFrame)), response)
  assert.throws(() => client.open(responseFrame), /校验失败/)
})
