import { PredictiveEchoEngine } from 'orca-upstream/src/shared/terminal/predictive-echo/engine'
import { createDocumentGridSnapshot } from 'orca-upstream/mobile/src/terminal/document/engine/predictive-echo-snapshot'
import { Terminal } from '@xterm/headless'
import { createTerminalOutputAck } from 'orca-upstream/mobile/src/terminal/output-flow/terminal-output-ack'
import { encodeTerminalKeyForModes } from 'orca-upstream/mobile/src/terminal/key-input/terminal-key-mode-encoding'
import { isTerminalWordSeparator } from 'orca-upstream/src/shared/terminal/input/terminal-word-separator'
import { readTerminalSendAcknowledgment } from 'orca-upstream/src/shared/terminal/pty/lifecycle/terminal-send-acknowledgment'

const ansi = ['#242424', '#EF7772', '#9CCD87', '#E6BE70', '#8BB3F9', '#C9A4EB', '#80D1D2', '#D0D0D0',
  '#777777', '#FF9792', '#B1DF95', '#F5D98D', '#A7C6FF', '#DEBBFF', '#A4E8E9', '#FFFFFF']
const hex = (value) => '#' + value.toString(16).padStart(6, '0')
const channel = (value) => value === 0 ? 0 : 55 + 40 * value

function palette(index) {
  if (index < 16) return ansi[index]
  if (index >= 232) return hex((8 + (index - 232) * 10) * 0x010101)
  const cube = index - 16
  return hex(channel(Math.floor(cube / 36)) * 0x10000 + channel(Math.floor(cube / 6) % 6) * 0x100 + channel(cube % 6))
}

function readRow(terminal, line) {
  const runs = []
  const buffer = terminal.buffer.active
  const row = buffer.getLine(line)
  if (!row) return runs
  const cell = buffer.getNullCell()
  for (let column = 0; column < terminal.cols; column += 1) {
    row.getCell(column, cell)
    const width = cell.getWidth()
    if (width === 0) continue
    let fg = cell.isFgDefault() ? '#E2E2E2' : cell.isFgRGB() ? hex(cell.getFgColor()) : palette(cell.getFgColor())
    let bg = cell.isBgDefault() ? '#121212' : cell.isBgRGB() ? hex(cell.getBgColor()) : palette(cell.getBgColor())
    if (cell.isInverse()) [fg, bg] = [bg, fg]
    const font = `${cell.isItalic() ? 'italic ' : ''}${cell.isBold() ? 'bold ' : ''}`
    const underline = Boolean(cell.isUnderline())
    const text = cell.isInvisible() ? ' ' : cell.getChars() || ' '
    const previous = runs[runs.length - 1]
    if (width === 1 && /^[\x20-\x7e]$/.test(text) && previous?.ascii &&
        previous.fg === fg && previous.bg === bg && previous.font === font && previous.underline === underline) {
      previous.width += width
      previous.text += text
    } else {
      runs.push({ column, width, text, fg, bg, font, underline, ascii: width === 1 && /^[\x20-\x7e]$/.test(text) })
    }
  }
  return runs
}

function cellRange(line, column) {
  let cell = line.getCell(column)
  while (column > 0 && cell?.getWidth() === 0) cell = line.getCell(--column)
  return { left: column, right: column + Math.max(1, cell?.getWidth() ?? 1) - 1, chars: cell?.getChars() ?? '' }
}

function wordRange(line, col, cols) {
  const cell = cellRange(line, col)
  const pressed = cell.chars || ' '
  const joins = (chars) => pressed === ' ' ? (chars || ' ') === ' ' : !!chars && !isTerminalWordSeparator(chars)
  let { left, right } = cell
  while (left > 0) {
    const before = cellRange(line, left - 1)
    if (!joins(before.chars)) break
    left = before.left
  }
  while (right + 1 < cols) {
    const next = cellRange(line, right + 1)
    if (!joins(next.chars)) break
    right = next.right
  }
  return { left, right }
}

