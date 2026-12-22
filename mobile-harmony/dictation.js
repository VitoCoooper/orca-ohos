import { randomUUID } from './platform/crypto.js'
import storage from './platform/storage.js'
import {
  isNativeSpeechAvailable,
  NATIVE_SPEECH_CHUNK_BYTES,
  NATIVE_SPEECH_MAX_SECONDS,
  NativeSpeechUnavailableError,
  startNativeSpeechSession
} from './platform/speech.js'
import { dictationSessionStart, dictationAudioChunkSend } from 'orca-upstream/mobile/src/dictation/mobile-dictation-operations'
import { cancelDesktopDictation, finishDesktopDictation } from 'orca-upstream/mobile/src/hooks/mobile-dictation-desktop-start'
import { DICTATION_SAMPLE_RATE, MAX_DICTATION_AUDIO_CHUNK_BYTES, MAX_DICTATION_AUDIO_SECONDS } from 'orca-upstream/src/shared/rpc-contract/speech/speech-params'
import { base64DecodedByteLength } from 'orca-upstream/src/shared/agent-session/agent-session-attachments'
import { decodeCanonicalBase64Bytes } from 'orca-upstream/mobile/src/transport/encryption/base64-byte-codec'

async function readDictationEnginePreference() {
  try {
    const value = await storage.getItem('orca:dictationEngine')
    return ['auto', 'phone', 'computer'].includes(value) ? value : 'auto'
  } catch {
    return 'auto'
  }
}

export function createDictation(client, device, worktreeId, report) {
  let active = null

  const stopMic = () => device.serve('native.audio.stop', {})
  async function cancel() {
    const run = active
    if (!run) return
    active = null
    clearTimeout(run.timer)
    if (run.native) {
      run.native.cancel()
      await Promise.allSettled([stopMic()])
    } else {
      await Promise.allSettled([stopMic(), run.desktopStarted ? cancelDesktopDictation(client, run.id) : Promise.resolve()])
    }
  }

  async function feed(run, audio) {
    if (run !== active) return
    if (audio.droppedBytes) throw new Error('录音缓冲区已满，请重试。')
    if (!audio.base64) return
    if (run.native) {
      const bytes = decodeCanonicalBase64Bytes(audio.base64)
      run.bytes += bytes.length
      if (run.bytes / (run.rate * 2) > NATIVE_SPEECH_MAX_SECONDS) {
        throw new Error('已达到本机离线语音识别单次时长上限（58 秒）。')
      }
      run.native.write(bytes)
      return
    }
    run.bytes += base64DecodedByteLength(audio.base64)
    if (run.bytes / (run.rate * 2) > MAX_DICTATION_AUDIO_SECONDS) throw new Error('录音超过桌面允许的时长。')
    const reply = await dictationAudioChunkSend.request(client, { dictationId: run.id, audioBase64: audio.base64,
      sampleRate: run.rate, seq: run.sequence++ }, { failWhenDisconnected: true, timeoutMs: 12000 })
    dictationAudioChunkSend.interpret(reply)
  }

  function poll(run) {
    if (active !== run || run.finishing) return
    const interval = run.native ? 40 : 240
    const maxBytes = run.native ? NATIVE_SPEECH_CHUNK_BYTES * 8 : MAX_DICTATION_AUDIO_CHUNK_BYTES
    run.timer = setTimeout(() => {
      run.pending = device.serve('native.audio.read', { maxBytes }).then((audio) => {
        if (active !== run || run.finishing && !audio.recording) return
        if (!audio.recording || audio.interruption) throw new Error('录音中断，请重试。')
        return feed(run, audio)
      })
      run.pending.then(() => poll(run), (error) => {
        if (active !== run || run.finishing) return
        void cancel()
        report(error.message || '语音转写中断。')
      })
    }, interval)
  }

  async function startDesktopBackend(run) {
    const reply = await dictationSessionStart.request(client, { dictationId: run.id, worktreeId },
      { failWhenDisconnected: true, timeoutMs: 12000 })
    if (active !== run) { void cancelDesktopDictation(client, run.id); return }
    dictationSessionStart.interpret(reply)
    run.desktopStarted = true
  }

  return {
    async start(onPartial) {
      if (active) throw new Error('语音转写已经开始。')
      const preference = await readDictationEnginePreference()
      const nativeReady = isNativeSpeechAvailable()
      const wantNative = preference === 'phone' || (preference === 'auto' && nativeReady)
      if (preference === 'phone' && !nativeReady) {
        throw new Error('当前设备不支持系统离线语音识别。')
      }
      if (!wantNative && client.getState() !== 'connected') {
        throw new Error('请先连接桌面。')
      }
      const run = {
        id: randomUUID(),
        rate: DICTATION_SAMPLE_RATE,
        sequence: 0,
        bytes: 0,
        pending: Promise.resolve(),
        finishing: false,
        native: null,
        desktopStarted: false
      }
      active = run
      try {
        const capture = await device.serve('native.audio.start', {
          sampleRate: DICTATION_SAMPLE_RATE,
          source: 'voice_recognition'
        })
        if (active !== run) return
        if (!capture.started) {
          throw new Error(capture.permission === 'denied' ? '请在系统设置中允许 Orca 使用麦克风。' : '无法启动麦克风。')
        }
        run.rate = capture.sampleRate
        if (wantNative) {
          try {
            run.native = await startNativeSpeechSession({
              id: run.id,
              onPartial: (text) => {
                if (active !== run) return
                onPartial?.(text)
              },
              onError: (message) => {
                if (active !== run || run.finishing) return
                void cancel()
                report(message || '本机语音识别中断。')
              }
            })
            if (active !== run) {
              run.native.cancel()
              return
            }
          } catch (error) {
            if (error instanceof NativeSpeechUnavailableError && preference === 'auto' && client.getState() === 'connected') {
              await startDesktopBackend(run)
            } else {
              throw error
            }
          }
        } else {
          await startDesktopBackend(run)
        }
        poll(run)
      } catch (error) {
        if (active === run) await cancel()
        throw error
      }
    },
    async finish() {
      const run = active
      if (!run || run.finishing) return ''
      run.finishing = true
      clearTimeout(run.timer)
      try {
        const [audio] = await Promise.all([stopMic(), run.pending])
        if (active !== run) return ''
        await feed(run, audio)
        if (run.native) {
          const text = await run.native.finish()
          if (active !== run) return ''
          active = null
          return typeof text === 'string' ? text.trim() : ''
        }
        const result = await finishDesktopDictation(client, run.id, run.bytes / (run.rate * 2))
        if (active !== run) return ''
        active = null
        return typeof result?.text === 'string' ? result.text.trim() : ''
      } catch (error) {
        if (active === run) await cancel()
        throw error
      }
    },
    cancel
  }
}
