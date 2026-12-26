#!/usr/bin/env node
// Starts a packaged web app (scripts/build-web.mjs) in headless Chrome and fails
// unless Flutter starts and no file is missing.
//
//   node scripts/smoke-web.mjs [build/companion-web]
//
// The app of the cloud is opened at its real address (which here leads to this
// computer, and nothing else leads anywhere), with the headers its .htaccess
// sends: in English, again with the worker of the notices installed, and in
// Chinese, whose letters are not in the app. It fails on anything those headers
// stop, and unless the script that opens the cloud ran to its end and speaks as
// this app does.
//
// Chrome: $CHROME, or the usual install locations (GitHub's Ubuntu runners have it).
import { execFile, execFileSync } from 'node:child_process'
import fs from 'node:fs'
import http from 'node:http'
import https from 'node:https'
import os from 'node:os'
import path from 'node:path'
import { headersOf } from './check-cloud.mjs'
import { CONTRACT } from './cloud-files.mjs'

const CLOUD_HOST = 'companion.specrails.dev'
const WAIT = '/smoke-wait'
/** What the page says of the worker of the notices: whether it started with it, and how installing it went. */
const INSTALL = `{
  const say = (what, how) => document.documentElement.setAttribute(what, how), here = navigator.serviceWorker
  say('data-worker-before', Boolean(here.controller))
  here.register('notices-worker.js', { scope: './', updateViaCache: 'none' }).then(() => here.ready).then(() => say('data-worker', 'ready'), error => say('data-worker', error.message))
}`

const dir = path.resolve(process.argv[2] ?? 'build/companion-web')
const base = /<base href="([^"]+)">/.exec(fs.readFileSync(path.join(dir, 'index.html'), 'utf8'))[1]
const chrome = [process.env.CHROME, '/usr/bin/google-chrome', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'].find(file => file && fs.existsSync(file))
if (!chrome) { console.error('✗ Chrome not found; set CHROME to its path'); process.exit(1) }

const optional = file => (fs.existsSync(path.join(dir, file)) ? fs.readFileSync(path.join(dir, file), 'utf8') : '')
const cloud = JSON.parse(optional('build-info.json') || '{}').channel === 'cloud'
/** What the host adds to every answer, as its own file says. */
const headers = cloud ? headersOf(dir) : {}
if (cloud && !headers['Content-Security-Policy']) { console.error('✗ .htaccess has no Content-Security-Policy'); process.exit(1) }
// The browser itself says what it stopped. This only adds where to say it.
if (headers['Content-Security-Policy']) headers['Content-Security-Policy'] += '; report-uri /csp-report'

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf', '.woff2': 'font/woff2' }
// This host does not know the engine's type by itself: it has to be in the folder's own file.
if (cloud) TYPES['.wasm'] = /^AddType (\S+) \.wasm$/m.exec(optional('.htaccess'))?.[1] ?? 'text/plain'
const missing = [], served = [], stopped = new Set(), thrown = new Set()
let lastAsked = Date.now(), quiet = 0
const answer = (request, response) => {
  const { pathname } = new URL(request.url, 'http://localhost')
  if (pathname === WAIT) {
    // The page has not finished loading until this is answered, and Chrome waits for it.
    const timer = setInterval(() => {
      if (Date.now() - lastAsked < quiet) return
      clearInterval(timer)
      response.writeHead(204).end()
    }, 100)
    return
  }
  lastAsked = Date.now()
  if (pathname === '/csp-report') {
    let body = ''
    request.on('data', part => { body += part }).on('end', () => {
      const report = JSON.parse(body)['csp-report'] ?? {}
      stopped.add(`${report['effective-directive']}: ${report['blocked-uri']} (${report['source-file'] || report['document-uri']}:${report['line-number'] ?? 0})`)
      response.writeHead(204).end()
    })
    return
  }
  const file = path.join(dir, pathname.startsWith(base) ? pathname.slice(base.length) || 'index.html' : '\0')
  if (!file.startsWith(dir + path.sep) || file.includes('\0') || !fs.statSync(file, { throwIfNoEntry: false })?.isFile()) {
    if (pathname !== '/favicon.ico') missing.push(pathname)
    response.writeHead(404, headers).end()
    return
  }
  served.push(pathname)
  response.writeHead(200, { ...headers, 'content-type': TYPES[path.extname(file)] ?? 'application/octet-stream' })
  // Its last line, here only: says what the page has once the script has run, and keeps it open until it asks for nothing more.
  if (cloud && pathname === '/cloud/companion-cloud.js') response.end(`${fs.readFileSync(file, 'utf8')}\n;document.documentElement.setAttribute('data-cloud', globalThis.specrailsCloud?.contract); new Image().src = '${WAIT}'\n${INSTALL}`)
  else fs.createReadStream(file).pipe(response)
}

const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'companion-smoke-'))
/** A certificate for this run alone. */
function certificate() {
  const [key, cert] = ['key.pem', 'cert.pem'].map(name => path.join(temporary, name))
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1', '-subj', `/CN=${CLOUD_HOST}`, '-keyout', key, '-out', cert], { stdio: 'ignore' })
  return { key: fs.readFileSync(key), cert: fs.readFileSync(cert) }
}
const server = cloud ? https.createServer(certificate(), answer) : http.createServer(answer)

