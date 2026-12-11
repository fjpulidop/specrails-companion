import { test } from 'node:test'
import assert from 'node:assert/strict'
import { lineCoverage } from './coverage-floor.mjs'

test('adds up every file of the report', () => {
  const report = 'SF:a.dart\nLF:10\nLH:7\nend_of_record\nSF:b.dart\nLF:30\nLH:23\nend_of_record\n'
  assert.deepEqual(lineCoverage(report), { found: 40, hit: 30, percent: 75 })
})

test('an empty report is an error, not 100%', () => {
  assert.throws(() => lineCoverage(''), /empty/)
})
