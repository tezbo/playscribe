// bug-211 / news-archive-sitemaps (ARCHIVE_DAYS = 180: a story from the summer still tells a player something about the game): the outlets' rolling RSS feeds hold a few days, so a game the press covered last month shows
// one story or none. Each allowed outlet also publishes a sitemap of its articles (dated links). Once a day we read it at the
// site's Crawl-delay and keep the articles that name a game with under 3 stories: link and date from the sitemap, and a title
// made from the link's own words (the game's name restored to its real spelling). No article page is read. Never a source name.
import type { DB } from '../db.ts'
import type { FetchFn } from '../http.ts'
import { allowedByRobots, getText } from '../http.ts'
import { matchesGame } from './pipeline.ts'
import { isDealStory } from '../newsRank.ts'
import * as store from '../store.ts'
import registry from '../sources/registry.json' with { type: 'json' }

export const ARCHIVE_DAYS = 180
export const ARCHIVE_MIN_STORIES = 3
export const ARCHIVE_MAX_PER_GAME = 6
const DAILY_MS = 22 * 3600 * 1000

export interface Outlet {
  /** Registry id of the outlet's RSS source: its news rows keep that id, so they carry the same "reported" tag. */
  sourceId: string
  /** The sitemaps to read, newest first, given today. */
  sitemaps: (fetchFn: FetchFn, now: Date) => Promise<string[]>
  /** Article paths worth a headline (not tags, authors, reviews pages). */
  pathOk: RegExp
}

export const OUTLETS: Outlet[] = [
  {
    sourceId: 'pushsquare-news',
    sitemaps: async (_f, now) => [`https://www.pushsquare.com/sitemap.articles.${now.getUTCFullYear()}.xml`],
    pathOk: /^\/(?:news\/\d{4}\/\d{2}|features|guides)\/[^/]+$/,
  },
  {
    sourceId: 'vgc-news',
    // The newest post-sitemap holds about five weeks; the one before it fills the 60 days.
    sitemaps: async (fetchFn) => {
      const idx = urlsOf(await getText(fetchFn, 'https://www.videogameschronicle.com/sitemap.xml', { accept: 'application/xml' }))
      const posts = idx
        .map((u) => ({ u: u.loc, n: Number(/post-sitemap(\d*)\.xml$/.exec(u.loc)?.[1] ?? NaN) || (/post-sitemap\.xml$/.test(u.loc) ? 1 : 0) }))
        .filter((x) => x.n > 0)
        .sort((a, b) => b.n - a.n)
      return posts.slice(0, 2).map((x) => x.u)
    },
    pathOk: /^\/(?:news|features|guide)\/[^/]+\/?$/,
  },
]

/** <loc> and <lastmod> of each <url> (or <sitemap>) in a sitemap file. */
export const urlsOf = (xml: string) => {
  const out: { loc: string; lastmod: string | null }[] = []
  for (const m of xml.matchAll(/<(?:url|sitemap)>([\s\S]*?)<\/(?:url|sitemap)>/g)) {
    const body = m[1] ?? ''
    const loc = /<loc>\s*([^<\s]+)\s*<\/loc>/.exec(body)?.[1]
    if (loc) out.push({ loc, lastmod: /<lastmod>\s*([^<\s]+)\s*<\/lastmod>/.exec(body)?.[1] ?? null })
  }
  return out
}

const CAPS: Record<string, string> = { ps5: 'PS5', ps4: 'PS4', ps: 'PS', pc: 'PC', gta: 'GTA', dlc: 'DLC', ai: 'AI', uk: 'UK', us: 'US', vr: 'VR', tv: 'TV', fps: 'FPS', rpg: 'RPG', hd: 'HD', xbox: 'Xbox', switch: 'Switch' }

/** A headline from a link's last words: "god-of-war-ragnarok-hits-ps5" -> "God of War Ragnarök hits PS5" (the matched name restored). */
export const titleFromSlug = (slug: string, game: { name: string }, aliases: string[] = []) => {
  const text = slug.replace(/\.[a-z]+$/, '').replace(/-+/g, ' ').trim().toLowerCase()
  const plain = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim()
  let out = text
  for (const name of [game.name, ...aliases]) {
    const p = plain(name)
    if (p.length < 3) continue
    const i = ` ${out} `.indexOf(` ${p} `)
    if (i >= 0) {
      out = `${out.slice(0, i)}\u0000${out.slice(i + p.length)}`.replace(/^\s+/, '')
      out = out.replace('\u0000', name)
      break
    }
  }
  const words = out.split(' ').map((w) => CAPS[w] ?? w)
  const s = words.join(' ')
  return s.charAt(0).toUpperCase() + s.slice(1)
}

