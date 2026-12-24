import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import vm from 'node:vm'
import { CLOUD_DIR, CONTRACT, bringLibraries, bringScript, checkLibraries, checkScript, download, libraryProblems, neededLibraries, sha256 } from './cloud-files.mjs'

const COMMIT = 'b'.repeat(40)
const folder = () => fs.mkdtempSync(path.join(os.tmpdir(), 'cloud-files-'))

test('the script of the cloud in this repository, once it is here, is the one its description says', { skip: !fs.existsSync(path.join(CLOUD_DIR, 'companion-cloud.js')) && 'not here yet' }, () => {
  checkScript()
})

test('the app and the scripts talk about the same version of it', () => {
  assert.match(fs.readFileSync(path.join(CLOUD_DIR, '..', '..', 'lib/data/cloud/cloud_host_web.dart'), 'utf8'), new RegExp(`const _contract = ${CONTRACT};`))
})

test('a new script is brought with where it came from, and an edited one is refused', () => {
  const from = folder(), dir = folder(), file = path.join(from, 'companion-cloud.js')
  fs.writeFileSync(file, 'the door')
  assert.throws(() => checkScript(dir), /not here yet[\s\S]*cloud-files\.mjs script/)
  assert.throws(() => bringScript(file, { dir }), /--desktop-commit/)
  const said = bringScript(file, { dir, desktopCommit: COMMIT })
  assert.deepEqual(said, { contract: CONTRACT, desktopCommit: COMMIT, sha256: sha256('the door') })
  assert.deepEqual(checkScript(dir), said)
  fs.appendFileSync(path.join(dir, 'companion-cloud.js'), '//')
  assert.throws(() => checkScript(dir), /is not the file companion-cloud\.json describes/)
})

test('what Desktop wrote beside its build has to agree', () => {
  const from = folder(), dir = folder(), file = path.join(from, 'companion-cloud.js')
  const beside = about => fs.writeFileSync(path.join(from, 'companion-cloud.json'), JSON.stringify(about))
  fs.writeFileSync(file, 'the door')
  beside({ contract: CONTRACT, desktopCommit: COMMIT, sha256: sha256('the door') })
  assert.equal(bringScript(file, { dir }).desktopCommit, COMMIT)
  assert.throws(() => bringScript(file, { dir, desktopCommit: 'c'.repeat(40) }), /built from b+, not from c+/)
  beside({ contract: CONTRACT, desktopCommit: COMMIT, sha256: sha256('another') })
  assert.throws(() => bringScript(file, { dir }), /describes another file/)
  beside({ contract: CONTRACT + 1, desktopCommit: COMMIT, sha256: sha256('the door') })
  assert.throws(() => bringScript(file, { dir }), /speaks contract 2/)
})

const fontList = Array.from({ length: 101 }, (_, n) => `  NotoFont(\n    'Noto Sans SC ${n}',\n    'notosanssc/v37/letters.${n}.woff2',\n  ),`).join('\n')
const defaultFont = "'${configuration.fontFallbackBaseUrl}roboto/v32/regular.woff2';"
const qrReader = "  String get scriptUrl => 'https://libraries.example/reader@1';"

test('the libraries are the ones Flutter and the QR reader would ask other sites for', () => {
  const needed = neededLibraries({ fontList, defaultFont, qrReader })
  assert.equal(needed.length, 103)
  assert.deepEqual(needed[0], { path: 'zxing.js', from: 'https://libraries.example/reader@1', licence: 'Apache-2.0' })
  assert.deepEqual(needed[1], { path: 'fonts/roboto/v32/regular.woff2', from: 'https://fonts.gstatic.com/s/roboto/v32/regular.woff2', licence: 'Apache-2.0' })
  assert.equal(needed[2].path, 'fonts/notosanssc/v37/letters.0.woff2')
  assert.throws(() => neededLibraries({ fontList: '', defaultFont, qrReader }), /changed shape/)
  assert.throws(() => neededLibraries({ fontList, defaultFont, qrReader: '' }), /QR reader/)
})

