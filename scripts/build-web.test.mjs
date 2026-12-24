import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { STAGING_ICONS, cloudHeaders, normalizeBasePath, packageWeb, pubspecVersion, stagingIconFiles, verifyPackage } from './build-web.mjs'

const COMMIT = 'a'.repeat(40)
const PRODUCTION_ICON = Buffer.from('the-production-icon')

/** What `flutter build web --base-href <basePath>` leaves, reduced to what packaging touches. */
function flutterBuild(basePath) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'companion-web-'))
  const write = (file, text) => {
    fs.mkdirSync(path.dirname(path.join(dir, file)), { recursive: true })
    fs.writeFileSync(path.join(dir, file), text)
  }
  write('index.html', `<head>\n<base href="${basePath}">\n<meta charset="UTF-8">\n<meta name="apple-mobile-web-app-title" content="Specrails">\n<link rel="apple-touch-icon" sizes="180x180" href="data:image/png;base64,${PRODUCTION_ICON.toString('base64')}"/>\n<title>Specrails Companion</title>\n<link rel="manifest" href="manifest.json">\n<style>html, body { margin: 0; }</style><script>localStorage.getItem('sr-theme')</script>\n<script src="flutter_bootstrap.js" async></script>\n`)
  // The app's own icons, as Flutter copies them from web/.
  for (const icon of stagingIconFiles()) write(icon, PRODUCTION_ICON)
  write('flutter_bootstrap.js', '_flutter.buildConfig = {"builds":[{"mainJsPath":"main.dart.js"}]};\n_flutter.loader.load({\n  serviceWorkerSettings: {}\n});\n')
  write('main.dart.js', 'console.log("app")\n')
  write('manifest.json', JSON.stringify({ name: 'Specrails Companion', short_name: 'Specrails' }))
  write('assets/AssetManifest.bin.json', '""')
  write('assets/NOTICES', 'FSL\nSIL OPEN FONT LICENSE\n')
  write('canvaskit/canvaskit.js.symbols', 'x')
  for (const file of ['canvaskit.js', 'canvaskit.wasm', 'skwasm.wasm', 'chromium/canvaskit.js', 'chromium/canvaskit.wasm']) write(`canvaskit/${file}`, 'x')
  write('cloud/address.js', 'x')
  write('cloud/notices-worker.js', 'x')
  write('cloud/README.md', 'x')
  write('signal.php', 'x')
  write('.last_build_id', 'x')
  return dir
}

const options = (channel, basePath) => ({ channel, basePath, version: '1.2.0+7', commit: COMMIT, licence: 'FSL\n', notices: 'N\n' })
const read = (dir, file) => fs.readFileSync(path.join(dir, file), 'utf8')

test('production: versioned URLs, cache rules, licences and a build-info that matches', () => {
  const dir = flutterBuild('/companion-app/')
  const info = packageWeb(dir, options('production', '/companion-app/'))
  assert.deepEqual(verifyPackage(dir, { channel: 'production', basePath: '/companion-app/' }), info)
  assert.equal(info.sourceCommit, COMMIT)
  assert.equal(info.sourceVersion, '1.2.0+7')
  assert.match(read(dir, 'index.html'), new RegExp(`flutter_bootstrap\\.js\\?v=${info.bundleHash}`))
  assert.match(read(dir, 'flutter_bootstrap.js'), new RegExp(`assetBase: "/companion-app/build-${info.bundleHash}/"`))
  assert.match(read(dir, '.htaccess'), /no-cache/)
  assert.equal(read(dir, 'LICENSE.txt'), 'FSL\n')
  assert.equal(fs.existsSync(path.join(dir, '.last_build_id')), false)
  assert.equal(fs.existsSync(path.join(dir, 'canvaskit/canvaskit.js.symbols')), false)
  assert.doesNotMatch(read(dir, 'index.html'), /staging|noindex/)
})

test('staging: another name, no indexing and its own path', () => {
  const dir = flutterBuild('/specrails-companion/')
  packageWeb(dir, options('staging', '/specrails-companion/'))
  verifyPackage(dir, { channel: 'staging', basePath: '/specrails-companion/' })
  assert.equal(JSON.parse(read(dir, 'manifest.json')).short_name, 'Specrails staging')
  assert.match(read(dir, 'index.html'), /Specrails Companion \(staging\)/)
  // Every icon says STAGING: the tab's, the manifest's and the Home Screen one iOS reads inline.
  assert.deepEqual(stagingIconFiles(), ['apple-touch-icon-precomposed.png', 'apple-touch-icon.png', 'favicon.png', 'icons/Icon-192.png', 'icons/Icon-512.png', 'icons/Icon-maskable-192.png', 'icons/Icon-maskable-512.png'])
  for (const icon of stagingIconFiles()) {
    assert.deepEqual(fs.readFileSync(path.join(dir, icon)), fs.readFileSync(path.join(STAGING_ICONS, icon)), icon)
  }
  const inline = /rel="apple-touch-icon"[^>]*href="data:image\/png;base64,([A-Za-z0-9+/=]+)"/.exec(read(dir, 'index.html'))[1]
  assert.deepEqual(Buffer.from(inline, 'base64'), fs.readFileSync(path.join(STAGING_ICONS, 'apple-touch-icon.png')))
  assert.match(read(dir, 'index.html'), /noindex/)
})

