#!/usr/bin/env node
// Starts a packaged web app (scripts/build-web.mjs) in headless Chrome and fails
// unless Flutter starts and no file is missing.
//
//   node scripts/smoke-web.mjs [build/companion-web]
//
// Chrome: $CHROME, or the usual install locations (GitHub's Ubuntu runners have it).
import { execFile } from 'node:child_process'
import fs from 'node:fs'
import http from 'node:http'
import os from 'node:os'
import path from 'node:path'

const dir = path.resolve(process.argv[2] ?? 'build/companion-web')
const base = /<base href="([^"]+)">/.exec(fs.readFileSync(path.join(dir, 'index.html'), 'utf8'))[1]
const chrome = [process.env.CHROME, '/usr/bin/google-chrome', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'].find(file => file && fs.existsSync(file))
if (!chrome) { console.error('✗ Chrome not found; set CHROME to its path'); process.exit(1) }

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf' }
const missing = []
const server = http.createServer((request, response) => {
  const { pathname } = new URL(request.url, 'http://localhost')
  const file = path.join(dir, pathname.startsWith(base) ? pathname.slice(base.length) || 'index.html' : '\0')
  if (!file.startsWith(dir + path.sep) || file.includes('\0') || !fs.statSync(file, { throwIfNoEntry: false })?.isFile()) {
    if (pathname !== '/favicon.ico') missing.push(pathname)
    response.writeHead(404).end()
    return
  }
  response.writeHead(200, { 'content-type': TYPES[path.extname(file)] ?? 'application/octet-stream' })
  fs.createReadStream(file).pipe(response)
})

/** The page's DOM once Chrome has let it run. */
function dump(url, profile) {
  return new Promise((resolve, reject) => {
    execFile(chrome, [
      '--headless=new', '--no-sandbox', '--no-first-run', '--disable-extensions', '--enable-unsafe-swiftshader',
      `--user-data-dir=${profile}`, '--virtual-time-budget=20000', '--dump-dom', url,
    ], { timeout: 90_000, killSignal: 'SIGKILL', maxBuffer: 32 * 1024 * 1024 }, (error, stdout) => (stdout ? resolve(stdout) : reject(error ?? new Error('Chrome printed nothing'))))
  })
}

server.listen(0, '127.0.0.1', async () => {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'companion-smoke-'))
  let failure = null
  try {
    const url = `http://127.0.0.1:${server.address().port}${base}`
    // Virtual time can run out while CanvasKit downloads on a slow runner.
    for (let attempt = 1; attempt <= 3; attempt++) {
      const dom = await dump(url, profile)
      failure = /<flt-glass-pane|<flutter-view/.test(dom) ? null : `Flutter did not start (attempt ${attempt})`
      if (!failure) break
    }
    if (missing.length) failure = `Missing files: ${[...new Set(missing)].join(', ')}`
  } catch (error) { failure = error.message }
  server.close()
  server.closeAllConnections()
  fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5 })
  if (failure) { console.error(`✗ ${failure}`); process.exit(1) }
  console.log(`✓ The app starts at ${base}`)
})
