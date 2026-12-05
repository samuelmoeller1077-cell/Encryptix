// Development key admin CLI.  Usage: npm run keys -- <command> [options]
// Only works while ENCRYPTIX_ENV=development. Development keys never work in production.

import { parseArgs } from "node:util";
import { bootstrap } from "../bootstrap.ts";
import { isKeyType, KEY_TYPES, normalizeKey } from "../keys/keyFormat.ts";
import { KeyRepository, type LicenseKeyRecord } from "../keys/keyRepository.ts";
import { TrackingRepository } from "../tracking/trackingRepository.ts";

const HELP = `
Encryptix development key tool

  npm run keys -- generate --type <1h|24h|7d|lifetime> [--count 1] [--note "text"] [--universe <id>] [--expired]
  npm run keys -- list [--all]
  npm run keys -- status <keyId | key>
  npm run keys -- revoke <keyId | key> [--reason "text"]
  npm run keys -- extend <keyId | key> --days <n> | --hours <n>
  npm run keys -- stats [--universe <id>]
  npm run keys -- help

Notes
  - Timed keys start counting at their FIRST successful verification.
  - --expired creates a key that is already expired (for testing the expired state).
  - The plaintext key is shown only once. Only a hash is stored.
`;

function fail(msg: string): never {
  console.error("Error: " + msg);
  process.exit(1);
}

function fmtTime(ms: number | null): string {
  return ms === null ? "-" : new Date(ms).toLocaleString();
}

function stateOf(r: LicenseKeyRecord, now: number): string {
  if (r.status === "revoked") return "REVOKED";
  if (r.expiresAt !== null && r.expiresAt <= now) return "EXPIRED";
  if (r.activatedAt === null) return "UNUSED";
  return "ACTIVE";
}

function fmtDuration(ms: number): string {
  const h = Math.round(ms / 3_600_000);
  return h >= 24 && h % 24 === 0 ? `${h / 24}d` : `${h}h`;
}

function printRecord(r: LicenseKeyRecord, now: number): void {
  const rows: [string, string][] = [
    ["Key ID", r.id],
    ["Key", r.keyPreview],
    ["Type", r.keyType],
    ["State", stateOf(r, now)],
    ["Environment", r.environment + (r.environment === "development" ? " (development-only)" : "")],
    ["UniverseId", String(r.universeId)],
    ["Created", fmtTime(r.createdAt)],
    ["Activated", r.activatedAt === null ? "not used yet (timer starts on first use)" : fmtTime(r.activatedAt)],
    ["Expires", r.keyType === "lifetime" ? "never (lifetime)" : r.expiresAt === null ? "after first use" + (r.extraMs > 0 ? ` (+${fmtDuration(r.extraMs)} extended)` : "") : fmtTime(r.expiresAt)],
    ["Note", r.note ?? "-"],
  ];
  if (r.status === "revoked") rows.push(["Revoked", `${fmtTime(r.revokedAt)} (${r.revokeReason ?? "no reason"})`]);
  for (const [k, val] of rows) console.log(`  ${k.padEnd(12)} ${val}`);
}

