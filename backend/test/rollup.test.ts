import assert from 'node:assert/strict'
import { test } from 'node:test'
import { rollupSince } from '../src/rollup.ts'
import type { NoteCategory, Release } from '../src/types.ts'

const item = (text: string, category: NoteCategory, extra: object = {}) => ({ text, category, ps5ProOnly: false, pcOnly: false, ...extra })
const rel = (id: string, at: string, notes: Release['notes'], over: Partial<Release> & { ver?: 'official' | 'assumed' | 'pending' | 'reported'; status?: 'live' | 'announced' } = {}): Release =>
  ({
    id, gameId: 'g', displayName: over.displayName ?? id, kind: 'patch', kindBasis: 'studio', announcedAt: at, notes, sourceIds: [], links: {},
    platforms: [{ platform: 'ps5', status: over.status ?? 'live', version: null, sizeBytes: null, liveAt: null, bundles: [], verification: over.ver ?? 'official' }],
    digest: { new: 0, fixed: 0, balance: 0, other: 0, ps5: 0 }, revision: 1, updatedAt: at, ...(over.ps4 ? { ps4: true as const } : {}),
  }) as Release

const rs: Release[] = [
  rel('g@3', '2026-12-10T00:00:00Z', [{ title: 'Fixes', items: [item('Fixed a crash when opening the map on a new save file', 'fixed'), item('Fixed the lighting in the harbour at night time', 'fixed', { pcOnly: true })] }, { title: 'New', items: [item('Added a new boss fight in the sunken temple', 'new'), item('Added the secret ending cutscene to the finale', 'new', { spoiler: true })] }]),
  rel('g@2', '2026-12-05T00:00:00Z', [{ title: 'Content', items: [item('The Frozen Isles expansion adds a whole new region to explore', 'new')] }], { ver: 'assumed' }),
  rel('g@1', '2026-11-01T00:00:00Z', [{ title: 'Fixes', items: [item('Fixed a crash when opening the map on a new save file', 'fixed')] }]),
  rel('g@ps4', '2026-12-06T00:00:00Z', [{ title: 'Fixes', items: [item('Fixed an issue with saving on the older console', 'fixed')] }], { ps4: true }),
  rel('g@soon', '2026-12-07T00:00:00Z', [{ title: 'Fixes', items: [item('Fixed an issue with the settings screen layout', 'fixed')] }], { status: 'announced' }),
  rel('g@empty', '2026-12-08T00:00:00Z', [], { ver: 'assumed' }),
]

test('s-09 roll-up: counts and quoted lines across live PS5 updates since a day', () => {
  const r = rollupSince('g', rs, '2026-12-01')
  assert.equal(r.updates, 3, 'live PS5 updates only: not the PS4 patch, not the announced one, not the one before the day')
  assert.deepEqual([r.confirmed, r.likely], [1, 2], 'assumed rows are counted apart')
  assert.equal(r.newest?.releaseId, 'g@3')
  assert.equal(r.counts.fixed, 1, 'a PC-only line is not counted')
  assert.equal(r.counts.new, 3)
  assert.deepEqual(r.topNew.map((l) => l.text), ['Added a new boss fight in the sunken temple'], 'no spoiler line, no DLC line, no duplicate')
  assert.deepEqual(r.topFixes.map((l) => l.text), ['Fixed a crash when opening the map on a new save file'])
  assert.equal(r.dlc.length, 1)
  assert.equal(r.dlc[0]?.releaseId, 'g@2')
  assert.equal(r.withoutNotes, 1)
})

test('s-09 roll-up: a fix that mentions an expansion is not a DLC flag; a DLC-named update is', () => {
  const a = rollupSince('g', [rel('g@a', '2026-12-01T00:00:00Z', [{ title: 'Fixes', items: [item('Fixed locked expansion modules becoming invisible after rejoining', 'fixed')] }])], '2026-12-01')
  assert.equal(a.dlc.length, 0)
  const b = rollupSince('g', [rel('g@b', '2026-12-01T00:00:00Z', [], { displayName: 'The Frozen Isles DLC is out now' })], '2026-12-01')
  assert.equal(b.dlc[0]?.text, 'The Frozen Isles DLC is out now')
})

test('s-09 roll-up: nothing since the day reads zero, with no newest', () => {
  const r = rollupSince('g', rs, '2027-01-01')
  assert.equal(r.updates, 0)
  assert.equal(r.newest, undefined)
})

test('s-09 roll-up (live check, 16 Dec): in-game Season Pass fixes are no DLC flag, and change-verb lines lead the new list', () => {
  const r = rollupSince('g', [rel('g@c', '2026-12-01T00:00:00Z', [{ title: 'Changes', items: [
    item('Removed Season Pass level up screen after playing Career Mode matches', 'other'),
    item('Map input opening the Season Pass: We are testing a potential fix', 'other'),
    item('Reactivate the weapon and take those fiends out of our skies!', 'new'),
    item('Added a wage column to the Contract Renewal tab', 'new'),
  ] }])], '2026-12-01')
  assert.equal(r.dlc.length, 0)
  assert.equal(r.topNew[0]?.text, 'Added a wage column to the Contract Renewal tab')
})

test('bug-152 roll-up: pending joins assumed as likely; only official and reported are confirmed (Iris)', () => {
  const at = '2026-12-02T00:00:00Z'
  const r = rollupSince('g', [rel('g@o', at, []), rel('g@r', at, [], { ver: 'reported' }), rel('g@p', at, [], { ver: 'pending' }), rel('g@a', at, [], { ver: 'assumed' })], '2026-12-01')
  assert.equal(r.updates, 4)
  assert.deepEqual([r.confirmed, r.likely], [2, 2])
})
