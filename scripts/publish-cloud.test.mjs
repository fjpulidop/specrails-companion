import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { execFileSync, spawnSync } from 'node:child_process'

// The commands are the ones of the workflow, as they are written there.
const workflow = fs.readFileSync(new URL('../.github/workflows/publish-cloud.yml', import.meta.url), 'utf8')
const unpacking = /\n {6}- name: Unpack it\n(?: {8}.*\n)*? {8}run: \|\n((?: {10}.*\n|\n)+)/.exec(workflow)[1].replace(/^ {10}/gm, '')
const itsTools = { skip: spawnSync('jq', ['--version']).status !== 0 && 'the workflow runs on Linux, with jq' }

/** Unpacks a release with the files of `main` beside it, and says what would be uploaded as the worker. */
function unpack(release, main = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'publish-cloud-'))
  const write = (at, files) => Object.entries(files).forEach(([file, text]) => {
    fs.mkdirSync(path.dirname(path.join(dir, at, file)), { recursive: true })
    fs.writeFileSync(path.join(dir, at, file), text)
  })
  write('release', { 'build-info.json': '{"channel":"cloud"}', 'index.html': 'the page', ...release })
  write('.', main)
  execFileSync('tar', ['-czf', 'specrails-companion-cloud.tar.gz', '-C', 'release', '.'], { cwd: dir })
  const { status, stdout, stderr } = spawnSync('bash', ['-c', unpacking], { cwd: dir, encoding: 'utf8' })
  const worker = path.join(dir, 'site/notices-worker.js')
  const page = fs.existsSync(path.join(dir, 'site/index.html'))
  const went = { status, said: stdout + stderr, page, worker: fs.existsSync(worker) ? fs.readFileSync(worker, 'utf8') : null }
  fs.rmSync(dir, { recursive: true, force: true })
  return went
}

test('a release goes with its own worker, and one from before the notices with the one of main', itsTools, () => {
  const main = { 'web/cloud/notices-worker.js': 'the one of main' }
  for (const [release, worker] of [[{ 'notices-worker.js': 'its own' }, 'its own'], [{}, 'the one of main']]) {
    const went = unpack(release, main)
    assert.equal(went.status, 0, went.said)
    assert.equal(went.worker, worker)
    assert.doesNotMatch(went.said, /::warning::/)
  }
})

test('with no worker on main either, going back is not stopped: it is said', itsTools, () => {
  const went = unpack({})
  assert.equal(went.status, 0, went.said)
  assert.equal(went.page, true)
  assert.equal(went.worker, null)
  assert.match(went.said, /^::warning::Neither this release nor main has notices-worker\.js/m)
})

test('a trial, or a build of another address, is never unpacked to be published', itsTools, () => {
  for (const about of ['{"channel":"cloud","trial":true}', '{"channel":"production"}']) assert.notEqual(unpack({ 'build-info.json': about }).status, 0, about)
})
