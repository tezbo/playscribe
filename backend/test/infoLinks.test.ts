import assert from 'node:assert/strict'
import { test } from 'node:test'
import { mergeInfoLinks } from '../src/infoLinks.ts'

test('companion-scaffold: registry trophies and maps pass through to the info shard; missing ones are absent', () => {
  assert.deepEqual(mergeInfoLinks(undefined, { official: 'https://a.example/' }), { official: 'https://a.example/' })
  assert.equal(mergeInfoLinks(undefined, {}), undefined)
  assert.deepEqual(
    mergeInfoLinks({ trophies: 'https://www.playstationtrophies.org/game/astro-bot/trophies/', maps: 'https://mapgenie.io/x' }, {}),
    { trophies: 'https://www.playstationtrophies.org/game/astro-bot/trophies/', maps: 'https://mapgenie.io/x' },
  )
})

test('companion-scaffold: the registry wins over IGDB for official and patch notes', () => {
  assert.deepEqual(
    mergeInfoLinks({ official: 'https://pinned.example/' }, { official: 'https://igdb.example/', patchNotes: 'https://n.example/' }),
    { official: 'https://pinned.example/', patchNotes: 'https://n.example/' },
  )
})

test('companion-scaffold: a malformed or non-https trophies or maps link is dropped', () => {
  assert.equal(mergeInfoLinks({ trophies: 'not a url', maps: 'http://mapgenie.io/x' }, {}), undefined)
})
