// Shared startup code for the server and the admin CLI: reads .env, opens the
// database and loads the game config (re-read automatically when the file changes).

import { statSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { loadDotEnv, readEnv, type EnvConfig } from "./config/env.ts";
import { buildGamesConfig, loadGameRegistry, loadSystemConfig, type GameEntry, type GamesConfig, type SystemInfo } from "./config/games.ts";
import { openDatabase, type Db } from "./db/database.ts";
import { loadChangelog, type ChangelogEntry } from "./version/versionService.ts";

export const BACKEND_DIR = resolve(dirname(fileURLToPath(import.meta.url)), "..");

/** Returns a function that always gives the current file content (cached by mtime). */
export function watchedFile<T>(path: string, load: (p: string) => T, onError?: (e: unknown) => void): () => T {
  let mtime = -1;
  let value = load(path);
  mtime = statSync(path, { throwIfNoEntry: false })?.mtimeMs ?? -1;
  return () => {
    const m = statSync(path, { throwIfNoEntry: false })?.mtimeMs ?? -1;
    if (m !== mtime) {
      try {
        value = load(path);
        mtime = m;
      } catch (e) {
        onError?.(e); // keep the last valid config
      }
    }
    return value;
  };
}

/** Joins system.json and Games.lua; rebuilt only when one of them changed. */
function combined(system: () => SystemInfo, registry: () => GameEntry[], onError?: (e: unknown) => void): () => GamesConfig {
  let lastSystem: SystemInfo | undefined;
  let lastGames: GameEntry[] | undefined;
  let value = buildGamesConfig(system(), registry());
  lastSystem = value.system;
  lastGames = value.games;
  return () => {
    const s = system();
    const g = registry();
    if (s !== lastSystem || g !== lastGames) {
      lastSystem = s;
      lastGames = g;
      try {
        value = buildGamesConfig(s, g);
      } catch (e) {
        onError?.(e); // keep the last valid combination
      }
    }
    return value;
  };
}

export interface Runtime {
  env: EnvConfig;
  publicDir: string;
  db: Db;
  games: () => GamesConfig;
  changelog: () => ChangelogEntry[];
}

export function bootstrap(onConfigError?: (e: unknown) => void): Runtime {
  loadDotEnv(BACKEND_DIR);
  const env = readEnv(process.env, BACKEND_DIR);
  const system = watchedFile(env.systemConfigPath, loadSystemConfig, onConfigError);
  const registry = watchedFile(env.gamesRegistryPath, loadGameRegistry, onConfigError);
  const games = combined(system, registry, onConfigError);
  const changelog = watchedFile(env.changelogPath, loadChangelog, onConfigError);
  const db = openDatabase(env.databasePath);
  const publicDir = resolve(BACKEND_DIR, "public");
  return { env, db, publicDir, games, changelog };
}
