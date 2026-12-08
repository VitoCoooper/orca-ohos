import { mobileMarkdownCodeLines, parseMobileMarkdownTree } from 'orca-upstream/mobile/src/components/markdown/parsing/mobile-markdown-tree'
import { plainText } from 'orca-upstream/mobile/src/components/markdown/parsing/mobile-markdown-plain-text'
import { mobileMarkdownTableColumnWidths } from 'orca-upstream/mobile/src/components/markdown/blocks/mobile-markdown-table-columns'
import { readBridgeExternalLinkUrl } from 'orca-upstream/mobile/src/mobile-web-shell/bridge/protocol/bridge-caps'
import { mobileNativeChatMarkdownImageBlock } from 'orca-upstream/mobile/src/session/native-chat/transcript/message-content/mobile-native-chat-markdown-image-block'
import { buildImageDataUri, readRasterImageDataUri } from 'orca-upstream/src/shared/file-preview/image-data-uri'
import { NATIVE_CHAT_VISUAL_MAX_PER_MESSAGE, parseNativeChatVisualDirectiveLine, parseNativeChatWebhookDirectiveLine } from 'orca-upstream/src/shared/native-chat/visuals/native-chat-visual-directive'
import { linkNativeChatFilePaths } from 'orca-upstream/src/shared/native-chat/file-access/native-chat-file-link-tree'
import { routeNativeChatHref } from 'orca-upstream/src/shared/native-chat/file-access/native-chat-href-routing'
import { formatFileLinkLocation } from 'orca-upstream/src/shared/file-links/file-link-location'

export function chatImage(block) {
  const source = block.url ?? ''
  const remote = /^https:\/\//i.test(source) ? readBridgeExternalLinkUrl(source) : null
  const inline = !remote && source.length <= 14 * 1024 * 1024 && /^data:/i.test(source) ? readRasterImageDataUri(source) : null
  const uri = remote ?? (inline ? buildImageDataUri(inline.mimeType, inline.base64) : null)
  const path = typeof block.path === 'string' ? block.path : ''
  return { uri: uri ?? '', path: uri ? '' : path, label: block.alt || path || '图片' }
}

export function markdownBlocks(source, chat, visualEnabled = false, fileExists) {
  const blocks = []
  const marker = '\uE000ORCA_NATIVE_VISUAL_'
  const visuals = []
  if (visualEnabled && source.length <= 128 * 1024 && (source.includes('::orca-visual{') || source.includes('::orca-webhook{')) && !source.includes(marker)) {
    const normalized = source.replace(/\r\n?/g, '\n')
    const code = mobileMarkdownCodeLines(normalized)
    source = normalized.split('\n').map((line, index) => {
      if (code.has(index) || visuals.length >= NATIVE_CHAT_VISUAL_MAX_PER_MESSAGE) return line
      const visual = parseNativeChatVisualDirectiveLine(line)
      const webhook = visual ? null : parseNativeChatWebhookDirectiveLine(line)
      if (!visual && !webhook) return line
      visuals.push(visual ? { kind: 'visual', visual: { file: visual.file, title: visual.title || '可视化图表' } }
        : { kind: 'webhook', webhook: webhook.hookId })
      return `\n${marker}${visuals.length - 1}\uE000\n`
    }).join('\n')
  }
  function add(kind, runs, depth, label = '') {
    blocks.push({ id: blocks.length, kind, runs, depth, label })
  }
  const inline = (nodes) => spans(nodes, '', '', '', Boolean(fileExists))
  function addImage(node, depth) {
    const block = chat ? mobileNativeChatMarkdownImageBlock(node.url, node.alt ?? '') : null
    if (!block) return false
    const image = chatImage(block)
    if (!image.uri && !image.path) return false
    blocks.push({ id: blocks.length, kind: 'image', depth, label: '', runs: [], image })
    return true
  }
  function walk(nodes, depth, prefix = '') {
    for (const node of nodes) {
      switch (node.type) {
        case 'paragraph': case 'heading': {
          const match = visuals.length && node.type === 'paragraph' ? /^\uE000ORCA_NATIVE_VISUAL_(\d+)\uE000$/.exec(plainText(node)) : null
          if (match && visuals[Number(match[1])]) {
            blocks.push({ id: blocks.length, depth, label: '', runs: [], ...visuals[Number(match[1])] })
            break
          }
          const pending = []
          for (const child of node.children) {
            if (child.type === 'image' && chat) {
              if (pending.length) {
                add(node.type, inline(pending.splice(0)), depth, prefix)
                prefix = ''
              }
              if (addImage(child, depth)) continue
            }
            pending.push(child)
          }
          if (pending.length) add(node.type, inline(pending), depth, prefix)
          prefix = ''
          break
        }
        case 'list':
          node.children.forEach((item, index) => {
            const marker = item.checked === true ? '☑ ' : item.checked === false ? '☐ '
              : node.ordered ? `${(node.start ?? 1) + index}. ` : '• '
            walk(item.children, Math.min(depth + 1, 4), marker)
          })
          break
        case 'blockquote':
          walk(node.children, Math.min(depth + 1, 4), '│ ')
          break
        case 'table': {
          const rows = node.children.map((row) => row.children)
          const widths = mobileMarkdownTableColumnWidths(rows.map((cells) => cells.map(plainText)), 1)
          const table = { widths, align: widths.map((_, index) => node.align?.[index] ?? 'left'),
            rows: rows.map((cells) => ({ cells: widths.map((_, index) => ({ runs: inline(cells[index]?.children ?? []) })) })) }
          blocks.push({ id: blocks.length, kind: 'table', label: '', depth, runs: [], table })
          break
        }
        case 'code': case 'math':
          add('code', [{ text: node.value, style: 'code', url: '' }], depth, node.lang ?? '')
          break
        case 'thematicBreak': add('line', [], depth); break
        case 'image': if (!addImage(node, depth)) add('paragraph', inline([node]), depth); break
        default:
          if (node.children) walk(node.children, depth)
      }
    }
  }
  // Very large files are easier to browse and copy as plain text on the phone.
  if (source.length > 128 * 1024) return [{ id: 0, kind: 'code', depth: 0, label: '', runs: [{ text: source, style: 'code', url: '' }] }]
  const tree = parseMobileMarkdownTree(source, chat, chat)
  if (chat && fileExists) linkNativeChatFilePaths(tree, (link) => fileExists(formatFileLinkLocation(link)))
  walk(tree.children, 0)
  return blocks
}

function spans(nodes, style, url, file, allowFile) {
  return nodes.flatMap((node) => {
    if (node.type === 'image') return [{ text: node.alt || '图片', style: '', url: readBridgeExternalLinkUrl(node.url) ?? '' }]
    if (node.type === 'break') return [{ text: '\n', style, url }]
    if (node.type === 'html') return []
    if (node.type === 'link') {
      const route = allowFile ? routeNativeChatHref(node.url) : null
      return spans(node.children, style, readBridgeExternalLinkUrl(node.url) ?? '', route?.kind === 'file' ? formatFileLinkLocation(route) : '', allowFile)
    }
    if (node.children) return spans(node.children, ['strong', 'emphasis', 'delete'].includes(node.type) ? node.type : style, url, file, allowFile)
    if (typeof node.value === 'string') return [{ text: node.value, style: node.type === 'inlineCode' ? 'code' : style, url, file }]
    return []
  })
}
