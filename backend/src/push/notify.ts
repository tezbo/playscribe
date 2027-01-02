import { createHash } from 'node:crypto'
import type { Digest } from '../digest.ts'
import { inQuietHours } from './quiet.ts'
import { alertFromOf, alertStyleOf, type AlertStyle } from '../alerts.ts'
import { now, type DB } from '../db.ts'
import { registry } from '../registry.ts'
import { getPlatformRow, getRelease } from '../store.ts'
import type { Apns, ApnsEnvironment } from './apns.ts'
import { tokenIsDead } from './apns.ts'

// Push rule (docs/ps5-patch-data.md): a release alerts once, when its PS5 row goes live. Since
// 2026-10-27 that includes a Steam patch taken as out on PS5 (verification "assumed"); they all get
// the normal alert. A release only the press reports (neither Steam nor the studio has it) earns no
// alert and is not shown; if Steam or the studio later has it, it alerts then, once.
// A later confirmation does not alert again.
// Followers with notify "major" only hear about major updates.
/** The relay matches a dead report by this, so the token itself never has to be stored or sent back. */
export const tokenSha = (token: string) => createHash('sha256').update(token.toLowerCase()).digest('hex')

export interface PushOutcome {
  releaseId: string
  sent: number
  failed: number
  style?: AlertStyle
  kind?: 'notes-arrived'
  skipped?: 'notLive' | 'alreadyPushed' | 'tooOld' | 'pushDisabled' | 'noApns'
}

/** Counts only, no generated text; null when there is nothing to count. */
/**
 * bug-225: notes in one single group with no line typed new, fixed or balance say nothing about what kind of changes they are, so the app
 * must not claim "no fixes". `unsorted: true` and `other` (the count of lines, PC-only not counted) go in the digest only then.
 */
export const unsortedDigest = (release: { notes: { items: { pcOnly?: boolean; note?: boolean }[] }[]; digest: Digest }): { unsorted?: true; other?: number } => {
  const groups = release.notes.filter((sec) => sec.items.some((i) => !i.pcOnly && !i.note))
  const d = release.digest
  return groups.length === 1 && d.new + d.fixed + d.balance === 0 && d.other > 0 ? { unsorted: true, other: d.other } : {}
}

export const digestCounts = (d: Digest): string | null => {
  if (d.new + d.fixed + d.balance + d.ps5 === 0) return null
  return [d.new && `${d.new} new`, d.fixed && `${d.fixed} fixed`, d.balance && `${d.balance} balance`, d.ps5 && `${d.ps5} PS5-only`].filter(Boolean).join(', ')
}

const MAX_HEADLINE = 60

/**
 * Alert copy, Terry's pick (8 Dec 2026, checked by Ezra, /design/alert-wording-options.md): the title says what happened, the body names
 * the game once with the update's name, and nothing is quoted from the notes, so no heading, spoiler or half sentence reaches a banner.
 * No "See what changed." (HIG: no task instructions). Curly apostrophes in what we write; the game's name is used whole. The app's own
 * alerts and its in-app pill use the same words (NotificationService, AppModel.pillText).
 */
export const ALERT_TITLE = { update: 'New PS5 update', likely: 'New update', notesAdded: 'Notes added' } as const

/** A body past this falls back to the short form without the update's name (Ezra's 110-character cap). */
export const MAX_ALERT_BODY = 110

