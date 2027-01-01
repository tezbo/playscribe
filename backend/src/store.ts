import { createHash } from 'node:crypto'
import { now, type DB } from './db.ts'
import newsSources from './sources/news-sources.json' with { type: 'json' }
import { alertOf } from './alerts.ts'
import { artworkUrl, squareCoverUrl } from './artwork.ts'
import { summaryFor } from './summaries.ts'
import { digestOf, handWrittenHeadlines, headlinesOf } from './digest.ts'
import { PS5_LAUNCH } from './ps5-dates.ts'
import { registry, type Ps5Confirmed } from './registry.ts'
import { cleanText, decodeAll, dayMonthDates, alignSkewedTitleDate, hasWordGap, isPictureUrl, LEAD_IN, mergeSameTitledGroups, tagNotes, unflagTechnical, withoutSizeLines } from './ingest/notes.ts'
import { foldCreatorGroups } from './ingest/creator-groups.ts'
import type { Field, Game, KindBasis, NoteSection, Platform, PlatformRelease, PlatformStatus, Release, ReleaseKind, ReleaseLinks, Verification } from './types.ts'

// Reads and writes for the release model. Rows hold the spec's nested types as JSON.
type Row = Record<string, any>
const json = <T>(v: unknown, fallback: T): T => (typeof v === 'string' ? (JSON.parse(v) as T) : fallback)

export const coverUrl = (imageId: string) => `https://images.igdb.com/igdb/image/upload/t_cover_big_2x/${imageId}.jpg`

export const gameFromRow = (r: Row): Game => ({
  id: r.id,
  igdbId: r.igdb_id ?? null,
  name: r.name,
  cover: r.cover_image_id ? { imageId: r.cover_image_id, url: coverUrl(r.cover_image_id) } : null,
  squareCover: r.square_cover_image_id ? { imageId: r.square_cover_image_id, url: squareCoverUrl(r.square_cover_image_id) } : null,
  artwork: r.artwork_image_id ? { imageId: r.artwork_image_id, url: artworkUrl(r.artwork_image_id) } : null,
  ps5Release: r.ps5_release ?? null,
  ...(r.ps5_release_precision ? { ps5ReleasePrecision: r.ps5_release_precision } : {}),
  // The label only runs while the 1.0 is ahead; the day it arrives the fields go without waiting for the next IGDB fetch.
  ...(r.ea_since && (!r.full_release || r.full_release > now().slice(0, 10)) ? { eaSince: r.ea_since, ...(r.full_release ? { fullRelease: r.full_release, ...(r.full_release_precision ? { fullReleasePrecision: r.full_release_precision } : {}) } : {}) } : {}),
  ps5TitleIds: json(r.ps5_title_ids, []),
})

export interface GameInput {
  id: string
  name: string
  igdbId?: number | null
  coverImageId?: string | null
  artworkImageId?: string | null
  squareCoverImageId?: string | null
  steamAppId?: number | null
  ps5Release?: string | null
  ps5ReleasePrecision?: string | null
  /** Set only by an IGDB fetch (with igdbRev): null then clears an earlier value. */
  eaSince?: string | null
  fullRelease?: string | null
  fullReleasePrecision?: string | null
  igdbRev?: number
  firstRelease?: string | null
  ps5TitleIds?: string[]
}

export const upsertGame = (db: DB, g: GameInput) => {
  db.prepare(
    `INSERT INTO games (id, igdb_id, name, cover_image_id, artwork_image_id, square_cover_image_id, steam_app_id, ps5_release, ps5_release_precision, first_release, ps5_title_ids, ea_since, full_release, full_release_precision, igdb_rev, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT (id) DO UPDATE SET
       igdb_id = COALESCE(excluded.igdb_id, igdb_id), name = excluded.name,
       cover_image_id = COALESCE(excluded.cover_image_id, cover_image_id),
       artwork_image_id = COALESCE(excluded.artwork_image_id, artwork_image_id),
       -- Fetched together with the key art, so it follows it.
       square_cover_image_id = CASE WHEN excluded.artwork_image_id IS NOT NULL THEN excluded.square_cover_image_id ELSE square_cover_image_id END,
       steam_app_id = COALESCE(excluded.steam_app_id, steam_app_id),
       ps5_release = COALESCE(excluded.ps5_release, ps5_release),
       -- The precision belongs to whichever date is stored, so it changes with the date.
       ps5_release_precision = CASE WHEN excluded.ps5_release IS NOT NULL OR excluded.ps5_release_precision IS NOT NULL THEN excluded.ps5_release_precision ELSE ps5_release_precision END,
       ea_since = CASE WHEN excluded.igdb_rev > 0 THEN excluded.ea_since ELSE ea_since END,
       full_release = CASE WHEN excluded.igdb_rev > 0 THEN excluded.full_release ELSE full_release END,
       full_release_precision = CASE WHEN excluded.igdb_rev > 0 THEN excluded.full_release_precision ELSE full_release_precision END,
       igdb_rev = MAX(igdb_rev, excluded.igdb_rev),
       first_release = COALESCE(excluded.first_release, first_release),
       ps5_title_ids = CASE WHEN excluded.ps5_title_ids = '[]' THEN ps5_title_ids ELSE excluded.ps5_title_ids END`,
  ).run(g.id, g.igdbId ?? null, g.name, g.coverImageId ?? null, g.artworkImageId ?? null, g.squareCoverImageId ?? null, g.steamAppId ?? null, g.ps5Release ?? null, g.ps5ReleasePrecision ?? null, g.firstRelease ?? null, JSON.stringify(g.ps5TitleIds ?? []), g.eaSince ?? null, g.fullRelease ?? null, g.fullReleasePrecision ?? null, g.igdbRev ?? 0, now())
}

/** Auto-onboarding: writes a derived game row. Never touches a hand-registered row (auto = 0) or one that already exists under another id. */
export const upsertAutoGame = (db: DB, g: GameInput & { steamIsPcPort?: boolean }) => {
  const existing = getGameRow(db, g.id)
  if (existing && !existing.auto) return false  // hand-registered; an auto row (1) or a retired one (2) is taken over
  upsertGame(db, g)
  db.prepare('UPDATE games SET auto = 1, steam_is_pc_port = ? WHERE id = ?').run(g.steamIsPcPort ? 1 : 0, g.id)
  return true
}

/** An auto game's stored PS5 date goes, with its precision. */
export const clearPs5Date = (db: DB, id: string) => db.prepare('UPDATE games SET ps5_release = NULL, ps5_release_precision = NULL WHERE id = ? AND auto = 1').run(id)

/** A hand game takes its IGDB id over from an auto row (live or retired) that holds it under another id: that row is
 * retired and lets the id go, so the hand row can be written (games.igdb_id is unique). A hand row holding it is left alone. */
export const releaseIgdbIdFromAuto = (db: DB, igdbId: number, handId: string) => {
  const r = db.prepare('UPDATE games SET auto = 2, igdb_id = NULL WHERE igdb_id = ? AND id != ? AND auto != 0').run(igdbId, handId)
  return Number(r.changes)
}

/** A hand game whose id an auto row already had (promoted under the same id, like blade-assault-207392) owns that row: it becomes a
 * hand row (auto = 0), so retiring the derived set never hides it from the export. Returns true when the row changed. */
export const claimHandRow = (db: DB, id: string) => Number(db.prepare('UPDATE games SET auto = 0 WHERE id = ? AND auto != 0').run(id).changes) > 0

/** Auto rows no longer in the derived set (the game joined the hand registry, or lost its Steam link) are retired (auto = 2):
 * not polled, not exported, history kept. A later derivation that lists the id again reactivates it. Returns the count retired. */
export const retireAutoGames = (db: DB, keep: Set<string>) => {
  // A game added through a one-game check (source_checks) stays, whether or not the derived set lists it.
  const rows = db.prepare('SELECT id FROM games WHERE auto = 1 AND id NOT IN (SELECT game_id FROM source_checks WHERE game_id IS NOT NULL)').all() as { id: string }[]
  let n = 0
  for (const { id } of rows) if (!keep.has(id)) { db.prepare('UPDATE games SET auto = 2 WHERE id = ?').run(id); n++ }
  return n
}

/** Games followed by a device that opted in to "Help keep my games up to date". */
export const HOURLY_FOLLOWED = 'SELECT f.game_id FROM follows f JOIN devices d ON d.id = f.device_id WHERE d.hourly = 1'
/** Games that already have news, or that a player added from search: news read for them is kept. */
export const newsKeepingIds = (db: DB) =>
  (db.prepare('SELECT DISTINCT game_id FROM news UNION SELECT game_id FROM source_checks WHERE game_id IS NOT NULL').all() as { game_id: string }[]).map((r) => r.game_id)
