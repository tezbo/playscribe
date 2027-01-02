// "Since you last looked" (roadmap item 6, catch-up): a short summary of one release, derived from its notes at read time,
// so the app can tell a returning player what they missed without opening every update. Counts cover lines a PS5 player
// can use (PC-only lines and notes to the player, bug-313, are left out). `topNew` (at most 3 lines) appears only when the headings are clean: the lines
// sit under a heading that names new content, so they are really new, and each is short enough to read at a glance.
// No download size: too few releases carry one.
import { readFileSync } from 'node:fs'
import { categoryOf } from './ingest/notes.ts'
import { CREATOR_GROUP } from './ingest/creator-groups.ts'
import type { NoteCategory, NoteSection } from './types.ts'

export interface Digest {
  new: number
  fixed: number
  balance: number
  other: number
  /** Lines that name PS5 (or PS5 Pro) specifically. */
  ps5: number
  /** Up to 3 new lines, present only when the headings are clean. */
  topNew?: string[]
}

const MAX_LINE = 120
const TOP = 3

export const digestOf = (notes: NoteSection[]): Digest => {
  const d: Digest = { new: 0, fixed: 0, balance: 0, other: 0, ps5: 0 }
  const headed: string[] = []
  for (const s of notes) {
    const byHeading = categoryOf(s.title) === 'new'
    for (const i of s.items) {
      if (i.pcOnly || i.note) continue
      const c: NoteCategory = i.category ?? 'other'
      d[c]++
      if (i.platforms?.includes('ps5') || i.ps5ProOnly) d.ps5++
      if (byHeading && c === 'new' && !i.spoiler && i.text.length <= MAX_LINE && !/^(this|these|the following|below)\b/i.test(i.text)) headed.push(i.text)
    }
  }
  // Clean means the new lines came from named headings and most "new" lines did: otherwise the picks could be fixes in disguise.
  if (headed.length >= 1 && headed.length >= d.new * 0.6) d.topNew = headed.slice(0, TOP)
  return d
}

