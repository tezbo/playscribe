// Feed state check: runs this working tree's backend against a snapshot of the live Feed state and compares what it would
// publish with what the live Feed publishes now, before a backend change merges.
//
//   npm run feed-state-check -- [--work <dir>] [--backfill <game,game…> --since <YYYY-MM-DD>] [--accept-word-loss]
//
// 1. Fetches the feed branch (git fetch --depth 1 origin feed): its v1/ is the live export ("before"), its state/ the database.
// 2. With --backfill, re-reads those games' official posts on a copy of the database (repairClaims, the same as a Feed backfill
//    run, at the normal rate and only through sources already in the registry).
// 3. Exports the copy with this working tree's code ("after").
// 4. Compares the top-300 PS5 coverage, games, releases and note lines, and the note words of a fixed sample (every release of
//    the top-300 index games).
//
// Guards (exit 1): releases written differently without SHAPE_STAMP raised, top-300 covered drops, the release count drops, or the sample loses words without --accept-word-loss. The
// word guard is lesson s1-parser-silent-deletion (bug-092): a parser change deleted studios' bracketed words for days because
// nothing counted words, only lines. When words go on purpose (a cleanup that drops broken lines), read the listed lines and
// pass --accept-word-loss.
//
// "Before" was exported by main as of the last Feed run, so a change merged to main since then shows up in the diff too.
import { execFileSync } from 'node:child_process'
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve, sep } from 'node:path'
import { gunzipSync } from 'node:zlib'
import { openDb } from '../src/db.ts'
import { exportStatic, SHAPE_STAMP } from '../src/export.ts'
import { confirmPs5, runIngest, seedGames } from '../src/ingest/pipeline.ts'
import { dropAssumedPs5LooseDate } from '../src/store.ts'
import { goneLines, liveStamp, reshaped } from '../src/shape.ts'
import { ps5Coverage } from './ps5-coverage.ts'
import { feedProblems, plusGameProblems, stuckAnnouncedIn } from '../src/quality.ts'

type Release = { id: string; platforms: { platform: string }[]; notes?: { title: string; items: { text: string }[] }[]; headline?: string }

const argv = process.argv.slice(2)
const opt = (f: string) => (argv.includes(f) ? argv[argv.indexOf(f) + 1] : undefined)
const work = opt('--work') ?? join(process.env.TMPDIR ?? '/tmp', 'feed-state-check')
const backfill = opt('--backfill')?.split(',').filter(Boolean) ?? []
const since = opt('--since')
const acceptWordLoss = argv.includes('--accept-word-loss')
if (backfill.length && !since) throw new Error('--backfill needs --since <YYYY-MM-DD>')

const repo = execFileSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' }).trim()
const git = (...a: string[]) => execFileSync('git', ['-C', repo, ...a], { encoding: 'utf8', maxBuffer: 1 << 30 })

// The work dir is wiped, so never one holding the repo or cwd, and otherwise only one that is missing, empty, under the OS temp
// dir, or an earlier run's (it holds state.db).
const safeToWipe = (dir: string) => {
  if (!existsSync(dir)) return true
  const real = realpathSync(dir), tmp = existsSync(tmpdir()) ? realpathSync(tmpdir()) : resolve(tmpdir())
  const inside = (p: string) => p === real || p.startsWith(real + sep)
  if (inside(realpathSync(repo)) || inside(realpathSync(process.cwd()))) return false
  return readdirSync(real).length === 0 || real.startsWith(tmp + sep) || existsSync(join(real, 'state.db'))
}
if (!safeToWipe(resolve(work))) throw new Error(`--work ${work} holds this repo or the current folder, or is not empty, not under ${tmpdir()} and not an earlier check's folder; refusing to wipe it`)

// 1. The live Feed snapshot.
rmSync(work, { recursive: true, force: true })
mkdirSync(join(work, 'before'), { recursive: true })
git('fetch', '-q', '--depth', '1', 'origin', 'feed')
const feedSha = git('rev-parse', '--short', 'FETCH_HEAD').trim()
execFileSync('sh', ['-c', `git -C "${repo}" archive FETCH_HEAD v1 state | tar -x -C "${join(work, 'before')}"`])
const db = join(work, 'state.db')
writeFileSync(db, gunzipSync(readFileSync(join(work, 'before', 'state', 'playscribe.db.gz'))))
console.log(`Live Feed ${feedSha}`)

