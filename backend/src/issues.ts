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

/** "[Fixed Tomorrow] …", "Fixed in the next update": a promise, so the issue is still open. */
const NOT_YET = /^(?:fixed|resolved|corrected)\s+(?:tomorrow|soon|in\s+(?:the|our|an?)\s+(?:next|upcoming|future))\b/i

/**
 * bug-302: a line under "Known issues" that opens by saying the thing is fixed is not an open issue ("Fixed the issue where …",
 * "[Fixed in Hotfix 1.1.8] …", "Fix: Fixed in 0.28"). Past tense only: "Fix Spazer 4 vegetation" and "Fix: Our team is looking into this" are still to do.
 */
export const saysFixed = (text: string) => {
  const t = text.replace(/^[^\p{L}\p{N}]+/u, '').replace(/^fix\s*:\s*/i, '')
  return (/^(?:fixed|resolved|corrected)\b/i.test(t) && PLAIN_FIX.test(t) && !NOT_YET.test(t)) || (BEEN_FIXED.test(t) && !UNSURE.test(t.replace(FAULT_TOLD, '$1')) && !LATER.test(t))
}

/** The same, said further in: "The stuck spot at the Cotton Fields has been fixed". */
const BEEN_FIXED = /\b(?:(?:has|have)\s+(?:now\s+|already\s+)?been|(?:is|are)\s+now)\s+(?:fixed|resolved|corrected)\b/i
/** "… has been fixed where players could …": what follows "where" tells the old fault, so its "if" and "will" are no doubt about the fix. */
const FAULT_TOLD = /(\bbeen\s+(?:fixed|resolved|corrected))(?:\s+in\s+[^.,;:]{1,40}?)?\s+(?:to\s+)?where\b.*$/i
/** Anywhere in the line, these still say it isn't over. */
const LATER = /\b(?:soon|yet|upcoming|however|next\s+(?:update|patch|hotfix|release|build)|future\s+(?:update|patch|hotfix|release|build)|we|we['’]\w+)\b/i
/** Any doubt, condition, promise, part or single platform in the line keeps it open: "once it has been fixed", "has been fixed on PC, console soon", "most have been fixed". */
const UNSURE =
  /\b(?:not|never|yet|once|until|when|if|unless|after|may|might|should|could have|hope\w*|believe|think|will|soon|next|upcoming|future|later|still|remain(?:s|ing)?|however|but|except|although|though|some|most|many|several|part(?:s|ly|ially)?|temporar\w+|mostly|almost|nearly|continuing|investigat\w+|working|monitor\w*|pc|steam|epic|xbox|switch|console)\b|n['’]t\b/i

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
