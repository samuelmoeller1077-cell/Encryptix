// Test harness: runs the REAL HTTP server on a random port with an in-memory
// SQLite database and a controllable clock. No mocked responses.

import type { AddressInfo } from "node:net";
import { createApp } from "../src/app.ts";
import type { EnvConfig, Environment } from "../src/config/env.ts";
import { buildGamesConfig, parseGameRegistry, parseSystemConfig, type GamesConfig } from "../src/config/games.ts";
import { openDatabase } from "../src/db/database.ts";
import { silentLogger } from "../src/logging/logger.ts";
import { parseChangelog } from "../src/version/versionService.ts";

export const UNIVERSE = 5_550_001;
export const DISABLED_UNIVERSE = 5_550_002;
/** Registered with Version "1.2.0": servers below 1.2.0 are outdated for this experience only. */
export const VERSIONED_UNIVERSE = 5_550_003;
export const API_KEY = "test-api-key-0123456789-abcdefghijklmnop";

export interface TestServer {
  url: string;
  clock: { now: number };
  app: ReturnType<typeof createApp>;
  db: ReturnType<typeof openDatabase>;
  games: GamesConfig;
  close(): Promise<void>;
  post(path: string, body: unknown, opts?: { auth?: string | null; raw?: string; contentType?: string }): Promise<{ status: number; body: any; headers: Headers }>;
  get(path: string, opts?: { auth?: string | null }): Promise<{ status: number; body: any; headers: Headers }>;
}

export async function startTestServer(opts: { environment?: Environment; verifyMax?: number; minimumVersion?: string; panelEnabled?: boolean; publicDir?: string; adminToken?: string | null } = {}): Promise<TestServer> {
  const env: EnvConfig = {
    environment: opts.environment ?? "development",
    host: "127.0.0.1",
    port: 0,
    apiKey: API_KEY,
    keyHashSecret: "test-hash-secret-0123456789-abcdefghijklmnop",
    databasePath: ":memory:",
    logFile: null,
    logLevel: "error",
    systemConfigPath: "",
    gamesRegistryPath: "",
    changelogPath: "",
    rateLimit: { windowMs: 60_000, verifyMax: opts.verifyMax ?? 1000, generalMax: 1000 },
    trustProxy: false,
    panelEnabled: opts.panelEnabled ?? true,
    adminToken: opts.adminToken === undefined ? null : opts.adminToken,
  };
  // same shape as the value returned by Games.lua
  const games = buildGamesConfig(
    parseSystemConfig({ name: "Encryptix", version: "1.2.0", minimumSupportedVersion: opts.minimumVersion ?? "1.0.0", status: "operational" }),
    parseGameRegistry([
      { Name: "Test Experience", UniverseId: UNIVERSE, Enabled: true, Version: "1.0.0" },
      { Name: "Disabled Experience", UniverseId: DISABLED_UNIVERSE, Enabled: false, Version: "1.0.0" },
      { Name: "Versioned Experience", UniverseId: VERSIONED_UNIVERSE, Enabled: true, Version: "1.2.0" },
    ]),
  );
  const changelog = parseChangelog("## [1.2.0] - 2026-12-05\n- newest\n## [1.0.0] - 2026-11-01\n- first\n");
  const clock = { now: Date.UTC(2026, 11, 5, 12, 0, 0) };
  const db = openDatabase(":memory:");
  const app = createApp({ env, db, publicDir: opts.publicDir, games: () => games, changelog: () => changelog, logger: silentLogger, now: () => clock.now });
  await new Promise<void>((r) => app.server.listen(0, "127.0.0.1", () => r()));
  const url = `http://127.0.0.1:${(app.server.address() as AddressInfo).port}`;

  const request = async (method: string, path: string, init: { auth?: string | null; body?: string; contentType?: string }) => {
    const headers: Record<string, string> = {};
    const auth = init.auth === undefined ? API_KEY : init.auth;
    if (auth !== null) headers.Authorization = "Bearer " + auth;
    if (init.body !== undefined) headers["Content-Type"] = init.contentType ?? "application/json";
    const res = await fetch(url + path, { method, headers, body: init.body });
    const text = await res.text();
    let body: unknown = text;
    try {
      body = JSON.parse(text);
    } catch {
      // keep text
    }
    return { status: res.status, body: body as any, headers: res.headers };
  };

  return {
    url,
    clock,
    app,
    db,
    games,
    close: () =>
      new Promise<void>((r) => {
        app.server.closeAllConnections();
        app.server.close(() => r());
      }),
    post: (path, body, o = {}) => request("POST", path, { auth: o.auth, body: o.raw ?? JSON.stringify(body), contentType: o.contentType }),
    get: (path, o = {}) => request("GET", path, { auth: o.auth }),
  };
}

export function verifyBody(key: string, universeId = UNIVERSE, systemVersion = "1.2.0") {
  return { key, universeId, systemVersion };
}
