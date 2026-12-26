import assert from 'node:assert/strict'
import { test } from 'node:test'
import { checkedFile, claimsCheck } from '../src/checked.ts'

test('a run claims a check only when it read sources and at most half failed', () => {
  assert.equal(claimsCheck({ polled: ['a', 'b', 'c'], errors: [] }), true)
  assert.equal(claimsCheck({ polled: ['a', 'b', 'c', 'd'], errors: [1, 2] }), true)
  assert.equal(claimsCheck({ polled: ['a', 'b', 'c'], errors: [1, 2] }), false, 'mostly failed')
  assert.equal(claimsCheck({ polled: [], errors: [] }), false, 'nothing was due: nothing was read')
  assert.equal(claimsCheck({ polled: [], errors: [1] }), false)
})

test('checked.json is a version and an ISO time, nothing else', () => {
  assert.deepEqual(JSON.parse(checkedFile(new Date('2026-12-26T12:30:00.000Z'))), { version: 1, checkedAt: '2026-12-26T12:30:00.000Z' })
})
