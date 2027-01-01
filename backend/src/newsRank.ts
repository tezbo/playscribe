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

// bug-314 (Jun, 0.8.1: Steelslayer and Astro Bot on PS Plus each showed twice): outlets word one announcement so differently that no long
// word is shared. So two headlines about one game, close together, of the same kind of event are the same news. Press headlines only: an
// official post takes a press one's place, and two official posts are never merged by this. A guide, review or opinion is no event.
const NOT_EVENT = /^(?:how to|where to|all |every |what |when |why |review|feature|guide|game of the year|explore|i |the key)|\b(?:review|walkthrough|guide|locations?|sleuths?|theor\w+|fans (?:swear|think|want|say)|players (?:are|say|think|stunned)|hopes?|rumou?rs?|leaks?|leaked|says?|won.t get|no plans)\b/i
const TOLD = /\b(?:announc\w*|reveal\w*|confirm\w*|coming|arrives?|arriving|releas\w+|returns?|out (?:now|today|march|next)|next year|in (?:the )?works|focus|getting|gets?|joins?|adds?|unveil\w*|first|trailer)\b/i
const EVENTS: { days: number; is: (t: string) => boolean }[] = [
  { days: 1, is: (t) => /\b(?:dlc|expansion)\b/i.test(t) && TOLD.test(t) },
  { days: 1, is: (t) => /\b(?:ps plus|playstation plus)\b/i.test(t) },
  { days: 1, is: (t) => /\bgame pass\b/i.test(t) },
  { days: 1, is: (t) => /\bsequel\b/i.test(t) && TOLD.test(t) },
  { days: 1, is: (t) => /\b(?:trailer|screenshots?|first look)\b/i.test(t) },
  { days: 1, is: (t) => /\b(?:film|movie|anime|animated|netflix|series)\b/i.test(t) && TOLD.test(t) },
  { days: 1, is: (t) => /\b(?:sues?|sued|suing|lawsuit)\b/i.test(t) },
  { days: 0, is: (t) => /\b(?:update|patch)\b/i.test(t) && /\b(?:adds?|gets|biggest|huge|major|out now|is out|officially|here|brings?)\b/i.test(t) },
]
/** Words two different announcements about one game can share on one day, so sharing one proves nothing. */
const COMMON = new Set('season seasons character characters hero skin skins event events content mode modes story time times best biggest huge major big free final finally officially official launch launches release releases released releasing date feature features featuring details reveal revealed reveals shares show shows look looks gets getting game games player players fans studio studios devs developer developers director lead boss awards award year years week month today january february march april june july august september october november december next coming available bundle battle pass level levels weapon weapons map maps class classes boss bosses quest quests world with have that this they their about into over after before just like make makes more most than what when where which while only some even back open play playing console edition version title series playstation xbox steam crossover collab collaboration says plus adds joins gameplay trailer teaser screenshots million sales copies'.split(' '))
const BROUGHT = /\b(?:bring\w*|launch\w*|joined|\d+(?:st|nd|rd|th)|january|february|april|june|july|august|september|october|november|december)\b/i
const shared = (a: string, b: string, gameWords: Set<string>) => {
  const pick = (t: string) => new Set(words(t.replace(/['\u2019]s\b/g, '')).filter((w) => w.length >= 4 && !STOP.has(w) && !GENERIC.has(w) && !COMMON.has(w) && !gameWords.has(w)))
  const y = pick(b)
  return [...pick(a)].filter((w) => y.has(w)).length
}
const isGuide = (t: string) => /^(?:how to|where to|all |every )|\b(?:guide|walkthrough|locations?|review)\b/i.test(t)
const sameEvent = (a: string, b: string, apart: number, gameWords: Set<string>) => {
  if (apart > 1.75 * 86400_000 || isGuide(a) || isGuide(b)) return false
  const n = shared(a, b, gameWords)
  if (n >= 3) return true
  if (NOT_EVENT.test(a) || NOT_EVENT.test(b)) return false
  if (EVENTS.some((e) => apart < (e.days + 0.75) * 86400_000 && e.is(a) && e.is(b))) return true
  // A newcomer both name ("Tifa", "Doja Cat"), each headline telling its arrival, within a day.
  const told = (t: string) => TOLD.test(t) || BROUGHT.test(t)
  return n >= 1 && apart < 86400_000 && told(a) && told(b)
}

/**
 * One announcement shows once: stories within five days that share a distinctive word ("Steelslayer"), or most of their words, are the
 * same news, and so are two press headlines of one kind of event (above). The first kept is the newest, official before reported on the same day; the rest drop. Items without a date are never merged.
 */
export const oneStoryEach = <T extends { title: string; date?: string; verification?: string }>(items: T[], gameName: string): T[] => {
  const name = words(gameName).join(' ')
  const full = (t: string) => ` ${words(t.replace(/['\u2019]s\b/g, '')).join(' ')} `.includes(` ${name} `)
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
      if ((item.verification === 'reported' || k.item.verification === 'reported') && sameEvent(item.title, k.item.title, Math.abs(k.at - at), gw)) return true
      const inter = [...all].filter((w) => k.all.has(w)).length
      return inter >= 5 && inter / Math.min(all.size, k.all.size) >= 0.8
    })
    if (!dup) { kept.push({ item, keys, all, at }); continue }
    // An official post replaces a reported one for the same announcement, in the same place.
    if (item.verification === 'official' && dup.item.verification !== 'official') dup.item = item
    // Of two press headlines, the one that gives the game's name in full leads ("Hollow Knight: Silksong's 2nd Free Expansion, Steelslayer…").
    else if (item.verification === dup.item.verification && item.verification === 'reported' && full(item.title) && !full(dup.item.title)) dup.item = item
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
