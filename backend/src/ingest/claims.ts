// What a post does and does not say about PS5 (r050-feed-ps5-claim-fixes, from Quinn's spot-check of 25 rows).
// Each rule is conservative: when it fires, the feed claims less ("announced", or no PS5 row), never more.

/** A test build is not a release: PTB, PTS (The Division 2's "Spearfall PTS Patch Notes"), public test, test build, beta, preview, playtest. Read from the title only. */
export const isTestBuildPost = (title: string) =>
  /\b(ptb|pts|public\s+test(?:ing)?(?:\s+(?:realm|build|server|branch))?|test\s+(?:build|server|realm|branch)|(?:open\s+|closed\s+)?beta|preview(?:\s+build)?|playtest|experimental\s+branch)\b/i.test(title)

/**
 * A headline announcing an update that has not shipped ("Palworld's next major update, Feybreak, releases on Dec. 23",
 * "Update 1.2 Coming Tomorrow") is news, not a release: no release and no PS5 row from it. The notes post that follows is the release.
 * A version number straight after "next update" is the update's own name (No Man's Sky 2018: "NEXT Update 1.52"), so that is a release (bug-059).
 */
export const isAnnouncementTitle = (title: string) =>
  /\b(?:next|upcoming)\s+(?:major\s+|big\s+|free\s+)?(?:update|patch|hotfix|season|expansion)\b(?!\s*v?\d+(?:\.\d+)+)/i.test(title) ||
  /\b(?:update|patch|hotfix|season|expansion)\b[^|]{0,40}\b(?:is\s+)?(?:coming|arrives?|arriving|releases?|launch(?:es|ing)?|drops?)\s+(?:soon|tomorrow|next\b|this\s+(?:week|month)|(?:on|in)\s+(?:\d|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+\d))/i.test(title) ||
  // "... A free update is also coming!": an update that is only promised, with no date (Capcom posts this to every Resident Evil game's feed).
  /\b(?:update|patch|hotfix)\s+(?:is\s+)?(?:also\s+)?(?:coming|on\s+the\s+way)\s*[!.]*\s*$/i.test(title) ||
  // A dated teaser with no "on": "Resonance Update Releases November 24th, 2026", "Free Update Releasing 3 December".
  /\b(?:update|patch|hotfix|expansion)\b[^|]{0,40}\b(?:releases?|releasing|launch(?:es|ing)?|arriv(?:es|ing))\s+(?:(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+\d|\d{1,2}(?:st|nd|rd|th)?\s+(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec))/i.test(title) ||
  // core-stale-43: a headline that only names the update's date or teases it ("Announcing - Phasmophobia's December Update",
  // "Incursions Update Release Date Announcement", "Announcing: Future Winter Update") is news, unless it also says something is out.
  ((/^\W*announcing\s*[-\u2013\u2014:]/i.test(title) || /\b(?:update|patch)\b[^|]{0,30}\brelease\s+date\s+announc/i.test(title)) &&
    !/\d+\.\d+|\b(?:out\s+now|is\s+out|is\s+here|is\s+live|now\s+live|live\s+now|available|released)\b/i.test(title))

const PLAYSTATION = /\b(ps5|ps4|playstation)\b/i

/**
 * True when a post says the update is for PC only or lists the builds of other platforms with no PlayStation
 * among them ("Windows: v1.0.6.2132 / Mac: v1.0.6.776"; "added on PC, rolling out soon to other platforms").
 * A post that names PlayStation is never PC-scoped by this rule.
 */
export const pcScopedPost = (text: string) => {
  if (PLAYSTATION.test(text)) return false
  const builds = new Set<string>()
  for (const m of text.matchAll(/\b(windows?|mac(?:os)?|linux|steam\s*deck|xbox|switch)\b\s*[:\-–]\s*v?\d+\.\d+/gi)) builds.add(m[1]!.toLowerCase().replace(/\s+/g, '').replace(/^window$/, 'windows'))
  if (builds.size >= 2) return true
  // "(PC first, other platforms coming soon)" about one item in a full cross-platform patch is not the whole post's scope.
  const outsideParens = (re: RegExp) => {
    const m = re.exec(text)
    return !!m && !(text.lastIndexOf('(', m.index) > text.lastIndexOf(')', m.index))
  }
  return (
    outsideParens(/\b(?:on|for)\s+(?:pc|steam|windows)\b[^.!?\n]{0,120}\b(?:other|more|additional)\s+platforms?\b[^.!?\n]{0,40}\b(?:soon|later|in the future|at a later date)/i) ||
    outsideParens(/\b(?:other|more|additional)\s+platforms?\b[^.!?\n]{0,30}\b(?:soon|later|in the future)\b/i) ||
    outsideParens(/\b(?:soon|later|in the future)\b[^.!?\n]{0,30}\b(?:to\s+)?(?:other|more|additional)\s+platforms?\b/i)
  )
}

/**
 * True when a post's title scopes it to PC: "PC Hotfix", "DLSS 3 & Reflex PC Update", "Hotfix 1.2 for PC", "Patch 2.1 (PC only)".
 * A title that names PlayStation or another platform alongside PC is not PC-scoped (bug-058).
 */
// data-pc-only-titles-as-ps5: computer platforms. Plain "Steam" only counts inside a list ("for Steam and Steam Deck").
const PC_PLATFORM = String.raw`(?:steam\s*deck(?:\u2122)?|steamdeck|mac\s*os(?:\s*\d+(?:\s*(?:and|&|,)\s*\d+)*)?|macos|mac|linux|windows(?:\s*1[01])?|pc)`
const PC_PLATFORM_LIST = new RegExp(String.raw`\b(?:steam|${PC_PLATFORM})(?:\s*(?:\/|&|,|and)\s*${PC_PLATFORM})+\b|\b${PC_PLATFORM}\b`, 'gi')

/**
 * A title about a computer platform and nothing else ("Steam Deck Verified", "Mac Hotfix Live!", "[MacOS only] 6/18 Hotfix",
 * "Linux Stability Update") is not a PS5 update. A title that also names other work keeps its PS5 row: a full patch that mentions the
 * Deck ("Patch Notes – Ray Tracing, DLSS, UI Fixes and Steam Deck Improvements", "Save crash fix + change default launch option for Steamdeck").
 */
export const pcPlatformOnlyTitle = (title: string) => {
  if (/\b(?:xbox|switch|cross[-\s]?platform|all\s+platforms|other\s+(?:platforms|os(?:es)?))\b/i.test(title)) return false
  const rest = title.replace(PC_PLATFORM_LIST, 'PCPLAT')
  if (!rest.includes('PCPLAT')) return false
  return !/\+|&|,|\band\b|\balongside\b|\bplus\b|\badded\b|\bwith\b[^|]*\b(?:patch|update)\b|\bpatch\s+notes\b|\bmajor\b|\bbiggest\b|\bperformance\b|\bcontent\b|\bseason\b|\bchapter\b|\d+\.\d+/i.test(rest)
}

/**
 * bug-130 (Jun, 12 Dec): a title that names a Steam-only feature or PC hardware is about the PC build ("Hogwarts Legacy Game Patch Notes - 15 Oct
 * 2025 (PC Version)", "Steam Workshop Update!", "Mouse Controls Are Now Available in the Steam Version", "[PC] Patch Notes", "ROG Ally support").
 * A title that also names PlayStation, consoles or other platforms is not PC-scoped.
 */
export const steamOnlyTitle = (title: string) => {
  if (/\b(?:xbox|switch|cross[-\s]?platform|all\s+platforms|other\s+platforms|consoles?)\b/i.test(title)) return false
  // Plainly the PC build, whatever else the title says.
  if (/\(\s*pc\s+version\s*\)|\[\s*pc\s*\]|\bpc\s+version\b|\bsteam\s+(?:version|update\s+notes|patch)\b|\brog\s+ally\b/i.test(title)) return true
  // A Steam-only feature named alone ("Steam Workshop Update!", "Steam Cloud Save!"); a title that adds other work keeps its row ("Controller Pause and Steam Overlay Fixes").
  const feature = /\bsteam[®™]?\s+(?:machine|workshop|cloud|input|overlay|remote\s+play|awards?|scream\s*fest|next\s*fest|sale|launch|release|achievements?)\b/i.test(title)
  return feature && !/\+|&|,|\band\b|\balongside\b|\bplus\b|\badded\b|\bwith\b|\bmajor\b|\bbiggest\b|\bperformance\b|\bcontent\b|\bseason\b|\bchapter\b|\d+\.\d+/i.test(title)
}

/**
 * bug-142 (Jun, 15 Dec: Hogwarts Legacy's newest PS5 update was "Game and Creator Kit Patch Notes"): a title that names a PC-only
 * modding tool is about the PC build, not a PS5 update: the Creator Kit, a modding update, kit or tools, an SDK, a map, level or
 * alpha editor, a Workshop hotfix. A Creator Kit title is PC whatever else it lists. For the other tools, a title that joins
 * them to other work ("MW5 Clans Modding Editor and Game Update", "Custom Campaign Difficulty and Modding Tools Update") keeps its row: the other part may reach PS5.
 */
export const pcToolTitle = (title: string) => {
  if (PLAYSTATION.test(title) || /\bconsoles?\b|\bcross[-\s]?platform\b|\ball\s+platforms\b/i.test(title)) return false
  if (/\bcreator\s*kit\b/i.test(title)) return true
  if (/\band\b|&|\+/i.test(title)) return false
  return (
    /\bmodding\s+(?:update|kit|tools?|editor|support)\b|\bmod\s*(?:kit|tools?)\b|\bmodkit\b|\bsdk\b/i.test(title) ||
    /\b(?:map|level|alpha|beta)\s+editor\b/i.test(title) ||
    /\bworkshop\s+(?:hot\s*-?fix|bug\s*-?fix(?:es)?|patch)\b/i.test(title)
  )
}

export const pcTitledPost = (title: string) => {
  if (PLAYSTATION.test(title) || /\bconsoles?\b|\bpc\s+gaming\b|\bpc\s+performance\b/i.test(title)) return false
  return (
    pcToolTitle(title) ||
    steamOnlyTitle(title) ||
    pcPlatformOnlyTitle(title) ||
    /\bpc\s+(?:only\s+|version\s+)?(?:hot\s*-?fix(?:es)?|update|patch(?:es)?)\b/i.test(title) ||
    /\b(?:hot\s*-?fix(?:es)?|update|patch(?:es)?)\b[^|]{0,40}\b(?:for|on)\s+(?:the\s+)?pc\b(?!\s*(?:,|and|&|\/)\s*\w)/i.test(title) ||
    // core-stale-43: "Latest Update Released for Windows" (Psychonauts 2), "Patch for MacOS": a computer OS named as the target.
    /\b(?:hot\s*-?fix(?:es)?|update|patch(?:es)?)\b[^|]{0,40}\bfor\s+(?:windows|mac\s*os|macos|mac)\b(?!\s*(?:,|and|&|\/)\s*\w)/i.test(title) ||
    /\(\s*pc\s+only\s*\)|\bpc[-\s]only\b/i.test(title)
  )
}

const MONTHS = ['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november', 'december']
const MONTH = '(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\\.?'
const DATE = new RegExp(`\\b${MONTH}\\s+(\\d{1,2})(?:st|nd|rd|th)?(?:,?\\s+(\\d{4}))?\\b|\\b(\\d{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?${MONTH}(?:,?\\s+(\\d{4}))?\\b`, 'gi')
const TIME = /(\d{1,2}):(\d{2})\s*(?:\(?\s*(?:UTC|GMT)\s*([+-]\d{1,2})?(?::?(\d{2}))?\s*\)?)?/i
// A date counts only when its sentence is about this update arriving later (a future marker and the update's own words)
// and about nothing else (an event, a DLC, a store item, a test, a stream). Failing toward "live" is deliberate: a live
// patch held back for days costs more than an alert 90 minutes early (Quinn's scan of 2,664 real posts, 12 Nov).
const FUTURE = /\b(will|tomorrow|starting|starts?|scheduled|coming|expected|arrives?|arriving|rolling out|launch(?:es|ing)?|releas(?:e|es|ing)|go(?:es|ing)? live)\b/i
const NEXT_RELEASE = /\bnext\s+(?:weekly\s+|major\s+|minor\s+)?(?:patch|update|hotfix|release|version|season)\b/i
const RELEASE_WORDS = /\b(releas\w*|live|available|update|patch|season)\b/i
const OWN = /\b(updates?|patch(?:es)?|hotfix(?:es)?|version|season)\b/i
const NOT_A_RELEASE = /\b(ends?|ending|until|through|expires?|deadline|sale|events?|dlc|store|warbond|tests?|testing|ama|streams?|livestream|showcase|giveaway|pre-?orders?|wish-?lists?|before|by|bundle|skin|pass|trailer|reveal|beta|playtest)\b/i
// Maintenance is the release when the post is titled as an update: the update lands when the maintenance ends.
const MAINTENANCE = /\b(maintenance|downtime|restraining order|servers? (?:will )?(?:be )?(?:down|offline|unavailable))\b/i
const RELEASEY_TITLE = /\b(update|version|patch|hotfix)\b/i

// A later time inside a post can belong to another release: a hotfix the patch notes say follows tomorrow, or a named other version.
const HOTFIX = /\bhot\s*-?fix(?:es)?\b/i
const VERSION_TOKEN = /(?<![\d$.\/])\d{1,3}(?:\.\d+){1,3}[a-z]?(?![\d.\/])/gi
const versionsIn = (t: string) => new Set([...t.matchAll(VERSION_TOKEN)].map((m) => m[0].toLowerCase()))

const monthIndex = (m: string) => MONTHS.findIndex((x) => x.startsWith(m.toLowerCase().slice(0, 3)))

/**
 * A later time the post states for the update ("At 02:00 UTC+0 on November 10, the updates ... will be available",
 * "starting on November 12, 2026 at 06:00 (UTC+0)"): an ISO time after the post's own, or null. A date with no
 * clock time or zone is held until the end of that UTC day, so the row is never early. Dates in the past and
 * dates more than 14 days out are ignored (they are history or a roadmap, not this update's release time).
 */
export const statedLiveTime = (raw: string, publishedAt: string): string | null => {
  // Steam's BBCode tags ([p], [list], [*]) end a sentence as a line break does.
  const text = raw.replace(/\[\/?[a-z0-9*]+(?:=[^\]]*)?\]/gi, '\n')
  const published = Date.parse(publishedAt)
  if (Number.isNaN(published)) return null
  let best: number | null = null
  let bestNamesPs5 = false
  const title = text.split('\n')[0] ?? ''
  const titleReleasey = RELEASEY_TITLE.test(title)
  const titleHotfix = HOTFIX.test(title)
  const titleVersions = versionsIn(title)
  for (const m of text.matchAll(DATE)) {
    const monthName = m[1] ?? m[5]
    const day = Number(m[2] ?? m[4])
    const yearText = m[3] ?? m[6]
    if (!monthName || !(day >= 1 && day <= 31)) continue
    const mi = monthIndex(monthName)
    if (mi < 0) continue
    const at = m.index ?? 0
    // The sentence (or line) around the date, plus the next one when the date's own ends before saying what happens.
    const from = Math.max(0, text.lastIndexOf('\n', at), text.lastIndexOf('. ', at) + 1)
    const rest = text.slice(at + m[0].length)
    const end = rest.search(/\n|[.!?](?:\s|$)/)
    const sentence = text.slice(from, at + m[0].length + (end < 0 ? 160 : Math.min(end + 1, 240)))
    const head = sentence
    const maintenance = titleReleasey && MAINTENANCE.test(sentence)
    // "The next patch will be on January 3" is a different release from the one this post is about.
    if (NEXT_RELEASE.test(sentence)) continue
    // A hotfix announced inside a post that is not a hotfix, or a named version that is not this post's, is another release's time.
    // Not when the sentence is about PS5, PlayStation or consoles: its build numbers ("PS5 version 1.05.000") are the console's, not another release's.
    const aboutConsoles = /\b(ps5|playstation|consoles?)\b/i.test(sentence)
    if (!aboutConsoles && !titleHotfix && HOTFIX.test(sentence)) continue
    const named = versionsIn(sentence)
    if (!aboutConsoles && named.size && titleVersions.size && ![...named].some((v) => titleVersions.has(v))) continue
    const ownDay = !(TIME.test(sentence) && /utc|gmt/i.test(sentence)) && new Date(Date.UTC(yearText ? Number(yearText) : new Date(published).getUTCFullYear(), mi, day)).toISOString().slice(0, 10) === publishedAt.slice(0, 10)
    // A sentence that puts the release on the post's own day says the post is the release: nothing else in it is a hold.
    if (ownDay && RELEASE_WORDS.test(sentence) && !NOT_A_RELEASE.test(sentence)) return null
    if (!FUTURE.test(sentence) || !(OWN.test(sentence) || maintenance) || NOT_A_RELEASE.test(head)) continue
    // The sentence that names PlayStation or consoles gives the time that matters for this feed.
    const namesPs5 = /\b(ps5|playstation|consoles?)\b/i.test(sentence)
    let year = yearText ? Number(yearText) : new Date(published).getUTCFullYear()
    let day0 = Date.UTC(year, mi, day)
    if (!yearText && day0 < published - 86400e3) day0 = Date.UTC(year + 1, mi, day)
    // The clock time sits within a short window either side of the date.
    // The clock time must sit in the same sentence or line as the date.
    const t = sentence.match(TIME)
    let when = day0 + 86400e3 - 60e3 // no time: the end of that UTC day
    if (t && /utc|gmt/i.test(t[0])) {
      const offset = t[3] ? Number(t[3]) * 3600e3 + Math.sign(Number(t[3])) * Number(t[4] ?? 0) * 60e3 : 0
      when = day0 + Number(t[1]) * 3600e3 + Number(t[2]) * 60e3 - offset
    }
    if (maintenance) {
      // "expected to remain in effect for approximately 4 hours": the update is there when the maintenance is over.
      const d = text.slice(at, at + m[0].length + 400).match(/\b(?:approximately|about|around|roughly|~)\s*(\d{1,2})\s*hours?\b/i)
      if (d) when += Number(d[1]) * 3600e3
    }
    // A date with no clock time that is the post's own day says nothing about holding it: the post is that day's news.
    const dateOnly = !(t && /utc|gmt/i.test(t[0]))
    if (dateOnly && new Date(day0).toISOString().slice(0, 10) === publishedAt.slice(0, 10)) continue
    if (when <= published + 3600e3 || when - published > 14 * 86400e3) continue
    if (best === null || (namesPs5 && !bestNamesPs5) || (namesPs5 === bestNamesPs5 && when < best)) {
      best = when
      bestNamesPs5 = namesPs5
    }
  }
  return best === null ? null : new Date(best).toISOString()
}

