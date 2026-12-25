import { XMLParser } from 'fast-xml-parser'
import { Blocked, getJson, getText, type FetchFn } from '../http.ts'
import type { SourceDef } from '../registry.ts'
import { steamAppIdOf } from '../registry.ts'
import type { Post } from '../types.ts'
import { isNewsOnlyTitle, isTestBuildPost, pcTitledPost } from './claims.ts'

// Source adapters. Each turns one registry source into posts that look like patch notes.
// Steam's patch posts are not always tagged "patchnotes", so titles count too. "Community
// Update" posts are newsletters, not patches.
// A title that opens with a version number and a separator is that version's notes (core-stale-14: Sker Ritual "1.3.1 | Bug Fixes &
// New Modifiers", Palworld "v0.7.3: Balance adjustments and bug fixes", Dead by Daylight "10.2.0 | Mid-Chapter").
// A "FIX 1.55" title is a fix release (Dying Light, 19 Mar 2026).
// "Release Notes" and "Changelog" titles count: Fallout 76 "World Pets Release Notes" (1 Dec) made no release, so its PS5 report had no notes to sit on.
export const PATCH_TITLE = /\b(update|patch|hot\s*-?fix|day[\s-]*one|release\s+notes|change\s?log)\b|\bfix(?:es)?\s+v?\d+(?:\.\d+)+\b|^\s*v?\d+(?:\.\d+)+\s+is\s+(?:here|out|live)\b|^\s*(?:v(?:er(?:sion)?)?\.?\s*)?\d+(?:\.\d+){1,3}[a-z]?\s*(?:[|:\-\u2013\u2014]|$)/i
const NOT_PATCH = /trailer|community update|dev(eloper)? update|roadmap|sale\b|discount|giveaway|anti-?cheat|an update (from|on)\b|patch delay|release schedule|matchmaking test|survey/i
export const looksLikePatch = (title: string) => PATCH_TITLE.test(title) && !NOT_PATCH.test(title)

