import fs from '@ohos.file.fs'

export const Paths = {}
export const FileMode = { ReadOnly: 0, WriteOnly: 1, ReadWrite: 2, Append: 3, Truncate: 4 }
export function startFiles(context) {
  Paths.cache = new Directory(context.cacheDir)
  Paths.document = new Directory(context.filesDir)
  Paths.cache.create({ intermediates: true, idempotent: true })
  Paths.document.create({ intermediates: true, idempotent: true })
}

function localPath(uri) {
  const path = uri.startsWith('file://') ? decodeURIComponent(uri.slice(7)) : uri
  if (!path.startsWith('/') || path.includes('\0') || /(?:^|\/)\.\.?($|\/)/.test(path)) {
    throw new Error('Invalid sandbox file path')
  }
  return path.replace(/\/+$/, '')
}

function childPath(path) {
  if (!path || path.startsWith('/') || path.includes('\0') || /(?:^|\/)\.\.?($|\/)/.test(path)) {
    throw new Error('Invalid sandbox child path')
  }
  return path
}

function stat(path) {
  try { return fs.statSync(path) } catch (error) {
    if (error?.code === 13900002) return null
    throw error
  }
}

class Entry {
  constructor(root, ...segments) {
    this.path = [localPath(typeof root === 'string' ? root : root.uri), ...segments.map(childPath)].join('/')
    this.uri = `file://${this.path.split('/').map(encodeURIComponent).join('/')}`
    this.name = this.path.slice(this.path.lastIndexOf('/') + 1)
  }
  moveSync(target) {
    if (stat(target.path) !== null) throw new Error('Destination already exists')
    fs.renameSync(this.path, target.path)
  }
}

export class Directory extends Entry {
  get exists() { return stat(this.path)?.isDirectory() === true }
  create({ intermediates = false, idempotent = false } = {}) {
    if (idempotent && this.exists) return
    fs.mkdirSync(this.path, intermediates)
  }
  list() {
    return fs.listFileSync(this.path).map((name) => {
      const path = `${this.path}/${name}`
      return stat(path)?.isDirectory() ? new Directory(path) : new File(path)
    })
  }
  delete() { fs.rmdirSync(this.path) }
  info() {
    const children = this.list()
    const size = children.reduce((sum, child) => sum + (child instanceof File ? child.size : child.info().size), 0)
    return { size, files: children.map(({ name }) => name) }
  }
}

export class File extends Entry {
  get exists() { return stat(this.path)?.isFile() === true }
  get size() { return stat(this.path)?.size ?? 0 }
  get modificationTime() { return (stat(this.path)?.mtime ?? 0) * 1000 }
  get parentDirectory() { return new Directory(this.path.slice(0, this.path.lastIndexOf('/'))) }
  create({ intermediates = false, overwrite = false } = {}) {
    if (!overwrite && stat(this.path) !== null) throw new Error('File already exists')
    if (intermediates) this.parentDirectory.create({ intermediates: true, idempotent: true })
    this.writeSync('')
  }
  writeSync(value) {
    const fd = fs.openSync(this.path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
    try {
      const data = typeof value === 'string' ? new TextEncoder().encode(value) : value
      let done = 0
      while (done < data.length) {
        const buffer = data.buffer.slice(data.byteOffset + done, data.byteOffset + data.byteLength)
        const written = fs.writeSync(fd.fd, buffer)
        if (written <= 0) throw new Error('Incomplete sandbox write')
        done += written
      }
    } finally { fs.closeSync(fd) }
  }
  async text() { return new TextDecoder().decode(await this.bytes()) }
  async bytes() {
    const fd = await fs.open(this.path, fs.OpenMode.READ_ONLY)
    try {
      const info = await fs.stat(fd.fd)
      const buffer = new ArrayBuffer(info.size)
      let done = 0
      while (done < info.size) {
        const block = done === 0 ? buffer : new ArrayBuffer(info.size - done)
        const size = await fs.read(fd.fd, block, { offset: done })
        if (size <= 0) throw new Error('Incomplete sandbox read')
        if (done > 0) new Uint8Array(buffer).set(new Uint8Array(block, 0, size), done)
        done += size
      }
      return new Uint8Array(buffer)
    } finally { await fs.close(fd) }
  }
  copySync(target) {
    if (stat(target.path) !== null) throw new Error('Destination already exists')
    fs.copyFileSync(this.path, target.path)
  }
  delete() { fs.unlinkSync(this.path) }
}