// 2. Optional backfill on the copy.
if (backfill.length) {
  const deps = { db: openDb(db), igdb: null, repairClaims: true, fetchFn: ((u, init) => fetch(u, { ...init, headers: { ...(init?.headers as Record<string, string>), 'user-agent': 'playscribe-feed-state-check' } })) as typeof fetch, log: (m: string) => { if (/backfill|error/i.test(m)) console.log(`  ${m}`) } }
  await seedGames(deps)
  const s = await runIngest(deps, { force: true, games: backfill, until: since })
  console.log(`Backfill of ${backfill.length} games since ${since}: revised ${s.revised.length}, new ${s.created.length}, errors ${s.errors.length}`)
}

// 3. Export with this working tree. Seed the registry first, offline, as the live Feed does at the top of every run, so a game this
//    change registers (or a new registry entry) is in the export the guards below read.
const offline = (async () => { throw new Error('feed-state-check is offline') }) as unknown as typeof fetch
await seedGames({ db: openDb(db), igdb: null, fetchFn: offline, log: () => {} })
confirmPs5({ db: openDb(db), log: console.log })
// The live Feed drops these before every export, and the guards fail on one that is left (bug-308).
const loose = dropAssumedPs5LooseDate(openDb(db))
if (loose) console.log(`Assumed PS5 rows dropped, games dated only to a month, quarter or year: ${loose}`)
// The weekly info shards are carried over as the live Feed carries them, so what an export does to them is checked too (bug-300).
if (existsSync(join(work, 'before', 'v1', 'info'))) cpSync(join(work, 'before', 'v1', 'info'), join(work, 'after', 'v1', 'info'), { recursive: true })
exportStatic(openDb(db), join(work, 'after'))
const before = join(work, 'before'), after = join(work, 'after')

// 4. Compare.
const games = (dir: string) => new Map(readdirSync(join(dir, 'v1', 'games')).filter((f) => f.endsWith('.json')).map((f) => [f.slice(0, -5), (JSON.parse(readFileSync(join(dir, 'v1', 'games', f), 'utf8')).releases ?? []) as Release[]]))
const B = games(before), A = games(after)
const lines = (rs: Release[]) => rs.flatMap((r) => (r.notes ?? []).flatMap((s) => s.items.map((i) => i.text)))
const words = (t: string) => t.match(/[\p{L}\p{N}]+/gu)?.length ?? 0
const sum = (m: Map<string, Release[]>, f: (rs: Release[]) => number) => [...m.values()].reduce((n, rs) => n + f(rs), 0)

const covB = ps5Coverage(before), covA = ps5Coverage(after)
const relB = sum(B, (rs) => rs.length), relA = sum(A, (rs) => rs.length)
const linB = sum(B, (rs) => lines(rs).length), linA = sum(A, (rs) => lines(rs).length)

// The fixed sample: the top-300 index games that have a feed file.
const index = JSON.parse(readFileSync(join(repo, 'ios/Playscribe/Resources/Data/ps5-index.json'), 'utf8')).games.slice(0, 300) as { i: number }[]
const feedIndex = JSON.parse(readFileSync(join(before, 'v1', 'index.json'), 'utf8')).games as { id: string; igdbId: number }[]
const byIgdb = new Map(feedIndex.map((g) => [g.igdbId, g.id]))
const sample = index.map((g) => byIgdb.get(g.i)).filter((id): id is string => !!id && B.has(id))
const lost: { id: string; before: number; after: number; gone: string[] }[] = []
let wB = 0, wA = 0
for (const id of sample) {
  const lb = lines(B.get(id)!), la = lines(A.get(id) ?? [])
  const b = lb.reduce((n, t) => n + words(t), 0), a = la.reduce((n, t) => n + words(t), 0)
  wB += b
  wA += a
  if (a < b) {
    const kept = new Set(la)
    lost.push({ id, before: b, after: a, gone: lb.filter((t) => !kept.has(t)).slice(0, 3) })
  }
}
lost.sort((x, y) => y.before - y.after - (x.before - x.after))

