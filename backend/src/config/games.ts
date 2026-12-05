// Game configuration. Encryptix identifies experiences ONLY by their
// Roblox UniverseId (game.GameId). PlaceIds are never used.

import { readFileSync } from "node:fs";
import { isValidVersion } from "../version/semver.ts";

export interface GameEntry {
  id: string;
  name: string;
  universeId: number;
  enabled: boolean;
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

export function parseGamesConfig(raw: unknown): GamesConfig {
  const fail = (msg: string): never => {
    throw new Error(`Invalid games config: ${msg}`);
  };
  if (typeof raw !== "object" || raw === null) fail("root must be an object");
  const root = raw as Record<string, unknown>;
  const s = root.system as Record<string, unknown> | undefined;
  if (!s || typeof s !== "object") fail("missing \"system\"");
  const sys = s as Record<string, unknown>;
  if (typeof sys.name !== "string") fail("system.name must be a string");
  if (typeof sys.version !== "string" || !isValidVersion(sys.version)) fail("system.version must look like 1.2.3");
  if (typeof sys.minimumSupportedVersion !== "string" || !isValidVersion(sys.minimumSupportedVersion)) {
    fail("system.minimumSupportedVersion must look like 1.2.3");
  }
  if (typeof sys.status !== "string" || !STATUSES.includes(sys.status)) fail(`system.status must be one of ${STATUSES.join(", ")}`);
  if (!Array.isArray(root.games) || root.games.length === 0) fail("\"games\" must be a non-empty array");

  const seen = new Set<number>();
  const games = (root.games as unknown[]).map((g, i) => {
    const e = g as Record<string, unknown>;
    if (typeof e.id !== "string" || !e.id) fail(`games[${i}].id must be a string`);
    if (typeof e.name !== "string" || !e.name) fail(`games[${i}].name must be a string`);
    if (typeof e.universeId !== "number" || !Number.isSafeInteger(e.universeId) || e.universeId < 0) {
      fail(`games[${i}].universeId must be a whole number`);
    }
    if (typeof e.enabled !== "boolean") fail(`games[${i}].enabled must be true or false`);
    if (seen.has(e.universeId as number)) fail(`universeId ${e.universeId} is listed twice`);
    seen.add(e.universeId as number);
    return { id: e.id, name: e.name, universeId: e.universeId, enabled: e.enabled } as GameEntry;
  });

  return { system: sys as unknown as SystemInfo, games };
}

export function loadGamesConfig(path: string): GamesConfig {
  return parseGamesConfig(JSON.parse(readFileSync(path, "utf8")));
}

export function findGame(config: GamesConfig, universeId: number): GameEntry | undefined {
  return config.games.find((g) => g.universeId === universeId && g.universeId !== 0);
}
