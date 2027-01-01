// Writes the basics every game page starts from, so no game opens to a blank page (Terry,
// 2026-10-26): IGDB's description and storyline, genres, first release, and its videos with the
// launch trailer first. One file per shard, v1/info/<igdbId % 100>.json on the feed branch, covering
// every game in the bundled PS5 catalogue (same selection as scripts/ps5-index.ts).
//
//   TWITCH_CLIENT_ID=… TWITCH_CLIENT_SECRET=… npm run game-info -- <outDir>
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { Igdb } from '../src/ingest/igdb.ts'
import { similarOf, type SimilarGame } from '../src/similar.ts'
import { isUrl } from '../src/contract.ts'
import { mergeInfoLinks, type InfoLinks } from '../src/infoLinks.ts'
import { registry, steamAppIdOf } from '../src/registry.ts'
import { basicsOf, type IgdbBasics } from '../src/igdbBasics.ts'
import { artworkTypes } from '../src/artwork.ts'
import { stillsOf, type Still } from '../src/stills.ts'
import { exportWorld, loadWorldFiles, type WorldEntry } from '../src/world.ts'
import { videoRank } from '../src/videoOrder.ts'
import { namedVideos, readVideoTitles } from '../src/videoTitles.ts'
import { USER_AGENT } from '../src/http.ts'

const { TWITCH_CLIENT_ID, TWITCH_CLIENT_SECRET } = process.env
const outDir = process.argv[2]
if (!TWITCH_CLIENT_ID || !TWITCH_CLIENT_SECRET || !outDir) {
  console.error('Usage: TWITCH_CLIENT_ID=… TWITCH_CLIENT_SECRET=… npm run game-info -- <outDir>. Nothing written.')
  process.exit(1)
}
const igdb = new Igdb(TWITCH_CLIENT_ID, TWITCH_CLIENT_SECRET)
const SHARDS = 100

export interface GameInfo {
  summary?: string
  storyline?: string
  genres?: string[]
  firstRelease?: string
  /** YouTube videos, launch trailer first, then other trailers, then the rest. */
  videos?: { youtubeId: string; name: string }[]
  /** The game's official website, and the page its patch notes are posted on. Opened in the browser. Optional `trophies` and
   * `maps` (registry only) feed Companion's link rows. */
  links?: InfoLinks
  /** IGDB similar_games, at most 8, for the "Similar games" row. */
  similar?: SimilarGame[]
  /** IGDB game modes, themes, franchise names and time to beat (hours), as IGDB has them. Absent where IGDB has nothing. */
  modes?: IgdbBasics['modes']
  themes?: IgdbBasics['themes']
  franchises?: IgdbBasics['franchises']
  timeToBeat?: IgdbBasics['timeToBeat']
  /** IGDB screenshots then key art for the World reel: image ids with their kind, at most 12. Absent where IGDB has none. */
  stills?: Still[]
  /** IGDB collections and franchises the game belongs to: ids "c<id>" / "f<id>" with their names. The feed joins games of one series by id. */
  series?: { id: string; name: string }[]
  /** World-lite entries for Companion (setting and opening premise), from src/sources/world/. Absent where we have none; sources stay in the repo. */
  world?: WorldEntry[]
}

// Patch notes page: the registry's official PS5 news page (a web page, not a feed), else the game's Steam news.
const steamNews = (id: number) => `https://store.steampowered.com/news/app/${id}`
const worldByIgdb = new Map<number, WorldEntry[]>()
for (const f of loadWorldFiles()) {
  const igdbId = (registry.games as Record<string, { igdbId?: number }>)[f.game]?.igdbId
  if (igdbId) worldByIgdb.set(igdbId, exportWorld(f))
}
const registryNotes = new Map<number, string | null>()
const registryLinks = new Map<number, InfoLinks>()
for (const g of Object.values(registry.games)) {
  if (!g.igdbId) continue
  if (g.links) registryLinks.set(g.igdbId, g.links)
  const page = g.sources.find((s) => s.trust === 'official' && s.kind === 'html' && s.platforms.includes('ps5'))
  const steam = g.sources.map(steamAppIdOf).find((x) => x)
  const url = page?.url ?? (steam && !g.steamIsPcPort ? steamNews(steam) : undefined)
  // A PC port's Steam news says nothing about PS5, so it gets no Steam fallback.
  if (url || g.steamIsPcPort) registryNotes.set(g.igdbId, url ?? null)
}
const linksOf = (g: any): GameInfo['links'] => {
  const sites: { url: string; type?: number; category?: number }[] = g.websites ?? []
  // IGDB sometimes holds a malformed URL (spaces, junk); one bad value would stop the 0.2.0 app decoding the whole shard.
  const official = sites.find((w) => (w.type ?? w.category) === 1 && isUrl(w.url))?.url
  const steamId = sites.map((w) => w.url?.match(/store\.steampowered\.com\/app\/(\d+)/)?.[1]).find((x) => x)
  const patchNotes = registryNotes.has(g.id) ? registryNotes.get(g.id) ?? undefined : steamId ? steamNews(Number(steamId)) : undefined
  return mergeInfoLinks(registryLinks.get(g.id), { official, patchNotes })
}


