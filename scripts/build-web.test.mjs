import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { normalizeBasePath, packageWeb, pubspecVersion, verifyPackage } from './build-web.mjs'

const COMMIT = 'a'.repeat(40)

/** What `flutter build web --base-href <basePath>` leaves, reduced to what packaging touches. */
function flutterBuild(basePath) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'companion-web-'))
  const write = (file, text) => {
    fs.mkdirSync(path.dirname(path.join(dir, file)), { recursive: true })
    fs.writeFileSync(path.join(dir, file), text)
  }
  write('index.html', `<base href="${basePath}">\n<meta name="apple-mobile-web-app-title" content="Specrails">\n<title>Specrails Companion</title>\n<script src="flutter_bootstrap.js" async></script>\n`)
  write('flutter_bootstrap.js', '_flutter.buildConfig = {"builds":[{"mainJsPath":"main.dart.js"}]};\n_flutter.loader.load({\n  serviceWorkerSettings: {}\n});\n')
  write('main.dart.js', 'console.log("app")\n')
  write('manifest.json', JSON.stringify({ name: 'Specrails Companion', short_name: 'Specrails' }))
  write('assets/AssetManifest.bin.json', '""')
  write('assets/NOTICES', 'Functional Source License\nSIL OPEN FONT LICENSE\n')
  write('canvaskit/canvaskit.js.symbols', 'x')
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
  assert.match(read(dir, 'index.html'), /noindex/)
})

test('a Flutter build whose files changed shape fails instead of shipping unversioned URLs', () => {
  const dir = flutterBuild('/companion-app/')
  fs.writeFileSync(path.join(dir, 'flutter_bootstrap.js'), 'something else')
  assert.throws(() => packageWeb(dir, options('production', '/companion-app/')), /Flutter's build changed/)
})

test('verification names what is wrong', () => {
  const dir = flutterBuild('/companion-app/')
  packageWeb(dir, options('production', '/companion-app/'))
  fs.appendFileSync(path.join(dir, 'main.dart.js'), '// tampered\n')
  fs.writeFileSync(path.join(dir, 'assets/NOTICES'), 'MIT License\n')
  assert.throws(() => verifyPackage(dir, { channel: 'staging', basePath: '/other/' }), error => {
    for (const part of [/does not describe main\.dart\.js/, /says production, not staging/, /not based on \/other\//, /lacks "Functional Source License"/]) assert.match(error.message, part)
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
