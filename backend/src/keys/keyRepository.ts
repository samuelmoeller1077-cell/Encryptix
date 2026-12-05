// Data access for license keys. Everything that reads or writes keys goes through
// here, so a future website or Discord bot can reuse the same functions.

import type { Environment } from "../config/env.ts";
import type { Db } from "../db/database.ts";
import { generateKey, hashKey, keyDurationMs, keyPreview, newKeyId, type KeyType } from "./keyFormat.ts";

export type KeySource = "cli" | "website" | "discord" | "test";

export interface LicenseKeyRecord {
  id: string;
  keyPreview: string;
  keyType: KeyType;
  environment: Environment;
  universeId: number;
  status: "active" | "revoked";
  source: KeySource;
  note: string | null;
  createdAt: number;
  activatedAt: number | null;
  expiresAt: number | null;
  revokedAt: number | null;
  revokeReason: string | null;
  /** Time added by extensions before the key was first used (applied on activation). */
  extraMs: number;
}

export interface KeyCounts {
  total: number;
  unused: number;
  active: number;
  expired: number;
  revoked: number;
  lifetime: number;
}

export type ExtendResult =
  | { ok: true; record: LicenseKeyRecord }
  | { ok: false; reason: "not_found" | "revoked" | "lifetime" };

interface Row {
  id: string;
  key_preview: string;
  key_type: string;
  environment: string;
  universe_id: number;
  status: string;
  source: string;
  note: string | null;
  created_at: number;
  activated_at: number | null;
  expires_at: number | null;
  revoked_at: number | null;
  revoke_reason: string | null;
  extra_ms: number;
}

const COLUMNS =
  "id, key_preview, key_type, environment, universe_id, status, source, note, created_at, activated_at, expires_at, revoked_at, revoke_reason, extra_ms";

function toRecord(r: Row): LicenseKeyRecord {
  return {
    id: r.id,
    keyPreview: r.key_preview,
    keyType: r.key_type as KeyType,
    environment: r.environment as Environment,
    universeId: Number(r.universe_id),
    status: r.status as LicenseKeyRecord["status"],
    source: r.source as KeySource,
    note: r.note,
    createdAt: Number(r.created_at),
    activatedAt: r.activated_at === null ? null : Number(r.activated_at),
    expiresAt: r.expires_at === null ? null : Number(r.expires_at),
    revokedAt: r.revoked_at === null ? null : Number(r.revoked_at),
    revokeReason: r.revoke_reason,
    extraMs: Number(r.extra_ms ?? 0),
  };
}

export interface CreateKeyOptions {
  keyType: KeyType;
  environment: Environment;
  universeId: number;
  source: KeySource;
  note?: string | null;
  now: number;
  /** Test helper: create an already-activated key that expired in the past. */
  expired?: boolean;
}

export class KeyRepository {
  private readonly db: Db;
  private readonly secret: string;

  constructor(db: Db, keyHashSecret: string) {
    this.db = db;
    this.secret = keyHashSecret;
  }

  /** Creates a key and returns the plaintext ONCE together with the stored record. */
  create(opts: CreateKeyOptions): { key: string; record: LicenseKeyRecord } {
    const key = generateKey(opts.environment);
    const id = newKeyId();
    let activatedAt: number | null = null;
    let expiresAt: number | null = null;
    if (opts.expired) {
      const duration = keyDurationMs(opts.keyType) ?? 60 * 60 * 1000;
      activatedAt = opts.now - duration - 60_000;
      expiresAt = opts.now - 60_000;
    }
    this.db
      .prepare(
        `INSERT INTO license_keys (id, key_hash, key_preview, key_type, environment, universe_id, status, source, note, created_at, activated_at, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, 'active', ?, ?, ?, ?, ?)`,
      )
      .run(id, hashKey(key, this.secret), keyPreview(key), opts.keyType, opts.environment, opts.universeId, opts.source, opts.note ?? null, opts.now, activatedAt, expiresAt);
    return { key, record: this.findById(id)! };
  }

  findById(id: string): LicenseKeyRecord | null {
    const row = this.db.prepare(`SELECT ${COLUMNS} FROM license_keys WHERE id = ?`).get(id) as Row | undefined;
    return row ? toRecord(row) : null;
  }

  /** Looks up a normalized plaintext key by its hash. */
  findByKey(normalizedKey: string): LicenseKeyRecord | null {
    const row = this.db.prepare(`SELECT ${COLUMNS} FROM license_keys WHERE key_hash = ?`).get(hashKey(normalizedKey, this.secret)) as Row | undefined;
    return row ? toRecord(row) : null;
  }

