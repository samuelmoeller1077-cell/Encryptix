// Small HTTP toolkit on top of node:http: consistent JSON responses, body parsing
// with a size limit, input validation helpers, rate limiting and API-key auth.

import { timingSafeEqual, createHash, randomUUID } from "node:crypto";
import type { IncomingMessage, ServerResponse } from "node:http";
import { AppError, ErrorCode } from "../errors.ts";

export const MAX_BODY_BYTES = 8 * 1024;

export interface RequestContext {
  req: IncomingMessage;
  res: ServerResponse;
  requestId: string;
  ip: string;
  url: URL;
  params: Record<string, string>;
}

export function newRequestId(): string {
  return randomUUID();
}

// ---- responses ------------------------------------------------------------

export function sendJson(res: ServerResponse, status: number, body: unknown, headers: Record<string, string> = {}): void {
  if (res.headersSent) return;
  const text = JSON.stringify(body);
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": Buffer.byteLength(text),
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
    ...headers,
  });
  res.end(text);
}

export function sendOk(ctx: RequestContext, data: unknown, status = 200): void {
  sendJson(ctx.res, status, { ok: true, data, requestId: ctx.requestId });
}

export function sendError(ctx: RequestContext, err: AppError, headers: Record<string, string> = {}): void {
  const error: Record<string, unknown> = { code: err.code, message: err.message };
  if (err.details) Object.assign(error, err.details);
  sendJson(ctx.res, err.status, { ok: false, error, requestId: ctx.requestId }, headers);
}

// ---- body + validation -----------------------------------------------------

export async function readJsonBody(req: IncomingMessage): Promise<Record<string, unknown>> {
  const type = req.headers["content-type"] ?? "";
  if (!type.toLowerCase().startsWith("application/json")) {
    throw new AppError(ErrorCode.INVALID_REQUEST, "Content-Type must be application/json.");
  }
  const declared = Number(req.headers["content-length"] ?? 0);
  if (declared > MAX_BODY_BYTES) throw new AppError(ErrorCode.PAYLOAD_TOO_LARGE);
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    size += (chunk as Buffer).length;
    if (size > MAX_BODY_BYTES) throw new AppError(ErrorCode.PAYLOAD_TOO_LARGE);
    chunks.push(chunk as Buffer);
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(Buffer.concat(chunks).toString("utf8"));
  } catch {
    throw new AppError(ErrorCode.INVALID_REQUEST, "Body is not valid JSON.");
  }
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
    throw new AppError(ErrorCode.INVALID_REQUEST, "Body must be a JSON object.");
  }
  return parsed as Record<string, unknown>;
}

function invalid(field: string, msg: string): never {
  throw new AppError(ErrorCode.INVALID_REQUEST, `"${field}" ${msg}`, { field });
}

export const v = {
  string(obj: Record<string, unknown>, field: string, opts: { min?: number; max: number; pattern?: RegExp }): string {
    const val = obj[field];
    if (typeof val !== "string") invalid(field, "must be a string");
    const s = val as string;
    if (s.length < (opts.min ?? 1) || s.length > opts.max) invalid(field, `must be ${opts.min ?? 1}-${opts.max} characters`);
    if (opts.pattern && !opts.pattern.test(s)) invalid(field, "has an invalid format");
    return s;
  },
  universeId(raw: unknown, field = "universeId"): number {
    const n = typeof raw === "string" && /^\d{1,16}$/.test(raw) ? Number(raw) : raw;
    if (typeof n !== "number" || !Number.isSafeInteger(n) || n <= 0) invalid(field, "must be a positive whole number");
    return n as number;
  },
  oneOf<T extends string>(obj: Record<string, unknown>, field: string, options: readonly T[]): T {
    const val = obj[field];
    if (typeof val !== "string" || !options.includes(val as T)) invalid(field, `must be one of: ${options.join(", ")}`);
    return val as T;
  },
  counter(obj: Record<string, unknown>, field: string): number {
    const val = obj[field];
    if (typeof val !== "number" || !Number.isSafeInteger(val) || val < 0 || val > 1e9) invalid(field, "must be a whole number >= 0");
    return val as number;
  },
  int(obj: Record<string, unknown>, field: string, opts: { min: number; max: number }): number {
    const val = obj[field];
    if (typeof val !== "number" || !Number.isSafeInteger(val) || val < opts.min || val > opts.max) invalid(field, `must be a whole number ${opts.min}-${opts.max}`);
    return val as number;
  },
  noExtraFields(obj: Record<string, unknown>, allowed: string[]): void {
    for (const k of Object.keys(obj)) if (!allowed.includes(k)) invalid(k, "is not allowed");
  },
};

export const VERSION_PATTERN = /^\d{1,4}\.\d{1,4}\.\d{1,4}$/;

// ---- auth ------------------------------------------------------------------

/** Constant-time comparison of a Bearer token with an expected secret. */
function checkBearer(req: IncomingMessage, expected: string): boolean {
  const header = req.headers.authorization ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) return false;
  const a = createHash("sha256").update(token).digest();
  const b = createHash("sha256").update(expected).digest();
  return timingSafeEqual(a, b);
}

export function requireApiKey(req: IncomingMessage, apiKey: string): void {
  if (!checkBearer(req, apiKey)) throw new AppError(ErrorCode.UNAUTHORIZED);
}

/** Admin auth for the key-management page. Throws NOT_FOUND when admin is off. */
export function requireAdminToken(req: IncomingMessage, token: string | null): void {
  if (!token) throw new AppError(ErrorCode.NOT_FOUND, "Admin is disabled. Set ADMIN_TOKEN to enable it.");
  if (!checkBearer(req, token)) throw new AppError(ErrorCode.UNAUTHORIZED);
}

// ---- rate limiting -----------------------------------------------------------

/** Fixed-window counter per (bucket, client). In memory; fine for one process. */
export class RateLimiter {
  private readonly windows = new Map<string, { start: number; count: number }>();
  private readonly windowMs: number;
  private readonly now: () => number;

  constructor(windowMs: number, now: () => number = Date.now) {
    this.windowMs = windowMs;
    this.now = now;
  }

  /** Returns seconds to wait, or 0 if the request is allowed. */
  hit(bucket: string, client: string, max: number): number {
    const key = bucket + "|" + client;
    const now = this.now();
    let w = this.windows.get(key);
    if (!w || now - w.start >= this.windowMs) {
      w = { start: now, count: 0 };
      this.windows.set(key, w);
    }
    w.count++;
    if (this.windows.size > 50_000) this.sweep(now);
    return w.count > max ? Math.max(1, Math.ceil((w.start + this.windowMs - now) / 1000)) : 0;
  }

  private sweep(now: number): void {
    for (const [k, w] of this.windows) if (now - w.start >= this.windowMs) this.windows.delete(k);
  }
}

export function clientIp(req: IncomingMessage, trustProxy: boolean): string {
  if (trustProxy) {
    const fwd = req.headers["x-forwarded-for"];
    const first = (Array.isArray(fwd) ? fwd[0] : fwd)?.split(",")[0]?.trim();
    if (first) return first;
  }
  return req.socket.remoteAddress ?? "unknown";
}