function readText(buffer, cols, start, end) {
  const lines = []
  for (let row = start.row; row <= end.row; row++) {
    const line = buffer.getLine(row)
    const first = row === start.row ? start.col : 0
    const last = row === end.row ? end.col + 1 : cols
    const text = line?.translateToString(true, first, last) ?? ''
    if (line?.isWrapped && lines.length) lines[lines.length - 1] += text
    else lines.push(text)
  }
  return lines.join('\n')
}

const span = (value, fallback, max) => Number.isInteger(value) && value >= 2 ? Math.min(value, max) : fallback

export function openTerminal(client, clientId, handle, incarnationId, cols, rows, publish) {
  let terminal = new Terminal({ allowProposedApi: true, cols, rows, scrollback: 3000 })
  let frameTimer
  let disposed = false
  let revision = 0
  let viewport = { cols, rows }
  let initialized = false
  let streamId = null
  let stopStream
  let outputAttempt = 0
  let outputGeneration
  let outputError = ''
  let scrollPastViewport = 0
  const actor = { id: clientId, type: 'mobile' }
  const writer = { writeWithParseAck: (data, onParsed) => terminal.write(data, onParsed) }
  const acknowledgements = createTerminalOutputAck({ client, terminal: writer,
    capabilities: { terminalBinaryStream: 1 }, isCurrent: () => !disposed })
  const pendingOutput = new Set()

  let selection
  let echo
  let grid = createDocumentGridSnapshot(terminal)
  let expiry

  function resetEcho() {
    clearTimeout(expiry)
    if (echo?.getOverlayState().visible) scheduleFrame()
    echo?.reset()
  }

  function expireEcho() {
    clearTimeout(expiry)
    const due = echo?.getNextDeadlineAt()
    if (due == null) return
    expiry = setTimeout(() => {
      echo.expireStale(Date.now(), grid)
      scheduleFrame()
      expireEcho()
    }, Math.max(1, due - Date.now()))
  }

  function clearSelection() {
    if (!selection) return false
    selection.anchor?.marker?.dispose()
    selection?.focus?.marker?.dispose()
    selection = undefined
    return true
  }

  function point(row, col) {
    const buffer = terminal.buffer.active
    return { row, col, marker: buffer.type === 'normal' ? terminal.registerMarker(row - buffer.baseY - buffer.cursorY) : null }
  }

  function selectedRange() {
    if (!selection) return null
    const buffer = terminal.buffer.active
    if (selection.type !== buffer.type || selection.cols !== terminal.cols ||
        selection.anchor?.marker?.isDisposed || selection.focus?.marker?.isDisposed) {
      clearSelection()
      return null
    }
    if (selection.all) return { start: { row: 0, col: 0 }, end: { row: buffer.length - 1, col: terminal.cols - 1 } }
    const a = { row: selection.anchor.marker?.line ?? selection.anchor.row, col: selection.anchor.col }
    const b = { row: selection.focus.marker?.line ?? selection.focus.row, col: selection.focus.col }
    if (a.row >= buffer.length || b.row >= buffer.length) { clearSelection(); return null }
    return a.row < b.row || (a.row === b.row && a.col <= b.col) ? { start: a, end: b } : { start: b, end: a }
  }

  function scheduleFrame() {
    if (frameTimer !== undefined || disposed) return
    frameTimer = setTimeout(() => {
      frameTimer = undefined
      if (!disposed) publish(++revision)
    }, 16)
  }

  function receive(event) {
    if (disposed || !event) return
    if (event.type !== 'data') resetEcho()
    if (event.type === 'end' || event.type === 'error') {
      clearSelection()
      outputError = event.error?.message || event.message || '终端输出已中断。'
      scheduleFrame()
      return
    }
    if (event.type === 'subscribed') {
      clearSelection()
      scheduleFrame()
      initialized = false
      streamId = null
      acknowledgements.start(event)
      return
    }
    if (event.type === 'scrollback' || event.type === 'resized') {
      if (event.type === 'scrollback' && initialized && Number.isSafeInteger(event.streamId) && event.streamId === streamId) return
      clearSelection()
      const w = span(event.cols, terminal.cols, 1000)
      const h = span(event.rows, terminal.rows, 500)
      if (typeof event.serialized === 'string' && event.serialized.length <= 4 * 1024 * 1024) {
        const previousBuffer = terminal.buffer.active
        const back = previousBuffer.baseY - previousBuffer.viewportY
        for (const settle of pendingOutput) settle()
        pendingOutput.clear()
        terminal.dispose()
        const replacement = new Terminal({ allowProposedApi: true, cols: w, rows: h, scrollback: 3000 })
        terminal = replacement
        grid = createDocumentGridSnapshot(terminal)
        terminal.write(event.serialized, () => {
          if (disposed || replacement !== terminal) return
          replacement.scrollLines(-back)
          scheduleFrame()
        })
      } else {
        terminal.resize(w, h)
        scheduleFrame()
      }
      if (event.type === 'scrollback') {
        initialized = true
        streamId = event.streamId
      }
      return
    }
    if (event.type !== 'data' || typeof event.chunk !== 'string' || !event.chunk.length) return
    const settling = acknowledgements.owe(event)
    const current = terminal
    if (settling) pendingOutput.add(settling)
    writer.writeWithParseAck(event.chunk, () => {
      if (!disposed && settling && pendingOutput.delete(settling)) settling()
      if (current === terminal && !disposed) {
        echo?.reconcile(grid, Date.now())
        scheduleFrame()
      }
    })
  }

  function stopOutput() {
    resetEcho()
    outputAttempt += 1
    stopStream?.()
    stopStream = undefined
    acknowledgements.start({})
    pendingOutput.clear()
    initialized = false
    streamId = null
  }

  function subscribeOutput() {
    if (disposed || stopStream || client.getState() !== 'connected') return
    outputError = ''
    const attempt = ++outputAttempt
    const generation = client.getGeneration()
    outputGeneration = generation
    try {
      stopStream = client.subscribe('terminal.subscribe', {
        terminal: handle, client: actor, viewport, capabilities: acknowledgements.capabilities, snapshotByteBudget: 512 * 1024
      }, (event) => {
        if (attempt === outputAttempt && generation === client.getGeneration()) receive(event)
      })
    } catch (error) {
      receive({ type: 'error', message: error.message })
    }
    scheduleFrame()
  }

  const stopState = client.onStateChange((state) => {
    if (state === 'connected' && stopStream && outputGeneration === client.getGeneration()) return
    stopOutput()
    if (state === 'connected') subscribeOutput()
  })
  subscribeOutput()

  return {
    setEcho(mode, style) {
      resetEcho()
      echo = mode === 'off' ? undefined : new PredictiveEchoEngine({ mode, style })
    },
    frame(back, count) {
      const buffer = terminal.buffer.active
      const height = Math.min(500, Math.max(1, count))
      // A negative offset reads the current viewport without changing its scroll position.
      if (back >= 0) {
        terminal.scrollToLine(buffer.baseY - back)
        // A keyboard can leave room for fewer rows than the desktop PTY has.
        scrollPastViewport = Math.max(0, back - buffer.baseY)
      }
      scrollPastViewport = Math.min(scrollPastViewport, Math.max(0, terminal.rows - height))
      const end = buffer.length - (buffer.baseY - buffer.viewportY) - scrollPastViewport
      const start = Math.max(0, end - height)
      const lines = []
      for (let row = start; row < end; row += 1) lines.push({ runs: readRow(terminal, row) })
      // 预测只覆盖绘制帧，终端缓冲区、选区和复制始终使用桌面已确认的内容。
      const overlay = echo?.getOverlayState()
      const predict = overlay?.visible && !selection && end === buffer.length
      if (predict) {
        for (const cell of overlay.cells) {
          const line = lines[buffer.baseY + cell.row - start]
          line?.runs.push({ column: cell.col, width: 1, text: cell.kind === 'erase' ? ' ' : cell.char,
            font: '', fg: overlay.style === 'dim' ? '#90929d' : '#E2E2E2', bg: '#1A1B26',
            underline: overlay.style === 'underline', predicted: true })
        }
      }
      return {
        lines, cols: terminal.cols, available: buffer.length, startRow: start, selection: selectedRange(),
        cursorCol: predict ? overlay.cursorCol : buffer.cursorX,
        cursorRow: buffer.baseY + (predict ? overlay.cursorRow : buffer.cursorY) - start, outputError
      }
    },
    retryOutput() {
      if (!outputError || client.getState() !== 'connected') return
      stopOutput()
      subscribeOutput()
    },
    selectWord(row, col) {
      const buffer = terminal.buffer.active
      const line = buffer.getLine(row)
      if (!line || col < 0 || col >= terminal.cols) return false
      const { left, right } = wordRange(line, col, terminal.cols)
      clearSelection()
      selection = { type: buffer.type, cols: terminal.cols, anchor: point(row, left), focus: point(row, right) }
      return true
    },
    moveSelection(movingStart, row, col) {
      const range = selectedRange()
      const buffer = terminal.buffer.active
      const line = buffer.getLine(row)
      if (!range || !line) return movingStart
      const fixed = movingStart ? range.end : range.start
      const cell = cellRange(line, Math.max(0, Math.min(terminal.cols - 1, col)))
      const nextStart = row < fixed.row || (row === fixed.row && cell.left < fixed.col)
      const fixedCell = cellRange(buffer.getLine(fixed.row), fixed.col)
      const start = nextStart ? point(row, cell.left) : point(fixed.row, fixedCell.left)
      const end = nextStart ? point(fixed.row, fixedCell.right) : point(row, cell.right)
      clearSelection()
      selection = { type: buffer.type, cols: terminal.cols, anchor: start, focus: end }
      return nextStart
    },
    selectAll() {
      clearSelection()
      const buffer = terminal.buffer.active
      selection = { type: buffer.type, cols: terminal.cols, all: true }
    },
    clearSelection,
    selectionText() {
      const range = selectedRange()
      return range ? readText(terminal.buffer.active, terminal.cols, range.start, range.end) : ''
    },
    resize(cols, rows) {
      if (disposed || (viewport.cols === cols && viewport.rows === rows)) return
      viewport = { cols, rows }
      if (client.getState() !== 'connected') return
      client.updateTerminalSubscriptionViewport(handle, viewport)
      void client.sendRequest('terminal.updateViewport', { terminal: handle, client: actor, viewport },
        { failWhenDisconnected: true }).catch(() => {})
    },
    async send(text, enter, rawKey = false, suffixKey = '') {
      if (disposed) throw new Error('终端已关闭。')
      if (!text && !enter) return
      const generation = client.getGeneration()
      const beforeSend = () => {
        if (disposed || client.getState() !== 'connected' || generation !== client.getGeneration()) {
          throw new Error('终端连接已变更，输入未发送。')
        }
      }
      beforeSend()
      const modes = { kittyKeyboardFlags: 0, applicationCursorKeysMode: terminal.modes.applicationCursorKeysMode }
      const input = rawKey ? encodeTerminalKeyForModes(text, modes) : text + encodeTerminalKeyForModes(suffixKey, modes)
      const started = Date.now()
      if (echo && !enter && initialized && !selection) {
        const overlay = echo.onUserInput({ data: input, now: started }, grid)
        if (overlay.visible) scheduleFrame()
        expireEcho()
      } else resetEcho()
      const reply = await client.sendRequest('terminal.send', {
        terminal: handle, ...(incarnationId ? { expectedIncarnationId: incarnationId } : {}),
        text: input, enter, client: actor, viewport, requireWriteSettlement: true
      }, { failWhenDisconnected: true, budgetSpansConnect: true, beforeSend }).catch((error) => {
        resetEcho()
        throw error
      })
      if (!reply.ok || readTerminalSendAcknowledgment(reply.result) !== 'accepted') resetEcho()
      else if (generation === client.getGeneration()) echo?.recordRttSample(Date.now() - started)
      if (!reply.ok) throw new Error(reply.error?.message || '桌面没有确认输入，请在终端核对。')
      const delivery = readTerminalSendAcknowledgment(reply.result)
      if (delivery === 'refused') throw new Error('桌面拒绝了终端输入。')
      if (delivery !== 'accepted') throw new Error('桌面没有确认输入，请在终端核对。')
    },
    dispose() {
      if (disposed) return
      disposed = true
      clearSelection()
      clearTimeout(frameTimer)
      stopState()
      stopOutput()
      terminal.dispose()
    }
  }
}
