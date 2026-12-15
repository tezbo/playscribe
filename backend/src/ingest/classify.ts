import type { KindBasis, NoteSection, PlatformStatus, ReleaseKind } from '../types.ts'

// Release naming and kinds, per docs/ps5-patch-data.md. The studio's own label always wins;
// anything else is inferred and marked so it can be audited.

// A number followed by a slash or AM/PM is a date or time ("Latest Update 5/14", "Update 5PM PT"), not a version.
const VERSION = /\b(?:update|patch|hotfix|version|ver\.?|v)\s*#?\s*(\d+(?:\.\d+){0,3}[a-z]?)\b(?!\s*\/|\s*[ap]\.?m\b)/i
const BARE_VERSION = /\b(\d+\.\d+(?:\.\d+){0,2}[a-z]?)\b/

export interface Naming {
  displayName: string
  /** Groups posts about the same release: the studio's version, else the label plus the day. */
  versionKey: string
  studioKind: ReleaseKind | null
}

export const studioKindOf = (title: string): ReleaseKind | null => {
  const t = title.replace(/\bpatch\s*notes?\b/gi, ' ').replace(/\brelease\s*notes?\b/gi, ' ')
  if (/\bday[\s-]*(one|1|zero|0)\b/i.test(t)) return 'dayOne'
  if (/\bhot\s*-?fix(es)?\b/i.test(t)) return 'hotfix'
  if (/\b(update|expansion|dlc|season)\b/i.test(t)) return 'major'
  if (/\bpatch\b/i.test(t)) return 'patch'
  // "Wukong 1.0.8.14860 Patch Notes": the studio publishes it as patch notes for a numbered build.
  if (/\bpatch\s*notes?\b/i.test(title) && BARE_VERSION.test(title)) return 'patch'
  return null
}

/**
 * A Steam post whose own "BUILD NUMBER: 12.1.247768" or "CHANGELOG - BUILD: 12.1.247768" line repeats the number its title is made of
 * names a PC build, not an update a PS5 player knows by that number (bug-056). Returns that number, else null. Only an exact match
 * with the title's version counts: "Version:" lines and differing build lines leave the studio's title alone.
 */
