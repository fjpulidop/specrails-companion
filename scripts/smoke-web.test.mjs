import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { cloudHeaders, ENGINE_TYPE } from './build-web.mjs'

const chrome = [process.env.CHROME, '/usr/bin/google-chrome', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'].some(file => file && fs.existsSync(file))

/** A page packaged as the app of the cloud, that starts as Flutter does and asks for a font in Chinese. */
function site(change = () => {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'companion-site-'))
  const write = (file, text) => {
    fs.mkdirSync(path.dirname(path.join(dir, file)), { recursive: true })
    fs.writeFileSync(path.join(dir, file), text)
  }
  write('build-info.json', JSON.stringify({ channel: 'cloud' }))
  write('.htaccess', ENGINE_TYPE + Object.entries(cloudHeaders()).map(([name, value]) => `Header always set ${name} "${value}"\n`).join(''))
  write('cloud/libraries/fonts/notosanssc/letters.woff2', 'x')
  write('cloud/companion-cloud.js', 'globalThis.specrailsCloud = { contract: 1 }')
  write('notices-worker.js', fs.readFileSync('web/cloud/notices-worker.js', 'utf8'))
  write('index.html', '<base href="/"><meta charset="UTF-8"><body><script src="cloud/companion-cloud.js" defer></script><script src="app.js" defer></script>')
  // The smallest engine there is, started as Flutter starts its own.
  write('engine.wasm', Buffer.from([0, 0x61, 0x73, 0x6d, 1, 0, 0, 0]))
  write('app.js', `
    WebAssembly.compileStreaming(fetch('/engine.wasm'))
    if (location.origin !== 'https://companion.specrails.dev') throw new Error('not at its address')
    document.body.append(document.createElement('flutter-view'))
    if (navigator.language.startsWith('zh')) fetch('/cloud/libraries/fonts/notosanssc/letters.woff2')
  `)
  change({ dir, write, read: file => fs.readFileSync(path.join(dir, file), 'utf8') })
  return dir
}

const smoke = dir => spawnSync(process.execPath, ['scripts/smoke-web.mjs', dir], { encoding: 'utf8', timeout: 90_000 })

test('the page of the cloud is tried at its own address with the headers the host sends', { skip: !chrome && 'Chrome is not here' }, () => {
  const { status, stdout, stderr } = smoke(site())
  assert.equal(status, 0, stderr)
  assert.match(stdout, /starts at https:\/\/companion\.specrails\.dev\//)
})

test('Chrome is started away from the keychain of whoever is at the computer', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'companion-chrome-')), said = path.join(dir, 'said')
  const stand = path.join(dir, 'chrome')
  fs.writeFileSync(stand, `#!/bin/sh\nprintf '%s\\n' "$@" > '${said}'\necho '<flutter-view>'\n`, { mode: 0o755 })
  fs.writeFileSync(path.join(dir, 'index.html'), '<base href="/">')
  const { status, stderr } = spawnSync(process.execPath, ['scripts/smoke-web.mjs', dir], { encoding: 'utf8', timeout: 30_000, env: { ...process.env, CHROME: stand } })
  assert.equal(status, 0, stderr)
  const options = fs.readFileSync(said, 'utf8').split('\n')
  for (const option of ['--headless=new', '--use-mock-keychain', '--password-store=basic']) assert.ok(options.includes(option), option)
})

test('anything those headers stop fails, and says what it was', { skip: !chrome && 'Chrome is not here' }, () => {
  const { status, stderr } = smoke(site(({ write, read }) => {
    write('index.html', `${read('index.html')}<script>go()</script>`)
    write('app.js', `${read('app.js')}\nfetch('https://libraries.example/reader.js').catch(() => {})`)
  }))
  assert.equal(status, 1)
  assert.match(stderr, /script-src-elem: inline/)
  assert.match(stderr, /connect-src: https:\/\/libraries\.example/)
})

test('without the headers, or without letters for Chinese, it fails too', { skip: !chrome && 'Chrome is not here' }, () => {
  assert.match(smoke(site(({ write }) => write('.htaccess', ''))).stderr, /no Content-Security-Policy/)
  assert.match(smoke(site(({ write, read }) => write('app.js', read('app.js').replace(/if \(navigator[^\n]*/, '')))).stderr, /no Chinese font/)
})

test('a folder that leaves the type of the engine to its host does not start there', { skip: !chrome && 'Chrome is not here' }, () => {
  const { status, stderr } = smoke(site(({ write, read }) => write('.htaccess', read('.htaccess').replace(ENGINE_TYPE, ''))))
  assert.equal(status, 1)
  assert.match(stderr, /Incorrect response MIME type/)
})

test('the script that opens the cloud has to run to its end and speak as the app does', { skip: !chrome && 'Chrome is not here' }, () => {
  assert.match(smoke(site(({ write }) => write('cloud/companion-cloud.js', 'global.x = 1'))).stderr, /Uncaught ReferenceError: global is not defined/)
  assert.match(smoke(site(({ write }) => write('cloud/companion-cloud.js', 'globalThis.specrailsCloud = { contract: 2 }'))).stderr, /speaks another contract/)
})

test('the worker of the notices has to install, and the page has to start with it there', { skip: !chrome && 'Chrome is not here' }, () => {
  assert.match(smoke(site(({ write }) => write('notices-worker.js', 'nonsense('))).stderr, /Uncaught SyntaxError/)
  // One that puts itself between the page and its files leaves it without them.
  const between = site(({ write, read }) => write('notices-worker.js', `${read('notices-worker.js')}\nself.addEventListener('fetch', event => event.respondWith(Response.error()))`))
  assert.match(smoke(between).stderr, /Chrome printed nothing/)
})
