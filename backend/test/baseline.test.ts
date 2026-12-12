import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { coverage, FIELDS } from '../scripts/baseline-coverage.ts'

test('baseline coverage: a game with every required part passes, one missing About and hero art does not', () => {
  const dir = mkdtempSync(join(tmpdir(), 'base-'))
  for (const d of ['v1/info', 'v1/games']) mkdirSync(join(dir, d), { recursive: true })
  const game = (id: string, igdbId: number, art: boolean) => ({ id, igdbId, cover: 'c1', artwork: art ? 'a1' : null, squareCover: null, ps5Release: '2026-01-01', releaseCount: 1, ps5TitleIds: [] })
  writeFileSync(join(dir, 'v1/index.json'), JSON.stringify({ games: [game('good', 1, true), game('thin', 2, false)] }))
  writeFileSync(join(dir, 'v1/info/0.json'), JSON.stringify({ games: { 1: { summary: 's', genres: ['RPG'], links: { patchNotes: 'https://x.test', official: 'https://x.test' } }, 2: { genres: ['RPG'], links: { patchNotes: 'https://x.test', official: 'https://x.test' } } } }))
  for (const id of ['good', 'thin']) writeFileSync(join(dir, `v1/games/${id}.json`), JSON.stringify({ releases: [{ platforms: [{ platform: 'ps5' }] }] }))
  const { rows } = coverage(dir)
  const required = FIELDS.filter((f) => f.required)
  assert.ok(required.every((f) => rows.get('good')![f.key]))
  assert.deepEqual(required.filter((f) => !rows.get('thin')![f.key]).map((f) => f.key), ['hero', 'about'])
  assert.equal(rows.get('good')!.story, false, 'Story is an honest empty state, not a failure')
})

test('baseline coverage: counts games with no info record and hand-checked trophy and map links', () => {
  const dir = mkdtempSync(join(tmpdir(), 'base-'))
  for (const d of ['v1/info', 'v1/games']) mkdirSync(join(dir, d), { recursive: true })
  const game = (id: string, igdbId: number) => ({ id, igdbId, cover: 'c1', artwork: 'a1', squareCover: null, ps5Release: '2026-01-01', releaseCount: 0, ps5TitleIds: [] })
  writeFileSync(join(dir, 'v1/index.json'), JSON.stringify({ games: [game('a', 1), game('b', 2), game('c', 3)] }))
  writeFileSync(join(dir, 'v1/info/0.json'), JSON.stringify({ games: { 1: { links: { trophies: 'https://t.test', maps: 'https://m.test' } }, 2: { summary: 's' } } }))
  const r = coverage(dir)
  assert.equal(r.noInfo, 1)
  assert.equal(r.infoRecords, 2)
  assert.equal(r.trophies, 1)
  assert.equal(r.maps, 1)
})

test('baseline coverage: counts games with no PS5 date that have updates apart', () => {
  const dir = mkdtempSync(join(tmpdir(), 'base-'))
  for (const d of ['v1/info', 'v1/games']) mkdirSync(join(dir, d), { recursive: true })
  const game = (id: string, igdbId: number, ps5Release: string | null, releaseCount: number) => ({ id, igdbId, cover: 'c1', artwork: 'a1', squareCover: null, ps5Release, releaseCount, ps5TitleIds: [] })
  writeFileSync(join(dir, 'v1/index.json'), JSON.stringify({ games: [game('ps4-on-ps5', 1, null, 3), game('dated', 2, '2026-01-01', 3), game('nothing', 3, null, 0)] }))
  writeFileSync(join(dir, 'v1/info/0.json'), JSON.stringify({ games: {} }))
  for (const id of ['ps4-on-ps5', 'dated']) writeFileSync(join(dir, `v1/games/${id}.json`), JSON.stringify({ releases: [{ platforms: [{ platform: 'ps5' }] }] }))
  assert.equal(coverage(dir).noPs5DateWithUpdates, 1)
})

test('baseline coverage: a PC-port registry game with no patch-notes link is an honest empty, not a miss', () => {
  const dir = mkdtempSync(join(tmpdir(), 'base-'))
  for (const d of ['v1/info', 'v1/games']) mkdirSync(join(dir, d), { recursive: true })
  const reg = Object.values(JSON.parse(readFileSync(new URL('../src/sources/registry.json', import.meta.url), 'utf8')).games as Record<string, { igdbId?: number; steamIsPcPort?: boolean }>)
  const port = reg.find((g) => g.steamIsPcPort && g.igdbId)!.igdbId!
  const game = (id: string, igdbId: number) => ({ id, igdbId, cover: 'c1', artwork: 'a1', squareCover: null, ps5Release: '2026-01-01', releaseCount: 0, ps5TitleIds: [] })
  writeFileSync(join(dir, 'v1/index.json'), JSON.stringify({ games: [game('port', port), game('other', 999999999)] }))
  writeFileSync(join(dir, 'v1/info/0.json'), JSON.stringify({ games: {} }))
  const r = coverage(dir)
  assert.equal(r.rows.get('port')!.notes, true)
  assert.equal(r.rows.get('other')!.notes, false)
  assert.equal(r.notesHonestEmpty, 1)
})