// A release's headline and key changes, quoted from its own official notes (the Feed has sent neither until now, so the app fell back to
// "Fixes and tuning" for every update with notes). Order of preference for the headline: (1) the post's own subtitle when its title has one
// ("Update 7.2: The Decimation"), (2) words quoted from the most significant official item, (3) none, and the app shows no subtitle.
// Nothing is written by us: a line is cut at a word boundary, with an ellipsis only when cut.
const HEADLINE_MAX = 100
const KEY_MAX = 3
const LEAD = /^(this|these|the following|below|please|we |we'|we’|today|the game has been|hi\b|hello|hey\b|greetings|welcome|thank|thanks|dear|note\b|notes?:|patch notes?\b|known issues?\b|read more|see |click|for more|full (patch )?notes|\[?update\b|version\b|v?\d+(\.\d+)+\b)/i
const SHOP = /\b(bundle|skin|outfit|costume|cosmetic|emote|spray|nameplate|store|shop|price|purchase|\$\d)\b/i
// bug-116: a trophy, achievement or challenge line is a checklist for completionists, never what changed ("Ivaldi's Heir: Fully upgrade a
// Divine Gear" led Valhalla 1.8.0 over New Game+). A group whose title says so never leads or lists (a fix to an achievement stays a fix).
const ACHIEVEMENT = /\b(achievements?|trophies|platinum|gamerscore)\b/i
// Not a checklist: a group of fixes to achievements, a car-class trophy ("964 Trophy", "MX-5 Trophy") or a store item ("Trophy Lodge UI") keeps its place.
const ACHIEVEMENT_FIXES = /\b(fix(?:es|ed)?|tweaks?|corrected|bugs?)\b/i
const achievementGroup = (title: string) => ACHIEVEMENT.test(title) && !ACHIEVEMENT_FIXES.test(title)
const noteWords = (t: string) => t.split(/\s+/).filter((w) => /[a-z]/i.test(w)).length

// bug-102: lines that describe the post, not a change ("EA SPORTS FC 27 version 1.2.1 is now live and includes the updates below", a
// question asking for feedback, "Stay tuned…"), and a bare group label ("General, Audio, and Visual") never lead or list.
const NOT_A_CHANGE = /:\s*$|\b(?:this|the) (?:update|patch|hotfix) (?:also )?includes\b|\?(\s|$)|^an? (huge|big|massive|special) thanks?\b|\bis (now )?(live|available|out)\b.*\b(includes?|below|following)\b|\bincludes? the (updates?|changes|following|fixes)\b|^stay tuned\b|^here (are|is)\b|^that[’']?s (all|it)\b|\bplease check in-game\b|^pre-?(download|load)\b|\blet us know\b|\bit only takes\b|\b(survey|feedback form)\b|^[\u00b9\u00b2\u00b3\u2070-\u2079*†‡]|\b\d+(\.\d+)?\s?[GM]B\b/i
// bug-144 (Blue Prince led three updates with "Blue Prince is Out Now"): a store or launch banner is not a change. A short whole line that
// only says something is out, live or here ("Our latest Hotfix 1.1.2 is now live!"), or that the game is available on a list of platforms.
const LAUNCH_BANNER = /^(?:[^.!?:]|(?<=\d)\.(?=\d)){1,70}\b(?:is|are)\s+(?:now\s+)?(?:out(?:\s+now)?|live|here|available(?:\s+now)?)\s*[.!]*$|\b(?:is|are)\s+(?:now\s+)?(?:available|out)\s+on\b[^.]*\b(?:steam|ps4|ps5|xbox|pc|switch)\b/i
// Only an uncategorised line (category other) that opens with no change verb and has no when/if clause is read as a banner: "Window mode is now
// available" (a new feature) and "Fix crash on startup when no audio devices are available" are real lines (Quinn, #990).
const CHANGE_START = /^(?:fix|add|improv|remov|chang|updat|resolv|adjust|increas|reduc|enabl|disabl|correct|rework|introduc|new\b|implement|restor|prevent|made|make|tweak|optimi[sz])/i
const CONDITION = /\b(?:when|if|while|whenever|unless|after|before|where|once)\b/i
export const isLaunchBanner = (t: string, c: NoteCategory) => c === 'other' && LAUNCH_BANNER.test(t) && !CHANGE_START.test(t) && !CONDITION.test(t)
const LABEL = /^[A-Z0-9][\w'’&/-]*(?:,?\s+(?:and|&|[A-Z0-9][\w'’&/-]*))*$/
/** A line fit to lead a page: a real sentence of a few words, not a greeting, a pointer to other text or a bare version. */
// A line of capitalised words and no sentence ("Multiplayer Balance – Nik Skandaro", "Parts and Abilities Fixes") is a sub-heading that slipped in as a line, never a change.
const SMALL = /^(?:and|or|of|the|for|to|in|on|a|an|with|&|[–—-])$/i
const headingLike = (t: string) => !/^(?:available|version)\b/i.test(t) && !/[.!?,;]$/.test(t) && !/^(?:fix|add|improv|remov|chang|updat|resolv|adjust|increas|reduc|enabl|disabl|correct|rework|introduc)/i.test(t) && !/\b(?:is|are|was|were|has|have|can|will|now|no longer)\b/i.test(t) && t.split(/\s+/).every((w) => SMALL.test(w) || /^[A-Z0-9“"‘'(]/.test(w))
export const usable = (t: string) => !headingLike(t) && t.length >= 12 && noteWords(t) >= 4 && !LEAD.test(t) && !/^https?:/i.test(t) && !/[|]{2}|…$/.test(t) && !NOT_A_CHANGE.test(t) && !LABEL.test(t)
// bug-102: a line about menus, tabs, columns or other interface housekeeping is rarely what changed for a player ("Added the wage column
// to the Contract Renewal tab" led FC 27's Update 1.3.0 over its dribbling and shooting changes), so it leads only when nothing else fits.
// A code identifier (onNeighborChanged, minecraft:swing_sounds) marks a line for creators, not players (bug-102, Minecraft 26.60).
const CODE = /\b[a-z]+[A-Z][A-Za-z]*\b|\b[a-z]+:[a-z_]+\b|\b[a-z]+_[a-z_]+\b/
const INTERFACE = /\b(tabs?|columns?|menus?|pop-?ups?|buttons?|icons?|tooltips?|UI|user interface|typos?|text strings?|labels?|fonts?|localis\w*|localiz\w*|translations?|scrollbars?)\b/i

/** The text before its last bracket when that bracket was never closed ("Added a boss (Daedalus -" gives "Added a boss"). */
const withoutOpenBracket = (t: string) => {
  const stack: number[] = []
  for (let i = 0; i < t.length; i++) {
    const c = t[i]!
    if (c === '(' || c === '[' || c === '{') stack.push(i)
    else if (c === ')' || c === ']' || c === '}') stack.pop()
  }
  return stack.length ? t.slice(0, stack[0]).replace(/[\s.:;,\-\u2013\u2014]+$/, '') : t
}

// bug-215: a cut never ends inside a bracket ("(Daedalus -…" on Hades II's page).
export const cutAtWord = (text: string, max = HEADLINE_MAX) => {
  const t = text.replace(/\s+/g, ' ').trim().replace(/[.:;,\s]+$/, '')
  if (t.length <= max) return t
  const cut = withoutOpenBracket(t.slice(0, max).replace(/\s+\S*$/, '')).replace(/[.:;,\s]+$/, '')
  return `${cut}…`
}

/** The subtitle of a post title: what follows a version label and a separator ("Update 1.4 - Deep Dive" gives "Deep Dive"). */
export const titleSubtitle = (displayName: string) => {
  const m = displayName.match(/^(?:.*?\b(?:update|patch|hotfix|version|v)\s*v?\d[\w.]*|v?\d[\w.]*)\s*(?:[:\u2013\u2014|]|\s-\s)\s*(.{4,})$/i)
  const sub = m?.[1]?.trim()
  return sub && noteWords(sub) >= 1 && !/^(update|patch|notes?|hotfix|release)\b/i.test(sub) ? sub : null
}

// bug-176: a line that is a tuning figure ("x1 animation speed when speed stat is 76.4", "10 => 14") is a balance change whatever its verb, so it leads after any named feature.
const TUNING = /\bx\d+(?:\.\d+)?\b|\b\d+(?:\.\d+)?\s*(?:→|=>|->)\s*x?\d|\bstat is \d/i

/** A short name: one to four words, no sentence marks, not shouted in capitals, not a bare list of kinds. */
const FEATURE_NAME = /^(?=.*[a-z])[A-Z0-9][\w'’+&-]*(?:\s+[\w'’+&-]+){0,3}$/

const GENERIC_SECTION = /^(?:changes|patch notes|new|improvements?(?:\/additions)?|additions?(?:\/improvements)?|performance|bug ?fixes|what['’]?s new|new (?:features?|content|additions?)|features?|content|additions?|improvements?|updates?|general|highlights?|enhancements?|overview|summary|release notes)$/i

const pickLines = (notes: NoteSection[], displayName = ''): { subtitle: string | null; keys: string[] } => {
  const rank: Record<string, number> = { new: 0, balance: 1, fixed: 2, other: 3 }
  const picks: { text: string; r: number; order: number; balance?: boolean }[] = []
  let order = 0
  const standIns: { text: string; r: number; order: number }[] = []
  for (const s of notes) {
    if (s.title === CREATOR_GROUP || achievementGroup(s.title)) continue
    const heading = categoryOf(s.title)
    const picksBefore = picks.length
    for (const i of s.items) {
      order++
      if (i.pcOnly || i.spoiler || i.note) continue
      // A leftover list marker or emoji from the post's own formatting is not part of the sentence.
      let t = i.text.replace(/\s+/g, ' ').replace(/^[\s\-\u2013\u2014\u2022*\u25cf\u25aa\u27a4>]+/, '').replace(/\s*[(\[][A-Z][A-Z0-9]{1,9}-\d{2,8}(?:[,\s]+[A-Z][A-Z0-9]{1,9}-\d{2,8})*[)\]]\.?\s*$/, '').trim()
      // bug-144: a long line is quoted by its first full sentence ("Fixed a softlock that could occur … on a door."), never dropped whole: Blue Prince
      // Hotfix 1.7.2 had one real fix of 320 characters and so no headline.
      // It leads only when no whole line fits (r + 10), so no existing headline moves for it.
      let longLine = 0
      if (t.length > 220) {
        const first = /^(.{20,220}?[.!])(?:\s|$)/.exec(t)
        if (!first) continue
        t = first[1]!
        longLine = 10
      }
      if (!usable(t) || isLaunchBanner(t, i.category ?? 'other')) continue
      const c: NoteCategory = i.category ?? 'other'
      // A "new" line under a heading that says new content is the strongest; fixes lead only when nothing else is usable.
      // A line that fits whole beats one that would be cut mid-sentence.
      // A shop item (a bundle, a skin) is rarely what changed for a player, so it leads only when nothing else is usable.
      // An interface line leads only after every gameplay line of any kind (bug-102).
      const r = (c === 'other' && heading === 'new' ? 0 : rank[c] ?? 3) + (t.length > HEADLINE_MAX ? 0.5 : 0) + (SHOP.test(t) ? 2 : 0) + (INTERFACE.test(t) || CODE.test(t) ? 4 : 0) + longLine
      picks.push({ text: t, r, order, balance: c === 'balance' })
    }
    // bug-176: a named new-feature section none of whose lines can lead (long paragraphs cut to a first sentence, interface or shop words; Valhalla
    // 1.8.0's "New Game+") is remembered by its own title, the studio's word. It is used only when the line that would lead is a tuning figure
    // ("x1 animation speed when speed stat is 76.4"): a named feature beats a tuning number, and nothing else changes. Generic or shouted
    // titles ("Changes", "Improvements/Additions", "PERFORMANCE | SERVER IMPROVEMENTS") name nothing, and a sentence is not a name.
    const title = s.title.trim()
    if (!picks.slice(picksBefore).some((p) => p.r < 1) && heading === 'new' && s.items.length > 0 && !GENERIC_SECTION.test(title) && !/\b(?:features?|content|changes|additions?|improvements?|updates?|updated|fixes)$/i.test(title) && FEATURE_NAME.test(title)) standIns.push({ text: title, r: 0.9, order: ++order })
  }
  picks.sort((a, b) => a.r - b.r || a.order - b.order)
  // bug-313: the same when a balance figure leads ("Skills that grant Evasion now correctly grant 4.2 per point instead of 4.17").
  if (standIns.length && picks[0] && (TUNING.test(picks[0].text) || (picks[0].balance && /\d/.test(picks[0].text)))) picks.unshift(standIns[0]!)
  const seen = new Set<string>()
  const keys: string[] = []
  for (const p of picks) {
    // bug-097: a closing full stop or spacing doesn't make a different line (Towerborne Update 9 led with "…all attacks" twice).
    const k = p.text.toLowerCase().replace(/[\s.!…;:,]+$/, '').slice(0, 40)
    if (seen.has(k)) continue
    seen.add(k)
    keys.push(cutAtWord(p.text, 140))
    if (keys.length === KEY_MAX + 1) break
  }
  return { subtitle: titleSubtitle(displayName), keys }
}

/**
 * The lead line of a post the way headlines were quoted before bug-215: the post's subtitle, else the most significant official line, with
 * the next lines as key changes. It is no longer what the feed publishes as a headline (see headlinesOf); the line choice still decides which
 * lines come first, so its tests stay on it.
 */
export const quotedLinesOf = (notes: NoteSection[], displayName = ''): { headline?: string; keyChanges?: string[] } => {
  const { subtitle, keys } = pickLines(notes, displayName)
  const headline = subtitle ? cutAtWord(subtitle) : keys[0] ? cutAtWord(keys[0]) : undefined
  // bug-097: a headline quoted from the first key change is not repeated as What's new bullet 1 (Minecraft 26.60 showed "Added
  // custom sounds for Ice block" as the subtitle and again as the first bullet); the key changes start at the next line.
  const shown = subtitle ? keys.slice(0, KEY_MAX) : keys.slice(1, KEY_MAX + 1)
  return { ...(headline ? { headline } : {}), ...(shown.length ? { keyChanges: shown } : {}) }
}

/**
 * bug-215 (Jun, beta 4 and beta 8): a headline is only ever the post's own summary, the subtitle in its title ("Update 7.2: The
 * Decimation"). A line from the middle of a list is not a summary ("Reduced likelihood of Coglings targeting off-screen enemies" led
 * Silksong's page, Blue Prince Hotfix 1.7.1 led with a Mac cursor fix), so a post with no subtitle has no headline and the app shows no
 * second line. Its best lines are still the key changes, from the first.
 */
export const headlinesOf = (notes: NoteSection[], displayName = ''): { headline?: string; keyChanges?: string[] } => {
  const { subtitle, keys } = pickLines(notes, displayName)
  const shown = keys.slice(0, KEY_MAX)
  const headline = subtitle ? cutAtWord(subtitle) : countLine(digestOf(notes))
  return { ...(headline ? { headline } : {}), ...(shown.length ? { keyChanges: shown } : {}) }
}

// bug-215 (Nadia, 24 Dec; wording Ezra's, signed by Iris, design/0.8-copy/ezra-finals-24dec.md): with no subtitle the second line is a count of
// the update's own changes, the same counts the break page uses. A count, not a summary: digits, no adjectives, no size words, never a zero.
// Kinds in order: new things, balance changes, fixes, other changes; commas with "and" before the last kind; "other changes" read as
// "changes" when it is the only kind.
const COUNT_WORDS: { key: 'new' | 'balance' | 'fixed' | 'other'; one: string; many: string }[] = [
  { key: 'new', one: 'new thing', many: 'new things' },
  { key: 'balance', one: 'balance change', many: 'balance changes' },
  { key: 'fixed', one: 'fix', many: 'fixes' },
  { key: 'other', one: 'other change', many: 'other changes' },
]
export const countLine = (d: Pick<Digest, 'new' | 'balance' | 'fixed' | 'other'>): string | undefined => {
  const kinds = COUNT_WORDS.filter((w) => d[w.key] > 0)
  if (!kinds.length) return undefined
  const parts = kinds.map((w) => {
    const n = d[w.key]
    // "other" alone is just "changes".
    const word = kinds.length === 1 && w.key === 'other' ? (n === 1 ? 'change' : 'changes') : n === 1 ? w.one : w.many
    return `${n} ${word}`
  })
  return parts.length === 1 ? parts[0] : `${parts.slice(0, -1).join(', ')} and ${parts[parts.length - 1]}`
}

export const isVersionEcho = (headline: string): boolean => /^(version|update|patch|hotfix)\s*v?\d[\d.]*$/i.test(headline.trim())

// Releases the app bundles with a hand-written headline (the demo games): the feed leaves them alone, because the app lets the feed's value win.
let handWritten: Set<string> | undefined
export const handWrittenHeadlines = (): Set<string> => {
  if (handWritten) return handWritten
  try {
    const rows = JSON.parse(readFileSync(new URL('../../ios/Playscribe/Resources/Data/releases.json', import.meta.url), 'utf8')) as { id: string; headline?: string }[]
    // A bundled headline that only repeats the update's own name ("Version 1.0.21.23831", Wukong) is no summary (bug-215): the feed sends the
    // count line for that release instead, and the app lets the feed's value win.
    handWritten = new Set(rows.filter((r) => r.headline && !isVersionEcho(r.headline)).map((r) => r.id))
  } catch {
    handWritten = new Set()
  }
  return handWritten
}
