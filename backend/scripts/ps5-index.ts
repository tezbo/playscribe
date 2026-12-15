// Rebuilds the app's bundled PS5 catalogue, ios/Playscribe/Resources/Data/ps5-index.json, from
// IGDB: every PS5 main game, remake, remaster, expanded game and port (editions folded away by
// version_parent = null), most popular first by IGDB page visits.
//
// Dates:
//   d  the game's own PS5 release. Only PS5 release_dates rows count; a full release beats
//      alpha/beta/early access; "patch release" rows (IGDB's next-gen upgrade patches) are not
//      releases and never count, nor are rows dated before the PS5 launch. No PS5 date means no
//      `d`, never another platform's date.
//   f  when `d` is early access (or alpha/beta), the later full PS4 release (IGDB often records the 1.0 on PS4 only).
//   q  how exact d is when it is not a day: month, quarter, year (d is the period's last day, as
//      IGDB stores it), or tbd when IGDB lists a PS5 release with no date. Absent means a day.
//   a  landscape key art (IGDB artworks image_id, textless key art first) for the app to
//      centre-crop to the square tile; absent when IGDB has none, and the app uses `c`.
//   s  the studio's square cover (IGDB "Square cover" artwork), shown as the tile as it is. Rare.
//   e  true when `d` is early access and there is no full release yet.
//   frq    how exact fr is when it is not a day (month, quarter, year); a year placeholder is the last day of the year.
//   ea fr  only for IGDB status "Early Access" (not Advanced Access, Beta or Alpha) before a later full release: `d` is then the first
//      playable day, and while the 1.0 is still ahead `ea` is that same day and `fr` the 1.0 day ("Early access since"/"Full release").
//      Both go once the 1.0 day arrives (the next index build); `d` stays the first playable day.
//   b  the PS4 release, only when it came before `d` (or there is no `d`): PS4 games play on PS5,
//      so this is when PS5 owners could first play it (Roblox: PS4 Oct 2023, native PS5 Apr 2026).
//   o  ow  the game's first release anywhere (ISO day) and the platform it came out on ("PC (Microsoft Windows)"). Only for a
//      game that is already out (o not in the future) and has no `d` and no `b` (a tbd PS5 listing included: ETS2), so the app can say
//      "Released on PC, <date>" instead of TBA (ETS2).
//   k  search aliases players type ("GTA V", "FF7", "COD"): IGDB alternative names plus franchise short forms (src/search-aliases.ts).
// Known IGDB gaps are corrected from scripts/ps5-date-overrides.json, each with its evidence.
// Cover tones already in the file are kept.
//
//   TWITCH_CLIENT_ID=… TWITCH_CLIENT_SECRET=… NODE_USE_ENV_PROXY=1 npm run ps5-index
//   npm run ps5-index -- --inspect 1020,17269     # print every PS5/PS4 release_dates row for these ids
//   npm run ps5-index -- --early-diagnostic       # read-only: list games whose earliest PS5 row (any status) is before `d`; writes nothing
import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { Igdb } from '../src/ingest/igdb.ts'
import { artworkFields, artworkOf, artworkTypes, squareCoverOf } from '../src/artwork.ts'
import { searchAliases } from '../src/search-aliases.ts'
import { PS5_LAUNCH, day, ps5DatesOf, problemsOf, type Override, type ReleaseDate } from '../src/ps5-dates.ts'

const OUT = new URL('../../ios/Playscribe/Resources/Data/ps5-index.json', import.meta.url)
const { TWITCH_CLIENT_ID, TWITCH_CLIENT_SECRET } = process.env
if (!TWITCH_CLIENT_ID || !TWITCH_CLIENT_SECRET) {
  console.error('TWITCH_CLIENT_ID and TWITCH_CLIENT_SECRET must be set. Nothing written.')
  process.exit(1)
}
const igdb = new Igdb(TWITCH_CLIENT_ID, TWITCH_CLIENT_SECRET)
const args = process.argv.slice(2)

