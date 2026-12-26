import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { cloudHeaders } from './build-web.mjs'
import { headersOf, liveProblems, whatRuns } from './check-cloud.mjs'

const URL_OF_IT = 'https://companion.example/'

function uploaded() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'check-cloud-'))
  const write = (file, text) => {
    fs.mkdirSync(path.dirname(path.join(dir, file)), { recursive: true })
    fs.writeFileSync(path.join(dir, file), text)
  }
  write('.htaccess', Object.entries(cloudHeaders()).map(([name, value]) => `Header always set ${name} "${value}"\n`).join(''))
  for (const file of ['index.html', 'build-info.json', 'main.dart.js', 'cloud/companion-cloud.js', 'notices-worker.js', 'cloud/libraries/fonts/a.woff2', 'build-1/canvaskit/canvaskit.wasm']) write(file, `what ${file} says`)
  return dir
}

const TYPES = { '.js': 'application/x-javascript', '.wasm': 'application/wasm', '.html': 'text/html; charset=UTF-8', '.json': 'application/json' }

/** A host that serves `dir` as it asks; `change` gets each answer before it goes out. */
const host = (dir, change = () => {}) => async address => {
  const { protocol, pathname } = new URL(address)
  if (protocol === 'http:') {
    const answer = { status: 301, headers: { location: URL_OF_IT } }
    change('without https', answer)
    return new Response(null, answer)
  }
  const file = pathname.slice(1) || 'index.html'
  const answer = { body: fs.readFileSync(path.join(dir, file)), headers: { 'content-type': TYPES[path.extname(file)], ...headersOf(dir) } }
  change(file, answer)
  return new Response(answer.body, { headers: answer.headers })
}
const problems = (dir, change) => liveProblems(dir, URL_OF_IT, { request: host(dir, change) })

test('an address that serves what was uploaded, with its headers, is right', async () => {
  const dir = uploaded()
  assert.deepEqual(whatRuns(dir), ['index.html', 'build-info.json', 'build-1/canvaskit/canvaskit.wasm', 'cloud/companion-cloud.js', 'main.dart.js', 'notices-worker.js'])
  assert.equal(Object.keys(headersOf(dir)).length, Object.keys(cloudHeaders()).length)
  assert.deepEqual(await problems(dir), [])
})

test('a script that is another one, a header the host leaves out or changes, are said', async () => {
  const dir = uploaded()
  assert.deepEqual(await problems(dir, (file, answer) => { if (file === 'cloud/companion-cloud.js') answer.body = 'another' }), ['cloud/companion-cloud.js is not the one that was uploaded'])
  assert.deepEqual(await problems(dir, (file, answer) => { if (file === 'notices-worker.js') answer.body = 'the one of before' }), ['notices-worker.js is not the one that was uploaded'])
  assert.deepEqual(await problems(dir, (file, answer) => { if (file === 'index.html') delete answer.headers['Content-Security-Policy'] }), ['index.html comes without Content-Security-Policy'])
  assert.deepEqual(await problems(dir, (file, answer) => { if (file === 'main.dart.js') answer.headers['Strict-Transport-Security'] = 'max-age=0' }), ['main.dart.js comes with another Strict-Transport-Security'])
})

test('a file that comes as something else than what it is does not run, and that is said', async () => {
  const dir = uploaded(), engine = 'build-1/canvaskit/canvaskit.wasm'
  assert.deepEqual(await problems(dir, (file, answer) => { if (file === engine) answer.headers['content-type'] = 'text/plain' }), [`${engine} comes as text/plain, and a browser does not run it`])
  assert.deepEqual(await problems(dir, (file, answer) => { if (file === 'main.dart.js') delete answer.headers['content-type'] }), ['main.dart.js comes as nothing, and a browser does not run it'])
})

test('it has to be reached through https, whatever was typed, and with a good certificate', async () => {
  const dir = uploaded()
  const [plain] = await problems(dir, (file, answer) => { if (file === 'without https') answer.status = 200 })
  assert.match(plain, /does not send to https/)
  assert.match((await problems(dir, (file, answer) => { if (file === 'without https') answer.headers.location = 'https://other.example/' }))[0], /does not send to https/)
  assert.match((await liveProblems(dir, 'http://companion.example/'))[0], /not an https address/)
  const bad = async () => { throw Object.assign(new TypeError('fetch failed'), { cause: { code: 'DEPTH_ZERO_SELF_SIGNED_CERT' } }) }
  assert.equal((await liveProblems(dir, URL_OF_IT, { request: bad }))[0], 'index.html: DEPTH_ZERO_SELF_SIGNED_CERT')
})

test('a folder that asks for no header is not checked as if it were right', async () => {
  const dir = uploaded()
  fs.writeFileSync(path.join(dir, '.htaccess'), '')
  assert.deepEqual(await problems(dir), ['.htaccess asks for no header'])
})