const curly = (s: string) => s.replace(/(\p{L}|\p{N})'(?=\p{L})/gu, '$1\u2019')

/** "<Game> <update name>", the update's name dropped when empty and its leading game name dropped when it repeats it. */
export const updateLabel = (game: string, update = ''): string => {
  let u = update.trim()
  if (u.toLowerCase().startsWith(game.toLowerCase())) u = u.slice(game.length).replace(/^[\s:–-]+/, '')
  return curly(u ? `${game} ${u}` : game)
}

const fit = (body: string, fallback: string) => (body.length <= MAX_ALERT_BODY ? body : fallback)

export const ALERT_BODY = {
  /** Update out with notes already there (A-short). */
  update: (game: string) => `${curly(game)} has a new PS5 update.`,
  /** Update out before any notes: the missing notes lead, so a banner cut to two lines still says it (Iris and Nadia, 8 Dec). */
  noNotes: (game: string, update = '') =>
    fit(`No patch notes found yet for ${updateLabel(game, update)}.`, `No patch notes found yet for ${curly(game)}.`),
  /** A game whose notes no allowed source carries (registry `notesGap`, bug-169): the update is out, and we say we can't read its notes. Terry's pick, 17 Dec. */
  unreadable: (game: string, update = '', linked: NotesLinked = false) =>
    linked === 'exact'
      ? fit(`${updateLabel(game, update)} is out. Patch notes linked.`, `${curly(game)} is out. Patch notes linked.`)
      : linked === 'general'
        // A general page (registry `notesLink`) may not list this update, so it is "Official page linked." (Terry, 17 Dec). One string, easy to set.
        ? fit(`${updateLabel(game, update)} is out. Official page linked.`, `${curly(game)} is out. Official page linked.`)
        : fit(`${updateLabel(game, update)} is out. Playscribe can\u2019t read this game\u2019s notes.`, `${curly(game)} is out. Playscribe can\u2019t read this game\u2019s notes.`),
  /** Seen only on Steam or a post that doesn't name PS5 (assumed or pending): what we know, and that PS5 is likely (product owner, 16 Dec). */
  likely: (game: string, update = '') =>
    fit(`${updateLabel(game, update)} is out on PC and likely on PS5.`, `${curly(game)} is out on PC and likely on PS5.`),
  /** Notes arrived for an update that alerted without them. */
  notesAdded: (game: string, update = '') => fit(`${updateLabel(game, update)} now has patch notes.`, `Patch notes for ${curly(game)} are here.`),
}

/** Text before any colon, at most 60 characters, cut at a word boundary with an ellipsis only when cut. */
export const headlineOf = (line: string | undefined): string | null => {
  const text = (line ?? '').split(':')[0]!.replace(/\s+/g, ' ').trim()
  if (!text) return null
  if (text.length <= MAX_HEADLINE) return text
  const cut = text.slice(0, MAX_HEADLINE - 1)
  const at = cut.lastIndexOf(' ')
  return `${(at > 20 ? cut.slice(0, at) : cut).replace(/[\s,;.-]+$/, '')}…`
}

/**
 * True only when tapping through really shows a link row to the studio's own page for this update: the release's `ps5Page` on a host
 * that isn't a status page (Epic's status incident for a Fortnite version is the version's evidence, not its notes). Terry, 17 Dec.
 */
/** What the tap-through shows for an unreadable game: the update's own notes page (exact), the studio's general page, or nothing. */
/** The app shows the `notesLink` row since #1038 (b0e9b77, 18 Dec), so "Official page linked." promises a link the player finds. */
export const GENERAL_LINK_ALERT = true

export type NotesLinked = false | 'exact' | 'general'

export const linksOfficialNotes = (links: { ps5Page?: string } | undefined): boolean => {
  if (!links?.ps5Page) return false
  try {
    return !/^status\./i.test(new URL(links.ps5Page).hostname)
  } catch {
    return false
  }
}

/** A live PS5 row the publisher hasn't confirmed: the app reads it "Likely on PS5" (bug-152), and so does its alert. */
export const isLikelyOnPs5 = (verification: string | undefined) => verification === 'assumed' || verification === 'pending'

/**
 * The update-out alert: title "New PS5 update", the body naming the game (and, before notes, the update). An update seen only on Steam
 * (assumed or pending) is "New update", "<Game> <update> is out on PC and likely on PS5." (copy-alert-steam-only-likely-on-ps5). A game
 * whose notes we can't read (registry `notesGap`, bug-169) and a release with no notes says "<Game> <update> is out. Playscribe can't read
 * this game's notes." under the same title (Terry, 17 Dec); when the update links the studio's own notes page (`linksOfficialNotes`) the second sentence is "Patch notes linked." instead, and never otherwise; a likely row keeps the likely words, since they say what we know of PS5.
 */
export const alertCopy = (gameName: string, hasNotes = true, updateName = '', verification?: string, notesUnreadable = false, notesLinked: NotesLinked = false): { title: string; body: string } =>
  isLikelyOnPs5(verification)
    ? { title: ALERT_TITLE.likely, body: ALERT_BODY.likely(gameName, updateName) }
    : notesUnreadable && !hasNotes
      ? { title: ALERT_TITLE.update, body: ALERT_BODY.unreadable(gameName, updateName, notesLinked) }
      : { title: ALERT_TITLE.update, body: hasNotes ? ALERT_BODY.update(gameName) : ALERT_BODY.noNotes(gameName, updateName) }

/** The notes-added alert: its own title, so the two alerts for one update never look like duplicates (Ezra, HIG). */
export const notesAddedCopy = (gameName: string, updateName = ''): { title: string; body: string } => ({
  title: ALERT_TITLE.notesAdded,
  body: ALERT_BODY.notesAdded(gameName, updateName),
})

/** What one release's alert needs to be sent: the payload and the devices, with nothing left to read from the database. */
export interface PushJob {
  releaseId: string
  /** apns-collapse-id; the release id when absent. The notes-arrived push uses `<releaseId cut to 58 bytes>#notes` (api.md). */
  collapseId?: string
  payload: { aps: Record<string, unknown>; [k: string]: unknown }
  targets: { id: string; token: string; environment: ApnsEnvironment; quiet: { from: number; until: number; timeZone: string } | null }[]
}

export interface PushDelivery {
  outcome: PushOutcome
  log: { deviceId: string; status: number; reason: string | null }[]
  dead: { id: string; tokenSha: string }[]
}

/**
 * Step one of a push: decide, and claim the release (pushed_at) in the database. Sends nothing. The feed job calls this during the
 * poll and sends only after Publish has put the claim on the feed branch (src/cli/ingest.ts, scripts/push-send.ts); a run that fails
 * before Publish loses its claim with the rest of the run, so the release is claimed again and never alerted from an unpublished state.
 */
export const preparePs5Push = (db: DB, releaseId: string, opts: { maxAgeHours: number; allow?: boolean; hasApns?: boolean }): { outcome: PushOutcome; job?: PushJob } => {
  const out: PushOutcome = { releaseId, sent: 0, failed: 0 }
  const row = getPlatformRow(db, releaseId, 'ps5')
  const release = getRelease(db, releaseId)
  const style = row && release ? alertStyleOf(row as { status: string; verification: string }, release.links) : null
  if (!row || !release || !style) return { outcome: { ...out, skipped: 'notLive' } }
  out.style = style
  // Claim the push before sending, so two runs can never both send it.
  const claimed = db.prepare('UPDATE platform_releases SET pushed_at = ? WHERE release_id = ? AND platform = ? AND pushed_at IS NULL').run(now(), releaseId, 'ps5')
  if (!Number(claimed.changes)) return { outcome: { ...out, skipped: 'alreadyPushed' } }
  if (opts.allow === false) return { outcome: { ...out, skipped: 'pushDisabled' } }
  const liveAt = alertFromOf(row) ?? release.announcedAt
  if (Date.now() - Date.parse(liveAt) > opts.maxAgeHours * 3600_000) return { outcome: { ...out, skipped: 'tooOld' } }
  if (opts.hasApns === false) return { outcome: { ...out, skipped: 'noApns' } }

  const game = db.prepare('SELECT name FROM games WHERE id = ?').get(release.gameId) as { name: string }
  const targets = targetsFor(db, release.gameId, release.kind)

  // PC-only lines never count as PS5 notes (V-2): a release whose notes are all PC-only alerts as having none yet.
  const hasNotes = release.notes.some((sec) => sec.items.some((i) => !i.pcOnly))
  // bug-169: a game whose notes no allowed source carries gets the "can't read" alert and never waits for a Notes added one.
  const unreadable = !!registry.games[release.gameId]?.notesGap && !hasNotes
  if (!hasNotes && !unreadable) db.prepare("UPDATE platform_releases SET notes_pending = 1 WHERE release_id = ? AND platform = 'ps5'").run(releaseId)
  const payload = {
    aps: {
      alert: alertCopy(game.name, hasNotes, release.displayName, row.verification, unreadable, linksOfficialNotes(release.links) ? 'exact' : GENERAL_LINK_ALERT && registry.games[release.gameId]?.notesLink ? 'general' : false),
      sound: 'default',
      'thread-id': release.gameId,
      'interruption-level': 'active',
      'relevance-score': release.kind === 'major' ? 1 : 0.5,
      // s-09-comeback-push-reword: the app's notification service extension may reword the body on the device for a game the player
      // marked on a break or finished (play status never leaves the device). Anything it can't read, and the body stays as sent.
      'mutable-content': 1,
    },
    gameId: release.gameId,
    releaseId: release.id,
    kind: release.kind,
    // For that rewording: the update named as the standard alert names it, and its UTC day (compared with the break's day).
    label: updateLabel(game.name, release.displayName),
    day: release.announcedAt.slice(0, 10),
    digest: { new: release.digest.new, fixed: release.digest.fixed, balance: release.digest.balance, ps5: release.digest.ps5, ...unsortedDigest(release) },
    verification: row.verification,
    // The app shows "No patch notes found yet" on the update page and waits for the notes-arrived push (s-notes-build-seen-alert).
    ...(hasNotes ? {} : unreadable ? { notesReadable: false } : { notesPending: true }),
  }
  return {
    outcome: out,
    job: {
      releaseId,
      payload,
      targets,
    },
  }
}

/** The devices that follow a game at a level that hears about this kind of release, with their quiet hours. */
const targetsFor = (db: DB, gameId: string, kind: string): PushJob['targets'] =>
  (
    db
      .prepare(
        `SELECT d.id, d.apns_token, d.environment, d.quiet_from, d.quiet_until, d.quiet_tz FROM follows f JOIN devices d ON d.id = f.device_id
         WHERE f.game_id = ? AND d.apns_token IS NOT NULL AND (f.notify = 'all' OR (f.notify = 'major' AND ? = 'major'))`,
      )
      .all(gameId, kind) as { id: string; apns_token: string; environment: ApnsEnvironment; quiet_from: number | null; quiet_until: number | null; quiet_tz: string | null }[]
  ).map((t) => ({
    id: t.id,
    token: t.apns_token,
    environment: t.environment,
    quiet: t.quiet_from === null || t.quiet_until === null || !t.quiet_tz ? null : { from: t.quiet_from, until: t.quiet_until, timeZone: t.quiet_tz },
  }))

/** `<releaseId>#notes`, the release id cut to 58 bytes first so APNs' 64-byte cap never drops the suffix (api.md). */
export const notesCollapseId = (releaseId: string) => {
  let id = releaseId
  while (Buffer.byteLength(id) > 58) id = id.slice(0, -1)
  return `${id}#notes`
}

/**
 * s-notes-arrived-alert: a release whose push went out with no notes (notes_pending) earns one more full alert when its notes first
 * appear: title "Notes added", body "<Game> <display name> now has patch notes." (notesAddedCopy). Claimed once (notes_pushed_at), the same 72 h guard counted
 * from the release alert, same followers and quiet-hours path. A release that alerted with notes never gets it, so two alerts at most.
 */
export const prepareNotesArrived = (db: DB, releaseId: string, opts: { maxAgeHours: number; allow?: boolean; hasApns?: boolean }): { outcome: PushOutcome; job?: PushJob } => {
  const out: PushOutcome = { releaseId, sent: 0, failed: 0, kind: 'notes-arrived' }
  const row = db.prepare("SELECT * FROM platform_releases WHERE release_id = ? AND platform = 'ps5'").get(releaseId) as { notes_pending: number; pushed_at: string | null; alert_from: string | null; live_at: string | null; verification: string } | undefined
  const release = getRelease(db, releaseId)
  if (release && registry.games[release.gameId]?.notesGap) return { outcome: { ...out, skipped: 'notLive' } } // bug-169: these games never get a Notes added alert
  if (!row || !release || !row.notes_pending || !row.pushed_at || !release.notes.some((s) => s.items.some((i) => !i.pcOnly))) return { outcome: { ...out, skipped: 'notLive' } }
  const claimed = db.prepare("UPDATE platform_releases SET notes_pushed_at = ? WHERE release_id = ? AND platform = 'ps5' AND notes_pushed_at IS NULL").run(now(), releaseId)
  if (!Number(claimed.changes)) return { outcome: { ...out, skipped: 'alreadyPushed' } }
  if (opts.allow === false) return { outcome: { ...out, skipped: 'pushDisabled' } }
  const liveAt = alertFromOf(row) ?? release.announcedAt
  if (Date.now() - Date.parse(liveAt) > opts.maxAgeHours * 3600_000) return { outcome: { ...out, skipped: 'tooOld' } }
  if (opts.hasApns === false) return { outcome: { ...out, skipped: 'noApns' } }
  const game = db.prepare('SELECT name FROM games WHERE id = ?').get(release.gameId) as { name: string }
  const payload = {
    aps: {
      alert: notesAddedCopy(game.name, release.displayName),
      sound: 'default',
      'thread-id': release.gameId,
      'interruption-level': 'active',
      'relevance-score': release.kind === 'major' ? 1 : 0.5,
    },
    gameId: release.gameId,
    releaseId: release.id,
    kind: 'notes-arrived',
    verification: row.verification,
  }
  return { outcome: out, job: { releaseId, collapseId: notesCollapseId(releaseId), payload, targets: targetsFor(db, release.gameId, release.kind) } }
}

/** Step two: send a prepared job. Touches no database; the caller records the log and the dead tokens. */
export const deliverPush = async (apns: Apns, job: PushJob, outcome: PushOutcome): Promise<PushDelivery> => {
  const out: PushOutcome = { ...outcome }
  const log: PushDelivery['log'] = []
  const dead: PushDelivery['dead'] = []
  // Inside the device's registered quiet hours the push is passive and silent; the 72 h guard and the once-only claim are unchanged.
  const forDevice = (t: PushJob['targets'][number]) => {
    if (!t.quiet || !inQuietHours({ from: t.quiet.from, until: t.quiet.until, timeZone: t.quiet.timeZone })) return job.payload
    const { sound: _sound, ...aps } = job.payload.aps
    return { ...job.payload, aps: { ...aps, 'interruption-level': 'passive' } }
  }
  for (const t of job.targets) {
    try {
      const r = await apns.send(t.token, t.environment, forDevice(t), { collapseId: job.collapseId ?? job.releaseId })
      log.push({ deviceId: t.id, status: r.status, reason: r.reason ?? null })
      if (r.status === 200) out.sent++
      else {
        out.failed++
        if (tokenIsDead(r)) dead.push({ id: t.id, tokenSha: tokenSha(t.token) })
      }
    } catch (e) {
      out.failed++
      log.push({ deviceId: t.id, status: 0, reason: (e as Error).message })
    }
  }
  return { outcome: out, log, dead }
}

/** Prepare and send in one go (local runs and tests): the old behaviour, claim then send. */
export const pushPs5Release = async (db: DB, apns: Apns | null, releaseId: string, opts: { maxAgeHours: number; allow?: boolean }): Promise<PushOutcome> => {
  const { outcome, job } = preparePs5Push(db, releaseId, { ...opts, hasApns: !!apns })
  if (!job || !apns) return outcome
  const d = await deliverPush(apns, job, outcome)
  const ins = db.prepare('INSERT INTO push_log (release_id, device_id, status, reason, sent_at) VALUES (?, ?, ?, ?, ?)')
  for (const l of d.log) ins.run(releaseId, l.deviceId, l.status, l.reason, now())
  for (const x of d.dead) {
    // Dropped for the rest of this run, and noted so relay-dead.ts can tell the relay, which holds the lasting copy (r071).
    db.prepare('UPDATE devices SET apns_token = NULL, updated_at = ? WHERE id = ?').run(now(), x.id)
    db.prepare('INSERT OR REPLACE INTO dead_tokens (device_id, token_sha, found_at) VALUES (?, ?, ?)').run(x.id, x.tokenSha, now())
  }
  return d.outcome
}

/** After a poll in the feed job: claim every PS5 row now live and return the jobs to send after Publish (nothing is sent here). */
export const queueNewPs5 = (db: DB, opts: { maxAgeHours: number; allow?: boolean; hasApns?: boolean }) => {
  const ids = db.prepare("SELECT release_id FROM platform_releases WHERE platform = 'ps5' AND status = 'live' AND pushed_at IS NULL").all() as { release_id: string }[]
  const outcomes: PushOutcome[] = []
  const jobs: { job: PushJob; outcome: PushOutcome }[] = []
  for (const { release_id } of ids) {
    const r = preparePs5Push(db, release_id, opts)
    if (r.outcome.skipped === 'notLive') continue
    outcomes.push(r.outcome)
    if (r.job) jobs.push({ job: r.job, outcome: r.outcome })
  }
  const pending = db.prepare("SELECT release_id FROM platform_releases WHERE platform = 'ps5' AND notes_pending = 1 AND notes_pushed_at IS NULL AND pushed_at IS NOT NULL").all() as { release_id: string }[]
  for (const { release_id } of pending) {
    const r = prepareNotesArrived(db, release_id, opts)
    if (r.outcome.skipped === 'notLive') continue
    outcomes.push(r.outcome)
    if (r.job) jobs.push({ job: r.job, outcome: r.outcome })
  }
  return { outcomes, jobs }
}

/** After a poll: the one alert for each PS5 row that is now live (none for a press-only report). */
export const pushNewPs5 = async (db: DB, apns: Apns | null, opts: { maxAgeHours: number; allow?: boolean }) => {
  const ids = db
    .prepare("SELECT release_id FROM platform_releases WHERE platform = 'ps5' AND status = 'live' AND pushed_at IS NULL")
    .all() as { release_id: string }[]
  const out: PushOutcome[] = []
  for (const { release_id } of ids) {
    const o = await pushPs5Release(db, apns, release_id, opts)
    if (o.skipped !== 'notLive') out.push(o)
  }
  return out
}
