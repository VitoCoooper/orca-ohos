import { buildSettingsLabels } from './settings-labels.mjs'
import { desktopVersion as version, desktopRevision as revision } from '../mobile-harmony/upstream.js'
import { createHash } from 'node:crypto'
import { execFileSync } from 'node:child_process'
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const root = fileURLToPath(new URL('..', import.meta.url))
const digest = '253d1c8aee8b73a0289dd38a909d72454dd8c89c8b0c1d86b72aa486c412093f'
const cache = join(root, '.upstream')
const source = join(cache, revision)
const dependencies = join(source, 'mobile/node_modules')
const target = join(root, 'entry/src/main/ets/orca/mobile.js')
const sha256 = (bytes) => createHash('sha256').update(bytes).digest('hex')

function prepareSource() {
  if (existsSync(join(source, 'LICENSE'))) return
  mkdirSync(cache, { recursive: true })
  const archive = join(cache, `${revision}.tar.gz`)
  if (!existsSync(archive)) {
    execFileSync('curl', [
      '--fail', '--silent', '--show-error', '--location', '--retry', '3', '--output', `${archive}.part`,
      `https://codeload.github.com/stablyai/orca/tar.gz/${revision}`
    ], { stdio: 'inherit' })
    renameSync(`${archive}.part`, archive)
  }
  if (sha256(readFileSync(archive)) !== digest) throw new Error('Orca source checksum did not match')
  const selectedRoots = new Set(['mobile', 'src', 'config', 'resources', 'LICENSE', 'package.json', 'tsconfig.json'])
  const paths = execFileSync('tar', ['-tzf', archive], { encoding: 'utf8', maxBuffer: 24 * 1024 * 1024 })
    .split('\n').filter((path) => {
      const parts = path.split('/')
      return selectedRoots.has(parts[1]) && parts.every((part) =>
        part !== '.' && part !== '..' && !/^(\.env.*|\.mcp\.json|.*\.(p12|p7b|cer|jks|key|pem))$/i.test(part)) &&
        !path.endsWith('/')
    }).map((path) => path.replace(/[[*?\\]/g, '\\$&'))
  const pending = `${source}.unpacking`
  rmSync(pending, { recursive: true, force: true })
  mkdirSync(pending)
  const pathsFile = join(cache, `${revision}.files`)
  writeFileSync(pathsFile, `${paths.join('\n')}\n`)
  execFileSync('tar', ['-xzf', archive, '--strip-components', '1', '-C', pending, '-T', pathsFile], { stdio: 'inherit' })
  renameSync(pending, source)
  rmSync(pathsFile)
}

prepareSource()
execFileSync('pnpm', ['--dir', join(source, 'mobile'), 'install', '--frozen-lockfile', '--ignore-scripts'], {
  stdio: 'inherit'
})
const { build } = await import(pathToFileURL(join(dependencies, 'esbuild/lib/main.js')).href)
const platform = join(root, 'mobile-harmony/platform')
const shimModules = {
  'react-native': 'react-native.js',
  'expo-crypto': 'crypto.js',
  'expo-file-system': 'file-system.js',
  'expo-secure-store': 'storage.js',
  '@react-native-async-storage/async-storage': 'storage.js',
  'expo-network': 'network.js',
  'expo-constants': 'constants.js',
  'expo-localization': 'localization.js'
}
const bundled = await build({
  absWorkingDir: root,
  entryPoints: [join(root, 'mobile-harmony/runtime.js')],
  outfile: `${target}.pending`,
  bundle: true,
  format: 'esm',
  platform: 'browser',
  target: 'es2020',
  // Ark's bytecode compiler rejects async concise methods with a reserved name (e.g. async delete).
  supported: { 'async-await': false },
  nodePaths: [dependencies, join(root, 'node_modules')],
  external: ['@ohos.*', '@hms.*'],
  metafile: true,
  write: false,
  inject: [join(root, 'mobile-harmony/platform/globals.js')],
  alias: { zod: join(dependencies, 'zod') },
  banner: { js: 'globalThis.__zod_globalConfig = { ...globalThis.__zod_globalConfig, jitless: true };' },
  plugins: [{
    name: 'orca-harmony',
    setup(build) {
      build.onResolve({ filter: /^\.\/locales-compressed\/.*\.generated$/ }, (args) =>
        ({ path: args.path, namespace: 'orca-empty-locale' }))
      build.onLoad({ filter: /.*/, namespace: 'orca-empty-locale' }, () =>
        ({ contents: 'export default ""', loader: 'js' }))
      build.onResolve({ filter: /^orca-upstream\// }, (args) =>
        build.resolve(resolve(source, args.path.slice('orca-upstream/'.length)), { kind: args.kind, resolveDir: source }))
      build.onResolve({ filter: /^(react-native|expo-[\w-]+|@react-native-async-storage\/async-storage)$/ },
        ({ path }) => shimModules[path] ? { path: join(platform, shimModules[path]) } : undefined)
      // Shared data modules also export React hooks. Let esbuild discard their unused hook imports.
      build.onResolve({ filter: /^(react|@tanstack\/react-query)$/ }, async (args) => {
        if (args.pluginData === 'resolve-unused-ui') return undefined
        const result = await build.resolve(args.path, {
          importer: args.importer, resolveDir: args.resolveDir, kind: args.kind, pluginData: 'resolve-unused-ui'
        })
        return { ...result, sideEffects: false }
      })
    }
  }]
})
for (const output of Object.values(bundled.metafile.outputs)) {
  const renderer = Object.entries(output.inputs).find(([file, info]) => info.bytesInOutput > 0 &&
    /(?:node_modules\/(?:react|react-dom|react-native-web|expo-router|@tanstack\/react-query)\/|mobile\/(?:app|web-entry)\/)/.test(file))
  if (renderer) throw new Error(`UI renderer reached the native runtime: ${renderer[0]}`)
}
// Ark requires an argument array for Function.apply, including esbuild's async helper.
const applyArguments = 'generator.apply(__this, __arguments)'
const runtime = bundled.outputFiles[0].text
if (!runtime.includes(applyArguments)) throw new Error('The async helper changed; verify its HarmonyOS argument array')
writeFileSync(`${target}.pending`, runtime.replace(applyArguments, 'generator.apply(__this, __arguments || [])'))
renameSync(`${target}.pending`, target)
const licenseDir = join(root, 'entry/src/main/resources/rawfile/licenses')
mkdirSync(licenseDir, { recursive: true })
// ArkUI 使用上游 Latin 可变字体解压后的 TTF，保留对应的 OFL。
for (const family of ['JetBrainsMono', 'FiraCode', 'GeistMono']) {
  const file = family + '-OFL.txt'
  copyFileSync(join(source, 'mobile/assets/fonts', file), join(licenseDir, file))
}
copyFileSync(join(root, 'LICENSE'), join(licenseDir, 'orca-ohos.txt'))
copyFileSync(join(root, 'protocol/upstream/LICENSE'), join(licenseDir, 'orca.txt'))
const packageDirs = new Set([
  join(root, 'node_modules/@noble/hashes'),
  join(root, 'node_modules/tweetnacl'),
  join(root, 'node_modules/esbuild'),
  join(dependencies, 'esbuild'),
  join(dependencies, 'lucide-react-native')
])
for (const output of Object.values(bundled.metafile.outputs)) {
  for (const [file, { bytesInOutput }] of Object.entries(output.inputs)) {
    const match = bytesInOutput && file.match(/^(.*(?:^|\/)node_modules\/(?:@[^/]+\/)?[^/]+)\//)
    if (match) packageDirs.add(resolve(root, match[1]))
  }
}
for (const directory of packageDirs) {
  const { name, version: packageVersion } = JSON.parse(readFileSync(join(directory, 'package.json'), 'utf8'))
  const license = readdirSync(directory).find((file) => /^licen[cs]e(?:[-.].+)?$/i.test(file))
  const destination = join(licenseDir, `${name.replace('/', '-')}-${packageVersion}.txt`)
  if (license) {
    copyFileSync(join(directory, license), destination)
  } else if (name === '@xterm/headless' && packageVersion === '6.1.0-beta.334') {
    const original = join(cache, 'xterm-headless-6.1.0-beta.334.LICENSE')
    if (!existsSync(original)) {
      const contents = execFileSync('curl', ['--fail', '--silent', '--show-error', '--location', '--retry', '3',
        'https://raw.githubusercontent.com/xtermjs/xterm.js/08829c7eb6279dda2a9e86df901353a1a89858ca/LICENSE'])
      if (sha256(contents) !== 'b569f629d00f2626a8100df2a1798210535621e42164dfd426a6fe5aac7b0ccd') {
        throw new Error('xterm.js license checksum did not match')
      }
      writeFileSync(original, contents)
    }
    copyFileSync(original, destination)
  } else {
    throw new Error(`Missing LICENSE for ${name}@${packageVersion}`)
  }
}
buildSettingsLabels(source, join(root, 'entry/src/main/resources/rawfile/orca-mobile/labels'))
const mascots = join(source, 'mobile/assets/bot-mascots')
const mascotOut = join(root, 'entry/src/main/resources/rawfile/orca-mobile/mascots')
mkdirSync(mascotOut, { recursive: true })
for (const file of readdirSync(mascots).filter((name) => /^[A-Z][0-9]+\.webp$/.test(name))) {
  copyFileSync(join(mascots, file), join(mascotOut, file))
}
console.log(`Orca ${version} native transport and operations built`)
