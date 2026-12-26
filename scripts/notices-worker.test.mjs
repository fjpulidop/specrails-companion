import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'
import { fileURLToPath } from 'node:url'
import { CLOUD_DIR } from './cloud-files.mjs'

const code = fs.readFileSync(path.join(CLOUD_DIR, 'notices-worker.js'), 'utf8')
const addresses = JSON.parse(fs.readFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), '../test/cloud/notice-addresses.json'), 'utf8'))
const ICON = `data:image/png;base64,${fs.readFileSync(path.join(CLOUD_DIR, '../icons/Icon-192.png')).toString('base64')}`
const SCOPE = 'https://companion.specrails.dev/'
const LANGUAGES = ['en', 'es', 'fr', 'de', 'pt', 'it', 'zh', 'ja']

/** The worker, in a browser that keeps what it is asked for. `pages`: what is open; `language`: the phone's. */
function worker({ pages = [], language = 'en-GB' } = {}) {
  const heard = {}, shown = [], did = []
  const self = {
    addEventListener: (type, listener) => { assert.ok(!heard[type], `${type} twice`); heard[type] = listener },
    skipWaiting: () => did.push('skipWaiting'),
    registration: { scope: SCOPE, showNotification: async (title, how) => { shown.push({ title, ...how }) } },
    clients: { claim: async () => did.push('claim'), matchAll: async asked => { did.push(['matchAll', asked]); return pages }, openWindow: async address => { did.push(['open', address]) } },
  }
  vm.runInNewContext(code, { self, navigator: { language } })
  const fire = async (type, event = {}) => {
    const waits = []
    heard[type]({ ...event, waitUntil: promise => waits.push(promise) })
    await Promise.all(waits)
    return waits.length
  }
  return {
    heard: Object.keys(heard), shown, did, fire,
    push: text => fire('push', { data: text === null ? null : { json: () => JSON.parse(text) } }),
    async tap(data) { let closed = 0; await fire('notificationclick', { notification: { data, close: () => { closed++ } } }); return closed },
  }
}
const page = (url = SCOPE, how = {}) => {
  const did = [], one = { url, did, navigate: async address => { did.push(['navigate', address]); return one }, focus: async () => { did.push('focus'); return one }, ...how }
  return one
}
const message = (notification = {}, web_push = 8030) => JSON.stringify({ web_push, notification: { title: 'An agent is waiting for you', body: 'Open Companion to see what it needs.', lang: 'en', tag: 'abc', navigate: `${SCOPE}#open=inbox`, ...notification } })

test('it listens to nothing but its own start, what arrives and a tap', async () => {
  const one = worker()
  assert.deepEqual(one.heard, ['install', 'activate', 'push', 'notificationclick'])
  await one.fire('install')
  assert.equal(await one.fire('activate'), 1)
  assert.deepEqual(one.did, ['skipWaiting', 'claim'])
})

test('it asks the network for nothing, keeps nothing and says nothing to the page', async () => {
  assert.doesNotMatch(code, /\b(fetch|XMLHttpRequest|WebSocket|importScripts|import|caches|indexedDB|postMessage|console)\b/)
  // Nor does the browser, to show what it says: the icon of the app comes with it.
  const one = worker()
  await one.push(message())
  assert.ok(one.shown[0].icon === ICON, 'the icon is not that of the app')
  assert.deepEqual(Object.entries(one.shown[0]).filter(([key]) => ['badge', 'image', 'actions'].includes(key)), [])
})

test('a notice is shown as it came, once, in the place of the one before of the same thing', async () => {
  const one = worker()
  await one.push(message())
  assert.deepEqual(one.shown.map(({ data, ...rest }) => [rest, { ...data }]), [[{ title: 'An agent is waiting for you', body: 'Open Companion to see what it needs.', lang: 'en', tag: 'abc', renotify: true, icon: ICON }, { open: 'inbox' }]])
})

test('it opens only the addresses that the app knows; any other one opens Needs you', async () => {
  for (const [list, expected] of [[addresses.good, address => address], [addresses.bad, () => 'inbox']]) {
    for (const address of list) {
      const one = worker()
      await one.push(message({ navigate: `${SCOPE}#open=${address}` }))
      assert.equal(one.shown[0].data.open, expected(address), JSON.stringify(address))
    }
  }
  // Only what follows `#open=` counts, wherever the rest leads.
  for (const [navigate, open] of [['https://evil.test/#open=notices', 'notices'], ['https://evil.test/', 'inbox'], [`${SCOPE}?open=notices`, 'inbox'], [7, 'inbox'], [undefined, 'inbox']]) {
    const one = worker()
    await one.push(message({ navigate }))
    assert.equal(one.shown[0].data.open, open, String(navigate))
  }
})

