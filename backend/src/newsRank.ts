// bug-211: which news stories a game's page leads with. A deal or shopping story ("Ghost of Yōtei drops to $49 at Amazon",
// "where to pre-order") is not news about the game: it sinks below real stories and is dropped once three real ones exist.
// Titles only; the order inside each group stays newest first. No source name is read or shown.
export const DEAL_TITLE = /\b(?:deals?|discount(?:s|ed)?|price (?:drop|cut|slash|hike)s?|slashed|cheap(?:er|est)?|bargains?|save (?:up to )?[$£€]?\d+|\d+\s?% off|(?:on|for) sale|sale prices?|[a-z]+ sale|where to (?:buy|pre-?order)|pre-?orders?|best (?:buy|prices?)|amazon|walmart|gamestop|target deal|black friday|cyber monday|prime day|bundle|coupon|gift guide)\b/i

/** A real update, DLC, date, trailer or announcement outranks a plain mention even when it says "pre-order". */
const KEEPER = /\b(?:update|patch|hotfix|dlc|expansion|season|release date|delayed|delay|trailer|gameplay|revealed?|announce[sd]?|launch(?:es|ed)?|out now|review|roadmap|free weekend)\b/i

export const isDealStory = (title: string) => DEAL_TITLE.test(title) && !KEEPER.test(title)

// mf-06 (a game's lead story is about that game, and one announcement shows once).
// Tie-in media: a trailer, review or story about a film, series or book of the same name is not news about the game. It sinks below
// stories that are, and stays only as filler. Only when the headline does not name the game, and has no game-update word.
const TIE_IN = /\b(?:hbo(?: max)?|netflix|prime video|disney\+?|apple tv\+?|paramount\+?|the (?:movie|film|series|show)|tv (?:series|show)|(?:movie|film|series|show|season \d+) (?:trailer|premiere|cast|review)|box office|in cinemas|in theat(?:er|re)s|blu-?ray|soundtrack|novel|audiobook)\b/i
const GAME_WORD = /\b(?:update|patch|hotfix|dlc|expansion|game|gameplay|ps5|playstation|steam)\b/i
const STOP = new Set(['the', 'and', 'for', 'with', 'new', 'now', 'this', 'that', 'from', 'your', 'will', 'into', 'game', 'games', 'free', 'next', 'year', 'out', 'all', 'how', 'you', 'its', 'has', 'are', 'was', 'but', 'not', 'get', 'gets', 'can', 'more', 'than', 'what', 'when', 'why', 'one', 'two', 'first', 'second', 'coming', 'announced', 'announces', 'reveal', 'reveals', 'arrives', 'trailer', 'official', 'update', 'patch', 'dlc', 'expansion'])
const GENERIC = new Set(['community', 'gameplay', 'challenge', 'screenshot', 'competition', 'weekend', 'yesterday', 'upcoming', 'including', 'available', 'everything', 'announcement', 'announces', 'celebrate', 'celebration', 'anniversary', 'devblog', 'players', 'multiplayer', 'single', 'february', 'november', 'december', 'october', 'september', 'january', 'details', 'revealed', 'heres', 'finally'])
const words = (t: string) => t.toLowerCase().normalize('NFKD').replace(/[^\p{L}\p{N}\s]/gu, ' ').split(/\s+/).filter(Boolean)

export const namesGame = (title: string, gameName: string): boolean => {
  const g = words(gameName).filter((w) => !STOP.has(w) && w.length > 2)
  if (!g.length) return true
  const t = new Set(words(title))
  return g.some((w) => t.has(w))
}

/** Tie-in media that does not name the game. */
export const isTieInStory = (title: string, gameName: string): boolean => TIE_IN.test(title) && !GAME_WORD.test(title) && !namesGame(title, gameName)

/** The words that make a headline this announcement and not another: long, not the game's name, not a stop word. */
const keyWords = (title: string, gameName: string): Set<string> => {
  const g = new Set(words(gameName))
  return new Set(words(title).filter((w) => w.length >= 8 && !STOP.has(w) && !GENERIC.has(w) && !g.has(w)))
}

/**
 * One announcement shows once: stories within five days that share a distinctive word ("Steelslayer"), or most of their words, are the
 * same news. The first kept is the newest, official before reported on the same day; the rest drop. Items without a date are never merged.
 */
export const oneStoryEach = <T extends { title: string; date?: string; verification?: string }>(items: T[], gameName: string): T[] => {
  const kept: { item: T; keys: Set<string>; all: Set<string>; at: number }[] = []
  for (const item of items) {
    if (!item.date) { kept.push({ item, keys: new Set(), all: new Set(), at: NaN }); continue }
    const at = Date.parse(item.date)
    const keys = keyWords(item.title, gameName)
    const gw = new Set(words(gameName))
    const all = new Set(words(item.title).filter((w) => !STOP.has(w) && !gw.has(w)))
    const dup = kept.find((k) => {
      if (Number.isNaN(k.at) || Math.abs(k.at - at) > 5 * 86400_000) return false
      if ([...keys].some((w) => k.keys.has(w))) return true
      const inter = [...all].filter((w) => k.all.has(w)).length
      return inter >= 5 && inter / Math.min(all.size, k.all.size) >= 0.8
    })
    if (!dup) { kept.push({ item, keys, all, at }); continue }
    // An official post replaces a reported one for the same announcement, in the same place.
    if (item.verification === 'official' && dup.item.verification !== 'official') dup.item = item
  }
  return kept.map((k) => k.item)
}

export const rankNews = <T extends { title: string; date?: string; verification?: string }>(items: T[], keepDeals = 3, gameName = ''): T[] => {
  const once = gameName ? oneStoryEach(items, gameName) : items
  const tie = (i: T) => !!gameName && isTieInStory(i.title, gameName)
  const real = once.filter((i) => !isDealStory(i.title) && !tie(i))
  const rest = once.filter((i) => isDealStory(i.title) || tie(i))
  const dealsOrTie = [...rest.filter((i) => tie(i) && !isDealStory(i.title)), ...rest.filter((i) => isDealStory(i.title))]
  return real.length >= keepDeals ? real : [...real, ...dealsOrTie]
}
