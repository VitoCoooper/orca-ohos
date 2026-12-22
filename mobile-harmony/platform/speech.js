import hilog from '@ohos.hilog'
import speechRecognizer from '@hms.ai.speechRecognizer'

export const NATIVE_SPEECH_CHUNK_BYTES = 1280
export const NATIVE_SPEECH_MIN_CHUNK_BYTES = 640
export const NATIVE_SPEECH_MAX_SECONDS = 58

export class NativeSpeechUnavailableError extends Error {
  constructor(message = '当前设备不支持系统离线语音识别。', cause = undefined) {
    super(message)
    this.name = 'NativeSpeechUnavailableError'
    this.cause = cause
  }
}

function logSpeech(level, msg) {
  try {
    if (level === 'error') hilog.error(0x0000, 'OrcaMobile', 'speech %{public}s', msg)
    else hilog.info(0x0000, 'OrcaMobile', 'speech %{public}s', msg)
  } catch {}
}

export function isNativeSpeechAvailable() {
  try {
    if (typeof speechRecognizer?.createEngine !== 'function') return false
    if (typeof canIUse === 'function') {
      return canIUse('SystemCapability.AI.SpeechRecognizer')
    }
    return true
  } catch {
    return false
  }
}

export function concatBytes(chunks, total) {
  const out = new Uint8Array(total)
  let offset = 0
  for (const chunk of chunks) {
    out.set(chunk, offset)
    offset += chunk.length
  }
  return out
}

export function normalizeSpeechSessionId(id) {
  const cleaned = String(id ?? '').replace(/[^a-zA-Z0-9_-]/g, '')
  return cleaned || 'orca-dictation'
}

export async function startNativeSpeechSession({ id, onPartial, onError }) {
  if (!isNativeSpeechAvailable()) {
    throw new NativeSpeechUnavailableError()
  }
  const sessionId = normalizeSpeechSessionId(id)
  let engine
  try {
    engine = await speechRecognizer.createEngine({
      language: 'zh-CN',
      online: 1,
      extraParams: {
        locate: 'CN',
        recognizerMode: 'short'
      }
    })
  } catch (error) {
    logSpeech('error', `createEngine failed code=${error?.code ?? 0}`)
    throw new NativeSpeechUnavailableError('无法初始化系统离线语音识别引擎。', error)
  }

  let closed = false
  let finished = false
  let engineCompleted = false
  let resolveDone
  let doneTimer
  const done = new Promise((resolve) => { resolveDone = resolve })
  const finalized = []
  let partial = ''
  let lastPartial = ''
  let lastEmitted = ''
  let pending = []
  let pendingBytes = 0
  let lastError = null

  const assembledText = () => [...finalized, partial || lastPartial].join('').trim()

  const emitPartial = () => {
    const current = assembledText()
    if (current !== lastEmitted) {
      lastEmitted = current
      onPartial?.(current)
    }
  }

  const settle = () => {
    if (doneTimer) {
      clearTimeout(doneTimer)
      doneTimer = undefined
    }
    resolveDone()
  }

  const shutdown = () => {
    if (closed) return
    closed = true
    try {
      engine.shutdown()
    } catch {}
  }

  const emitChunk = (bytes) => {
    if (closed || engineCompleted) return
    try {
      engine.writeAudio(sessionId, bytes)
    } catch (error) {
      if (!finished) {
        lastError = error
        logSpeech('error', `writeAudio failed code=${error?.code ?? 0}`)
        onError?.(error?.message || '语音数据写入失败。')
      }
    }
  }

  const drainFrames = (flushTail) => {
    while (pendingBytes >= NATIVE_SPEECH_CHUNK_BYTES) {
      const merged = concatBytes(pending, pendingBytes)
      emitChunk(merged.slice(0, NATIVE_SPEECH_CHUNK_BYTES))
      const rest = merged.slice(NATIVE_SPEECH_CHUNK_BYTES)
      pending = rest.length > 0 ? [rest] : []
      pendingBytes = rest.length
    }
    if (flushTail && pendingBytes > 0) {
      const merged = concatBytes(pending, pendingBytes)
      pending = []
      pendingBytes = 0
      let offset = 0
      while (offset < merged.length) {
        const remaining = merged.length - offset
        const frameSize = remaining >= NATIVE_SPEECH_CHUNK_BYTES ? NATIVE_SPEECH_CHUNK_BYTES : NATIVE_SPEECH_MIN_CHUNK_BYTES
        if (remaining >= frameSize) {
          emitChunk(merged.slice(offset, offset + frameSize))
          offset += frameSize
        } else {
          const padded = new Uint8Array(NATIVE_SPEECH_MIN_CHUNK_BYTES)
          padded.set(merged.subarray(offset), 0)
          emitChunk(padded)
          offset = merged.length
        }
      }
    }
  }

  engine.setListener({
    onStart() {
      logSpeech('info', 'onStart')
    },
    onEvent(_sid, eventCode) {
      logSpeech('info', `onEvent code=${eventCode}`)
    },
    onResult(sid, result) {
      if (sid && sid !== sessionId) return
      const text = typeof result?.result === 'string' ? result.result.trim() : ''
      logSpeech('info', `onResult final=${result?.isFinal === true} last=${result?.isLast === true} len=${text.length}`)
      if (result?.isFinal) {
        if (text) {
          finalized.push(text)
        } else if (partial || lastPartial) {
          // CoreSpeechKit on HarmonyOS may emit an empty final packet after VAD pause or finish().
          // Preserve the last non-empty partial clause so spoken words are never dropped.
          finalized.push(partial || lastPartial)
        }
        partial = ''
        lastPartial = ''
      } else if (text) {
        partial = text
        lastPartial = text
      }
      emitPartial()
    },
    onComplete(sid) {
      if (sid && sid !== sessionId) return
      engineCompleted = true
      logSpeech('info', `onComplete totalLen=${assembledText().length}`)
      settle()
    },
    onError(sid, code, message) {
      if (sid && sid !== sessionId) return
      logSpeech('error', `onError code=${code}`)
      lastError = new Error(message || `语音识别失败（${code}）。`)
      settle()
      if (!finished) {
        onError?.(lastError.message)
      }
    }
  })

  try {
    engine.startListening({
      sessionId,
      audioInfo: {
        audioType: 'pcm',
        sampleRate: 16000,
        soundChannel: 1,
        sampleBit: 16
      },
      extraParams: {
        online: 1
      }
    })
    logSpeech('info', 'startListening ok')
  } catch (error) {
    logSpeech('error', `startListening failed code=${error?.code ?? 0}`)
    shutdown()
    throw new NativeSpeechUnavailableError('无法启动系统离线语音识别。', error)
  }

  return {
    write(bytes) {
      if (closed || finished || !bytes || bytes.length === 0) return
      pending.push(bytes)
      pendingBytes += bytes.length
      drainFrames(false)
    },
    async finish() {
      if (closed || finished) return assembledText()
      finished = true
      if (!engineCompleted) {
        drainFrames(true)
        try {
          engine.finish(sessionId)
        } catch {
          settle()
        }
        await new Promise((resolve) => {
          doneTimer = setTimeout(resolve, 5000)
          void done.then(resolve)
        })
      }
      shutdown()
      const text = assembledText()
      if (!text && lastError) {
        throw lastError
      }
      return text
    },
    cancel() {
      if (closed) return
      finished = true
      pending = []
      pendingBytes = 0
      try {
        engine.cancel(sessionId)
      } catch {}
      settle()
      shutdown()
    }
  }
}
