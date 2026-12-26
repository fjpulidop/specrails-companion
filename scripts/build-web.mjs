#!/usr/bin/env node
// Builds the web app and packages it for hosting.
//
//   node scripts/build-web.mjs --channel production|staging|demo|cloud [--base-path /companion-app/]
//                              [--out build/companion-web] [--commit <sha>] [--skip-flutter]
//                              [--trial-files <folder>] [--trial-server http://127.0.0.1:<port>]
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
//   page), only what a frame inside a page needs: nothing to install or to index;
// - for cloud, the app at the address that signs in to the cloud: the script
//   that owns the keys, the worker that shows notices, every library served from
//   its own folder, no script written inside the page, and headers that let it
//   reach nothing else.
//
// The two `--trial-…` options try that last one before its files are here, or
// against a server of this computer. What they build says so and is not published.
//
// Pure helpers are exported for scripts/build-web.test.mjs.
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { parseArgs } from 'node:util'
import { CLOUD_DIR, LIBRARIES_DIR, checkLibraries, checkScript, librariesOfThisBuild } from './cloud-files.mjs'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')

export const CHANNELS = ['production', 'staging', 'demo', 'cloud']

/** Where each channel is hosted when nothing else is said. */
const BASE_PATHS = { production: '/companion-app/', staging: '/companion-app/', demo: '/companion-demo/', cloud: '/' }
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

/** The only server the cloud's app talks to, besides its own address and the mailbox of the direct link. */
const CLOUD_SERVER = 'https://cloud.specrails.dev'
const MAILBOX = 'https://specrails.dev/companion-signal.php'
/** Shows the notices of the person's computers. At the root, whatever the version: a worker only answers for its own folder, and a phone goes on asking for it. */
const WORKER = 'notices-worker.js'
/** The parts of the engine this build uses; the rest of the folder is for other kinds of build. */
const ENGINE = ['canvaskit.js', 'canvaskit.wasm', 'chromium/canvaskit.js', 'chromium/canvaskit.wasm']

/** What the page that holds the keys may do. A header the host cannot send stops the site: better than serving it without them. */
export function cloudHeaders(server = CLOUD_SERVER) {
  return {
    'Content-Security-Policy': [
      "default-src 'none'",
      "script-src 'self' 'wasm-unsafe-eval'",
      "style-src 'self' 'unsafe-inline'",
      "font-src 'self'",
      "img-src 'self' data: blob:",
      "media-src 'self' blob:",
      `connect-src 'self' ${server} ${MAILBOX}`,
      "worker-src 'self'",
      "manifest-src 'self'",
      "base-uri 'self'",
      "form-action 'none'",
      "frame-ancestors 'none'",
    ].join('; '),
    'Strict-Transport-Security': 'max-age=31536000',
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    'Cross-Origin-Opener-Policy': 'same-origin',
    'Cross-Origin-Resource-Policy': 'same-origin',
    // The camera reads the pairing code; nothing else is used.
    'Permissions-Policy': 'camera=(self), microphone=(), geolocation=(), display-capture=(), payment=(), usb=(), serial=(), bluetooth=(), hid=(), midi=(), accelerometer=(), gyroscope=(), magnetometer=()',
  }
}

/** A browser starts the engine only when it comes as what it is, and a host may not know the type by itself. */
export const ENGINE_TYPE = 'AddType application/wasm .wasm\n'

const htaccessHeaders = headers => `${Object.entries(headers).map(([name, value]) => `Header always set ${name} "${value}"`).join('\n')}\n`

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

const sha = file => createHash('sha256').update(fs.readFileSync(file)).digest('hex')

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