test('a missing library stops the build and says how to bring it', async () => {
  const needed = [{ path: 'fonts/a.woff2', from: 'https://x/a', licence: 'OFL-1.1' }, { path: 'zxing.js', from: 'https://x/z', licence: 'Apache-2.0' }]
  const dir = folder()
  assert.throws(() => checkLibraries(needed, { list: [], dir }), /2 of the 2 libraries[\s\S]*it comes from https:\/\/x\/a[\s\S]*cloud-files\.mjs libraries/)
  const asked = []
  const get = async url => { asked.push(url); return Buffer.from(`file of ${url}`) }
  await assert.rejects(bringLibraries(needed, { list: [], dir, locked: true, get }), /--locked/)
  assert.deepEqual(asked, [])
  const list = await bringLibraries(needed, { list: [], dir, get })
  assert.deepEqual(list[0], { ...needed[0], bytes: 19, sha256: sha256('file of https://x/a') })
  checkLibraries(needed, { list, dir })
  // Already here: not asked for again.
  await bringLibraries(needed, { list, dir, locked: true, get })
  assert.equal(asked.length, 2)
  // Changed here: brought again. Changed at its source: refused.
  fs.writeFileSync(path.join(dir, 'zxing.js'), 'changed')
  assert.deepEqual(libraryProblems(needed, { list, dir }), ['zxing.js: is not the file of web/cloud/libraries.json'])
  await bringLibraries(needed, { list, dir, locked: true, get })
  checkLibraries(needed, { list, dir })
  fs.rmSync(path.join(dir, 'zxing.js'))
  await assert.rejects(bringLibraries(needed, { list, dir, get: async () => Buffer.from('another') }), /no longer the file/)
  assert.equal(fs.existsSync(path.join(dir, 'zxing.js')), false)
})

test('what the address brings is out of it and of the history before anything else, and is given once', () => {
  const run = address => {
    const url = new URL(address), history = []
    const page = { location: { hash: url.hash, search: url.search, pathname: url.pathname }, history: { replaceState: (...args) => history.push(args) }, addEventListener() {} }
    vm.runInNewContext(fs.readFileSync(path.join(CLOUD_DIR, 'address.js'), 'utf8'), page)
    return { history, take: page.specrailsAnswer }
  }
  const back = run('https://companion.example/#code=c&state=s')
  assert.deepEqual(back.history, [[null, '', '/']])
  assert.equal(back.take(), '#code=c&state=s')
  assert.equal(back.take(), '')
  const query = run('https://companion.example/?error=access_denied&state=s')
  assert.deepEqual([query.history, query.take()], [[[null, '', '/']], '?error=access_denied&state=s'])
  const plain = run('https://companion.example/')
  assert.deepEqual([plain.history, plain.take()], [[], ''])
})

test('a file that a cut or a busy server spoils is asked for again; one that is not there is not', async () => {
  const from = 'https://fonts.example/a.woff2'
  const server = answers => {
    const asked = []
    return { asked, options: { wait: 0, request: async url => { asked.push(url); const answer = answers.shift(); if (answer instanceof Error) throw answer; return answer } } }
  }
  const twice = server([new TypeError('cut'), new Response('', { status: 503 }), new Response('a font')])
  assert.equal(String(await download(from, twice.options)), 'a font')
  assert.equal(twice.asked.length, 3)
  const gone = server([new Response('', { status: 404 })])
  await assert.rejects(download(from, gone.options), /a\.woff2 answered 404/)
  assert.equal(gone.asked.length, 1)
  const never = server(Array.from({ length: 9 }, () => new TypeError('cut')))
  await assert.rejects(download(from, never.options), /cut/)
  assert.equal(never.asked.length, 4)
  await assert.rejects(download(from, server([new Response('<p>', { headers: { 'content-type': 'text/html' } })]).options), /answered a page/)
})