const [ps5] = await igdb.query<{ id: number }>('platforms', 'fields id; where slug = "ps5"; limit 1;')
const [ps4] = await igdb.query<{ id: number }>('platforms', 'fields id; where slug = "ps4--1"; limit 1;')
if (!ps5 || !ps4) throw new Error('PS5 or PS4 platform not found')
const overrides = JSON.parse(readFileSync(new URL('./ps5-date-overrides.json', import.meta.url), 'utf8')) as Record<string, Override>
const statuses = await igdb.query<{ id: number; name: string }>('release_date_statuses', 'fields id,name; limit 50;')
const statusName = new Map(statuses.map((s) => [s.id, s.name]))
const formats = await igdb.query<{ id: number; format: string }>('date_formats', 'fields id,format; limit 50;')
const formatName = new Map(formats.map((f) => [f.id, f.format]))
const artworkType = await artworkTypes((e, b) => igdb.query(e, b))
const artOf = (rows: any) => artworkOf(rows, (i) => artworkType.get(i!))
const squareOf = (rows: any) => squareCoverOf(rows, (i) => artworkType.get(i!))

const platformName = new Map<number, string>()
for (let offset = 0; ; offset += 500) {
  const page = await igdb.query<{ id: number; name: string }>('platforms', `fields id,name; limit 500; offset ${offset};`)
  for (const p of page) platformName.set(p.id, p.name)
  if (page.length < 500) break
}

/** o/ow: see the header. Needs a game with nothing PS-side to show and a real release already behind it. */
const firstRelease = (g: { first_release_date?: number; release_dates?: ReleaseDate[] }, dates: { d?: string; b?: string }) => {
  const o = day(g.first_release_date)
  if (!o || dates.d || dates.b || o > new Date().toISOString().slice(0, 10)) return {}
  const first = (g.release_dates ?? []).filter((r) => r.date && r.platform).sort((a, c) => a.date! - c.date!)[0]
  const ow = first ? platformName.get(first.platform!) : undefined
  return ow ? { o, ow } : {}
}

const datesOf = (id: number, rows: ReleaseDate[] | undefined) =>
  ps5DatesOf(rows, { ps5: ps5.id, ps4: ps4.id }, (i) => statusName.get(i!), overrides[String(id)], (i) => formatName.get(i!))

