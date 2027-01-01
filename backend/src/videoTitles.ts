// bug-319 (Jun, 0.8.1): Silksong's Gallery had a row named only "Trailer", with an Xbox logo on its picture. IGDB names most videos just
// "Trailer", and nothing in its data says which platform a video is for. YouTube's public oEmbed answer for a video gives its own title and
// channel, which say both. Used for the games with a news file (the hand-kept ones and the top 300); the title is never shown whole.
import { SOURCE_NAMES } from './quality.ts'
import { videoRank } from './videoOrder.ts'

export type Video = { youtubeId: string; name: string }
export type VideoTitle = { title: string; channel: string }

const PLAIN = /^(?:official )?(?:game )?trailer$/i
/** A video with no name of its own. */
export const isPlainName = (name: string) => PLAIN.test(name.trim())

/** For another platform: its channel is a rival store's or console's, or its title names one and not PlayStation. */
const titledOther = (v: VideoTitle) => /\b(?:xbox|nintendo|switch 2|steam|game ?pass|stadia|iphone|mac)\b/i.test(v.title) && !/\b(?:ps5|playstation)\b/i.test(v.title)
export const isOtherPlatform = (v: VideoTitle) => /^(?:id@)?xbox|^nintendo|^steam$/i.test(v.channel.trim()) || titledOther(v)

const KIND = /\b(?:trailer|teaser|gameplay|overview|deep dive|demo|dev(?:eloper)? diary|cinematic|walkthrough)\b/i
const fold = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[®™]/g, '').replace(/[\u2018\u2019]/g, "'")
const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')

/** "Hollow Knight: Silksong - Release Trailer" → "Release Trailer". Null when the title says no more than "Trailer". */
export const shortVideoName = (title: string, gameName: string): string | null => {
  const t = fold(title).replace(/[\[\uff3b(][^\])]*[\])]/g, ' ').replace(new RegExp(fold(gameName).split(/[^A-Za-z0-9']+/).filter(Boolean).map(esc).join('[^A-Za-z0-9]{1,3}'), 'ig'), ' | ')
  for (const part of t.split(/\s*[|\uff5c/•]\s*|\s+[-\u2013\u2014]{1,2}\s+|:\s+/)) {
    if (!KIND.test(part) || /[^\x20-\x7e\u2013\u2014\u201c\u201d]/.test(part)) continue
    let name = part.replace(/["\u201c\u201d]/g, '').replace(/\bofficial\b|\b(?:4k|hd|1080p|60fps|20\d\d)\b|[!.]+$|\bI (?:PS\d|PC).*$/gi, ' ').replace(/\s+/g, ' ').replace(/(?:\b(?:at|from) )?(?:\b(?:the|horror) )?\bgame awards(?: [a-z]+ showcase)?/i, '').replace(/^[^A-Za-z0-9]+|[^A-Za-z0-9']+$/g, '')
    if (/^[^a-z]+$/.test(name)) name = name.toLowerCase().replace(/\b[a-z]/g, (c) => c.toUpperCase())
    name = name.charAt(0).toUpperCase() + name.slice(1)
    // What an event's name leaves behind ("The Gameplay Trailer", "World Premiere Trailer from") is no name.
    if (/^(?:the|horror|from|at|by|x|and|with|in)\b|\b(?:from|at|for|with|by|of|and|the)$/i.test(name)) continue
    name = name.replace(/ I$/, '').replace(/\b(state of play) (?:jan|feb|mar|apr|may|june?|july?|aug|sept?|oct|nov|dec)[a-z]*\b/i, '$1').replace(/\b(?:trailer|teaser)\b/g, (w) => w.charAt(0).toUpperCase() + w.slice(1))
    // Only words of the game's own name, or none that tell one trailer from the next.
    const own = new Set(fold(gameName).toLowerCase().split(/[^a-z0-9]+/))
    if (name.toLowerCase().split(/[^a-z0-9]+/).every((w) => !w || w === 'trailer' || /^(?:new|next|video|exclusive|featured|world)$/.test(w) || own.has(w))) continue
    if (name.length >= 6 && name.length <= 42 && !isPlainName(name) && !SOURCE_NAMES.test(name) && !/^(?:the|a|new|and|of|in|for|to|with|game) ?(?:trailer|teaser)?$/i.test(name)) return name
  }
  return null
}

/** A Gallery keeps at least this many videos where the game has them. */
const FEWEST = 3

/**
 * The game's videos with plain "Trailer" rows named from their own titles. One made for another platform leaves, unless the game would be left
 * with none. A console maker's channel is also the publisher's own for some games (Forza Horizon 5), so up to three videos stay when nothing but the
 * channel says another platform; they come last. A video whose title could not be read keeps its name.
 */
export const namedVideos = (videos: Video[], gameName: string, titles: Map<string, VideoTitle>): Video[] => {
  const other = (v: Video) => { const t = titles.get(v.youtubeId); return !!t && isOtherPlatform(t) }
  const clear = videos.filter((v) => !other(v))
  const own = videos.filter((v) => other(v) && !titledOther(titles.get(v.youtubeId)!)).slice(0, Math.max(0, FEWEST - clear.length))
  const keep = [...clear, ...own]
  const last = (v: { youtubeId: string }) => Number(own.some((o) => o.youtubeId === v.youtubeId))
  return (keep.length ? keep : videos)
    .map((v, i) => {
      const t = titles.get(v.youtubeId)
      return { youtubeId: v.youtubeId, name: (t && !titledOther(t) && isPlainName(v.name) && shortVideoName(t.title, gameName)) || v.name, i }
    })
    .sort((a, b) => last(a) - last(b) || videoRank(a.name) - videoRank(b.name) || a.i - b.i)
    .map(({ youtubeId, name }) => ({ youtubeId, name }))
}

/** Titles of these videos, four at a time; one that fails is left out, and the whole read stops after `budgetMs`. */
export const readVideoTitles = async (ids: string[], fetchFn: typeof fetch, userAgent: string, budgetMs = 240_000): Promise<Map<string, VideoTitle>> => {
  const out = new Map<string, VideoTitle>()
  const queue = [...new Set(ids)], stop = Date.now() + budgetMs
  await Promise.all(Array.from({ length: 4 }, async () => {
    for (let id = queue.shift(); id && Date.now() < stop; id = queue.shift()) {
      try {
        const r = await fetchFn(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent(`https://www.youtube.com/watch?v=${id}`)}`, { headers: { 'user-agent': userAgent }, signal: AbortSignal.timeout(10_000) })
        if (!r.ok) continue
        const d = (await r.json()) as { title?: unknown; author_name?: unknown }
        if (typeof d.title === 'string') out.set(id, { title: d.title, channel: typeof d.author_name === 'string' ? d.author_name : '' })
      } catch {
        // Left as it was.
      }
    }
  }))
  return out
}
