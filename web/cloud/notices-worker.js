// Shows the notices that the person's computers send, and opens the page where a
// tapped one says. It holds no key, asks the network for nothing and never
// serves the page: the browser has already opened what arrives. It is written by
// hand, and lives at the root of the address because a worker only answers for
// its own folder.

/** What a notice may open, whole. Anything else opens Needs you. */
const ADDRESS = /^(?:mission\/[0-9a-f-]{36}\/[0-9a-f-]{36}|spec\/[0-9a-f-]{36}\/[1-9]\d{0,8}|chain\/[0-9a-f-]{36}\/K[1-9]\d{0,5}|inbox|notices)$/
const OPEN = '#open='

/** `icons/Icon-192.png`, in here: a browser shows nothing until it has the icon, and the page's server may be slow or not there. */
const ICON = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAMAAAADACAIAAADdvvtQAAAGfElEQVR4nO3cv2tTaxzH8RNbWgUNJYNDU6mgW7tFiEO1Q3BQ0jWFROngpkQUfwyNKArGRUErAf+A1ErrpDYdunax9IfGQEdFJN0qxhRpa3suGJDLvVwb7+d5knPC+zWH73Mgb843SZO2h0IhB/i/2pt9AfA3AoKEgCAhIEgICBICgoSAICEgSAgIEgKChIAgISBICAgSAoKEgCAhIEgICBICgoSAICEgSAgIEgKChIAgISBICAgSAoKEgCAhIEgICBICgoSAICEgSAgIEgKChIAgISBICAgSAoKEgCAhIEgICBICgoSAICEgSAgIEgKChIAgISBICAgSAoKEgCAhIEgICBICgoSAICEgSAgIEgKChIAgISBICAgSAoKEgCAhIEgICBICgoSAICEgSAgIEgKChIAgISBICAgSAoKEgCAhIEgICBICgoSAIGl0QF1dXdFotK+vr7u7OxgMtrd7q+CdnZ2xsbFisVjPgzs7OzOZTE9Pj/3r+p3t7e1qtVoul1dWVhYXF1dXVxt5euOev8HBwXQ6feLECa9F8w+nTp0aGhqqp6GNjY2nT5/OzMw0vaFfXNedn5/P5XKFQsF13Qac2Ijn8siRI9lsNhaLBQKBBhwn2r9/fz6fP3PmzOfPn3d9cLlcTqVSr1+/PnDgQEOubheBQCD6U6lUunLlytLSku0TrQd04cKFmzdvdnZ22j7IoHA4XCgUzp49W899qFQqxePx8fFx79yHHMfp7++fnp5+8uTJgwcPNjc37R1kMaA9e/Y8fvw4mUzaO8KecDj86tWrOndZqVQ6ffq0p3aZ4zgdHR1Xr14dGBhIJBLVatXSKRYDevTokU/rqfH1LvslGo3mcrmRkRFL820FdPHixVQqZWl4w7TALnMcJx6P3759+86dOzaGWwno6NGjmUzGxuTGa4Fd5jhOOp1eWFiYnp42PtlKQPfu3fPXq+bfa4FdFggEstns7Oys8RfU5gMaHByMxWLGxzZXC+yynp6eRCKRz+fNjjUfUDqd9sXnPX+qBXZZKpXyekBdXV0nT540O9M7/L7LIpFIKBRaW1szONNwQNFotK2tzexMT/nTXTY0NJTP5z1yH2pra4vFYlNTUwZnGg6or6/P7EAP+qNd9v79e0/tskgk4umAuru7zQ70Jv/ust7eXrMDDQcUDAbNDvQsn74vC4VCZgcaDqgl33/9l2AwuHfv3jof/OXLlx8/fli+ot0Zf4IMB2Tvj3Zes76+nkgk5ufn63nwwYMHX758efjwYfvXtYtKpWJ2oOGAyuWy2YHetL6+fu7cufrrefHihRfqcRznw4cPZgcaDmhlZcXsQA/69u1b/feecDjskXtPzfLystmBhgNaXFx0XbeFXwn5dHPVuK47NzdndqbhgFZXV9+8eXP8+HGzYz3Cv5ur5t27d58+fTI70/zfwnK5XEsG5OvNVfP8+XPjM80HNDMzUyqV+vv7jU9uIl9vrppKpTI5OWl8rPmAXNe9fPlyoVDo6OgwPrwp/L65ak/K6Ojo169fjU+28oWy5eXlsbGxa9eu2RjeYC2wuRzHGR8fn5iYsDHZ1neiHz58ODAw4PcXQy2wuRzHKRaLN27csDTcVkCbm5vDw8O5XC4ej1s6wrYW2Fy1epLJ5MbGhqX5Fn/WU61WR0ZGbt26denSJd99MtQCm8t13WfPnl2/ft1ePY34Zerdu3cXFhay2eyhQ4dsn2VKC2yuSqUyOjpq6XXP3zXit/GFQmF2dnZ4eDiZTB47dszjX1n09eZyXbdYLE5MTExOTtp4z/VvDfpHGVtbW/mfQqFQLBaLRCK9vb2hUMhr/6ljZ2cnk8nUWc++ffvu37+/tbX19u1b+5f2n7a3tyuVysePH5eWlubm5ox/1vx7jX7+1tbWpn5q8Lk2fP/+/fz5882+iibz1g0AvkNAkBAQJAQECQFBQkCQEBAkBAQJAUFCQJAQECQEBAkBQUJAkBAQJAQECQFBQkCQEBAkBAQJAUFCQJAQECQEBAkBQUJAkBAQJAQECQFBQkCQEBAkBAQJAUFCQJAQECQEBAkBQUJAkBAQJAQECQFBQkCQEBAkBAQJAUFCQJAQECQEBAkBQUJAkBAQJAQECQFBQkCQEBAkBAQJAUFCQJAQECQEBAkBQUJAkBAQJAQECQFBQkCQEBAkBAQJAUFCQJAQECQEBAkBQUJAkBAQJAQECQFBQkCQEBAkfwEMNW8LKJUIvwAAAABJRU5ErkJggg=='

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
  event.waitUntil(self.registration.showNotification(title, { body, lang, tag, renotify: true, icon: ICON, data: { open } }))
})
self.addEventListener('notificationclick', event => {
  event.notification.close()
  const { open } = event.notification.data ?? {}
  event.waitUntil(openPage(ADDRESS.test(open) ? open : 'inbox'))
})
