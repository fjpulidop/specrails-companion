#!/usr/bin/env node
// Builds the web app and packages it for hosting.
//
//   node scripts/build-web.mjs --channel production|staging|demo [--base-path /companion-app/]
//                              [--out build/companion-web] [--commit <sha>] [--skip-flutter]
//
// On top of `flutter build web` it adds what a static host needs:
// - versioned URLs (Flutter's entry files have fixed names, so a browser or CDN
//   cache could otherwise keep the previous app after a release);
// - .htaccess cache rules for the production host (the folder must be uploaded
//   whole, dotfiles included);
// - build-info.json (version, commit, bundle hash), which the release reads back
//   from the live site to prove what is being served;
// - the licence texts;
// - for staging, its own name, icons that say STAGING and no indexing: it
//   installs as a separate app, told apart on the Home Screen and in a tab;
// - for demo (`lib/main_demo.dart`, the app linked to the Desktop demo on the same
//   page), only what a frame inside a page needs: nothing to install or to index.
//
// Pure helpers are exported for scripts/build-web.test.mjs.
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { parseArgs } from 'node:util'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')

export const CHANNELS = ['production', 'staging', 'demo']

/** Where each channel is hosted when nothing else is said. */
const BASE_PATHS = { production: '/companion-app/', staging: '/companion-app/', demo: '/companion-demo/' }
/** What the demo leaves out: the installed app's own files, and the engine, which the browser gets from Flutter's CDN as in the app. */
const NOT_IN_THE_DEMO = ['signal.php', 'manifest.json', 'canvaskit', 'assets', 'flutter_service_worker.js', 'apple-touch-icon.png', 'apple-touch-icon-precomposed.png', 'favicon.png', 'icons/Icon-512.png', 'icons/Icon-maskable-192.png', 'icons/Icon-maskable-512.png']

/** The app's web icons with a STAGING band (made by tool/brand/staging-icons.py), laid out as in web/. */
export const STAGING_ICONS = path.join(root, 'tool', 'brand', 'staging-web')
/** The Home Screen icon iOS uses: inline in index.html, because iOS fetches a linked one apart from the page. */
const INLINE_TOUCH_ICON = /(<link rel="apple-touch-icon"[^>]*href="data:image\/png;base64,)[A-Za-z0-9+/=]+(")/

/** Every file a browser must revalidate: their names do not change between releases. */
const HTACCESS = `<IfModule mod_headers.c>
  <FilesMatch "^(index\\.html|main\\.dart\\.js|flutter_bootstrap\\.js|flutter_service_worker\\.js|manifest\\.json|version\\.json|build-info\\.json)$">
    Header set Cache-Control "no-cache, max-age=0, must-revalidate"
  </FilesMatch>
</IfModule>
`

/** `1.2.0` and `1.2.0+7` from a pubspec's `version:` line. */
export function pubspecVersion(pubspec) {
  const match = /^version:\s*((\d+\.\d+\.\d+)(?:\+\d+)?)\s*$/m.exec(pubspec)
  if (!match) throw new Error('pubspec.yaml has no version')
  return { full: match[1], name: match[2] }
}

/** A URL path that starts and ends with "/". */
export function normalizeBasePath(value) {
  const trimmed = value.replace(/^\/+|\/+$/g, '')
  if (!/^[\w./-]*$/.test(trimmed) || trimmed.split('/').includes('..')) throw new Error(`Invalid base path: ${value}`)
  return trimmed ? `/${trimmed}/` : '/'
}

/** Replaces `from`, which must be there: a silent miss would ship a stale-cache bug. */
export function replaceOrThrow(text, from, to, what) {
  const found = typeof from === 'string' ? text.includes(from) : from.test(text)
  if (!found) throw new Error(`Flutter's build changed: ${what} not found`)
  return typeof from === 'string' ? text.replaceAll(from, to) : text.replace(from, to)
}

/** The icons a staging build replaces, as paths inside the web folder. */
export function stagingIconFiles(from = STAGING_ICONS) {
  return fs.readdirSync(from, { recursive: true, withFileTypes: true })
    .filter(entry => entry.isFile() && entry.name.endsWith('.png'))
    .map(entry => path.relative(from, path.join(entry.parentPath, entry.name)).split(path.sep).join('/'))
    .sort()
}

