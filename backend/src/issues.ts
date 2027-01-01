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
const NOT_YET = /^(?:fixed|resolved|corrected)\W+(?:tomorrow|soon|internally|pending|awaiting|on\s+(?:pc|steam|epic|xbox|switch|ps4|playstation\s*4)\b|in\s+(?:the|our|an?)\s+(?:next|upcoming|future)|(?:in|on|with)\s+(?:(?:the|our|an?)\s+)?(?:\w+\s+)?(?:dev\w*|test|internal|staging|beta|preview)\b|(?:for|with|by)\s+(?:the|our|an?)\b)\b/i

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
  /\b(?:not|never|once|until|when|if|unless|after|may|might|should|could have|hope\w*|believe|think|will|soon|next|upcoming|future|later|still|remain(?:s|ing)?|none|nothing|few|neither|however|but|except|although|though|some|most|many|several|(?:one|two|three|half|\d+)\s+(?:out\s+)?of|part(?:s|ly|ially)?|temporar\w+|mostly|almost|nearly|continuing|investigat\w+|working|monitor\w*)\b|n['’]t\b/i
const ONE_PLATFORM = /\b(?:pc|steam|epic|xbox|switch|console|ps4|playstation\s*4)\b/i

const GOODBYE =
  /^(?:(?:once again|as always|and as always),?\s+(?:many\s+)?thank|(?:many\s+)?thank(?:s|\s+you)\b|see (?:you|ya)\b|(?:we )?(?:will )?speak (?:to you )?soon|cheers\s*[!.,]?$|(?:best|kind|warm)?\s*regards\b|sincerely\b|much love\b|all the best\b|take care\b|until next time\b|good ?night\b|good (?:hunting|luck)\b|happy (?:hunting|gaming|playing|driving|helldiving|trails)\b|enjoy\s*(?:!|the (?:update|new|game)\b)|(?:we )?hope you(?:'|’)?(?:ve| will| continue| all)?\b.*\benjoy|have an? (?:great|nice|good|wonderful|lovely|fun)\b|stay \w+(?: \w+)?[,!]$|that(?:'|’)?s (?:all\b.{0,12}\b(?:for (?:now|today)|folks|from us)|it!))/i
/** A goodbye that also names a fault stays, so no real issue is lost with it. */
const FAULT = /\b(?:crash\w*|freez\w*|stuck|missing|incorrect\w*|unable|workaround|pop-?up|(?:do|does|is|are|did)(?:n['’]t| not))\b/i

/** bug-302: a post's closing words, read as the last line of its "Known issues" list ("See you soon!"). */
export const isSignOff = (text: string) => GOODBYE.test(text.replace(/^[^\p{L}\p{N}]+/u, '')) && !FAULT.test(text)

/** bug-303: a bare marker under an issue ("Fixed!", "[Resolved]"), which says the line above it is done. */
const MARKER = /^[^\p{L}\p{N}]*(?:now\s+|already\s+)?(?:fixed|resolved|corrected|addressed|solved)[^\p{L}\p{N}]*$/iu
/** What a player does meanwhile, which belongs to the issue above it: "As a workaround, …", "Restarting the game solves the issue." */
const WORKAROUND = /^(?:(?:as\s+)?a\s+)?(?:temporary\s+)?workaround\b|\b(?:solves?|fix(?:es)?|resolves?)\s+(?:the|this)\s+(?:issue|problem|bug)\b/i

const JOINER = new Set(['of', 'and', 'the', 'a', 'in', 'on', 'for', 'to', 'at', '&', '-', '–', '+', '/', '|'])
const PLATFORM_CELL = /^(?:(?:xsx|xss|xbox(?: series)?(?: x\|?s?)?|xbox one|windows store|ps[45](?: pro)?|playstation(?: ?[45])?|pc|steam|epic|switch(?: 2)?|mac|console|consoles|all(?: pc)? platforms)(?:\s*[,/&|]\s*|\s+and\s+|$))+$/i
/** A short line with any of these tells a fault, so it is an issue however much it looks like a name ("Missing VO", "Crash on First Load"). */
const TELLS =
  /\b(?:crash\w*|freez\w*|frozen|stuck|missing|incorrect\w*|wrong|invisible|disabled|broken|lower|low|slow\w*|lag\w*|stutter\w*|drop(?:s|ped)?|reduced|performance|issues?|bugs?|errors?|problems?|glitch\w*|desync\w*|fail\w*|loss|lost|no|not|never|unable|cannot|can['’]?t|(?:do|does|is|are|did|has|have)n['’]t|misplaced|misaligned|misspell\w*|overlap\w*|doubled?|duplicat\w*|placeholder\w*|flicker\w*|clipping|collision|blocker|disconnect\w*|rubber\w*|exploit\w*|leaks?|ghost\w*|black|blurry|corrupt\w*|inconsistent\w*|unresponsive|delay\w*|infinite|softlock\w*|sluggish|stops?|under construction|tear(?:s|ing)|hangs?|hanging|jitter\w*|deleted|erased|loading\s+(?:times?|screens?)|spikes?|latency|unplayable|blank|unreadable|garbled|cut ?off|pop-?in|shak(?:es|ing|y)|drift(?:s|ing)?|spam|inaudible|muted|silent|overheat\w*|mismatch\w*|resets|locked|unavailable|inaccessible|invalid|vanish\w*|disappear\w*|popping|cutting out|out of sync|inverted|soft locks?|progression reset)\b/i
/** A name, not a sentence: at most three words that are all capitalised ("Report an Issue" tells nothing, "Discord", "Ship Resources", "Blood Tear Bastion"). */
const isName = (t: string) => {
  const words = t.split(/\s+/).filter((w) => /[\p{L}\p{N}]/u.test(w) && !JOINER.has(w.toLowerCase()))
  if (words.length === 1) return !/^(?:crash\w*|stutter\w*|lag|desync\w*|flicker\w*|freez\w*)\b/i.test(words[0]!)
  return words.length <= 3 && !TELLS.test(t) && !/[.,]$/.test(t) && words.every((w) => /^[^\p{L}\p{N}]*[\p{Lu}\p{N}]/u.test(w))
}
const LEAD_IN = /[^.]\s*:$/
const LEADS = /\b(?:following|below|above|known issues|here(?:['’]s|\s+are|\s+is)|these(?: issues)?|aware of|working on|recently spotted|workarounds?|please|use it to|future updates)\b/i
/** A lead-in that is itself the problem ("Some players have encountered difficulties in advancing …:") stays. */
const LEAD_FAULT = /\b(?:unable|crash\w*|stuck|freez\w*|difficult\w*|incorrect\w*|invalid|correctly|temporarily|lose|lost|caused)\b/i
const PAGE_WORDS = /^(?:\[?[\w' ]*\bknown (?:issues|bugs)\]?:?|faq|q ?& ?a|report (?:an? )?(?:issue|bug|problem)s?|need help\??|please note:?|official (?:discord|reddit|twitter|facebook)|issues under investigation|(?:console|server|client|platform)[- ](?:specific|side) issues|controller support)$/i
const SIGNED = /^(?:[-–—~/<]{0,2}\s*)?(?:(?:your|the)\s+)?(?:[\p{Lu}\d][\w'’]*\s+){0,4}team\b(?:\s+[\p{Lu}\d][\w'’]*){0,3}\W*$|^(?:\/\/|~|<3)|^with love\b/iu
/** "your Megagons", and the ask to report more. */
const ASIDE = /^your \p{Lu}[\p{L}'’]+\W*$|^(?:as always,?\s+)?please let us know if you\b|\bremember to tag us on\b/iu
/** The post's own advertising. Never a line that tells a fault ("Joining during the Steam Free Weekend fails for some PS5 players", "Play again is greyed out now!"). */
const ADVERT = /^play\b.{3,}\bnow\s*!|\bsteam free weekend\b|\b(?:swing by|tune in to|join|watch) (?:the|our) live ?stream\b/iu
const ADVERT_FAULT = /\bgr[ae]y(?:ed)?\b|\bwon['’]?t\b|\bhangs?\b|\bfails?\b|\bdoes nothing\b|\bunavailable\b|\bkick(?:s|ed)\b/i
/** "Twitter - Facebook - Instagram": only site names and dividers, with a short label in front at most ("ODS Team: …"). */
const LINK_ROW = /^(?:[^:]{1,25}:\s*)?(?:(?:twitter|x|facebook|instagram|tiktok|discord|youtube|twitch|reddit|bluesky|steam|threads|website)\b(?:[^\p{L}\p{N}.]|\band\b)*){3,}$/iu
const SPEC = /^(?:(?:memory|storage)\s*:\s*\d|network\s*:\s*broadband|directx\s*:\s*version)/i

/** bug-303: a line in the list that is not a problem: a heading, a link's name, a divider, a table cell, the studio's signature or the words that open the list. */
export const isNotAnIssue = (text: string) => {
  const t = text.trim().replace(/^[^\p{L}\p{N}<~/[]+/u, '').trim()
  if (!/\p{L}{2}/u.test(t) || /^\S+@\S+\.\w+$/.test(t)) return true
  if (MARKER.test(t)) return false
  if (PLATFORM_CELL.test(t) || PAGE_WORDS.test(t.replace(/^\[|\]$/g, '')) || SIGNED.test(t) || ASIDE.test(t) || (ADVERT.test(t) && !TELLS.test(t.replace(/\bcan['’]?t wait\b/gi, '')) && !ADVERT_FAULT.test(t)) || LINK_ROW.test(t) || SPEC.test(t) || isName(t)) return true
  return LEAD_IN.test(t) && LEADS.test(t) && !LEAD_FAULT.test(t)
}

/** A heading for a list of changes: "Character Specific Adjustments", "CHANGES AND BUG FIXES", "Performance improvements". */
const isChangeTitle = (text: string) => {
  const t = text.trim().replace(/^[^\p{L}\p{N}]+|[\s:]+$/gu, '')
  return t.split(/\s+/).length <= 6 && !/[.!?]$/.test(text.trim()) && /^[\p{Lu}]/u.test(t) && !/\bknown\b|\b(?:upcoming|future|planned|next|no|missing)\b/i.test(t) && /\b(?:adjustments|changes|(?:bug ?)?fixes|improvements|optimi[sz]ations)$/i.test(t) && !/^(?:fix|improve)\b/i.test(t)
}
const OWN_HEADING = /^(?:added|changed|fixed|resolved|removed|improved)$/i
const CHANGE = /\b(?:fix(?:e[sd])?|resolved|corrected|added|adds|updated|reduced|increased|decreased|lowered|raised|removed|replaced|improved|optimi[sz]ed|adjusted|changed|reworked|no longer|new|now|can now)\b/i
/** At least half the lines after a heading, up to the next "Known issues", say that something changed. */
const mostlyChanges = (after: string[]) => {
  const end = after.findIndex((t) => SECTION.test(t) && isNotAnIssue(t))
  const lines = (end < 0 ? after : after.slice(0, end)).filter((t) => !isNotAnIssue(t) && !isSignOff(t))
  return lines.length > 0 && lines.filter((t) => CHANGE.test(t)).length * 2 >= lines.length
}

/**
 * bug-303: a heading inside the list that starts a list of changes, so what follows is done: "Character Specific Adjustments",
 * "CHANGES AND BUG FIXES", "Changelog 0.16.55045", "Fixed:". bug-322: "Performance improvements" does so only when what follows reads like changes.
 */
const startsChanges = (lines: string[], n: number) => {
  const text = lines[n]!
  const t = text.trim().replace(/^[^\p{L}\p{N}]+|[\s:]+$/gu, '')
  const after = lines.slice(n + 1)
  if (/^(?:change ?log|patch ?notes)\b/i.test(t) && t.split(/\s+/).length <= 5) return true
  if (OWN_HEADING.test(t)) {
    if (/[!.)\]]\s*$/.test(text)) return false
    // "Fixed:" and a list, "Fixed" beside "Added" or "Changed", or one "Fixed" with several lines under it: a heading. Otherwise it may mark the line above (see isMarker).
    const others = lines.map((l) => l.trim().replace(/:$/, '').toLowerCase()).filter((l) => OWN_HEADING.test(l))
    return (/:\s*$/.test(text) && after.length > 0) || others.some((o) => o !== t.toLowerCase()) || (others.length === 1 && after.filter((l) => !isNotAnIssue(l)).length > 1 && !isNotAnIssue(after[0]!))
  }
  if (/^(?:so,? )?what['’]?s new\b/i.test(t) || /^new\b.{3,60}\bnow (?:live|available|out)\W*$/i.test(text.trim())) return true
  return isChangeTitle(text) && mostlyChanges(after)
}

/** "Fixed!" and "[Resolved]" always mark the line above. A bare "Resolved" does only in a table, beside another cell, or when the list repeats it: a lone word may be a heading (bug-322). */
const isMarker = (lines: string[], n: number) => {
  const text = lines[n]!
  if (!MARKER.test(text) || /:\s*$/.test(text)) return false
  if (/[!.)\]✓✔✅]\s*$/u.test(text) || /^[^\p{L}\p{N}]*[[(✓✔✅]/u.test(text)) return true
  return lines.filter((l) => MARKER.test(l)).length > 1 || [lines[n - 1], lines[n + 1]].some((l) => l !== undefined && isNotAnIssue(l))
}

/** Known-issue lines in notes, and the other (non known-issue) lines that can fix them. PC-only lines are ignored. */
export const splitNotes = (notes: NoteSection[]) => {
  const issues: string[] = []
  const rest: string[] = []
  /** bug-303: issues the same notes mark as fixed on the next line. */
  const fixedHere = new Set<string>()
  for (const s of notes) {
    const inSection = SECTION.test(s.title)
    const done = DONE_SECTION.test(s.title)
    const items = s.items.filter((i) => !i.pcOnly)
    const lines = items.map((i) => i.text.replace(LINE, '').trim())
    let changes = false
    let above: string[] = []
    for (const [n, i] of items.entries()) {
      const text = lines[n]!
      const labelled = LINE.test(i.text)
      if (!inSection && !labelled) {
        if (!isNotAnIssue(i.text)) rest.push(i.text)
        continue
      }
      if (done) continue
      if (inSection && !labelled) {
        if (SECTION.test(text) && isNotAnIssue(text)) changes = false
        else if (startsChanges(lines, n)) {
          changes = true
          continue
        }
        if (changes) {
          rest.push(i.text)
          continue
        }
      }
      // "… if the team is inside a Sanctuary. Fixed!": the marker at the end of the issue's own line.
      const own = /^(.{12,}[.!?)])\s*[[(]?(?:fixed|resolved)[\])]?\s*!*$/i.exec(text)?.[1]
      if (own && !isNotAnIssue(own)) {
        issues.push(own)
        fixedHere.add(own)
        above = []
      } else if (isMarker(lines, n)) {
        // The issue just above, past its workaround.
        for (let n = above.length - 1; n >= 0; n--) {
          fixedHere.add(above[n]!)
          if (!WORKAROUND.test(above[n]!)) break
        }
        above = []
      } else if (!MARKER.test(text) && !saysFixed(text) && !isSignOff(text) && !isNotAnIssue(text) && !isChangeTitle(text)) {
        issues.push(text)
        above.push(text)
      }
    }
  }
  return { issues, rest, fixedHere }
}

/** Oldest release first. An issue still listed as known in a later release stays open. */
export const issuesOf = (gameId: string, releases: { id: string; announcedAt: string; notes: NoteSection[] }[]): KnownIssue[] => {
  const ordered = [...releases].sort((a, b) => a.announcedAt.localeCompare(b.announcedAt) || a.id.localeCompare(b.id))
  const split = ordered.map((r) => ({ r, ...splitNotes(r.notes) }))
  const out = new Map<string, KnownIssue>()
  for (const [i, { r, issues, fixedHere }] of split.entries()) {
    for (const text of issues) {
      const id = issueId(gameId, text)
      if (out.has(id)) continue
      const issue: KnownIssue = { id, text, status: 'open', firstReleaseId: r.id }
      if (fixedHere.has(text)) {
        out.set(id, { ...issue, status: 'addressed', addressedBy: r.id, addressedAt: r.announcedAt })
        continue
      }
      // Fixed by a later release that marks it or mentions it among its fixes. One that lists it as known again keeps it open, or opens it again;
      // after that only the studio's own marker on the same line closes it (bug-303), since a near match is too loose over many releases.
      let again = false
      for (const later of split.slice(i + 1)) {
        const listed = later.issues.filter((t) => sameIssue(t, text))
        const marked = listed.some((t) => later.fixedHere.has(t) && issueId(gameId, t) === id)
        if (marked || (!again && !listed.length && issue.status === 'open' && later.rest.some((t) => sameIssue(t, text)))) {
          issue.status = 'addressed'
          issue.addressedBy = later.r.id
          issue.addressedAt = later.r.announcedAt
        } else if (listed.length) {
          again = true
        }
        if (issue.status === 'addressed') break
      }
      out.set(id, issue)
    }
  }
  return [...out.values()]
}
