// Key generation, normalization and hashing.
// Format:  ENX-DEV-XXXXX-XXXXX-XXXXX-XXXXX  (development)
//          ENX-XXXXX-XXXXX-XXXXX-XXXXX      (production, issued in a later phase)
// Only an HMAC-SHA256 hash of the key is stored. The plaintext is shown once.

import { createHmac, randomBytes, randomUUID } from "node:crypto";
import type { Environment } from "../config/env.ts";

// Crockford-style alphabet without 0/O/1/I/L to avoid typos
const ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ";
const GROUPS = 4;
const GROUP_LEN = 5;
export const KEY_PATTERN = /^ENX-(?:DEV-)?(?:[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{5}-){3}[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{5}$/;

export const KeyType = {
  ONE_HOUR: "1h",
  ONE_DAY: "24h",
  SEVEN_DAYS: "7d",
  LIFETIME: "lifetime",
} as const;
export type KeyType = (typeof KeyType)[keyof typeof KeyType];

export const KEY_TYPES: KeyType[] = ["1h", "24h", "7d", "lifetime"];

/** Duration in milliseconds, or null for lifetime keys. */
export function keyDurationMs(type: KeyType): number | null {
  switch (type) {
    case "1h":
      return 60 * 60 * 1000;
    case "24h":
      return 24 * 60 * 60 * 1000;
    case "7d":
      return 7 * 24 * 60 * 60 * 1000;
    case "lifetime":
      return null;
  }
}

export function isKeyType(v: unknown): v is KeyType {
  return typeof v === "string" && (KEY_TYPES as string[]).includes(v);
}

function randomGroup(): string {
  // rejection sampling -> every character is equally likely
  let out = "";
  while (out.length < GROUP_LEN) {
    for (const byte of randomBytes(GROUP_LEN * 2)) {
      if (byte < 248 && out.length < GROUP_LEN) out += ALPHABET[byte % ALPHABET.length];
    }
  }
  return out;
}

export function generateKey(environment: Environment): string {
  const groups = Array.from({ length: GROUPS }, randomGroup).join("-");
  return environment === "development" ? `ENX-DEV-${groups}` : `ENX-${groups}`;
}

/** Trims, uppercases and removes inner spaces. Returns null if the format is invalid. */
export function normalizeKey(input: string): string | null {
  const k = input.trim().toUpperCase().replace(/\s+/g, "");
  return KEY_PATTERN.test(k) ? k : null;
}

export function isDevelopmentKey(key: string): boolean {
  return key.startsWith("ENX-DEV-");
}

export function hashKey(key: string, secret: string): string {
  return createHmac("sha256", secret).update(key).digest("hex");
}

export function newKeyId(): string {
  return "key_" + randomUUID().replace(/-/g, "").slice(0, 12);
}

export function keyPreview(key: string): string {
  return key.slice(0, key.startsWith("ENX-DEV-") ? 8 : 4) + "...-" + key.slice(-5);
}
