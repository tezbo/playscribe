import steamLinks from '../sources/steam-links.json' with { type: 'json' }
import { USER_AGENT, type FetchFn } from '../http.ts'
import { artworkFields, artworkOf, artworkTypes, squareCoverOf } from '../artwork.ts'
import overrides from '../../scripts/ps5-date-overrides.json' with { type: 'json' }
import { PS5_LAUNCH, earlyAccessOf, releaseDateOf, type Precision } from '../ps5-dates.ts'

/** Bump when the rules that turn IGDB rows into a game's dates change: the pipeline then asks IGDB again once for every game. */
/** The Steam app id in a store-page URL among a game's IGDB websites, if there is one. */
export const steamAppIdFromWebsites = (websites: { url?: string }[] | undefined): number | null => {
  for (const w of websites ?? []) {
    const m = w.url?.match(/^https?:\/\/store\.steampowered\.com\/app\/(\d+)/i)
    if (m) return Number(m[1])
  }
  return null
}

export const IGDB_REV = 2

// IGDB, through a Twitch app token. Called only from the server: IGDB refuses browser calls and
// the client secret must never reach the app. The limit is 4 requests a second.
export interface IgdbGame {
  igdbId: number
  slug: string
  name: string
  coverImageId: string | null
  /** Landscape key art for the square tile; '' when IGDB has none. */
  artworkImageId: string
  squareCoverImageId: string | null
  ps5Release: string | null
  ps5ReleasePrecision: Precision | null
  eaSince: string | null
  fullRelease: string | null
  fullReleasePrecision: Precision | null
  firstRelease: string | null
  steamAppId: number | null
  onPs5: boolean
}

const day = (s?: number) => (s ? new Date(s * 1000).toISOString().slice(0, 10) : null)
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms))

export class Igdb {
  private token: { value: string; expiresAt: number } | null = null
  private ids: { steam: number; ps5: number; status: Map<number, string>; format: Map<number, string>; artwork: Map<number, string>; fields: string } | null = null
  private last = 0

  constructor(
    private readonly clientId: string,
    private readonly clientSecret: string,
    private readonly fetchFn: FetchFn = fetch,
  ) {
    // Pasted secrets often carry a trailing newline or space, which Twitch rejects.
    this.clientId = clientId.trim()
    this.clientSecret = clientSecret.trim()
  }

  private async auth() {
    if (this.token && Date.now() < this.token.expiresAt - 60_000) return this.token.value
    const r = await this.fetchFn(
      `https://id.twitch.tv/oauth2/token?client_id=${encodeURIComponent(this.clientId)}&client_secret=${encodeURIComponent(this.clientSecret)}&grant_type=client_credentials`,
      { method: 'POST', headers: { 'user-agent': USER_AGENT } },
    )
    if (!r.ok) throw new Error(`Twitch token ${r.status}: ${await r.text()}`)
    const t = (await r.json()) as { access_token: string; expires_in: number }
    this.token = { value: t.access_token, expiresAt: Date.now() + t.expires_in * 1000 }
    return t.access_token
  }

  async query<T>(endpoint: string, body: string, attempt = 0): Promise<T[]> {
    const wait = this.last + 260 - Date.now()
    if (wait > 0) await sleep(wait)
    this.last = Date.now()
    const r = await this.fetchFn(`https://api.igdb.com/v4/${endpoint}`, {
      method: 'POST',
      headers: { 'user-agent': USER_AGENT, 'Client-ID': this.clientId, Authorization: `Bearer ${await this.auth()}`, Accept: 'application/json' },
      body,
    })
    if (r.status === 429 && attempt < 3) {
      await sleep(1000 * (attempt + 1))
      return this.query(endpoint, body, attempt + 1)
    }
    if (r.status === 401 && attempt < 1) {
      this.token = null
      return this.query(endpoint, body, attempt + 1)
    }
    if (!r.ok) throw new Error(`IGDB ${endpoint} ${r.status}: ${await r.text()}`)
    return r.json() as Promise<T[]>
  }

