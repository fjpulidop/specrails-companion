import assert from 'node:assert/strict'
import fs from 'node:fs'
import test from 'node:test'
import vm from 'node:vm'

const page = fs.readFileSync(new URL('../web/index.html', import.meta.url), 'utf8')
const script = /<script>([\s\S]*?)<\/script>/.exec(page)[1]

/** The page's script on a phone whose text measures `width`, and the size it gives the app. */
function open({ apple = false, width }) {
  const root = { style: { setProperty() {} }, append() {} }, changed = []
  const phone = { width }
  vm.runInNewContext(script, {
    document: { documentElement: root, querySelector: () => ({}), createElement: () => ({ style: {} }) },
    window: { addEventListener() {} },
    localStorage: { getItem: () => null },
    matchMedia: () => ({ matches: false, addEventListener() {} }),
    CSS: { supports: what => apple && what === '-webkit-touch-callout' },
    getComputedStyle: () => ({ width: `${phone.width}px` }),
    ResizeObserver: class { constructor(tell) { changed.push(tell) } observe() {} },
  })
  return { size: () => parseFloat(root.style.fontSize), change: width => { phone.width = width; changed.forEach(tell => tell()) } }
}

test('as it comes, the text of the app has its own size', () => {
  assert.equal(open({ apple: true, width: 17 }).size(), 16)
  assert.equal(open({ width: 16 }).size(), 16)
})

test('it is as large as the phone says, also when that changes with the app open', () => {
  const iphone = open({ apple: true, width: 17 })
  iphone.change(23)
  assert.ok(Math.abs(iphone.size() / 16 - 23 / 17) < 1e-9)
  assert.equal(open({ width: 20 }).size(), 20)
})

test('from 0.85 to 1.6 times: beyond, the screens stop being usable', () => {
  assert.equal(open({ apple: true, width: 53 }).size(), 16 * 1.6)
  assert.equal(open({ width: 9 }).size(), 16 * .85)
  assert.equal(open({ width: NaN }).size(), 16)
})
