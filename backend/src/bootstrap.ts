// Shared startup code for the server and the admin CLI: reads .env, opens the
// database and loads the game config (re-read automatically when the file changes).

import { statSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { loadDotEnv, readEnv, type EnvConfig } from "./config/env.ts";
import { loadGamesConfig, type GamesConfig } from "./config/games.ts";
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

export interface Runtime {
  env: EnvConfig;
  db: Db;
  games: () => GamesConfig;
  changelog: () => ChangelogEntry[];
}

export function bootstrap(onConfigError?: (e: unknown) => void): Runtime {
  loadDotEnv(BACKEND_DIR);
  const env = readEnv(process.env, BACKEND_DIR);
  const games = watchedFile(env.gamesConfigPath, loadGamesConfig, onConfigError);
  const changelog = watchedFile(env.changelogPath, loadChangelog, onConfigError);
  const db = openDatabase(env.databasePath);
  return { env, db, games, changelog };
}