/**
 * A Steam post that talks about an update without being it: a preview of what is coming ("Check out what's coming to Cyberpunk 2077 in
 * the Edgerunners 2 Update!"), a post saying an update "is coming" ("REDstreams: ... Update (2.5) is coming!"), an announcement
 * headline (above), a stream or an event, or system requirements. It is news; the release is the post that says the update is out
 * (bug-055-feed-steam-announcements).
 * Strong arms (announcement, "what's coming", "is coming") decide alone. The weak arms (stream, Twitch, system requirements) are
 * words a real patch title can carry ("Update 2.1: Twitch Drops fix", "Hotfix 1.0.4 (Live Stream bug fixed)"), so they apply only
 * when the title names no numbered Update, Patch or Hotfix and Steam did not tag the post `patchnotes`.
 */
const NOTICE_WORDS = new Set(
  'maintenance downtime server servers scheduled planned emergency weekly daily live today tonight notice announcement schedule completed temporary game beta dedicated pre release quickplay data rollback ended updated starting hours hour pc on for at from to the and of in until am pm utc gmt pst pt et cet est season monday tuesday wednesday thursday friday saturday sunday january february march april may june july august september october november december night midnight jan feb mar apr jun jul aug sep sept oct nov dec mon tue wed thu fri sat sun'.split(' '),
)
/** True when every word of the title is a maintenance-notice word, a day or month, or a time zone: no patch content is named. */
const maintenanceWordsOnly = (title: string) =>
  title
    .toLowerCase()
    .replace(/\d+(?:st|nd|rd|th)?/g, ' ')
    .split(/[^a-z]+/)
    .filter(Boolean)
    .every((w) => NOTICE_WORDS.has(w))

