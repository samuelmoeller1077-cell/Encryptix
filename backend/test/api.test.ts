// End-to-end API tests: the 12 required cases plus the other endpoints.

import assert from "node:assert/strict";
import { after, before, describe, test } from "node:test";
import { fileURLToPath } from "node:url";
import { DISABLED_UNIVERSE, startTestServer, UNIVERSE, VERSIONED_UNIVERSE, verifyBody, type TestServer } from "./helpers.ts";

const HOUR = 60 * 60 * 1000;

describe("license verification", () => {
  let s: TestServer;
  before(async () => (s = await startTestServer()));
  after(() => s.close());

  const newKey = (type: "1h" | "24h" | "7d" | "lifetime" = "24h", extra: { expired?: boolean; universeId?: number; environment?: "development" | "production" } = {}) =>
    s.app.keys.create({
      keyType: type,
      environment: extra.environment ?? "development",
      universeId: extra.universeId ?? UNIVERSE,
      source: "test",
      now: s.clock.now,
      expired: extra.expired,
    }).key;

  test("1. valid development key is accepted and activated", async () => {
    const key = newKey("24h");
    const r = await s.post("/v1/licenses/verify", verifyBody(key));
    assert.equal(r.status, 200);
    assert.equal(r.body.ok, true);
    assert.equal(r.body.data.keyType, "24h");
    assert.equal(r.body.data.environment, "development");
    assert.equal(r.body.data.expiresInSeconds, 24 * 3600);
    assert.match(r.body.data.licenseId, /^key_[a-f0-9]{12}$/);
    assert.ok(r.body.requestId);
  });

  test("1b. lowercase input with spaces is normalized", async () => {
    const key = newKey("1h");
    const r = await s.post("/v1/licenses/verify", verifyBody("  " + key.toLowerCase() + " "));
    assert.equal(r.status, 200);
  });

  test("1c. lifetime key never expires", async () => {
    const r = await s.post("/v1/licenses/verify", verifyBody(newKey("lifetime")));
    assert.equal(r.status, 200);
    assert.equal(r.body.data.expiresAt, null);
    assert.equal(r.body.data.expiresInSeconds, null);
  });

  test("2. invalid key is rejected", async () => {
    const wellFormed = await s.post("/v1/licenses/verify", verifyBody("ENX-DEV-AAAAA-BBBBB-CCCCC-DDDDD"));
    assert.equal(wellFormed.status, 403);
    assert.equal(wellFormed.body.error.code, "INVALID_KEY");
    const garbage = await s.post("/v1/licenses/verify", verifyBody("not-a-real-key"));
    assert.equal(garbage.body.error.code, "INVALID_KEY");
  });

  test("3. expired key is rejected (created expired)", async () => {
    const r = await s.post("/v1/licenses/verify", verifyBody(newKey("1h", { expired: true })));
    assert.equal(r.status, 403);
    assert.equal(r.body.error.code, "KEY_EXPIRED");
  });

  test("3b. key expires after its duration (timer starts at first use)", async () => {
    const key = newKey("1h");
    s.clock.now += 5 * HOUR; // unused keys do not expire
    assert.equal((await s.post("/v1/licenses/verify", verifyBody(key))).status, 200);
    s.clock.now += HOUR - 1000;
    assert.equal((await s.post("/v1/licenses/verify", verifyBody(key))).status, 200);
    s.clock.now += 2000;
    const r = await s.post("/v1/licenses/verify", verifyBody(key));
    assert.equal(r.body.error.code, "KEY_EXPIRED");
  });

  test("4. revoked key is rejected, also on status re-check", async () => {
    const key = newKey("7d");
    const ok = await s.post("/v1/licenses/verify", verifyBody(key));
    const id = ok.body.data.licenseId;
    s.app.keys.revoke(id, "test", s.clock.now);
    const r = await s.post("/v1/licenses/verify", verifyBody(key));
    assert.equal(r.body.error.code, "KEY_REVOKED");
    const st = await s.get(`/v1/licenses/${id}/status?universeId=${UNIVERSE}&systemVersion=1.2.0`);
    assert.equal(st.body.error.code, "KEY_REVOKED");
  });

  test("6. key for a different UniverseId is rejected", async () => {
    const key = newKey("24h", { universeId: 999 });
    const r = await s.post("/v1/licenses/verify", verifyBody(key));
    assert.equal(r.body.error.code, "WRONG_UNIVERSE");
    const unknown = await s.post("/v1/licenses/verify", verifyBody(newKey(), 123456));
    assert.equal(unknown.body.error.code, "WRONG_UNIVERSE");
  });

  test("9. invalid API requests are rejected with INVALID_REQUEST", async () => {
    const cases: [unknown, string?][] = [
      [{ universeId: UNIVERSE, systemVersion: "1.2.0" }],
      [{ key: "ENX-DEV-AAAAA-BBBBB-CCCCC-DDDDD", universeId: "abc", systemVersion: "1.2.0" }],
      [{ key: "ENX-DEV-AAAAA-BBBBB-CCCCC-DDDDD", universeId: UNIVERSE, systemVersion: "v1" }],
      [{ ...verifyBody("ENX-DEV-AAAAA-BBBBB-CCCCC-DDDDD"), placeId: 1 }],
      [null, "{not json"],
      [null, "[1,2]"],
    ];
    for (const [body, raw] of cases) {
      const r = await s.post("/v1/licenses/verify", body, { raw });
      assert.equal(r.status, 400, JSON.stringify(body ?? raw));
      assert.equal(r.body.error.code, "INVALID_REQUEST");
    }
    const wrongType = await s.post("/v1/licenses/verify", {}, { raw: "key=1", contentType: "text/plain" });
    assert.equal(wrongType.body.error.code, "INVALID_REQUEST");
    const big = await s.post("/v1/licenses/verify", { key: "x".repeat(20_000) });
    assert.equal(big.status, 413);
    assert.equal(big.body.error.code, "PAYLOAD_TOO_LARGE");
    const unknownRoute = await s.get("/v1/nope");
    assert.equal(unknownRoute.body.error.code, "NOT_FOUND");
  });

  test("missing or wrong API key is rejected", async () => {
    const none = await s.post("/v1/licenses/verify", verifyBody(newKey()), { auth: null });
    assert.equal(none.status, 401);
    assert.equal(none.body.error.code, "UNAUTHORIZED");
    const wrong = await s.post("/v1/licenses/verify", verifyBody(newKey()), { auth: "wrong" });
    assert.equal(wrong.body.error.code, "UNAUTHORIZED");
  });

  test("10. simultaneous verifications of one key all succeed and activate once", async () => {
    const key = newKey("24h");
    const results = await Promise.all(Array.from({ length: 25 }, () => s.post("/v1/licenses/verify", verifyBody(key))));
    for (const r of results) assert.equal(r.status, 200);
    const expiries = new Set(results.map((r) => r.body.data.expiresAt));
    assert.equal(expiries.size, 1, "all requests must see the same expiry");
  });

  test("11. disabled experience is rejected", async () => {
    const key = newKey("24h", { universeId: DISABLED_UNIVERSE });
    const r = await s.post("/v1/licenses/verify", verifyBody(key, DISABLED_UNIVERSE));
    assert.equal(r.body.error.code, "GAME_DISABLED");
  });

  test("12. outdated system version is rejected", async () => {
    const r = await s.post("/v1/licenses/verify", verifyBody(newKey(), UNIVERSE, "0.9.9"));
    assert.equal(r.status, 426);
    assert.equal(r.body.error.code, "OUTDATED_VERSION");
    assert.equal(r.body.error.minimumSupported, "1.0.0");
  });

  test("12b. a game's own Version raises the minimum for that game only", async () => {
    const old = await s.post("/v1/licenses/verify", verifyBody(newKey("24h", { universeId: VERSIONED_UNIVERSE }), VERSIONED_UNIVERSE, "1.1.0"));
    assert.equal(old.body.error.code, "OUTDATED_VERSION");
    assert.equal(old.body.error.minimumSupported, "1.2.0");
    const ok = await s.post("/v1/licenses/verify", verifyBody(newKey("24h", { universeId: VERSIONED_UNIVERSE }), VERSIONED_UNIVERSE, "1.2.0"));
    assert.equal(ok.status, 200);
    const other = await s.post("/v1/licenses/verify", verifyBody(newKey(), UNIVERSE, "1.1.0"));
    assert.equal(other.status, 200, "other games keep the system minimum");
    assert.equal((await s.get(`/v1/games/${VERSIONED_UNIVERSE}`)).body.data.minimumSupportedVersion, "1.2.0");
  });

  test("status re-check returns the license without the key", async () => {
    const key = newKey("7d");
    const v = await s.post("/v1/licenses/verify", verifyBody(key));
    const st = await s.get(`/v1/licenses/${v.body.data.licenseId}/status?universeId=${UNIVERSE}&systemVersion=1.2.0`);
    assert.equal(st.status, 200);
    assert.equal(st.body.data.keyType, "7d");
    const noAuth = await s.get(`/v1/licenses/${v.body.data.licenseId}/status?universeId=${UNIVERSE}&systemVersion=1.2.0`, { auth: null });
    assert.equal(noAuth.status, 401);
    const unknown = await s.get(`/v1/licenses/key_000000000000/status?universeId=${UNIVERSE}&systemVersion=1.2.0`);
    assert.equal(unknown.body.error.code, "INVALID_KEY");
  });

  test("tracking counts verification results per UniverseId", () => {
    const stats = s.app.tracking.stats(UNIVERSE);
    assert.ok(stats.totalVerifications > 10);
    assert.equal(stats.totalVerifications, stats.successfulVerifications + stats.failedVerifications);
    assert.ok(stats.failuresByCode.INVALID_KEY >= 1);
    assert.ok(stats.failuresByCode.KEY_EXPIRED >= 1);
  });
});

