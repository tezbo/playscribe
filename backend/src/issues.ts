// Roadmap 16: known issues. A "Known issues" section (or a "Known issue:" line) in a release's notes becomes an
// issue with a stable id, so the app can follow it. A later release whose fixes mention the same thing marks it addressed.
// Derived from stored notes at export time, so a rule change reaches old releases and nothing needs a new table.
import { createHash } from 'node:crypto'
import { PLAIN_FIX } from './ingest/notes.ts'
import type { NoteSection } from './types.ts'

export interface KnownIssue {
  /** Stable hash of the game and the normalised text, the same across releases that repeat the line. */
  id: string
  text: string
  status: 'open' | 'addressed'
  /** The release that first listed it. */
  firstReleaseId: string
  addressedBy?: string
  addressedAt?: string
}

const SECTION = /\bknown\s+(issues?|bugs?|problems?)\b/i
/** "Resolved Known Issues", "Fixes and Adjustments to Known Issues": a list of what is done. Not "Known issues fixed in next update" or "(unresolved yet)". */
const DONE_SECTION = /\b(?:fixed|resolved|corrected|addressed)\s+known\b|\bfixes\b.{0,20}\bto\s+known\b/i
const LINE = /^\s*known\s+(issue|bug|problem)s?\s*[:\-–]\s*/i
const STOP = new Set(['the', 'a', 'an', 'to', 'of', 'in', 'on', 'for', 'and', 'or', 'is', 'are', 'that', 'with', 'when', 'where', 'fixed', 'fix', 'fixes', 'issue', 'issues', 'bug', 'an', 'be', 'it', 'its', 'not', 'no', 'some', 'players', 'player'])

