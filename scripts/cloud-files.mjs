#!/usr/bin/env node
// The files the web app of the cloud's own address (`--channel cloud`) carries
// and this repository does not make: the script that owns the keys, built from
// Desktop, and the libraries every other channel loads from other sites, which
// that address serves by itself.
//
//   node scripts/cloud-files.mjs check                  what is missing
//   node scripts/cloud-files.mjs script <companion-cloud.js> [--desktop-commit <sha>]
//   node scripts/cloud-files.mjs libraries [--locked]   brings them and notes their hashes
//
// The script and its description are committed in web/cloud/. The libraries
// (hundreds of font files) are not: web/cloud/libraries.json has the source,
// licence, size and hash of each one, and `libraries` brings them to
// build/cloud-libraries/. `--locked` takes nothing that is not in that list.
//
// Pure helpers are exported for scripts/cloud-files.test.mjs.
import { createHash } from 'node:crypto'
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { parseArgs } from 'node:util'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
export const CLOUD_DIR = path.join(root, 'web', 'cloud')
export const LIBRARIES_DIR = path.join(root, 'build', 'cloud-libraries')

/** The version of the script this app talks to (lib/data/cloud/cloud_host_web.dart says the same). */
export const CONTRACT = 1
const SCRIPT = 'companion-cloud.js'
const ABOUT = 'companion-cloud.json'

export const sha256 = bytes => createHash('sha256').update(bytes).digest('hex')
const readJson = file => JSON.parse(fs.readFileSync(file, 'utf8'))
const COMMIT = /^[0-9a-f]{40}$/

/** What the committed script is. Throws when it is missing or is not the one its description says. */
export function checkScript(dir = CLOUD_DIR) {
  const file = path.join(dir, SCRIPT), about = path.join(dir, ABOUT)
  if (!fs.existsSync(file) || !fs.existsSync(about)) {
    throw new Error(`The script of the cloud is not here yet (${path.relative(root, file)} and ${ABOUT}). Build it in Desktop and bring it with: node scripts/cloud-files.mjs script <companion-cloud.js>`)
  }
  const said = readJson(about)
  if (said.contract !== CONTRACT) throw new Error(`${ABOUT} says contract ${said.contract}; this app talks to ${CONTRACT}`)
  if (!COMMIT.test(said.desktopCommit)) throw new Error(`${ABOUT} does not say which commit of Desktop it was built from`)
  if (said.sha256 !== sha256(fs.readFileSync(file))) throw new Error(`${SCRIPT} is not the file ${ABOUT} describes: bring it again instead of editing it`)
  return said
}

/** Puts a new script in `dir`. What Desktop's build wrote beside it, when it did, has to agree. */
export function bringScript(from, { desktopCommit, dir = CLOUD_DIR } = {}) {
  const bytes = fs.readFileSync(from), beside = path.join(path.dirname(from), ABOUT)
  const built = fs.existsSync(beside) ? readJson(beside) : { contract: CONTRACT }
  const commit = desktopCommit ?? built.desktopCommit
  if (built.sha256 !== undefined && built.sha256 !== sha256(bytes)) throw new Error(`${beside} describes another file`)
  if (built.contract !== CONTRACT) throw new Error(`It speaks contract ${built.contract}; this app talks to ${CONTRACT}`)
  if (!COMMIT.test(commit ?? '')) throw new Error('Say which commit of Desktop it was built from: --desktop-commit <40 characters>')
  if (built.desktopCommit !== undefined && built.desktopCommit !== commit) throw new Error(`It was built from ${built.desktopCommit}, not from ${commit}`)
  const said = { contract: CONTRACT, desktopCommit: commit, sha256: sha256(bytes) }
  fs.mkdirSync(dir, { recursive: true })
  fs.writeFileSync(path.join(dir, SCRIPT), bytes)
  fs.writeFileSync(path.join(dir, ABOUT), `${JSON.stringify(said, null, 2)}\n`)
  return said
}

/** Every library the app may ask for: read from the Flutter and the QR reader it is built with, so a new version of either cannot leave one behind. */
export function neededLibraries({ fontList, defaultFont, qrReader }) {
  const fonts = [...fontList.matchAll(/NotoFont\(\s*'[^']+',\s*'([^']+\.woff2)'/g)].map(([, file]) => file)
  const roboto = /fontFallbackBaseUrl\}([\w./-]+\.woff2)/.exec(defaultFont)?.[1]
  const reader = /scriptUrl => '(https:\/\/[^']+)'/.exec(qrReader)?.[1]
  if (fonts.length < 100 || !roboto) throw new Error("Flutter's list of fonts changed shape: scripts/cloud-files.mjs has to read it another way")
  if (!reader) throw new Error('The QR reader says where its library is in another way: scripts/cloud-files.mjs has to read it')
  return [
    { path: 'zxing.js', from: reader, licence: 'Apache-2.0' },
    { path: `fonts/${roboto}`, from: `https://fonts.gstatic.com/s/${roboto}`, licence: 'Apache-2.0' },
    ...fonts.map(file => ({ path: `fonts/${file}`, from: `https://fonts.gstatic.com/s/${file}`, licence: 'OFL-1.1' })),
  ]
}