describe("environment separation", () => {
  test("5. development key does not work in production", async () => {
    const s = await startTestServer({ environment: "production" });
    try {
      const { key } = s.app.keys.create({ keyType: "lifetime", environment: "development", universeId: UNIVERSE, source: "test", now: s.clock.now });
      const r = await s.post("/v1/licenses/verify", verifyBody(key));
      assert.equal(r.status, 403);
      assert.equal(r.body.error.code, "DEV_KEY_IN_PRODUCTION");
    } finally {
      await s.close();
    }
  });
});

describe("rate limiting", () => {
  test("8. too many verification requests return RATE_LIMITED with Retry-After", async () => {
    const s = await startTestServer({ verifyMax: 3 });
    try {
      const body = verifyBody("ENX-DEV-AAAAA-BBBBB-CCCCC-DDDDD");
      for (let i = 0; i < 3; i++) assert.equal((await s.post("/v1/licenses/verify", body)).body.error.code, "INVALID_KEY");
      const limited = await s.post("/v1/licenses/verify", body);
      assert.equal(limited.status, 429);
      assert.equal(limited.body.error.code, "RATE_LIMITED");
      assert.ok(Number(limited.headers.get("retry-after")) >= 1);
      assert.ok(limited.body.error.retryAfterSeconds >= 1);
      // other endpoints use their own bucket
      assert.equal((await s.get("/v1/health")).status, 200);
      // window resets
      s.clock.now += 61_000;
      assert.equal((await s.post("/v1/licenses/verify", body)).body.error.code, "INVALID_KEY");
    } finally {
      await s.close();
    }
  });
});