export const pcBuildTitle = (title: string, body: string): boolean => {
  const v = (title.match(VERSION) ?? title.match(BARE_VERSION))?.[1]
  if (!v || !/^\d+(?:\.\d+){2,3}$/.test(v)) return false
  const re = /\bbuild(?:\s*(?:number|no\.?|id))?\s*[:#]\s*v?(\d+(?:\.\d+){2,3})\b/gi
  for (const m of body.matchAll(re)) if (m[1] === v) return true
  return false
}

const LABEL: Record<ReleaseKind, string> = { dayOne: 'Day one patch', hotfix: 'Hotfix', patch: 'Patch', major: 'Update', silent: 'Update' }

// data-hades-balatro: "Post-Launch Patch 2 - Hotfix 5" is a hotfix of Patch 2, not Patch 2 again. Named by its first number it shared Patch 2's version key,
// so Hades II's three Steam hotfixes (3 Jun, 10 Jun and 28 Jul 2026) joined Patch 2 and the game's newest update still read 14 Apr. A numbered patch or
// update followed by its own numbered hotfix keeps both numbers: "Patch 2 Hotfix 5", key "2-hotfix-5".
const PATCH_HOTFIX = /\b(patch|update)\s+(\d+(?:\.\d+)*)\s*[-\u2013\u2014:,|]\s*hot\s*-?fix(?:es)?\s*#?(\d+)\b/i

export const nameRelease = (title: string, publishedAt: string): Naming => {
  const studioKind = studioKindOf(title)
  const ph = PATCH_HOTFIX.exec(title)
  if (ph) return { displayName: `${ph[1]![0]!.toUpperCase()}${ph[1]!.slice(1).toLowerCase()} ${ph[2]} Hotfix ${ph[3]}`, versionKey: `${ph[2]}-hotfix-${ph[3]}`, studioKind: 'hotfix' }
  const m = title.match(VERSION) ?? title.match(BARE_VERSION)
  const version = m?.[1]
  // "Update 1.1", "Patch 1.04", "Hotfix 1.1.2": keep the studio's word for it when it gave one.
  const word = title.match(/\b(day[\s-]*one patch|hot\s*-?fix|update|patch|expansion)\b/i)?.[1]
  const label = word ? word.replace(/\s+/g, ' ').replace(/^./, (c) => c.toUpperCase()).replace(/^Hot ?-?fix$/i, 'Hotfix') : LABEL[studioKind ?? 'major']
  const displayName = version ? `${label} ${version}` : studioKind === 'dayOne' ? 'Day one patch' : title.trim().slice(0, 80)
  const versionKey = version ? version.toLowerCase() : `${(studioKind ?? 'post').toLowerCase()}-${publishedAt.slice(0, 10)}`
  return { displayName, versionKey, studioKind }
}

const ADDS = /^(add|added|adds|new|introduc|now (you|players) can|you can now)/i
const NEW_SECTION = /new (features|content)|what'?s new|features/i

export const isFixOnly = (notes: NoteSection[]) =>
  !notes.some((s) => NEW_SECTION.test(s.title) || s.items.some((i) => ADDS.test(i.text)))

const DAY = 24 * 3600 * 1000

export const classify = (opts: {
  title: string
  notes: NoteSection[]
  announcedAt: string
  previousAnnouncedAt?: string | null
  platformReleaseDate?: string | null
}): { kind: ReleaseKind; kindBasis: KindBasis } => {
  const studio = studioKindOf(opts.title)
  if (studio) return { kind: studio, kindBasis: 'studio' }
  const at = Date.parse(opts.announcedAt)
  if (opts.platformReleaseDate && Math.abs(at - Date.parse(opts.platformReleaseDate)) <= DAY) return { kind: 'dayOne', kindBasis: 'inferred' }
  if (isFixOnly(opts.notes)) {
    const sincePrev = opts.previousAnnouncedAt ? at - Date.parse(opts.previousAnnouncedAt) : Infinity
    return { kind: sincePrev <= 7 * DAY ? 'hotfix' : 'patch', kindBasis: 'inferred' }
  }
  return { kind: 'major', kindBasis: 'inferred' }
}

/**
 * The version string the PS5 shows, e.g. "01.004.000". Studios often drop the leading zero
 * ("Ver. 1.005.000"); the console always shows two digits, so it is padded. In a multi-platform
 * post only a version next to "PS5" counts, so a PC build number is never taken for the PS5 one;
 * `ps5Only` is for posts that are only about PS5.
 */
export const consoleVersionOf = (text: string, opts: { ps5Only?: boolean } = {}) => {
  const V = '(\\d{1,2})\\.(\\d{3})\\.(\\d{3})(?!\\d|\\.\\d)'
  const near = new RegExp(`(?:PS5|PlayStation\\s*®?\\s*5)[^\\n]{0,40}?\\b${V}|\\b${V}\\s*\\(\\s*(?:PS5|PlayStation\\s*®?\\s*5)`, 'i')
  const m = text.match(near) ?? (opts.ps5Only ? text.match(new RegExp(`\\b${V}`)) : null)
  if (!m) return null
  const [major, minor, patch] = (m[1] ? m.slice(1, 4) : m.slice(4, 7)) as [string, string, string]
  return `${major.padStart(2, '0')}.${minor}.${patch}`
}

/** Every download size a text carries, in bytes. */
export const allSizesOf = (text: string) => [...text.matchAll(/(\d+(?:[.,]\d+)?)\s*(GB|MB|GiB|MiB)\b/gi)].map((m) => Math.round(Number(m[1]!.replace(',', '.')) * (m[2]!.toUpperCase().startsWith('G') ? 1e9 : 1e6)))

/** A download size near the word size/download/GB, in bytes. */
export const sizeBytesOf = (text: string) => {
  const m = text.match(/(\d+(?:[.,]\d+)?)\s*(GB|MB|GiB|MiB)\b/i)
  if (!m) return null
  const n = Number(m[1]!.replace(',', '.'))
  const unit = m[2]!.toUpperCase()
  return Math.round(n * (unit.startsWith('G') ? 1e9 : 1e6))
}

/**
 * The PS5 download size in an official post: a size written next to PS5 ("PlayStation®5: 2.28 GB"), or the post's only size when
 * it names no other platform. A post that lists several platforms' sizes ("Ubisoft Connect: 12.27 GB", Assassin's Creed Valhalla
 * 1.8.0) gives no PS5 size unless PS5 is one of them: another platform's size is never shown as the PS5 one.
 * explicitOnly (a PC post): only a size written next to PS5 counts, never the post's only size.
 */
export const ps5SizeOf = (text: string, explicitOnly = false) => {
  const S = '(\\d+(?:[.,]\\d+)?\\s*(?:GB|MB|GiB|MiB))\\b'
  // A PC post (explicitOnly) needs the size right after PS5 ("PS5: 2.5 GB", within 8 characters), not "Fixed on PS5 (update is 6GB)".
  // Not a storage figure ("Workshop enabled for PS5 (25GB of storage allocated)", Arma Reforger 1.4).
  const near = text.match(new RegExp(`(?:PS5|PlayStation\\s*®?\\s*5)(?!\\s*Pro)[^\\n\\d]{0,${explicitOnly ? 8 : 30}}${S}(?!\\s*(?:of\\s+)?(?:storage|space|disk|memory|RAM|VRAM|allocat))`, 'i'))
  if (near) return sizeBytesOf(near[1]!)
  // A Steam or other PC post's only size is the PC download (Ready or Not 1.5.3: "6GB" from the Steam FAQ): never a PS5 size.
  if (explicitOnly) return null
  if (/\b(?:PC|Steam|Ubisoft Connect|Epic Games|Xbox|Switch|PS4|PlayStation\s*®?\s*4|Luna|Mac)\b[^\n\d]{0,30}\d+(?:[.,]\d+)?\s*(?:GB|MB|GiB|MiB)\b/i.test(text)) return null
  return sizeBytesOf(text)
}

/** For a post that names PS5: is the update out there, coming later, or not coming at all? */
/**
 * True when an official post says in so many words that the update is out on PS5 ("now live on PC, PS5
 * and Xbox", "PS5 patch 1.04 is available"), not just that it names PS5. Controller mentions (a "PS5
 * controller" on PC) don't count. Such a post makes the PS5 row official without a person.
 */
export const ps5LiveStated = (text: string) => {
  const t = text.replace(/(PS5|PlayStation\s*®?\s*5)(\s*(DualSense|DualSense Edge))?\s*(controllers?|pads?|gamepads?|button prompts?|icons?|glyphs?)|DualSense/gi, '')
  if (ps5StatusOf(t) !== 'live') return false
  // Release notes that list the PS5 patch size ("PATCH SIZES: PS5: 12.40 GB") are about a patch that exists on PS5.
  if (/(PS5|PlayStation\s*®?\s*5)\s*®?\s*[:–-]\s*~?\d+(\.\d+)?\s*(GB|MB)\b/i.test(t)) return true
  // Update notes that list the PS5 build number ("PlayStation 5 (1.200.011) Xbox Series (1.2.0.11) PC (1.2.11)") are for a PS5 build that exists.
  // (A version's dots end the sentence-scoped checks above, so a promise anywhere in the text rules this out.)
  if (/(PS5|PlayStation\s*®?\s*5)\s*®?\s*[:–-]?\s*\(?\s*v?\d{1,2}\.\d{3}\.\d{3}\b/i.test(t) && !/\b(coming soon|soon|will be|upcoming|certification|later|next week|expected)\b/i.test(t)) return true
  const live = '(live|out now|now out|available|rolling out|released|is here|has arrived|deployed|deploying)'
  return new RegExp(`(PS5|PlayStation\\s*®?\\s*5)[^.!?\\n]{0,80}\\b${live}|\\b${live}[^.!?\\n]{0,80}(PS5|PlayStation\\s*®?\\s*5)`, 'i').test(t)
}

export const ps5StatusOf = (text: string): PlatformStatus => {
  const near = (re: string) => new RegExp(`(PS5|PlayStation\\s*®?\\s*5|consoles?)[^.!?\\n]{0,80}${re}|${re}[^.!?\\n]{0,80}(PS5|PlayStation\\s*®?\\s*5|consoles?)`, 'i')
  if (near('(not planned|no plans|will not|won\'t)').test(text)) return 'notPlanned'
  if (near('(coming soon|later|next week|in the coming|certification|cert\\b|as soon as|follow shortly|following week|in a day or two|in a few days|should expect|expect to see)').test(text)) return 'announced'
  return 'live'
}

const PS5_NAME = /\b(?:PS5|PlayStation\s*®?\s*5)\b/i
const PLATFORM_WORDS = /\b(?:PS5|PlayStation\s*®?\s*5|PS4|PlayStation\s*®?\s*4|PC|Steam|Epic|Xbox(?:\s*Series)?(?:\s*X\|S|\s*X\/S|\s*X|\s*S)?|Series\s*X\|S|Switch\s*2?|Nintendo|Mac|consoles?|all platforms|platforms?|and|or|on|for|to|the|a|in|of|with|between|across)\b/gi
// A line that says a console's update comes later, or is for one platform only.
const PLATFORM_DELAY = /\b(?:soon|later|(?:will|to|should|yet to) follow|follows? (?:shortly|soon|later|after|next|on)|will be available|coming|rolling out|upcoming|shortly|at a later (?:date|time)|console versions?|PC[ -]only)\b/i
const PLATFORM_ANY = /\b(?:console|PlayStation|PS5|Xbox|Switch)/i
// A change the update makes, not a platform list, a launch note or a known issue still being worked on.
const CHANGE = /\b(?:fixed|resolved|improved|addressed|corrected|adjusted|no longer|reduced|restored|removed|updated|added|changed)\b/i
const NOT_A_CHANGE = /\b(?:aware of|investigating|looking into|working on|cross-?play)\b/i

// bug-141: a controller line names PS5 as a pad a PC player can plug in ("PS5, Switch Pro and off-brand controllers now work",
// "[Gamepad] ... while a PS5 DualSense ..."), not as a platform the update is on, unless it also says "on PS5".
const PC_PAD_LINE = (l: string) => /\b(?:controllers?|gamepads?|dualsense|pads?|touchpad|trackpad)\b/i.test(l) && !/\b(?:on|for|in|through)\s+(?:the\s+)?(?:PS5|PlayStation\s*®?\s*5)\b/i.test(l)

/**
 * The note line that shows a studio or Steam post covers PS5 ("PS5: Fixed a crash on the map", "Fixed the lighting on
 * PS5"), so the PS5 row of a PC post is official, not assumed; null when none does. Not enough: a platform list
 * ("Cross-play between PC, PS5 and Xbox"), a known issue still being worked on, a PS5 controller, a PS5 line with a
 * delay word, any console line in the post that holds a delay word, or a "PC and Xbox" line with no PS5 on it (the PS5
 * build is not part of that post).
 */
export const ps5CoveredLine = (text: string): string | null => {
  const t = text.replace(/(PS5|PlayStation\s*®?\s*5)(\s*(DualSense|DualSense Edge))?\s*(controllers?|pads?|gamepads?|button prompts?|icons?|glyphs?)|DualSense/gi, '')
  const lines = t.split(/\n|(?<=[.!?])\s*(?=[A-Z])/).map((l) => l.trim()).filter(Boolean)
  if (lines.some((l) => PLATFORM_ANY.test(l) && PLATFORM_DELAY.test(l))) return null
  if (lines.some((l) => /\bPC\b[^.\n]{0,20}\band\b[^.\n]{0,20}\bXbox\b/i.test(l) && !PS5_NAME.test(l))) return null
  return lines.find((l) => PS5_NAME.test(l) && !PC_PAD_LINE(l) && CHANGE.test(l) && !NOT_A_CHANGE.test(l) && l.replace(PLATFORM_WORDS, ' ').replace(/[^A-Za-z]+/g, ' ').trim().split(' ').filter((w) => w.length > 1).length >= 4) ?? null
}
export const ps5NamedAsCovered = (text: string): boolean => ps5CoveredLine(text) !== null