test('demo: a frame of a page, with nothing to install, to index or to pair with', () => {
  const dir = flutterBuild('/companion-demo/')
  const { bundleHash } = packageWeb(dir, options('demo', '/companion-demo/'))
  verifyPackage(dir, { channel: 'demo', basePath: '/companion-demo/' })
  const page = read(dir, 'index.html')
  assert.match(page, /noindex/)
  // A page that plays it by itself gives it its clock, before any other script of the app.
  assert.ok(page.indexOf('specrailsDemoClock?.install(window)') < page.indexOf('URLSearchParams'))
  // The page says the theme; the visitor's own app keeps its own.
  assert.match(page, /URLSearchParams\(location\.search\)\.get\('theme'\)/)
  assert.doesNotMatch(page, /localStorage|rel="manifest"|apple-touch-icon"/)
  for (const file of ['signal.php', 'manifest.json', 'canvaskit', 'assets', 'favicon.png']) assert.equal(fs.existsSync(path.join(dir, file)), false, file)
  assert.equal(fs.existsSync(path.join(dir, 'icons/Icon-192.png')), true)
  assert.equal(fs.existsSync(path.join(dir, `build-${bundleHash}/assets/NOTICES`)), true)
})

test('a Flutter build whose files changed shape fails instead of shipping unversioned URLs', () => {
  const dir = flutterBuild('/companion-app/')
  fs.writeFileSync(path.join(dir, 'flutter_bootstrap.js'), 'something else')
  assert.throws(() => packageWeb(dir, options('production', '/companion-app/')), /Flutter's build changed/)
})

test('verification names what is wrong', () => {
  const dir = flutterBuild('/companion-app/')
  const { bundleHash } = packageWeb(dir, options('production', '/companion-app/'))
  fs.appendFileSync(path.join(dir, 'main.dart.js'), '// tampered\n')
  fs.writeFileSync(path.join(dir, `build-${bundleHash}/assets/NOTICES`), 'MIT License\n')
  assert.throws(() => verifyPackage(dir, { channel: 'staging', basePath: '/other/' }), error => {
    for (const part of [/does not describe main\.dart\.js/, /says production, not staging/, /not based on \/other\//, /lacks the app's own licence/]) assert.match(error.message, part)
    return true
  })
})

test('versions and base paths', () => {
  assert.deepEqual(pubspecVersion('name: x\nversion: 1.2.0+7\n'), { full: '1.2.0+7', name: '1.2.0' })
  assert.deepEqual(pubspecVersion('version: 1.2.0\n'), { full: '1.2.0', name: '1.2.0' })
  assert.throws(() => pubspecVersion('name: x\n'), /no version/)
  assert.equal(normalizeBasePath('companion-app'), '/companion-app/')
  assert.equal(normalizeBasePath('/'), '/')
  assert.throws(() => normalizeBasePath('/../x/'), /Invalid/)
  assert.throws(() => normalizeBasePath('/a"b/'), /Invalid/)
})

test('production keeps the app\'s own icons; a package with the other channel\'s icons is refused', () => {
  const production = flutterBuild('/companion-app/')
  packageWeb(production, options('production', '/companion-app/'))
  for (const icon of stagingIconFiles()) assert.deepEqual(fs.readFileSync(path.join(production, icon)), PRODUCTION_ICON, icon)
  assert.match(read(production, 'index.html'), new RegExp(PRODUCTION_ICON.toString('base64')))
  // A staging icon slipped into production.
  fs.copyFileSync(path.join(STAGING_ICONS, 'favicon.png'), path.join(production, 'favicon.png'))
  assert.throws(() => verifyPackage(production, { channel: 'production', basePath: '/companion-app/' }), /favicon\.png does not match the channel/)

  // A staging build that lost one.
  const staging = flutterBuild('/')
  packageWeb(staging, options('staging', '/'))
  fs.writeFileSync(path.join(staging, 'icons/Icon-512.png'), PRODUCTION_ICON)
  assert.throws(() => verifyPackage(staging, { channel: 'staging', basePath: '/' }), /icons\/Icon-512\.png does not match the channel/)
})

test('a staging build fails loudly when Flutter stops shipping an icon it replaces', () => {
  const dir = flutterBuild('/')
  fs.rmSync(path.join(dir, 'favicon.png'))
  assert.throws(() => packageWeb(dir, options('staging', '/')), /favicon\.png not found/)
})

test('the staging icons are the size of the icons they replace', () => {
  const size = file => { const png = fs.readFileSync(file); return [png.readUInt32BE(16), png.readUInt32BE(20)] }
  for (const icon of stagingIconFiles()) {
    assert.deepEqual(size(path.join(STAGING_ICONS, icon)), size(path.join('web', icon)), icon)
    assert.notDeepEqual(fs.readFileSync(path.join(STAGING_ICONS, icon)), fs.readFileSync(path.join('web', icon)), icon)
  }
})

/** The files of the cloud's channel, as `scripts/cloud-files.mjs` leaves them. */
function cloudFiles() {
  const files = fs.mkdtempSync(path.join(os.tmpdir(), 'companion-cloud-')), libraries = path.join(files, 'libraries')
  fs.mkdirSync(path.join(libraries, 'fonts'), { recursive: true })
  fs.writeFileSync(path.join(files, 'companion-cloud.js'), 'globalThis.specrailsCloud = {}\n')
  fs.writeFileSync(path.join(libraries, 'zxing.js'), 'x')
  fs.writeFileSync(path.join(libraries, 'fonts', 'letters.woff2'), 'x')
  return { files, libraries }
}

test('cloud: its own address, nothing from other sites, and headers that let the page reach nothing else', () => {
  const dir = flutterBuild('/')
  const info = packageWeb(dir, { ...options('cloud', '/'), cloud: cloudFiles() })
  assert.deepEqual(verifyPackage(dir, { channel: 'cloud', basePath: '/' }), info)
  assert.equal(info.trial, undefined)
  const page = read(dir, 'index.html')
  const scripts = [...page.matchAll(/<script\b([^>]*)>([^<]*)<\/script>/g)]
  // The address is cleaned first; the cloud is there before the app; nothing is written inside the page.
  assert.deepEqual(scripts.map(([, how]) => /src="\/?([\w./-]+)\?v=[0-9a-f]{16}"/.exec(how)[1]), ['cloud/address.js', 'cloud/page-1.js', 'cloud/companion-cloud.js', 'flutter_bootstrap.js'])
  assert.ok(scripts.every(([, , code]) => code === ''))
  assert.ok(scripts.slice(2).every(([, how]) => how.endsWith(' defer')))
  assert.equal(read(dir, 'cloud/page-1.js'), "localStorage.getItem('sr-theme')")
  const bootstrap = read(dir, 'flutter_bootstrap.js')
  assert.doesNotMatch(bootstrap, /serviceWorkerSettings/)
  assert.ok(!fs.existsSync(path.join(dir, 'flutter_service_worker.js')))
  assert.match(bootstrap, new RegExp(`canvasKitBaseUrl: "/build-${info.bundleHash}/canvaskit/", fontFallbackBaseUrl: "/cloud/libraries/fonts/"`))
  assert.equal(fs.existsSync(path.join(dir, `build-${info.bundleHash}/canvaskit/chromium/canvaskit.wasm`)), true)
  for (const file of ['signal.php', 'canvaskit', 'cloud/README.md', `build-${info.bundleHash}/canvaskit/skwasm.wasm`]) assert.equal(fs.existsSync(path.join(dir, file)), false, file)
  assert.doesNotMatch(page, /noindex/)
  const rules = read(dir, '.htaccess')
  for (const [name, value] of Object.entries(cloudHeaders())) assert.ok(rules.includes(`\nHeader always set ${name} "${value}"\n`), name)
  assert.ok(rules.includes('\nAddType application/wasm .wasm\n'))
  // Not optional: a host that cannot send them must not serve the page.
  assert.ok(rules.indexOf('</IfModule>') < rules.indexOf('Header always set'))
  assert.match(rules, /no-cache/)
  // The worker of the notices: at the root, as it was written, and asked for again every time.
  assert.equal(read(dir, 'notices-worker.js'), fs.readFileSync('web/cloud/notices-worker.js', 'utf8'))
  assert.equal(fs.existsSync(path.join(dir, 'cloud/notices-worker.js')), false)
  const revalidated = new RegExp(/<FilesMatch "([^"]+)">/.exec(rules)[1])
  for (const file of ['notices-worker.js', 'zxing.js', 'index.html']) assert.match(file, revalidated)
  assert.doesNotMatch('companion-cloud.js', revalidated)
})

test('the headers of the cloud, word for word', () => {
  const headers = cloudHeaders()
  assert.equal(headers['Content-Security-Policy'], "default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; font-src 'self'; img-src 'self' data: blob:; media-src 'self' blob:; connect-src 'self' https://cloud.specrails.dev https://specrails.dev/companion-signal.php; worker-src 'self'; manifest-src 'self'; base-uri 'self'; form-action 'none'; frame-ancestors 'none'")
  assert.equal(headers['Strict-Transport-Security'], 'max-age=31536000')
  assert.equal(headers['X-Content-Type-Options'], 'nosniff')
  assert.equal(headers['Referrer-Policy'], 'no-referrer')
  assert.match(headers['Permissions-Policy'], /camera=\(self\), microphone=\(\)/)
  // The mailbox is the one the app knows.
  const mailbox = /https:\/\/[\w./-]+\.php/.exec(fs.readFileSync('lib/data/signaling_reconnect.dart', 'utf8'))[0]
  assert.ok(headers['Content-Security-Policy'].includes(` ${mailbox};`))
})

test('cloud: a package that lost its protection is refused, and a trial says it is one', () => {
  const broken = change => {
    const dir = flutterBuild('/')
    packageWeb(dir, { ...options('cloud', '/'), cloud: cloudFiles() })
    change(dir)
    return () => verifyPackage(dir, { channel: 'cloud', basePath: '/' })
  }
  const edit = (file, from, to) => dir => fs.writeFileSync(path.join(dir, file), read(dir, file).replace(from, to))
  assert.throws(broken(edit('.htaccess', "'wasm-unsafe-eval'", "'unsafe-inline'")), /lacks Header always set Content-Security-Policy/)
  assert.throws(broken(edit('.htaccess', 'AddType application/wasm .wasm\n', '')), /does not say what a \.wasm file is/)
  assert.throws(broken(edit('index.html', '<head>', '<head><script src="other.js"></script>')), /before the address is read/)
  assert.throws(broken(edit('index.html', '<title>', '<script>go()</script><title>')), /a script written inside/)
  assert.throws(broken(edit('index.html', /<script src="\/cloud\/companion-cloud[^>]*><\/script>/, '')), /before the cloud is there/)
  assert.throws(broken(edit('cloud/companion-cloud.js', 'globalThis', 'window')), /does not describe companion-cloud\.js/)
  assert.throws(broken(dir => fs.rmSync(path.join(dir, 'cloud/libraries/zxing.js'))), /QR reader/)
  assert.throws(broken(dir => fs.rmSync(path.join(dir, 'notices-worker.js'))), /notices-worker\.js is not at the root/)
  assert.throws(broken(edit('notices-worker.js', 'renotify', 'silent')), /notices-worker\.js is not at the root/)
  assert.throws(broken(edit('.htaccess', '|notices-worker\\.js', '')), /does not have notices-worker\.js revalidated/)

  const dir = flutterBuild('/')
  const info = packageWeb(dir, { ...options('cloud', '/'), cloud: { ...cloudFiles(), server: 'http://127.0.0.1:4000', trial: true } })
  verifyPackage(dir, { channel: 'cloud', basePath: '/' })
  assert.equal(info.trial, true)
  // Linked, not copied: its stand-ins may be one file under hundreds of names.
  assert.equal(fs.lstatSync(path.join(dir, 'cloud/libraries')).isSymbolicLink(), true)
  assert.match(read(dir, '.htaccess'), /connect-src 'self' http:\/\/127\.0\.0\.1:4000 /)
})

test('no other channel carries anything of the cloud', () => {
  for (const channel of ['production', 'staging', 'demo']) {
    const dir = flutterBuild('/x/')
    packageWeb(dir, options(channel, '/x/'))
    verifyPackage(dir, { channel, basePath: '/x/' })
    assert.equal(fs.existsSync(path.join(dir, 'cloud')), false)
    assert.equal(fs.existsSync(path.join(dir, 'notices-worker.js')), false)
    assert.doesNotMatch(read(dir, '.htaccess'), /Content-Security-Policy|notices-worker/)
    assert.match(read(dir, 'index.html'), /flutter_bootstrap\.js\?v=[0-9a-f]+" async>/)
    fs.writeFileSync(path.join(dir, 'notices-worker.js'), 'x')
    assert.throws(() => verifyPackage(dir, { channel, basePath: '/x/' }), /do not belong in this channel/)
  }
})
