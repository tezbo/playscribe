// s-news-quiet-02-series-feed: a game's "From the series" stories. The series come from IGDB's collections and franchises
// (info shard `series`: [{ id, name }], ids "c<collection>" / "f<franchise>"). A game gets the stories of the games that share its
// narrowest series that has any story in the last 60 days, never an umbrella brand (Marvel, Disney and the like), never its own.
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import type { DB } from './db.ts'
import { isDealStory } from './newsRank.ts'
import { newsVerification } from './store.ts'
import { decodeAll } from './ingest/notes.ts'

export interface SeriesRef {
  id: string
  name: string
}

export const SERIES_DAYS = 60
export const SERIES_MAX = 20

const plain = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim()

/** Brands too wide to be a game's own series: one of them would fill a game's News with unrelated games. Exact names only, so
 *  "Marvel's Spider-Man" stays a series. */
export const UMBRELLA = new Set(
  ['Marvel', 'Marvel Universe', 'Marvel Cinematic Universe', 'Marvel Comics', 'DC', 'DC Comics', 'DC Universe', 'Disney', 'Disney Classics', 'Disney Pixar', 'Pixar', 'Toy Story', 'LEGO', 'Star Wars', 'Nickelodeon', 'Looney Tunes', 'Warner Bros.', 'The Simpsons', 'Transformers', 'Teenage Mutant Ninja Turtles', 'Tom Clancy’s', 'Tom Clancy'].map(plain),
)
export const isUmbrella = (name: string) => UMBRELLA.has(plain(name))

export interface SeriesStory {
  gameId: string
  gameName: string
  title: string
  date: string
  url: string
  verification: 'official' | 'reported'
}

/** igdbId -> its series, from the info shards under `<root>/info` (root is the feed's v1 folder; the last weekly refresh). Empty where there are none. */
export const loadSeries = (root: string): Map<number, SeriesRef[]> => {
  const dir = join(root, 'info')
  const out = new Map<number, SeriesRef[]>()
  if (!existsSync(dir)) return out
  for (const f of readdirSync(dir).filter((x) => /^\d+\.json$/.test(x))) {
    try {
      const shard = JSON.parse(readFileSync(join(dir, f), 'utf8')) as { games?: Record<string, { series?: SeriesRef[] }> }
      for (const [id, g] of Object.entries(shard.games ?? {})) if (Array.isArray(g.series) && g.series.length) out.set(Number(id), g.series.filter((s) => typeof s?.id === 'string' && typeof s?.name === 'string'))
    } catch {
      // A shard that does not parse costs only its games their series stories.
    }
  }
  return out
}

/** Builds the lookup once per export: gameId -> the series stories to publish with its news (absent when none). */
export const seriesStoriesFor = (db: DB, series: Map<number, SeriesRef[]>, now = new Date()) => {
  if (!series.size) return () => undefined as { name: string; items: SeriesStory[] } | undefined
  const since = new Date(now.getTime() - SERIES_DAYS * 86400_000).toISOString()
  const games = db.prepare('SELECT id, name, igdb_id AS igdbId FROM games WHERE igdb_id IS NOT NULL').all() as { id: string; name: string; igdbId: number }[]
  const byIgdb = new Map(games.map((g) => [g.igdbId, g]))
  const byId = new Map(games.map((g) => [g.id, g]))
  const rows = db
    .prepare('SELECT game_id AS gameId, title, published_at AS date, url, source_id AS sourceId FROM news WHERE published_at >= ? ORDER BY published_at DESC, url')
    .all(since) as { gameId: string; title: string; date: string; url: string; sourceId: string }[]
  for (const r of rows) r.title = decodeAll(r.title)
  const storiesOf = new Map<string, typeof rows>()
  for (const r of rows) if (!isDealStory(r.title)) (storiesOf.get(r.gameId) ?? storiesOf.set(r.gameId, []).get(r.gameId)!).push(r)
  const members = new Map<string, number[]>()
  for (const [igdbId, refs] of series) for (const r of refs) if (!isUmbrella(r.name)) (members.get(r.id) ?? members.set(r.id, []).get(r.id)!).push(igdbId)
  return (gameId: string) => {
    const me = byId.get(gameId)
    if (!me) return undefined
    const refs = (series.get(me.igdbId) ?? []).filter((r) => !isUmbrella(r.name) && (members.get(r.id)?.length ?? 0) > 1)
    // Narrowest first (fewest games), a collection before a franchise of the same size.
    refs.sort((a, b) => (members.get(a.id)!.length - members.get(b.id)!.length) || a.id.localeCompare(b.id))
    for (const ref of refs) {
      const items: SeriesStory[] = []
      for (const igdbId of members.get(ref.id)!) {
        const sib = byIgdb.get(igdbId)
        if (!sib || sib.id === gameId) continue
        for (const s of storiesOf.get(sib.id) ?? []) items.push({ gameId: sib.id, gameName: sib.name, title: s.title, date: s.date, url: s.url, verification: newsVerification(s.sourceId) })
      }
      if (items.length) {
        const own = new Set((storiesOf.get(gameId) ?? []).map((s) => s.url))
        const seen = new Set<string>()
        const list = items.filter((i) => !own.has(i.url) && !seen.has(i.url) && seen.add(i.url)).sort((a, b) => b.date.localeCompare(a.date) || a.url.localeCompare(b.url)).slice(0, SERIES_MAX)
        if (list.length) return { name: ref.name, items: list }
      }
    }
    return undefined
  }
}
