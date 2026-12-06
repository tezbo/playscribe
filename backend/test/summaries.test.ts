import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { BRAND_LABELS, allSummaries, hostLabel, lintSummary, summaryFor } from '../src/summaries.ts'

const good = { text: 'Adds a photo mode and a new difficulty option. Fixes a crash when loading a save from the cloud.', writtenAt: '2026-12-02T04:00:00Z', basis: ['dawnwalker-steam'], fullNotesUrl: 'https://www.playstation.com/en-us/games/god-of-war/' }

test('summaries.json: every entry on file passes the lint (empty is fine)', () => {
  const problems = [...allSummaries()].flatMap(([id, e]) => lintSummary(id, e))
  assert.deepEqual(problems, [])
})

test('summary lint: a good entry passes; each rule fails on its own', () => {
  const ids = new Set(['dawnwalker-steam'])
  assert.deepEqual(lintSummary('r', good, ids), [])
  const bad = (patch: object) => lintSummary('r', { ...good, ...patch }, ids)
  assert.match(bad({ text: 'x'.repeat(281) + '. Two.' })[0]!, /280 at most/)
  assert.match(bad({ text: 'One sentence only.' })[0]!, /sentence/)
  assert.match(bad({ text: 'Patch notes for the new season. Adds a mode.' }).join(), /opens with "Notes"/)
  assert.match(bad({ text: 'Notes: adds a mode. Fixes a bug.' }).join(), /opens with "Notes"/)
  assert.match(bad({ text: 'This lists all changes. Adds a mode.' }).join(), /complete/)
  assert.match(bad({ text: '- Adds a mode.\n- Fixes a bug.' }).join(), /bullets/)
  assert.match(bad({ fullNotesUrl: 'http://www.playstation.com/x' }).join(), /not https/)
  assert.match(bad({ fullNotesUrl: 'https://example.com/x' }).join(), /brand map/)
  assert.match(bad({ basis: [] }).join(), /no basis/)
  assert.match(bad({ basis: ['made-up'] }).join(), /not a registry source/)
  assert.match(bad({ writtenAt: 'soon' }).join(), /writtenAt/)
})

test('host labels follow the app: public suffix aside, the label before it', () => {
  assert.equal(hostLabel('https://www.playstation.com/x'), 'playstation')
  assert.equal(hostLabel('https://support.rockstargames.com/x'), 'rockstargames')
  assert.equal(hostLabel('https://www.bbc.co.uk/x'), 'bbc')
  assert.equal(hostLabel('not a url'), null)
})

test('the brand label list equals the one in the app (JournalView LinkHost.brands)', () => {
  const swift = readFileSync(new URL('../../ios/Playscribe/UI/JournalView.swift', import.meta.url), 'utf8')
  const block = swift.match(/private static let brands = \[([\s\S]*?)\n\s*\]/)![1]!
  const app = [...block.replace(/\/\/.*$/gm, '').matchAll(/"([^"]+)":\s*"/g)].map((m) => m[1]!)
  assert.deepEqual([...BRAND_LABELS].sort(), [...app].sort())
})

test('a release with notes never carries a summary; one without gets the summary fields and no basis', () => {
  assert.equal(summaryFor('any@1', true), null)
  assert.equal(summaryFor('no-entry@1', false), null)
  const on = new Map([['g@1', good]])
  assert.equal(summaryFor('g@1', true, on), null)
  assert.deepEqual(summaryFor('g@1', false, on), { notesKind: 'summary', notesSummary: { text: good.text, writtenAt: good.writtenAt }, fullNotesUrl: good.fullNotesUrl })
})