const delta = (b: number, a: number) => `${b.toLocaleString('en')} → ${a.toLocaleString('en')} (${a - b >= 0 ? '+' : ''}${(a - b).toLocaleString('en')})`
const coveredOnly = (c: ReturnType<typeof ps5Coverage>) => c.rows.filter((r) => r.state === 'covered').length
console.log(`Top-300 covered (covered only): ${delta(coveredOnly(covB), coveredOnly(covA))}; with allowed: ${delta(covB.ok, covA.ok)}`)
console.log(`Games: ${delta(B.size, A.size)}  Releases: ${delta(relB, relA)}  Note lines: ${delta(linB, linA)}`)
console.log(`Sample words (${sample.length} top-300 games): ${delta(wB, wA)}`)
for (const l of lost.slice(0, 10)) console.log(`  ${l.id}: ${delta(l.before, l.after)} words; e.g. ${l.gone.map((t) => JSON.stringify(t.slice(0, 80))).join(' | ')}`)
const coverageNames = (c: ReturnType<typeof ps5Coverage>) => new Map(c.rows.map((r) => [r.igdbId, r]))
const cb = coverageNames(covB)
for (const r of covA.rows) {
  const was = cb.get(r.igdbId)?.state
  if (was && was !== r.state) console.log(`  coverage: ${r.name}: ${was} → ${r.state}`)
}

// Every guard the live Feed fails its Poll or coverage step on (ops-feed-guard-in-feed-state-check, 18 Dec): the Data quality rules
// (feedProblems: release rules, feed contract, PS Plus covers, every game has a release or a link), and the popular-list feed-file
// check of ps5-coverage --require-feed-file. #1044 passed every other check here and then reddened five Feed runs on the first.
// The lineup-games guard needs the Feed run's own IGDB lookup, which an offline check cannot make: print it, fail only on the rest.
const dataQuality = feedProblems(after, { plusGames: false })
const plusGamesNote = plusGameProblems(after)
if (plusGamesNote.length) console.log(`Not failing here (the live Feed registers them): ${plusGamesNote.join(' ')}`)
for (const p of dataQuality.slice(0, 10)) console.log(`  data quality: ${p}`)
for (const p of stuckAnnouncedIn(after)) console.log(`  still announced (not failing): ${p}`)
const noFile = covA.rows.filter((r) => r.state === 'no feed file')
for (const r of noFile) console.log(`  popular game with no feed file: ${r.name} (${r.igdbId})`)
console.log(`Feed guards: data quality ${dataQuality.length}, popular games with no feed file ${noFile.length}`)

// Every line that would leave the app, not a sample of them (#1154 went out on a sample), and the stamp that makes an open app re-read (src/shape.ts).
const gone = goneLines(B as never, A as never)
const goneCount = gone.reduce((n, g) => n + g.lines.length, 0)
const goneFile = join(work, 'gone-lines.md')
writeFileSync(goneFile, gone.map((g) => `## ${g.id}\n${g.lines.map((l) => `- ${l}`).join('\n')}\n`).join('\n'))
console.log(`Lines leaving: ${goneCount.toLocaleString('en')} in ${gone.length.toLocaleString('en')} releases${goneCount ? `; read all of them in ${goneFile}` : ''}`)
const changed = reshaped(B as never, A as never)
const floor = liveStamp(JSON.parse(readFileSync(join(before, 'v1', 'index.json'), 'utf8')).games)
const stampRaised = SHAPE_STAMP > floor
console.log(`Releases written differently with the same data: ${changed.length.toLocaleString('en')}; SHAPE_STAMP ${stampRaised ? 'raised' : 'not raised'} (live ${floor}, here ${SHAPE_STAMP})`)
for (const id of changed.slice(0, 5)) console.log(`  ${id}`)

const failures = [
  changed.length > 0 && !stampRaised && 'releases are written differently but SHAPE_STAMP (src/export.ts) is not raised, so an app left open keeps the old lines',
  dataQuality.length > 0 && `the Feed's data-quality guard fails (${dataQuality.length})`,
  noFile.length > 0 && 'a popular-list game has no feed file',
  (covA.ok < covB.ok || coveredOnly(covA) < coveredOnly(covB)) && 'top-300 covered dropped',
  relA < relB && 'the release count dropped',
  wA < wB && !acceptWordLoss && 'the sample lost words (read the lines above; pass --accept-word-loss if that was the point)',
].filter(Boolean)
if (failures.length) {
  console.log(`FAIL: ${failures.join('; ')}`)
  process.exit(1)
}
console.log('PASS')