/** Turns a `flutter build web` output in `dir` into the folder to host. */
export function packageWeb(dir, { channel, basePath, version, commit, licence, notices, stagingIcons = STAGING_ICONS }) {
  const at = (...parts) => path.join(dir, ...parts)
  const edit = (file, change) => fs.writeFileSync(at(file), change(fs.readFileSync(at(file), 'utf8')))

  fs.rmSync(at('.last_build_id'), { force: true })
  for (const entry of fs.readdirSync(dir, { recursive: true, withFileTypes: true })) {
    if (entry.isFile() && entry.name.endsWith('.symbols')) fs.rmSync(path.join(entry.parentPath, entry.name))
  }

  const bundleHash = createHash('sha256').update(fs.readFileSync(at('main.dart.js'))).digest('hex').slice(0, 16)
  const assetRoot = `build-${bundleHash}`
  fs.cpSync(at('assets'), at(assetRoot, 'assets'), { recursive: true })
  edit('flutter_bootstrap.js', text => {
    const versioned = replaceOrThrow(text, '"main.dart.js"', `"main.dart.js?v=${bundleHash}"`, 'main.dart.js in flutter_bootstrap.js')
    return replaceOrThrow(versioned, '_flutter.loader.load({', `_flutter.loader.load({\n  config: { assetBase: "${basePath}${assetRoot}/" },`, 'the loader call in flutter_bootstrap.js')
  })
  edit('index.html', text => replaceOrThrow(text, 'src="flutter_bootstrap.js"', `src="flutter_bootstrap.js?v=${bundleHash}"`, 'the bootstrap script in index.html'))

  if (channel === 'staging') {
    edit('index.html', text => {
      const named = replaceOrThrow(text, '<title>Specrails Companion</title>', '<title>Specrails Companion (staging)</title>\n  <meta name="robots" content="noindex">', 'the title in index.html')
      return replaceOrThrow(named, '<meta name="apple-mobile-web-app-title" content="Specrails">', '<meta name="apple-mobile-web-app-title" content="Specrails staging">', 'the iOS title in index.html')
    })
    edit('manifest.json', text => JSON.stringify({ ...JSON.parse(text), name: 'Specrails Companion (staging)', short_name: 'Specrails staging' }, null, 4) + '\n')
    // Its icons say what it is: beside the real app on a Home Screen the two looked the same.
    for (const icon of stagingIconFiles(stagingIcons)) {
      if (!fs.existsSync(at(icon))) throw new Error(`Flutter's build changed: ${icon} not found`)
      fs.copyFileSync(path.join(stagingIcons, icon), at(icon))
    }
    const touchIcon = fs.readFileSync(path.join(stagingIcons, 'apple-touch-icon.png')).toString('base64')
    edit('index.html', text => replaceOrThrow(text, INLINE_TOUCH_ICON, `$1${touchIcon}$2`, 'the inline Home Screen icon in index.html'))
  }

  if (channel === 'demo') {
    for (const file of NOT_IN_THE_DEMO) fs.rmSync(at(file), { recursive: true, force: true })
    edit('index.html', text => {
      let page = replaceOrThrow(text, '<title>Specrails Companion</title>', '<title>Specrails Companion</title>\n  <meta name="robots" content="noindex">', 'the title in index.html')
      page = replaceOrThrow(page, "localStorage.getItem('sr-theme')", "new URLSearchParams(location.search).get('theme')", 'the saved theme in index.html')
      page = replaceOrThrow(page, 'html, body { margin: 0;', ':root { --companion-home-indicator: 34px; }\n    html, body { margin: 0;', 'the page styles in index.html')
      // A page that plays the demo by itself gives it its clock, before anything of the app runs.
      page = replaceOrThrow(page, '<head>', `<head>\n  <script>try { window.parent.specrailsDemoClock?.install(window) } catch { /* another site's page */ }</script>`, 'the head in index.html')
      return page.replace(/[ \t]*<link rel="(?:apple-touch-icon|icon|manifest)"[^>]*>\n/g, '')
    })
  }

  fs.writeFileSync(at('LICENSE.txt'), licence)
  fs.writeFileSync(at('NOTICES.txt'), notices)
  fs.writeFileSync(at('.htaccess'), HTACCESS)
  const info = { channel, sourceCommit: commit, sourceVersion: version, bundleHash }
  fs.writeFileSync(at('build-info.json'), `${JSON.stringify(info, null, 2)}\n`)
  return info
}