export const isNewsOnlyTitle = (title: string, opts: { patchnotesTag?: boolean } = {}) => {
  // A title that says the thing is out ("out now", "available", "released", "now live") or names a patch or hotfix is the release,
  // even when it also mentions a stream or what's coming ("Dev Stream - Major Update out now!", "New Steam Update Available - What's Coming Up").
  const isOut = /\b(?:out\s+now|now\s+(?:live|available|out)|available(?:\s+now)?|(?:has\s+been\s+|is\s+)?released?)\b/i.test(title)
  const namesPatch = /\b(?:patch|hot\s*-?fix)(?:es)?\b/i.test(title)
  const numbered = /\b(?:update|patch|hot\s*-?fix|version|ver\.?|v)\s*#?\s*\d+(?:\.\d+)*/i.test(title)
  // A changelog or notes title is the notes, whatever else it says ("Maintenance Update Changelog and what is coming").
  const hasNotes = /\b(?:change\s*-?logs?|(?:patch|release|hot\s*-?fix)\s+notes?|what['\u2019]?s\s+new)\b/i.test(title)
  if (isAnnouncementTitle(title)) return true
  if (hasNotes) return false
  // bug-100: a trailer, a teaser or a studio's own news about the game is not a patch, whatever Steam tagged it and whatever the body says.
  // "Ash & Iron Major Update Trailer", "Tower of Power | Free Update Trailer", "Competitive Integrity Update: Modified PlayStation 4 Consoles",
  // "An Update from the Anti-Cheat Team", "Dev Blog | Custom Servers: December Update Preview", "December patch plans and last livestream".
  // A title that says it is out ("Update 2.3 is out now! Watch the trailer") is still the release.
  if (!isOut) {
    if (!(numbered && namesPatch) && /\b(?:trailers?|teasers?)\b/i.test(title)) return true
    if (!numbered && !namesPatch && /\b(?:reveal(?:ed)?|cinematic)\b/i.test(title)) return true
    if (!numbered && /\b(?:anti-?cheat|competitive integrity|dev(?:eloper)?s?['\u2019]?\s*(?:blog|diary)|devblog|state of (?:the )?game|(?:update|patch(?:es)?)\s+(?:preview|plans)|patch plans|road\s?map|important notice)\b/i.test(title)) return true
  }
  // core-stale-43: a sale headline that names no update, patch, fix or version is news even when Steam tagged it patch notes
  // ("Double Fine PsychOdyssey DLC and the best sale yet!"). "Autumn sales & Compatibility issues resolved" is a release.
  if (/\bsales?\b/i.test(title) && !/\b(?:update[ds]?|patch(?:es)?|hot\s*-?fix(?:es)?|fix(?:es|ed)?|resolved|languages?|v?\d+\.\d+)\b/i.test(title)) return true
  // A developer diary with no version number is news, `#N` or not ("Development Update #7 - TFH is Coming to Consoles"), unless Steam tagged it patch notes.
  if (!/\d+\.\d+/.test(title) && /\bdev(?:elopment|eloper)?s?['\u2019]?\s+(?:update|diary|diaries|log)\b/i.test(title)) return !opts.patchnotesTag
  // A patch for another title in the same Steam feed ("Patch 1.9.7 for the first Kingdom Come: Deliverance") is not this game's release.
  if (/\bfor\s+the\s+(?:original|first)\s+(?!(?:patch|update|hot\s*-?fix|release|version|time|season|day)\b)[A-Z]/.test(title)) return !opts.patchnotesTag
  // Server maintenance and downtime notices are news. A title that names a patch, update or hotfix is that release
  // ("Server maintenance and Hotfix at 14:15 CEST"), unless it is itself headed as a notice.
  const maintenance = /\b(?:maintenance|downtime)\b/i.test(title) && !/\bmaintenance[-\s]free\b/i.test(title) && !/\bfix(?:es|ed)?\b/i.test(title)
  const noticeLike = /\b(?:notices?|announcements?|schedule)\b/i.test(title)
  // A notice made only of maintenance words, dates and times ("Maintenance - 11/05/2023", "Season 3 server maintenance", "Scheduled Server
  // Maintenance 01/12/2020") is news even when the studio tags it patchnotes (War Robots: Frontiers, Hunt: Showdown tag every one).
  const bareMaintenance = maintenance && !numbered && !namesPatch && !/\bupdate\b/i.test(title) && maintenanceWordsOnly(title)
  if (bareMaintenance || (maintenance && !opts.patchnotesTag && !numbered && (noticeLike || !(namesPatch || /\bupdate\b/i.test(title))))) return true
  // "December Update: Lighting Rework, Shredder Boosts and What's Coming Next" lists what shipped, then what is next: the release.
  if (/\bupdate\b[^|:]*:[^|]+\band\s+what['\u2019]?s\s+(?:coming|next)\b/i.test(title)) return false
  if (/\bwhat['\u2019]?s\s+coming\b/i.test(title)) return !isOut
  // "<update> ... is coming": a release when Steam tagged the post as patch notes ("Update 1.4.0 is coming to PS5 today").
  if (/\b(?:update|patch|hotfix|season|expansion)\b(?:(?!\s[-\u2013\u2014]\s)[^|]){0,40}\bis\s+coming\b/i.test(title)) return !opts.patchnotesTag
  if (opts.patchnotesTag || numbered || isOut || namesPatch) return false
  return /\b(?:red\s*streams?|live\s*streams?|dev\s*streams?|twitch)\b/i.test(title) || /\bsystem\s+requirements?\b/i.test(title)
}
