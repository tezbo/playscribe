// The two halves of one lesson (#1146, #1154, 29 Dec 2026): a change to how a stored release is written reaches an app left open only when
// SHAPE_STAMP (export.ts) is raised, because the release's own updatedAt doesn't move. Used by scripts/feed-state-check.ts.

import { isDeepStrictEqual } from 'node:util'

type Release = { id: string; updatedAt?: string; notes?: { title?: string; items: { text: string }[] }[] }

/** Releases written differently though their stored data didn't change: same id, same updatedAt, another output. */
export const reshaped = (before: Map<string, Release[]>, after: Map<string, Release[]>): string[] => {
  const was = new Map([...before.values()].flat().map((r) => [r.id, r]))
  return [...after.values()].flat().filter((r) => {
    const old = was.get(r.id)
    return !!old && old.updatedAt === r.updatedAt && !isDeepStrictEqual(old, r)
  }).map((r) => r.id)
}

/** The stamp the live feed carries: no entry's updatedAt is below it, so it is the lowest one. */
export const liveStamp = (games: { updatedAt?: string | null }[]): string =>
  games.reduce((m, g) => (g.updatedAt && (!m || g.updatedAt < m) ? g.updatedAt : m), '')

/** Every note line a release shows now and wouldn't after, by release. Counted, so a repeated line that loses one copy is listed too. */
export const goneLines = (before: Map<string, Release[]>, after: Map<string, Release[]>): { id: string; lines: string[] }[] => {
  const texts = (r?: Release) => (r?.notes ?? []).flatMap((s) => s.items.map((i) => i.text))
  const now = new Map([...after.values()].flat().map((r) => [r.id, r]))
  return [...before.values()].flat().map((r) => {
    const left = new Map<string, number>()
    for (const t of texts(now.get(r.id))) left.set(t, (left.get(t) ?? 0) + 1)
    return { id: r.id, lines: texts(r).filter((t) => { const n = left.get(t) ?? 0; left.set(t, n - 1); return n <= 0 }) }
  }).filter((x) => x.lines.length)
}
