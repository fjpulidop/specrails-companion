// A stand-in for the script of the cloud (`web/cloud/companion-cloud.js`): the
// door of its contract over the invented account of `fixture.json`, with no
// server and no keys. For looking at the app before the real one is here:
//
//   node test/cloud/trial-files.mjs build/cloud-trial
//   node scripts/build-web.mjs --channel cloud --trial-files build/cloud-trial
//
// It remembers in this tab how far the sign-in went, so a reload stays there.
(() => {
  const fixture = /* FIXTURE */ null
  const aged = value =>
    Array.isArray(value) ? value.map(aged)
    : value && typeof value === 'object' ? Object.fromEntries(Object.entries(value).map(([key, one]) => [key, aged(one)]))
    : typeof value === 'string' && value.startsWith('ago:') ? new Date(Date.now() - Number(value.slice(4)) * 60_000).toISOString()
    : value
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
  }
  const empty = { session: 'out', account: null, approvers: [], computers: [], reading: 'nothing', syncedAt: null, offline: false }

  globalThis.specrailsCloud = {
    contract: 1,
    async open({ redirectUri, onState, onFrame }) {
      let step = sessionStorage.getItem('trial-step') ?? 'out'
      const state = () => JSON.stringify({ ...empty, ...aged(steps[step]) })
      const go = next => {
        step = next
        sessionStorage.setItem('trial-step', next)
        onState(state())
      }
      const read = ({ path, body = {} }) => {
        if (path === '/v1/capabilities') return [200, aged(fixture.capabilities)]
        const tool = path.split('/').pop(), name = [tool, body.action, body.options?.op].filter(Boolean).join(' ')
        const about = [String(body.ref ?? '').split(/[:/]/).pop(), body.project ?? body.filter?.project].find(Boolean) ?? ''
        const key = `${name} @${about}` in fixture.answers ? `${name} @${about}` : name
        if (!(key in fixture.answers)) return [409, { v: 2, ok: false, summary: '', error: { code: 'not_available', message: 'The cloud does not keep this.' } }]
        let data = aged(fixture.answers[key])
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
        async refresh() {},
        send(frame) {
          const asked = JSON.parse(frame)
          if (asked.type !== 'rpc') return
          const [status, json] = read(asked)
          setTimeout(() => onFrame(JSON.stringify({ type: 'rpc_result', id: asked.id, status, json })), 20)
        },
        async signOut() { go('out') },
        close() {},
      }
      // For pictures: `specrailsTrial('offline')` in the page's console.
      globalThis.specrailsTrial = go
      return door
    },
  }
})()
