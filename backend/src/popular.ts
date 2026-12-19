import { readFileSync } from 'node:fs'

/** IGDB ids of the pinned popular list (the coverage measure's top 300): these games always get a feed file and their news, however few releases they have. */
let popular: Set<number> | undefined
export const popularIds = (): Set<number> => {
  if (popular) return popular
  try { popular = new Set((JSON.parse(readFileSync(new URL('../scripts/ps5-coverage-top300.json', import.meta.url), 'utf8')) as { ids: number[] }).ids) } catch { popular = new Set() }
  return popular
}
export const isPopular = (igdbId: number | null | undefined) => igdbId != null && popularIds().has(igdbId)
