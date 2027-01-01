// bug-326: ARC Raiders 2.12.0 said "3 changes" under Known Issues, the third "See you Topside,"; Darktide 1.14.3 said "4 changes" with two goodbyes.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { isCourtesyLine, tagNotes } from '../src/ingest/notes.ts'
import { noteProblems } from '../src/quality.ts'
import type { NoteSection } from '../src/types.ts'

const section = (title: string, ...lines: string[]): NoteSection => ({ title, items: lines.map((text) => ({ text, ps5ProOnly: false, pcOnly: false, category: 'other' as const })) })

const COURTESIES = [
  'See you Topside,',
  'That’s all for today!',
  'We’ll see you on the Mourningstar.',
  'Hello Raiders!',
  'Dear Survivors and Warriors,',
  'Until next time, take care Survivors!',
  'Have a great weekend everyone, see you on the frontline!',
  'Stay safe and good hunting,',
  'Enjoy the update!',
  'We appreciate your continued support and feedback.',
  'Thank you to everyone who reported these issues. We appreciate your help!',
  'Enjoy :)',
]
/** Real lines and near misses: each names a change, a fault, a date, a thing in the game, or something to do. */
const KEPT = [
  '"Stay Limber" Perk',
  'Stay Clear',
  'Good Luck Charm: drop rate raised',
  'Happy Haze (Dionysus): Festive Fog effect now also repeatedly stuns susceptible foes',
  'Hi-Cap Heat Sink',
  'Take care of baby horses! With the Foal Care DLC, breeding will result in a cute foal inhabiting your Breeding Stable with its mother.',
  'Enjoy the new look of this zone, the largest in the game, starting from patch 0.9.4.',
  'Enjoy additional dialogues and new heart events.',
  'Hello! Producer Sakajiri, here. We fixed the crash.',
  'Hello everyone, Steam Cloud is back online!',
  "Hey, sometimes Butcher doesn't suck...",
  'Thanks to your reports, we’ve addressed several issues to improve the gameplay experience:',
  'Thanks to Steven Korkowsky, Titan Chaser is now available in German!',
  'Thanks for your feedback on yesterday’s update - we’ve made a few corrections accordingly.',
  'See you all again soon Properties > Local Files > Verify integrity of game files...',
  'SEE YOU APRIL 15.',
  "That's it, just close the Properties window and the hotfix should start downloading!",
  'We hope you continue to enjoy SOULVARS, which is now easier to play!',
  'We see your messages about co-op, balance, and other important things.',
  'Dear Devs achievement is not unlocking',
  'Welcome to Update 2.8.0 and an all-new community event!',
  'Thanks to those combined firing mechanics, DBS can produce massive bursts of damage in a short time span',
  '/thank /thanks /ty',
  'Thank-You Gift',
  'Thank you for your patience while we work on this issue.',
  'See your teammates’ health through walls.',
]

test('bug-326: a greeting, a goodbye or a thank-you is not a change; a line that says more stays', () => {
  for (const t of COURTESIES) assert.ok(isCourtesyLine(t), t)
  for (const t of KEPT) assert.ok(!isCourtesyLine(t), t)
})

test('bug-326: ARC Raiders 2.12.0 and Darktide 1.14.3 list only their issues', () => {
  const notes = [
    section('Changes', 'Hello Raiders!', 'There have been slight changes to the research tasks.'),
    section('Known Issues', 'GPU driver timeout/hang crashes affecting AMD GPUs.', 'The current workaround is to revert to version 26.8.1 of the drivers.', 'See you Topside,', 'That’s all for today!', 'We’ll see you on the Mourningstar.'),
  ]
  assert.deepEqual(tagNotes(notes).map((s) => s.items.length), [1, 2])
  assert.ok(noteProblems([{ releases: [{ id: 'x@1', notes }] }]).some((p) => p.includes('See you Topside')))
  assert.deepEqual(noteProblems([{ releases: [{ id: 'x@1', notes: tagNotes(notes) }] }]).filter((p) => p.includes('listed as a change')), [])
})