function main(): void {
  const { positionals, values } = parseArgs({
    allowPositionals: true,
    options: {
      type: { type: "string" },
      count: { type: "string", default: "1" },
      note: { type: "string" },
      universe: { type: "string" },
      reason: { type: "string" },
      days: { type: "string" },
      hours: { type: "string" },
      all: { type: "boolean", default: false },
      expired: { type: "boolean", default: false },
    },
  });
  const command = positionals[0] ?? "help";
  if (command === "help") {
    console.log(HELP);
    return;
  }

  let runtime;
  try {
    runtime = bootstrap();
  } catch (err) {
    fail((err as Error).message);
  }
  const { env, db, games } = runtime;
  if (env.environment !== "development") fail("This tool only manages development keys. Set ENCRYPTIX_ENV=development.");

  const keys = new KeyRepository(db, env.keyHashSecret);
  const now = Date.now();
  const registered = games().games;
  const defaultUniverse = (registered.find((g) => g.universeId !== 0) ?? registered[0]).universeId;
  const universeId = values.universe !== undefined ? Number(values.universe) : defaultUniverse;
  if (!Number.isSafeInteger(universeId) || universeId < 0) fail("--universe must be a whole number");

  const find = (ref: string | undefined): LicenseKeyRecord => {
    if (!ref) fail("Give a key ID (key_...) or the full key.");
    const normalized = normalizeKey(ref);
    const rec = normalized ? keys.findByKey(normalized) : keys.findById(ref);
    if (!rec) fail("Key not found.");
    return rec;
  };

  switch (command) {
    case "generate": {
      if (!isKeyType(values.type)) fail(`--type must be one of: ${KEY_TYPES.join(", ")}`);
      const count = Number(values.count);
      if (!Number.isInteger(count) || count < 1 || count > 50) fail("--count must be between 1 and 50");
      if (universeId === 0) console.warn("Warning: universeId is 0. Set the real UniverseId in roblox/src/server/Games.lua (or pass --universe), or keys will not match your experience.\n");
      console.log(`Generated ${count} development key(s)  [type ${values.type}, UniverseId ${universeId}]`);
      console.log("Copy them now - they are NOT stored in plaintext and cannot be shown again.\n");
      for (let i = 0; i < count; i++) {
        const { key, record } = keys.create({
          keyType: values.type,
          environment: "development",
          universeId,
          source: "cli",
          note: values.note ?? null,
          now,
          expired: values.expired,
        });
        console.log(`  ${key}    (${record.id}${values.expired ? ", already expired" : ""})`);
      }
      console.log("");
      break;
    }
    case "list": {
      const list = keys.list({ includeRevoked: values.all });
      if (list.length === 0) {
        console.log(values.all ? "No keys yet." : "No active keys. Use --all to include revoked keys.");
        break;
      }
      console.log(["ID".padEnd(17), "KEY".padEnd(22), "TYPE".padEnd(9), "STATE".padEnd(8), "UNIVERSE".padEnd(12), "EXPIRES"].join(" "));
      for (const r of list) {
        const exp = r.keyType === "lifetime" ? "never" : r.expiresAt === null ? "after first use" : fmtTime(r.expiresAt);
        console.log([r.id.padEnd(17), r.keyPreview.padEnd(22), r.keyType.padEnd(9), stateOf(r, now).padEnd(8), String(r.universeId).padEnd(12), exp].join(" "));
      }
      break;
    }
    case "status": {
      printRecord(find(positionals[1]), now);
      break;
    }
    case "revoke": {
      const rec = find(positionals[1]);
      if (rec.status === "revoked") fail("Key is already revoked.");
      const updated = keys.revoke(rec.id, values.reason ?? null, now);
      if (!updated) fail("Could not revoke the key.");
      console.log("Key revoked:");
      printRecord(updated, now);
      break;
    }
    case "extend": {
      const rec = find(positionals[1]);
      const days = values.days !== undefined ? Number(values.days) : 0;
      const hours = values.hours !== undefined ? Number(values.hours) : 0;
      const total = days * 24 + hours;
      if (!Number.isInteger(days) || !Number.isInteger(hours) || days < 0 || hours < 0 || total < 1 || total > 87_600) {
        fail("Give --days and/or --hours as whole numbers (total 1 hour to 10 years).");
      }
      const res = keys.extend(rec.id, total * 3_600_000, now);
      if (!res.ok) fail(res.reason === "lifetime" ? "Lifetime keys never expire and cannot be extended." : res.reason === "revoked" ? "Revoked keys cannot be extended." : "Key not found.");
      console.log(`Key extended by ${fmtDuration(total * 3_600_000)}:`);
      printRecord(res.record, now);
      break;
    }
    case "stats": {
      const s = new TrackingRepository(db).stats(universeId);
      console.log(`Tracking for UniverseId ${universeId}`);
      console.log(`  Verifications (backend) ${s.totalVerifications}`);
      console.log(`  Successful             ${s.successfulVerifications}`);
      console.log(`  Failed                 ${s.failedVerifications}`);
      for (const [code, n] of Object.entries(s.failuresByCode)) console.log(`    ${code.padEnd(22)} ${n}`);
      console.log(`  Server sessions        ${s.sessions.total} (${s.sessions.open} open)`);
      console.log(`  Requests sent (Roblox) ${s.sessions.reportedRequests}`);
      console.log(`  Backend errors (Roblox) ${s.sessions.reportedBackendErrors}`);
      break;
    }
    default:
      console.log(HELP);
      fail(`Unknown command "${command}"`);
  }
  db.close();
}

main();
