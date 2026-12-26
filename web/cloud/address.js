// The first script of the page. What the address brings is taken out of it, and
// out of the history, before anything else can read or keep it: the answer of a
// sign-in, and what a notice opens. The app asks for each one, once.
(() => {
  const OPEN = '#open='
  const { hash, search } = location, opens = hash.startsWith(OPEN)
  const clean = () => history.replaceState(null, '', location.pathname)
  let answer = hash.length > 1 && !opens ? hash : search.length > 1 ? search : ''
  let address = opens ? hash.slice(OPEN.length) : '', listener = null
  if (hash || search) clean()
  globalThis.specrailsAnswer = () => {
    const taken = answer
    answer = ''
    return taken
  }
  globalThis.specrailsOpen = {
    take() {
      const taken = address
      address = ''
      return taken
    },
    listen(hear) { listener = hear },
  }
  // A notice tapped with the page open. Any other `#` is left as it is.
  addEventListener('hashchange', () => {
    if (!location.hash.startsWith(OPEN)) return
    const brought = location.hash.slice(OPEN.length)
    clean()
    if (listener) listener(brought)
    else address = brought
  })
})()