describe("service availability", () => {
  test("7. database unavailable returns SERVICE_UNAVAILABLE (no fake success)", async () => {
    const s = await startTestServer();
    try {
      const { key } = s.app.keys.create({ keyType: "24h", environment: "development", universeId: UNIVERSE, source: "test", now: s.clock.now });
      s.db.close();
      const r = await s.post("/v1/licenses/verify", verifyBody(key));
      assert.equal(r.status, 503);
      assert.equal(r.body.ok, false);
      assert.equal(r.body.error.code, "SERVICE_UNAVAILABLE");
      const h = await s.get("/v1/health");
      assert.equal(h.status, 503);
      assert.equal(h.body.error.health.database, "unavailable");
    } finally {
      await s.close();
    }
  });
});

describe("public endpoints", () => {
  let s: TestServer;
  before(async () => (s = await startTestServer()));
  after(() => s.close());

  test("health check", async () => {
    const r = await s.get("/v1/health", { auth: null });
    assert.equal(r.status, 200);
    assert.equal(r.body.data.status, "ok");
    assert.equal(r.body.data.database, "ok");
    assert.equal(r.body.data.environment, "development");
  });

  test("/health alias answers like /v1/health", async () => {
    const r = await s.get("/health", { auth: null });
    assert.equal(r.status, 200);
    assert.equal(r.body.data.status, "ok");
    assert.equal(r.body.data.database, "ok");
  });

  test("game list shows every registered game with its minimum version", async () => {
    const r = await s.get("/v1/games", { auth: null });
    assert.equal(r.status, 200);
    assert.equal(r.body.data.systemVersion, "1.2.0");
    const byId = Object.fromEntries(r.body.data.games.map((g: any) => [g.universeId, g]));
    assert.equal(byId[UNIVERSE].enabled, true);
    assert.equal(byId[DISABLED_UNIVERSE].enabled, false, "disabled games are listed as disabled");
    assert.equal(byId[VERSIONED_UNIVERSE].minimumSupportedVersion, "1.2.0");
    assert.equal(byId[UNIVERSE].minimumSupportedVersion, "1.0.0");
    assert.ok(r.body.data.games.every((g: any) => !("placeId" in g)), "no PlaceId anywhere");
  });

  test("game configuration by UniverseId", async () => {
    const r = await s.get(`/v1/games/${UNIVERSE}`, { auth: null });
    assert.equal(r.status, 200);
    assert.equal(r.body.data.name, "Test Experience");
    assert.equal(r.body.data.enabled, true);
    assert.equal(r.body.data.systemVersion, "1.2.0");
    assert.equal((await s.get("/v1/games/42")).body.error.code, "NOT_FOUND");
    assert.equal((await s.get("/v1/games/abc")).body.error.code, "INVALID_REQUEST");
  });

  test("version information and compatibility", async () => {
    const r = await s.get("/v1/version?clientVersion=1.1.0", { auth: null });
    assert.equal(r.body.data.current, "1.2.0");
    assert.equal(r.body.data.client.compatible, true);
    assert.equal(r.body.data.client.updateAvailable, true);
    assert.equal(r.body.data.changelog[0].version, "1.2.0");
    const old = await s.get("/v1/version?clientVersion=0.5.0");
    assert.equal(old.body.data.client.compatible, false);
    assert.equal((await s.get("/v1/version?clientVersion=latest")).body.error.code, "INVALID_REQUEST");
  });

  test("session tracking start / heartbeat / end", async () => {
    const base = { serverId: "a1b2c3d4-0000-1111-2222-333344445555", universeId: UNIVERSE, systemVersion: "1.2.0" };
    assert.equal((await s.post("/v1/tracking/sessions", { ...base, event: "start" })).status, 200);
    const stats = { verifyRequests: 4, verifySuccess: 3, verifyFailed: 1, backendErrors: 2 };
    assert.equal((await s.post("/v1/tracking/sessions", { ...base, event: "end", stats })).status, 200);
    const st = s.app.tracking.stats(UNIVERSE);
    assert.equal(st.sessions.total, 1);
    assert.equal(st.sessions.open, 0);
    assert.equal(st.sessions.reportedBackendErrors, 2);
    assert.equal(st.sessions.reportedRequests, 4);
    // servers on 1.0.0 do not send verifyRequests: it is derived from success + failed
    const legacy = { ...base, serverId: "legacy-server", event: "start" };
    await s.post("/v1/tracking/sessions", { ...legacy, stats: { verifySuccess: 2, verifyFailed: 1, backendErrors: 0 } });
    assert.equal(s.app.tracking.stats(UNIVERSE).sessions.reportedRequests, 7);
    const bad = await s.post("/v1/tracking/sessions", { ...base, event: "start", userName: "x" });
    assert.equal(bad.body.error.code, "INVALID_REQUEST");
    const noAuth = await s.post("/v1/tracking/sessions", { ...base, event: "start" }, { auth: null });
    assert.equal(noAuth.status, 401);
  });
});

