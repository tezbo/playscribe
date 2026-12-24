// s-11a-world-reel-feed-stills: IGDB screenshot and artwork image ids for the World reel (info shard `stills`). Image ids only, the
// same kind of thing the cover and key art already are (igdb-terms-check); the app builds the picture address from the id.
import { rankOfType, type Artwork } from './artwork.ts'

export type StillKind = 'screenshot' | 'artwork'
export interface Still {
  imageId: string
  kind: StillKind
}

export const MAX_SCREENSHOTS = 8
export const MAX_ARTWORKS = 4

interface Shot {
  image_id?: string
  width?: number
  height?: number
}

const landscape = (r: Shot) => !!r.image_id && (r.width ?? 1) >= (r.height ?? 0)

/**
 * A game's stills: landscape screenshots first (at most 8, IGDB's order), then landscape artwork that is not a logo, icon, cover,
 * infographic or concept sheet (at most 4, best type first). Each carries its kind, so the app can caption it. No image id twice.
 */
export const stillsOf = (screenshots: Shot[] | undefined, artworks: Artwork[] | undefined, typeName: (id: number | undefined) => string | undefined): Still[] => {
  const out: Still[] = []
  const seen = new Set<string>()
  const add = (imageId: string, kind: StillKind) => {
    if (seen.has(imageId)) return
    seen.add(imageId)
    out.push({ imageId, kind })
  }
  for (const s of (screenshots ?? []).filter(landscape).slice(0, MAX_SCREENSHOTS)) add(s.image_id!, 'screenshot')
  const art = (artworks ?? [])
    .filter(landscape)
    .map((a, i) => ({ id: a.image_id!, rank: rankOfType(typeName(a.artwork_type)), w: a.width ?? 0, i }))
    .filter((a) => a.rank !== undefined)
    .sort((a, b) => a.rank! - b.rank! || b.w - a.w || a.i - b.i)
  for (const a of art.slice(0, MAX_ARTWORKS)) add(a.id, 'artwork')
  return out
}