/** Turns a `flutter build web` output in `dir` into the folder to host. `cloud`: where the files of that channel are, and what makes it a trial. */
export function packageWeb(dir, { channel, basePath, version, commit, licence, notices, stagingIcons = STAGING_ICONS, cloud }) {
  const at = (...parts) => path.join(dir, ...parts)
  const edit = (file, change) => fs.writeFileSync(at(file), change(fs.readFileSync(at(file), 'utf8')))

  fs.rmSync(at('.last_build_id'), { force: true })
  for (const entry of fs.readdirSync(dir, { recursive: true, withFileTypes: true })) {
    if (entry.isFile() && entry.name.endsWith('.symbols')) fs.rmSync(path.join(entry.parentPath, entry.name))
  }

  // Everything of web/cloud/ belongs to that channel alone.
  if (channel !== 'cloud') fs.rmSync(at('cloud'), { recursive: true, force: true })

  const bundleHash = createHash('sha256').update(fs.readFileSync(at('main.dart.js'))).digest('hex').slice(0, 16)
  const assetRoot = `build-${bundleHash}`
  fs.cpSync(at('assets'), at(assetRoot, 'assets'), { recursive: true })
  edit('flutter_bootstrap.js', text => {
    const versioned = replaceOrThrow(text, '"main.dart.js"', `"main.dart.js?v=${bundleHash}"`, 'main.dart.js in flutter_bootstrap.js')
    const own = channel === 'cloud' ? `, canvasKitBaseUrl: "${basePath}${assetRoot}/canvaskit/", fontFallbackBaseUrl: "${basePath}cloud/libraries/fonts/"` : ''
    return replaceOrThrow(versioned, '_flutter.loader.load({', `_flutter.loader.load({\n  config: { assetBase: "${basePath}${assetRoot}/"${own} },`, 'the loader call in flutter_bootstrap.js')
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

  if (channel === 'cloud') {
    // The mailbox stays at its own address: this one runs nothing on the server. And nobody has here the worker of an old version, which is
    // all that Flutter's does: it takes itself away, and the app waits for it.
    edit('flutter_bootstrap.js', text => replaceOrThrow(text, /,?\s*serviceWorkerSettings: \{[^}]*\}/, '', 'the service worker in flutter_bootstrap.js'))
    for (const file of ['signal.php', 'flutter_service_worker.js', 'cloud']) fs.rmSync(at(file), { recursive: true, force: true })
    for (const file of ENGINE) {
      fs.mkdirSync(path.dirname(at(assetRoot, 'canvaskit', file)), { recursive: true })
      fs.renameSync(at('canvaskit', file), at(assetRoot, 'canvaskit', file))
    }
    fs.rmSync(at('canvaskit'), { recursive: true })
    fs.mkdirSync(at('cloud'))
    fs.copyFileSync(path.join(CLOUD_DIR, 'address.js'), at('cloud', 'address.js'))
    fs.copyFileSync(path.join(CLOUD_DIR, WORKER), at(WORKER))
    fs.copyFileSync(path.join(cloud.files, 'companion-cloud.js'), at('cloud', 'companion-cloud.js'))
    // A trial's stand-ins are one file under hundreds of names: copied, they would fill the disk.
    if (cloud.trial) fs.symlinkSync(cloud.libraries, at('cloud', 'libraries'), 'dir')
    else fs.cpSync(cloud.libraries, at('cloud', 'libraries'), { recursive: true })
    const script = (file, how = '') => `<script src="${basePath}cloud/${file}?v=${sha(at('cloud', file)).slice(0, 16)}"${how}></script>`
    edit('index.html', text => {
      let inline = 0
      // Nothing written inside the page runs: each one goes to a file of its own.
      let page = text.replace(/<script>([\s\S]*?)<\/script>/g, (_, code) => {
        const file = `page-${++inline}.js`
        fs.writeFileSync(at('cloud', file), code)
        return script(file)
      })
      page = replaceOrThrow(page, '<meta charset="UTF-8">', `<meta charset="UTF-8">\n  ${script('address.js')}`, 'the charset in index.html')
      // In this order: the app looks for the cloud as soon as it starts.
      return replaceOrThrow(page, /<script (src="flutter_bootstrap\.js[^"]*") async><\/script>/, `${script('companion-cloud.js', ' defer')}\n  <script $1 defer></script>`, 'the async bootstrap in index.html')
    })
  }

  fs.writeFileSync(at('LICENSE.txt'), licence)
  fs.writeFileSync(at('NOTICES.txt'), notices)
  fs.writeFileSync(at('.htaccess'), channel === 'cloud' ? HTACCESS.replace('|build-info', '|zxing\\.js|notices-worker\\.js|build-info') + ENGINE_TYPE + htaccessHeaders(cloudHeaders(cloud.server)) : HTACCESS)
  const info = { channel, sourceCommit: commit, sourceVersion: version, bundleHash, ...(channel === 'cloud' && { cloudScript: sha(at('cloud', 'companion-cloud.js')), ...(cloud.trial && { trial: true }) }) }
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
  check(read('index.html').includes('noindex') === (channel !== 'production' && channel !== 'cloud'), 'only the app itself is for search engines')
  check(read('index.html').includes('specrailsDemoClock') === (channel === 'demo'), 'only the demo takes its clock from the page around it')
  if (channel === 'demo') for (const file of NOT_IN_THE_DEMO) check(!fs.existsSync(at(file)), `${file} does not belong in the demo`)
  else check(JSON.parse(read('manifest.json')).name.includes('(staging)') === (channel === 'staging'), 'the app name does not match the channel')
  if (channel === 'cloud') {
    const page = read('index.html'), scripts = [...page.matchAll(/<script\b([^>]*)>([^<]*)/g)]
    check(/src="[^"]*cloud\/address\.js/.test(scripts[0]?.[1] ?? ''), 'something runs before the address is read and cleaned')
    check(scripts.every(([, how, code]) => how.includes('src="') && !code.trim()), 'index.html has a script written inside, which its own headers forbid')
    check(scripts.findIndex(([, how]) => how.includes('companion-cloud.js') && how.includes('defer')) === scripts.length - 2 && /flutter_bootstrap\.js[^"]*" defer/.test(scripts.at(-1)[1]), 'the app would start before the cloud is there')
    check(info.cloudScript === sha(at('cloud', 'companion-cloud.js')), 'build-info.json does not describe companion-cloud.js')
    check(read('flutter_bootstrap.js').includes(`canvasKitBaseUrl: "${basePath}build-${hash}/canvaskit/"`) && ENGINE.every(file => fs.existsSync(at(`build-${hash}`, 'canvaskit', file))), 'the engine does not come from this address')
    check(read('flutter_bootstrap.js').includes(`fontFallbackBaseUrl: "${basePath}cloud/libraries/fonts/"`), 'the fonts of other alphabets do not come from this address')
    check(fs.existsSync(at('cloud', 'libraries', 'zxing.js')), "the QR reader's library is missing")
    check(fs.existsSync(at(WORKER)) && fs.readFileSync(at(WORKER)).equals(fs.readFileSync(path.join(CLOUD_DIR, WORKER))), `${WORKER} is not at the root: no notice would be shown`)
    check(/<FilesMatch "[^"]*\|notices-worker\\\.js\|[^"]*">/.test(read('.htaccess')), `.htaccess does not have ${WORKER} revalidated`)
    check(!fs.existsSync(at('signal.php')), 'signal.php does not belong at this address')
    check(!fs.existsSync(at('flutter_service_worker.js')) && !read('flutter_bootstrap.js').includes('serviceWorkerSettings: {'), 'the app would wait for a worker that does nothing here')
    check(read('.htaccess').includes(ENGINE_TYPE), '.htaccess does not say what a .wasm file is, and the app would not start')
    const headers = info.trial ? Object.keys(cloudHeaders()) : htaccessHeaders(cloudHeaders()).trim().split('\n')
    for (const header of headers) check(read('.htaccess').includes(header), `.htaccess lacks ${header.split(' "')[0]}`)
  } else check(!fs.existsSync(at('cloud')) && !fs.existsSync(at(WORKER)), 'the files of the cloud do not belong in this channel')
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
      'trial-files': { type: 'string' },
      'trial-server': { type: 'string' },
    },
  })
  const { channel } = values
  if (!CHANNELS.includes(channel)) throw new Error(`--channel must be one of ${CHANNELS.join(', ')}`)
  const basePath = normalizeBasePath(values['base-path'] ?? BASE_PATHS[channel])
  const out = path.resolve(root, values.out)
  if (path.relative(path.join(root, 'build'), out).startsWith('..')) throw new Error('--out must be inside build/')
  const commit = values.commit ?? execFileSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).trim()
  const version = pubspecVersion(fs.readFileSync(path.join(root, 'pubspec.yaml'), 'utf8'))

  const trialFiles = values['trial-files'], trialServer = values['trial-server']
  if ((trialFiles || trialServer) && channel !== 'cloud') throw new Error('--trial-files and --trial-server are for --channel cloud')
  if (trialServer && !/^http:\/\/(127\.0\.0\.1|localhost|\[::1\])(:\d+)?$/.test(trialServer)) throw new Error('--trial-server must be a server of this computer, like http://127.0.0.1:4000')
  const cloud = channel === 'cloud' && {
    files: trialFiles ? path.resolve(trialFiles) : CLOUD_DIR,
    libraries: trialFiles ? path.resolve(trialFiles, 'libraries') : LIBRARIES_DIR,
    server: trialServer,
    trial: Boolean(trialFiles || trialServer),
  }
  // Before the slow part.
  if (cloud && !trialFiles) {
    checkScript()
    checkLibraries(librariesOfThisBuild())
  }

  if (!values['skip-flutter']) {
    execFileSync('flutter', [
      'build', 'web', '--release', '--base-href', basePath, ...(channel === 'demo' ? ['--target', 'lib/main_demo.dart'] : []),
      ...(cloud ? ['--no-web-resources-cdn'] : []),
      ...(trialServer ? [`--dart-define=COMPANION_CLOUD_SERVER=${trialServer}`] : []),
      // Without its script there is no cloud to sign in to: the app does not speak of one.
      `--dart-define=COMPANION_CLOUD=${Boolean(cloud) || fs.existsSync(path.join(CLOUD_DIR, 'companion-cloud.js'))}`,
      `--dart-define=COMPANION_CHANNEL=${channel}`,
      `--dart-define=COMPANION_VERSION=${version.name}`,
      `--dart-define=COMPANION_COMMIT=${commit.slice(0, 7)}`,
    ], { cwd: root, stdio: 'inherit' })
  }
  fs.rmSync(out, { recursive: true, force: true })
  fs.cpSync(path.join(root, 'build', 'web'), out, { recursive: true })
  packageWeb(out, {
    channel, basePath, commit, version: version.full, cloud,
    licence: fs.readFileSync(path.join(root, 'LICENSE'), 'utf8'),
    notices: fs.readFileSync(path.join(root, 'NOTICES'), 'utf8'),
  })
  const info = verifyPackage(out, { channel, basePath })
  console.log(`✓ ${path.relative(root, out)}: ${info.sourceVersion} ${channel} (${commit.slice(0, 7)}, bundle ${info.bundleHash})`)
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main() } catch (error) { console.error(`✗ ${error.message}`); process.exit(1) }
}
