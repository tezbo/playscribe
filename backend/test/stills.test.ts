// s-11a-world-reel-feed-stills: the World reel's stills in the info shard.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { contractProblems } from '../src/contract.ts'
import { MAX_ARTWORKS, MAX_SCREENSHOTS, stillsOf } from '../src/stills.ts'

const types = new Map<number, string>([[1, 'Key art without logo'], [2, 'Key art with logo'], [3, 'Concept art'], [4, 'Logo'], [5, 'Artwork']])
const name = (id: number | undefined) => (id == null ? undefined : types.get(id))
const shot = (id: string, w = 1920, h = 1080) => ({ image_id: id, width: w, height: h })

test('screenshots come first, then key art; concept art, logos and portrait pictures never', () => {
  const s = stillsOf(
    [shot('s1'), shot('s2'), shot('tall', 1080, 1920), { width: 10, height: 5 }],
    [{ ...shot('a-logo'), artwork_type: 4 }, { ...shot('a-concept'), artwork_type: 3 }, { ...shot('a-plain'), artwork_type: 5 }, { ...shot('a-key'), artwork_type: 1 }],
    name,
  )
  assert.deepEqual(s, [
    { imageId: 's1', kind: 'screenshot' },
    { imageId: 's2', kind: 'screenshot' },
    { imageId: 'a-key', kind: 'artwork' },
    { imageId: 'a-plain', kind: 'artwork' },
  ])
})

test('at most 8 screenshots and 4 artworks, no image twice, and nothing in means nothing out', () => {
  const shots = Array.from({ length: 20 }, (_, i) => shot(`s${i}`))
  const arts = Array.from({ length: 9 }, (_, i) => ({ ...shot(i === 0 ? 's0' : `a${i}`), artwork_type: 5 }))
  const s = stillsOf(shots, arts, name)
  assert.equal(s.filter((x) => x.kind === 'screenshot').length, MAX_SCREENSHOTS)
  assert.ok(s.filter((x) => x.kind === 'artwork').length <= MAX_ARTWORKS)
  assert.equal(new Set(s.map((x) => x.imageId)).size, s.length)
  assert.deepEqual(stillsOf(undefined, undefined, name), [])
  assert.deepEqual(stillsOf([], [], () => undefined), [])
})

test('with no IGDB artwork types an artwork still counts as plain art', () => {
  assert.deepEqual(stillsOf([], [shot('a1')], () => undefined), [{ imageId: 'a1', kind: 'artwork' }])
})

test('the info contract accepts stills and refuses a bad one', () => {
  const ok = { games: { '1': { stills: [{ imageId: 'x', kind: 'screenshot' }] } } }
  assert.deepEqual(contractProblems.info(ok), [])
  assert.ok(contractProblems.info({ games: { '1': { stills: [{ imageId: 'x', kind: 'poster' }] } } }).length)
  assert.ok(contractProblems.info({ games: { '1': { stills: [{ kind: 'artwork' }] } } }).length)
})
