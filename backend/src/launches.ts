/**
 * mf-01 (idea-content-launches-on-break-page): a game's content launches (an expansion, paid DLC or a free content update that is OUT),
 * read only from posts our reader already takes: official news headlines. A launch with no such post is not here, so the app must claim
 * nothing else. Published as `contentLaunches` on games/<id>.json (docs/api.md); the key is absent when a game has none.
 */
export type LaunchKind = 'expansion' | 'dlc' | 'free-update'
export interface ContentLaunch { id: string; name: string; kind: LaunchKind; date: string }

const CONTENT = /\b(expansion|dlc|downloadable content|content update|free update)\b/i
const OUT = /\b(out now|available now|now available|now live|is (?:out|here|live)(?: now| today)?|are (?:out|here|live)|(?:launch(?:es|ed)?|arrives?|released?) (?:today|now)|out today|available today|is out!?)\b/i
// Not a launch: announcements, pre-orders, sales, trailers, store pages, patch notes, and anything still ahead.
const NOT_LAUNCH = /\b(pre-?orders?|pre-?purchase|announc\w*|reveal\w*|coming|soon|wishlist|trailer|teaser|sale|discount|\d+% off|bundle|store page|patch notes|hotfix|hot fix|roadmap|delay\w*|season pass website|giveaway|free weekend|demo)\b/i
const TAIL = /[\s,:;–—-]*\b(?:is |are )?(?:out now|available now|now available|now live|out today|available today|(?:is|are) (?:out|here|live)(?: now| today)?|(?:launch(?:es|ed)?|arrives?|released?) (?:today|now))\b[\s!.]*$/i

export const launchKind = (title: string): LaunchKind =>
  /\bexpansion\b/i.test(title) ? 'expansion' : /\bfree\b[^.]*\b(content )?update\b|\bcontent update\b/i.test(title) ? 'free-update' : 'dlc'

const ROMAN: Record<string, string> = { i: '1', ii: '2', iii: '3', iv: '4', v: '5', vi: '6', vii: '7', viii: '8', ix: '9', x: '10', xi: '11', xii: '12', xiii: '13', xiv: '14', xv: '15', xvi: '16' }
const NUMBER = /^\d{1,2}(k\d{1,2})?$/
// A number after the series name that counts something ("Elden Ring 2 million players", "Palia 2 new DLCs") is not a sequel.
const COUNTED = /^(million|billion|years?|months?|weeks?|days?|hours?|minutes?|new|free|more|big|players?|dlcs|packs?|expansions|updates|maps|things|reasons|ways|of)$/
// Words that make an edition of the same game, not another game.
const EDITION = /^(remaster(ed)?|definitive|complete|enhanced|ultimate|deluxe|gold|goty|game|year|anniversary|legendary|director|s|cut|edition|version|online)$/
/** Words of a title, lower case, no accents or punctuation; "1.0" stays one word, so a version is never read as a sequel number.
 *  `cut` marks a word set off from the one before by a dash, colon, bar, comma or slash ("This Week in Destiny – 04/09/2026"). */