/** The page's DOM once Chrome has let it run. */
function dump(url, language) {
  return new Promise((resolve, reject) => {
    execFile(chrome, [
      '--headless=new', '--no-sandbox', '--no-first-run', '--disable-extensions', '--enable-unsafe-swiftshader',
      // Without these it asks whoever is at this computer for the password of their keychain.
      '--use-mock-keychain', '--password-store=basic',
      `--user-data-dir=${path.join(temporary, `profile-${language}`)}`, `--lang=${language}`, `--accept-lang=${language}`,
      ...(cloud ? ['--ignore-certificate-errors', `--host-resolver-rules=MAP ${CLOUD_HOST} 127.0.0.1:${server.address().port}, MAP * ~NOTFOUND`] : []),
      ...(cloud ? [] : ['--virtual-time-budget=20000']), '--enable-logging=stderr', '--dump-dom', url,
    ], { timeout: 90_000, killSignal: 'SIGKILL', maxBuffer: 32 * 1024 * 1024 }, (error, stdout, stderr) => {
      for (const [, what] of stderr.matchAll(/CONSOLE[:(][^"]*"(Uncaught .*?)", source:/g)) thrown.add(what)
      if (stdout) resolve(stdout)
      else reject(error ?? new Error('Chrome printed nothing'))
    })
  })
}

const otherAlphabet = () => served.some(file => file.includes('/cloud/libraries/fonts/notosans'))

server.listen(0, '127.0.0.1', async () => {
  let failure = null
  try {
    const url = cloud ? `https://${CLOUD_HOST}${base}` : `http://127.0.0.1:${server.address().port}${base}`
    // The second visit starts with what the first one installed.
    for (const [visit, language] of (cloud ? ['en-US', 'en-US', 'zh-CN'] : ['en-US']).entries()) {
      // The time it is given can run out while CanvasKit downloads on a slow runner.
      for (let attempt = 1; attempt <= 3; attempt++) {
        quiet = 2_000 * attempt
        const dom = await dump(url, language)
        failure = !/<flt-glass-pane|<flutter-view/.test(dom) ? `Flutter did not start (attempt ${attempt})`
          : cloud && !dom.includes(`data-cloud="${CONTRACT}"`) ? 'The script that opens the cloud did not load, or speaks another contract'
          : cloud && !dom.includes('data-worker="ready"') ? `The worker of the notices was not installed: ${/data-worker="([^"]*)"/.exec(dom)?.[1] ?? 'it said nothing'}`
          : visit === 1 && !dom.includes('data-worker-before="true"') ? 'The worker of the notices does not serve the page'
          : language === 'zh-CN' && !otherAlphabet() ? 'It asked for no Chinese font, so it shows none or gets it from somewhere else' : null
        if (!failure) break
      }
      if (failure) break
    }
    if (cloud && thrown.size) failure = `The page failed:\n- ${[...thrown].join('\n- ')}`
    else if (stopped.size) failure = `The page's own headers stopped:\n- ${[...stopped].join('\n- ')}`
    else if (missing.length) failure = `Missing files: ${[...new Set(missing)].join(', ')}`
  } catch (error) { failure = error.message }
  server.close()
  server.closeAllConnections()
  fs.rmSync(temporary, { recursive: true, force: true, maxRetries: 5 })
  if (failure) { console.error(`✗ ${failure}`); process.exit(1) }
  console.log(`✓ The app starts at ${cloud ? `https://${CLOUD_HOST}` : ''}${base}`)
})
