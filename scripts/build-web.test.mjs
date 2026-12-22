import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { STAGING_ICONS, normalizeBasePath, packageWeb, pubspecVersion, stagingIconFiles, verifyPackage } from './build-web.mjs'

const COMMIT = 'a'.repeat(40)
const PRODUCTION_ICON = Buffer.from('the-production-icon')

/** What `flutter build web --base-href <basePath>` leaves, reduced to what packaging touches. */
function flutterBuild(basePath) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'companion-web-'))
  const write = (file, text) => {
    fs.mkdirSync(path.dirname(path.join(dir, file)), { recursive: true })
    fs.writeFileSync(path.join(dir, file), text)
  }
  write('index.html', `<head>\n<base href="${basePath}">\n<meta name="apple-mobile-web-app-title" content="Specrails">\n<link rel="apple-touch-icon" sizes="180x180" href="data:image/png;base64,${PRODUCTION_ICON.toString('base64')}"/>\n<title>Specrails Companion</title>\n<link rel="manifest" href="manifest.json">\n<style>html, body { margin: 0; }</style><script>localStorage.getItem('sr-theme')</script>\n<script src="flutter_bootstrap.js" async></script>\n`)
  // The app's own icons, as Flutter copies them from web/.
  for (const icon of stagingIconFiles()) write(icon, PRODUCTION_ICON)
  write('flutter_bootstrap.js', '_flutter.buildConfig = {"builds":[{"mainJsPath":"main.dart.js"}]};\n_flutter.loader.load({\n  serviceWorkerSettings: {}\n});\n')
  write('main.dart.js', 'console.log("app")\n')
  write('manifest.json', JSON.stringify({ name: 'Specrails Companion', short_name: 'Specrails' }))
  write('assets/AssetManifest.bin.json', '""')
  write('assets/NOTICES', 'FSL\nSIL OPEN FONT LICENSE\n')
  write('canvaskit/canvaskit.js.symbols', 'x')
  write('canvaskit/canvaskit.wasm', 'x')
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
