// Builds the HTTP server: routing, auth, rate limits, logging and error handling.
// Everything external (database, clock, config) is passed in, so tests can run
// the real server against an in-memory database.

import { createServer, type Server } from "node:http";
import type { EnvConfig } from "./config/env.ts";
import { findGame, requiredVersion, type GamesConfig } from "./config/games.ts";
import { pingDatabase, type Db } from "./db/database.ts";
import { AppError, ErrorCode } from "./errors.ts";
import {
  clientIp,
  newRequestId,
  RateLimiter,
  readJsonBody,
  requireAdminToken,
  requireApiKey,
  sendError,
  sendOk,
  v,
  VERSION_PATTERN,
  type RequestContext,
} from "./http/http.ts";
import { serveStatic } from "./http/static.ts";
import { isKeyType, KEY_TYPES } from "./keys/keyFormat.ts";
import { KeyRepository } from "./keys/keyRepository.ts";
import { LicenseService } from "./license/licenseService.ts";
import type { Logger } from "./logging/logger.ts";
import { TrackingRepository } from "./tracking/trackingRepository.ts";
import { versionInfo, type ChangelogEntry } from "./version/versionService.ts";

export interface AppDeps {
  env: EnvConfig;
  db: Db;
  games: () => GamesConfig;
  changelog: () => ChangelogEntry[];
  logger: Logger;
  /** Folder with the standalone web KeyPanel. Omitted in tests. */
  publicDir?: string;
  now?: () => number;
  startedAt?: number;
}

type Handler = (ctx: RequestContext) => Promise<void> | void;
interface Route {
  method: "GET" | "POST";
  pattern: RegExp;
  keys: string[];
  auth: boolean;
  bucket: "verify" | "general";
  handler: Handler;
}

function route(method: Route["method"], path: string, opts: { auth: boolean; bucket: Route["bucket"] }, handler: Handler): Route {
  const keys: string[] = [];
  const pattern = new RegExp(
    "^" + path.replace(/:([a-zA-Z]+)/g, (_, k: string) => {
      keys.push(k);
      return "([A-Za-z0-9_.-]{1,64})";
    }) + "$",
  );
  return { method, pattern, keys, handler, ...opts };
}

