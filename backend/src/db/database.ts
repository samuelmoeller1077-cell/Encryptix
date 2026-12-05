// SQLite database (built into Node, no extra packages). Schema migrations are
// versioned so later phases (website, Discord bot) can add tables safely.

import { mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { DatabaseSync } from "node:sqlite";

const MIGRATIONS: string[] = [
  // 1: license keys, verification log, tracking
  `
  CREATE TABLE license_keys (
    id            TEXT PRIMARY KEY,
    key_hash      TEXT NOT NULL UNIQUE,
    key_preview   TEXT NOT NULL,
    key_type      TEXT NOT NULL,
    environment   TEXT NOT NULL,
    universe_id   INTEGER NOT NULL,
    status        TEXT NOT NULL DEFAULT 'active',
    source        TEXT NOT NULL DEFAULT 'cli',
    note          TEXT,
    created_at    INTEGER NOT NULL,
    activated_at  INTEGER,
    expires_at    INTEGER,
    revoked_at    INTEGER,
    revoke_reason TEXT
  );
  CREATE TABLE verification_events (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    at             INTEGER NOT NULL,
    universe_id    INTEGER,
    key_id         TEXT,
    success        INTEGER NOT NULL,
    error_code     TEXT,
    system_version TEXT
  );
  CREATE INDEX idx_verification_universe ON verification_events(universe_id, at);
  CREATE TABLE game_sessions (
    server_id       TEXT NOT NULL,
    universe_id     INTEGER NOT NULL,
    system_version  TEXT NOT NULL,
    started_at      INTEGER NOT NULL,
    last_seen_at    INTEGER NOT NULL,
    ended_at        INTEGER,
    verify_success  INTEGER NOT NULL DEFAULT 0,
    verify_failed   INTEGER NOT NULL DEFAULT 0,
    backend_errors  INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (server_id, universe_id)
  );
  `,
  // 2: tracking counts verification requests per server
  `ALTER TABLE game_sessions ADD COLUMN verify_requests INTEGER NOT NULL DEFAULT 0;`,
  // 3: keys can be extended; time added before first use is kept here and applied on activation
  `ALTER TABLE license_keys ADD COLUMN extra_ms INTEGER NOT NULL DEFAULT 0;`,
];

export type Db = DatabaseSync;

export function openDatabase(path: string): Db {
  if (path !== ":memory:") mkdirSync(dirname(path), { recursive: true });
  const db = new DatabaseSync(path);
  db.exec("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 3000;");
  migrate(db);
  return db;
}

function migrate(db: Db): void {
  db.exec("CREATE TABLE IF NOT EXISTS schema_version (version INTEGER NOT NULL)");
  const row = db.prepare("SELECT version FROM schema_version").get() as { version: number } | undefined;
  let version = row?.version ?? 0;
  if (!row) db.prepare("INSERT INTO schema_version (version) VALUES (0)").run();
  while (version < MIGRATIONS.length) {
    db.exec("BEGIN");
    try {
      db.exec(MIGRATIONS[version]);
      version++;
      db.prepare("UPDATE schema_version SET version = ?").run(version);
      db.exec("COMMIT");
    } catch (err) {
      db.exec("ROLLBACK");
      throw err;
    }
  }
}

/** Cheap query used by the health check. */
export function pingDatabase(db: Db): boolean {
  try {
    db.prepare("SELECT 1").get();
    return true;
  } catch {
    return false;
  }
}