const [ps5] = await igdb.query<{ id: number }>('platforms', 'fields id; where slug = "ps5"; limit 1;')
const types = await igdb.query<{ id: number; type: string }>('game_types', 'fields id,type; limit 50;')
const typeIds = types.filter((t) => ['Main Game', 'Remake', 'Remaster', 'Expanded Game', 'Port'].includes(t.type)).map((t) => t.id)
if (!ps5 || !typeIds.length) throw new Error('PS5 platform or game types not found')

const artTypes = await artworkTypes((e, b) => igdb.query(e, b))
const typeName = (id: number | undefined) => (id == null ? undefined : artTypes.get(id))

const shards: Record<string, GameInfo>[] = Array.from({ length: SHARDS }, () => ({}))
let n = 0
const seen = new Set<number>()
const FIELDS =
  'fields summary,storyline,genres.name,first_release_date,videos.video_id,videos.name,websites.url,websites.type,similar_games.name,similar_games.cover.image_id,game_modes.name,themes.name,franchises.name,franchises.id,collections.name,collections.id,screenshots.image_id,screenshots.width,screenshots.height,artworks.image_id,artworks.width,artworks.height' + (artTypes.size ? ',artworks.artwork_type;' : ';')

const seriesRefsOf = (g: any): { id: string; name: string }[] | undefined => {
  const refs = [
    ...(g.collections ?? []).map((c: any) => ({ id: `c${c.id}`, name: c.name })),
    ...(g.franchises ?? []).map((f: any) => ({ id: `f${f.id}`, name: f.name })),
  ].filter((r) => Number.isInteger(Number(r.id.slice(1))) && typeof r.name === 'string' && r.name.trim())
  return refs.length ? refs : undefined
}

const addPage = async (page: any[], label: string) => {
  // Time to beat is its own IGDB endpoint, keyed by game id.
  const ttb = new Map<number, any>()
  for (let i = 0; i < page.length; i += 500) {
    const ids = page.slice(i, i + 500).map((g: any) => g.id)
    // An IGDB error here costs only the time to beat for these games; it never stops the weekly run.
    try {
      for (const row of await igdb.query<any>('game_time_to_beats', `fields game_id,hastily,normally,completely; where game_id = (${ids.join(',')}); limit 500;`)) ttb.set(row.game_id, row)
    } catch (e) {
      console.error(`game-info: time to beat skipped for ${label}: ${(e as Error).message}`)
    }
  }
  for (const g of page) {
    const videos = (g.videos ?? [])
      .filter((v: any) => v.video_id)
      .map((v: any, i: number) => ({ youtubeId: v.video_id as string, name: (v.name as string) ?? 'Trailer', i }))
      .sort((a: any, b: any) => videoRank(a.name) - videoRank(b.name) || a.i - b.i)
      .slice(0, 10)
      .map(({ youtubeId, name }: any) => ({ youtubeId, name }))
    const info: GameInfo = {
      summary: g.summary || undefined,
      storyline: g.storyline || undefined,
      genres: g.genres?.map((x: any) => x.name),
      firstRelease: g.first_release_date ? new Date(g.first_release_date * 1000).toISOString().slice(0, 10) : undefined,
      videos: videos.length ? videos : undefined,
      links: linksOf(g),
      similar: similarOf(g.similar_games, g.id),
      ...basicsOf(g, ttb.get(g.id)),
      series: seriesRefsOf(g),
      world: worldByIgdb.get(g.id),
      stills: (() => { const st = stillsOf(g.screenshots, g.artworks, typeName); return st.length ? st : undefined })(),
    }
    shards[g.id % SHARDS]![g.id] = JSON.parse(JSON.stringify(info))
    seen.add(g.id)
    n++
  }
}

