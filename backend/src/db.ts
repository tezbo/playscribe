import { mkdirSync } from 'node:fs'
import { dirname } from 'node:path'
import { DatabaseSync } from 'node:sqlite'

// One SQLite file on the host's volume. node:sqlite keeps the image free of native modules.
export type DB = DatabaseSync

const SCHEMA = `
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

-- Model follows docs/ps5-patch-data.md. JSON columns hold the spec's nested types as-is.
CREATE TABLE IF NOT EXISTS games (
  id TEXT PRIMARY KEY,               -- our slug: registry key, else the IGDB slug
  igdb_id INTEGER UNIQUE,
  name TEXT NOT NULL,
  cover_image_id TEXT,
  artwork_image_id TEXT,             -- IGDB key art for the square tile; '' when IGDB has none
  square_cover_image_id TEXT,        -- IGDB square cover, when the studio supplied one
  steam_app_id INTEGER,
  ps5_release TEXT,                  -- YYYY-MM-DD, earliest PS5 release date
  ps5_release_precision TEXT,        -- month | quarter | year | tbd; NULL is a day
  first_release TEXT,
  ps5_title_ids TEXT NOT NULL DEFAULT '[]',
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS releases (
  id TEXT PRIMARY KEY,               -- "<gameId>@<versionKey>"
  game_id TEXT NOT NULL REFERENCES games(id),
  version_key TEXT NOT NULL,
  display_name TEXT NOT NULL,
  kind TEXT NOT NULL,                -- dayOne | hotfix | patch | major | silent
  kind_basis TEXT NOT NULL,          -- studio | inferred
  announced_at TEXT NOT NULL,
  notes TEXT NOT NULL,               -- JSON NoteSection[]
  source_ids TEXT NOT NULL,          -- JSON string[]
  links TEXT NOT NULL DEFAULT '{}',  -- JSON ReleaseLinks
  content_hash TEXT NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (game_id, version_key)
);
CREATE INDEX IF NOT EXISTS releases_by_game ON releases (game_id, announced_at DESC);

CREATE TABLE IF NOT EXISTS platform_releases (
  release_id TEXT NOT NULL REFERENCES releases(id),
  platform TEXT NOT NULL,            -- ps5 | xboxSeries | switch2 | pc
  status TEXT NOT NULL,              -- live | announced | notPlanned | unknown
  version TEXT,                      -- JSON Field<string>
  size_bytes TEXT,                   -- JSON Field<number>
  live_at TEXT,                      -- JSON Field<string>
  bundles TEXT NOT NULL DEFAULT '[]',
  verification TEXT NOT NULL,        -- official | reported | pending | assumed
  pushed_at TEXT,                    -- set once; a release never pushes twice
  updated_at TEXT NOT NULL,
  PRIMARY KEY (release_id, platform)
);

-- Posts already read, so a feed item is processed once.
CREATE TABLE IF NOT EXISTS seen_posts (
  source_id TEXT NOT NULL,
  post_id TEXT NOT NULL,
  release_id TEXT,
  seen_at TEXT NOT NULL,
  PRIMARY KEY (source_id, post_id)
);

-- Review queue: things a person has to look at before PS5 can become official.
CREATE TABLE IF NOT EXISTS review_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  release_id TEXT REFERENCES releases(id),
  game_id TEXT NOT NULL,
  platform TEXT NOT NULL,
  reason TEXT NOT NULL,              -- officialPost | steamMentionsPs5 | sourceLink
  source_id TEXT NOT NULL,
  url TEXT NOT NULL,
  title TEXT NOT NULL,
  created_at TEXT NOT NULL,
  resolved_at TEXT,
  resolution TEXT,                   -- confirmed | dismissed
  UNIQUE (source_id, url)
);

CREATE TABLE IF NOT EXISTS source_state (
  source_id TEXT PRIMARY KEY,
  last_fetched_at TEXT,
  last_status INTEGER,
  last_error TEXT,
  blocked INTEGER NOT NULL DEFAULT 0, -- 403 or robots.txt: stays off until a person changes the registry
  last_ok_at TEXT                    -- the last fetch that read the source (status 200); last_fetched_at is the last attempt
);

CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY,
  key_hash TEXT NOT NULL UNIQUE,
  apns_token TEXT UNIQUE,
  environment TEXT NOT NULL,         -- sandbox | production
  locale TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS follows (
  device_id TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  game_id TEXT NOT NULL REFERENCES games(id),
  notify TEXT NOT NULL,              -- all | major | off
  PRIMARY KEY (device_id, game_id)
);

-- IGDB cover per PS Plus lineup title, resolved by name once (null = looked, not found; retried after a week).
-- A one-game check asked for through the relay (source on add): what the Feed found for that IGDB game, and when.
-- status: polled (a source was read), no-source (no Steam page or registry source: Priya's source queue reads these), unknown (IGDB has no such game).
CREATE TABLE IF NOT EXISTS source_checks (
  igdb_id INTEGER PRIMARY KEY,
  game_id TEXT,
  name TEXT,
  status TEXT NOT NULL,
  releases INTEGER NOT NULL DEFAULT 0,
  checked_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS plus_covers (
  name TEXT PRIMARY KEY,
  cover_id TEXT,
  checked_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS plus_months (
  month TEXT PRIMARY KEY,
  data TEXT NOT NULL,
  fetched_at TEXT NOT NULL
);

-- Roadmap 17: news headlines per game. Title, date and link only, never the article text. source_id is kept for audit and never exported.
CREATE TABLE IF NOT EXISTS news (
  game_id TEXT NOT NULL REFERENCES games(id),
  url TEXT NOT NULL,
  title TEXT NOT NULL,
  published_at TEXT NOT NULL,
  source_id TEXT NOT NULL,
  PRIMARY KEY (game_id, url)
);

-- r071: devices whose APNs token came back dead in this run, for scripts/relay-dead.ts to report to the relay. Holds the
-- token's sha256, never the token, and is emptied by scrubDevices with the devices, so the published file never keeps a row.
CREATE TABLE IF NOT EXISTS dead_tokens (
  device_id TEXT PRIMARY KEY,
  token_sha TEXT NOT NULL,
  found_at TEXT NOT NULL
);

-- s-notes-alert-lag-headline: one row per PS5 update, the hours from going live on PS5 to its notes first reaching the feed.
CREATE TABLE IF NOT EXISTS alert_lags (
  release_id TEXT PRIMARY KEY,
  game_id TEXT NOT NULL,
  hours REAL NOT NULL,
  library INTEGER NOT NULL,
  top300 INTEGER NOT NULL,
  measured_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS push_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  release_id TEXT NOT NULL,
  device_id TEXT NOT NULL,
  status INTEGER NOT NULL,
  reason TEXT,
  sent_at TEXT NOT NULL
);
`

