import assert from 'node:assert/strict'
import { test } from 'node:test'
import { checkWorld, exportWorld, MAX_BODY, type WorldFile } from '../src/world.ts'

const SUMMARY = 'A knight searches a vast, ruined kingdom for answers. The land is covered in moss and ancient halls.'
const good = (): WorldFile => ({
  game: 'g',
  entries: [
    { id: 'w-g-the-kingdom', section: 'Locations', title: 'The ruined kingdom', body: 'A vast kingdom, ruined and covered in moss, with ancient halls.', verification: 'database', spoiler: false, sources: [{ url: 'igdb:summary', quote: 'A knight searches a vast, ruined kingdom for answers.' }] },
    { id: 'w-g-the-hunt', section: 'Lore', title: 'The hunt', body: 'A hunter is sent into the hills before winter closes the passes.', verification: 'official', spoiler: false, sources: [{ url: 'https://store.steampowered.com/news/app/1/view/2', quote: 'A hunter is sent into the hills before winter.' }] },
  ],
})

test('a good file passes', () => assert.deepEqual(checkWorld(good(), SUMMARY, ['store.steampowered.com']), []))

test('the feed carries no source: no url, no quote', () => {
  const out = exportWorld(good())
  assert.equal(out.length, 2)
  assert.ok(out.every((e) => !('sources' in e)))
  assert.ok(!JSON.stringify(out).includes('steampowered'))
  assert.deepEqual(Object.keys(out[0]!).sort(), ['body', 'id', 'section', 'spoiler', 'title', 'verification'])
})

test('a database entry must quote the game database summary', () => {
  const f = good(); f.entries[0]!.sources[0]!.quote = 'A knight searches a vast, burning kingdom for answers.'
  assert.ok(checkWorld(f, SUMMARY).some((p) => p.includes("not in the game database summary")))
  assert.ok(checkWorld(good(), undefined).some((p) => p.includes('no database summary')))
})

test('an official entry needs an https link on one of the game’s own source hosts', () => {
  const f = good(); f.entries[1]!.sources[0]!.url = 'http://store.steampowered.com/x'
  assert.ok(checkWorld(f, SUMMARY).some((p) => p.includes('https source url')))
  const g = good(); g.entries[1]!.sources[0]!.url = 'https://fandom.com/wiki/x'
  assert.ok(checkWorld(g, SUMMARY, ['store.steampowered.com']).some((p) => p.includes('not one of this game')))
})

test('plot, credits, addresses, long bodies, spoiler flags and bad ids are all caught', () => {
  const f = good()
  f.entries[0]!.body = 'The hero dies at the end of the second act.'
  f.entries[1]!.body = 'According to the Fandom wiki, see https://x.example for more. ' + 'x'.repeat(MAX_BODY)
  f.entries[1]!.id = 'g-hunt'
  ;(f.entries[1] as { spoiler: boolean }).spoiler = true
  const p = checkWorld(f, SUMMARY).join('\n')
  for (const word of ['reads like plot', 'names a source or credit', 'holds an address', 'at most 300', 'must be false', 'id must be w-g-']) assert.ok(p.includes(word), word)
})

test('straight apostrophes, empty files and too many entries are caught', () => {
  const f = good(); f.entries[0]!.body = "The knight's home, a vast moss-covered ruin."
  assert.ok(checkWorld(f, SUMMARY).some((p) => p.includes('curly apostrophes')))
  assert.ok(checkWorld({ game: 'g', entries: [] }, SUMMARY).some((p) => p.includes('no entries')))
  const many = good(); many.entries = Array.from({ length: 7 }, (_, i) => ({ ...many.entries[0]!, id: `w-g-e${i}` }))
  assert.ok(checkWorld(many, SUMMARY).some((p) => p.includes('at most 6')))
})

test('the info contract accepts World entries and refuses a source, an empty list or a bad label', async () => {
  const { contractProblems: c } = await import('../src/contract.ts')
  const entries = exportWorld(good())
  assert.deepEqual(c.info({ games: { '1': { summary: 's', world: entries } } }), [])
  assert.equal(c.info({ games: { '1': { world: [] } } }).length, 1)
  assert.equal(c.info({ games: { '1': { world: [{ ...entries[0], sources: [{ url: 'x', quote: 'y' }] }] } } }).length, 1)
  assert.equal(c.info({ games: { '1': { world: [{ ...entries[0], verification: 'secondary' }] } } }).length, 1)
})
