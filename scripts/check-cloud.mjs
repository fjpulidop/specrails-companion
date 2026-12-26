#!/usr/bin/env node
// After publishing the app of the cloud's address: fails unless that address
// serves exactly what was uploaded, with every header its .htaccess asks for,
// and sends whoever arrives without https to https.
//
//   node scripts/check-cloud.mjs <uploaded folder> https://companion.specrails.dev/
//
// The certificate is always checked. Pure helpers are exported for
// scripts/check-cloud.test.mjs.
import fs from 'node:fs'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

/** The headers a packaged folder asks its host for. */
export const headersOf = dir => Object.fromEntries([...fs.readFileSync(path.join(dir, '.htaccess'), 'utf8').matchAll(/^Header always set (\S+) "([^"]*)"$/gm)].map(([, name, value]) => [name, value]))

/** What a browser asks of a file before it runs it. */
const RUNS_AS = { '.wasm': /^application\/wasm$/, '.js': /^(text|application)\/(x-)?javascript$/ }

/** The page and everything in it that runs. */
export function whatRuns(dir) {
  const files = fs.readdirSync(dir, { recursive: true, withFileTypes: true })
    .filter(entry => entry.isFile() && /\.(js|wasm)$/.test(entry.name))
    .map(entry => path.relative(dir, path.join(entry.parentPath, entry.name)).split(path.sep).join('/'))
  return ['index.html', 'build-info.json', ...files.sort()]
}

/** What the address at `url` does otherwise, in words; empty when it is right. */
export async function liveProblems(dir, url, { request = fetch, mark = Date.now() } = {}) {
  if (!url.startsWith('https://')) return [`${url} is not an https address`]
  const headers = Object.entries(headersOf(dir)), problems = []
  if (!headers.length) return ['.htaccess asks for no header']
  const ask = (address, how) => request(address, { ...how, cache: 'no-store', signal: AbortSignal.timeout(60_000) })
  for (const file of whatRuns(dir)) {
    try {
      const response = await ask(`${url}${file === 'index.html' ? '' : file}?check=${mark}`)
      if (!Buffer.from(await response.arrayBuffer()).equals(fs.readFileSync(path.join(dir, file)))) problems.push(`${file} is not the one that was uploaded`)
      const type = (response.headers.get('content-type') ?? 'nothing').split(';')[0].trim(), expected = RUNS_AS[path.extname(file)]
      if (expected && !expected.test(type)) problems.push(`${file} comes as ${type}, and a browser does not run it`)
      for (const [name, value] of headers) {
        const sent = response.headers.get(name)
        if (sent !== value) problems.push(`${file} comes ${sent === null ? 'without' : 'with another'} ${name}`)
      }
    } catch (error) { problems.push(`${file}: ${error.cause?.code ?? error.message}`) }
  }
  try {
    const plain = await ask(url.replace('https:', 'http:'), { redirect: 'manual' })
    if (![301, 302, 307, 308].includes(plain.status) || !plain.headers.get('location')?.startsWith(url)) problems.push('without https it does not send to https: turn on "Force HTTPS" at the host')
  } catch (error) { problems.push(`without https: ${error.cause?.code ?? error.message}`) }
  return problems
}

async function main() {
  const [dir, url] = process.argv.slice(2)
  if (!dir || !url) throw new Error('Say which folder was uploaded and to which address')
  let problems = []
  // The host takes a moment to serve what it has just been given.
  for (let attempt = 1; attempt <= 6; attempt++) {
    if (attempt > 1) await new Promise(done => setTimeout(done, 10_000))
    problems = await liveProblems(dir, url, { mark: `${Date.now()}-${attempt}` })
    if (!problems.length) break
  }
  if (problems.length) throw new Error(`${url} is not right:\n- ${problems.slice(0, 20).join('\n- ')}${problems.length > 20 ? `\n- and ${problems.length - 20} more` : ''}`)
  const { sourceVersion, sourceCommit } = JSON.parse(fs.readFileSync(path.join(dir, 'build-info.json'), 'utf8'))
  console.log(`✓ Live: ${sourceVersion} (${sourceCommit.slice(0, 7)}) at ${url}`)
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => { console.error(`✗ ${error.message}`); process.exit(1) })
}
