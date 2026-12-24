#!/usr/bin/env node
// Makes the folder `scripts/build-web.mjs --channel cloud --trial-files` takes,
// with stand-ins for what the repository does not have yet:
//
//   node test/cloud/trial-files.mjs <folder> [--font <file with the letters of other alphabets>]
//
// The font (one of the system's, for instance) stands in for every font the app
// asks for beyond its own; without it, those letters show as boxes, and the
// smoke test needs them.
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { parseArgs } from 'node:util'
import { librariesOfThisBuild } from '../../scripts/cloud-files.mjs'

const here = path.dirname(fileURLToPath(import.meta.url))
const { values, positionals: [folder] } = parseArgs({ allowPositionals: true, options: { font: { type: 'string' } } })
if (!folder) { console.error('Say which folder to make'); process.exit(1) }
const libraries = path.resolve(folder, 'libraries')
fs.mkdirSync(libraries, { recursive: true })
const fixture = fs.readFileSync(path.join(here, 'fixture.json'), 'utf8').replaceAll('</', '<\\/')
fs.writeFileSync(path.join(folder, 'companion-cloud.js'), fs.readFileSync(path.join(here, 'fake-door.js'), 'utf8').replace('/* FIXTURE */ null', () => fixture))
fs.writeFileSync(path.join(libraries, 'zxing.js'), '// A stand-in for the QR reader: it finds nothing.\n')
if (values.font) {
  const one = path.join(libraries, 'fonts', 'one-font')
  fs.mkdirSync(path.dirname(one), { recursive: true })
  fs.copyFileSync(values.font, one)
  // One file under every name: hundreds of copies would fill the disk.
  for (const { path: name } of librariesOfThisBuild()) {
    if (!name.startsWith('fonts/')) continue
    const file = path.join(libraries, name)
    fs.mkdirSync(path.dirname(file), { recursive: true })
    fs.rmSync(file, { force: true })
    fs.linkSync(one, file)
  }
}
console.log(`✓ ${folder}`)