export const normalise = (text: string) =>
  text
    .toLowerCase()
    .replace(LINE, '')
    .replace(/[^a-z0-9 ]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()

const tokens = (text: string) => new Set(normalise(text).split(' ').filter((t) => t.length > 2 && !STOP.has(t)))

/** Same thing, said again: one contains the other, or most of the shorter one's words are in the other. */
export const sameIssue = (a: string, b: string) => {
  const ta = tokens(a)
  const tb = tokens(b)
  if (ta.size < 2 || tb.size < 2) return normalise(a) === normalise(b)
  const shared = [...ta].filter((t) => tb.has(t)).length
  return shared / Math.min(ta.size, tb.size) >= 0.7
}

export const issueId = (gameId: string, text: string) => createHash('sha1').update(`${gameId}\n${normalise(text)}`).digest('hex').slice(0, 12)

/** "[Fixed Tomorrow] …", "Fixed in the next update", "Fixed internally", "Fixed on PC": a promise or a part, so the issue is still open. */
const NOT_YET = /^(?:fixed|resolved|corrected)\W+(?:tomorrow|soon|internally|pending|awaiting|on\s+(?:pc|steam|epic|xbox|switch|ps4|playstation\s*4)\b|in\s+(?:the|our|an?)\s+(?:next|upcoming|future))\b/i

/**
 * bug-302: a line under "Known issues" that says the thing is fixed is not an open issue: it opens with it ("Fixed the issue where …",
 * "[Fixed in Hotfix 1.1.8] …", "Fix: Fixed in 0.28") or plainly says so further in ("The stuck spot … has been fixed").
 * Past tense only: "Fix Spazer 4 vegetation" and "Fix: Our team is looking into this" are still to do.
 */
export const saysFixed = (text: string) => {
  const t = text.replace(/^[^\p{L}\p{N}]+/u, '').replace(/^fix\s*:\s*/i, '')
  if (/^(?:fixed|resolved|corrected)\b/i.test(t)) return PLAIN_FIX.test(t) && !NOT_YET.test(t)
  const m = BEEN_FIXED.exec(t)
  return !!m && !DOUBT.test(t.slice(0, m.index)) && !ONE_PLATFORM.test(t) && PLAIN_END.test(t.slice(m.index + m[0].length))
}

const BEEN_FIXED = /\b(?:(?:has|have)\s+(?:now\s+|already\s+)?been|(?:is|are)\s+now)\s+(?:fixed|resolved|corrected)\b/i
/**
 * What may follow "has been fixed": nothing, "in this update", "prior to deploying this patch - 11/26/2024", or "where …" telling the old fault in
 * one clause. Anything else ("internally and is awaiting certification", "on PS4", ", but …") keeps the issue open, whatever its words.
 */
const PLAIN_END = /^(?:\s+(?:(?:in|with)\s+this\s+(?:update|patch|hotfix|version)|prior\s+to\s+deploying\s+this\s+patch)(?:\s*-\s*[\d/]+)?|(?:\s+in(?:\s+[A-Z][\w'’]*){1,3})?\s+(?:to\s+)?where\b(?:(?!\s[-–—]\s|\b(?:soon|yet|still\s+(?:happens|occurs)|upcoming)\b)[^.,;:!?()[\]])*)?[\s.!)\]]*$/
/** Before it, any doubt, condition or part keeps the issue open: "once it has been fixed", "one of the two crashes has been fixed". */
const DOUBT =
  /\b(?:not|never|once|until|when|if|unless|after|may|might|should|could have|hope\w*|believe|think|will|soon|next|upcoming|future|later|still|remain(?:s|ing)?|however|but|except|although|though|some|most|many|several|(?:one|two|three|half|\d+)\s+(?:out\s+)?of|part(?:s|ly|ially)?|temporar\w+|mostly|almost|nearly|continuing|investigat\w+|working|monitor\w*)\b|n['’]t\b/i
const ONE_PLATFORM = /\b(?:pc|steam|epic|xbox|switch|console|ps4|playstation\s*4)\b/i

const GOODBYE =
  /^(?:(?:once again|as always|and as always),?\s+(?:many\s+)?thank|(?:many\s+)?thank(?:s|\s+you)\b|see (?:you|ya)\b|(?:we )?(?:will )?speak (?:to you )?soon|cheers\s*[!.,]?$|(?:best|kind|warm)?\s*regards\b|sincerely\b|much love\b|all the best\b|take care\b|until next time\b|good ?night\b|good (?:hunting|luck)\b|happy (?:hunting|gaming|playing|driving|helldiving|trails)\b|enjoy\s*(?:!|the (?:update|new|game)\b)|(?:we )?hope you(?:'|’)?(?:ve| will| continue| all)?\b.*\benjoy|have an? (?:great|nice|good|wonderful|lovely|fun)\b|stay \w+(?: \w+)?[,!]$|that(?:'|’)?s (?:all\b.{0,12}\b(?:for (?:now|today)|folks|from us)|it!))/i
/** A goodbye that also names a fault stays, so no real issue is lost with it. */
const FAULT = /\b(?:crash\w*|freez\w*|stuck|missing|incorrect\w*|unable|workaround|pop-?up|(?:do|does|is|are|did)(?:n['’]t| not))\b/i

/** bug-302: a post's closing words, read as the last line of its "Known issues" list ("See you soon!"). */
export const isSignOff = (text: string) => GOODBYE.test(text.replace(/^[^\p{L}\p{N}]+/u, '')) && !FAULT.test(text)

/** Known-issue lines in notes, and the other (non known-issue) lines that can fix them. PC-only lines are ignored. */
export const splitNotes = (notes: NoteSection[]) => {
  const issues: string[] = []
  const rest: string[] = []
  for (const s of notes) {
    const inSection = SECTION.test(s.title)
    const done = DONE_SECTION.test(s.title)
    for (const i of s.items) {
      if (i.pcOnly) continue
      const text = i.text.replace(LINE, '').trim()
      if (inSection || LINE.test(i.text)) {
        if (!done && !saysFixed(text) && !isSignOff(text)) issues.push(text)
      } else rest.push(i.text)
    }
  }
  return { issues, rest }
}

/** Oldest release first. An issue still listed as known in a later release stays open. */
export const issuesOf = (gameId: string, releases: { id: string; announcedAt: string; notes: NoteSection[] }[]): KnownIssue[] => {
  const ordered = [...releases].sort((a, b) => a.announcedAt.localeCompare(b.announcedAt) || a.id.localeCompare(b.id))
  const split = ordered.map((r) => ({ r, ...splitNotes(r.notes) }))
  const out = new Map<string, KnownIssue>()
  for (const [i, { r, issues }] of split.entries()) {
    for (const text of issues) {
      const id = issueId(gameId, text)
      if (out.has(id)) continue
      const issue: KnownIssue = { id, text, status: 'open', firstReleaseId: r.id }
      // Fixed by the first later release that mentions it among its fixes, unless that release lists it as known again.
      for (const later of split.slice(i + 1)) {
        if (later.issues.some((t) => sameIssue(t, text))) break
        if (later.rest.some((t) => sameIssue(t, text))) {
          issue.status = 'addressed'
          issue.addressedBy = later.r.id
          issue.addressedAt = later.r.announcedAt
          break
        }
      }
      out.set(id, issue)
    }
  }
  return [...out.values()]
}