export const openDb = (path: string): DB => {
  if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true })
  const db = new DatabaseSync(path)
  db.exec(SCHEMA)
  // Columns added after the first feed went out; CREATE TABLE IF NOT EXISTS leaves old tables as they were.
  const has = (table: string, col: string) => (db.prepare(`PRAGMA table_info(${table})`).all() as { name: string }[]).some((c) => c.name === col)
  if (!has('source_state', 'fail_streak')) db.exec('ALTER TABLE source_state ADD COLUMN fail_streak INTEGER NOT NULL DEFAULT 0')
  // An older row whose last attempt succeeded was read then.
  if (!has('source_state', 'last_ok_at')) db.exec("ALTER TABLE source_state ADD COLUMN last_ok_at TEXT; UPDATE source_state SET last_ok_at = last_fetched_at WHERE last_status = 200")
  if (!has('games', 'ps5_release_precision')) db.exec('ALTER TABLE games ADD COLUMN ps5_release_precision TEXT')
  // Early Access before a later full release (r052-early-access-dates); igdb_rev says which IGDB rules last filled the row.
  if (!has('games', 'ea_since')) db.exec('ALTER TABLE games ADD COLUMN ea_since TEXT')
  if (!has('games', 'full_release')) db.exec('ALTER TABLE games ADD COLUMN full_release TEXT')
  if (!has('games', 'full_release_precision')) db.exec('ALTER TABLE games ADD COLUMN full_release_precision TEXT')
  if (!has('games', 'igdb_rev')) db.exec('ALTER TABLE games ADD COLUMN igdb_rev INTEGER NOT NULL DEFAULT 0')
  if (!has('plus_covers', 'igdb_id')) db.exec('ALTER TABLE plus_covers ADD COLUMN igdb_id INTEGER')
  if (!has('games', 'artwork_image_id')) db.exec('ALTER TABLE games ADD COLUMN artwork_image_id TEXT')
  if (!has('releases', 'ps4')) db.exec('ALTER TABLE releases ADD COLUMN ps4 INTEGER NOT NULL DEFAULT 0')
  if (!has('releases', 'links')) db.exec("ALTER TABLE releases ADD COLUMN links TEXT NOT NULL DEFAULT '{}'")
  if (!has('platform_releases', 'alert_from')) db.exec('ALTER TABLE platform_releases ADD COLUMN alert_from TEXT')
  // s-notes-arrived-alert: the release push went out with no notes (notes_pending), and the one notes-arrived push is claimed once (notes_pushed_at).
  if (!has('platform_releases', 'notes_pending')) db.exec('ALTER TABLE platform_releases ADD COLUMN notes_pending INTEGER NOT NULL DEFAULT 0')
  if (!has('platform_releases', 'notes_pushed_at')) db.exec('ALTER TABLE platform_releases ADD COLUMN notes_pushed_at TEXT')
  if (!has('devices', 'quiet_from')) db.exec('ALTER TABLE devices ADD COLUMN quiet_from INTEGER')
  if (!has('devices', 'quiet_until')) db.exec('ALTER TABLE devices ADD COLUMN quiet_until INTEGER')
  if (!has('devices', 'quiet_tz')) db.exec('ALTER TABLE devices ADD COLUMN quiet_tz TEXT')
  if (!has('devices', 'hourly')) db.exec('ALTER TABLE devices ADD COLUMN hourly INTEGER NOT NULL DEFAULT 0')
  // Auto-onboarding (0.5.4): games the feed follows from IGDB's Steam link, not the hand registry; polled in rotating slices.
  if (!has('games', 'auto')) db.exec('ALTER TABLE games ADD COLUMN auto INTEGER NOT NULL DEFAULT 0')
  if (!has('games', 'auto_polled_at')) db.exec('ALTER TABLE games ADD COLUMN auto_polled_at TEXT')
  if (!has('games', 'steam_is_pc_port')) db.exec('ALTER TABLE games ADD COLUMN steam_is_pc_port INTEGER NOT NULL DEFAULT 0')
  if (!has('games', 'square_cover_image_id')) db.exec('ALTER TABLE games ADD COLUMN square_cover_image_id TEXT')
  // Tile art picked under older rules (before concept art was excluded) is cleared once, so the next
  // seed asks IGDB again. Bump ART_RULES when src/artwork.ts changes what it picks.
  const ART_RULES = 1
  const { user_version } = db.prepare('PRAGMA user_version').get() as { user_version: number }
  if (user_version < ART_RULES) {
    db.exec('UPDATE games SET artwork_image_id = NULL, square_cover_image_id = NULL')
    db.exec(`PRAGMA user_version = ${ART_RULES}`)
  }
  return db
}

export const now = () => new Date().toISOString()

export const tx = <T>(db: DB, fn: () => T): T => {
  db.exec('BEGIN')
  try {
    const out = fn()
    db.exec('COMMIT')
    return out
  } catch (e) {
    db.exec('ROLLBACK')
    throw e
  }
}
