// One poll against the database at DATABASE_PATH.
//   npm run ingest [-- --hot] [-- --force] [-- --export <dir>] [-- --backfill 2024-01-01] [-- --repair-only (drop and fix existing rows, add none)] [-- --games no-mans-sky,kcd2 (only those games; no shared feeds)]
// --hot polls only the hot set (src/hot.ts) every 25 minutes, with no shared press sources.
// --export writes the static feed (src/export.ts) after polling. --backfill reads every source's
// history back to that date (Steam's last 100 posts per game, the press update list page by page,
// at the site's Crawl-delay); it implies --force.
// After the poll, each PS5 update now live gets its one alert, Steam patches included; a press-only
// report gets none
// (only when PUSH_ENABLED=1 and APNs keys are set; otherwise it is marked as alerted and the app
// raises it locally from the feed's `alert`).
import { config } from '../config.ts'
import { openDb } from '../db.ts'
import { exportOneGame, exportStatic } from '../export.ts'
import { failingSources, healthSummary } from '../health.ts'
import { infoContractProblems } from '../contract.ts'
import { feedProblems, stuckAnnouncedIn, plusGameGaps, plusGameProblems, registryCoverProblems } from '../quality.ts'
import { appendFileSync, existsSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { checkedFile, claimsCheck } from '../checked.ts'
import { Igdb } from '../ingest/igdb.ts'
import { confirmPs5, publicSummary, runIngest, seedGames } from '../ingest/pipeline.ts'
import { checkOneGame } from '../ingest/checkOne.ts'
import { deriveAutoRegistry, seedAutoGames } from '../ingest/autoRegistry.ts'
import { fetchPlus, plusGamesToRegister, plusMissingCovers, plusNamesWithoutIgdbId, plusTitleKey, resolvePlusCovers } from '../plusAuto.ts'
import { loadPlus } from '../plus.ts'
import { Apns } from '../push/apns.ts'
import { pushNewPs5, queueNewPs5 } from '../push/notify.ts'
import { alertLags, lagStats, lagStatsSummary, publicLagStats, lagSummary, recordLags } from '../alertLag.ts'

const args = process.argv.slice(2)
const exportDir = args.includes('--export') ? args[args.indexOf('--export') + 1] : undefined
const db = openDb(config.databasePath)
const igdb = config.twitch.clientId && config.twitch.clientSecret ? new Igdb(config.twitch.clientId, config.twitch.clientSecret) : null
const deps = { db, fetchFn: fetch, igdb, log: console.log }
await seedGames(deps)
confirmPs5(deps)
// Lineup games IGDB cannot identify by exact title (a bundle it lists only as separate games): a warning, not a failed Feed.
const plusUnidentified = new Set<string>()
// Auto-onboarding (0.5.4): AUTO_SLICE games a run from the derived registry (0 or unset = off; the dry run in feed.yml still prints
// what it would add). Only a full poll seeds and polls them; the hot run and a backfill never do.
const autoSlice = Number(process.env.AUTO_SLICE ?? 0) || 0
if (autoSlice > 0 && exportDir && !args.includes('--hot') && !args.includes('--backfill') && !args.includes('--igdb')) {
  const auto = deriveAutoRegistry(`${exportDir}/v1/info`)
  const seeded = seedAutoGames(db, auto.games)
  console.log(`auto-onboarding: ${auto.games.length} derived games (${seeded.written} rows written, ${seeded.retired} retired), skipped ${JSON.stringify(auto.skipped)}`)
}
const until = args.includes('--backfill') ? new Date(args[args.indexOf('--backfill') + 1]!).toISOString() : undefined
// --igdb <id>: the relay's one-game check (source on add): that game only, read now, and what was found recorded.
const igdbArg = args.includes('--igdb') ? Math.trunc(Number(args[args.indexOf('--igdb') + 1])) : 0
if (args.includes('--igdb') && !(igdbArg > 0)) throw new Error('--igdb needs an IGDB id')
const checked = igdbArg ? await checkOneGame(deps, igdbArg) : null
if (checked) console.log('source check:', JSON.stringify(checked))
const summary = igdbArg ? { polled: [], errors: [], skipped: [] } as unknown as Awaited<ReturnType<typeof runIngest>> : await runIngest(deps, { force: args.includes('--force') || !!until, until, hot: args.includes('--hot'), noNewReleases: args.includes('--repair-only'), games: args.includes('--games') ? args[args.indexOf('--games') + 1]!.split(',').filter(Boolean) : undefined, autoSlice, autoBudgetMs: Number(process.env.AUTO_BUDGET_MS ?? 9 * 60_000) })
console.log(JSON.stringify(publicSummary(summary), null, 2))
if (!args.includes('--hot') && !igdbArg) await fetchPlus(db, fetch, console.log)
// Hot runs too: the feed check fails on a lineup game with no cover, and the answers are cached, so this costs nothing once they are known.
if (!igdbArg) {
  await resolvePlusCovers(db, igdb, console.log, loadPlus().months)
  for (const m of plusMissingCovers(db, loadPlus().months)) console.log(`::warning title=PS Plus entry without cover art::${m}`)
  // bug-212: a lineup game the PS5 index lacks becomes a game of its own (release date, art, Steam news), through the same one-game check as source-on-add.
  for (const n of plusNamesWithoutIgdbId(db, loadPlus().months)) { plusUnidentified.add(plusTitleKey(n)); console.log(`::warning title=PS Plus entry IGDB cannot identify::${n}`) }
  if (!args.includes('--hot')) for (const g of plusGamesToRegister(db, loadPlus().months)) {
    // One failed lookup or a game with no Steam page has nothing to read: a warning, so one lineup game never ends the run or turns the Feed red.
    try {
      const r = await checkOneGame(deps, g.igdbId)
      console.log(`plus game ${g.name} (IGDB ${g.igdbId}):`, JSON.stringify(r))
      if (!r.gameId) { plusUnidentified.add(plusTitleKey(g.name)); console.log(`::warning title=PS Plus game with no source::${g.name}`) }
    } catch (e) {
      plusUnidentified.add(plusTitleKey(g.name))
      console.log(`::warning title=PS Plus game could not be registered::${g.name}: ${(e as Error).message}`)
    }
  }
}
const { keyId, teamId, key, topic } = config.apns
const apns = process.env.PUSH_ENABLED === '1' && keyId && teamId && key ? new Apns({ keyId, teamId, key, topic }) : null
// PUSH_DEFER=1: the Feed job could not load the relay's devices. Claiming a release now would lose its alert for everyone, so leave it for the next run.
// PUSH_QUEUE=<file>: the Feed job. Claim the releases now (the claim travels with the state into Publish) but send nothing: the jobs go to the file
// and scripts/push-send.ts sends them after Publish succeeds, so a run that fails to publish never alerts for a release the feed does not hold.
let alerts: { releaseId: string; skipped?: string }[] = []
if (process.env.PUSH_DEFER === '1') console.log('push deferred: relay devices not loaded')
else if (process.env.PUSH_QUEUE) {
  const q = queueNewPs5(db, { maxAgeHours: config.pushMaxAgeHours, hasApns: !!apns })
  alerts = q.outcomes
  writeFileSync(process.env.PUSH_QUEUE, JSON.stringify(q.jobs), { mode: 0o600 })
  console.log(`push queued for after Publish: ${q.jobs.length} releases`)
} else alerts = await pushNewPs5(db, apns, { maxAgeHours: config.pushMaxAgeHours })
if (alerts.length) console.log('alerts:', JSON.stringify(alerts.map((a) => ({ releaseId: a.releaseId, ...(a.skipped ? { skipped: a.skipped } : {}) }))))
// core-ps5-alert-lag: the hours from each newly claimed PS5 update going live to its notes reaching the feed (this run).
const lags = alertLags(db, alerts.filter((a) => a.skipped !== 'notLive').map((a) => a.releaseId))
for (const l of lags) console.log(`alert lag: ${l.releaseId} ${l.hours.toFixed(1)} h`)
const lagMd = lagSummary(lags, config.pushMaxAgeHours, true)
// s-notes-alert-lag-headline: keep each update's notes lag, and report the rolling median, p90 and worst 5 (top 300, all). Files, log and summary are public: overall figures only (t-081).
recordLags(db, lags, config.pushMaxAgeHours)
const lagWeek = publicLagStats(lagStats(db, 7))
console.log('notes lag (7 days):', JSON.stringify(lagWeek))
if (exportDir && existsSync(join(exportDir, 'state'))) writeFileSync(join(exportDir, 'state', 'notes-lag.json'), JSON.stringify({ updatedAt: new Date().toISOString(), days: 7, groups: lagWeek }, null, 2))
apns?.close()
// A one-game check (--igdb) rewrites only that game's files on top of the feed already in the output folder; without one it exports all.
if (exportDir) console.log('exported', checked && exportOneGame(db, exportDir, checked.gameId) ? { oneGame: checked.gameId } : exportStatic(db, exportDir))
// bug-checked-line (Jun, 26 Dec: "Checked 8 hours ago" on a quiet night): index.json's updatedAt is the newest DATA change, so the app's Checked
// line stood still while the Feed ran every 10 minutes. v1/checked.json is a few bytes that move only when this run really read its sources: at
// least one polled, and no more than half of them failed. A run that read nothing, or mostly failed, leaves the old time.
if (exportDir && !igdbArg) {
  if (claimsCheck(summary)) writeFileSync(join(exportDir, 'v1', 'checked.json'), checkedFile(new Date()))
  else console.log(`checked.json left as it was: ${summary.polled.length} sources polled, ${summary.errors.length} failed`)
}
// Feed health: sources failing 3 polls in a row, and the exported data's quality rules.
const sick = failingSources(db)
for (const h of sick) console.log(`::error title=Source failing::${h.sourceId} failed ${h.failStreak} polls in a row: ${h.lastError ?? h.lastStatus}`)
if (exportDir && !args.includes('--hot') && !igdbArg) for (const gap of plusGameGaps(exportDir, plusUnidentified)) console.log(`::warning title=PS Plus game incomplete::${gap}`)
const problems = exportDir ? [...feedProblems(exportDir, { plusGames: false }), ...(args.includes('--hot') || igdbArg ? [] : plusGameProblems(exportDir, plusUnidentified)), ...(igdb ? registryCoverProblems(JSON.parse(readFileSync(join(exportDir, 'v1', 'index.json'), 'utf8'))) : [])] : []
for (const p of problems) console.log(`::error title=Data quality::${p}`)
if (exportDir && !args.includes('--hot') && !igdbArg) for (const p of stuckAnnouncedIn(exportDir)) console.log(`::warning title=Still announced::${p}`)
if (exportDir) for (const p of infoContractProblems(exportDir)) console.log(`::warning title=Info shard breaks 0.2.0::${p}`)
if (process.env.GITHUB_STEP_SUMMARY) {
  const md = [lagMd ?? '', lagStatsSummary(lagWeek), healthSummary(sick), problems.length ? `## Data quality\n\n${problems.map((p) => `- ${p}`).join('\n')}\n` : ''].filter(Boolean).join('\n')
  if (md) appendFileSync(process.env.GITHUB_STEP_SUMMARY, md + '\n')
}
if (problems.length) process.exitCode = 1
if (summary.errors.length) for (const e of summary.errors) console.log(`::warning::${e.sourceId}: ${e.error}`)
db.close()
