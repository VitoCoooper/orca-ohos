import audio from '@ohos.multimedia.audio'
import abilityAccessCtrl from '@ohos.abilityAccessCtrl'
import fileUri from '@ohos.file.fileuri'
import fs from '@ohos.file.fs'
import http from '@ohos.net.http'
import image from '@ohos.multimedia.image'
import pasteboard from '@ohos.pasteboard'
import picker from '@ohos.file.picker'
import photos from '@ohos.file.photoAccessHelper'
import util from '@ohos.util'
import vibrator from '@ohos.vibrator'
import systemShare from '@hms.collaboration.systemShare'
import { MediaHandleRegistry } from 'orca-upstream/mobile/src/mobile-web-shell/native-capabilities/media-handle-registry'
import { createNativeMediaVerbServer } from 'orca-upstream/mobile/src/platform/media-picking/native-media'
import { BRIDGE_AUDIO_RING_MAX_BYTES } from 'orca-upstream/mobile/src/mobile-web-shell/bridge/native-capabilities/bridge-audio-verbs'
import { BridgeNativeVerbRefusedError } from 'orca-upstream/mobile/src/mobile-web-shell/host-bridge/bridge-host-errors'
import { readBridgeExternalLinkUrl } from 'orca-upstream/mobile/src/mobile-web-shell/bridge/protocol/bridge-caps'
import { decodeCanonicalBase64Bytes } from 'orca-upstream/mobile/src/transport/encryption/base64-byte-codec'
import { readRasterImageDataUri } from 'orca-upstream/src/shared/file-preview/image-data-uri'
import { isSvgFilePath } from 'orca-upstream/src/shared/file-preview/svg-document'
import { CLIPBOARD_IMAGE_MAX_SOURCE_BYTES } from 'orca-upstream/src/shared/clipboard/clipboard-image'
import { assertRasterImagePreviewWithinLimits, isKnownRasterImageMimeType } from 'orca-upstream/src/shared/file-preview/raster-image-preview-limits'
import { downloadMobileFileMedia, MobileMediaHostOutdatedError } from 'orca-upstream/mobile/src/files/media/mobile-file-media-download'
import { mobileFileMediaMime, PDF_MIME_TYPE } from 'orca-upstream/mobile/src/files/media/mobile-file-media'
import { mobileFileExtensionForMime } from 'orca-upstream/mobile/src/platform/media-picking/mobile-picked-file-name'
import { scopeRpcClientToExecutionHost } from 'orca-upstream/mobile/src/worktree/execution-hosts/execution-host-scoped-rpc-client'
import { getRuntimePathBasename } from 'orca-upstream/src/shared/file-access/cross-platform-path'
import { AppState } from './platform/react-native.js'

export const deviceGrants = [
  'native.clipboard.write', 'native.clipboard.read', 'native.media.pick', 'native.media.read',
  'native.media.release', 'native.media.name', 'native.audio.start', 'native.audio.read',
  'native.audio.stop', 'native.pdf.view', 'native.image.act'
]

const b64 = new util.Base64Helper()
const cap = CLIPBOARD_IMAGE_MAX_SOURCE_BYTES
const clipboard = () => pasteboard.getSystemPasteboard()
let lastSharedImage

export async function openDeviceLink(context, value) {
  const uri = readBridgeExternalLinkUrl(value)
  if (!uri) return false
  try {
    await context.startAbility({ action: 'ohos.want.action.viewData', entities: ['entity.system.browsable'], uri })
    return true
  } catch { return false }
}

export function vibrate(kind) {
  const duration = kind === 'error' ? 45 : kind === 'selection' ? 12 : 24
  void vibrator.startVibration({ type: 'time', duration }, { usage: 'touch' }).catch(() => {})
}

function discard(path) { try { fs.unlinkSync(path) } catch {} }

function append(fd, bytes) {
  for (let offset = 0; offset < bytes.length;) {
    const count = fs.writeSync(fd, bytes.buffer.slice(bytes.byteOffset + offset, bytes.byteOffset + bytes.length))
    if (count <= 0) throw new Error('Incomplete file write')
    offset += count
  }
}

