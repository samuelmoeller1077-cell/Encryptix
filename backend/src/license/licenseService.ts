// Server-side license verification. The Roblox client never decides whether a
// license is valid: the Roblox SERVER asks this service, and this service only
// trusts what it stores itself.

import type { Environment } from "../config/env.ts";
import { findGame, requiredVersion, type GamesConfig } from "../config/games.ts";
import { AppError, ErrorCode } from "../errors.ts";
import { normalizeKey } from "../keys/keyFormat.ts";
import type { KeyRepository, LicenseKeyRecord } from "../keys/keyRepository.ts";
import type { TrackingRepository } from "../tracking/trackingRepository.ts";
import { compareVersions, isValidVersion } from "../version/semver.ts";

export interface LicenseView {
  licenseId: string;
  keyType: LicenseKeyRecord["keyType"];
  environment: Environment;
  status: "active";
  universeId: number;
  activatedAt: string | null;
  expiresAt: string | null;
  expiresInSeconds: number | null;
  /** How long the Roblox server may cache this result before checking again. */
  recheckAfterSeconds: number;
}

export interface LicenseDeps {
  keys: KeyRepository;
  tracking: TrackingRepository;
  games: () => GamesConfig;
  environment: Environment;
  now: () => number;
}

const RECHECK_SECONDS = 15 * 60;

export class LicenseService {
  private readonly deps: LicenseDeps;

  constructor(deps: LicenseDeps) {
    this.deps = deps;
  }

  /** Checks the experience itself: configured, enabled, version supported. */
  checkGame(universeId: number, systemVersion: string): void {
    const cfg = this.deps.games();
    const game = findGame(cfg, universeId);
    if (!game) throw new AppError(ErrorCode.WRONG_UNIVERSE, "This experience is not registered with Encryptix.");
    if (!game.enabled) throw new AppError(ErrorCode.GAME_DISABLED);
    const minimum = requiredVersion(cfg, game);
    if (!isValidVersion(systemVersion) || compareVersions(systemVersion, minimum) < 0) {
      throw new AppError(ErrorCode.OUTDATED_VERSION, undefined, { minimumSupported: minimum });
    }
  }

  /** Validates a stored key against environment, experience and time. */
  private checkRecord(rec: LicenseKeyRecord, universeId: number): void {
    if (rec.status === "revoked") throw new AppError(ErrorCode.KEY_REVOKED);
    if (rec.environment !== this.deps.environment) {
      throw new AppError(rec.environment === "development" ? ErrorCode.DEV_KEY_IN_PRODUCTION : ErrorCode.ENVIRONMENT_MISMATCH);
    }
    if (rec.universeId !== universeId) throw new AppError(ErrorCode.WRONG_UNIVERSE);
    if (rec.expiresAt !== null && rec.expiresAt <= this.deps.now()) throw new AppError(ErrorCode.KEY_EXPIRED);
  }

  private view(rec: LicenseKeyRecord): LicenseView {
    const now = this.deps.now();
    const remaining = rec.expiresAt === null ? null : Math.max(0, Math.floor((rec.expiresAt - now) / 1000));
    return {
      licenseId: rec.id,
      keyType: rec.keyType,
      environment: rec.environment,
      status: "active",
      universeId: rec.universeId,
      activatedAt: rec.activatedAt === null ? null : new Date(rec.activatedAt).toISOString(),
      expiresAt: rec.expiresAt === null ? null : new Date(rec.expiresAt).toISOString(),
      expiresInSeconds: remaining,
      recheckAfterSeconds: remaining === null ? RECHECK_SECONDS : Math.max(1, Math.min(RECHECK_SECONDS, remaining)),
    };
  }

  /** Full verification of a plaintext key (records the result for tracking). */
  verify(input: { key: string; universeId: number; systemVersion: string }): LicenseView {
    let keyId: string | null = null;
    try {
      this.checkGame(input.universeId, input.systemVersion);
      const normalized = normalizeKey(input.key);
      if (!normalized) throw new AppError(ErrorCode.INVALID_KEY);
      let rec = this.deps.keys.findByKey(normalized);
      if (!rec) throw new AppError(ErrorCode.INVALID_KEY);
      keyId = rec.id;
      this.checkRecord(rec, input.universeId);
      if (rec.activatedAt === null) rec = this.deps.keys.activate(rec.id, this.deps.now());
      const result = this.view(rec);
      this.deps.tracking.recordVerification({ universeId: input.universeId, keyId, success: true, errorCode: null, systemVersion: input.systemVersion, at: this.deps.now() });
      return result;
    } catch (err) {
      const code = err instanceof AppError ? err.code : ErrorCode.INTERNAL_ERROR;
      try {
        this.deps.tracking.recordVerification({ universeId: input.universeId, keyId, success: false, errorCode: code, systemVersion: input.systemVersion, at: this.deps.now() });
      } catch {
        // tracking must not hide the real error
      }
      throw err;
    }
  }

  /** Re-check of an already verified license (no key needed, detects revocation/expiry). */
  status(input: { licenseId: string; universeId: number; systemVersion: string }): LicenseView {
    this.checkGame(input.universeId, input.systemVersion);
    const rec = this.deps.keys.findById(input.licenseId);
    if (!rec || rec.activatedAt === null) throw new AppError(ErrorCode.INVALID_KEY);
    this.checkRecord(rec, input.universeId);
    return this.view(rec);
  }
}