test('whatever arrives, exactly one is shown, and always with a tag', async () => {
  for (const text of [null, '', 'nonsense', '{}', '[]', 'null', '8030', '{"web_push":8030}', '{"web_push":8030,"notification":null}', message({}, 8031), message({}, '8030'), message({ title: '' }), message({ title: '  ' }), message({ body: 5 }), message({ tag: '' }), message({ tag: undefined }), message({ tag: 'a\ud83d' }), message({ title: '\udc00' })]) {
    const one = worker({ language: 'es-ES' })
    await one.push(text)
    assert.equal(one.shown.length, 1, text)
    const [{ title, body, tag, renotify, lang, data }] = one.shown
    assert.deepEqual([title, body, tag, renotify, lang, data.open], ['Hay algo nuevo en Specrails', 'Abre Companion para verlo.', 'unknown', true, 'es', 'inbox'], text)
  }
})

test('what cannot be read is told in the language of the phone', async () => {
  const texts = new Set()
  for (const language of LANGUAGES) {
    const one = worker({ language: `${language}-XX` })
    await one.push(null)
    const [{ title, body, lang }] = one.shown
    assert.equal(lang, language)
    assert.ok(title && [...title].length <= 80 && body && [...body].length <= 160, language)
    texts.add(title)
  }
  assert.equal(texts.size, LANGUAGES.length)
  for (const language of ['ar', 'constructor', '', undefined]) {
    const one = worker({ language })
    await one.push(null)
    assert.equal(one.shown[0].lang, 'en', String(language))
  }
})

test('a tap takes the open page there and brings it to the front', async () => {
  const open = page(), one = worker({ pages: [page('https://elsewhere.test/'), open, page()] })
  assert.equal(await one.tap({ open: 'notices' }), 1)
  assert.deepEqual(open.did, [['navigate', `${SCOPE}#open=notices`], 'focus'])
  // Also one that this worker does not serve yet, and only pages.
  assert.deepEqual(one.did.map(([what, asked]) => [what, { ...asked }]), [['matchAll', { type: 'window', includeUncontrolled: true }]])
})

test('another page of the same address, as the licences, is left as it is', async () => {
  const licences = page(`${SCOPE}LICENSE.txt`), below = page(`${SCOPE}elsewhere/`), app = page(`${SCOPE}?code=c#open=inbox`)
  const one = worker({ pages: [licences, below, app] })
  await one.tap({ open: 'notices' })
  assert.deepEqual([licences.did, below.did, app.did], [[], [], [['navigate', `${SCOPE}#open=notices`], 'focus']])
  const alone = worker({ pages: [licences, below] })
  await alone.tap({ open: 'notices' })
  assert.deepEqual([licences.did, below.did, alone.did.at(-1)], [[], [], ['open', `${SCOPE}#open=notices`]])
})

test('with no page, or one that cannot be taken there, it opens another', async () => {
  const address = `${SCOPE}#open=inbox`
  for (const pages of [[], [page('https://elsewhere.test/')], [page(SCOPE, { navigate: async () => { throw new TypeError('not mine') } })], [page(SCOPE, { focus: async () => { throw new Error('no') } })]]) {
    const one = worker({ pages })
    await one.tap({ open: 'inbox' })
    assert.deepEqual(one.did.at(-1), ['open', address])
  }
  // Some browsers do not say which page it was.
  const silent = page(SCOPE), one = worker({ pages: [silent] })
  silent.navigate = async address => { silent.did.push(['navigate', address]); return null }
  await one.tap({ open: 'inbox' })
  assert.deepEqual(silent.did, [['navigate', address], 'focus'])
})

test('a tap on a notice that is not one of its own opens Needs you', async () => {
  for (const data of [undefined, null, {}, { open: 'https://evil.test/' }, { open: 'inbox\n' }]) {
    const one = worker()
    await one.tap(data)
    assert.deepEqual(one.did.at(-1), ['open', `${SCOPE}#open=inbox`])
  }
})
