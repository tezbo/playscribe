// s-09-since-rollup (Sprint 5, "win players back"): what changed in a game since a date, from the PS5 updates the feed already
// holds. A returning player picks "since I last played" and reads counts plus a few quoted lines, not every update. It reads only
// what the feed sends (`Release.notes`, `platforms`), so the app can compute it from games/<id>.json with the same rules, and the
// server serves it at GET /v1/games/:id/since?date=YYYY-MM-DD. Nothing is written by us: a line is quoted, cut at a word.
//   - Only releases with a LIVE PS5 row count. A PS4 update (`ps4: true`) and a PC-only line are left out.
//   - Each update says how sure we are: `confirmed` (official or reported) and `likely` (assumed, bug-141, or pending, bug-152) are counted apart, so
//     the app words the second as "Likely on PS5" and never says "Out on PS5" for it.
//   - Spoiler lines are never quoted. A line quoted twice (same first 40 letters) is shown once.
import { cutAtWord, usable } from './digest.ts'
import { CREATOR_GROUP } from './ingest/creator-groups.ts'
import type { NoteCategory, Release } from './types.ts'

export interface RollupLine {
  text: string
  releaseId: string
  /** The update's day (UTC), so the app can say when. */
  at: string
}

export interface Rollup {
  gameId: string
  /** The UTC day asked for. */
  since: string
  /** Live PS5 updates announced on or after `since`. */
  updates: number
  /** Of those, official or reported on PS5 / assumed from a PC post or pending (not confirmed by the publisher). */
  confirmed: number
  likely: number
  /** Lines the updates carry, PC-only ones left out. */
  counts: Record<NoteCategory, number>
  /** Newest update in range. Absent when none. */
  newest?: { releaseId: string; name: string; at: string }
  /** Up to 3 quoted new-content lines and up to 3 quoted fixes, newest update first. */
  topNew: RollupLine[]
  topFixes: RollupLine[]
  /** New-content lines that name a DLC, expansion or season, or an update whose own name does: a flag, not a promise of content. A fix that merely mentions an expansion is not one. */
  dlc: RollupLine[]
  /** Updates in range with no notes at all: counted in `updates`, never described. */
  withoutNotes: number
}

const TOP = 3
const MAX_LINE = 140
const DLC = /\b(?:DLC|expansion|season pass|new (?:story|campaign|chapter|adventure|map|region|season))\b/i

// A line that fixes or removes something, or says a thing is only being tested, never offers content ("Removed Season Pass level up screen", "Map input opening the Season Pass: We are testing a potential fix").
const NOT_AN_OFFER = /^(?:[^:]{1,40}:\s*)?(?:remov|fix|resolv|address|correct|adjust|tweak)|\b(?:we are|we're) testing\b|\bpotential fix\b/i
// A line that opens with a change verb is a new thing; prose ("Reactivate the weapon and take those fiends out of our skies!") only fills.
const CHANGE_OPEN = /^(?:[^:]{1,40}:\s*)?(?:add|new|introduc|improv|enhanc|implement|now\b|you can|players can|unlock)/i

const day = (iso: string) => iso.slice(0, 10)
const clean = (t: string) => t.replace(/\s+/g, ' ').replace(/^[\s\-–—•*●▪➤>]+/, '').trim()

export const rollupSince = (gameId: string, releases: Release[], since: string): Rollup => {
  const out: Rollup = { gameId, since, updates: 0, confirmed: 0, likely: 0, counts: { new: 0, fixed: 0, balance: 0, other: 0 }, topNew: [], topFixes: [], dlc: [], withoutNotes: 0 }
  const live = releases
    .filter((r) => !r.ps4 && day(r.announcedAt) >= since && r.platforms.some((p) => p.platform === 'ps5' && p.status === 'live'))
    .sort((a, b) => b.announcedAt.localeCompare(a.announcedAt))
  const seen = new Set<string>()
  const add = (list: RollupLine[], line: RollupLine) => {
    const k = line.text.toLowerCase().replace(/[\s.!…;:,]+$/, '').slice(0, 40)
    if (list.length >= TOP || seen.has(k)) return
    seen.add(k)
    list.push(line)
  }
  const newCands: { line: RollupLine; open: boolean }[] = []
  for (const r of live) {
    const ps5 = r.platforms.find((p) => p.platform === 'ps5')!
    out.updates++
    // bug-152 (Iris): pending joins assumed; only official and reported rows are called PS5 updates.
    if (ps5.verification === 'assumed' || ps5.verification === 'pending') out.likely++
    else out.confirmed++
    if (!out.newest) out.newest = { releaseId: r.id, name: r.displayName, at: day(r.announcedAt) }
    // An update named for a DLC or expansion ("The Frozen Isles DLC is out") is flagged by its own name.
    if (DLC.test(r.displayName)) add(out.dlc, { text: cutAtWord(clean(r.displayName), MAX_LINE), releaseId: r.id, at: day(r.announcedAt) })
    let lines = 0
    for (const s of r.notes) {
      for (const i of s.items) {
        if (i.pcOnly) continue
        lines++
        if (i.note) continue // bug-313: shown in the notes, never counted as a change
        const c: NoteCategory = i.category ?? 'other'
        out.counts[c]++
        if (i.spoiler || s.title === CREATOR_GROUP) continue
        const text = clean(i.text)
        if (text.length > 220 || !usable(text)) continue
        const line = { text: cutAtWord(text, MAX_LINE), releaseId: r.id, at: day(r.announcedAt) }
        if (c !== 'fixed' && !NOT_AN_OFFER.test(text) && (DLC.test(text) || DLC.test(s.title))) add(out.dlc, line)
        else if (c === 'new') newCands.push({ line, open: CHANGE_OPEN.test(text) })
        else if (c === 'fixed') add(out.topFixes, line)
      }
    }
    if (!lines) out.withoutNotes++
  }
  for (const c of newCands) if (c.open) add(out.topNew, c.line)
  for (const c of newCands) if (!c.open) add(out.topNew, c.line)
  return out
}