// Some studios put the patch in the post and not its title (core-stale-43, 3 Dec 2026). MADiSON's "POSSESSION Mode is here, new
// DLC coming and a movie in the works!" opens "A new update for MADiSON is out now"; Drova's "Welcome Polish, Spanish, and
// Traditional Chinese players!" ends "Changelog Fixed a rare softlock..."; Overwatch's "Season 5: A Grim Doctrine Now Live!" is
// the season's patch. A PC-only patch ("Today's new patch adds options for PC players", A Plague Tale: Requiem) has none of these.
const plainBody = (body: string) => body.replace(/\[\/?[^\]]*\]|<[^>]+>|\{STEAM_CLAN_IMAGE\}\S*/g, ' ').replace(/\s+/g, ' ').trim()
export const bodyAnnouncesPatch = (body: string) => {
  const text = plainBody(body)
  return (
    /\b(?:a|our|the|this|today['\u2019]s)\s+(?:new|latest)\s+(?:update|patch|hot\s*-?fix)\b[^.!?]{0,60}?\b(?:is\s+)?(?:out(?:\s+now)?|now\s+live|live\s+now|is\s+live|(?:has\s+been\s+)?released|now\s+available)\b/i.test(text.slice(0, 300)) ||
    // "This update is now available on PC, Consoles & Mobile" (Balatro, Friends of Jimbo 4).
    /\b(?:this|the)\s+(?:free\s+)?(?:update|patch)\s+is\s+(?:now\s+)?(?:available|live|out)\b/i.test(text.slice(0, 400)) ||
    // "We have just released a small update for Dying Light, which addresses an issue ..." (FIX 1.55).
    /\bwe(?:['\u2019]ve|\s+have)?\s+(?:just\s+)?released\s+a\s+(?:small|minor|quick)\s+(?:update|patch|hot\s*-?fix)\b(?!\s+(?:announcement|trailer|teaser))/i.test(text.slice(0, 400)) ||
    /\bchange\s*-?log\b\s*:?\s*[-\u2022*]?\s*(?:fixed|added|improved|changed|reduced|removed|adjusted)\b/i.test(text) ||
    // An expansion's launch post that ships a numbered update with its patch notes ("DayZ Badlands is bringing exciting things to
    // the base game with Update 1.30 … you can find the patch notes here (Steam, Xbox, PlayStation)", 15 Oct 2026).
    // Only once it is out ("has arrived"), never a preview of what an update will bring.
    (/\b(?:with|in|brings?|bringing|includ(?:es|ing)|ships?)\s+(?:the\s+)?update\s+v?\d+(?:\.\d+)+\b/i.test(text.slice(0, 1500)) &&
      /\bpatch\s+notes\b/i.test(text.slice(0, 2000)) &&
      /\b(?:has\s+(?:now\s+)?(?:arrived|launched|landed)|is\s+(?:now\s+)?(?:out|live|available)|out\s+now|now\s+(?:live|available))\b/i.test(text.slice(0, 600)))
  )
}
// "Season 5: A Grim Doctrine Now Live!": a season that is live is that season's patch on every platform it ships on.
// A cartoon's season, a fantasy league or an esports season is not the game's ("Hello Neighbor Cartoon Season 1 out now").
const NOT_GAME_SEASON = /\b(?:cartoon|animated|series|episode|anime|fantasy\s+league|league|esports|championship)\b/i
export const seasonLiveTitle = (title: string) =>
  /\bseason\s+\d+\b[^|]{0,60}\b(?:now\s+live|is\s+live|live\s+now|out\s+now)\b/i.test(title) && !NOT_PATCH.test(title) && !NOT_GAME_SEASON.test(title)
// Only a title-named patch can be a test build that the pipeline then holds back; a body-only signal never makes a playtest a release.
export const steamPostIsPatch = (title: string, body: string, tags: string[] = []) =>
  !isNewsOnlyTitle(title, { patchnotesTag: tags.includes('patchnotes') }) &&
  (tags.includes('patchnotes') || looksLikePatch(title) || (!isTestBuildPost(title) && !/\bexp(?:erimental)?\b/i.test(title) && (seasonLiveTitle(title) || (!NOT_PATCH.test(title) && !/\b(?:xp|bonus|weekend|giveaway|contest)\b/i.test(title) && bodyAnnouncesPatch(body)))))

interface SteamNews {
  appnews: { newsitems: { gid: string; title: string; url: string; date: number; contents: string; tags?: string[] }[] }
}

const steam = async (fetchFn: FetchFn, s: SourceDef, count: number, until?: string): Promise<Post[]> => {
  const appid = steamAppIdOf(s)
  if (!appid) throw new Error(`${s.id}: no Steam app id in ${s.url}`)
  // A poll reads the newest posts. A backfill pages back with `enddate` (Steam returns posts older than it) until a page
  // is short or older than `until`, so busy games get their full history: 100 posts reach back only a year or two.
  const items: SteamNews['appnews']['newsitems'] = []
  let end: number | undefined
  for (let page = 0; page < (until ? 60 : 1); page++) {
    let d: SteamNews
    try {
      d = await getJson<SteamNews>(
        fetchFn,
        `https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=${appid}&count=${count}&maxlength=0&feeds=steam_community_announcements${end ? `&enddate=${end}` : ''}`,
      )
    } catch (e) {
      // Steam answers this API with 403 for an app that has no public news (a playtest or other non-game app), while the
      // rest of Steam answers us. The store's own RSS says whether the app has any posts; an empty one is not a failing source.
      if (!(e instanceof Blocked) || e.status !== 403) throw e
      const rss = parseFeed(s.id, await getText(fetchFn, `https://store.steampowered.com/feeds/news/app/${appid}/`, { accept: 'application/rss+xml, application/xml' }))
      return rss.map((p) => (looksLikePatch(p.title) && !isNewsOnlyTitle(p.title) ? p : { ...p, news: true }))
    }
    const got = d.appnews.newsitems
    items.push(...got)
    const oldest = got.reduce((m, n) => Math.min(m, n.date), Infinity)
    if (!until || got.length < count || (end !== undefined && oldest >= end) || oldest * 1000 < Date.parse(until)) break
    end = oldest
  }
  const seen = new Set<string>()
  return items
    .filter((n) => !seen.has(n.gid) && !!seen.add(n.gid))
    .map((n) => ({
      sourceId: s.id,
      postId: n.gid,
      url: `https://store.steampowered.com/news/app/${appid}/view/${n.gid}`,
      title: n.title,
      publishedAt: new Date(n.date * 1000).toISOString(),
      body: n.contents,
      ...(n.tags?.length ? { tags: n.tags } : {}),
      ...(steamPostIsPatch(n.title, n.contents, n.tags) ? {} : { news: true }),
    }))
}

const xml = new XMLParser({ ignoreAttributes: false, attributeNamePrefix: '@', textNodeName: '#text' })
const text = (v: unknown): string => {
  if (v == null) return ''
  if (typeof v === 'string' || typeof v === 'number') return String(v)
  if (Array.isArray(v)) return text(v[0])
  if (typeof v === 'object') return text((v as Record<string, unknown>)['#text'] ?? (v as Record<string, unknown>)['@href'] ?? '')
  return ''
}
const list = <T>(v: T | T[] | undefined): T[] => (v == null ? [] : Array.isArray(v) ? v : [v])

export const parseFeed = (sourceId: string, body: string, base?: string): Post[] => {
  const doc = xml.parse(body) as Record<string, any>
  const rssItems = list(doc.rss?.channel?.item)
  const atomEntries = list(doc.feed?.entry)
  const posts: Post[] = []
  for (const i of rssItems) {
    const url = base ? new URL(text(i.link), base).toString() : text(i.link)
    posts.push({
      sourceId,
      postId: text(i.guid) || url,
      url,
      title: text(i.title),
      publishedAt: new Date(text(i.pubDate) || text(i['dc:date']) || Date.now()).toISOString(),
      body: text(i['content:encoded']) || text(i.description),
    })
  }
  for (const e of atomEntries) {
    const links = list(e.link) as Record<string, string>[]
    const url = (links.find((l) => !l['@rel'] || l['@rel'] === 'alternate') ?? links[0])?.['@href'] ?? ''
    posts.push({
      sourceId,
      postId: text(e.id) || url,
      url,
      title: text(e.title),
      publishedAt: new Date(text(e.published) || text(e.updated) || Date.now()).toISOString(),
      body: text(e.content) || text(e.summary),
    })
  }
  return posts
}

// A news index page without a feed: only links whose text reads like a patch post. These never
// become releases by themselves; they go to the review queue for a person to open.
export const parseLinks = (sourceId: string, pageUrl: string, html: string): Post[] => {
  const out = new Map<string, Post>()
  for (const m of html.matchAll(/<a\b[^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/gi)) {
    const title = m[2]!.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim()
    if (!title || title.length > 160 || !looksLikePatch(title)) continue
    const url = new URL(m[1]!, pageUrl).toString()
    out.set(url, { sourceId, postId: url, url, title, publishedAt: new Date().toISOString(), body: '' })
  }
  return [...out.values()]
}

const plain = (html: string) =>
  html
    .replace(/<(script|style|figure|aside)[\s\S]*?<\/\1>/gi, ' ')
    .replace(/<\/(p|li|h\d|div)>|<br\s*\/?>/gi, '\n')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&(amp|quot|#039|apos|nbsp|lt|gt);/g, (_, e) => ({ amp: '&', quot: '"', '#039': "'", apos: "'", nbsp: ' ', lt: '<', gt: '>' })[e as string]!)
    .replace(/[ \t]+/g, ' ')
    .replace(/\n\s*/g, '\n')
    .trim()

/**
 * One page of a press site's update list (Push Square's /tags/updates, dgpCMS markup): each item's
 * link, title, time (the article's latest revision, which for "live now" posts is when it went
 * live), teaser and topic tags.
 */
export const parsePressIndex = (sourceId: string, pageUrl: string, html: string): Post[] => {
  const posts: Post[] = []
  const base = html.match(/<base href="([^"]+)"/)?.[1] ?? pageUrl
  for (const m of html.matchAll(/<li class="item item-content item-article[^"]*" data-type="article" data-subject="([^"]+)"[\s\S]*?(?=<li class="item |<\/ul>\s*<\/div>\s*<\/section>|$)/g)) {
    const block = m[0]
    const title = block.match(/<span class="title[^"]*">([\s\S]*?)<\/span>/)?.[1]
    const at = block.match(/datetime="([^"]+)"/)?.[1]
    // News posts only: guides and features recap old patches ("Elden Ring: all patch notes").
    if (!title || !at || !/^news\//.test(m[1]!)) continue
    const url = new URL(m[1]!, base).toString()
    posts.push({
      sourceId,
      postId: url,
      url,
      title: plain(title),
      publishedAt: new Date(at).toISOString(),
      body: plain(block.match(/<p class="text">([\s\S]*?)<\/p>/)?.[1] ?? ''),
      tags: [...block.matchAll(/<a class="tag" href="[^"]+">([^<]+)<\/a>/g)].map((t) => plain(t[1]!)),
    })
  }
  return posts
}

/** The article text of a press post, kept only in memory: the pipeline reads facts from it (version, size, status). */
export const parsePressArticle = (html: string): { body: string; title?: string } => {
  const title = plain(html.match(/<meta property="og:title" content="([^"]+)"/)?.[1] ?? '')
  const body = plain(html.match(/class="body body-text article-text"[^>]*>([\s\S]*?)<\/article>/)?.[1] ?? html.match(/class="body body-text[^"]*"[^>]*>([\s\S]*?)<\/div>\s*<\/div>/)?.[1] ?? '')
  return title ? { title, body } : { body }
}

export interface PageOpts {
  /** Stop paging once a page is entirely older than this (backfill), else after `maxPages`. */
  until?: string
  maxPages?: number
  /** Stop paging at the first page whose posts have all been seen. */
  seen?: (postId: string) => boolean
}

const pressIndex = async (fetchFn: FetchFn, s: SourceDef, opts: PageOpts): Promise<Post[]> => {
  const out = new Map<string, Post>()
  for (let page = 1; page <= (opts.until ? 200 : (opts.maxPages ?? 3)); page++) {
    const pageUrl = page === 1 ? s.url : `${s.url}${s.url.includes('?') ? '&' : '?'}page=${page}`
    let html: string
    try {
      html = await getText(fetchFn, pageUrl, { accept: 'text/html' })
    } catch (e) {
      if (page > 1 && /^404 /.test((e as Error).message)) break // past the last page
      throw e
    }
    const posts = parsePressIndex(s.id, pageUrl, html).filter((p) => !out.has(p.postId))
    if (!posts.length) break
    for (const p of posts)
      out.set(p.postId, { ...p, expand: async () => ({ ...parsePressArticle(await getText(fetchFn, p.url, { accept: 'text/html' })) }) })
    if (opts.until ? posts.every((p) => p.publishedAt < opts.until!) : opts.seen && posts.every((p) => opts.seen!(p.postId))) break
  }
  return [...out.values()]
}

const fold = (t: string) => t.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
const namesAny = (text: string, names: string[]) => names.some((n) => fold(text).includes(fold(n)))

interface BskyFeed {
  cursor?: string
  feed: { post: { uri: string; author: { handle: string }; record: { text?: string; createdAt?: string } }; reason?: unknown }[]
}

/** The patch name a studio post gives ("Patch 2.09 for ...", "Update 1.72", "hotfix"), else its first sentence. */
export const blueskyTitle = (text: string) => {
  const flat = text.replace(/\s+/g, ' ').trim()
  const v = flat.match(/\b(patch|update|hot\s*-?fix)\s*v?(\d+(?:\.\d+){1,3}[a-z]?)\b/i)
  if (v) return `${v[1]!.replace(/[\s-]/g, '').toLowerCase().replace(/^./, (c) => c.toUpperCase())} ${v[2]}`
  // No version: the kind of post, so the release reads "Update" or "Hotfix" and the studio's words stay in the notes.
  if (/\bhot\s*-?fix\b/i.test(flat)) return 'Hotfix'
  if (/\b(update|patch)\b/i.test(flat)) return 'Update'
  const first = flat.split(/(?<=[.!?])\s/)[0]!
  return first.length > 120 ? `${first.slice(0, 117)}...` : first
}

/** A livestream promo  is not a patch post, even though it says "update". A version number keeps it a patch. */
export const isStreamPromo = (text: string) => /\b(twitch|live ?stream|going live)\b|insom\.games\/live|twitch\.tv/i.test(text) && !/\b\d+\.\d+(?:\.\d+)*\b/.test(text)

/**
 * A studio's own Bluesky account, read through Bluesky's public API (no sign-in, no scraping): the posts the account itself wrote,
 * newest first. Reposts and replies are skipped. A backfill pages back until `until`.
 */
const bluesky = async (fetchFn: FetchFn, s: SourceDef, until?: string): Promise<Post[]> => {
  const handle = s.url.match(/bsky\.app\/profile\/([^/?#]+)/)?.[1]
  if (!handle) throw new Error(`${s.id}: no Bluesky handle in ${s.url}`)
  const out: Post[] = []
  let cursor: string | undefined
  for (let page = 0; page < (until ? 20 : 1); page++) {
    const d = await getJson<BskyFeed>(
      fetchFn,
      `https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=${encodeURIComponent(handle)}&limit=100&filter=posts_no_replies${cursor ? `&cursor=${encodeURIComponent(cursor)}` : ''}`,
    )
    for (const f of d.feed) {
      const text = f.post.record.text?.trim()
      if (f.reason || !text || !f.post.record.createdAt || f.post.author.handle.toLowerCase() !== handle.toLowerCase()) continue
      out.push({
        sourceId: s.id,
        postId: f.post.uri,
        url: `https://bsky.app/profile/${handle}/post/${f.post.uri.split('/').pop()}`,
        title: blueskyTitle(text),
        publishedAt: new Date(f.post.record.createdAt).toISOString(),
        body: text,
        ...(isStreamPromo(text) ? { news: true } : {}),
      })
    }
    cursor = d.cursor
    if (!cursor || !until || out.length === 0 || out.every((p) => p.publishedAt < until)) break
  }
  return out
}

/**
 * An Atlassian Statuspage history feed (Epic's public status page). A maintenance item counts once it says "Completed": the update
 * is then live, at the time of that last entry. Scheduled or in-progress downtime is not a release yet.
 */
export const parseStatuspage = (sourceId: string, body: string): Post[] => {
  const doc = xml.parse(body) as Record<string, any>
  const posts: Post[] = []
  for (const i of list(doc.rss?.channel?.item)) {
    const clean = (h: string) => h.replace(/<var[^>]*>|<\/var>/g, '').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim()
    // The item lists its entries newest first. Only the Completed entry says the update is out: the Scheduled one's wording
    // ("Matchmaking will be disabled…") is about what was planned, so it is not part of the post text.
    const done = text(i.description).split(/<\/p>/i).find((e) => /<strong>\s*Completed\s*<\/strong>/i.test(e))
    if (!done) continue
    const desc = clean(done)
    const ver = text(i.title).match(/\bv(\d+\.\d+(?:\.\d+)?)\b/i)?.[1]
    posts.push({
      sourceId,
      postId: text(i.guid) || text(i.link),
      url: text(i.link),
      title: ver ? `Update v${ver}` : text(i.title),
      publishedAt: new Date(text(i.pubDate)).toISOString(),
      body: `${text(i.title)}. ${desc}`,
    })
  }
  return posts
}

/**
 * Minecraft's Bedrock patch notes as Mojang publishes them for the game launcher (a public JSON file, newest first). Bedrock is the
 * edition on PlayStation. The newest few entries are read in full; older ones keep their short text.
 */
type MojangEntry = { title: string; version?: string; date: string; contentPath?: string; shortText?: string; body?: string }
export const parseMojangNotes = (sourceId: string, entries: MojangEntry[], bodies: Record<string, string> = {}): Post[] =>
  entries
    .filter((e) => e.title && e.date && !Number.isNaN(new Date(e.date).getTime()))
    .map((e) => ({
      sourceId,
      postId: `mojang-bedrock-${e.version ?? e.title}`,
      url: 'https://www.minecraft.net/en-us/articles',
      title: e.version ? `Update ${e.version}` : e.title,
      publishedAt: new Date(e.date).toISOString(),
      // The body keeps its markup: the notes parser turns headings and list items into sections and items, which flattening to one line lost.
      body: (bodies[e.version ?? e.title] ?? e.body ?? e.shortText ?? e.title).trim(),
    }))

/**
 * Bandai Namco's page for a game they publish (Dawnwalker): its news cards link each "Update x.y" article. The article carries
 * its own publish time (JSON-LD datePublished) and says which platforms it is out on, so the post is dated and platform-tagged.
 */
export const bandaiUpdateLinks = (html: string, pageUrl: string): string[] => {
  const out = new Set<string>()
  // A game's own news page (Dragon Ball: Sparking! ZERO) links articles by absolute URL; the game page (Dawnwalker) by path.
  for (const m of html.matchAll(/href="(?:https:\/\/www\.bandainamcoent\.com)?(\/news\/[a-z0-9-]*-(?:update|patch|hotfix)[a-z0-9-]*)"/gi)) out.add(new URL(m[1]!, pageUrl).toString())
  return [...out]
}
export const parseBandaiArticle = (sourceId: string, url: string, html: string): Post | null => {
  const title = plain(html.match(/<title>([^<]*)<\/title>/)?.[1] ?? '').replace(/\s*\|.*$/, '').trim()
  const at = html.match(/"datePublished":"([^"]+)"/)?.[1]
  const body = plain(html.match(/<bnea-ui-article-body[^>]*>([\s\S]*?)<\/bnea-ui-article-body>/)?.[1] ?? '')
  if (!title || !at || Number.isNaN(Date.parse(at))) return null
  return { sourceId, postId: url, url, title, publishedAt: new Date(at).toISOString(), body }
}
/**
 * Grinding Gear Games' own forum for a platform's patch notes (Path of Exile's PlayStation Patch Notes): the board lists
 * threads newest first, and the first post of each thread is the notes. Only threads titled "Patch Notes" become posts (hotfix
 * and restart threads are one-line notices that would mint odd release names). The post time is shown in the zone the page declares (momentTimezone, America/Chicago) and is converted to the instant it names.
 */
export const poeForumLinks = (html: string, pageUrl: string): { url: string; title: string }[] => {
  const out = new Map<string, string>()
  for (const m of html.matchAll(/<a href="(\/forum\/view-thread\/\d+)"[^>]*>\s*([\s\S]*?)\s*<\/a>/g)) {
    const title = m[2]!.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim()
    if (title && /patch notes/i.test(title) && looksLikePatch(title)) out.set(new URL(m[1]!, pageUrl).toString(), title)
  }
  return [...out].map(([url, title]) => ({ url, title }))
}
/** "Nov 29, 2026, 5:28:11 PM" shown in an IANA zone, as the instant it names (ms since epoch; NaN when unreadable). */
export const zonedTime = (shown: string, zone: string): number => {
  const m = shown.trim().match(/^([A-Za-z]{3}) (\d{1,2}), (\d{4}),? (\d{1,2}):(\d{2}):(\d{2}) (AM|PM)$/)
  const mon = m ? ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'].indexOf(m[1]!) : -1
  if (!m || mon < 0) return NaN
  const h = (Number(m[4]) % 12) + (m[7] === 'PM' ? 12 : 0)
  const wall = Date.UTC(Number(m[3]), mon, Number(m[2]), h, Number(m[5]), Number(m[6]))
  try {
    const offset = (t: number) => {
      const p = Object.fromEntries(new Intl.DateTimeFormat('en-US', { timeZone: zone, hourCycle: 'h23', year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric', second: 'numeric' }).formatToParts(new Date(t)).map((x) => [x.type, Number(x.value)]))
      return Date.UTC(p.year!, p.month! - 1, p.day!, p.hour!, p.minute!, p.second!) - Math.floor(t / 1000) * 1000
    }
    const guess = wall - offset(wall)
    return wall - offset(guess)
  } catch {
    return NaN
  }
}
export const parsePoeThread = (sourceId: string, url: string, title: string, html: string): Post | null => {
  const body = plain(html.match(/<div class="contentStart"><\/div>\s*<div class="content">([\s\S]*?)<\/div>\s*<div class="signature">/)?.[1] ?? '')
  const when = html.match(/<span class="post_date">([^<]+)<\/span>/)?.[1]
  const zone = html.match(/momentTimezone = '([A-Za-z_\/]+)'/)?.[1]
  const at = when && zone ? zonedTime(when, zone) : NaN
  if (!body || Number.isNaN(at)) return null
  return { sourceId, postId: url, url, title, publishedAt: new Date(at).toISOString(), body }
}
const poeForum = async (fetchFn: FetchFn, s: SourceDef): Promise<Post[]> => {
  const links = poeForumLinks(await getText(fetchFn, s.url, { accept: 'text/html' }), s.url).slice(0, 4)
  const out: Post[] = []
  for (const l of links) {
    try {
      const p = parsePoeThread(s.id, l.url, l.title, await getText(fetchFn, l.url, { accept: 'text/html' }))
      if (p) out.push(p)
    } catch {
      // the next poll tries it again
    }
  }
  return out
}

const bandaiNews = async (fetchFn: FetchFn, s: SourceDef): Promise<Post[]> => {
  const links = bandaiUpdateLinks(await getText(fetchFn, s.url, { accept: 'text/html' }), s.url).slice(0, 4)
  const out: Post[] = []
  for (const url of links) {
    try {
      const p = parseBandaiArticle(s.id, url, await getText(fetchFn, url, { accept: 'text/html' }))
      if (p) out.push(p)
    } catch {
      // the next poll tries it again
    }
  }
  return out
}

/**
 * Kinetic Games' own news (kineticgames.co.uk, Phasmophobia; robots.txt allows everything and no website terms bar reading it,
 * logged 7 Dec 2026): the index lists each post's link, publish time and title in the page HTML, and a patch-notes article
 * carries its notes as plain HTML. Only posts titled "Patch Notes" or "Hotfix" that name the game (the site also carries Kinetic Publishing's other games) are opened, a few new ones a run.
 */
export const kineticIndex = (html: string, pageUrl: string, mentions: string[] = []): { url: string; title: string; publishedAt: string }[] => {
  const out: { url: string; title: string; publishedAt: string }[] = []
  for (const m of html.matchAll(/<a href="(\/news\/[^"]+)"[^>]*class="post-preview"[\s\S]*?<time datetime="([^"]+)"[\s\S]*?<div class="post-title"[^>]*>([\s\S]*?)<\/div>/g)) {
    const title = plain(m[3]!)
    const at = Date.parse(m[2]!)
    if (!title || Number.isNaN(at) || !/\b(patch notes|hotfix)\b/i.test(title) || (mentions.length && !namesAny(title, mentions))) continue
    out.push({ url: new URL(m[1]!, pageUrl).toString(), title, publishedAt: new Date(at).toISOString() })
  }
  return out
}
export const kineticArticle = (html: string): string => {
  const at = html.indexOf('class="richTextContainer')
  if (at < 0) return ''
  const end = html.indexOf('</section>', at)
  return plain(html.slice(at, end < 0 ? undefined : end).replace(/^[^>]*>/, ''))
}
const kineticNews = async (fetchFn: FetchFn, s: SourceDef, opts: PageOpts): Promise<Post[]> => {
  const items = kineticIndex(await getText(fetchFn, s.url, { accept: 'text/html' }), s.url, s.mentions).filter((i) => !opts.seen?.(i.url)).slice(0, opts.until ? 12 : 3)
  const out: Post[] = []
  for (const i of items) {
    try {
      const body = kineticArticle(await getText(fetchFn, i.url, { accept: 'text/html' }))
      if (body) out.push({ sourceId: s.id, postId: i.url, url: i.url, title: i.title, publishedAt: i.publishedAt, body })
    } catch {
      // the next poll tries it again
    }
  }
  return out
}

/**
 * Ubisoft's own site (www.ubisoft.com, allowed 3 Dec 2026): a game's page, or the shared /news page, lists its news as Next.js
 * page data, and each article page carries the full article as Markdown in the same data. Only public pages are read: one
 * listing a run (shared by the sources that use it) and at most a few new articles, with our own User-Agent. Never Ubisoft's
 * internal news API.
 */
/** The text a Next.js app-router page streams in its self.__next_f.push([1, "..."]) scripts, joined. */
export const nextFlight = (html: string): string => {
  let out = ''
  for (const m of html.matchAll(/self\.__next_f\.push\(\[1,("(?:[^"\\]|\\.)*")\]\)/g)) {
    try {
      out += JSON.parse(m[1]!) as string
    } catch {
      // a broken chunk is skipped
    }
  }
  return out
}
export type UbisoftNewsItem = { newsId: string; title: string; publishedAt: string; newsType: string; tags: string[]; summary: string }
/** The news items a ubisoft.com page carries, newest first. Their times have no zone; the site shows them as UTC. */
export const ubisoftNewsItems = (html: string): UbisoftNewsItem[] => {
  const found = new Map<string, UbisoftNewsItem>()
  const walk = (o: unknown): void => {
    if (Array.isArray(o)) return o.forEach(walk)
    if (!o || typeof o !== 'object') return
    const r = o as Record<string, unknown>
    if (typeof r.newsId === 'string' && /^ignt\.\d+$/.test(r.newsId) && typeof r.title === 'string' && typeof r.publicationDate === 'string') {
      const at = Date.parse(/[zZ]$|[+-]\d\d:?\d\d$/.test(r.publicationDate) ? r.publicationDate : `${r.publicationDate}Z`)
      if (!Number.isNaN(at) && !found.has(r.newsId))
        found.set(r.newsId, {
          newsId: r.newsId,
          title: r.title.trim(),
          publishedAt: new Date(at).toISOString(),
          newsType: typeof r.newsType === 'string' ? r.newsType : '',
          tags: Array.isArray(r.tags) ? r.tags.map((t) => (t as { name?: unknown } | null)?.name).filter((n): n is string => typeof n === 'string') : [],
          summary: typeof r.summary === 'string' ? r.summary.trim() : '',
        })
    }
    Object.values(r).forEach(walk)
  }
  for (const line of nextFlight(html).split('\n')) {
    const row = line.match(/^[0-9a-f]+:([[{].*)$/)?.[1]
    if (!row) continue
    try {
      walk(JSON.parse(row))
    } catch {
      // a row that is not JSON (text, references) holds no list
    }
  }
  return [...found.values()].sort((a, b) => b.publishedAt.localeCompare(a.publishedAt))
}
const NOTES_HEADING = /^#{1,4}\s*(?:patch|release|update)\s+notes\b/im
/**
 * An article page's Markdown: the longest text row of its page data ("2c:T29b9,# Intel Drop: ...", where the hex is the length
 * in UTF-8 bytes). An article that sells the update before its notes ("Ghost Recon Wildlands: Last Rites") is cut to start at
 * its "Patch Notes" heading, so the notes are the notes and not the marketing copy.
 */
export const ubisoftArticleMarkdown = (html: string): string => {
  const flight = Buffer.from(nextFlight(html), 'utf8')
  const text = flight.toString('latin1')
  let best = ''
  for (const m of text.matchAll(/(?:^|\n)[0-9a-f]+:T([0-9a-f]+),/g)) {
    const start = m.index + m[0].length
    const md = flight.subarray(start, start + parseInt(m[1]!, 16)).toString('utf8')
    if (md.length > best.length) best = md
  }
  const notesAt = best.search(NOTES_HEADING)
  // The notes parser reads "## " as a heading and "- " as an item: Ubisoft's "#" and "###" levels and "*" items become those,
  // and images (alt text can hold brackets: "![[ACV] Article - Patch Notes 1.8.0]") and embedded videos go. A link keeps only
  // its words: "[X](https://x.com/GhostRecon)" would otherwise read as a BBCode tag and leave its address in the notes (V-3),
  // and a backslash line break goes with it.
  const md = (notesAt > 0 ? best.slice(notesAt) : best)
    .replace(/^#{1,6}[ \t]+/gm, '## ')
    .replace(/^[ \t]*[*+][ \t]+/gm, '- ')
    .replace(/!\[(?:[^[\]]|\[[^\]]*\])*\]\([^)\s]*\)/g, '')
    .replace(/<div class="article-video">[\s\S]*?<\/div>/g, '')
    .replace(/\[((?:[^[\]]|\[[^\]]*\])*)\]\([^)\s]*(?:\s+"[^"]*")?\)/g, '$1')
    .replace(/\\$/gm, '')
  // An article that ends with a sign-off ("## See you again in Wildlands, Ghosts!" and social links, or Siege's "---" rule and
  // then "Join the discussion on X…" and "Encountering a bug? Report your experience with Bug Reporter.") ends at it, as one
  // that opens with marketing copy starts at its notes. A footer after a rule has no heading and no items of its own.
  const outro = [...md.matchAll(/^## .*$/gm)].at(-1)
  let notes = outro?.index && UBISOFT_OUTRO.test(outro[0]) ? md.slice(0, outro.index) : md
  const rule = [...notes.matchAll(/^[ \t]*(?:-{3,}|\*{3,}|_{3,})[ \t]*$/gm)].at(-1)
  const footer = rule?.index ? notes.slice(rule.index + rule[0].length) : ''
  if (rule?.index && footer.length < 600 && !/^(?:## |- )/m.test(footer)) notes = notes.slice(0, rule.index)
  return notes.replace(/(?:<br\s*\/?>\s*)+$/i, '').trim()
}
const UBISOFT_OUTRO = /^## .*\b(?:see you|stay tuned|thank you|thanks|follow us|join us|until next time|happy hunting|good luck|have fun)\b/i
/**
 * An article that is a patch: it has a patch notes heading, or Ubisoft files it as patch notes and its title names a patch. Neither
 * signal alone is enough: Ubisoft files Twitch Drops posts as patch notes ("The Division 2: Echoes of Central Park Launch Twitch
 * Drops"), and a season recap's title names an update ("Operation Split Fire Mid-Season Update", the day after Siege's own notes).
 */
const ubisoftPatch = (item: UbisoftNewsItem, md: string) =>
  !pcTitledPost(item.title) &&
  !isNewsOnlyTitle(item.title, { patchnotesTag: item.newsType === 'patch_notes' }) &&
  (NOTES_HEADING.test(md) || (item.newsType === 'patch_notes' && looksLikePatch(item.title)))
// Article kinds that can hold a patch's notes (a season or content update); others ("brand_community", "Esports") are news.
const UBISOFT_MAYBE_PATCH = new Set(['patch_notes', 'Season update', 'In-Game Content', 'New content', 'Release'])
// Per fetcher, so a run's sources share one read of a listing and separate runs (and tests) never share one.
const ubisoftListings = new WeakMap<FetchFn, Map<string, { at: number; html: Promise<string> }>>()
const tagKey = (t: string) => t.normalize('NFKD').replace(/[̀-ͯ]/g, '').replace(/’/g, "'").toLowerCase().trim()
const ubisoftNews = async (fetchFn: FetchFn, s: SourceDef, opts: PageOpts = {}): Promise<Post[]> => {
  // Several games share the /news page: it is read once a run, not once per game.
  const listings = ubisoftListings.get(fetchFn) ?? new Map<string, { at: number; html: Promise<string> }>()
  ubisoftListings.set(fetchFn, listings)
  let cached = listings.get(s.url)
  if (!cached || Date.now() - cached.at > 15 * 60_000) {
    cached = { at: Date.now(), html: getText(fetchFn, s.url, { accept: 'text/html' }) }
    listings.set(s.url, cached)
  }
  let listing: string
  try {
    listing = await cached.html
  } catch (e) {
    listings.delete(s.url)
    throw e
  }
  const wanted = s.mentions?.map(tagKey)
  const all = ubisoftNewsItems(listing)
  // Ubisoft sometimes tags an article with the wrong game ("Riders Republic Winter Season 21" tagged RAINBOW SIX SIEGE): one
  // whose title names another game tagged on the page, and not this one, is that game's.
  const others = new Set(all.flatMap((i) => i.tags.map(tagKey)).filter((t) => t.length > 4 && !wanted?.includes(t)))
  const namesOther = (title: string) => [...others].some((t) => tagKey(title).includes(t)) && !wanted?.some((w) => tagKey(title).includes(w))
  const items = all.filter((i) => !wanted || (i.tags.some((t) => wanted.includes(tagKey(t))) && !namesOther(i.title)))
  const origin = new URL(s.url).origin
  const out: Post[] = []
  // A poll opens only the newest few that can be patches, the rate of a normal run; a backfill opens those since its date.
  const limit = opts.until ? 20 : 4
  let opened = 0
  for (const item of items) {
    const url = `${origin}/en-us/news/${item.newsId}`
    const base = { sourceId: s.id, postId: item.newsId, url, title: item.title, publishedAt: item.publishedAt, tags: item.tags }
    const maybePatch = (UBISOFT_MAYBE_PATCH.has(item.newsType) || looksLikePatch(item.title)) && !pcTitledPost(item.title)
    if (!maybePatch) {
      out.push({ ...base, body: item.summary || item.title, news: true })
      continue
    }
    // One left unopened, or one that failed to load, is left for a later run rather than filed as news.
    if (opened >= limit || (opts.until && item.publishedAt < opts.until)) continue
    opened++
    try {
      const md = ubisoftArticleMarkdown(await getText(fetchFn, url, { accept: 'text/html' }))
      if (md) out.push(ubisoftPatch(item, md) ? { ...base, body: md } : { ...base, body: item.summary || item.title, news: true })
    } catch {
      // the next poll tries it again
    }
  }
  return out
}

const mojangNotes = async (fetchFn: FetchFn, s: SourceDef): Promise<Post[]> => {
  const base = s.url.replace(/[^/]+$/, '')
  const d = await getJson<{ entries: MojangEntry[] }>(fetchFn, s.url)
  const bodies: Record<string, string> = {}
  for (const e of d.entries.slice(0, 5)) {
    if (!e.contentPath) continue
    try {
      bodies[e.version ?? e.title] = (await getJson<{ body?: string }>(fetchFn, `${base}${e.contentPath}`)).body ?? ''
    } catch {
      // the short text stands in
    }
  }
  // Only the entries read in full become updates: an older one's short teaser would make an update with no real notes.
  return parseMojangNotes(s.id, d.entries.slice(0, 5).filter((e) => bodies[e.version ?? e.title]), bodies)
}

/**
 * Riot's own news page for a game (Valorant): the page carries its article list as JSON (Next.js page data). Only the
 * game-updates category is read; each article is a patch note and is dated when Riot published it.
 */
export const parseRiotNews = (sourceId: string, siteOrigin: string, html: string): Post[] => {
  const raw = html.match(/<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/)?.[1]
  if (!raw) return []
  const out: Post[] = []
  const seen = new Set<string>()
  const walk = (o: unknown): void => {
    if (Array.isArray(o)) return o.forEach(walk)
    if (!o || typeof o !== 'object') return
    const r = o as Record<string, any>
    if (typeof r.title === 'string' && r.publishedAt && r.category?.machineName === 'game_updates' && r.action?.payload?.url) {
      const id = r.analytics?.contentId ?? r.action.payload.url
      if (seen.has(id)) return
      seen.add(id)
      out.push({ sourceId, postId: id, url: new URL(r.action.payload.url, siteOrigin).toString(), title: r.title, publishedAt: new Date(r.publishedAt).toISOString(), body: `${r.title}. ${r.description?.body ?? ''}`.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim() })
      return
    }
    Object.values(r).forEach(walk)
  }
  walk(JSON.parse(raw))
  return out
}

/**
 * The body of a Riot news article (playvalorant.com): the page's rich-text blades in order, as the HTML the notes parser reads.
 * The listing only carries a one-line blurb, so a patch post's notes come from its own page.
 */
export const riotArticleHtml = (html: string): string => {
  const raw = html.match(/<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/)?.[1]
  if (!raw) return ''
  const parts: string[] = []
  const walk = (o: unknown): void => {
    if (Array.isArray(o)) return o.forEach(walk)
    if (!o || typeof o !== 'object') return
    const r = o as Record<string, any>
    if (typeof r.richText?.body === 'string') parts.push(r.richText.body)
    for (const [k, v] of Object.entries(r)) if (k !== 'richText') walk(v)
  }
  walk(JSON.parse(raw))
  return parts.join('\n')
}

/** Riot's game-updates listing, then the page of each patch post: a poll opens the newest few, a backfill those since its date. */
const riotNews = async (fetchFn: FetchFn, s: SourceDef, opts: PageOpts = {}): Promise<Post[]> => {
  const listed = parseRiotNews(s.id, new URL(s.url).origin, await getText(fetchFn, s.url, { accept: 'text/html' })).filter((p) => !s.notBefore || p.publishedAt.slice(0, 10) >= s.notBefore)
  const asked = (p: Post) => looksLikePatch(p.title) && (!s.titleMatch || new RegExp(s.titleMatch, 'i').test(p.title))
  const limit = opts.until ? 20 : 4
  let opened = 0
  const out: Post[] = []
  for (const p of [...listed].sort((a, b) => b.publishedAt.localeCompare(a.publishedAt))) {
    if (!asked(p)) {
      out.push(p)
      continue
    }
    if (opened >= limit || (opts.until && p.publishedAt < opts.until)) continue
    opened++
    try {
      const body = riotArticleHtml(await getText(fetchFn, p.url, { accept: 'text/html' }))
      // A page that gave no notes is left for a later run rather than filed as an empty release.
      if (body) out.push({ ...p, body })
    } catch {
      // the next poll tries it again
    }
  }
  return out
}

/**
 * PUBG: BATTLEGROUNDS' news page (pubg.com/en/news). The list is script state in the page (`postId:11419, ... displayStartTime:"2026-12-01
 * 06:00:00" ... title:"Patch Notes - Update 44.2"`); each patch-notes post is /en/news/<postId>, labelled PC and CONSOLE, and its
 * page holds the notes in `#contentElement`.
 */
export const pubgPosts = (sourceId: string, html: string): Post[] => {
  const out: Post[] = []
  for (const m of html.matchAll(/postId:(\d+),[^]{0,1500}?displayStartTime:"(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})"[^]{0,600}?title:"((?:[^"\\]|\\.)*)"/g)) {
    const title = m[4]!.replace(/\\u002F/g, '/').replace(/\\"/g, '"').trim()
    if (!/^Patch Notes\b.*\bUpdate\s+\d/i.test(title) || out.some((p) => p.postId === m[1])) continue
    out.push({ sourceId, postId: m[1]!, url: `https://pubg.com/en/news/${m[1]}`, title, publishedAt: `${m[2]}T${m[3]}.000Z`, body: title })
  }
  return out
}

/** A PUBG news page's notes: the `#contentElement` block, its inline styles and classes dropped (they run to 90 KB for one patch). */
export const pubgArticleHtml = (html: string): string => {
  const from = html.indexOf('<div id="contentElement"')
  if (from < 0) return ''
  const to = html.indexOf('</article>', from)
  return html.slice(from, to < 0 ? undefined : to).replace(/ style="[^"]*"/g, '').replace(/ (?:data-v-[0-9a-f]+|id="isPasted"|class="[^"]*")/g, '')
}

const pubgNews = async (fetchFn: FetchFn, s: SourceDef, opts: PageOpts = {}): Promise<Post[]> => {
  const out: Post[] = []
  const limit = opts.until ? 10 : 2
  let opened = 0
  for (const p of pubgPosts(s.id, await getText(fetchFn, s.url, { accept: 'text/html' }))) {
    if (opened >= limit || (opts.until && p.publishedAt < opts.until)) continue
    opened++
    try {
      const body = pubgArticleHtml(await getText(fetchFn, p.url, { accept: 'text/html' }))
      if (body) out.push({ ...p, body })
    } catch {
      // the next poll tries it again
    }
  }
  return out
}

/**
 * No Man's Sky's release log (nomanssky.com/release-log, robots allow all): one card per patch, each with the platforms
 * the patch is out on as badges ("PC", "PS4", "PS5"; Hello Games adds one when that build ships), then the patch's own
 * page with its date and notes. A patch whose badges include PS5 is stated as available on PS5 in the body line this
 * adds, so the PS5 row is official; one without it is stated for the platforms it names only.
 */
export interface NmsLogItem { path: string; title: string; platforms: string[] }
export const nmsReleaseLog = (html: string): NmsLogItem[] => {
  const out: NmsLogItem[] = []
  for (const m of html.matchAll(/<a class="link link--inherit" href="(\/\d{4}\/\d{2}\/[a-z0-9-]+\/)">([\s\S]*?)<\/a>/g)) {
    const title = plain(m[2]!.match(/<h2>([\s\S]*?)<\/h2>/)?.[1] ?? '').trim()
    if (!title) continue
    const platforms = [...m[2]!.matchAll(/<div class="platform[^"]*">([\s\S]*?)<\/div>/g)].map((x) => plain(x[1]!).trim()).filter(Boolean)
    out.push({ path: m[1]!, title, platforms })
  }
  return out
}
export const nmsArticle = (html: string): { date?: string; body: string } => {
  const d = plain(html.match(/<span class="date">([\s\S]*?)<\/span>/)?.[1] ?? '').trim()
  const t = Date.parse(`${d} UTC`)
  const main = html.match(/<div class="post-meta[\s\S]*?<\/div>([\s\S]*?)<\/main>/)?.[1] ?? ''
  // Bold-only paragraphs are the post's headings; the greeting before the first one is not a change.
  const heads = main.replace(/<(?:script|style)[\s\S]*?<\/(?:script|style)>/gi, '').replace(/&#xA0;/g, ' ').replace(/<p>\s*<strong>([^<]+)<\/strong>\s*<\/p>/gi, '<h3>$1</h3>')
  const first = heads.search(/<h3>/)
  const body = first > 0 ? heads.slice(first) : heads
  return { date: Number.isNaN(t) ? undefined : new Date(t).toISOString(), body }
}
const nmsLog = async (fetchFn: FetchFn, s: SourceDef, opts: PageOpts = {}): Promise<Post[]> => {
  const origin = new URL(s.url).origin
  const items = nmsReleaseLog(await getText(fetchFn, s.url, { accept: 'text/html' }))
  const limit = opts.until ? 20 : 4
  const out: Post[] = []
  for (const it of items.slice(0, limit)) {
    try {
      const art = nmsArticle(await getText(fetchFn, new URL(it.path, origin).toString(), { accept: 'text/html' }))
      if (!art.date || !art.body.trim()) continue
      if (opts.until && art.date < opts.until) continue
      const names = it.platforms.map((x) => x.replace(/^Xbox Series X\/S$/, 'Xbox Series X and S'))
      const line = names.length ? `<h3>Availability</h3><ul><li>Available now on ${names.join(', ')}.</li></ul>` : ''
      out.push({ sourceId: s.id, postId: it.path, url: new URL(it.path, origin).toString(), title: it.title, publishedAt: art.date, body: line + art.body })
    } catch {
      // the next poll tries it again
    }
  }
  return out
}

/**
 * Call of Duty's official patch notes (callofduty.com/patchnotes): an index of season pages, each a living page that
 * gains one dated update after another. The pages mark an update's start in several ways: a heading that is a date
 * ("November 23, 2026", "WEDNESDAY OCTOBER 14", "November 5th, 2026"), or an element whose id is a month and day
 * ("oct14", "addnov5", "sep24global") on a mode heading, an accordion item or a paragraph. The season's opening notes
 * ("Welcome to Season 06", "Season 1 Intro") are an update of their own. Markers of one date in a row make one post,
 * running to the next date's marker or the page's end ("Related Articles"); markup is kept so the notes parser makes
 * sections and items of it. The source's url is the site's sitemap, which lists every page (the patch-notes index
 * shows only some, and none for Black Ops 6 or Modern Warfare III); `slugMatch` picks a game's pages from it. The registry
 * keeps these sources manual: the site refuses our reader's User-Agent (docs/ps5-patch-data.md).
 */
const MONTHS = ['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november', 'december']
const monthOf = (word: string): number => MONTHS.findIndex((m) => m.startsWith(word.toLowerCase().slice(0, 3)))
const COD_DATE = /^(?:(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday),?\s+)?(?:additional\s+)?([a-z]{3,9})\.?\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?(?:\s+updates?)?$/i
const COD_ID = /^(?:add)?(jan|feb|mar|apr|may|jun|jul|aug|sept?|oct|nov|dec)(\d{1,2})(?![0-9])/i
const COD_OPENING = /^(?:welcome to season|season \d+ intro)/i
export const codPatchLinks = (html: string, pageUrl: string, slugMatch: string): string[] => {
  const re = new RegExp(slugMatch, 'i')
  const out = new Set<string>()
  // Links on the index page, or <loc> entries of the sitemap; other-language copies (/th/patchnotes/…) and .html twins are left out.
  for (const m of html.matchAll(/(?:href="|<loc>)(?:https:\/\/www\.callofduty\.com)?(\/patchnotes\/\d{4}\/\d{2}\/[a-z0-9-]+)(?=["<])/gi)) if (re.test(m[1]!)) out.add(new URL(m[1]!, pageUrl).toString())
  // The path carries the year and month: newest first.
  return [...out].sort((a, b) => b.localeCompare(a))
}
export const parseCodPatchNotes = (sourceId: string, url: string, html: string, now = new Date()): Post[] => {
  const path = new URL(url).pathname.match(/\/patchnotes\/(\d{4})\/(\d{2})\//)
  if (!path) return []
  const pathYear = Number(path[1])
  const pathMonth = Number(path[2]) - 1
  const page = plain(html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/)?.[1] ?? '').trim()
  // "Call of Duty: Modern Warfare 4 Season 1 Patch Notes" -> "Season 1"; a page with no season keeps its own name.
  const label = page.match(/\b(season \d+(?: reloaded)?|preseason|beta|launch)\b/i)?.[1] ?? page.replace(/\s*patch notes$/i, '')
  if (!label) return []
  const toc = new Map<string, string>()
  for (const m of html.matchAll(/<a href="#([\w-]+)"[^>]*>([\s\S]*?)<\/a>/gi)) toc.set(m[1]!.toLowerCase(), plain(m[2]!).trim())
  // A date with no year belongs to the page's season, which runs a few months either side of the page's month: a month
  // well before it is the next year's (a December page's "January 8"), one well after it the year before (a January page's "December 18").
  const dayOf = (month: number, day: number, year?: string): string | undefined => {
    if (month < 0 || day < 1 || day > 31) return undefined
    const y = year ? Number(year) : month < pathMonth - 6 ? pathYear + 1 : month > pathMonth + 6 ? pathYear - 1 : pathYear
    return `${y}-${String(month + 1).padStart(2, '0')}-${String(day).padStart(2, '0')}`
  }
  const fromText = (text: string): string | undefined => {
    const m = text.trim().replace(/\s+/g, ' ').match(COD_DATE)
    return m ? dayOf(monthOf(m[1]!), Number(m[2]), m[3]) : undefined
  }
  const fromId = (id: string): string | undefined => {
    const m = id.match(COD_ID)
    return m ? dayOf(monthOf(m[1]!), Number(m[2])) : undefined
  }
  // Opening notes with no date of their own belong to the season's first day: the page's earliest date, set below.
  const OPENING = 'opening'
  type Marker = { at: number; day: string; anchor?: string }
  const markers: Marker[] = []
  // Headings: their text is the surest date, then the id on or in them, then the contents line naming that id.
  const headSpans: [number, number][] = []
  for (const h of html.matchAll(/<h[23]\b[^>]*>([\s\S]*?)<\/h[23]>/gi)) {
    headSpans.push([h.index!, h.index! + h[0].length])
    const text = plain(h[1]!).trim()
    const anchor = (h[0].match(/\bid="([\w-]+)"/) ?? [])[1]
    const day = fromText(text) ?? (anchor ? fromText(toc.get(anchor.toLowerCase()) ?? '') ?? fromId(anchor) : undefined) ?? (COD_OPENING.test(text) ? OPENING : undefined)
    if (day) markers.push({ at: h.index!, day, anchor })
  }
  // Ids outside headings (an accordion item, a paragraph or a div opening a block of one date).
  for (const m of html.matchAll(/<(?:a|div|p|section)\b[^>]*\bid="([\w-]+)"/gi)) {
    if (headSpans.some(([a, b]) => m.index! >= a && m.index! < b)) continue
    const id = m[1]!
    const day = fromText(toc.get(id.toLowerCase()) ?? '') ?? fromId(id) ?? (COD_OPENING.test(toc.get(id.toLowerCase()) ?? '') ? OPENING : undefined)
    if (day) markers.push({ at: m.index!, day, anchor: id })
  }
  const firstDay = markers.map((m) => m.day).filter((d) => d !== OPENING).sort()[0]
  for (const m of markers) if (m.day === OPENING) m.day = firstDay ?? ''
  markers.sort((a, b) => a.at - b.at)
  if (!firstDay) return []
  const last = markers[markers.length - 1]!.at
  const tail = html.slice(last).search(/<h2\b[^>]*>\s*(?:<[^>]+>\s*)*(?:Related Articles|Choose your region)|<footer\b/i)
  const end = tail < 0 ? html.length : last + tail
  const posts: Post[] = []
  for (let i = 0; i < markers.length; ) {
    let j = i + 1
    while (j < markers.length && markers[j]!.day === markers[i]!.day) j++
    const { day, at } = markers[i]!
    const anchor = markers.slice(i, j).find((m) => m.anchor)?.anchor
    const body = html
      .slice(at, j < markers.length ? markers[j]!.at : end)
      // Inline styles and scripts sit between the notes; a heading that is only the date repeats the post's date.
      .replace(/<(style|script|noscript)\b[\s\S]*?<\/\1>|<!--[\s\S]*?-->/gi, '')
      .replace(/^\s*<h[23]\b[^>]*>([\s\S]*?)<\/h[23]>/i, (h, inner: string) => (fromText(plain(inner)) ? '' : h))
    i = j
    // A date still ahead (a typo, or a year read wrong) is never an update that is out; it is skipped, not moved.
    if (day > now.toISOString().slice(0, 10)) continue
    if (!plain(body).trim() || posts.some((p) => p.publishedAt.startsWith(day))) continue
    const [, mo, d] = day.split('-').map(Number) as [number, number, number]
    const name = MONTHS[mo - 1]!
    posts.push({
      sourceId,
      postId: `${url}#${day}`,
      url: anchor ? `${url}#${anchor}` : url,
      title: `${label} patch notes, ${name[0]!.toUpperCase()}${name.slice(1)} ${d}`,
      publishedAt: `${day}T12:00:00.000Z`,
      body,
    })
  }
  return posts
}
const codPatchNotes = async (fetchFn: FetchFn, s: SourceDef): Promise<Post[]> => {
  if (!s.slugMatch) throw new Error(`${s.id}: codPatchNotes needs slugMatch`)
  const out: Post[] = []
  // The two newest pages: the season under way and the end of the one before.
  for (const url of codPatchLinks(await getText(fetchFn, s.url, { accept: 'application/xml, text/html' }), s.url, s.slugMatch).slice(0, 2)) {
    try {
      out.push(...parseCodPatchNotes(s.id, url, await getText(fetchFn, url, { accept: 'text/html' })))
    } catch {
      // the next poll tries it again
    }
  }
  return out
}

/** Posts of a source that names its game(s): drop what names none, mark what is not a patch post as news. */
const forGame = (s: SourceDef, posts: Post[]): Post[] =>
  s.mentions || s.patchOnly
    ? posts
        .filter((p) => !s.mentions || namesAny(`${p.title}\n${p.body}`, s.mentions))
        .map((p) => {
          const patchPost = looksLikePatch(p.title) || looksLikePatch(p.body.slice(0, 200))
          const asked = !s.titleMatch || new RegExp(s.titleMatch, 'i').test(p.title)
          return s.patchOnly && (!patchPost || !asked || isNewsOnlyTitle(p.title)) ? { ...p, news: true } : p
        })
    : posts

/**
 * A studio's Zendesk help center, read through its public API (Santa Monica Studio, Naughty Dog and Insomniac publish their PS5 patch
 * notes this way). The source url is a section or category page; its articles, newest first, are the posts. Drafts are skipped.
 */
export interface ZendeskArticle { id: number; title: string; html_url: string; created_at: string; body?: string | null; draft?: boolean }
export const zendeskTarget = (url: string) => {
  const u = new URL(url)
  const m = u.pathname.match(/\/hc\/([a-z]{2}(?:-[a-z]{2})?)\/(sections|categories)\/(\d+)/i)
  if (!m) throw new Error(`not a help center section or category url: ${url}`)
  return { api: `${u.origin}/api/v2/help_center/${m[1]}/${m[2]}/${m[3]}/articles.json?per_page=100&sort_by=created_at&sort_order=desc` }
}
/** A title that names its own release day ("Patch 1.036.178 (July 21, 2025)") says when the patch came out; the article may have been written days before. */
const titleDay = (title: string): string | null => {
  const m = title.match(/\b(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{1,2}),\s+(\d{4})\b/i)
  const t = m ? Date.parse(`${m[1]} ${m[2]}, ${m[3]} 12:00:00 UTC`) : NaN
  return Number.isNaN(t) ? null : new Date(t).toISOString()
}
/** An article whose title names a day still ahead is the announcement of a patch that is not out yet: it is skipped until that day arrives. */
export const parseZendeskArticles = (sourceId: string, articles: ZendeskArticle[], now = Date.now()): Post[] =>
  articles
    .filter((a) => !a.draft && a.body)
    // These sections are PS5 patch notes, but a studio's help center can carry a PC article too: one that names PC, Steam or Windows in its title and not PS5 is not PS5's.
    .filter((a) => !/\b(PC|Steam|Windows)\b/i.test(a.title) || /\b(PS5|PlayStation ?5)\b/i.test(a.title))
    .filter((a) => { const d = titleDay(a.title); return !d || Date.parse(d) <= now })
    .map((a) => ({ sourceId, postId: String(a.id), url: a.html_url, title: a.title, publishedAt: titleDay(a.title) ?? new Date(a.created_at).toISOString(), body: a.body! }))

const zendeskHelp = async (fetchFn: FetchFn, s: SourceDef, opts: PageOpts): Promise<Post[]> => {
  const out: ZendeskArticle[] = []
  let next: string | null = zendeskTarget(s.url).api
  for (let page = 1; next && page <= (opts.until ? 20 : (opts.maxPages ?? 1)); page++) {
    const d: { articles: ZendeskArticle[]; next_page?: string | null } = await getJson(fetchFn, next)
    out.push(...d.articles)
    next = d.next_page ?? null
    if (opts.until && d.articles.every((a) => a.created_at < opts.until!)) break
  }
  return parseZendeskArticles(s.id, out)
}

export const fetchPosts = async (fetchFn: FetchFn, s: SourceDef, opts: PageOpts = {}): Promise<Post[]> => {
  if (s.kind === 'steamNews') return forGame(s, await steam(fetchFn, s, opts.until ? 100 : 20, opts.until))
  if (s.kind === 'pressIndex') return pressIndex(fetchFn, s, opts)
  if (s.kind === 'bluesky') return forGame(s, await bluesky(fetchFn, s, opts.until))
  if (s.kind === 'mojangNotes') return mojangNotes(fetchFn, s)
  if (s.kind === 'zendeskHelp') return forGame(s, await zendeskHelp(fetchFn, s, opts))
  if (s.kind === 'bandaiNews') return forGame(s, await bandaiNews(fetchFn, s))
  if (s.kind === 'ubisoftNews') return ubisoftNews(fetchFn, s, opts)
  if (s.kind === 'kineticNews') return forGame(s, await kineticNews(fetchFn, s, opts))
  if (s.kind === 'nmsLog') return nmsLog(fetchFn, s, opts)
  if (s.kind === 'poeForum') return forGame(s, await poeForum(fetchFn, s))
  if (s.kind === 'codPatchNotes') return codPatchNotes(fetchFn, s)
  if (s.kind === 'pubgNews') return pubgNews(fetchFn, s, opts)
  if (s.kind === 'riotNews') return forGame(s, await riotNews(fetchFn, s, opts))
  if (s.kind === 'statuspage') return forGame(s, parseStatuspage(s.id, await getText(fetchFn, s.url, { accept: 'application/rss+xml, application/xml' })))
  const body = await getText(fetchFn, s.url, { accept: s.kind === 'rss' ? 'application/rss+xml, application/atom+xml, application/xml' : 'text/html' })
  // titleOnly (Bungie's public RSS): a one-line teaser is not notes, so the post carries none and the release says so; links are relative to the feed.
  if (s.kind === 'rss' && s.titleOnly) return forGame(s, parseFeed(s.id, body, s.url).map((p) => ({ ...p, body: '' })))
  return s.kind === 'rss' ? forGame(s, parseFeed(s.id, body)) : parseLinks(s.id, s.url, body)
}
