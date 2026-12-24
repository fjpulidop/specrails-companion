// Shows the notices that the person's computers send, and opens the page where a
// tapped one says. It holds no key, asks the network for nothing and never
// serves the page: the browser has already opened what arrives. It is written by
// hand, and lives at the root of the address because a worker only answers for
// its own folder.

/** What a notice may open, whole. Anything else opens Needs you. */
const ADDRESS = /^(?:mission\/[0-9a-f-]{36}\/[0-9a-f-]{36}|spec\/[0-9a-f-]{36}\/[1-9]\d{0,8}|chain\/[0-9a-f-]{36}\/K[1-9]\d{0,5}|inbox|notices)$/
const OPEN = '#open='

/** For what arrives and cannot be read: a browser wants something shown for each one. */
const UNKNOWN = {
  en: ['There is something new in Specrails', 'Open Companion to see it.'],
  es: ['Hay algo nuevo en Specrails', 'Abre Companion para verlo.'],
  fr: ['Il y a du nouveau dans Specrails', 'Ouvrez Companion pour le voir.'],
  de: ['Es gibt etwas Neues in Specrails', 'Öffne Companion, um es anzusehen.'],
  pt: ['Há algo novo no Specrails', 'Abra o Companion para ver.'],
  it: ['C’è qualcosa di nuovo in Specrails', 'Apri Companion per vederlo.'],
  zh: ['Specrails 有新动态', '打开 Companion 查看。'],
  ja: ['Specrails に新しいお知らせがあります', 'Companion を開いて確認してください。'],
}

/** Half a character is not text: Chrome ends the worker that gives it one as a tag, and nothing is shown. */
const isText = value => typeof value === 'string' && value.trim() !== '' && !/\p{Surrogate}/u.test(value)

/** What follows `#open=`; the rest of the address is not looked at. */
function openOf(navigate) {
  const at = typeof navigate === 'string' ? navigate.indexOf(OPEN) : -1
  const open = at < 0 ? '' : navigate.slice(at + OPEN.length)
  return ADDRESS.test(open) ? open : 'inbox'
}

function noticeOf(data) {
  try {
    const { web_push, notification: { title, body, tag, lang, navigate } } = data.json()
    if (web_push === 8030 && [title, body, tag].every(isText)) return { title, body, tag, lang: isText(lang) ? lang : '', open: openOf(navigate) }
  } catch { /* empty, or not one of ours */ }
  const asked = String(navigator.language).slice(0, 2).toLowerCase(), lang = Object.hasOwn(UNKNOWN, asked) ? asked : 'en', [title, body] = UNKNOWN[lang]
  return { title, body, tag: 'unknown', lang, open: 'inbox' }
}

async function openPage(open) {
  const { scope } = self.registration, address = `${scope}${OPEN}${open}`
  try {
    // The app, and not another page of this address, as its licences.
    const [page] = (await self.clients.matchAll({ type: 'window', includeUncontrolled: true })).filter(({ url }) => url.split(/[?#]/, 1)[0] === scope)
    if (page) return await ((await page.navigate(address)) ?? page).focus()
  } catch { /* a page that cannot be taken there: another one is opened */ }
  return self.clients.openWindow(address)
}

self.addEventListener('install', () => self.skipWaiting())
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()))
self.addEventListener('push', event => {
  const { title, body, lang, tag, open } = noticeOf(event.data)
  event.waitUntil(self.registration.showNotification(title, { body, lang, tag, renotify: true, icon: 'icons/Icon-192.png', data: { open } }))
})
self.addEventListener('notificationclick', event => {
  event.notification.close()
  const { open } = event.notification.data ?? {}
  event.waitUntil(openPage(ADDRESS.test(open) ? open : 'inbox'))
})