export function createApp(deps: AppDeps): { server: Server; keys: KeyRepository; tracking: TrackingRepository; license: LicenseService } {
  const now = deps.now ?? Date.now;
  const startedAt = deps.startedAt ?? now();
  const { env, logger } = deps;
  const keys = new KeyRepository(deps.db, env.keyHashSecret);
  const tracking = new TrackingRepository(deps.db);
  const license = new LicenseService({ keys, tracking, games: deps.games, environment: env.environment, now });
  const limiter = new RateLimiter(env.rateLimit.windowMs, now);

  const health = (ctx: RequestContext): void => {
    const dbOk = pingDatabase(deps.db);
    const body = {
      status: dbOk ? "ok" : "degraded",
      environment: env.environment,
      version: deps.games().system.version,
      database: dbOk ? "ok" : "unavailable",
      uptimeSeconds: Math.floor((now() - startedAt) / 1000),
    };
    if (!dbOk) throw new AppError(ErrorCode.SERVICE_UNAVAILABLE, "Database unavailable.", { health: body });
    sendOk(ctx, body);
  };

  const routes: Route[] = [
    route("GET", "/v1/health", { auth: false, bucket: "general" }, (ctx) => health(ctx)),
    // short alias for uptime monitors and load balancers
    route("GET", "/health", { auth: false, bucket: "general" }, (ctx) => health(ctx)),

    route("GET", "/v1/games", { auth: false, bucket: "general" }, (ctx) => {
      const cfg = deps.games();
      sendOk(ctx, {
        systemVersion: cfg.system.version,
        games: cfg.games
          .filter((g) => g.universeId !== 0) // placeholder entries are not real experiences
          .map((g) => ({ name: g.name, universeId: g.universeId, enabled: g.enabled, minimumSupportedVersion: requiredVersion(cfg, g) })),
      });
    }),

    route("GET", "/v1/version", { auth: false, bucket: "general" }, (ctx) => {
      const client = ctx.url.searchParams.get("clientVersion");
      if (client !== null && !VERSION_PATTERN.test(client)) {
        throw new AppError(ErrorCode.INVALID_REQUEST, '"clientVersion" must look like 1.2.3', { field: "clientVersion" });
      }
      sendOk(ctx, versionInfo(deps.games().system, deps.changelog(), client ?? undefined));
    }),

    route("GET", "/v1/games/:universeId", { auth: false, bucket: "general" }, (ctx) => {
      const universeId = v.universeId(ctx.params.universeId);
      const cfg = deps.games();
      const game = findGame(cfg, universeId);
      if (!game) throw new AppError(ErrorCode.NOT_FOUND, "This experience is not registered with Encryptix.");
      sendOk(ctx, {
        name: game.name,
        universeId: game.universeId,
        enabled: game.enabled,
        systemVersion: cfg.system.version,
        minimumSupportedVersion: requiredVersion(cfg, game),
        environment: env.environment,
      });
    }),

    route("POST", "/v1/licenses/verify", { auth: true, bucket: "verify" }, async (ctx) => {
      const body = await readJsonBody(ctx.req);
      v.noExtraFields(body, ["key", "universeId", "systemVersion"]);
      const input = {
        key: v.string(body, "key", { min: 8, max: 64 }),
        universeId: v.universeId(body.universeId),
        systemVersion: v.string(body, "systemVersion", { max: 14, pattern: VERSION_PATTERN }),
      };
      const result = license.verify(input);
      logger.info("license verified", { requestId: ctx.requestId, licenseId: result.licenseId, universeId: input.universeId, keyType: result.keyType });
      sendOk(ctx, result);
    }),

    route("GET", "/v1/licenses/:licenseId/status", { auth: true, bucket: "general" }, (ctx) => {
      const q = Object.fromEntries(ctx.url.searchParams);
      const input = {
        licenseId: v.string(ctx.params, "licenseId", { max: 32, pattern: /^key_[a-f0-9]{12}$/ }),
        universeId: v.universeId(q.universeId),
        systemVersion: v.string(q, "systemVersion", { max: 14, pattern: VERSION_PATTERN }),
      };
      sendOk(ctx, license.status(input));
    }),

    route("POST", "/v1/tracking/sessions", { auth: true, bucket: "general" }, async (ctx) => {
      const body = await readJsonBody(ctx.req);
      v.noExtraFields(body, ["serverId", "universeId", "systemVersion", "event", "stats"]);
      const universeId = v.universeId(body.universeId);
      if (!findGame(deps.games(), universeId)) throw new AppError(ErrorCode.WRONG_UNIVERSE);
      let stats;
      if (body.stats !== undefined) {
        if (typeof body.stats !== "object" || body.stats === null) throw new AppError(ErrorCode.INVALID_REQUEST, '"stats" must be an object');
        const s = body.stats as Record<string, unknown>;
        v.noExtraFields(s, ["verifyRequests", "verifySuccess", "verifyFailed", "backendErrors"]);
        const verifySuccess = v.counter(s, "verifySuccess");
        const verifyFailed = v.counter(s, "verifyFailed");
        // verifyRequests is optional (servers on 1.0.0 do not send it)
        const verifyRequests = s.verifyRequests === undefined ? verifySuccess + verifyFailed : v.counter(s, "verifyRequests");
        stats = { verifyRequests, verifySuccess, verifyFailed, backendErrors: v.counter(s, "backendErrors") };
      }
      tracking.reportSession({
        serverId: v.string(body, "serverId", { max: 64, pattern: /^[A-Za-z0-9-]+$/ }),
        universeId,
        systemVersion: v.string(body, "systemVersion", { max: 14, pattern: VERSION_PATTERN }),
        event: v.oneOf(body, "event", ["start", "heartbeat", "end"] as const),
        stats,
        at: now(),
      });
      sendOk(ctx, { recorded: true });
    }),

    // ---- standalone web KeyPanel (no Roblox) -------------------------------
    // Public (no API key): the panel runs in a browser. Rate limited, and keys
    // are high-entropy. Turn it off with PANEL_ENABLED=false for machine-only use.
    route("GET", "/v1/panel/config", { auth: false, bucket: "general" }, (ctx) => {
      if (!env.panelEnabled) throw new AppError(ErrorCode.NOT_FOUND, "The web panel is disabled.");
      const cfg = deps.games();
      sendOk(ctx, {
        name: cfg.system.name,
        version: cfg.system.version,
        environment: env.environment,
        status: cfg.system.status,
        games: cfg.games.filter((g) => g.enabled && g.universeId !== 0).map((g) => ({ name: g.name, universeId: g.universeId })),
      });
    }),

    route("POST", "/v1/panel/verify", { auth: false, bucket: "verify" }, async (ctx) => {
      if (!env.panelEnabled) throw new AppError(ErrorCode.NOT_FOUND, "The web panel is disabled.");
      const body = await readJsonBody(ctx.req);
      v.noExtraFields(body, ["key", "universeId"]);
      const input = {
        key: v.string(body, "key", { min: 8, max: 64 }),
        universeId: v.universeId(body.universeId),
        systemVersion: deps.games().system.version,
      };
      const r = license.verify(input);
      logger.info("panel verify", { requestId: ctx.requestId, universeId: input.universeId, keyType: r.keyType });
      // the panel is public: expose only what a key holder may see, not the internal licenseId
      sendOk(ctx, {
        valid: true,
        keyType: r.keyType,
        environment: r.environment,
        expiresAt: r.expiresAt,
        expiresInSeconds: r.expiresInSeconds,
        lifetime: r.expiresAt === null,
      });
    }),

    // ---- admin key management (protected by ADMIN_TOKEN) -------------------
    // Enables the key-generation web page. Disabled (404) when ADMIN_TOKEN is unset.
    route("GET", "/admin", { auth: false, bucket: "general" }, (ctx) => {
      if (!deps.publicDir || !serveStatic(ctx.res, deps.publicDir, "/admin.html")) {
        throw new AppError(ErrorCode.NOT_FOUND, "Admin page not available.");
      }
    }),

    route("GET", "/v1/admin/context", { auth: false, bucket: "general" }, (ctx) => {
      requireAdminToken(ctx.req, env.adminToken);
      const cfg = deps.games();
      sendOk(ctx, {
        environment: env.environment,
        version: cfg.system.version,
        keyTypes: KEY_TYPES,
        games: cfg.games.map((g) => ({ name: g.name, universeId: g.universeId, enabled: g.enabled })),
      });
    }),

    route("GET", "/v1/admin/keys", { auth: false, bucket: "general" }, (ctx) => {
      requireAdminToken(ctx.req, env.adminToken);
      const all = ctx.url.searchParams.get("all") === "1";
      const list = keys.list({ includeRevoked: all, limit: 200 }).map((k) => ({
        id: k.id,
        keyPreview: k.keyPreview,
        keyType: k.keyType,
        environment: k.environment,
        universeId: k.universeId,
        status: k.status,
        source: k.source,
        note: k.note,
        createdAt: new Date(k.createdAt).toISOString(),
        activatedAt: k.activatedAt === null ? null : new Date(k.activatedAt).toISOString(),
        expiresAt: k.expiresAt === null ? null : new Date(k.expiresAt).toISOString(),
        pendingExtraHours: k.activatedAt === null ? k.extraMs / 3_600_000 : 0,
        revokeReason: k.revokeReason,
      }));
      sendOk(ctx, { keys: list });
    }),

    route("POST", "/v1/admin/keys", { auth: false, bucket: "general" }, async (ctx) => {
      requireAdminToken(ctx.req, env.adminToken);
      const body = await readJsonBody(ctx.req);
      v.noExtraFields(body, ["type", "count", "universeId", "note"]);
      if (!isKeyType(body.type)) throw new AppError(ErrorCode.INVALID_REQUEST, `"type" must be one of: ${KEY_TYPES.join(", ")}`, { field: "type" });
      const count = body.count === undefined ? 1 : body.count;
      if (typeof count !== "number" || !Number.isInteger(count) || count < 1 || count > 50) {
        throw new AppError(ErrorCode.INVALID_REQUEST, '"count" must be a whole number from 1 to 50', { field: "count" });
      }
      const universeId = v.universeId(body.universeId);
      if (!findGame(deps.games(), universeId)) throw new AppError(ErrorCode.INVALID_REQUEST, "universeId is not registered in Games.lua", { field: "universeId" });
      let note: string | null = null;
      if (body.note !== undefined) note = v.string(body, "note", { max: 200 });
      const createdAt = now();
      const created = [];
      for (let i = 0; i < count; i++) {
        const { key, record } = keys.create({ keyType: body.type, environment: env.environment, universeId, source: "website", note, now: createdAt });
        created.push({ id: record.id, key, keyType: record.keyType, universeId: record.universeId, environment: record.environment });
      }
      logger.info("admin generated keys", { requestId: ctx.requestId, count, type: body.type, universeId });
      // plaintext keys are returned ONCE here; they are not stored and cannot be shown again
      sendOk(ctx, { environment: env.environment, created }, 201);
    }),

    route("POST", "/v1/admin/keys/:id/revoke", { auth: false, bucket: "general" }, async (ctx) => {
      requireAdminToken(ctx.req, env.adminToken);
      const id = v.string(ctx.params, "id", { max: 32, pattern: /^key_[a-f0-9]{12}$/ });
      let reason: string | null = null;
      const body = ctx.req.headers["content-length"] && ctx.req.headers["content-length"] !== "0" ? await readJsonBody(ctx.req) : {};
      v.noExtraFields(body, ["reason"]);
      if (body.reason !== undefined) reason = v.string(body, "reason", { max: 200 });
      const rec = keys.revoke(id, reason, now());
      if (!rec) throw new AppError(ErrorCode.NOT_FOUND, "Key not found or already revoked.");
      logger.info("admin revoked key", { requestId: ctx.requestId, keyId: id });
      sendOk(ctx, { id: rec.id, status: rec.status, revokeReason: rec.revokeReason });
    }),

    // Extend a key by whole hours/days. Unused keys get the time added on first use;
    // used keys are extended from their expiry (or from now if already expired).
    route("POST", "/v1/admin/keys/:id/extend", { auth: false, bucket: "general" }, async (ctx) => {
      requireAdminToken(ctx.req, env.adminToken);
      const id = v.string(ctx.params, "id", { max: 32, pattern: /^key_[a-f0-9]{12}$/ });
      const body = await readJsonBody(ctx.req);
      v.noExtraFields(body, ["days", "hours"]);
      const days = body.days === undefined ? 0 : v.int(body, "days", { min: 0, max: 3650 });
      const hours = body.hours === undefined ? 0 : v.int(body, "hours", { min: 0, max: 87_600 });
      const totalHours = days * 24 + hours;
      if (totalHours < 1 || totalHours > 87_600) {
        throw new AppError(ErrorCode.INVALID_REQUEST, "Extension must be between 1 hour and 10 years (days and/or hours).", { field: "days" });
      }
      const result = keys.extend(id, totalHours * 3_600_000, now());
      if (!result.ok) {
        if (result.reason === "not_found") throw new AppError(ErrorCode.NOT_FOUND, "Key not found.");
        if (result.reason === "revoked") throw new AppError(ErrorCode.INVALID_REQUEST, "A revoked key cannot be extended.");
        throw new AppError(ErrorCode.INVALID_REQUEST, "A lifetime key never expires and cannot be extended.");
      }
      const rec = result.record;
      logger.info("admin extended key", { requestId: ctx.requestId, keyId: id, hours: totalHours });
      const iso = (ms: number | null) => (ms === null ? null : new Date(ms).toISOString());
      sendOk(ctx, { id: rec.id, addedHours: totalHours, activatedAt: iso(rec.activatedAt), expiresAt: iso(rec.expiresAt), pendingExtraHours: rec.activatedAt === null ? rec.extraMs / 3_600_000 : 0 });
    }),

    // Statistics per registered experience: key states and verification results.
    route("GET", "/v1/admin/stats", { auth: false, bucket: "general" }, async (ctx) => {
      requireAdminToken(ctx.req, env.adminToken);
      const cfg = deps.games();
      const t = now();
      const since = t - 86_400_000;
      const games = cfg.games
        .filter((g) => g.universeId !== 0)
        .map((g) => {
          const s = tracking.stats(g.universeId);
          return {
            name: g.name,
            universeId: g.universeId,
            enabled: g.enabled,
            minimumSupportedVersion: requiredVersion(cfg, g),
            keys: keys.counts(g.universeId, t, env.environment),
            verifications: {
              total: s.totalVerifications,
              successful: s.successfulVerifications,
              failed: s.failedVerifications,
              failuresByCode: s.failuresByCode,
              last24h: tracking.verificationsSince(g.universeId, since),
            },
            sessions: s.sessions,
          };
        });
      const sum = (pick: (g: (typeof games)[number]) => number) => games.reduce((a, g) => a + pick(g), 0);
      sendOk(ctx, {
        environment: env.environment,
        generatedAt: new Date(t).toISOString(),
        totals: {
          games: games.length,
          enabledGames: games.filter((g) => g.enabled).length,
          keys: sum((g) => g.keys.total),
          activeKeys: sum((g) => g.keys.active),
          unusedKeys: sum((g) => g.keys.unused),
          verifications: sum((g) => g.verifications.total),
          verificationsLast24h: sum((g) => g.verifications.last24h.total),
          failedLast24h: sum((g) => g.verifications.last24h.failed),
        },
        games,
      });
    }),
  ];

  const server = createServer(async (req, res) => {
    const started = now();
    const ctx: RequestContext = {
      req,
      res,
      requestId: newRequestId(),
      ip: clientIp(req, env.trustProxy),
      url: new URL(req.url ?? "/", "http://localhost"),
      params: {},
    };
    let code: string = "OK";
    try {
      const path = ctx.url.pathname.replace(/\/+$/, "") || "/";
      let match: Route | undefined;
      let methodMismatch = false;
      for (const r of routes) {
        const m = r.pattern.exec(path);
        if (!m) continue;
        if (r.method !== req.method) {
          methodMismatch = true;
          continue;
        }
        match = r;
        r.keys.forEach((k, i) => (ctx.params[k] = m[i + 1]));
        break;
      }
      if (!match) {
        if (!methodMismatch && req.method === "GET" && deps.publicDir && serveStatic(res, deps.publicDir, ctx.url.pathname)) {
          code = "STATIC";
          return;
        }
        throw new AppError(methodMismatch ? ErrorCode.INVALID_REQUEST : ErrorCode.NOT_FOUND, methodMismatch ? "Method not allowed." : "Route not found.");
      }

      const max = match.bucket === "verify" ? env.rateLimit.verifyMax : env.rateLimit.generalMax;
      const wait = limiter.hit(match.bucket, ctx.ip, max);
      if (wait > 0) throw new AppError(ErrorCode.RATE_LIMITED, undefined, { retryAfterSeconds: wait });
      if (match.auth) requireApiKey(req, env.apiKey);
      await match.handler(ctx);
    } catch (err) {
      let appErr: AppError;
      if (err instanceof AppError) {
        appErr = err;
      } else if (!pingDatabase(deps.db)) {
        appErr = new AppError(ErrorCode.SERVICE_UNAVAILABLE);
        logger.error("database unavailable", { requestId: ctx.requestId, error: err });
      } else {
        appErr = new AppError(ErrorCode.INTERNAL_ERROR);
        logger.error("unhandled error", { requestId: ctx.requestId, error: err });
      }
      code = appErr.code;
      const headers: Record<string, string> = {};
      if (appErr.code === ErrorCode.RATE_LIMITED) headers["Retry-After"] = String(appErr.details?.retryAfterSeconds ?? 60);
      sendError(ctx, appErr, headers);
    } finally {
      logger.info("request", {
        requestId: ctx.requestId,
        method: req.method,
        path: ctx.url.pathname,
        status: res.statusCode,
        code,
        ms: now() - started,
        ip: ctx.ip,
      });
    }
  });

  server.headersTimeout = 10_000;
  server.requestTimeout = 15_000;
  return { server, keys, tracking, license };
}
