// Loads and validates environment variables. Fails fast with a clear message
// instead of starting with an insecure or broken configuration.

import { existsSync } from "node:fs";
import { resolve } from "node:path";

export type Environment = "development" | "production";

export interface EnvConfig {
  environment: Environment;
  host: string;
  port: number;
  apiKey: string;
  keyHashSecret: string;
  databasePath: string;
  logFile: string | null;
  logLevel: "debug" | "info" | "warn" | "error";
  systemConfigPath: string;
  gamesRegistryPath: string;
  changelogPath: string;
  rateLimit: { windowMs: number; verifyMax: number; generalMax: number };
  trustProxy: boolean;
  /** Serve the standalone web KeyPanel and its public verify endpoint. */
  panelEnabled: boolean;
  /** Admin token for the key-management web page and /v1/admin/*. null = admin disabled. */
  adminToken: string | null;
}

const PLACEHOLDER = /^replace-with|^change-?me/i;

/** Loads backend/.env into process.env if the file exists (real env vars win). */
export function loadDotEnv(backendDir: string): void {
  const file = resolve(backendDir, ".env");
  if (existsSync(file)) process.loadEnvFile(file);
}

function int(value: string | undefined, fallback: number, name: string): number {
  if (value === undefined || value === "") return fallback;
  const n = Number(value);
  if (!Number.isInteger(n) || n <= 0) throw new Error(`${name} must be a positive integer (got "${value}")`);
  return n;
}

function secret(value: string | undefined, name: string): string {
  if (!value) throw new Error(`${name} is missing. Run "npm run setup" or copy .env.example to .env.`);
  if (PLACEHOLDER.test(value)) throw new Error(`${name} still has the placeholder value. Run "npm run setup".`);
  if (value.length < 32) throw new Error(`${name} must be at least 32 characters long.`);
  return value;
}

export function readEnv(env: NodeJS.ProcessEnv, backendDir: string): EnvConfig {
  const environment = (env.ENCRYPTIX_ENV ?? "development") as Environment;
  if (environment !== "development" && environment !== "production") {
    throw new Error(`ENCRYPTIX_ENV must be "development" or "production" (got "${environment}")`);
  }
  const apiKey = secret(env.API_KEY, "API_KEY");
  const keyHashSecret = secret(env.KEY_HASH_SECRET, "KEY_HASH_SECRET");
  if (apiKey === keyHashSecret) throw new Error("API_KEY and KEY_HASH_SECRET must be different.");

  // Optional admin token for the key-management page. If present it must be a real secret.
  let adminToken: string | null = null;
  if (env.ADMIN_TOKEN) {
    adminToken = secret(env.ADMIN_TOKEN, "ADMIN_TOKEN");
    if (adminToken === apiKey || adminToken === keyHashSecret) throw new Error("ADMIN_TOKEN must differ from API_KEY and KEY_HASH_SECRET.");
  }

  const logLevel = (env.LOG_LEVEL ?? "info") as EnvConfig["logLevel"];
  if (!["debug", "info", "warn", "error"].includes(logLevel)) throw new Error(`LOG_LEVEL is invalid: ${logLevel}`);

  const path = (p: string) => (p === ":memory:" ? p : resolve(backendDir, p));
  return {
    environment,
    host: env.HOST || "127.0.0.1",
    port: int(env.PORT, 8787, "PORT"),
    apiKey,
    keyHashSecret,
    databasePath: path(env.DATABASE_PATH || "./data/encryptix.db"),
    logFile: env.LOG_FILE === "" ? null : path(env.LOG_FILE || "./logs/backend.log"),
    logLevel,
    systemConfigPath: path(env.SYSTEM_CONFIG_PATH || "../config/system.json"),
    gamesRegistryPath: path(env.GAMES_REGISTRY_PATH || "../roblox/src/server/Games.lua"),
    changelogPath: path(env.CHANGELOG_PATH || "../CHANGELOG.md"),
    rateLimit: {
      windowMs: int(env.RATE_LIMIT_WINDOW_MS, 60_000, "RATE_LIMIT_WINDOW_MS"),
      verifyMax: int(env.RATE_LIMIT_VERIFY_MAX, 30, "RATE_LIMIT_VERIFY_MAX"),
      generalMax: int(env.RATE_LIMIT_GENERAL_MAX, 120, "RATE_LIMIT_GENERAL_MAX"),
    },
    trustProxy: env.TRUST_PROXY === "true",
    panelEnabled: env.PANEL_ENABLED !== "false",
    adminToken,
  };
}
