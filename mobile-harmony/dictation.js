import { randomUUID } from './platform/crypto.js'
import { dictationSessionStart, dictationAudioChunkSend } from 'orca-upstream/mobile/src/dictation/mobile-dictation-operations'
import { cancelDesktopDictation, finishDesktopDictation } from 'orca-upstream/mobile/src/hooks/mobile-dictation-desktop-start'
import { DICTATION_SAMPLE_RATE, MAX_DICTATION_AUDIO_CHUNK_BYTES, MAX_DICTATION_AUDIO_SECONDS } from 'orca-upstream/src/shared/rpc-contract/speech/speech-params'
import { base64DecodedByteLength } from 'orca-upstream/src/shared/agent-session/agent-session-attachments'

export function createDictation(client, device, worktreeId, report) {
  let active = null

  const stopMic = () => device.serve('native.audio.stop', {})
  async function cancel() {
    const run = active
    if (!run) return
    active = null
    clearTimeout(run.timer)
    await Promise.allSettled([stopMic(), cancelDesktopDictation(client, run.id)])
  }

  async function upload(run, audio) {
    if (run !== active) return
    if (audio.droppedBytes) throw new Error('录音缓冲区已满，请重试。')
    if (!audio.base64) return
    run.bytes += base64DecodedByteLength(audio.base64)
    if (run.bytes / (run.rate * 2) > MAX_DICTATION_AUDIO_SECONDS) throw new Error('录音超过桌面允许的时长。')
    const reply = await dictationAudioChunkSend.request(client, { dictationId: run.id, audioBase64: audio.base64,
      sampleRate: run.rate, seq: run.sequence++ }, { failWhenDisconnected: true, timeoutMs: 12000 })
    dictationAudioChunkSend.interpret(reply)
  }

  function poll(run) {
    if (active !== run || run.finishing) return
    run.timer = setTimeout(() => {
      run.pending = device.serve('native.audio.read', { maxBytes: MAX_DICTATION_AUDIO_CHUNK_BYTES }).then((audio) => {
        if (active !== run || run.finishing && !audio.recording) return
        if (!audio.recording || audio.interruption) throw new Error('录音中断，请重试。')
        return upload(run, audio)
      })
      run.pending.then(() => poll(run), (error) => {
        if (active !== run || run.finishing) return
        void cancel()
        report(error.message || '语音转写中断。')
      })
    }, 240)
  }

  return {
    async start() {
      if (active) throw new Error('语音转写已经开始。')
      if (client.getState() !== 'connected') throw new Error('请先连接桌面。')
      const run = { id: randomUUID(), rate: DICTATION_SAMPLE_RATE, sequence: 0, bytes: 0, pending: Promise.resolve(), finishing: false }
      active = run
      try {
        const capture = await device.serve('native.audio.start', { sampleRate: DICTATION_SAMPLE_RATE })
        if (active !== run) return
        if (!capture.started) {
          throw new Error(capture.permission === 'denied' ? '请在系统设置中允许 Orca 使用麦克风。' : '无法启动麦克风。')
        }
        run.rate = capture.sampleRate
        const reply = await dictationSessionStart.request(client, { dictationId: run.id, worktreeId },
          { failWhenDisconnected: true, timeoutMs: 12000 })
        if (active !== run) { void cancelDesktopDictation(client, run.id); return }
        dictationSessionStart.interpret(reply)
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
        await upload(run, audio)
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