  private async lookups() {
    if (this.ids) return this.ids
    const [steam] = await this.query<{ id: number }>('external_game_sources', 'fields id; where name = "Steam"; limit 1;')
    const [ps5] = await this.query<{ id: number }>('platforms', 'fields id; where slug = "ps5"; limit 1;')
    if (!steam || !ps5) throw new Error('IGDB: Steam source or PS5 platform not found')
    const statuses = await this.query<{ id: number; name: string }>('release_date_statuses', 'fields id,name; limit 50;')
    const formats = await this.query<{ id: number; format: string }>('date_formats', 'fields id,format; limit 50;')
    const artwork = await artworkTypes((e, b) => this.query(e, b))
    this.ids = {
      steam: steam.id,
      ps5: ps5.id,
      status: new Map(statuses.map((x) => [x.id, x.name])),
      format: new Map(formats.map((x) => [x.id, x.format])),
      artwork,
      fields: `${Igdb.FIELDS},${artworkFields(artwork)};`,
    }
    return this.ids
  }

  private static FIELDS = 'fields name,slug,first_release_date,cover.image_id,platforms,release_dates.date,release_dates.platform,release_dates.status,release_dates.date_format,external_games.uid,external_games.external_game_source,websites.url'

  private async toGame(g: any): Promise<IgdbGame> {
    const { steam, ps5, status, format, artwork } = await this.lookups()
    // The same rules as the bundled index (src/ps5-dates.ts): no patch rows, nothing before launch.
    const ps5Date = releaseDateOf(g.release_dates, ps5, (i) => status.get(i!), PS5_LAUNCH, (i) => format.get(i!))
    // Early Access before a later full release: ps5Release is the first playable day; while the 1.0 is ahead it is
    // labelled. A hand-set date in the overrides wins, as in the index.
    const access = (overrides as Record<string, { d?: string }>)[String(g.id)]?.d ? undefined : earlyAccessOf(g.release_dates, ps5, (i) => status.get(i!), PS5_LAUNCH, (i) => format.get(i!))
    const ahead = access && access.full > new Date().toISOString().slice(0, 10)
    // IGDB's external-games link to Steam is missing for some games that still list the store page among their websites (PuckOFF: Reloaded).
    const steamUid = (g.external_games ?? []).find((e: any) => e.external_game_source === steam)?.uid ?? steamAppIdFromWebsites(g.websites) ?? (steamLinks as Record<string, { steamAppId?: number }>)[String(g.id)]?.steamAppId
    return {
      igdbId: g.id,
      slug: g.slug,
      name: g.name,
      coverImageId: g.cover?.image_id ?? null,
      artworkImageId: artworkOf(g.artworks, (i) => artwork.get(i!)) ?? '',
      squareCoverImageId: squareCoverOf(g.artworks, (i) => artwork.get(i!)) ?? null,
      ps5Release: access?.since ?? ps5Date?.date ?? null,
      ps5ReleasePrecision: access ? (access.precision ?? null) : (ps5Date?.precision ?? null),
      eaSince: ahead ? access.since : null,
      fullRelease: ahead ? access.full : null,
      fullReleasePrecision: ahead ? (access.fullPrecision ?? null) : null,
      firstRelease: day(g.first_release_date),
      steamAppId: steamUid ? Number(steamUid) : null,
      onPs5: (g.platforms ?? []).includes(ps5),
    }
  }

  async byId(igdbId: number) {
    const { fields } = await this.lookups()
    const [g] = await this.query<any>('games', `${fields} where id = ${Math.trunc(igdbId)};`)
    return g ? this.toGame(g) : null
  }

  async bySteamAppId(appid: number) {
    const { steam } = await this.lookups()
    const [ext] = await this.query<{ game: number }>('external_games', `fields game; where external_game_source = ${steam} & uid = "${Math.trunc(appid)}"; limit 1;`)
    return ext ? this.byId(ext.game) : null
  }

  /** PS5 games only, editions folded into their parent. */
  async searchPs5(q: string, limit = 20) {
    const { ps5, fields } = await this.lookups()
    const safe = q.replace(/["\\]/g, ' ').slice(0, 80)
    const rows = await this.query<any>('games', `${fields} search "${safe}"; where platforms = (${ps5}) & version_parent = null; limit ${Math.min(limit, 50)};`)
    return Promise.all(rows.map((g) => this.toGame(g)))
  }
}