function writeNew(path, bytes) {
  const file = fs.openSync(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
  try { append(file.fd, bytes) } finally { fs.closeSync(file) }
}

function selection(uris, defaultMime) {
  return { canceled: uris.length === 0, assets: uris.map((uri) => {
    const name = getRuntimePathBasename(decodeURIComponent(uri.split('?')[0]))
    return { uri, name, mimeType: mobileFileMediaMime(name) ?? defaultMime }
  }) }
}

function providerFile(uri) {
  return {
    get size() {
      const file = fs.openSync(uri, fs.OpenMode.READ_ONLY)
      try { return fs.statSync(file.fd).size } finally { fs.closeSync(file) }
    },
    open() {
      const file = fs.openSync(uri, fs.OpenMode.READ_ONLY)
      return {
        offset: 0,
        readBytesSync(length) {
          const bytes = new ArrayBuffer(length)
          const count = fs.readSync(file.fd, bytes, { offset: this.offset })
          this.offset += count
          return new Uint8Array(bytes, 0, count)
        },
        async readBytes(length) {
          const bytes = new ArrayBuffer(length)
          const count = await fs.read(file.fd, bytes, { offset: this.offset })
          this.offset += count
          return new Uint8Array(bytes, 0, count)
        },
        close: () => fs.closeSync(file)
      }
    }
  }
}

function createMedia(context) {
  const root = `${context.cacheDir}/orca-media-`
  const stage = () => `${root}${util.generateRandomUUID()}`
  const ownsStagedUri = (uri) => uri.startsWith(root)
  const registry = new MediaHandleRegistry({ now: Date.now, discard })
  const serve = createNativeMediaVerbServer({
    registry, discard, ownsStagedUri, openFile: providerFile, reportsSkipped: () => false,
    async launchLibrary({ multiple, limit }) {
      const options = new photos.PhotoSelectOptions()
      options.MIMEType = photos.PhotoViewMIMETypes.IMAGE_TYPE
      options.maxSelectNumber = multiple ? limit : 1
      const { photoUris } = await new photos.PhotoViewPicker().select(options)
      return selection(photoUris, 'application/octet-stream')
    },
    async launchFiles({ multiple, limit }) {
      const options = new picker.DocumentSelectOptions()
      options.maxSelectNumber = multiple ? limit : 1
      return selection(await new picker.DocumentViewPicker(context).select(options), 'application/octet-stream')
    },
    async readClipboardImage() {
      const pixelMap = (await clipboard().getData()).getPrimaryPixelMap()
      if (!pixelMap) return null
      const packer = image.createImagePacker()
      try {
        const { size } = await pixelMap.getImageInfo()
        if (size.width * size.height > 32 * 1024 * 1024) throw new Error('Clipboard image too large')
        const bytes = new Uint8Array(await packer.packing(pixelMap, { format: 'image/png', quality: 100 }))
        if (bytes.length > cap) throw new Error('Clipboard image too large')
        return { data: b64.encodeToStringSync(bytes), size }
      } finally { await packer.release(); await pixelMap.release() }
    },
    stageBase64(base64) {
      const path = stage()
      try { writeNew(path, b64.decodeSync(base64)); return path } catch (error) { discard(path); throw error }
    },
    copyIntoCache(uri) {
      const path = stage()
      const from = providerFile(uri)
      const reader = from.open()
      let output
      try {
        output = fs.openSync(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
        let size = 0
        while (size <= cap) {
          const bytes = reader.readBytesSync(Math.min(256 * 1024, cap - size + 1))
          if (bytes.length === 0) return path
          size += bytes.length
          if (size > cap) throw new Error('Picked file too large')
          append(output.fd, bytes)
        }
      } catch (error) { discard(path); throw error }
      finally { reader.close(); if (output) fs.closeSync(output) }
    }
  })
  return { serve, dispose: () => registry.releaseAll() }
}

function createMicrophone(context, keepScreenOn) {
  let generation = 0
  let recorder = null
  let starting = false
  let closing = Promise.resolve()
  let queue = []
  let buffered = 0
  let droppedBytes = 0
  let interruption = null
  let sampleRate = 16000

  function drain(maxBytes) {
    const bytes = new Uint8Array(Math.min(maxBytes & ~1, buffered))
    let written = 0
    while (written < bytes.length) {
      const first = queue[0]
      const used = Math.min(first.length, bytes.length - written)
      bytes.set(first.subarray(0, used), written)
      if (used === first.length) queue.shift()
      else queue[0] = first.subarray(used)
      written += used
    }
    buffered -= written
    const result = { base64: b64.encodeToStringSync(bytes), droppedBytes }
    droppedBytes = 0
    return result
  }

  function stop() {
    generation += 1
    const current = recorder
    recorder = null
    if (!current) return Promise.resolve(false)
    keepScreenOn(false)
    closing = current.stop().catch(() => {}).then(() => current.release().catch(() => {}))
    return closing.then(() => true)
  }

  async function start(requestedRate, requestedSource) {
    if (recorder || starting) return { started: recorder !== null, sampleRate, permission: 'granted' }
    const epoch = ++generation
    starting = true
    let current
    try {
      await closing
      const permission = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context, ['ohos.permission.MICROPHONE'])
      if (permission.authResults[0] !== 0) return { started: false, sampleRate, permission: 'denied' }
      if (epoch !== generation) return { started: false, sampleRate, permission: 'granted' }
      sampleRate = [8000, 16000, 24000, 32000, 44100, 48000].includes(requestedRate) ? requestedRate : 16000
      const source = requestedSource === 'voice_recognition' && audio.SourceType.SOURCE_TYPE_VOICE_RECOGNITION !== undefined
        ? audio.SourceType.SOURCE_TYPE_VOICE_RECOGNITION
        : audio.SourceType.SOURCE_TYPE_MIC
      queue = []; buffered = 0; droppedBytes = 0; interruption = null
      current = await audio.createAudioCapturer({
        streamInfo: { samplingRate: sampleRate, channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW },
        capturerInfo: { source, capturerFlags: 0 }
      })
      current.on('readData', (buffer) => {
        if (epoch !== generation) return
        const bytes = new Uint8Array(buffer).slice()
        queue.push(bytes)
        buffered += bytes.length
        while (buffered > BRIDGE_AUDIO_RING_MAX_BYTES) {
          const lost = queue.shift().length
          buffered -= lost
          droppedBytes += lost
        }
      })
      current.on('audioInterrupt', (event) => {
        if (epoch === generation && [audio.InterruptHint.INTERRUPT_HINT_PAUSE, audio.InterruptHint.INTERRUPT_HINT_STOP].includes(event.hintType)) {
          interruption = 'began'
          void stop()
        }
      })
      await current.start()
      if (epoch !== generation) return { started: false, sampleRate, permission: 'granted' }
      recorder = current
      keepScreenOn(true)
      return { started: true, sampleRate, permission: 'granted' }
    } catch {
      return { started: false, sampleRate, permission: 'undetermined' }
    } finally {
      starting = false
      if (current && recorder !== current) await current.release().catch(() => {})
    }
  }

  return {
    openLink(value) { requireActive(); return openDeviceLink(context, value) },
    async serve(verb, params) {
      if (verb === 'native.audio.start') return start(params.sampleRate, params.source)
      if (verb === 'native.audio.read') {
        const result = { ...drain(params.maxBytes), recording: recorder !== null, interruption }
        interruption = null
        return result
      }
      return { stopped: await stop(), ...drain(BRIDGE_AUDIO_RING_MAX_BYTES) }
    },
    stop() { if (recorder || starting) { interruption = 'blocked'; void stop() } }
  }
}

export function createDeviceVerbs(context, client, keepScreenOn) {
  const media = createMedia(context)
  const microphone = createMicrophone(context, keepScreenOn)
  let active = true
  let mediaAbort
  let stagedImage

  function requireActive() { if (!active) throw new Error('This document closed') }

  async function openFileMedia(request) {
    mediaAbort?.abort()
    if (request.action === 'cancel') return {}
    const mimeType = mobileFileMediaMime(request.relativePath) || request.mimeType
    const utd = mimeType === PDF_MIME_TYPE ? 'com.adobe.pdf' : mimeType?.startsWith('audio/') ? 'general.audio' :
      mimeType?.startsWith('video/') ? 'general.video' : isKnownRasterImageMimeType(mimeType) ? 'general.image' : ''
    if (!utd) throw new Error('此文件类型不支持媒体预览。')
    const abort = new AbortController()
    mediaAbort = abort
    const filename = getRuntimePathBasename(request.relativePath).replace(/[^\p{L}\p{N}_. -]/gu, '_').slice(-120)
    const directory = `${context.cacheDir}/orca-pdf`
    fs.mkdirSync(directory, true)
    const path = `${directory}/${util.generateRandomUUID()}-${filename}`
    const file = fs.openSync(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
    let fileOpen = true
    const close = () => { if (fileOpen) { fs.closeSync(file); fileOpen = false } }
    const port = request.executionHost ? scopeRpcClientToExecutionHost(client, request.executionHost) : client
    const generation = port.getGeneration()
    const current = () => {
      requireActive()
      if (abort.signal.aborted || generation !== port.getGeneration() || port.getState() !== 'connected') {
        throw new Error('连接已变更或下载已取消。')
      }
    }
    try {
      const origin = { sendRequest(method, params, options) {
        current()
        return port.sendRequest(method, params, { ...options, beforeSend: current })
      } }
      await downloadMobileFileMedia(origin,
        { worktreeId: request.worktreeId, relativePath: request.relativePath, mimeType },
        { append: (bytes) => { current(); append(file.fd, bytes) }, finish: close, dispose: close }, abort.signal, () => {})
      current()
      const uri = fileUri.getUriFromPath(path)
      if (request.action === 'share') {
        const share = new systemShare.ShareController(new systemShare.SharedData({ utd, uri, title: filename }))
        await share.show(context, {})
      } else {
        await context.startAbility({ action: 'ohos.want.action.viewData', uri, type: mimeType, flags: 1 })
      }
      // The receiving app may still need the URI after the share panel returns.
      if (mediaAbort === abort) {
        for (const name of fs.listFileSync(directory)) if (`${directory}/${name}` !== path) discard(`${directory}/${name}`)
      }
      return {}
    } catch (error) {
      close()
      discard(path)
      if (error instanceof MobileMediaHostOutdatedError) throw new Error('请更新桌面的 Orca 后再预览文件。')
      throw error
    }
  }

  async function imageAction(request, current = requireActive) {
    if (request.action === 'stage') {
      const bytes = decodeCanonicalBase64Bytes(request.base64)
      if (!bytes) throw new Error('Invalid image chunk')
      if (request.offset === 0) stagedImage = { offset: 0, parts: [] }
      if (stagedImage?.offset !== request.offset || request.offset + bytes.length > cap) {
        stagedImage = undefined
        throw new BridgeNativeVerbRefusedError('native_media_range', 'Invalid staged image offset')
      }
      stagedImage.parts.push(bytes)
      stagedImage.offset += bytes.length
      return {}
    }
    const { source, operation } = request
    let bytes, mime
    if (source.kind === 'staged') {
      const staged = stagedImage
      stagedImage = undefined
      if (!staged || staged.offset !== source.byteLength) throw new Error('Staged image incomplete')
      bytes = new Uint8Array(staged.offset)
      let offset = 0
      for (const chunk of staged.parts) { bytes.set(chunk, offset); offset += chunk.length }
      mime = source.mime
    } else {
      const url = new URL(source.url)
      if (url.protocol !== 'https:' || url.username || url.password) throw new Error('Only HTTPS image links are supported')
      const request = http.createHttp()
      try {
        const response = await request.request(url.href, { expectDataType: http.HttpDataType.ARRAY_BUFFER, maxLimit: cap })
        if (response.responseCode !== 200 || !(response.result instanceof ArrayBuffer)) throw new Error('Could not read image')
        bytes = new Uint8Array(response.result)
        const header = Object.entries(response.header).find(([key]) => key.toLowerCase() === 'content-type')?.[1]
        mime = String(header ?? '').split(';')[0].trim().toLowerCase()
      } finally { request.destroy() }
    }
    return presentImage(operation, bytes, mime, current)
  }

  async function presentImage(operation, bytes, mime, current = requireActive) {
    current()
    if (!bytes?.length || bytes.length > cap || !isKnownRasterImageMimeType(mime)) throw new Error('Incompatible image')
    assertRasterImagePreviewWithinLimits(bytes, mime)
    if (operation === 'copy') {
      const source = image.createImageSource(bytes.buffer)
      try {
        const pixelMap = await source.createPixelMap()
        try {
          current()
          await clipboard().setData(pasteboard.createData(pasteboard.MIMETYPE_PIXELMAP, pixelMap))
        } finally { await pixelMap.release() }
      } finally { await source.release() }
    } else {
      const extension = mobileFileExtensionForMime(mime)
      const path = `${context.cacheDir}/orca-share-${util.generateRandomUUID()}.${extension}`
      let retain = false
      try {
        writeNew(path, bytes)
        const uri = fileUri.getUriFromPath(path)
        if (operation === 'save') {
          const [destination] = await photos.getPhotoAccessHelper(context).showAssetsCreationDialog([uri], [
            { title: 'Orca', fileNameExtension: extension, photoType: photos.PhotoType.IMAGE, subtype: photos.PhotoSubtype.DEFAULT }
          ])
          if (!destination) return { cancelled: true }
          const file = fs.openSync(destination, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC)
          try { await fs.copyFile(path, file.fd) } finally { fs.closeSync(file) }
        } else {
          await new systemShare.ShareController(new systemShare.SharedData({ utd: 'general.image', uri, title: 'Orca' })).show(context, {})
          // Keep the URI available after the panel is shown, until the next image share.
          if (lastSharedImage) discard(lastSharedImage)
          lastSharedImage = path
          retain = true
        }
      } finally { if (!retain) discard(path) }
    }
    return {}
  }

  return {
    async actOnImage(uri, operation, alive) {
      const current = () => {
        requireActive()
        if (!alive() || AppState.currentState !== 'active') throw new Error('图片预览已关闭。')
      }
      current()
      if (!['copy', 'save', 'share'].includes(operation)) throw new Error('此图片操作不可用。')
      if (/^data:/i.test(uri)) {
        if (uri.length > Math.ceil(cap / 3) * 4 + 256) throw new Error('图片过大。')
        const data = readRasterImageDataUri(uri)
        if (!data) throw new Error('此图片格式不支持。')
        const base64 = data.base64.padEnd(Math.ceil(data.base64.length / 4) * 4, '=')
        return presentImage(operation, decodeCanonicalBase64Bytes(base64), data.mimeType, current)
      }
      const url = new URL(uri)
      if (isSvgFilePath(url.pathname)) throw new Error('此图片格式不支持。')
      return imageAction({ source: { kind: 'url', url: uri }, operation }, current)
    },
    openFileMedia,
    async pickTextFile(maxBytes) {
      requireActive()
      const options = new picker.DocumentSelectOptions()
      options.maxSelectNumber = 1
      const [uri] = await new picker.DocumentViewPicker(context).select(options)
      if (!uri) return null
      requireActive()
      const file = providerFile(uri)
      const size = file.size
      if (size < 1 || size > maxBytes) throw new Error('设置文件为空或过大。')
      const reader = file.open()
      try {
        const bytes = reader.readBytesSync(size + 1)
        if (bytes.length !== size) throw new Error('文件已变更，请重新选择。')
        return new TextDecoder().decode(bytes)
      } finally { reader.close() }
    },
    async serve(verb, params) {
      requireActive()
      if (verb.startsWith('native.media.')) return media.serve(verb, params)
      if (verb.startsWith('native.audio.')) return microphone.serve(verb, params)
      switch (verb) {
        case 'native.clipboard.write':
          await clipboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, params.value))
          return { written: true }
        case 'native.clipboard.read': return { value: (await clipboard().getData()).getPrimaryText() ?? '' }
        case 'native.pdf.view': return openFileMedia({ ...params, mimeType: PDF_MIME_TYPE })
        case 'native.image.act': return imageAction(params)
        default: throw new Error('Unsupported device capability')
      }
    },
    background: () => microphone.stop(),
    dispose() {
      active = false
      microphone.stop()
      media.dispose()
      mediaAbort?.abort()
      stagedImage = undefined
    }
  }
}
