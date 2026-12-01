// Seeds a copy of the live Feed database with this branch's registry, as Poll does before it reads any source, so a
// registry change that cannot be written (e.g. an IGDB id another game already holds) fails in CI, not in the Feed.
//   npx tsx scripts/seed-check.ts <copy of state/playscribe.db> <dir holding the feed branch's v1/info>
// No network: IGDB is off and any fetch throws. The database file is changed, so pass a copy.
import { openDb } from '../src/db.ts'
import { seedGames } from '../src/ingest/pipeline.ts'
import { deriveAutoRegistry, seedAutoGames } from '../src/ingest/autoRegistry.ts'

const [dbPath, feedDir] = process.argv.slice(2)
if (!dbPath || !feedDir) throw new Error('usage: seed-check.ts <db copy> <feed dir>')
const db = openDb(dbPath)
const log: string[] = []
const noNetwork = (async () => { throw new Error('seed-check: no network') }) as unknown as typeof fetch
await seedGames({ db, fetchFn: noNetwork, igdb: null, log: (m) => log.push(m) })
const auto = deriveAutoRegistry(`${feedDir}/v1/info`)
const seeded = seedAutoGames(db, auto.games)
for (const l of log) console.log(l)
console.log(`seed-check: hand registry seeded; auto-onboarding ${auto.games.length} derived (${seeded.written} written, ${seeded.retired} retired)`)
