import assert from 'node:assert/strict'
import { test } from 'node:test'
import { videoRank } from '../src/videoOrder.ts'

test('bug-216: launch trailers first, trailers next, a video named for another platform last', () => {
  const names = ['Gameplay Video', 'Xbox Launch Trailer', 'Announcement Trailer', 'Launch Trailer', 'Steam Trailer', 'Trailer']
  const sorted = names.map((n, i) => ({ n, i })).sort((a, b) => videoRank(a.n) - videoRank(b.n) || a.i - b.i).map((x) => x.n)
  assert.deepEqual(sorted, ['Launch Trailer', 'Announcement Trailer', 'Trailer', 'Gameplay Video', 'Xbox Launch Trailer', 'Steam Trailer'])
  assert.ok(videoRank('PS5 Launch Trailer') === 0 && videoRank('PlayStation Showcase Trailer') === 1)
})
