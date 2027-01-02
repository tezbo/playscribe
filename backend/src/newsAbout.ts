// bug-314 (Jun, 0.8.1): a press headline is filed under a game only when it is about that game. "Hollow Knight: Silksong actor's new
// soulslike…" names Silksong and is about another game. Headlines only; the shapes below come from reading every press headline the feed
// held on 1 Jan 2027 (452). When in doubt the story stays: a guide, or a story with the game as its subject, is never caught.

const tidy = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[\u2018\u2019]/g, "'").replace(/[\u201c\u201d]/g, '"').replace(/[®™]/g, '').toLowerCase().replace(/\s+/g, ' ').trim()
const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
/** A name as it stands in a headline: any punctuation or none between its words, whole words only. */
const nameRe = (names: string[]) => names.map((n) => tidy(n).split(/[^a-z0-9']+/).filter(Boolean).map(esc).join('[^a-z0-9]{1,3}')).filter((n) => n.length >= 3).sort((a, b) => b.length - a.length).join('|')

const ROLE = "(?:(?:lead|creative|game|art|narrative|publishing|comms|communications|former|veteran|[a-z]+) )?(?:lead writer|actor|star|dev|developer|director|boss|lead|writer|publisher|creator|producer|composer|designer|studio|chief|co-founder)"
const SAYS = "(?:says?|said|calls?|believes?|hopes?|thinks?|asks?|is hopeful|praises?|reacts?|hints?)"
/** Subjects that are the whole trade, not a game. */
const TRADE = /\b(?:games? industry|layoffs?|unioni[sz]\w*|gatekeeping|bioware's closure)\b/
/** Words that are a plain word or a film in a headline, where the game's name is the same word. */
const NOT_THE_GAME: Record<string, RegExp> = {
  control: /\bout of control\b/,
  peak: /\b(?:hits?|player|all-time|its|at) peak\b/,
  'among us': /\bwolf among us\b/,
  "marvel's wolverine": /\b(?:razer wolverine|deadpool (?:&|and) wolverine|marvel stars\b.*\bavengers)\b/,
}
const NEW_GAME = /\bis an? .* where\b|\b(?:brand-)?new (?:[a-z]+ ){0,2}(?:rpg|game|shooter|roguelike|metroidvania|soulslike|sim)\b|\bone of 20\d\d's\b|\bmeets [^'"]{3,40}['"] (?:shooter|rpg|game|sim|roguelike)\b|\bin [a-z0-9' ]+: [a-z0-9' ]+, a (?:[a-z0-9]+ ){0,3}(?:rpg|game|shooter)\b/
const CROSSOVER = /\b(?:crossover|collab(?:oration)?|chapter|dlc|warbond|skins?|event|season|update|patch|expansion|bundle|character)\b/
/** Later entries of a series that no store lists yet, so the longest-name rule can't know them. A story about one is not about the older game. */
const LATER_ENTRIES = ['god of war laufey', 'god of war: laufey', 'stellar blade: blood rain']
/** Games much written about that the feed has no page for, or not under the name headlines use; counted with `others`. */
const ALSO_KNOWN = ['The Witcher 4', 'Witcher 4', 'Devil May Cry 6', 'Crimson Desert', 'Red Dead Redemption 2', 'Alan Wake', 'GTA 6']

/**
 * @param names the game's published name and its aliases
 * @param others names of other games people write about (top 300 and the hand-kept games), to tell "God of War lead calls GTA 6…" from a story about God of War
 */
export const isAboutAnotherGame = (names: string[], title: string, others: string[] = []): boolean => {
  const t = tidy(title)
  const own = names.map(tidy)
  for (const n of own) if (NOT_THE_GAME[n]?.test(t) && !t.startsWith(n)) return true
  if (LATER_ENTRIES.some((e) => t.includes(e) && !own.includes(e))) return true
  const src = nameRe([...names, ...names.filter((n) => /^marvel['\u2019]s /i.test(n)).map((n) => n.replace(/^marvel['\u2019]s /i, ''))])
  if (!src) return false
  const G = `(?<![a-z0-9])(?:${src})(?![a-z0-9])`
  const has = (re: string) => new RegExp(re).test(t)
  // A comparison, or the game as a yardstick.
  if (has(`\\bforget ${G}`) || has(`\\bwhat if ${G} was\\b`) || has(`\\blooks? like another ${G}`)) return true
  // "X meets Y" is how a new game is described, and also how a crossover is told ("Tekken 8 Meets Final Fantasy in Clive DLC"): only the first is not this game's news.
  if ((has(`\\bmeets ${G}`) || has(`${G} meets\\b`)) && NEW_GAME.test(t) && !CROSSOVER.test(t)) return true
  if (has(`${G}[- ]style\\b`) || has(`${G} comparisons?\\b`) || has(`${G} approach\\b`) || has(`\\b(?:is|will be|basically) ${G} (?:for|with)\\b`)) return true
  if (has(`${G}(?:'s?)? (?:\\d+ )?(?:best )?(?:alternatives?|replacements?)\\b`) || has(`\\banother page from ${G}`) || has(`\\bamid (?:the )?(?:long )?wait for ${G}`)) return true
  if (has(`${G} (?:fans|players) (?:will want|should|need) to (?:keep|watch|try|play)\\b`)) return true
  // A person known for the game, and something else they did.
  const named = t.match(new RegExp(G, 'g'))?.length ?? 0
  if (named === 1 && has(`\\b(?:former|ex-?) ?${G} (?:leaders?|devs?|developers?|director|lead|boss|writer)\\b`) || has(`\\b\\d[\\d,]* hours in ${G}`)) return true
  const person = `${G}(?:'s)? (?:[a-z]+ )?${ROLE}s?(?:'s?)?`
  if (has(`${person} (?:new|next|upcoming) (?!update|patch|dlc|expansion|season)`) || has(`${person} .*\\b(?:his|her|their) (?:new|next) (?:game|rpg)\\b`)) return true
  if (has(`${person} (?:agreed|want)\\b.*\\b(?:game|rpg) next\\b`)) return true
  // "<Game> lead says <another game>…", "<another game>… says <Game> lead".
  const speaks = has(`${person} ${SAYS}\\b`) || has(`\\b(?:says|according to) (?:former )?${person}`) || has(`${person} says\\b`)
  const rest = t.replace(new RegExp(G, 'g'), ' # ')
  const o = nameRe([...others, ...ALSO_KNOWN].filter((x) => !own.includes(tidy(x)) && (/\s/.test(x.trim()) || /\d/.test(x))))
  const O = o ? `(?<![a-z0-9])(?:${o})(?![a-z0-9])` : ''
  const other = O ? new RegExp(O).test(rest) : false
  if (speaks && (other || TRADE.test(rest) || /\bnext (?:rpg|game)\b/.test(rest))) return true
  // A story that opens with another game and brings this one in to measure it against.
  if (O && new RegExp(`^(?:actually, |let's put |only )?(?:the )?${O}`).test(rest)) {
    const first = t.search(new RegExp(G))
    const before = t.slice(0, first), after = t.slice(first).replace(new RegExp(`^(?:${src})`), '')
    if (/\b(?:beat|catch|than|despite|about|from(?: [^.]*)?|many .*|sold .*[–—-]|perspective:) ?$/.test(before) || (/\band $/.test(before) && /^ inspired\b/.test(after))) return true
  }
  return false
}
