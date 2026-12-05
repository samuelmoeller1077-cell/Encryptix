// Unit tests for the pure helpers.

import assert from "node:assert/strict";
import { describe, test } from "node:test";
import { readEnv } from "../src/config/env.ts";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { buildGamesConfig, findGame, loadGameRegistry, loadSystemConfig, parseGameRegistry, parseSystemConfig, requiredVersion } from "../src/config/games.ts";
import { parseLuaData } from "../src/config/luaTable.ts";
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

describe("Games.lua parser (data only, never executed)", () => {
  test("parses the documented format with comments", () => {
    const src = `--[[ header ]]
local Games = {
  -- one game
  { Name = "My \\"Game\\"", UniverseId = 1_234_567, Enabled = false, Version = '1.0.0' },
  { Name = [[Two]], UniverseId = 0x10, Enabled = true, Version = "1.0.0"; },
}
return Games
`;
    assert.deepEqual(parseLuaData(src), [
      { Name: 'My "Game"', UniverseId: 1234567, Enabled: false, Version: "1.0.0" },
      { Name: "Two", UniverseId: 16, Enabled: true, Version: "1.0.0" },
    ]);
    assert.deepEqual(parseLuaData("return { 1, 2, nil }"), [1, 2, null]);
  });
  test("rejects anything that is not plain data", () => {
    for (const bad of [
      "local Games = {} ",
      "return os.time()",
      "local Games = { Name = game.Name } return Games",
      "local Games = { UniverseId = 1 + 1 } return Games",
      "local Games = { { Name = require(x) } } return Games",
      "return Games",
      "local Games = { A = 1, A = 2 } return Games",
      "local Games = { 1, A = 2 } return Games",
      "local Games = {} return Games print('x')",
      'local Games = { "unclosed } return Games',
    ]) {
      assert.throws(() => parseLuaData(bad), Error, bad);
    }
  });
  test("the repository's Games.lua and system.json are valid", () => {
    const repo = (rel: string) => fileURLToPath(new URL("../../" + rel, import.meta.url));
    const games = loadGameRegistry(repo("roblox/src/server/Games.lua"));
    const system = loadSystemConfig(repo("config/system.json"));
    assert.ok(buildGamesConfig(system, games).games.length >= 1);
    const constants = readFileSync(repo("roblox/src/shared/Constants.lua"), "utf8");
    assert.ok(constants.includes(`SYSTEM_VERSION = "${system.version}"`), "Constants.lua and system.json must have the same version");
  });
});

describe("configuration", () => {
  const system = parseSystemConfig({ name: "E", version: "1.2.0", minimumSupportedVersion: "1.0.0", status: "operational" });
  const game = (o: Record<string, unknown> = {}) => ({ Name: "A", UniverseId: 1, Enabled: true, Version: "1.0.0", ...o });

  test("game registry is validated", () => {
    assert.throws(() => parseGameRegistry([]), /at least one/);
    assert.throws(() => parseGameRegistry([game({ UniverseId: "1" })]), /whole number/);
    assert.throws(() => parseGameRegistry([game({ UniverseId: 1.5 })]), /whole number/);
    assert.throws(() => parseGameRegistry([game(), game({ Name: "B" })]), /listed twice/);
    assert.throws(() => parseGameRegistry([game({ PlaceId: 5 })]), /PlaceId is not supported/);
    assert.throws(() => parseGameRegistry([game({ Enabled: "yes" })]), /true or false/);
    assert.throws(() => parseGameRegistry([game({ Version: "1.0" })]), /Version/);
    assert.throws(() => parseGameRegistry([game({ Owner: "x" })]), /unknown field/);
    // two placeholders are allowed (0 never matches)
    const cfg = buildGamesConfig(system, parseGameRegistry([game({ UniverseId: 0 }), game({ UniverseId: 0, Name: "B" })]));
    assert.equal(findGame(cfg, 0), undefined, "placeholder UniverseId 0 never matches");
  });

  test("disabled games and per-game versions", () => {
    const cfg = buildGamesConfig(system, parseGameRegistry([game({ Enabled: false }), game({ UniverseId: 2, Version: "1.2.0" })]));
    assert.equal(findGame(cfg, 1)?.enabled, false);
    assert.equal(requiredVersion(cfg, findGame(cfg, 1)!), "1.0.0");
    assert.equal(requiredVersion(cfg, findGame(cfg, 2)!), "1.2.0");
    assert.throws(() => buildGamesConfig(system, parseGameRegistry([game({ Version: "2.0.0" })])), /system version is only/);
  });

  test("system config is validated", () => {
    assert.throws(() => parseSystemConfig({ name: "E", version: "1.0.0", minimumSupportedVersion: "1.1.0", status: "operational" }), /cannot be higher/);
    assert.throws(() => parseSystemConfig({ name: "E", version: "1.0.0", minimumSupportedVersion: "1.0.0", status: "broken" }));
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
