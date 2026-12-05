// Basic game tracking keyed by UniverseId. No personal data: no user ids, no names,
// no IPs. A "session" is one Roblox server instance (game.JobId).

import type { Db } from "../db/database.ts";

export interface VerificationRecord {
  universeId: number | null;
  keyId: string | null;
  success: boolean;
  errorCode: string | null;
  systemVersion: string | null;
  at: number;
}

export interface SessionReport {
  serverId: string;
  universeId: number;
  systemVersion: string;
  event: "start" | "heartbeat" | "end";
  stats?: { verifyRequests: number; verifySuccess: number; verifyFailed: number; backendErrors: number };
  at: number;
}

export interface UniverseStats {
  universeId: number;
  totalVerifications: number;
  successfulVerifications: number;
  failedVerifications: number;
  failuresByCode: Record<string, number>;
  sessions: { total: number; open: number; reportedRequests: number; reportedBackendErrors: number };
}

export class TrackingRepository {
  private readonly db: Db;

  constructor(db: Db) {
    this.db = db;
  }

  recordVerification(r: VerificationRecord): void {
    this.db
      .prepare("INSERT INTO verification_events (at, universe_id, key_id, success, error_code, system_version) VALUES (?, ?, ?, ?, ?, ?)")
      .run(r.at, r.universeId, r.keyId, r.success ? 1 : 0, r.errorCode, r.systemVersion);
  }

  /** Upserts a server session. Counters are cumulative values sent by the Roblox server. */
  reportSession(s: SessionReport): void {
    const st = s.stats ?? { verifyRequests: 0, verifySuccess: 0, verifyFailed: 0, backendErrors: 0 };
    this.db
      .prepare(
        `INSERT INTO game_sessions (server_id, universe_id, system_version, started_at, last_seen_at, ended_at, verify_requests, verify_success, verify_failed, backend_errors)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(server_id, universe_id) DO UPDATE SET
           system_version = excluded.system_version,
           last_seen_at   = excluded.last_seen_at,
           ended_at       = COALESCE(excluded.ended_at, game_sessions.ended_at),
           verify_requests = MAX(game_sessions.verify_requests, excluded.verify_requests),
           verify_success = MAX(game_sessions.verify_success, excluded.verify_success),
           verify_failed  = MAX(game_sessions.verify_failed, excluded.verify_failed),
           backend_errors = MAX(game_sessions.backend_errors, excluded.backend_errors)`,
      )
      .run(s.serverId, s.universeId, s.systemVersion, s.at, s.at, s.event === "end" ? s.at : null, st.verifyRequests, st.verifySuccess, st.verifyFailed, st.backendErrors);
  }

  /** Verifications since a point in time (for "last 24 hours" figures). */
  verificationsSince(universeId: number, since: number): { total: number; successful: number; failed: number } {
    const r = this.db
      .prepare("SELECT COUNT(*) AS total, COALESCE(SUM(success), 0) AS ok FROM verification_events WHERE universe_id = ? AND at >= ?")
      .get(universeId, since) as { total: number; ok: number };
    const total = Number(r.total);
    const ok = Number(r.ok);
    return { total, successful: ok, failed: total - ok };
  }

  stats(universeId: number): UniverseStats {
    const totals = this.db
      .prepare("SELECT COUNT(*) AS total, COALESCE(SUM(success), 0) AS ok FROM verification_events WHERE universe_id = ?")
      .get(universeId) as { total: number; ok: number };
    const byCode = this.db
      .prepare("SELECT error_code AS code, COUNT(*) AS n FROM verification_events WHERE universe_id = ? AND success = 0 GROUP BY error_code")
      .all(universeId) as unknown as { code: string; n: number }[];
    const sessions = this.db
      .prepare(
        "SELECT COUNT(*) AS total, COALESCE(SUM(CASE WHEN ended_at IS NULL THEN 1 ELSE 0 END), 0) AS open, COALESCE(SUM(verify_requests), 0) AS reqs, COALESCE(SUM(backend_errors), 0) AS errs FROM game_sessions WHERE universe_id = ?",
      )
      .get(universeId) as { total: number; open: number; reqs: number; errs: number };
    const total = Number(totals.total);
    const ok = Number(totals.ok);
    return {
      universeId,
      totalVerifications: total,
      successfulVerifications: ok,
      failedVerifications: total - ok,
      failuresByCode: Object.fromEntries(byCode.map((r) => [r.code ?? "UNKNOWN", Number(r.n)])),
      sessions: { total: Number(sessions.total), open: Number(sessions.open), reportedRequests: Number(sessions.reqs), reportedBackendErrors: Number(sessions.errs) },
    };
  }
}