/** [neededLibraries] of the Flutter and the packages of this machine. */
export function librariesOfThisBuild() {
  const flutterRoot = process.env.FLUTTER_ROOT ?? JSON.parse(execFileSync('flutter', ['--version', '--machine'], { encoding: 'utf8' })).flutterRoot
  const engine = path.join(flutterRoot, 'bin', 'cache', 'flutter_web_sdk', 'lib', '_engine', 'engine')
  const packages = readJson(path.join(root, '.dart_tool', 'package_config.json')).packages
  const reader = fileURLToPath(packages.find(one => one.name === 'mobile_scanner').rootUri)
  const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8')
  return neededLibraries({
    fontList: read(engine, 'font_fallback_data.dart'),
    defaultFont: read(engine, 'canvaskit', 'fonts.dart'),
    qrReader: read(reader, 'lib', 'src', 'web', 'zxing', 'zxing_barcode_reader.dart'),
  })
}

const listFile = dir => path.join(dir, 'libraries.json')
const readList = dir => (fs.existsSync(listFile(dir)) ? readJson(listFile(dir)) : [])

/** What is wrong with each needed library, in words; empty when all are here and are the ones of the list. */
export function libraryProblems(needed, { list, dir = LIBRARIES_DIR }) {
  const known = new Map(list.map(one => [one.path, one]))
  return needed.flatMap(({ path: name, from }) => {
    const file = path.join(dir, name), entry = known.get(name)
    if (!entry) return [`${name}: not in web/cloud/libraries.json (it comes from ${from})`]
    if (!fs.existsSync(file)) return [`${name}: not in ${path.relative(root, dir) || dir}`]
    return sha256(fs.readFileSync(file)) === entry.sha256 ? [] : [`${name}: is not the file of web/cloud/libraries.json`]
  })
}

/** Throws unless every library is here and is the one of the list. */
export function checkLibraries(needed, { list = readList(CLOUD_DIR), dir = LIBRARIES_DIR } = {}) {
  const problems = libraryProblems(needed, { list, dir })
  if (!problems.length) return
  const shown = problems.slice(0, 5).map(problem => `\n- ${problem}`).join('')
  throw new Error(`${problems.length} of the ${needed.length} libraries of the cloud's web app are missing or wrong:${shown}${problems.length > 5 ? `\n- and ${problems.length - 5} more` : ''}\nBring them with: node scripts/cloud-files.mjs libraries`)
}

/** Brings what is missing with `get` and answers the new list. With `locked`, only files whose hash is already known. */
export async function bringLibraries(needed, { list, dir = LIBRARIES_DIR, locked = false, get }) {
  const known = new Map(list.map(one => [one.path, one]))
  const next = []
  for (const { path: name, from, licence } of needed) {
    const file = path.join(dir, name), entry = known.get(name)
    if (!entry && locked) throw new Error(`${name} is not in web/cloud/libraries.json: run this without --locked, look at what is new and commit the list`)
    let bytes = fs.existsSync(file) ? fs.readFileSync(file) : null
    if (!bytes || (entry && sha256(bytes) !== entry.sha256)) {
      bytes = await get(from)
      if (entry && sha256(bytes) !== entry.sha256) throw new Error(`${from} is no longer the file of web/cloud/libraries.json`)
      fs.mkdirSync(path.dirname(file), { recursive: true })
      fs.writeFileSync(file, bytes)
    }
    next.push({ path: name, from, licence, bytes: bytes.length, sha256: sha256(bytes) })
  }
  return next
}

/** Hundreds of files: one that a cut or a busy server spoils is asked for again. */
export async function download(url, { request = fetch, wait = 2000 } = {}) {
  let response
  for (let attempt = 1; ; attempt++) {
    try {
      response = await request(url, { signal: AbortSignal.timeout(60_000) })
      if (response.ok) break
      if (response.status < 500 && response.status !== 429) attempt = 4
      throw new Error(`${url} answered ${response.status}`)
    } catch (error) {
      if (attempt >= 4) throw error
      await new Promise(done => setTimeout(done, wait * attempt))
    }
  }
  const type = response.headers.get('content-type') ?? ''
  if (type.includes('text/html')) throw new Error(`${url} answered a page, not a file`)
  return Buffer.from(await response.arrayBuffer())
}

async function main() {
  const { values, positionals: [command, file] } = parseArgs({
    allowPositionals: true,
    options: { 'desktop-commit': { type: 'string' }, locked: { type: 'boolean', default: false } },
  })
  if (command === 'script' && file) {
    const said = bringScript(path.resolve(file), { desktopCommit: values['desktop-commit'] })
    console.log(`✓ web/cloud/${SCRIPT}: Desktop ${said.desktopCommit.slice(0, 7)}, ${said.sha256}`)
  } else if (command === 'libraries') {
    const list = await bringLibraries(librariesOfThisBuild(), { list: readList(CLOUD_DIR), locked: values.locked, get: download })
    if (!values.locked) fs.writeFileSync(listFile(CLOUD_DIR), `[\n${list.map(one => `  ${JSON.stringify(one)}`).join(',\n')}\n]\n`)
    console.log(`✓ ${list.length} files, ${(list.reduce((sum, one) => sum + one.bytes, 0) / 1024 / 1024).toFixed(1)} MB, in ${path.relative(root, LIBRARIES_DIR)}`)
  } else if (command === 'check') {
    const problems = []
    for (const look of [() => checkScript(), () => checkLibraries(librariesOfThisBuild())]) {
      try { look() } catch (error) { problems.push(error.message) }
    }
    if (problems.length) throw new Error(problems.join('\n'))
    console.log("✓ Everything the cloud's web app carries is here")
  } else {
    throw new Error('Say what to do: check, script <companion-cloud.js> or libraries')
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => { console.error(`✗ ${error.message}`); process.exit(1) })
}
