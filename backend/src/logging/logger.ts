// Structured logger: one JSON object per line (easy to search, easy to ship later).
// Secrets are redacted before anything is written.

import { appendFileSync, mkdirSync } from "node:fs";
import { dirname } from "node:path";

type Level = "debug" | "info" | "warn" | "error";
const ORDER: Record<Level, number> = { debug: 10, info: 20, warn: 30, error: 40 };
const SECRET_FIELDS = /^(key|apikey|api_key|authorization|password|secret|token|keyhashsecret)$/i;
const KEY_LIKE = /ENX(?:-DEV)?-[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}/g;

export interface Logger {
  debug(msg: string, fields?: Record<string, unknown>): void;
  info(msg: string, fields?: Record<string, unknown>): void;
  warn(msg: string, fields?: Record<string, unknown>): void;
  error(msg: string, fields?: Record<string, unknown>): void;
}

export function redact(value: unknown, depth = 0): unknown {
  if (typeof value === "string") return value.replace(KEY_LIKE, "[REDACTED_KEY]");
  if (value instanceof Error) return { name: value.name, message: redact(value.message), stack: value.stack ? redact(value.stack) : undefined };
  if (Array.isArray(value)) return depth > 4 ? "[...]" : value.map((v) => redact(v, depth + 1));
  if (value && typeof value === "object") {
    if (depth > 4) return "[...]";
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value)) out[k] = SECRET_FIELDS.test(k) ? "[REDACTED]" : redact(v, depth + 1);
    return out;
  }
  return value;
}

export function createLogger(opts: { level: Level; file: string | null; console?: boolean }): Logger {
  const min = ORDER[opts.level];
  if (opts.file) mkdirSync(dirname(opts.file), { recursive: true });
  const write = (level: Level, msg: string, fields?: Record<string, unknown>) => {
    if (ORDER[level] < min) return;
    const entry = { time: new Date().toISOString(), level, msg: redact(msg), ...(fields ? (redact(fields) as object) : {}) };
    const line = JSON.stringify(entry);
    if (opts.console !== false) (level === "error" || level === "warn" ? console.error : console.log)(line);
    if (opts.file) {
      try {
        appendFileSync(opts.file, line + "\n");
      } catch {
        // logging must never crash the server
      }
    }
  };
  return {
    debug: (m, f) => write("debug", m, f),
    info: (m, f) => write("info", m, f),
    warn: (m, f) => write("warn", m, f),
    error: (m, f) => write("error", m, f),
  };
}

export const silentLogger: Logger = { debug() {}, info() {}, warn() {}, error() {} };
