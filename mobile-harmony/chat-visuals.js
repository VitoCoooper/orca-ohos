import util from '@ohos.util'
import { isNativeChatVisualFileName, NATIVE_CHAT_VISUAL_MAX_BYTES } from 'orca-upstream/src/shared/native-chat/visuals/native-chat-visual-directive'
import { readMobileNativeChatVisual } from 'orca-upstream/mobile/src/session/native-chat/visual/mobile-native-chat-visual-read'
import { readSvgIntrinsicSize } from 'orca-upstream/src/shared/file-preview/svg-document'

// shortcut: render self-contained SVG charts, extend when the desktop has a rendered-frame protocol for HTML and scripts.
const shapes = new Set('svg g path rect circle ellipse line polyline polygon text tspan title desc'.split(' '))
const attributes = new Set('xmlns viewBox width height x y x1 x2 y1 y2 cx cy r rx ry d points transform fill fill-rule fill-opacity stroke stroke-width stroke-opacity stroke-linecap stroke-linejoin stroke-dasharray opacity font-family font-size font-weight text-anchor dominant-baseline preserveAspectRatio dx dy rotate'.split(' '))
const knownEntities = /&(?:amp|lt|gt|quot|apos);/g

function staticSvg(html) {
  const source = html.trim().replace(/^<!doctype html>\s*/i, '')
    .replace(/^<html(?: lang="[a-z-]+")?>\s*/i, '').replace(/\s*<\/html>$/i, '')
    .replace(/^<head>\s*(?:<meta charset="utf-8">\s*)?(?:<title>[^<>]*<\/title>\s*)?<\/head>\s*/i, '')
    .replace(/^<body>\s*/i, '').replace(/\s*<\/body>$/i, '')
  if (!source.startsWith('<svg') || !source.endsWith('</svg>')) return null
  const stack = []
  let roots = 0
  let offset = 0
  for (const match of source.matchAll(/<[^<>]*>|[^<>]+/g)) {
    if (offset !== match.index) return null
    const token = match[0]
    offset += token.length
    if (!token.startsWith('<')) {
      if (token.replace(knownEntities, '').includes('&') || (!stack.length && token.trim())) return null
      continue
    }
    const close = /^<\/([a-z]+)>$/.exec(token)
    if (close) {
      if (stack.pop() !== close[1]) return null
      continue
    }
    const open = /^<([a-z]+)((?:\s+[\w-]+="[^"<>]*"|\s+[\w-]+='[^'<>]*')*)\s*(\/?)>$/.exec(token)
    if (!open || !shapes.has(open[1])) return null
    if (stack.length === 0 && (open[1] !== 'svg' || ++roots > 1)) return null
    if (stack.length && open[1] === 'svg') return null
    for (const attr of open[2].matchAll(/\s+([\w-]+)=(?:"([^"]*)"|'([^']*)')/g)) {
      const name = attr[1]
      const value = attr[2] ?? attr[3]
      if (!attributes.has(name)) return null
      if (name === 'xmlns') {
        if (open[1] !== 'svg' || value !== 'http://www.w3.org/2000/svg') return null
      } else if (/[:&\\]|\burl\s*\(/i.test(value)) return null
    }
    if (!open[3]) stack.push(open[1])
  }
  return roots === 1 && !stack.length && offset === source.length ? source : null
}

export function openChatVisuals(client, sessionId, alive) {
  const source = { client, sessionId }
  return async (file) => {
    if (!alive() || !isNativeChatVisualFileName(file)) return null
    const generation = client.getGeneration()
    const visual = await readMobileNativeChatVisual(source, file)
    if (visual.kind !== 'ready' || generation !== client.getGeneration() || !alive()) return null
    if (new TextEncoder().encode(visual.html).byteLength > NATIVE_CHAT_VISUAL_MAX_BYTES) return null
    const svg = staticSvg(visual.html)
    const size = svg && readSvgIntrinsicSize(svg)
    if (!size || !Number.isFinite(size.width) || !Number.isFinite(size.height) || size.width > 8192 || size.height > 8192) return null
    const markup = /^<svg\b[^>]*\bxmlns\s*=/.test(svg) ? svg : svg.replace('<svg', '<svg xmlns="http://www.w3.org/2000/svg"')
    const encoded = new util.Base64Helper().encodeToStringSync(new TextEncoder().encode(markup))
    return { uri: `data:image/svg+xml;base64,${encoded}`, width: size.width, height: size.height }
  }
}