for (let offset = 0; ; offset += 500) {
  const page = await igdb.query<any>(
    'games',
    FIELDS + `where platforms = (${ps5.id}) & game_type = (${typeIds.join(',')}) & version_parent = null; sort id asc; limit 500; offset ${offset};`,
  )
  await addPage(page, `page at offset ${offset}`)
  if (page.length < 500) break
}

// A game we track that IGDB does not list on PS5 (a PC or Switch release we follow for its PS5 update) still gets its basics,
// so its page is never blank. Looked up by id; a failed lookup is logged and costs only those games.
// Games added by a person (source on add) are in the published index, not the registry, so the index counts too.
const indexIds: number[] = []
try {
  for (const g of JSON.parse(readFileSync(join(outDir, 'v1', 'index.json'), 'utf8')).games ?? []) if (Number.isInteger(g?.igdbId)) indexIds.push(g.igdbId)
} catch {
  // No published index yet (first run): the registry alone.
}
const tracked = [...new Set([...Object.values(registry.games).map((g) => g.igdbId), ...indexIds].filter((x): x is number => !!x && !seen.has(x)))]
for (let i = 0; i < tracked.length; i += 100) {
  const ids = tracked.slice(i, i + 100)
  try {
    await addPage(await igdb.query<any>('games', FIELDS + `where id = (${ids.join(',')}); limit 100;`), `tracked games at ${i}`)
  } catch (e) {
    console.error(`game-info: tracked games at ${i} skipped: ${(e as Error).message}`)
  }
}
console.log(`game-info: ${tracked.length} tracked games were not on IGDB's PS5 list; looked up by id`)

// bug-319: for the games with a News file, a video's own title names it ("Release Trailer", not "Trailer") and shows one made for another platform.
// A title that can't be read leaves the row as it is, so this never costs a game its videos.
try {
  const named = (JSON.parse(readFileSync(join(outDir, 'v1', 'index.json'), 'utf8')).games as { id: string; igdbId?: number; name: string }[])
    .flatMap((g) => { const info = g.igdbId ? shards[g.igdbId % SHARDS]![g.igdbId] : undefined; return info?.videos && existsSync(join(outDir, 'v1', 'news', `${g.id}.json`)) ? [{ name: g.name, info }] : [] })
  const ids = named.flatMap((g) => g.info.videos!.map((v) => v.youtubeId))
  const titles = await readVideoTitles(ids, fetch, USER_AGENT)
  for (const g of named) g.info.videos = namedVideos(g.info.videos!, g.name, titles)
  console.log(`game-info: read ${titles.size} of ${new Set(ids).size} video titles for ${named.length} games; rows still named only "Trailer": ${named.flatMap((g) => g.info.videos!).filter((v) => v.name === 'Trailer').length}`)
} catch (e) {
  console.error(`game-info: video names skipped: ${(e as Error).message}`)
}
for (const s of shards) for (const g of Object.values(s)) g.videos = g.videos?.slice(0, 6)

const dir = join(outDir, 'v1', 'info')
mkdirSync(dir, { recursive: true })
shards.forEach((games, i) => writeFileSync(join(dir, `${i}.json`), JSON.stringify({ games }) + '\n'))
console.log(`wrote ${SHARDS} info shards for ${n} games`)
// s-11a: how many games have enough stills for the reel (5 or more); the top-300 is the measure everywhere else.
try {
  const top = new Set<number>(JSON.parse(readFileSync(new URL('./ps5-coverage-top300.json', import.meta.url), 'utf8')).ids)
  const inIndex = JSON.parse(readFileSync(join(outDir, 'v1', 'index.json'), 'utf8')).games.filter((g: any) => top.has(g.igdbId)).map((g: any) => g.igdbId as number)
  const stillsOfId = (id: number) => shards[id % SHARDS]?.[id]?.stills?.length ?? 0
  console.log(`game-info: top-300 games with 5 or more stills: ${inIndex.filter((id: number) => stillsOfId(id) >= 5).length} of ${inIndex.length}; all games: ${shards.flatMap((s) => Object.values(s)).filter((g) => (g.stills?.length ?? 0) >= 5).length} of ${n}`)
} catch (e) {
  console.error(`game-info: stills count skipped: ${(e as Error).message}`)
}