// bug-psplus-games-missing-covers: what IGDB holds for PS Plus lineup titles the cover lookup could not match. Read-only.
//   npm run ps5-index -- --plus-covers "Amnesia: The Bunker|Tony Hawk's Pro Skater 3 + 4"
if (args.includes('--plus-covers')) {
  for (const name of args[args.indexOf('--plus-covers') + 1]!.split('|')) {
    const safe = name.replace(/["\\]/g, ' ').slice(0, 80)
    const rows = await igdb.query<any>('games', `fields name,game_type.type,cover.image_id,platforms.slug,first_release_date,version_parent; search "${safe}"; limit 12;`)
    console.log(`== ${name}`)
    for (const g of rows) console.log(`  ${g.id} ${g.name} | type=${g.game_type?.type ?? '-'} | cover=${g.cover?.image_id ?? 'none'} | platforms=${(g.platforms ?? []).map((p: any) => p.slug).join(',') || '-'} | first=${day(g.first_release_date) ?? '-'}${g.version_parent ? ' | version_parent=' + g.version_parent : ''}`)
  }
  process.exit(0)
}

if (args.includes('--inspect')) {
  const ids = args[args.indexOf('--inspect') + 1]!.split(',').map(Number)
  const rows = await igdb.query<any>('games', `fields name,first_release_date,release_dates.date,release_dates.platform,release_dates.status,release_dates.human,release_dates.release_region,release_dates.date_format,${artworkFields(artworkType)}; where id = (${ids.join(',')});`)
  for (const g of rows) {
    const { d, q, e, f, b } = datesOf(g.id, g.release_dates)
    const arts = (g.artworks ?? []).map((a: any) => `${a.image_id} ${a.width}x${a.height} ${artworkType.get(a.artwork_type) ?? a.artwork_type ?? '-'}`)
    console.log(`  artwork types: ${[...artworkType.values()].join(', ') || 'none'}; picked a=${artOf(g.artworks) ?? '-'} s=${squareOf(g.artworks) ?? '-'} from ${arts.join(' | ') || 'none'}`)
    console.log(`${g.id} ${g.name} first_release=${day(g.first_release_date)} → d=${d ?? '-'}${q ? ` (${q})` : ''}${e ? ' (early access)' : ''}${f ? ` f=${f}` : ''} b=${b ?? '-'}`)
    for (const r of (g.release_dates ?? []).filter((r: ReleaseDate) => r.platform === ps5.id || r.platform === ps4.id))
      console.log(`  ${r.platform === ps5.id ? 'PS5' : 'PS4'} ${day(r.date) ?? '-'}  ${r.human ?? ''}  status=${statusName.get(r.status!) ?? r.status ?? '-'} format=${formatName.get(r.date_format!) ?? '-'} region=${r.release_region ?? '-'}`)
  }
  process.exit(0)
}

const types = await igdb.query<{ id: number; type: string }>('game_types', 'fields id,type; limit 50;')
const typeIds = types.filter((t) => ['Main Game', 'Remake', 'Remaster', 'Expanded Game', 'Port'].includes(t.type)).map((t) => t.id)
const [visits] = await igdb.query<{ id: number }>('popularity_types', 'fields id; where name = "Visits"; limit 1;')
if (!visits) throw new Error('Visits popularity type not found')

const rankOf = new Map<number, number>()
for (let offset = 0; offset < 10000; offset += 500) {
  const page = await igdb.query<{ game_id: number }>('popularity_primitives', `fields game_id,value; where popularity_type = ${visits.id}; sort value desc; limit 500; offset ${offset};`)
  for (const p of page) if (!rankOf.has(p.game_id)) rankOf.set(p.game_id, rankOf.size + 1)
  if (page.length < 500) break
}

const old = existsSync(OUT) ? (JSON.parse(readFileSync(OUT, 'utf8')) as { games: { i: number; t?: string[] }[] }) : { games: [] }
const tones = new Map(old.games.filter((g) => g.t).map((g) => [g.i, g.t]))

const aliasesField = (g: { name: string; alternative_names?: { name: string }[] }) => {
  const k = searchAliases(g.name, (g.alternative_names ?? []).map((a) => a.name))
  return k.length ? { k } : {}
}
const earlyRows: { i: number; n: string; first: string; firstStatus: string; d: string }[] = []
const games: { i: number; n: string; d?: string; q?: string; e?: true; f?: string; b?: string; ea?: string; fr?: string; frq?: string; k?: string[]; o?: string; ow?: string; v?: string; p?: string; c?: string; a?: string; s?: string; t?: string[]; r: number }[] = []
for (let offset = 0; ; offset += 500) {
  const page = await igdb.query<any>(
    'games',
    `fields name,first_release_date,cover.image_id,${artworkFields(artworkType)},release_dates.date,release_dates.platform,release_dates.status,release_dates.date_format,` +
      'alternative_names.name,involved_companies.company.name,involved_companies.developer,involved_companies.publisher,total_rating_count;' +
      `where platforms = (${ps5.id}) & game_type = (${typeIds.join(',')}) & version_parent = null; sort id asc; limit 500; offset ${offset};`,
  )
  for (const g of page) {
    const company = (role: string) => (g.involved_companies ?? []).find((c: any) => c[role])?.company?.name
    const dates = datesOf(g.id, g.release_dates)
    if (dates.d) {
      const rows = (g.release_dates ?? []).filter((r: ReleaseDate) => r.platform === ps5.id && r.date && !/patch/i.test(statusName.get(r.status!) ?? '') && day(r.date)! >= PS5_LAUNCH).sort((a: ReleaseDate, b: ReleaseDate) => a.date! - b.date!)
      const first = rows[0]
      if (first && day(first.date)! < dates.d) earlyRows.push({ i: g.id, n: g.name, first: day(first.date)!, firstStatus: statusName.get(first.status!) ?? 'no status', d: dates.d })
    }
    games.push({ i: g.id, n: g.name, ...dates, ...firstRelease(g, dates), ...aliasesField(g), v: company('developer'), p: company('publisher'), c: g.cover?.image_id, a: artOf(g.artworks), s: squareOf(g.artworks), t: tones.get(g.id), r: g.total_rating_count ?? 0 })
  }
  if (page.length < 500) break
}
// bug-140: a game the feed tracks that the PS5 query above missed must still be found by search. A PS4 game (Stardew Valley, Monster Hunter: World)
// plays on PS5: it gets `b` only ("Plays on PS5 since"). One IGDB no longer lists on PS5 (The Witcher 3: Wild Hunt Remastered, unreleased) gets neither date
// and reads "Release date TBA". Never a PS5 release date. Only games in the feed's index are added, any type or edition.
//   npm run ps5-index -- --feed-index /path/to/feed/v1/index.json
if (args.includes('--feed-index')) {
  const feedGames = (JSON.parse(readFileSync(args[args.indexOf('--feed-index') + 1]!, 'utf8')) as { games: { igdbId?: number }[] }).games
  const have = new Set(games.map((g) => g.i))
  const wanted = [...new Set(feedGames.map((g) => g.igdbId).filter((i): i is number => typeof i === 'number' && !have.has(i)))]
  let added = 0
  for (let i = 0; i < wanted.length; i += 100) {
    const page = await igdb.query<any>(
      'games',
      `fields name,first_release_date,cover.image_id,${artworkFields(artworkType)},release_dates.date,release_dates.platform,release_dates.status,release_dates.date_format,` +
        'alternative_names.name,involved_companies.company.name,involved_companies.developer,involved_companies.publisher,total_rating_count;' +
        `where id = (${wanted.slice(i, i + 100).join(',')}); limit 100;`,
    )
    for (const g of page) {
      const company = (role: string) => (g.involved_companies ?? []).find((c: any) => c[role])?.company?.name
      const dates = datesOf(g.id, g.release_dates)
      // A game with a PS5 date still missed the query above when IGDB folds it into another game as a version (The Witcher 3: Wild Hunt Remastered): it keeps its own dates.
      games.push({ i: g.id, n: g.name, ...dates, ...firstRelease(g, dates), ...aliasesField(g), v: company('developer'), p: company('publisher'), c: g.cover?.image_id, a: artOf(g.artworks), s: squareOf(g.artworks), t: tones.get(g.id), r: g.total_rating_count ?? 0 })
      added++
    }
  }
  console.log(`feed-index: ${added} PS4-only games with feed coverage added (${wanted.length} feed games were not on the PS5 list)`)
}
if (args.includes('--early-diagnostic')) {
  const today = new Date().toISOString().slice(0, 10)
  console.log(`early-diagnostic: ${earlyRows.length} of ${games.length} games have a PS5 row (any status) before their index date d`)
  console.log(`  of those, d is still in the future for ${earlyRows.filter((r) => r.d > today).length}`)
  for (const r of earlyRows.sort((a, b) => b.d.localeCompare(a.d))) console.log(`  ${r.i} ${r.n}: first PS5 row ${r.first} (${r.firstStatus}), index d ${r.d}`)
  process.exit(0)
}
games.sort((a, b) => (rankOf.get(a.i) ?? Infinity) - (rankOf.get(b.i) ?? Infinity) || b.r - a.r)

const problems = problemsOf(games)
if (problems.length) {
  console.error(problems.join('\n') + '\nNothing written.')
  process.exit(1)
}

const index = {
  fetchedAt: new Date().toISOString(),
  count: games.length,
  games: games.map(({ r: _r, ...g }) => Object.fromEntries(Object.entries(g).filter(([, v]) => v !== undefined))),
}
writeFileSync(OUT, JSON.stringify(index) + '\n')
console.log(`wrote ${OUT.pathname}: ${games.length} games, ${games.filter((g) => !g.d).length} without a PS5 date, ${games.filter((g) => g.e).length} in early access, ${games.filter((g) => g.f).length} early access then full, ${games.filter((g) => g.a).length} with key art, ${games.filter((g) => g.s).length} with a square cover`)