export const hourlyFollowedIds = (db: DB) => (db.prepare(HOURLY_FOLLOWED).all() as { game_id: string }[]).map((r) => r.game_id)

/** The next auto games to poll: never polled first, then the longest ago. Hand and followed games are polled every run anyway. */
export const nextAutoSlice = (db: DB, limit: number, exclude: Set<string>) =>
  (db.prepare('SELECT * FROM games WHERE auto = 1 AND steam_app_id IS NOT NULL ORDER BY auto_polled_at IS NOT NULL, auto_polled_at, id').all() as Row[])
    .filter((g) => !exclude.has(g.id))
    .slice(0, limit)

export const markAutoPolled = (db: DB, id: string) => db.prepare('UPDATE games SET auto_polled_at = ? WHERE id = ?').run(now(), id)

export const getGameRow = (db: DB, id: string) => db.prepare('SELECT * FROM games WHERE id = ?').get(id) as Row | undefined
export const getGameByIgdb = (db: DB, igdbId: number) => db.prepare('SELECT * FROM games WHERE igdb_id = ?').get(igdbId) as Row | undefined

/** Links stored before bug-268 may name a picture as the PS5 update page: such a link is dropped when read. */
const pageLinks = ({ ps5Page, ...rest }: ReleaseLinks): ReleaseLinks => (ps5Page && !isPictureUrl(ps5Page) ? { ...rest, ps5Page } : rest)

const platformFromRow = (r: Row, links: ReleaseLinks): PlatformRelease => ({
  platform: r.platform,
  status: r.status,
  version: json(r.version, null),
  sizeBytes: json(r.size_bytes, null),
  liveAt: json(r.live_at, null),
  bundles: json(r.bundles, []),
  verification: r.verification,
  ...alertOf(r as { platform: string; status: string; verification: string; alert_from?: string | null; live_at?: string | null }, links),
})

/** A headline or key change with a word gap ("in the \ event") reads as nonsense: it goes, and the app shows no subtitle (bug-092). */
const withoutGaps = (h: { headline?: string; keyChanges?: string[] }) => {
  const keyChanges = h.keyChanges?.filter((k) => !hasWordGap(k))
  return { ...(h.headline && !hasWordGap(h.headline) ? { headline: h.headline } : {}), ...(keyChanges?.length ? { keyChanges } : {}) }
}

// Sources that say when an update went live but never what changed (a status page): a release fed only by them has no notes, however it was stored (bug-100).
const STATUS_SOURCES = new Set(Object.values(registry.games).flatMap((g) => g.sources.filter((x) => x.kind === 'statuspage').map((x) => x.id)))

export const releaseFromRow = (db: DB, r: Row): Release => {
  // Tagged on read, so stored notes follow the current platform rules.
  const sourceIds = json<string[]>(r.source_ids, [])
  const links = pageLinks(json<ReleaseLinks>(r.links, {}))
  const platformRows = db.prepare('SELECT * FROM platform_releases WHERE release_id = ? ORDER BY platform').all(r.id) as Row[]
  // Only a Steam-only release with no PS5 row: where a PS5 row exists the Steam post is about PS5 too (Quinn, #380).
  const storedNotes = sourceIds.length > 0 && sourceIds.every((id) => STATUS_SOURCES.has(id)) ? [] : json<NoteSection[]>(r.notes, [])
  const { notes: adjacent, merged } = mergeSameTitledGroups(withoutSizeLines(tagNotes(unflagTechnical(storedNotes), sourceIds.length > 0 && sourceIds.every((id) => id.endsWith('-steam')) && !platformRows.some((p) => p.platform === 'ps5')), platformRows.some((p) => p.platform === 'ps5' && json(p.size_bytes, null))))
  const { notes, folded } = foldCreatorGroups(adjacent, r.game_id)
  // Same cleanup as the notes (bug-092): a title such as "[h1]Performance…" or one with a non-breaking space.
  const displayName = alignSkewedTitleDate(dayMonthDates(cleanText(r.display_name) || r.display_name, r.announced_at), r.announced_at)
  return {
    id: r.id,
    gameId: r.game_id,
    displayName,
    kind: r.kind,
    kindBasis: r.kind_basis,
    ...(r.ps4 ? { ps4: true as const } : {}),
    announcedAt: r.announced_at,
    notes,
    ...(folded.length ? { foldedGroups: folded } : {}),
    ...(merged.length ? { mergedGroups: merged } : {}),
    digest: digestOf(notes),
    ...(summaryFor(r.id, notes.some((sec) => sec.items.length)) ?? {}),
    ...(handWrittenHeadlines().has(r.id) ? {} : withoutGaps(headlinesOf(notes, displayName))),
    sourceIds,
    links,
    platforms: platformRows.map((p) => platformFromRow(p, links)),
    revision: r.revision,
    updatedAt: r.updated_at,
  }
}

export const getRelease = (db: DB, id: string) => {
  const r = db.prepare('SELECT * FROM releases WHERE id = ?').get(id) as Row | undefined
  return r ? releaseFromRow(db, r) : null
}

export const listReleases = (db: DB, gameIds: string[], opts: { since?: string; limit?: number } = {}) => {
  if (!gameIds.length) return []
  const rows = db
    .prepare(
      `SELECT * FROM releases WHERE game_id IN (${gameIds.map(() => '?').join(',')}) AND updated_at > ?
       ORDER BY announced_at DESC LIMIT ?`,
    )
    .all(...gameIds, opts.since ?? '', opts.limit ?? 100) as Row[]
  return rows.map((r) => releaseFromRow(db, r))
}

export const previousAnnouncedAt = (db: DB, gameId: string, before: string) =>
  ((db.prepare('SELECT announced_at FROM releases WHERE game_id = ? AND announced_at < ? ORDER BY announced_at DESC LIMIT 1').get(gameId, before) as Row | undefined)
    ?.announced_at as string | undefined) ?? null

export const hashNotes = (displayName: string, notes: NoteSection[]) => createHash('sha256').update(JSON.stringify([displayName, notes])).digest('hex').slice(0, 32)

export interface ReleaseInput {
  gameId: string
  versionKey: string
  displayName: string
  kind: ReleaseKind
  kindBasis: KindBasis
  announcedAt: string
  notes: NoteSection[]
  sourceId: string
  /** A PS4 patch for a game that plays on PS5 (sticky once set). */
  ps4?: boolean
}

const countItems = (notes: NoteSection[]) => notes.reduce((n, s) => n + s.items.length, 0)

/** The words of a set of notes, titles and items in order, without bracketed labels, backslashes or punctuation. */
const plainWords = (notes: NoteSection[]) =>
  notes.flatMap((s) => [s.title, ...s.items.map((i) => i.text)]).join(' ').replace(/\[[^\]\n]*\]|\\/g, ' ').replace(/[^\p{L}\p{N}]+/gu, ' ').trim()
