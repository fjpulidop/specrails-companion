import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'
import { CLOUD_DIR } from './cloud-files.mjs'

const code = fs.readFileSync(path.join(CLOUD_DIR, 'address.js'), 'utf8')

/** A page opened at `address`, as far as its first script goes. `go` changes what follows `#`, as a link or a tapped notice does. */
function page(address) {
  const listeners = [], kept = []
  const window = {
    location: new URL(address, 'https://companion.specrails.dev/'),
    history: { replaceState: (state, title, to) => { window.location = new URL(to, window.location); kept.push(to) } },
    addEventListener: (type, listener) => { assert.equal(type, 'hashchange'); listeners.push(listener) },
  }
  vm.runInNewContext(code, window)
  return {
    answer: () => window.specrailsAnswer(), take: () => window.specrailsOpen.take(), listen: hear => window.specrailsOpen.listen(hear),
    address: () => window.location.href, cleaned: () => kept.length,
    go(hash) { window.location = new URL(hash, window.location); for (const listener of listeners) listener() },
  }
}

const HOME = 'https://companion.specrails.dev/'

test('the answer of a sign-in is taken once, and leaves the address and the history', () => {
  for (const answer of ['#code=c&state=s', '?code=c&state=s', '#error=access_denied&state=s']) {
    const one = page(answer)
    assert.equal(one.address(), HOME)
    assert.equal(one.take(), '')
    assert.deepEqual([one.answer(), one.answer()], [answer, ''])
  }
  const plain = page('')
  assert.deepEqual([plain.answer(), plain.take(), plain.cleaned()], ['', '', 0])
})

test('what a notice opens goes its own way, and never as the answer of a sign-in', () => {
  const one = page('#open=inbox')
  assert.equal(one.address(), HOME)
  assert.equal(one.answer(), '')
  assert.deepEqual([one.take(), one.take()], ['inbox', ''])
})

test('with both in the address, each one goes where it belongs', () => {
  const one = page('?code=c&state=s#open=notices')
  assert.equal(one.address(), HOME)
  assert.deepEqual([one.answer(), one.take()], ['?code=c&state=s', 'notices'])
})

test('after `?` it opens nothing', () => {
  const one = page('?open=inbox')
  assert.equal(one.address(), HOME)
  assert.equal(one.take(), '')
  for (const other of ['#/open=inbox', '#xopen=inbox', '#OPEN=inbox', '#code=c&open=inbox']) assert.equal(page(other).take(), '', other)
})

test('whatever it is asked to open is only handed on: the app says whether it is one', () => {
  assert.equal(page('#open=').take(), '')
  assert.equal(page('#open=javascript:alert(1)').take(), 'javascript:alert(1)')
  assert.equal(page('#open=inbox#open=notices').take(), 'inbox#open=notices')
})

test('with the page open, a notice is heard at once, twice too, and leaves the address', () => {
  const one = page(''), heard = []
  one.listen(address => heard.push(address))
  for (const address of ['inbox', 'inbox', 'notices']) {
    one.go(`#open=${address}`)
    assert.equal(one.address(), HOME)
  }
  assert.deepEqual(heard, ['inbox', 'inbox', 'notices'])
  assert.equal(one.take(), '')
})

test('one that arrives before anybody listens waits, and the last one wins', () => {
  const one = page('#open=inbox')
  one.go('#open=notices')
  assert.deepEqual([one.take(), one.take()], ['notices', ''])
})

test('another `#` on an open page is left as it is, and is nobody’s answer', () => {
  const one = page(''), heard = []
  one.listen(address => heard.push(address))
  one.go('#code=c&state=s')
  assert.equal(one.address(), `${HOME}#code=c&state=s`)
  assert.deepEqual([heard.length, one.answer(), one.take(), one.cleaned()], [0, '', '', 0])
})
