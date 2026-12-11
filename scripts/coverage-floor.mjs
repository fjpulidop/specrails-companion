#!/usr/bin/env node
// Fails when line coverage in an lcov report is under a floor:
//   node scripts/coverage-floor.mjs coverage/lcov.info 70
import fs from 'node:fs'
import { pathToFileURL } from 'node:url'

/** Lines found and hit in an lcov report. */
export function lineCoverage(lcov) {
  const sum = key => [...lcov.matchAll(new RegExp(`^${key}:(\\d+)$`, 'gm'))].reduce((total, match) => total + Number(match[1]), 0)
  const found = sum('LF')
  if (!found) throw new Error('The coverage report is empty.')
  return { found, hit: sum('LH'), percent: (100 * sum('LH')) / found }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [file, floor] = process.argv.slice(2)
  const { found, hit, percent } = lineCoverage(fs.readFileSync(file, 'utf8'))
  console.log(`Line coverage: ${percent.toFixed(1)}% (${hit}/${found}), floor ${floor}%`)
  if (percent < Number(floor)) process.exit(1)
}