describe("standalone web panel", () => {
  let s: TestServer;
  const publicDir = fileURLToPath(new URL("../public", import.meta.url));
  before(async () => (s = await startTestServer({ publicDir })));
  after(() => s.close());

  const newKey = (type: "1h" | "24h" | "7d" | "lifetime" = "24h", universeId = UNIVERSE) =>
    s.app.keys.create({ keyType: type, environment: "development", universeId, source: "test", now: s.clock.now }).key;

  test("config is public and lists only enabled, registered games", async () => {
    const r = await s.get("/v1/panel/config", { auth: null });
    assert.equal(r.status, 200);
    assert.equal(r.body.data.environment, "development");
    assert.equal(r.body.data.version, "1.2.0");
    const ids = r.body.data.games.map((g: any) => g.universeId);
    assert.ok(ids.includes(UNIVERSE));
    assert.ok(!ids.includes(DISABLED_UNIVERSE), "disabled games are hidden");
  });

  test("panel verify works without an API key and hides the licenseId", async () => {
    const r = await s.post("/v1/panel/verify", { key: newKey("24h"), universeId: UNIVERSE }, { auth: null });
    assert.equal(r.status, 200);
    assert.equal(r.body.data.valid, true);
    assert.equal(r.body.data.keyType, "24h");
    assert.equal(r.body.data.lifetime, false);
    assert.ok(r.body.data.expiresInSeconds > 0);
    assert.equal(r.body.data.licenseId, undefined, "internal id must not be exposed");
  });

  test("panel verify rejects invalid keys, wrong universe and extra fields", async () => {
    assert.equal((await s.post("/v1/panel/verify", { key: "ENX-DEV-AAAAA-BBBBB-CCCCC-DDDDD", universeId: UNIVERSE }, { auth: null })).body.error.code, "INVALID_KEY");
    assert.equal((await s.post("/v1/panel/verify", { key: newKey("24h", UNIVERSE), universeId: VERSIONED_UNIVERSE }, { auth: null })).body.error.code, "WRONG_UNIVERSE");
    assert.equal((await s.post("/v1/panel/verify", { key: newKey(), universeId: UNIVERSE, placeId: 1 }, { auth: null })).body.error.code, "INVALID_REQUEST");
  });

  test("the panel page and its assets are served", async () => {
    const page = await s.get("/", { auth: null });
    assert.equal(page.status, 200);
    assert.ok(typeof page.body === "string" && page.body.includes("Encryptix"));
    assert.equal((await s.get("/app.js", { auth: null })).status, 200);
    assert.equal((await s.get("/styles.css", { auth: null })).status, 200);
  });

  test("path traversal is refused", async () => {
    const r = await s.get("/../package.json", { auth: null });
    assert.equal(r.status, 404);
  });

  test("the panel can be turned off", async () => {
    const off = await startTestServer({ panelEnabled: false, publicDir });
    try {
      assert.equal((await off.get("/v1/panel/config", { auth: null })).body.error.code, "NOT_FOUND");
      assert.equal((await off.post("/v1/panel/verify", { key: "x", universeId: UNIVERSE }, { auth: null })).body.error.code, "NOT_FOUND");
    } finally {
      off.close();
    }
  });
});

