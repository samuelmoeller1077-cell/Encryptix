// Game configuration. Encryptix identifies experiences ONLY by their
// Roblox UniverseId (game.GameId). PlaceIds are never used.
//
// Two sources:
//   config/system.json             - system name, current and minimum version, status
//   roblox/src/server/Games.lua    - the game registry (shared with the Roblox server)

import { readFileSync } from "node:fs";
import { compareVersions, isValidVersion } from "../version/semver.ts";
import { parseLuaData } from "./luaTable.ts";

export interface GameEntry {
  name: string;
  universeId: number;
  enabled: boolean;
  /** Minimum Encryptix version that servers of this experience must run. */
  version: string;
}

export interface SystemInfo {
  name: string;
  version: string;
  minimumSupportedVersion: string;
  status: "operational" | "degraded" | "maintenance";
}

export interface GamesConfig {
  system: SystemInfo;
  games: GameEntry[];
}

const STATUSES = ["operational", "degraded", "maintenance"];
const GAME_FIELDS = ["Name", "UniverseId", "Enabled", "Version"];

export function parseSystemConfig(raw: unknown): SystemInfo {
  const fail = (msg: string): never => {
    throw new Error(`Invalid system config: ${msg}`);
  };
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) fail("root must be an object");
  const s = raw as Record<string, unknown>;
  if (typeof s.name !== "string" || !s.name) fail("name must be a string");
  if (typeof s.version !== "string" || !isValidVersion(s.version)) fail("version must look like 1.2.3");
  if (typeof s.minimumSupportedVersion !== "string" || !isValidVersion(s.minimumSupportedVersion)) {
    fail("minimumSupportedVersion must look like 1.2.3");
  }
  if (compareVersions(s.minimumSupportedVersion as string, s.version as string) > 0) {
    fail("minimumSupportedVersion cannot be higher than version");
  }
  if (typeof s.status !== "string" || !STATUSES.includes(s.status)) fail(`status must be one of ${STATUSES.join(", ")}`);
  return { name: s.name, version: s.version, minimumSupportedVersion: s.minimumSupportedVersion, status: s.status } as SystemInfo;
}

/** Validates the value returned by Games.lua (a list of entries with Lua-style keys). */
export function parseGameRegistry(raw: unknown): GameEntry[] {
  const fail = (msg: string): never => {
    throw new Error(`Invalid Games.lua: ${msg}`);
  };
  if (!Array.isArray(raw) || raw.length === 0) fail("must return a list with at least one game");
  const seen = new Set<number>();
  return (raw as unknown[]).map((g, i) => {
    const where = `game #${i + 1}`;
    if (typeof g !== "object" || g === null || Array.isArray(g)) fail(`${where} must be a table with Name, UniverseId, Enabled, Version`);
    const e = g as Record<string, unknown>;
    if ("PlaceId" in e) fail(`${where}: PlaceId is not supported, use UniverseId (game.GameId)`);
    for (const k of Object.keys(e)) if (!GAME_FIELDS.includes(k)) fail(`${where}: unknown field "${k}" (allowed: ${GAME_FIELDS.join(", ")})`);
    if (typeof e.Name !== "string" || !e.Name.trim()) fail(`${where}: Name must be a text`);
    if (typeof e.UniverseId !== "number" || !Number.isSafeInteger(e.UniverseId) || e.UniverseId < 0) {
      fail(`${where}: UniverseId must be a whole number`);
    }
    if (typeof e.Enabled !== "boolean") fail(`${where}: Enabled must be true or false`);
    if (typeof e.Version !== "string" || !isValidVersion(e.Version)) fail(`${where}: Version must look like "1.0.0"`);
    const universeId = e.UniverseId as number;
    if (universeId !== 0) {
      if (seen.has(universeId)) fail(`UniverseId ${universeId} is listed twice`);
      seen.add(universeId);
    }
    return { name: e.Name as string, universeId, enabled: e.Enabled as boolean, version: e.Version as string };
  });
}

/** Combines both sources and checks that they fit together. */
export function buildGamesConfig(system: SystemInfo, games: GameEntry[]): GamesConfig {
  for (const g of games) {
    if (compareVersions(g.version, system.version) > 0) {
      throw new Error(`Invalid Games.lua: "${g.name}" requires Version ${g.version}, but the system version is only ${system.version}`);
    }
  }
  return { system, games };
}

export function loadSystemConfig(path: string): SystemInfo {
  return parseSystemConfig(JSON.parse(readFileSync(path, "utf8")));
}

export function loadGameRegistry(path: string): GameEntry[] {
  let value;
  try {
    value = parseLuaData(readFileSync(path, "utf8"));
  } catch (e) {
    throw new Error(`Invalid Games.lua: ${(e as Error).message}`);
  }
  return parseGameRegistry(value);
}

export function findGame(config: GamesConfig, universeId: number): GameEntry | undefined {
  if (universeId === 0) return undefined;
  return config.games.find((g) => g.universeId === universeId);
}

/** The minimum version a server of this experience must run (system minimum or the game's own, whichever is higher). */
export function requiredVersion(config: GamesConfig, game: GameEntry): string {
  return compareVersions(game.version, config.system.minimumSupportedVersion) > 0 ? game.version : config.system.minimumSupportedVersion;
}
