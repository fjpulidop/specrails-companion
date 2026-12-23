// The first script of the page. Signing in to the cloud comes back here with a
// code in the address: it is taken out of it, and out of the history, before
// anything else can read or keep it. The app asks for it, once.
(() => {
  const { hash, search, pathname } = location
  let answer = hash.length > 1 ? hash : search.length > 1 ? search : ''
  if (hash || search) history.replaceState(null, '', pathname)
  globalThis.specrailsAnswer = () => {
    const taken = answer
    answer = ''
    return taken
  }
})()