/** Everything the packaged folder must be, read back from disk. */
export function verifyPackage(dir, { channel, basePath, stagingIcons = STAGING_ICONS }) {
  const at = (...parts) => path.join(dir, ...parts)
  const read = file => fs.readFileSync(at(file), 'utf8')
  const problems = []
  const check = (ok, problem) => { if (!ok) problems.push(problem) }
  const info = JSON.parse(read('build-info.json'))
  const hash = createHash('sha256').update(fs.readFileSync(at('main.dart.js'))).digest('hex').slice(0, 16)
  check(info.bundleHash === hash, 'build-info.json does not describe main.dart.js')
  check(info.channel === channel, `build-info.json says ${info.channel}, not ${channel}`)
  check(/^[0-9a-f]{40}$/.test(info.sourceCommit), 'build-info.json has no full commit')
  check(read('index.html').includes(`<base href="${basePath}">`), `index.html is not based on ${basePath}`)
  check(read('index.html').includes(`flutter_bootstrap.js?v=${hash}`), 'index.html does not version the bootstrap')
  check(read('flutter_bootstrap.js').includes(`main.dart.js?v=${hash}`), 'the bootstrap does not version main.dart.js')
  check(read('flutter_bootstrap.js').includes(`assetBase: "${basePath}build-${hash}/"`), 'the bootstrap does not use the versioned assets')
  check(fs.existsSync(at(`build-${hash}`, 'assets', 'AssetManifest.bin.json')), 'the versioned assets are missing')
  check(fs.existsSync(at('.htaccess')), '.htaccess is missing')
  check(read('index.html').includes('noindex') === (channel !== 'production'), 'only the app itself is for search engines')
  check(read('index.html').includes('specrailsDemoClock') === (channel === 'demo'), 'only the demo takes its clock from the page around it')
  if (channel === 'demo') for (const file of NOT_IN_THE_DEMO) check(!fs.existsSync(at(file)), `${file} does not belong in the demo`)
  else check(JSON.parse(read('manifest.json')).name.includes('(staging)') === (channel === 'staging'), 'the app name does not match the channel')
  // Staging icons on every icon of a staging build, and on none of a production one.
  const touchIcon = fs.readFileSync(path.join(stagingIcons, 'apple-touch-icon.png')).toString('base64')
  check(read('index.html').includes(touchIcon) === (channel === 'staging'), 'the inline Home Screen icon does not match the channel')
  for (const icon of stagingIconFiles(stagingIcons)) {
    const staged = fs.existsSync(at(icon)) && fs.readFileSync(at(icon)).equals(fs.readFileSync(path.join(stagingIcons, icon)))
    check(staged === (channel === 'staging'), `${icon} does not match the channel`)
  }
  // Flutter bundles the root NOTICES instead of LICENSE, so NOTICES repeats it:
  // this fails when the two drift apart.
  const notices = `build-${info.bundleHash}/assets/NOTICES`
  const bundled = fs.existsSync(at(notices)) ? read(notices) : ''
  check(bundled.includes(read('LICENSE.txt').trim()), "assets/NOTICES lacks the app's own licence: copy LICENSE into NOTICES")
  check(bundled.includes('SIL OPEN FONT LICENSE'), 'assets/NOTICES lacks the font licences')
  if (problems.length) throw new Error(`The web package is wrong:\n- ${problems.join('\n- ')}`)
  return info
}

function main() {
  const { values } = parseArgs({
    options: {
      channel: { type: 'string', default: 'production' },
      'base-path': { type: 'string' },
      out: { type: 'string', default: 'build/companion-web' },
      commit: { type: 'string' },
      'skip-flutter': { type: 'boolean', default: false },
    },
  })
  const { channel } = values
  if (!CHANNELS.includes(channel)) throw new Error(`--channel must be one of ${CHANNELS.join(', ')}`)
  const basePath = normalizeBasePath(values['base-path'] ?? BASE_PATHS[channel])
  const out = path.resolve(root, values.out)
  if (path.relative(path.join(root, 'build'), out).startsWith('..')) throw new Error('--out must be inside build/')
  const commit = values.commit ?? execFileSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).trim()
  const version = pubspecVersion(fs.readFileSync(path.join(root, 'pubspec.yaml'), 'utf8'))

  if (!values['skip-flutter']) {
    execFileSync('flutter', [
      'build', 'web', '--release', '--base-href', basePath, ...(channel === 'demo' ? ['--target', 'lib/main_demo.dart'] : []),
      `--dart-define=COMPANION_CHANNEL=${channel}`,
      `--dart-define=COMPANION_VERSION=${version.name}`,
      `--dart-define=COMPANION_COMMIT=${commit.slice(0, 7)}`,
    ], { cwd: root, stdio: 'inherit' })
  }
  fs.rmSync(out, { recursive: true, force: true })
  fs.cpSync(path.join(root, 'build', 'web'), out, { recursive: true })
  packageWeb(out, {
    channel, basePath, commit, version: version.full,
    licence: fs.readFileSync(path.join(root, 'LICENSE'), 'utf8'),
    notices: fs.readFileSync(path.join(root, 'NOTICES'), 'utf8'),
  })
  const info = verifyPackage(out, { channel, basePath })
  console.log(`✓ ${path.relative(root, out)}: ${info.sourceVersion} ${channel} (${commit.slice(0, 7)}, bundle ${info.bundleHash})`)
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main() } catch (error) { console.error(`✗ ${error.message}`); process.exit(1) }
}