describe("admin key management", () => {
  const ADMIN = "admin-token-0123456789-abcdefghijklmnop";
  let s: TestServer;
  before(async () => (s = await startTestServer({ adminToken: ADMIN })));
  after(() => s.close());

  const admin = (method: "GET" | "POST", path: string, body?: unknown) =>
    (method === "GET" ? s.get(path, { auth: ADMIN }) : s.post(path, body, { auth: ADMIN }));

  test("context needs the admin token and lists all games", async () => {
    assert.equal((await s.get("/v1/admin/context", { auth: null })).status, 401);
    assert.equal((await s.get("/v1/admin/context", { auth: "wrong-token-but-long-enough-000000" })).body.error.code, "UNAUTHORIZED");
    const r = await admin("GET", "/v1/admin/context");
    assert.equal(r.status, 200);
    const ids = r.body.data.games.map((g: any) => g.universeId);
    assert.ok(ids.includes(UNIVERSE) && ids.includes(DISABLED_UNIVERSE));
    assert.deepEqual(r.body.data.keyTypes, ["1h", "24h", "7d", "lifetime"]);
  });

  test("generate returns plaintext keys that then verify", async () => {
    const r = await admin("POST", "/v1/admin/keys", { type: "24h", count: 2, universeId: UNIVERSE, note: "batch" });
    assert.equal(r.status, 201);
    assert.equal(r.body.data.created.length, 2);
    const first = r.body.data.created[0];
    assert.match(first.key, /^ENX-DEV-/);
    assert.match(first.id, /^key_[a-f0-9]{12}$/);
    // a generated key really works through the normal verify endpoint
    const v = await s.post("/v1/licenses/verify", verifyBody(first.key, UNIVERSE, "1.2.0"));
    assert.equal(v.status, 200);
    assert.equal(v.body.data.keyType, "24h");
  });

  test("generate rejects bad input and unregistered universes", async () => {
    assert.equal((await admin("POST", "/v1/admin/keys", { type: "bad", universeId: UNIVERSE })).body.error.code, "INVALID_REQUEST");
    assert.equal((await admin("POST", "/v1/admin/keys", { type: "24h", count: 99, universeId: UNIVERSE })).body.error.code, "INVALID_REQUEST");
    assert.equal((await admin("POST", "/v1/admin/keys", { type: "24h", universeId: 42 })).body.error.code, "INVALID_REQUEST");
    assert.equal((await admin("POST", "/v1/admin/keys", { type: "24h", universeId: UNIVERSE, extra: 1 })).body.error.code, "INVALID_REQUEST");
  });

  test("list and revoke", async () => {
    const gen = await admin("POST", "/v1/admin/keys", { type: "7d", universeId: UNIVERSE });
    const id = gen.body.data.created[0].id;
    const list = await admin("GET", "/v1/admin/keys");
    assert.ok(list.body.data.keys.some((k: any) => k.id === id));
    assert.equal(list.body.data.keys[0].key, undefined, "plaintext is never in the list");
    const rev = await admin("POST", "/v1/admin/keys/" + id + "/revoke", { reason: "test" });
    assert.equal(rev.body.data.status, "revoked");
    assert.equal((await admin("POST", "/v1/admin/keys/" + id + "/revoke")).body.error.code, "NOT_FOUND");
  });

  test("extend an unused key: extra time is applied on first use", async () => {
    const gen = await admin("POST", "/v1/admin/keys", { type: "1h", universeId: UNIVERSE });
    const { id, key } = gen.body.data.created[0];
    const ext = await admin("POST", "/v1/admin/keys/" + id + "/extend", { days: 1 });
    assert.equal(ext.status, 200);
    assert.equal(ext.body.data.addedHours, 24);
    assert.equal(ext.body.data.expiresAt, null, "timer has not started yet");
    assert.equal(ext.body.data.pendingExtraHours, 24);
    const v = await s.post("/v1/licenses/verify", verifyBody(key));
    assert.equal(Date.parse(v.body.data.expiresAt), s.clock.now + 25 * 3_600_000);
  });

  test("extend a used and an expired key", async () => {
    const gen = await admin("POST", "/v1/admin/keys", { type: "1h", universeId: UNIVERSE });
    const { id, key } = gen.body.data.created[0];
    const first = await s.post("/v1/licenses/verify", verifyBody(key));
    const expiresAt = Date.parse(first.body.data.expiresAt);
    const ext = await admin("POST", "/v1/admin/keys/" + id + "/extend", { hours: 2 });
    assert.equal(Date.parse(ext.body.data.expiresAt), expiresAt + 2 * 3_600_000, "extended from the current expiry");
    // let it expire, then extend: counts from now, and the key works again
    s.clock.now += 10 * 3_600_000;
    assert.equal((await s.post("/v1/licenses/verify", verifyBody(key))).body.error.code, "KEY_EXPIRED");
    const again = await admin("POST", "/v1/admin/keys/" + id + "/extend", { hours: 1 });
    assert.equal(Date.parse(again.body.data.expiresAt), s.clock.now + 3_600_000);
    assert.equal((await s.post("/v1/licenses/verify", verifyBody(key))).status, 200);
  });

  test("extend refuses lifetime, revoked, unknown keys and bad durations", async () => {
    const life = (await admin("POST", "/v1/admin/keys", { type: "lifetime", universeId: UNIVERSE })).body.data.created[0].id;
    assert.equal((await admin("POST", "/v1/admin/keys/" + life + "/extend", { days: 1 })).body.error.code, "INVALID_REQUEST");
    const rev = (await admin("POST", "/v1/admin/keys", { type: "24h", universeId: UNIVERSE })).body.data.created[0].id;
    await admin("POST", "/v1/admin/keys/" + rev + "/revoke");
    assert.equal((await admin("POST", "/v1/admin/keys/" + rev + "/extend", { days: 1 })).body.error.code, "INVALID_REQUEST");
    assert.equal((await admin("POST", "/v1/admin/keys/key_000000000000/extend", { days: 1 })).body.error.code, "NOT_FOUND");
    const ok = (await admin("POST", "/v1/admin/keys", { type: "24h", universeId: UNIVERSE })).body.data.created[0].id;
    for (const bad of [{}, { days: 0 }, { hours: -1 }, { days: 1.5 }, { days: "1" }, { days: 3651 }, { days: 1, extra: 1 }]) {
      assert.equal((await admin("POST", "/v1/admin/keys/" + ok + "/extend", bad)).body.error.code, "INVALID_REQUEST", JSON.stringify(bad));
    }
    assert.equal((await s.post("/v1/admin/keys/" + ok + "/extend", { days: 1 }, { auth: null })).status, 401);
  });

  test("stats report key states and verifications per game", async () => {
    assert.equal((await s.get("/v1/admin/stats", { auth: null })).status, 401);
    const before = (await admin("GET", "/v1/admin/stats")).body.data;
    const g0 = before.games.find((g: any) => g.universeId === UNIVERSE);
    const gen = await admin("POST", "/v1/admin/keys", { type: "24h", count: 2, universeId: UNIVERSE });
    await s.post("/v1/licenses/verify", verifyBody(gen.body.data.created[0].key));
    await s.post("/v1/licenses/verify", verifyBody("ENX-DEV-AAAAA-AAAAA-AAAAA-AAAAA"));
    const r = await admin("GET", "/v1/admin/stats");
    assert.equal(r.status, 200);
    const g = r.body.data.games.find((x: any) => x.universeId === UNIVERSE);
    assert.equal(g.keys.total, g0.keys.total + 2);
    assert.equal(g.keys.active, g0.keys.active + 1);
    assert.equal(g.keys.unused, g0.keys.unused + 1);
    assert.equal(g.verifications.last24h.successful, g0.verifications.last24h.successful + 1);
    assert.ok(r.body.data.games.some((x: any) => x.universeId === DISABLED_UNIVERSE && x.enabled === false));
    assert.equal(r.body.data.totals.games, r.body.data.games.length);
  });

  test("admin endpoints are 404 when no ADMIN_TOKEN is set", async () => {
    const off = await startTestServer();
    try {
      assert.equal((await off.get("/v1/admin/context", { auth: null })).body.error.code, "NOT_FOUND");
      assert.equal((await off.post("/v1/admin/keys", { type: "24h", universeId: UNIVERSE }, { auth: null })).body.error.code, "NOT_FOUND");
    } finally {
      off.close();
    }
  });
});