/** Stories per game in the last ARCHIVE_DAYS that are not deals: the games under ARCHIVE_MIN_STORIES are the ones that need the archive. */
export const needyGames = <G extends { id: string; name: string }>(db: DB, games: G[], now = new Date()) => {
  const since = new Date(now.getTime() - ARCHIVE_DAYS * 86400_000).toISOString()
  return games.filter((g) => {
    const rows = db.prepare('SELECT title FROM news WHERE game_id = ? AND published_at >= ?').all(g.id, since) as { title: string }[]
    return rows.filter((r) => !isDealStory(r.title)).length < ARCHIVE_MIN_STORIES
  })
}

export interface ArchiveSummary {
  read: string[]
  added: number
  skipped: string[]
  errors: { sourceId: string; error: string }[]
}

/** One archive pass over the given outlets. Exported with the outlet list injected so a test can run the whole path. */
export const readArchives = async (
  deps: { db: DB; fetchFn: FetchFn; log?: (m: string) => void },
  games: { id: string; name: string }[],
  opts: { force?: boolean; now?: Date; outlets?: Outlet[] } = {},
): Promise<ArchiveSummary> => {
  const now = opts.now ?? new Date()
  const sum: ArchiveSummary = { read: [], added: 0, skipped: [], errors: [] }
  const need = needyGames(deps.db, games, now)
  if (!need.length) return sum
  const perGame = new Map<string, number>()
  const cutoff = now.getTime() - ARCHIVE_DAYS * 86400_000
  for (const o of opts.outlets ?? OUTLETS) {
    const stateId = `${o.sourceId}-archive`
    const st = deps.db.prepare('SELECT last_fetched_at, blocked FROM source_state WHERE source_id = ?').get(stateId) as { last_fetched_at: string | null; blocked: number } | undefined
    if (!opts.force && st?.last_fetched_at && now.getTime() - Date.parse(st.last_fetched_at) < DAILY_MS) {
      sum.skipped.push(stateId)
      continue
    }
    const record = (status: number, error: string | null) =>
      deps.db
        .prepare(
          `INSERT INTO source_state (source_id, last_fetched_at, last_status, last_error, blocked, fail_streak, last_ok_at)
             VALUES (?1, ?2, ?3, ?4, 0, CASE WHEN ?3 = 200 THEN 0 ELSE 1 END, CASE WHEN ?3 = 200 THEN ?2 END)
           ON CONFLICT (source_id) DO UPDATE SET last_fetched_at = excluded.last_fetched_at, last_status = excluded.last_status,
             last_error = excluded.last_error, fail_streak = CASE WHEN excluded.last_status = 200 THEN 0 ELSE fail_streak + 1 END,
             last_ok_at = COALESCE(excluded.last_ok_at, last_ok_at)`,
        )
        .run(stateId, now.toISOString(), status, error)
    try {
      const maps = await o.sitemaps(deps.fetchFn, now)
      for (const url of maps) {
        if (!(await allowedByRobots(deps.fetchFn, url))) throw new Error(`disallowed by robots.txt: ${url}`)
        sum.read.push(url)
        for (const { loc, lastmod } of urlsOf(await getText(deps.fetchFn, url, { accept: 'application/xml' }))) {
          const u = new URL(loc)
          const at = lastmod ? Date.parse(lastmod) : NaN
          if (!o.pathOk.test(u.pathname) || !Number.isFinite(at) || at < cutoff || at > now.getTime() + 86400_000) continue
          const slug = u.pathname.replace(/\/$/, '').split('/').pop() ?? ''
          const text = slug.replace(/-+/g, ' ')
          for (const g of need) {
            const reg = (registry as any).games?.[g.id]
            if ((perGame.get(g.id) ?? 0) >= ARCHIVE_MAX_PER_GAME) continue
            if (!matchesGame(g.name, text, { aliases: reg?.aliases, exclude: reg?.exclude })) continue
            const title = titleFromSlug(slug, g, reg?.aliases)
            if (isDealStory(title)) continue
            const r = store.addNews(deps.db, g.id, { url: loc, title, publishedAt: new Date(at).toISOString(), sourceId: o.sourceId })
            if (r.changes) {
              sum.added++
              perGame.set(g.id, (perGame.get(g.id) ?? 0) + 1)
            }
          }
        }
      }
      record(200, null)
    } catch (e) {
      record(0, (e as Error).message)
      sum.errors.push({ sourceId: stateId, error: (e as Error).message })
    }
  }
  if (sum.added) deps.log?.(`news archive: ${sum.added} older stories added from ${sum.read.length} sitemap files`)
  return sum
}
