// Unit tests for the pure helpers.

import assert from "node:assert/strict";
import { describe, test } from "node:test";
import { readEnv } from "../src/config/env.ts";
import { findGame, parseGamesConfig } from "../src/config/games.ts";
import { generateKey, hashKey, isDevelopmentKey, KEY_PATTERN, normalizeKey } from "../src/keys/keyFormat.ts";
import { redact } from "../src/logging/logger.ts";
import { compareVersions } from "../src/version/semver.ts";
import { parseChangelog } from "../src/version/versionService.ts";

describe("key format", () => {
  test("generated keys match the pattern and carry the environment", () => {
    for (let i = 0; i < 200; i++) {
      const dev = generateKey("development");
      assert.match(dev, KEY_PATTERN);
      assert.ok(isDevelopmentKey(dev));
      const prod = generateKey("production");
      assert.match(prod, KEY_PATTERN);
      assert.ok(!isDevelopmentKey(prod));
    }
  });
  test("keys are unique", () => {
    const set = new Set(Array.from({ length: 2000 }, () => generateKey("development")));
    assert.equal(set.size, 2000);
  });
  test("normalization", () => {
    assert.equal(normalizeKey(" enx-dev-aaaaa-bbbbb-ccccc-ddddd "), "ENX-DEV-AAAAA-BBBBB-CCCCC-DDDDD");
    assert.equal(normalizeKey("ENX-DEV-AAAAA-BBBBB-CCCCC"), null);
    assert.equal(normalizeKey("ENX-DEV-AAAA0-BBBBB-CCCCC-DDDDD"), null, "0 is not in the alphabet");
  });
  test("hash depends on the secret", () => {
    assert.notEqual(hashKey("ENX-A", "s1-0123456789"), hashKey("ENX-A", "s2-0123456789"));
    assert.equal(hashKey("ENX-A", "s1"), hashKey("ENX-A", "s1"));
  });
});

describe("versions", () => {
  test("compare", () => {
    assert.equal(compareVersions("1.0.0", "1.0.0"), 0);
    assert.equal(compareVersions("1.0.10", "1.0.9"), 1);
    assert.equal(compareVersions("0.9.9", "1.0.0"), -1);
    assert.throws(() => compareVersions("1.0", "1.0.0"));
  });
  test("changelog parsing", () => {
    const e = parseChangelog("# Changelog\n\n## [1.1.0] - 2026-12-06\n- a\n- b\n\n## [1.0.0] - 2026-12-05\n* c\n");
    assert.deepEqual(e, [
      { version: "1.1.0", date: "2026-12-06", changes: ["a", "b"] },
      { version: "1.0.0", date: "2026-12-05", changes: ["c"] },
    ]);
  });
});

describe("configuration", () => {
  const base = { system: { name: "E", version: "1.0.0", minimumSupportedVersion: "1.0.0", status: "operational" } };
  test("games config is validated", () => {
    assert.throws(() => parseGamesConfig({ ...base, games: [] }));
    assert.throws(() => parseGamesConfig({ ...base, games: [{ id: "a", name: "A", universeId: "1", enabled: true }] }));
    assert.throws(() => parseGamesConfig({ ...base, games: [{ id: "a", name: "A", universeId: 1, enabled: true }, { id: "b", name: "B", universeId: 1, enabled: true }] }));
    const cfg = parseGamesConfig({ ...base, games: [{ id: "a", name: "A", universeId: 0, enabled: true }] });
    assert.equal(findGame(cfg, 0), undefined, "placeholder universeId 0 never matches");
  });
  test("env rejects placeholder and short secrets", () => {
    const ok = { API_KEY: "a".repeat(32), KEY_HASH_SECRET: "b".repeat(32) };
    assert.equal(readEnv(ok, ".").environment, "development");
    assert.throws(() => readEnv({ ...ok, API_KEY: "replace-with-a-long-random-secret" }, "."), /placeholder/);
    assert.throws(() => readEnv({ ...ok, API_KEY: "short" }, "."), /32/);
    assert.throws(() => readEnv({ ...ok, KEY_HASH_SECRET: ok.API_KEY }, "."), /different/);
    assert.throws(() => readEnv({ ...ok, ENCRYPTIX_ENV: "staging" }, "."));
  });
});

describe("logging", () => {
  test("secrets and keys are redacted", () => {
    const out = redact({ apiKey: "abc", nested: { authorization: "Bearer x" }, msg: "used ENX-DEV-AAAAA-BBBBB-CCCCC-DDDDD now" }) as any;
    assert.equal(out.apiKey, "[REDACTED]");
    assert.equal(out.nested.authorization, "[REDACTED]");
    assert.equal(out.msg, "used [REDACTED_KEY] now");
  });
});