  list(opts: { includeRevoked?: boolean; environment?: Environment; limit?: number } = {}): LicenseKeyRecord[] {
    const where: string[] = [];
    const params: (string | number)[] = [];
    if (!opts.includeRevoked) where.push("status = 'active'");
    if (opts.environment) {
      where.push("environment = ?");
      params.push(opts.environment);
    }
    const sql = `SELECT ${COLUMNS} FROM license_keys ${where.length ? "WHERE " + where.join(" AND ") : ""} ORDER BY created_at DESC LIMIT ?`;
    params.push(opts.limit ?? 200);
    return (this.db.prepare(sql).all(...params) as unknown as Row[]).map(toRecord);
  }

  /** Key counts per state for one experience (and optionally one environment). */
  counts(universeId: number, now: number, environment?: Environment): KeyCounts {
    const params: (string | number)[] = [now, now, universeId];
    let envSql = "";
    if (environment) {
      envSql = " AND environment = ?";
      params.push(environment);
    }
    const r = this.db
      .prepare(
        `SELECT COUNT(*) AS total,
           COALESCE(SUM(CASE WHEN status = 'revoked' THEN 1 ELSE 0 END), 0) AS revoked,
           COALESCE(SUM(CASE WHEN status = 'active' AND activated_at IS NULL THEN 1 ELSE 0 END), 0) AS unused,
           COALESCE(SUM(CASE WHEN status = 'active' AND activated_at IS NOT NULL AND (expires_at IS NULL OR expires_at > ?) THEN 1 ELSE 0 END), 0) AS active,
           COALESCE(SUM(CASE WHEN status = 'active' AND expires_at IS NOT NULL AND expires_at <= ? THEN 1 ELSE 0 END), 0) AS expired,
           COALESCE(SUM(CASE WHEN key_type = 'lifetime' THEN 1 ELSE 0 END), 0) AS lifetime
         FROM license_keys WHERE universe_id = ?${envSql}`,
      )
      .get(...params) as Record<string, number>;
    return {
      total: Number(r.total),
      unused: Number(r.unused),
      active: Number(r.active),
      expired: Number(r.expired),
      revoked: Number(r.revoked),
      lifetime: Number(r.lifetime),
    };
  }

  /**
   * Starts the timer on first successful use. The UPDATE only applies while
   * activated_at is still NULL, so concurrent requests cannot activate twice.
   */
  activate(id: string, now: number): LicenseKeyRecord {
    const rec = this.findById(id);
    if (!rec) throw new Error(`Key ${id} not found`);
    const duration = keyDurationMs(rec.keyType);
    this.db
      .prepare("UPDATE license_keys SET activated_at = ?, expires_at = ? WHERE id = ? AND activated_at IS NULL")
      .run(now, duration === null ? null : now + duration + rec.extraMs, id);
    return this.findById(id)!;
  }

  /**
   * Adds time to a key. Used keys: expiry moves forward (an expired key restarts from now).
   * Unused keys: the time is stored and added when the timer starts. Lifetime keys cannot be extended.
   */
  extend(id: string, ms: number, now: number): ExtendResult {
    if (!Number.isSafeInteger(ms) || ms <= 0) throw new Error("extension must be a positive number of milliseconds");
    const rec = this.findById(id);
    if (!rec) return { ok: false, reason: "not_found" };
    if (rec.status === "revoked") return { ok: false, reason: "revoked" };
    if (rec.keyType === "lifetime") return { ok: false, reason: "lifetime" };
    if (rec.activatedAt === null) {
      this.db.prepare("UPDATE license_keys SET extra_ms = extra_ms + ? WHERE id = ? AND activated_at IS NULL").run(ms, id);
    } else {
      this.db.prepare("UPDATE license_keys SET expires_at = MAX(expires_at, ?) + ? WHERE id = ?").run(now, ms, id);
    }
    return { ok: true, record: this.findById(id)! };
  }

  revoke(id: string, reason: string | null, now: number): LicenseKeyRecord | null {
    const res = this.db
      .prepare("UPDATE license_keys SET status = 'revoked', revoked_at = ?, revoke_reason = ? WHERE id = ? AND status = 'active'")
      .run(now, reason, id);
    return Number(res.changes) > 0 ? this.findById(id) : null;
  }
}
