import assert from 'node:assert/strict'
import { test } from 'node:test'
import { registry } from '../src/registry.ts'

test('the PlayStation Blog stays on manual fetch in production: its terms bar automated access', () => {
  assert.equal(registry.shared.find((s) => s.id === 'playstation-blog')!.fetch, 'manual')
  assert.ok(registry.shared.filter((s) => /playstation\.com/.test(s.url)).every((s) => s.fetch === 'manual'))
})

test('Bandai Namco\'s site is not read by machine while its terms are in question (bug-342)', () => {
  const sources = Object.values(registry.games).flatMap((g) => g.sources).filter((s) => /bandainamcoent\.com/.test(s.url))
  assert.equal(sources.length, 3)
  assert.ok(sources.every((s) => s.fetch === 'manual'))
})
