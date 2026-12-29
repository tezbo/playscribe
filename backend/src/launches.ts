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
export const contentLaunchesOf = (gameId: string, gameName: string, news: { title: string; date: string; verification?: string }[], today: string): ContentLaunch[] => {
  const floor = new Date(Date.parse(today) - 730 * 86400_000).toISOString().slice(0, 10)
  const seen = new Set<string>()
  const out: ContentLaunch[] = []
  for (const n of news) {
    if (n.verification !== 'official') continue
    const l = launchOf(gameId, n, today, gameName)
    if (!l || l.date < floor || seen.has(l.id) || seen.has(l.name.toLowerCase())) continue
    seen.add(l.id)
    seen.add(l.name.toLowerCase())
    out.push(l)
  }
  return out.sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : a.id.localeCompare(b.id))).slice(0, 5)
}
