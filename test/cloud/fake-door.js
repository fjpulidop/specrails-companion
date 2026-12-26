// A stand-in for the script of the cloud (`web/cloud/companion-cloud.js`): the
// door of its contract over the invented account of `fixture.json`, with no
// server and no keys. For looking at the app before the real one is here:
//
//   node test/cloud/trial-files.mjs build/cloud-trial
//   node scripts/build-web.mjs --channel cloud --trial-files build/cloud-trial
//
// It remembers in this tab how far the sign-in went, so a reload stays there.
// What is asked of a computer goes through its whole life in a few seconds; one
// that is not there keeps waiting.
(() => {
  const fixture = /* FIXTURE */ null
  const aged = value =>
    Array.isArray(value) ? value.map(aged)
    : value && typeof value === 'object' ? Object.fromEntries(Object.entries(value).map(([key, one]) => [key, aged(one)]))
    : typeof value === 'string' && value.startsWith('ago:') ? new Date(Date.now() - Number(value.slice(4)) * 60_000).toISOString()
    : value
  // `more` over `base`: lists go on, everything else is put in place.
  const mixed = (base, more) =>
    Array.isArray(base) && Array.isArray(more) ? [...base, ...more]
    : base && more && typeof base === 'object' && typeof more === 'object' ? { ...base, ...Object.fromEntries(Object.entries(more).map(([key, one]) => [key, mixed(base[key], one)])) }
    : more ?? base
  // For pictures of a cloud that carries no orders: `sessionStorage.setItem('trial-orders', 'no')`.
  const carries = sessionStorage.getItem('trial-orders') !== 'no'
  const { kinds, check, more } = fixture.orders, abouts = { ...fixture.orders.about, ...fixture.opened.about }
  const answers = mixed(carries ? mixed(fixture.answers, more) : fixture.answers, fixture.opened.answers)
  const capabilities = carries ? mixed(fixture.capabilities, { features: { orders: kinds } }) : fixture.capabilities
  const LETTERS = '7KQM-2XHD-9FTW-B4RC'
  const steps = {
    out: { session: 'out' },
    waiting: { session: 'waiting', account: { name: 'sam' }, approvers: [{ id: 'c1', name: 'Studio', letters: LETTERS, confirmed: false }, { id: 'c2', name: 'Laptop', letters: 'M3VA-0ZTE-6JCP-Y8NH', confirmed: false }] },
    accept: { session: 'waiting', account: { name: 'sam' }, approvers: [{ id: 'c1', name: 'Studio', letters: LETTERS, confirmed: true }] },
    preparing: { ...fixture.state, reading: 'preparing' },
    first: { ...fixture.state, reading: 'first' },
    in: fixture.state,
    offline: { ...fixture.state, offline: true },
    removed: { session: 'out', error: 'signed_out' },
    full: { session: 'out', error: 'no_room' },
    blocked: { session: 'out', error: 'blocked' },
  }
  // The notices of this phone: null, as in a cloud that says nothing of them, with `sessionStorage.setItem('trial-notices', 'null')`.
  let notices = JSON.parse(sessionStorage.getItem('trial-notices') ?? JSON.stringify(fixture.notices))
  for (const one of notices?.computers ?? []) if (one.stands === 'waiting') one.stands = 'ready'
  // What is new and what of it has been seen: null, as with a script that says nothing of it, with `sessionStorage.setItem('trial-news', 'null')`.
  let news = JSON.parse(sessionStorage.getItem('trial-news') ?? JSON.stringify(fixture.news))
  const NOTICES = {
    en: { plain: ['An agent is waiting for you', 'Open Companion to see what it needs.'], named: ['An agent wants to change a criterion', 'Shop · Export the orders to CSV'] },
    es: { plain: ['Un agente te espera', 'Abre Companion para ver qué necesita.'], named: ['Un agente quiere cambiar un criterio', 'Tienda · Exportar los pedidos a CSV'] },
  }
  const empty = { session: 'out', account: null, approvers: [], computers: [], reading: 'nothing', profiles: [], syncedAt: null, offline: false }

  globalThis.specrailsCloud = {
    contract: 1,
    async open({ redirectUri, language, worker, onState, onFrame }) {
      let step = sessionStorage.getItem('trial-step') ?? 'out', spoken = language
      const examples = () => Object.fromEntries(Object.entries(NOTICES[spoken] ?? NOTICES.en).map(([key, [title, body]]) => [key, { title, body }]))
      const state = () => JSON.stringify({
        ...empty, ...aged(steps[step]),
        ...(worker && notices && steps[step].session === 'in' ? { notices: { ...aged(notices), examples: examples() } } : {}),
        ...(news && steps[step].reading === 'ready' ? { news: aged(news) } : {}),
      })
      const hear = next => {
        news = next
        sessionStorage.setItem('trial-news', JSON.stringify(news))
        onState(state())
      }
      const tell = how => {
        notices = how && { ...notices, ...how }
        sessionStorage.setItem('trial-notices', JSON.stringify(notices))
        onState(state())
      }
      // Each change is taken a while later by the computers that can, and a test is sent then.
      const taken = (sent = {}) => {
        tell({ computers: notices.computers.map(({ last, ...one }) => one.stands === 'ready' ? { ...one, stands: 'waiting' } : one) })
        setTimeout(() => tell({ computers: notices.computers.map(one => ({ ...one, ...(one.stands === 'waiting' ? { stands: 'ready' } : {}), ...(one.id === sent.id ? { last: sent.last } : {}) })) }), 4000)
      }
      const go = next => {
        step = next
        sessionStorage.setItem('trial-step', next)
        onState(state())
      }
      const push = frame => onFrame(JSON.stringify(frame))
      const orders = []
      const isOpen = ({ state }) => ['sending', 'waiting', 'running'].includes(state)
      // How the ones that follow end, and how they are until then.
      let ends = { state: 'done' }, stays = null
      const move = (order, how) => push({ type: 'cloud.order', order: Object.assign(order, how) })
      const follow = async (order, isThere) => {
        const step = async (how, ms) => { await new Promise(done => setTimeout(done, ms)); if (isOpen(order)) move(order, how) }
        if (stays) return step(stays, 300)
        if (!isThere) return
        const isCheck = order.kind === 'check'
        await step({ state: 'running' }, isCheck ? 300 : 2500)
        await step(isCheck ? { state: 'done', check } : ends, isCheck ? 900 : 2500)
        if (order.state !== 'done' || isCheck) return
        setTimeout(() => push(order.item.startsWith('mission/') ? { type: 'mission.updated', projectId: order.project, conversationId: order.item.slice(8), event: 'message' } : { type: 'spec_record_updated', projectId: order.project }), 2500)
      }
      const ofOrders = (method, path, body) => {
        const [address, query] = path.split('?'), [, what, act] = address.split('/').slice(2), asked = new URLSearchParams(query)
        if (what === 'about') {
          const item = asked.get('item'), about = abouts[item], own = orders.filter(one => one.item === item && one.kind !== 'check')
          if (!about) return [404, { error: 'not_there' }]
          const isFree = ({ kind }) => kind === 'mission.send' || !own.some(one => isOpen(one) && (one.kind === kind || ['spec.stop', 'spec.discard'].includes(one.kind)))
          return [200, { ...aged(about), can: about.can.filter(isFree), orders: own }]
        }
        const order = orders.find(one => one.id === what)
        if (act === 'cancel') { if (isOpen(order) && order.state !== 'running') move(order, { state: 'cancelled' }); return [200, { order }] }
        if (method === 'GET') return [200, what ? { order } : { orders }]
        if (steps[step].offline) return [503, { error: 'offline' }]
        const about = aged(abouts[body.item]), to = [about.at, ...about.places ?? []].find(one => one?.id === body.to), at = Date.now()
        const made = { id: `o${orders.length + 1}`, to: { id: to.id, name: to.name }, kind: body.kind, project: body.project, item: body.item, title: about.title, at: new Date(at).toISOString(), expiresAt: new Date(at + 3_600_000).toISOString(), state: 'waiting' }
        orders.unshift(made)
        // The script tells it before it answers.
        move(made, {})
        follow(made, at - Date.parse(to.lastSeenAt) < 600_000)
        return [200, { order: { ...made } }]
      }
      const read = ({ method, path, body = {} }) => {
        if (path === '/v1/capabilities') return [200, aged(capabilities)]
        if (carries && path.startsWith('/v1/orders')) return ofOrders(method, path, body)
        const tool = path.split('/').pop(), name = [tool, body.action, body.options?.op].filter(Boolean).join(' ')
        const about = [String(body.ref ?? '').split(/[:/]/).pop(), body.project ?? body.filter?.project].find(Boolean) ?? ''
        // A mission read for its cards is another answer than the one its screen is drawn from.
        const cards = `${name} cards @${about}`
        const key = body.fields?.includes('cards') && cards in answers ? cards : `${name} @${about}` in answers ? `${name} @${about}` : name
        // What it has of others and not of this one is not there.
        if (!(key in answers) && ['specrails_missions get', 'specrails_specs get', 'specrails_specs record state'].includes(name)) return [404, { v: 2, ok: false, summary: '', error: { code: 'not_found', message: 'It is not there.' } }]
        if (!(key in answers)) return [409, { v: 2, ok: false, summary: '', error: { code: 'not_available', message: 'The cloud does not keep this.' } }]
        let data = aged(answers[key])
        if (body.options?.conversation) data = { records: data.records.filter(one => one.conversationId === body.options.conversation) }
        return [200, { v: 2, ok: true, summary: '', data, ...aged(fixture.extra[key] ?? {}) }]
      }
      const door = {
        state,
        beginSignIn: async () => `${redirectUri}#code=trial&state=trial`,
        async finishSignIn(answer) {
          if (!/[#?&]code=/.test(answer)) return 'none'
          go('waiting')
          return 'done'
        },
        async confirm(id, letters) {
          if (!steps.waiting.approvers.some(one => one.id === id && one.letters === letters)) return 'letters_differ'
          if (step === 'waiting') go('accept')
          setTimeout(() => { if (step === 'accept') go('preparing') }, 3000)
          setTimeout(() => { if (step === 'preparing') go('in') }, 6000)
          return 'done'
        },
        letters: async id => fixture.state.computers.some(one => one.id === id) ? LETTERS : null,
        async refresh() {
          await new Promise(done => setTimeout(done, 300))
          onState(state())
        },
        seen(keys) {
          const had = JSON.parse(keys)
          hear(news.map(one => had.includes(one.key) ? { ...one, seen: true } : one))
        },
        send(frame) {
          const asked = JSON.parse(frame)
          if (asked.type !== 'rpc') return
          const [status, json] = read(asked)
          setTimeout(() => onFrame(JSON.stringify({ type: 'rpc_result', id: asked.id, status, json })), 20)
        },
        // The cloud that could not be told: `sessionStorage.setItem('trial-told', 'no')`. Out at once, and said a while later.
        async signOut() {
          go('out')
          if (sessionStorage.getItem('trial-told') !== 'no') return 'done'
          await new Promise(done => setTimeout(done, 3000))
          return 'not_told'
        },
        // As the real one: the browser is asked inside the tap, before waiting for anything. It takes the worker, and leaves nothing anywhere.
        setNotices(change) {
          const { on, names, computers = {} } = JSON.parse(change), asked = on ? Notification.requestPermission() : null
          return (async () => {
            const said = await asked
            if (on && said !== 'granted') { if (said === 'denied') tell({ can: 'blocked' }); return said === 'denied' ? 'denied' : 'dismissed' }
            if (on) await navigator.serviceWorker.register(worker, { scope: './', updateViaCache: 'none' })
            await new Promise(done => setTimeout(done, 400))
            const rows = notices.computers.map(one => ({ ...one, wanted: computers[one.id] ?? one.wanted }))
            tell({ on: (on ?? notices.on) && rows.some(one => one.wanted), names: names ?? notices.names, until: new Date(Date.now() + 41 * 86_400_000).toISOString(), computers: rows })
            taken()
            return 'done'
          })()
        },
        // It cannot send one. With the page's worker there, the developer tools can (Application > Service workers > Push).
        async testNotices(id) {
          taken({ id, last: { day: new Date().toISOString().slice(0, 10), how: 'taken', test: true } })
          return 'asked'
        },
        speak(next) {
          spoken = next
          onState(state())
        },
        close() {},
      }
      // `specrailsTrialNotices({ can: 'blocked' })`: any part of `notices` in the fixture; null for none.
      globalThis.specrailsTrialNotices = tell
      // These kinds of the fixture's news have just come: `specrailsTrialNews('ready', 'answers')`.
      globalThis.specrailsTrialNews = (...kinds) => hear([
        ...news.filter(one => kinds.includes(one.kind)).map(one => ({ ...one, at: new Date().toISOString(), seen: false })),
        ...news.filter(one => !kinds.includes(one.kind)),
      ])
      // For pictures: `specrailsTrial('offline')` in the page's console.
      globalThis.specrailsTrial = go
      // How the next orders end (`{ state: 'refused', code: 'commands', detail: '…' }`), or where they stay.
      globalThis.specrailsTrialOrders = (end, stay = null) => { ends = end; stays = stay }
      if (!news) delete door.seen
      return door
    },
  }
})()
