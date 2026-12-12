import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { alertCopy, notesAddedCopy } from '../src/push/notify.ts'

// bug-117: the stock simulator pushes must read exactly like the alerts the feed sends (title the game's name, a plain body,
// no quoted headline), or a test on the closed display checks copy players never get.
const payload = (path: string) => JSON.parse(readFileSync(new URL(`../../ios/tools/qa/${path}`, import.meta.url), 'utf8')).aps.alert as { title: string; body: string }

test('release.apns carries the release alert copy', () => {
  assert.deepEqual(payload('release.apns'), alertCopy('The Blood of Dawnwalker'))
})

test('persona/apex-out.apns carries the no-notes release copy', () => {
  assert.deepEqual(payload('persona/apex-out.apns'), alertCopy('Apex Legends', false, 'Latest Update 11/25/2026'))
})

test('notes-arrived alert payloads carry the notes-added copy', () => {
  assert.deepEqual(payload('notes-arrived.apns'), notesAddedCopy('The Blood of Dawnwalker', 'Update 1.1'))
  assert.deepEqual(payload('persona/apex-notes-added.apns'), notesAddedCopy('Apex Legends', 'Latest Update 11/25/2026'))
})