const bracketCount = (notes: NoteSection[]) => notes.reduce((n, s) => n + (s.title.match(/\[/g)?.length ?? 0) + s.items.reduce((m, i) => m + (i.text.match(/\[/g)?.length ?? 0), 0), 0)
/**
 * A re-read whose only change is bracketed labels coming back ("\ FG42 bipod…" read again as "[BIPOD] FG42 bipod…") replaces the
 * stored notes, even when the items split differently: every other word the reader sees is the same, in the same order (bug-092,
 * compared after the read-time cleanup, so a promo line both versions drop doesn't count; lines with a word gap are kept for the
 * comparison, since those are the lines a re-read restores). Any other
 * difference keeps the fuller rule, so a shorter or truncated re-read never replaces notes.
 */
export const onlyRestoresBrackets = (oldNotes: NoteSection[], newNotes: NoteSection[]) =>
  countItems(newNotes) > 0 && bracketCount(newNotes) > bracketCount(oldNotes) && plainWords(tagNotes(newNotes, false, true)) === plainWords(tagNotes(oldNotes, false, true))

/**
 * A re-read that only regroups: sub-headings the old parser kept as bullets are now group titles, and a lead-in line ("In terms of
 * other improvements and bug fixes, this update includes:") is gone. Every other word is the same, in the same order, so the
 * new notes replace the old ones even though they hold fewer items (Terry's 7 Dec 2026 Galactic Racer notes).
 */
export const onlyRegroups = (oldNotes: NoteSection[], newNotes: NoteSection[]) => {
  const withoutLeadIns = oldNotes.map((s) => ({ ...s, items: s.items.filter((i) => !LEAD_IN.test(i.text)) }))
  return newNotes.length > oldNotes.length && countItems(newNotes) > 0 && plainWords(newNotes) === plainWords(withoutLeadIns)
}

/**
 * A re-read that only adds spoiler flags (R-5): every item has the same text in the same group, and at least one more line is flagged
 * (Blue Prince 1.2, 7 Dec 2026). Without this the stored notes, which have no flags, would be kept for good.
 */
/** bug-188: the same texts in the same groups with fewer flagged lines (a [spoiler] box over 5 lines stopped blurring as a whole). */
export const onlyRemovesSpoilerFlags = (oldNotes: NoteSection[], newNotes: NoteSection[]) => {
  const flat = (n: NoteSection[]) => n.flatMap((s) => s.items.map((i) => ({ t: `${s.title}\u0000${i.text}`, f: i.spoiler === true })))
  const a = flat(oldNotes)
  const b = flat(newNotes)
  return a.length > 0 && a.length === b.length && a.every((x, k) => x.t === b[k]!.t && (x.f || !b[k]!.f)) && b.filter((x) => x.f).length < a.filter((x) => x.f).length
}

export const onlyAddsSpoilerFlags = (oldNotes: NoteSection[], newNotes: NoteSection[]) => {
  const flat = (n: NoteSection[]) => n.flatMap((s) => s.items.map((i) => ({ t: `${s.title}\u0000${i.text}`, f: i.spoiler === true })))
  const a = flat(oldNotes)
  const b = flat(newNotes)
  return a.length > 0 && a.length === b.length && a.every((x, k) => x.t === b[k]!.t && (!x.f || b[k]!.f)) && b.filter((x) => x.f).length > a.filter((x) => x.f).length
}

const WEB_ADDRESS = /https?:\/\/|\bwww\.[a-z0-9-]+\./i
/**
 * A re-read that only drops items holding a web address (a sign-off's social links, "[X](https://x.com/…)" read as text), every
 * other item kept word for word: fewer items, yet the better notes, since an address is never a note (V-3).
 */
export const onlyDropsAddresses = (oldNotes: NoteSection[], newNotes: NoteSection[]) => {
  const texts = (n: NoteSection[]) => n.flatMap((sec) => sec.items.map((i) => i.text))
  const kept = new Set(texts(newNotes))
  const dropped = texts(oldNotes).filter((t) => !kept.has(t))
  const old = new Set(texts(oldNotes))
  // A kept item may be the start of a dropped one: Wildlands' last item had the sign-off and its links glued on.
  return kept.size > 0 && dropped.length > 0 && dropped.every((t) => WEB_ADDRESS.test(t)) && [...kept].every((t) => old.has(t) || dropped.some((d) => d.startsWith(t)))
}

/** Creates or merges a release. Returns the id and what changed. */
export const upsertRelease = (db: DB, input: ReleaseInput): { id: string; created: boolean; revised: boolean } => {
  const id = `${input.gameId}@${input.versionKey}`
  const existing = db.prepare('SELECT * FROM releases WHERE id = ?').get(id) as Row | undefined
  const t = now()
  if (!existing) {
    db.prepare(
      `INSERT INTO releases (id, game_id, version_key, display_name, kind, kind_basis, announced_at, notes, source_ids, content_hash, created_at, updated_at, ps4)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    ).run(id, input.gameId, input.versionKey, input.displayName, input.kind, input.kindBasis, input.announcedAt, JSON.stringify(input.notes), JSON.stringify([input.sourceId]), hashNotes(input.displayName, input.notes), t, t, input.ps4 ? 1 : 0)
    return { id, created: true, revised: false }
  }
  const sourceIds = new Set<string>(json(existing.source_ids, []))
  sourceIds.add(input.sourceId)
  // Keep the fuller set of notes; a studio label beats an inferred kind; a silent (press-only)
  // release becomes a real one when an official post turns up. With as many items, the longer text wins: a backfill re-read
  // that now keeps words an older parser dropped ("the \[Fishing Festival] event", bug-092) replaces the shorter notes.
  const oldNotes = json<NoteSection[]>(existing.notes, [])
  const textLength = (n: NoteSection[]) => n.reduce((sum, sec) => sum + sec.items.reduce((m, i) => m + i.text.length, 0), 0)
  const fuller = countItems(input.notes) > countItems(oldNotes) || (countItems(input.notes) === countItems(oldNotes) && textLength(input.notes) > textLength(oldNotes))
  const notes = fuller || onlyRestoresBrackets(oldNotes, input.notes) || onlyDropsAddresses(oldNotes, input.notes) || onlyRegroups(oldNotes, input.notes) || onlyAddsSpoilerFlags(oldNotes, input.notes) || onlyRemovesSpoilerFlags(oldNotes, input.notes) ? input.notes : oldNotes
  const studioWins = input.kindBasis === 'studio' || existing.kind_basis !== 'studio'
  const kind = existing.kind === 'silent' || studioWins ? input.kind : existing.kind
  const kindBasis = existing.kind === 'silent' || studioWins ? input.kindBasis : existing.kind_basis
  const displayName = existing.kind === 'silent' ? input.displayName : existing.display_name
  const announcedAt = input.announcedAt < existing.announced_at ? input.announcedAt : existing.announced_at
  const hash = hashNotes(displayName, notes)
  const revised = hash !== existing.content_hash || kind !== existing.kind
  const sourcesChanged = sourceIds.size !== json<string[]>(existing.source_ids, []).length
  if (revised || sourcesChanged || announcedAt !== existing.announced_at)
    db.prepare(
      `UPDATE releases SET display_name = ?, kind = ?, kind_basis = ?, announced_at = ?, notes = ?, source_ids = ?, content_hash = ?,
         revision = revision + ?, updated_at = ? WHERE id = ?`,
    ).run(displayName, kind, kindBasis, announcedAt, JSON.stringify(notes), JSON.stringify([...sourceIds]), hash, revised ? 1 : 0, t, id)
  if (input.ps4 && !existing.ps4) db.prepare('UPDATE releases SET ps4 = 1, updated_at = ? WHERE id = ?').run(t, id)
  return { id, created: false, revised }
}

export const addSource = (db: DB, releaseId: string, sourceId: string) => {
  const r = db.prepare('SELECT source_ids FROM releases WHERE id = ?').get(releaseId) as Row | undefined
  const ids = new Set<string>(json(r?.source_ids, []))
  if (!r || ids.has(sourceId)) return
  ids.add(sourceId)
  db.prepare('UPDATE releases SET source_ids = ?, updated_at = ? WHERE id = ?').run(JSON.stringify([...ids]), now(), releaseId)
}

/** Records where a release's notes live. The first Steam post and the first PS5 page found are kept. */
export const addLinks = (db: DB, releaseId: string, links: ReleaseLinks) => {
  const r = db.prepare('SELECT links FROM releases WHERE id = ?').get(releaseId) as Row | undefined
  if (!r) return
  const old = pageLinks(json<ReleaseLinks>(r.links, {}))
  const next = { ...links, ...old }
  if (JSON.stringify(next) !== JSON.stringify(json(r.links, {}))) db.prepare('UPDATE releases SET links = ?, updated_at = ? WHERE id = ?').run(JSON.stringify(next), now(), releaseId)
}

export const getPlatformRow = (db: DB, releaseId: string, platform: Platform) =>
  db.prepare('SELECT * FROM platform_releases WHERE release_id = ? AND platform = ?').get(releaseId, platform) as Row | undefined

export const field = <T>(value: T, verification: Verification, sourceId: string): Field<T> => ({ value, verification, sourceId, checkedAt: now() })

const RANK: Record<Verification, number> = { assumed: 0, pending: 1, reported: 2, official: 3 }

/** A field only moves to an equal or stronger verification; official values are never overwritten automatically. */
const mergeField = <T>(old: Field<T> | null, next: Field<T> | null | undefined, force = false): Field<T> | null => {
  if (!next) return old
  if (!old || force || RANK[next.verification] > RANK[old.verification]) return next
  if (RANK[next.verification] === RANK[old.verification] && old.verification !== 'official') return next
  // Roadmap 4/9: the same fact read again keeps its value and verification but carries the new fetch date.
  if (next.value === old.value && next.verification === old.verification) return { ...old, checkedAt: next.checkedAt }
  return old
}

/**
 * When a fact went live is the earliest evidence: a second post for the same release (a hotfix note, a re-post) must not
 * push a non-official date later. Stronger evidence still wins, and a confirmation overrides.
 */
const mergeLiveAt = (old: Field<string> | null, next: Field<string> | null | undefined, force = false): Field<string> | null => {
  if (old && next && !force && RANK[next.verification] === RANK[old.verification] && old.verification !== 'official' && next.value > old.value) return { ...old, checkedAt: next.checkedAt }
  return mergeField(old, next, force)
}

export interface PlatformInput {
  status?: PlatformStatus
  version?: Field<string> | null
  sizeBytes?: Field<number> | null
  liveAt?: Field<string> | null
  bundles?: string[]
  verification: Verification
  /** A person's confirmation: may overwrite official values. */
  confirm?: boolean
}

export const upsertPlatform = (db: DB, releaseId: string, platform: Platform, p: PlatformInput) => {
  const old = getPlatformRow(db, releaseId, platform)
  const t = now()
  const oldV = (old?.verification ?? 'pending') as Verification
  const verification = !old || p.confirm || RANK[p.verification] > RANK[oldV] ? p.verification : oldV
  // Status follows the strongest evidence: once confirmed, only another confirmation changes it.
  const status = p.status && (!old || p.confirm || oldV !== 'official') ? p.status : (old?.status ?? 'unknown')
  const version = mergeField(json(old?.version, null), p.version, p.confirm)
  const sizeBytes = mergeField(json(old?.size_bytes, null), p.sizeBytes, p.confirm)
  const liveAt = mergeLiveAt(json(old?.live_at, null), p.liveAt, p.confirm)
  const bundles = p.bundles ?? json(old?.bundles, [])
  db.prepare(
    `INSERT INTO platform_releases (release_id, platform, status, version, size_bytes, live_at, bundles, verification, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT (release_id, platform) DO UPDATE SET status = excluded.status, version = excluded.version, size_bytes = excluded.size_bytes,
       live_at = excluded.live_at, bundles = excluded.bundles, verification = excluded.verification, updated_at = excluded.updated_at`,
  ).run(releaseId, platform, status, JSON.stringify(version), JSON.stringify(sizeBytes), JSON.stringify(liveAt), JSON.stringify(bundles), verification, t)
  if (old && (old.status !== status || old.verification !== verification)) db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(t, releaseId)
  if (!old) db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(t, releaseId)
}

export const addReviewItem = (
  db: DB,
  item: { releaseId: string | null; gameId: string; platform: Platform; reason: string; sourceId: string; url: string; title: string },
) =>
  db
    .prepare(
      `INSERT INTO review_items (release_id, game_id, platform, reason, source_id, url, title, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (source_id, url) DO NOTHING`,
    )
    .run(item.releaseId, item.gameId, item.platform, item.reason, item.sourceId, item.url, item.title, now())

export const markSeen = (db: DB, sourceId: string, postId: string, releaseId: string | null) =>
  db.prepare('INSERT OR IGNORE INTO seen_posts (source_id, post_id, release_id, seen_at) VALUES (?, ?, ?, ?)').run(sourceId, postId, releaseId, now())

export const isSeen = (db: DB, sourceId: string, postId: string) => !!db.prepare('SELECT 1 FROM seen_posts WHERE source_id = ? AND post_id = ?').get(sourceId, postId)

/** A seen post that made no release (null): a backfill reads a press post like that again, so a matching rule fixed since (a possessive, 25 Dec) reaches it. */
/** Backfill: the press row a post made for a game its headline is not about (single source, dated the post's own time) is removed. */
export const dropUnmatchedPressRelease = (db: DB, gameId: string, sourceId: string, publishedAt: string) => {
  const rows = db.prepare('SELECT id FROM releases WHERE game_id = ? AND announced_at = ? AND source_ids = ?').all(gameId, publishedAt, JSON.stringify([sourceId])) as { id: string }[]
  let n = 0
  for (const r of rows) if (dropAnnouncementRelease(db, r.id, sourceId, publishedAt)) n++
  return n > 0
}

export const seenWithoutRelease = (db: DB, sourceId: string, postId: string) =>
  (db.prepare('SELECT release_id AS r FROM seen_posts WHERE source_id = ? AND post_id = ?').get(sourceId, postId) as { r: string | null } | undefined)?.r === null

/**
 * Steam rule (Terry, 2026-10-27): a Steam patch counts as released on PS5. When its post said consoles get it
 * "next week", the PS5 row starts as announced; a week after the Steam release it is taken as live, dated
 * from Steam, so no update stays PC only. It earns its one alert when it goes live (alert_from), but only while the Steam post is
 * under 30 days old: for an older one the alert counts from the Steam date and stays silent (alerts.ts alertFromOf).
 */
/** A console-later Steam patch counts as live on PS5 this long after its Steam post (Terry, 2026-10-27). */
export const PS5_LIVE_AFTER_MS = 7 * 86400e3

export const promoteAnnounced = (db: DB, at = new Date(), quiet = false) => {
  const rows = db
    .prepare(
      `SELECT p.release_id, c.live_at AS pc_live FROM platform_releases p
       JOIN platform_releases c ON c.release_id = p.release_id AND c.platform = 'pc' AND c.status = 'live'
       WHERE p.platform = 'ps5' AND p.status = 'announced' AND p.verification = 'assumed' AND (p.live_at IS NULL OR p.live_at = 'null')`,
    )
    .all() as { release_id: string; pc_live: string | null }[]
  let n = 0
  for (const r of rows) {
    const pc = json<Field<string> | null>(r.pc_live, null)
    if (!pc?.value) continue
    const age = at.getTime() - Date.parse(pc.value)
    if (!(age >= PS5_LIVE_AFTER_MS)) continue
    upsertPlatform(db, r.release_id, 'ps5', { status: 'live', verification: 'assumed', liveAt: field(pc.value, 'assumed', pc.sourceId) })
    // Roadmap 11: its one alert (and the 72 h guard) counts from the moment it went live on PS5, a week after Steam, not from
    // Steam's date. Never from `at`: a run that reads the post long after that week (the first poll of an auto-onboarded game,
    // feed-stale-announced-rows) would otherwise publish a years-old patch as news. An hourly run promotes within the hour.
    // `quiet` (a backfill reading old posts): the alert counts from the Steam date, so the 72 h guard keeps it silent.
    const wentLive = new Date(Date.parse(pc.value) + PS5_LIVE_AFTER_MS).toISOString()
    db.prepare("UPDATE platform_releases SET alert_from = ? WHERE release_id = ? AND platform = 'ps5'").run(quiet ? pc.value : wentLive, r.release_id)
    n++
  }
  return n
}

/**
 * A post that stated a later time for the update (r050-feed-ps5-claim-fixes) left the PS5 row announced with that time as
 * live_at. Once the time has passed the row is live, and it earns its one alert from now. Official rows stay official:
 * this is the time the studio gave, not a person's confirmation, so it is a direct update.
 */
export const promoteStated = (db: DB, at = new Date(), quiet = false) => {
  const rows = db.prepare("SELECT release_id, live_at, verification FROM platform_releases WHERE platform = 'ps5' AND status = 'announced' AND live_at IS NOT NULL").all() as { release_id: string; live_at: string; verification: string }[]
  let n = 0
  for (const r of rows) {
    const f = json<Field<string> | null>(r.live_at, null)
    if (!f?.value || !(Date.parse(f.value) <= at.getTime())) continue
    // Its one alert counts from the moment it went live; a time long past (a backfill reading old posts) is not news, so the
    // alert guard sees that old time and stays quiet.
    // A date the press gave is not someone seeing the update out (bug-317): the row goes live, and no alert is sent on the strength of it.
    const alertFrom = r.verification === 'reported' ? new Date(Date.parse(f.value) - 30 * 86400e3).toISOString() : quiet || at.getTime() - Date.parse(f.value) > 6 * 3600e3 ? f.value : at.toISOString()
    db.prepare("UPDATE platform_releases SET status = 'live', alert_from = ?, updated_at = ? WHERE release_id = ? AND platform = 'ps5'").run(alertFrom, at.toISOString(), r.release_id)
    db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(at.toISOString(), r.release_id)
    n++
  }
  return n
}

/** bug-317: the day a press article gave, for rows stored before that day was kept. Only a reported row still announced with no date takes it. */
export const setPressDates = (db: DB, dates: Record<string, string>) => {
  const put = db.prepare("UPDATE platform_releases SET live_at = ? WHERE release_id = ? AND platform = 'ps5' AND status = 'announced' AND verification = 'reported' AND (live_at IS NULL OR live_at = 'null')")
  for (const [id, at] of Object.entries(dates)) put.run(JSON.stringify(field(at, 'reported', 'pushsquare')), id)
}

/**
 * bug-142: an assumed PS5 row whose update name says it is for the PC build (a Creator Kit post, a modding update, an SDK or
 * editor patch, "Steam Deck Update") is not a PS5 update. Drops those rows only, assumed ones, the same as the rule does for a new
 * post (`pcTitledPost`); official, reported and pending rows are someone's own word and stay. Safe to run every ingest.
 */
export const dropPcTitledAssumedPs5 = (db: DB, pcTitled: (title: string) => boolean) => {
  const rows = db
    .prepare("SELECT p.release_id, r.display_name FROM platform_releases p JOIN releases r ON r.id = p.release_id WHERE p.platform = 'ps5' AND p.verification = 'assumed'")
    .all() as { release_id: string; display_name: string }[]
  let n = 0
  for (const r of rows) {
    if (!pcTitled(r.display_name)) continue
    db.prepare("DELETE FROM platform_releases WHERE release_id = ? AND platform = 'ps5' AND verification = 'assumed'").run(r.release_id)
    db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(now(), r.release_id)
    n++
  }
  return n
}

/**
 * bug-141: a PS5 row taken as out on PS5 from a PC post (`assumed`) is official once the update's own notes name PS5 as
 * covered ("Fixed a crash on PS5"; `covered` is classify's ps5CoveredLine, so a platform list, a delay word or a known issue
 * never counts). Ingest applies the same rule to each new post; this one catches rows made before the rule or from notes
 * that arrived later. Only live rows move, only verification and the date's tag change, and a release never pushes twice
 * (pushed_at), so no alert follows. Safe to run every ingest.
 */
export const promoteAssumedNamedOnPs5 = (db: DB, covered: (text: string) => string | null) => {
  const rows = db
    .prepare(
      `SELECT p.release_id, p.live_at, r.notes FROM platform_releases p JOIN releases r ON r.id = p.release_id
       WHERE p.platform = 'ps5' AND p.verification = 'assumed' AND p.status = 'live' AND r.ps4 = 0`,
    )
    .all() as { release_id: string; live_at: string | null; notes: string }[]
  let n = 0
  for (const r of rows) {
    const text = json<NoteSection[]>(r.notes, []).flatMap((s) => [s.title ?? '', ...s.items.map((i) => i.text)]).filter(Boolean).join('\n')
    if (!covered(text)) continue
    const f = json<Field<string> | null>(r.live_at, null)
    const liveAt = f?.value ? JSON.stringify({ ...f, verification: 'official' }) : r.live_at
    const t = now()
    db.prepare("UPDATE platform_releases SET verification = 'official', live_at = ?, updated_at = ? WHERE release_id = ? AND platform = 'ps5'").run(liveAt, t, r.release_id)
    db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(t, r.release_id)
    n++
  }
  return n
}

/** PS5 rows held announced until a time their post stated (r050, #466): promoteStated takes each live once the time passes. */
export const heldPs5Rows = (db: DB) =>
  (db.prepare("SELECT COUNT(*) AS n FROM platform_releases WHERE platform = 'ps5' AND status = 'announced' AND live_at IS NOT NULL AND live_at != 'null'").get() as { n: number }).n

/**
 * The PS5 row this very post (source and post date) created under the old rules, if it is still untouched by anyone else.
 * Two posts of one source on the same day share a release (DDV: two Steam posts a minute apart): an assumed row written by
 * the later one, on the same UTC day and not before this post, is this post's as well.
 */
const ownPs5Row = (db: DB, releaseId: string, sourceId: string, publishedAt: string) => {
  const row = getPlatformRow(db, releaseId, 'ps5')
  const f = json<Field<string> | null>(row?.live_at, null)
  if (!row || !f || f.sourceId !== sourceId) return null
  if (f.value === publishedAt) return row
  if (f.verification !== 'assumed' || f.value <= publishedAt) return null
  if (f.value.slice(0, 10) === publishedAt.slice(0, 10)) return row
  // Two posts of one release a minute apart across midnight (DDV Season of Scares): the later one wrote this time, and it is the earlier one's too.
  if (Date.parse(f.value) - Date.parse(publishedAt) <= 3600e3) return row
  // data-pc-only-titles-as-ps5: a time the post stated for a later day ("a small update coming tomorrow, October 29") is still this
  // post's claim when no other post of this source feeds the release. Within a week only; a later post would have its own time.
  const others = (db.prepare('SELECT COUNT(*) AS n FROM seen_posts WHERE release_id = ? AND source_id = ?').get(releaseId, sourceId) as { n: number }).n
  return others <= 1 && Date.parse(f.value) - Date.parse(publishedAt) <= 7 * 86400e3 ? row : null
}

/** True when this release's PS5 row is an assumed claim held announced until a time this source's post stated. */
export const heldByStatedTime = (db: DB, releaseId: string, sourceId: string) => {
  const row = getPlatformRow(db, releaseId, 'ps5')
  const f = json<Field<string> | null>(row?.live_at, null)
  return !!row && row.status === 'announced' && row.verification === 'assumed' && !!f?.value && f.sourceId === sourceId
}

/** Backfill repair: the post's old claim ("live at the post time") is replaced by what it really says. */
export const repairOwnLiveAt = (db: DB, releaseId: string, sourceId: string, publishedAt: string, liveAt: Field<string> | null, status: PlatformStatus) => {
  if (status === 'live' && liveAt?.value === publishedAt) return
  const own = ownPs5Row(db, releaseId, sourceId, publishedAt)
  if (!own) return
  // Already what the post says: leave the row (and its alert state) alone.
  if (own.status === status && json<Field<string> | null>(own.live_at, null)?.value === liveAt?.value) return
  db.prepare("UPDATE platform_releases SET status = ?, live_at = ?, alert_from = NULL, updated_at = ? WHERE release_id = ? AND platform = 'ps5'").run(status, JSON.stringify(liveAt), now(), releaseId)
  db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(now(), releaseId)
}

/**
 * Backfill repair: a PS5 download size this PC source stored that is not the PS5 size its post gives. The stored value must be one of the sizes
 * the post carries (postSizes), so a size from another post of the release, or from another source, is never touched. next is the post's own
 * PS5 size, or null when it names none (then the stored size was another platform's, or the PC download, and goes).
 */
export const repairOwnPs5Size = (db: DB, releaseId: string, sourceId: string, next: Field<number> | null, postSizes: number[]) => {
  const row = getPlatformRow(db, releaseId, 'ps5')
  const old = json<Field<number> | null>(row?.size_bytes, null)
  if (!old || old.sourceId !== sourceId || !postSizes.includes(old.value) || old.value === next?.value) return
  db.prepare("UPDATE platform_releases SET size_bytes = ?, updated_at = ? WHERE release_id = ? AND platform = 'ps5'").run(JSON.stringify(next), now(), releaseId)
  db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(now(), releaseId)
}

/** Backfill repair: a PS5 row that a test build or a PC-only post made is removed. */
export const dropOwnPs5Row = (db: DB, releaseId: string, sourceId: string, publishedAt: string) => {
  if (!ownPs5Row(db, releaseId, sourceId, publishedAt)) return
  db.prepare("DELETE FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").run(releaseId)
  db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(now(), releaseId)
}

/**
 * History: a press-only announcement ("Patch 2.12 Will Rebalance...") more than 30 days old, in a game that has since had a
 * later release live on PS5, has happened. A patch announced and then delayed with nothing after it stays announced
 * (never claim an unconfirmed release). Safe to run every ingest.
 */
export const settleOldAnnouncements = (db: DB, at = new Date()) => {
  const rows = db
    .prepare(
      `SELECT r.id, r.announced_at FROM releases r JOIN platform_releases p ON p.release_id = r.id AND p.platform = 'ps5'
       WHERE p.status = 'announced' AND p.verification = 'reported' AND r.announced_at < ?
         AND EXISTS (SELECT 1 FROM releases l JOIN platform_releases lp ON lp.release_id = l.id AND lp.platform = 'ps5' AND lp.status = 'live' WHERE l.game_id = r.game_id AND l.announced_at > r.announced_at)`,
    )
    .all(new Date(at.getTime() - 30 * 86400e3).toISOString()) as { id: string; announced_at: string }[]
  for (const r of rows) upsertPlatform(db, r.id, 'ps5', { status: 'live', verification: 'reported', liveAt: field(r.announced_at, 'reported', 'pushsquare') })
  return rows.length
}

/** A news headline for a game: title, date and link only (roadmap 17). Never the post body. */
export const addNews = (db: DB, gameId: string, post: { url: string; title: string; publishedAt: string; sourceId: string }) =>
  db
    .prepare('INSERT OR IGNORE INTO news (game_id, url, title, published_at, source_id) VALUES (?, ?, ?, ?, ?)')
    .run(gameId, post.url, decodeAll(post.title).trim().slice(0, 200), post.publishedAt, post.sourceId)

export const newsVerification = (sourceId: string): 'official' | 'reported' =>
  (newsSources.sources as Record<string, { verification?: string }>)[sourceId]?.verification === 'reported' ? 'reported' : 'official'

/**
 * Prune pass (r054-news-promo-merch-filter): news rows already stored whose headline the promo rule now hides. Steam posts are
 * markSeen, so without this the rows from before the rule stayed in the feed. Returns the removed rows for the log.
 */
export const pruneNews = (db: DB, hide: (title: string) => boolean) => {
  const rows = db.prepare('SELECT game_id, url, title FROM news').all() as { game_id: string; url: string; title: string }[]
  const gone = rows.filter((r) => hide(r.title))
  const del = db.prepare('DELETE FROM news WHERE game_id = ? AND url = ?')
  for (const r of gone) del.run(r.game_id, r.url)
  return gone.map((r) => ({ gameId: r.game_id, title: r.title }))
}

export const newsOf = (db: DB, gameId: string, limit = 20) =>
  (db.prepare('SELECT title, published_at, url, source_id FROM news WHERE game_id = ? ORDER BY published_at DESC, url LIMIT ?').all(gameId, limit) as { title: string; published_at: string; url: string; source_id: string }[]).map((n) => ({
    gameId,
    // Rows stored before the title was decoded on the way in still carry "&#039;" and "&#8217;" (39 rows, 22 games, 25 Dec).
    title: decodeAll(n.title),
    date: n.published_at,
    url: n.url,
    verification: newsVerification(n.source_id),
  }))

/**
 * Coverage audit, 2026-11-03: Steam patches dated before a game's PS5 launch were flagged live on PS5 when the
 * row was made before IGDB gave the PS5 date. Only rows taken as out on PS5 from Steam alone (`assumed`) are
 * dropped. A release whose only sources are Steam posts, announced more than a day before the PS5 launch (Steam re-dated old posts; BG3's 2021 patches), loses its PS5 row whatever its tag; launch-day patches stay. Anything a press source said about PS5 stays. Safe to run every ingest.
 */
// Each PS5 row looks up its own release by id (feed-hot-run-slow): the IN list it replaced was correlated on the row's
// verification, so SQLite read every release once per PS5 row, about 15 minutes of every run on the 12 Nov feed.
export const DROP_PRE_LAUNCH_PS5_SQL = `DELETE FROM platform_releases WHERE platform = 'ps5' AND EXISTS (
           SELECT 1 FROM releases r JOIN games g ON g.id = r.game_id
           WHERE r.id = platform_releases.release_id AND r.ps4 = 0 AND (
             (platform_releases.verification = 'assumed' AND substr(r.announced_at, 1, 10) < COALESCE(g.ps5_release, ?))
             OR (json_array_length(r.source_ids) > 0 AND NOT EXISTS (SELECT 1 FROM json_each(r.source_ids) WHERE value NOT LIKE '%-steam')
                 AND substr(r.announced_at, 1, 10) < date(COALESCE(g.ps5_release, ?), '-1 day'))))`
export const dropPreLaunchPs5 = (db: DB) => Number(db.prepare(DROP_PRE_LAUNCH_PS5_SQL).run(PS5_LAUNCH, PS5_LAUNCH).changes)

/**
 * bug-107: a game the PS5 index gives no PS5 date and no PS4 date is not on PS5, so a PS5 row assumed from its PC posts is a
 * claim about a platform it is not on. Drops those "assumed" rows only, and none of a game that has any official, pending or reported PS5
 * row (Dead Age 2, Popcorn Rocket, Synth Beasts: the studio says PS5, IGDB just lacks the date). Such a row is a person's or a source's own word and stays. Safe to run every ingest.
 */
export const dropAssumedPs5Undated = (db: DB, igdbIds: number[]) =>
  Number(
    db
      .prepare(
        `DELETE FROM platform_releases WHERE platform = 'ps5' AND verification = 'assumed' AND EXISTS (
           SELECT 1 FROM releases r JOIN games g ON g.id = r.game_id
           WHERE r.id = platform_releases.release_id AND g.igdb_id IN (SELECT value FROM json_each(?))
             AND NOT EXISTS (SELECT 1 FROM releases r2 JOIN platform_releases p2 ON p2.release_id = r2.id
                             WHERE r2.game_id = g.id AND p2.platform = 'ps5' AND p2.verification <> 'assumed'))`,
      )
      .run(JSON.stringify(igdbIds)).changes,
  )

/**
 * bug-308: a game dated only to a month, quarter or year, with no live PS5 row on a source's word, is not known to be out on PS5. A PS5 row
 * assumed from its PC posts (Beyond Contact, "2022", four of them) has nothing behind it and goes. Safe to run every ingest.
 */
export const dropAssumedPs5LooseDate = (db: DB) =>
  Number(
    db
      .prepare(
        `DELETE FROM platform_releases WHERE platform = 'ps5' AND verification = 'assumed' AND EXISTS (
           SELECT 1 FROM releases r JOIN games g ON g.id = r.game_id
           WHERE r.id = platform_releases.release_id AND g.ps5_release IS NOT NULL AND COALESCE(g.ps5_release_precision, 'day') <> 'day'
             AND NOT EXISTS (SELECT 1 FROM releases r2 JOIN platform_releases p2 ON p2.release_id = r2.id
                             WHERE r2.game_id = g.id AND p2.platform = 'ps5' AND p2.verification <> 'assumed' AND p2.status = 'live'))`,
      )
      .run().changes,
  )

/**
 * Data trust audit (r050): a PS5 row that a press source reported for a post dated before the game's PS5 release (or
 * before the PS5 existed, when the game has no PS5 date) is a PS4-era patch when the game had a PS4 release by then
 * (`ps4Since`: IGDB id to the PS4 release day, from the bundled index's `b`). It plays on PS5 through backward
 * compatibility, so it is labelled "PS4 update" and carries no PS5 version. A PS5-only game's day-one patch, announced
 * before launch, is not touched. Safe to run every ingest.
 */
const shiftDay = (day: string, days: number) => new Date(Date.parse(`${day}T00:00:00Z`) + days * 86400e3).toISOString().slice(0, 10)
export const labelPreLaunchPs4 = (db: DB, ps4Since: Map<number, string>) => {
  const rows = db
    .prepare(
      `SELECT r.id, g.igdb_id AS igdb, g.ps5_release AS ps5, substr(r.announced_at, 1, 10) AS day FROM releases r JOIN games g ON g.id = r.game_id
       JOIN platform_releases pr ON pr.release_id = r.id AND pr.platform = 'ps5'
       WHERE r.ps4 = 0 AND pr.verification = 'reported'
         AND substr(r.announced_at, 1, 10) < COALESCE(g.ps5_release, ?)
         AND EXISTS (SELECT 1 FROM json_each(r.source_ids) WHERE value NOT LIKE '%-steam')`,
    )
    .all(PS5_LAUNCH) as { id: string; igdb: number | null; ps5: string | null; day: string }[]
  const label = db.prepare('UPDATE releases SET ps4 = 1 WHERE id = ?')
  const noVersion = db.prepare("UPDATE platform_releases SET version = NULL WHERE release_id = ? AND platform = 'ps5'")
  let n = 0
  for (const r of rows) {
    // No PS5 date at all means the game reaches PS5 only as its PS4 version, so any PS4-era press row is a PS4 update.
    const since = r.igdb == null ? undefined : ps4Since.get(r.igdb)
    // A post within a week of the game's PS5 release is its day-one patch (the Witcher 3 next-gen notes, two days ahead).
    if (r.ps5 !== null && (!since || r.day < since || r.day >= shiftDay(r.ps5, -7))) continue
    label.run(r.id)
    noVersion.run(r.id)
    n++
  }
  return n
}

/** "1.4" and "1.4.0" are the same patch: trailing zero parts are dropped, keeping two parts ("2.0" stays "2.0"). */
export const versionIdentity = (key: string) => {
  const parts = key.toLowerCase().split('.')
  if (!parts.every((p) => /^\d+$/.test(p))) return key.toLowerCase()
  while (parts.length > 2 && /^0+$/.test(parts[parts.length - 1]!)) parts.pop()
  return parts.join('.')
}

/**
 * The stored release that is the same patch under another spelling of its version ("Update 1.4" from the press,
 * "Update 1.4.0" from Steam), announced within 3 days. Months apart they are different patches and stay separate.
 */
/**
 * A version number reused more than `days` after the release stored under it is a different patch ("Patch 2" in Early Access, 2024, and
 * "Post-Launch Patch 2", 2026, both key "2"): without this, the later posts merged into the old release and the new patch never showed.
 * Returns the key to store under: the plain key while it is fresh, else a dated one (`2-2026-04-14`), reusing a dated release of the
 * same number within `days` so a patch and its hotfixes stay one release.
 */
export const recycledVersionKey = (db: DB, gameId: string, versionKey: string, publishedAt: string, days: number): string => {
  const base = db.prepare('SELECT announced_at FROM releases WHERE id = ?').get(`${gameId}@${versionKey}`) as { announced_at: string } | undefined
  const gap = (a: string) => Math.abs(Date.parse(publishedAt) - Date.parse(a)) / 86400e3
  if (!base || gap(base.announced_at) <= days) return versionKey
  const dated = (db.prepare(`SELECT version_key, announced_at FROM releases WHERE game_id = ? AND version_key GLOB ?`).all(gameId, `${versionKey}-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]`) as { version_key: string; announced_at: string }[])
    .filter((r) => gap(r.announced_at) <= days)
    .sort((a, b) => gap(a.announced_at) - gap(b.announced_at))[0]
  return dated?.version_key ?? `${versionKey}-${publishedAt.slice(0, 10)}`
}

export const equivalentRelease = (db: DB, gameId: string, versionKey: string, announcedAt: string): { id: string; version_key: string } | undefined => {
  const want = versionIdentity(versionKey)
  return (
    db
      .prepare(`SELECT id, version_key FROM releases WHERE game_id = ? AND version_key != ? AND ABS(julianday(announced_at) - julianday(?)) <= 3 ORDER BY ABS(julianday(announced_at) - julianday(?))`)
      .all(gameId, versionKey, announcedAt, announcedAt) as { id: string; version_key: string }[]
  ).find((r) => versionIdentity(r.version_key) === want)
}

/**
 * A press row that reports a PS5 build number (Cyberpunk's "02.500.200") is the same patch as the earlier release of that game
 * which carries the same PS5 build (registry ps5Builds names it), when the press came up to 21 days after the studio's post
 * (bug-100 follow-up: Cyberpunk showed "PS5 update, no notes" above Update 2.5 with its notes).
 */
const sameConsoleBuild = (db: DB, s: Row): { id: string } | undefined => {
  const build = json<{ value?: string } | null>(getPlatformRow(db, s.id, 'ps5')?.version, null)?.value
  if (!build) return undefined
  return (
    db
      .prepare(`SELECT id FROM releases WHERE game_id = ? AND id != ? AND kind != 'silent' AND announced_at <= ? AND julianday(?) - julianday(announced_at) <= 21 ORDER BY announced_at DESC`)
      .all(s.game_id, s.id, s.announced_at, s.announced_at) as { id: string }[]
  ).find((r) => json<{ value?: string } | null>(getPlatformRow(db, r.id, 'ps5')?.version, null)?.value === build)
}

/**
 * Repair for duplicates stored before equivalentRelease existed: a press-only (silent) release that is the same patch as a
 * real one is folded into it (its reported PS5 version and size, its source) and removed. Safe to run every ingest.
 */
/**
 * A press row named only by its date ("major-2026-12-02") is the studio's post when a release with notes sits up to 3 days before it
 * (Fallout 76, 1 Dec Steam "World Pets Release Notes" and Push Square 2 Dec: the press row led with no notes). The same reading
 * handlePost applies when the press post arrives second; this covers the press post arriving first.
 */
const notedNeighbour = (db: DB, s: Row): { id: string } | undefined =>
  /^[a-z]+-\d{4}-\d{2}-\d{2}$/.test(s.version_key) && getPlatformRow(db, s.id, 'ps5')?.status === 'live'
    ? (
        db
          .prepare(`SELECT id, notes FROM releases WHERE game_id = ? AND id != ? AND kind != 'silent' AND announced_at <= ? AND julianday(?) - julianday(announced_at) <= 3 ORDER BY announced_at DESC`)
          .all(s.game_id, s.id, s.announced_at, s.announced_at) as { id: string; notes: string }[]
      ).find((r) => json<unknown[]>(r.notes, []).length > 0)
    : undefined

export const mergeSilentDuplicates = (db: DB) => {
  let merged = 0
  const silent = db.prepare(`SELECT * FROM releases WHERE kind = 'silent'`).all() as Row[]
  for (const s of silent) {
    const target = equivalentRelease(db, s.game_id, s.version_key, s.announced_at) ?? sameConsoleBuild(db, s) ?? notedNeighbour(db, s)
    const t = target && (db.prepare('SELECT * FROM releases WHERE id = ?').get(target.id) as Row)
    if (!t || t.kind === 'silent') continue
    const ps5 = getPlatformRow(db, s.id, 'ps5')
    if (ps5) upsertPlatform(db, t.id, 'ps5', { status: ps5.status, verification: 'reported', version: json(ps5.version, null) ?? undefined, sizeBytes: json(ps5.size_bytes, null) ?? undefined })
    const sources = new Set<string>([...json<string[]>(t.source_ids, []), ...json<string[]>(s.source_ids, [])])
    db.prepare('UPDATE releases SET source_ids = ?, updated_at = ? WHERE id = ?').run(JSON.stringify([...sources]), now(), t.id)
    db.prepare('UPDATE review_items SET release_id = ? WHERE release_id = ?').run(t.id, s.id)
    db.prepare('DELETE FROM platform_releases WHERE release_id = ?').run(s.id)
    db.prepare('DELETE FROM releases WHERE id = ?').run(s.id)
    merged++
  }
  return merged
}

/**
 * Backfill repair: a post re-read under newer naming rules (10.2.2a, not 10.2) lands on a new release; the release the same
 * post made earlier, if that post was its only source and it was announced at the same moment, was a mislabelled copy and goes.
 */
export const dropSupersededRelease = (db: DB, oldId: string, newId: string, sourceId: string) => {
  const o = db.prepare('SELECT * FROM releases WHERE id = ?').get(oldId) as Row | undefined
  const n = db.prepare('SELECT * FROM releases WHERE id = ?').get(newId) as Row | undefined
  if (!o || !n || o.game_id !== n.game_id || o.announced_at !== n.announced_at) return false
  const sources = json<string[]>(o.source_ids, [])
  if (sources.length !== 1 || sources[0] !== sourceId) return false
  db.prepare('UPDATE review_items SET release_id = ? WHERE release_id = ?').run(newId, oldId)
  db.prepare('UPDATE seen_posts SET release_id = ? WHERE release_id = ?').run(newId, oldId)
  db.prepare('DELETE FROM platform_releases WHERE release_id = ?').run(oldId)
  db.prepare('DELETE FROM releases WHERE id = ?').run(oldId)
  return true
}

/** The newest release of this game that this source gave notes for, announced in the `days` before `at` (an empty post joins it). */
export const notedReleaseBefore = (db: DB, gameId: string, sourceId: string, at: string, days: number) =>
  (db
    .prepare(`SELECT id, version_key, notes, source_ids FROM releases WHERE game_id = ? AND announced_at < ? AND julianday(?) - julianday(announced_at) <= ? ORDER BY announced_at DESC`)
    .all(gameId, at, at, days) as { id: string; version_key: string; notes: string; source_ids: string }[])
    .find((r) => json<string[]>(r.source_ids, []).includes(sourceId) && countTextItems(json<NoteSection[]>(r.notes, [])) > 0) ?? null

/** Note items with words in them: an item that is only markup ("[img src=…]", "[dynamiclink …]") does not count. */
const countTextItems = (notes: NoteSection[]) => notes.reduce((n, s) => n + s.items.filter((i) => i.text.replace(/\[\/?[^\]]*\]|\{STEAM_CLAN_IMAGE\}\S*/g, '').trim()).length, 0)

/**
 * Backfill repair: an empty post that made its own empty release under the old rules now joins the release it is about
 * (notedReleaseBefore). The old release goes when that post was its only source and it has no notes.
 */
export const dropJoinedEmptyRelease = (db: DB, oldId: string, newId: string, sourceId: string) => {
  const o = db.prepare('SELECT * FROM releases WHERE id = ?').get(oldId) as Row | undefined
  const n = db.prepare('SELECT * FROM releases WHERE id = ?').get(newId) as Row | undefined
  if (!o || !n || o.game_id !== n.game_id || countTextItems(json<NoteSection[]>(o.notes, [])) > 0) return false
  const sources = json<string[]>(o.source_ids, [])
  if (sources.length !== 1 || sources[0] !== sourceId) return false
  const posts = (db.prepare('SELECT COUNT(*) AS n FROM seen_posts WHERE release_id = ?').get(oldId) as { n: number }).n
  if (posts > 1) return false
  db.prepare('UPDATE review_items SET release_id = ? WHERE release_id = ?').run(newId, oldId)
  db.prepare('UPDATE seen_posts SET release_id = ? WHERE release_id = ?').run(newId, oldId)
  db.prepare('DELETE FROM platform_releases WHERE release_id = ?').run(oldId)
  db.prepare('DELETE FROM releases WHERE id = ?').run(oldId)
  return true
}

/**
 * Backfill repair: a release that an announcement headline ("Title Update coming this week!") made is removed when this post
 * is its only source and its day; a release other posts also feed only loses the PS5 row this post made.
 */
export const dropAnnouncementRelease = (db: DB, releaseId: string, sourceId: string, publishedAt: string) => {
  const r = db.prepare('SELECT * FROM releases WHERE id = ?').get(releaseId) as Row | undefined
  if (!r) return false
  const sources = json<string[]>(r.source_ids, [])
  if (sources.length !== 1 || sources[0] !== sourceId || r.announced_at !== publishedAt) {
    dropOwnPs5Row(db, releaseId, sourceId, publishedAt)
    return false
  }
  db.prepare('UPDATE review_items SET release_id = NULL WHERE release_id = ?').run(releaseId)
  db.prepare('UPDATE seen_posts SET release_id = NULL WHERE release_id = ?').run(releaseId)
  db.prepare('DELETE FROM platform_releases WHERE release_id = ?').run(releaseId)
  db.prepare('DELETE FROM releases WHERE id = ?').run(releaseId)
  return true
}

/** Backfill: a release the old rules named after a PC build number gets the plain name. The key and everything else stay. */
export const renameRelease = (db: DB, releaseId: string, displayName: string) => {
  const r = db.prepare('SELECT display_name, notes FROM releases WHERE id = ?').get(releaseId) as { display_name: string; notes: string } | undefined
  if (!r || r.display_name === displayName) return false
  db.prepare('UPDATE releases SET display_name = ?, content_hash = ?, revision = revision + 1, updated_at = ? WHERE id = ?').run(displayName, hashNotes(displayName, json<NoteSection[]>(r.notes, [])), now(), releaseId)
  return true
}

/**
 * Console builds the registry names for a game's releases (ps5Builds). Only a PS5 row with no version takes one, as `reported`
 * from source 'ps5-builds'; a number read from a post, or an earlier one of ours, is never overwritten by a different guess.
 */
export const applyKnownBuilds = (db: DB, builds: Record<string, Record<string, string>>): number => {
  let n = 0
  for (const [gameId, byKey] of Object.entries(builds)) {
    for (const [versionKey, build] of Object.entries(byKey)) {
      const r = db.prepare("SELECT r.id, p.version FROM releases r JOIN platform_releases p ON p.release_id = r.id AND p.platform = 'ps5' WHERE r.game_id = ? AND r.version_key = ?").get(gameId, versionKey) as { id: string; version: string } | undefined
      if (!r) continue
      const cur = json<Field<string> | null>(r.version, null)
      if (cur && cur.sourceId !== 'ps5-builds') continue
      if (cur?.value === build) continue
      // The version only: the row's status, verification and times are other facts and stay as they were.
      db.prepare("UPDATE platform_releases SET version = ? WHERE release_id = ? AND platform = 'ps5'").run(JSON.stringify(field(build, 'reported', 'ps5-builds')), r.id)
      db.prepare('UPDATE releases SET updated_at = ? WHERE id = ?').run(now(), r.id)
      n++
    }
  }
  return n
}

/**
 * PS5 updates a person confirmed on the publisher's own page (registry `ps5Confirmed`, bug-342). The release's PS5 row turns official and links
 * the page; a version the feed lacks becomes a release, with our own list of its changes if the registry has one. A page gives a day, not a minute, so a time we hold within a day of it
 * stays. Every date is the update's own, so the 72-hour alert guard keeps old ones silent.
 */
export const applyPs5Confirmed = (db: DB, confirmed: Record<string, Record<string, Ps5Confirmed>>): number => {
  const SOURCE = 'ps5-confirmed'
  const notesOf = (c: Ps5Confirmed): NoteSection[] =>
    Object.entries(c.changes ?? {}).map(([title, lines]) => ({ title, items: lines.map((text) => ({ text, ps5ProOnly: false, pcOnly: false, category: /\bfix/i.test(title) ? ('fixed' as const) : ('other' as const) })) }))
  let n = 0
  for (const [gameId, byKey] of Object.entries(confirmed)) {
    if (!db.prepare('SELECT 1 FROM games WHERE id = ?').get(gameId)) continue
    for (const [versionKey, c] of Object.entries(byKey)) {
      const id = `${gameId}@${versionKey}`
      const at = new Date(c.at).toISOString()
      const row = getPlatformRow(db, id, 'ps5')
      if (row?.verification === 'official' && row.status === 'live') continue
      if (!db.prepare('SELECT 1 FROM releases WHERE id = ?').get(id))
        upsertRelease(db, { gameId, versionKey, displayName: `${c.hotfix ? 'Hotfix' : 'Patch'} ${versionKey}`, kind: c.hotfix ? 'hotfix' : 'patch', kindBasis: 'studio', announcedAt: at, notes: notesOf(c), sourceId: SOURCE })
      const held = json<Field<string> | null>(row?.live_at, null)?.value
      const liveAt = held && Math.abs(Date.parse(held) - Date.parse(at)) <= 86400e3 ? held : at
      upsertPlatform(db, id, 'ps5', { status: 'live', verification: 'official', liveAt: field(liveAt, 'official', SOURCE) })
      addLinks(db, id, { ps5Page: c.page })
      n++
    }
  }
  return n
}

/**
 * An official post says when a PS5 update went live. A release dated earlier than every official time it has was dated by a
 * press report (a "coming next week" article, a leak): the earliest official time replaces that date. A release whose date is
 * an official time already (a studio post before Steam) is left alone.
 */
export const preferOfficialDate = (db: DB, releaseId: string): void => {
  const r = db.prepare('SELECT announced_at FROM releases WHERE id = ?').get(releaseId) as { announced_at: string } | undefined
  if (!r) return
  const rows = (db.prepare('SELECT platform, live_at FROM platform_releases WHERE release_id = ? AND live_at IS NOT NULL').all(releaseId) as { platform: string; live_at: string }[])
    .map((p) => ({ platform: p.platform, f: json<Field<string> | null>(p.live_at, null) }))
    .filter((x): x is { platform: string; f: Field<string> } => !!x.f && x.f.verification === 'official')
  // Backed: some official time (PS5 or PC post) is this date. Only a date no official row backs came from a press report.
  if (rows.some((x) => x.f.value === r.announced_at)) return
  const first = rows.filter((x) => x.platform === 'ps5').map((x) => x.f.value).sort()[0]
  // A press report is a few days off at most; a PS5 time months after the date is a console that lagged, not a wrong date.
  if (!first || first <= r.announced_at || Date.parse(first) - Date.parse(r.announced_at) > 14 * 86400e3) return
  db.prepare('UPDATE releases SET announced_at = ?, updated_at = ? WHERE id = ?').run(first, now(), releaseId)
}

export type SourceCheckStatus = 'polled' | 'no-source' | 'unknown'
export const recordSourceCheck = (db: DB, c: { igdbId: number; gameId: string | null; name: string | null; status: SourceCheckStatus; releases: number }, at = now()) =>
  db.prepare(
    `INSERT INTO source_checks (igdb_id, game_id, name, status, releases, checked_at) VALUES (?, ?, ?, ?, ?, ?)
     ON CONFLICT (igdb_id) DO UPDATE SET game_id = excluded.game_id, name = COALESCE(excluded.name, name), status = excluded.status, releases = excluded.releases, checked_at = excluded.checked_at`,
  ).run(c.igdbId, c.gameId, c.name, c.status, c.releases, at)

/** What the app reads for a game it added that has no feed page yet: newest checks first, capped so the file stays small. */
export const sourceChecks = (db: DB, limit = 500) =>
  (db.prepare('SELECT igdb_id, game_id, name, status, releases, checked_at FROM source_checks ORDER BY checked_at DESC, igdb_id LIMIT ?').all(limit) as Record<string, any>[]).map((r) => ({
    igdbId: r.igdb_id as number, gameId: (r.game_id as string | null) ?? null, status: r.status as SourceCheckStatus, releaseCount: r.releases as number, checkedAt: r.checked_at as string,
  }))

/** The game is out on PS5 on a source's word: a live PS5 row that is not our own assumption. */
export const hasStatedLivePs5 = (db: DB, gameId: string) =>
  !!db
    .prepare("SELECT 1 FROM releases r JOIN platform_releases p ON p.release_id = r.id WHERE r.game_id = ? AND p.platform = 'ps5' AND p.verification <> 'assumed' AND p.status = 'live' LIMIT 1")
    .get(gameId)
/** True when a game has a PS5 row that is someone's own word (official, pending, reported): it is on PS5 whatever the index says. */
export const hasStatedPs5 = (db: DB, gameId: string) =>
  !!db
    .prepare("SELECT 1 FROM releases r JOIN platform_releases p ON p.release_id = r.id WHERE r.game_id = ? AND p.platform = 'ps5' AND p.verification <> 'assumed' LIMIT 1")
    .get(gameId)
