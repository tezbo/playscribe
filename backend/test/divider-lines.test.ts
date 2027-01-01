// bug-329: WWE 2K26 1.07 said 4 changes and one was a divider; 5,802 lines in the feed had no letter or digit.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { digestOf } from '../src/digest.ts'
import { tagNotes } from '../src/ingest/notes.ts'
import { noteProblems } from '../src/quality.ts'
import type { NoteSection } from '../src/types.ts'

const section = (title: string, ...lines: string[]): NoteSection => ({ title, items: lines.map((text) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })) })

test('bug-329: a divider is not a change, and an update that held only dividers has no notes', () => {
  const notes = [section('Changes', 'Fixed a crash in the arena.', '----------', '##', '👇👇👇', '⠀', '}', 'Added a new ring.')]
  assert.deepEqual(tagNotes(notes)[0]!.items.map((i) => i.text), ['Fixed a crash in the arena.', 'Added a new ring.'])
  assert.deepEqual(tagNotes([section('Changes', '____', '🎅🎄🚀')]), [])
  assert.ok(noteProblems([{ releases: [{ id: 'x@1', notes }] }]).some((p) => p.includes('no letter or digit')))
})

test('bug-329: an arrow or a "+" between two lines stays and is never counted', () => {
  const out = tagNotes([section('Changes', 'Deviljho α', '↓', 'Deviljho Set α', '3,600 BP', '+', 'Contraband Coupon Crate x 1', '->')])
  assert.deepEqual(out[0]!.items.map((i) => [i.text, i.note === true]), [['Deviljho α', false], ['↓', true], ['Deviljho Set α', false], ['3,600 BP', false], ['+', true], ['Contraband Coupon Crate x 1', false]])
  const d = digestOf(out)
  assert.equal(d.new + d.fixed + d.balance + d.other, 4)
  assert.deepEqual(noteProblems([{ releases: [{ id: 'x@1', notes: out }] }]).filter((p) => p.includes('no letter')), [])
})
