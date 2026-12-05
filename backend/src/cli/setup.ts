// npm run setup: creates backend/.env from .env.example with fresh random secrets.
// Never overwrites an existing .env.

import { randomBytes } from "node:crypto";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { BACKEND_DIR } from "../bootstrap.ts";

const target = resolve(BACKEND_DIR, ".env");
const example = resolve(BACKEND_DIR, ".env.example");

if (existsSync(target)) {
  console.log(".env already exists - nothing changed. Delete it first if you want new secrets.");
  process.exit(0);
}

const secret = () => randomBytes(32).toString("base64url");
const content = readFileSync(example, "utf8")
  .replace(/^API_KEY=.*$/m, `API_KEY=${secret()}`)
  .replace(/^KEY_HASH_SECRET=.*$/m, `KEY_HASH_SECRET=${secret()}`)
  .replace(/^ADMIN_TOKEN=.*$/m, `ADMIN_TOKEN=${secret()}`);
writeFileSync(target, content, { mode: 0o600 });

console.log("Created backend/.env with new random secrets.");
console.log("The key-management page is at /admin - the ADMIN_TOKEN in .env is its password.");
