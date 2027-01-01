// bug-328: Control Resonant listed fixes as balance changes, because "Reduced", "Adjusted" and "Increased" decided the type on their own.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { isCourtesyLine, itemCategoryOf } from '../src/ingest/notes.ts'

const FIXED = [
  'Reduced artifacts in the opening credits, resulting in the vibes not being at maximum',
  'Adjusted many areas of the game to stop players from getting out of bounds or breaking Story Quest progression',
  'Reduced stuttering when opening the spellbook and when queuing spells.',
  'Adjusted collision on lift pod to prevent players getting stuck',
  'Reduced some clipping issues with the Half Wrap Plain, Black, and White cosmetic items',
]
const OTHER = [
  'Increased the distance at which Ranger Ruboneka calls Dylan over, and the interaction prompt appears sooner.',
  'Reduced memory usage',
  'Decreased loading times when traveling via signs and river docks.',
  "Adjusted some quest text to better explain the cooldown behaviour on Gusto's weather spells.",
  'Reduced water reflections to improve performance.',
]
/** Each changes how the game plays, though it holds a word the rule looks for. */
const BALANCE = [
  'Unknown Zone - Decreased the overall amount of combat by 10%-15%',
  'Adjusted some SHÜM Challenge scores to be easier',
  'Reduced gold gained from selling artifacts',
  'Reduced Freezing Lifeline cooldown to 20 seconds.',
  'Increased damage done by the Gunner’s Sticky Grenade to the creature it is stuck on as it felt a bit meh before.',
  'Reduced damage from Grenade when stuck to an enemy from 90 to 65.',
  'Reduced Gunner Bug damage.',
  'Essence Purifier: Reduced Memory cost: 30 → 20.',
  'Adjusted guard and NPC routes to reduce overlaps, blind spots, and overall difficulty.',
  'Reduced special attack frequency to improve readability.',
  'Reduced Ghosting cooldown',
  'Reduced lag compensation window from 200ms to 150ms.',
  'Adjusted text to fix missing information.: "Don\'t you get it?" skill: ●Disabled Flash Cancel.',
  'Adjusted the performance of the following skills.: Event Horizon',
  'Reduced Tracker Drone travel speed while it has no active target to help prevent it from overshooting tight corners that a target may be behind.',
]

test('bug-328: what a tuning verb acts on decides the type, under any heading', () => {
  for (const section of ['other', 'balance'] as const) {
    for (const t of FIXED) assert.equal(itemCategoryOf(t, section), 'fixed', t)
    for (const t of OTHER) assert.equal(itemCategoryOf(t, section), 'other', t)
    for (const t of BALANCE) assert.equal(itemCategoryOf(t, section), 'balance', t)
  }
})

test('bug-328: a balance change that follows a word about text stays balance under a balance heading', () => {
  assert.equal(itemCategoryOf('Changed the text of the Medkit: it now heals 50 health.', 'balance'), 'balance')
})

test('bug-328: a line that says a fault was not fixed is not a fix', () => {
  assert.notEqual(itemCategoryOf("Adjusted some credits.: Unfortunately I wasn't able to fix all the reported bugs at this time.", 'other'), 'fixed')
})

test('bug-326 follow-up (Quinn): a change written like a greeting stays', () => {
  for (const t of ['Good luck stat now scales with level.', 'Good game button moved to the right.', 'Hello emote plays twice.', 'Welcome back bonus doubled!', 'Thank you message shown to winners.', 'Thank you for your patience, servers are down tonight.', 'See you tomorrow for the double XP weekend!']) assert.ok(!isCourtesyLine(t), t)
  for (const t of ["That's all for now!", 'Until next time!', 'Bye for now!']) assert.ok(isCourtesyLine(t), t)
})