const rawWords = (s: string) => {
  const t = s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
  const out: { w: string; cut: boolean }[] = []
  let end = 0
  for (const m of t.matchAll(/\d+(?:\.\d+)+|[a-z0-9]+/g)) {
    out.push({ w: m[0], cut: /[-–—:|,!?/(]/.test(t.slice(end, m.index)) })
    end = m.index + m[0].length
  }
  return out
}
const num = (w: string) => ROMAN[w] ?? w
const words = (s: string) => rawWords(s).map((x) => num(x.w))
const at = (text: string[], name: string[], i: number) => name.length > 0 && name.every((w, k) => text[i + k] === w)

const sameGame = (a: string[], b: string[]) => {
  const [short, long] = a.length <= b.length ? [a, b] : [b, a]
  return at(long, short, 0) && long.slice(short.length).every((w) => EDITION.test(w))
}

/** Every known game's name as words, by first word. Built once per export. */
export type GameNames = Map<string, string[][]>
export const gameNamesOf = (names: string[]): GameNames => {
  const out: GameNames = new Map()
  for (const n of names) {
    const w = words(n)
    if (w.length) (out.get(w[0]!) ?? out.set(w[0]!, []).get(w[0]!)!).push(w)
  }
  return out
}

/**
 * bug-297: true when a headline names another game of the same series and never this one ("... DLC for Little Nightmares III" on Little
 * Nightmares II; a series' store page and news feed carry its siblings' posts). Two ways to be another game:
 * 1. the series name with another number ("II" and "2" are the same; an unnumbered game is not its numbered sequel), known to us or not;
 * 2. the name of another game we know that opens with the same word (after "The": the same two words). The longest name wins, so "Elden Ring Nightreign" is
 *    not Elden Ring. A one-word name counts only where a title stands, at the start or after "for", "in", "to" or "on".
 */
export const namesOtherGame = (gameName: string, text: string, known: GameNames = new Map()): boolean => {
  const own = words(gameName)
  if (!own.length) return false
  const raw = rawWords(text)
  const t = raw.map((x) => num(x.w))
  const n = own.findIndex((w, i) => i > 0 && NUMBER.test(w))
  const base = n > 0 ? own.slice(0, n) : own
  const article = /^(the|a|an)$/.test(own[0]!)
  const siblings = (known.get(own[0]!) ?? []).filter((s) => !sameGame(own, s) && (!article || (s.length > 1 && s[1] === own[1])))
  let other = false
  for (let i = 0; i < t.length; i++) {
    const titled = i === 0 || /^(for|in|to|on)$/.test(t[i - 1]!)
    const sibling = siblings.reduce((m, s) => (s.length > m && (s.length > 1 || titled) && at(t, s, i) ? s.length : m), 0)
    const after = raw[i + base.length], next = t[i + base.length]
    // A lone I, V or X after an unnumbered name is a word or a crossover ("Palia x ..."), not a sequel.
    const numbered = at(t, base, i) && !!after && !after.cut && NUMBER.test(next!) && (n > 0 || !/^[ivx]$/.test(after.w))
    const mine = at(t, own, i) ? own.length : numbered && next === own[n] ? n + 1 : 0
    const sequel = numbered && next !== own[n] && !COUNTED.test(t[i + base.length + 1] ?? '')
    if (sequel || sibling > mine) other = true
    else if (mine) return false
  }
  return other
}

/** The published name read on its own and after the game's name ("Silksong - Sea of Sorrow" on Hollow Knight). Also the feed check's rule. */
export const launchOfOtherGame = (gameName: string, launchName: string, known: GameNames): boolean => {
  if (namesOtherGame(gameName, launchName, known)) return true
  const own = words(gameName), t = [...own, ...words(launchName)]
  return (known.get(own[0] ?? '') ?? []).some((s) => s.length > own.length && !sameGame(own, s) && at(t, s, 0))
}

/** The launch's name: the headline without its "out now" tail. Null when it is not a launch headline. */
export const launchOf = (gameId: string, n: { title: string; date: string }, today: string, gameName = ''): ContentLaunch | null => {
  const t = n.title.replace(/\s+/g, ' ').trim()
  if (!OUT.test(t) || NOT_LAUNCH.test(t) || /\b(patch|update|version|hotfix|season|v?\d+\.\d+)\b/i.test(t) && !CONTENT.test(t)) return null
  if (!CONTENT.test(t)) {
    // "<Game> - <Name>, Available Now!": a named add-on with no content word. Only when the headline opens with the game's own name.
    const rest = gameName && t.toLowerCase().startsWith(gameName.toLowerCase()) ? t.slice(gameName.length).match(/^\s*[-–—:]\s*([^,!]+)/)?.[1]?.trim() : undefined
    const date = n.date.slice(0, 10)
    if (!rest || rest.split(' ').length < 2 || OUT.test(rest) || !/^\d{4}-\d{2}-\d{2}$/.test(date) || date > today) return null
    return { id: `${gameId}@${date}`, name: rest, kind: /\bfree\b/i.test(t) ? 'free-update' : 'dlc', date }
  }
  const date = n.date.slice(0, 10)
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || date > today) return null
  const name = t.replace(TAIL, '').replace(/[\s!.]+$/, '').trim()
  if (name.length < 3 || name.length > 70 || OUT.test(name)) return null
  return { id: `${gameId}@${date}`, name, kind: launchKind(name), date }
}

/** Newest first, at most 5, within two years, one per id (two on a day keep the first seen). Only `official` headlines count. */
export const contentLaunchesOf = (gameId: string, gameName: string, news: { title: string; date: string; verification?: string }[], today: string, known: GameNames = new Map()): ContentLaunch[] => {
  const floor = new Date(Date.parse(today) - 730 * 86400_000).toISOString().slice(0, 10)
  const seen = new Set<string>()
  const out: ContentLaunch[] = []
  for (const n of news) {
    if (n.verification !== 'official') continue
    const l = launchOf(gameId, n, today, gameName)
    if (l && (namesOtherGame(gameName, n.title, known) || launchOfOtherGame(gameName, l.name, known))) continue
    if (!l || l.date < floor || seen.has(l.id) || seen.has(l.name.toLowerCase())) continue
    seen.add(l.id)
    seen.add(l.name.toLowerCase())
    out.push(l)
  }
  return out.sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : a.id.localeCompare(b.id))).slice(0, 5)
}
