# Backend

TypeScript on Node.js 23.6+ with no npm dependencies. Node runs the `.ts` files directly
(type stripping), stores data in SQLite (`node:sqlite`) and tests with `node:test`.

## Install

1. Install Node.js 23.6 or newer (check with `node --version`).
2. In a terminal:

```powershell
cd backend
npm run setup
```

`setup` copies `.env.example` to `.env` and fills `API_KEY` and `KEY_HASH_SECRET` with random
values. It never overwrites an existing `.env`. `npm install` is not needed.

## Configuration (`backend/.env`)

| Variable | Meaning | Default |
| --- | --- | --- |
| `ENCRYPTIX_ENV` | `development` or `production`. Dev keys only work in development | `development` |
| `HOST` / `PORT` | Listen address | `127.0.0.1` / `8787` |
| `API_KEY` | Bearer token the Roblox server sends. 32+ characters | random |
| `KEY_HASH_SECRET` | Secret for hashing keys. Changing it makes all keys invalid | random |
| `DATABASE_PATH` | SQLite file | `./data/encryptix.db` |
| `LOG_FILE` / `LOG_LEVEL` | JSON-lines log file, `debug`/`info`/`warn`/`error` | `./logs/backend.log` / `info` |
| `SYSTEM_CONFIG_PATH` | System version file | `../config/system.json` |
| `GAMES_REGISTRY_PATH` | Game registry | `../roblox/src/server/Games.lua` |
| `CHANGELOG_PATH` | Changelog for version info | `../CHANGELOG.md` |
| `RATE_LIMIT_WINDOW_MS` | Rate limit window | `60000` |
| `RATE_LIMIT_VERIFY_MAX` / `RATE_LIMIT_GENERAL_MAX` | Requests per window per IP | `30` / `120` |
| `TRUST_PROXY` | `true` only behind a reverse proxy/tunnel (uses `X-Forwarded-For`) | `false` |
| `PANEL_ENABLED` | Serve the public verify panel and its `/v1/panel/*` endpoints | `true` |
| `ADMIN_TOKEN` | Password for the admin page (`/admin`) and `/v1/admin/*`. Empty = admin off | set by setup |

The server refuses to start if a secret is missing, shorter than 32 characters, still the
placeholder, or if both secrets are equal.

`config/system.json` and `Games.lua` are re-read automatically when they change (no restart needed).
If the new file is invalid, the last valid version stays active and an error is logged.

## Start / stop

```powershell
npm start        # normal
npm run dev      # restarts on code changes
```

Stop with `Ctrl+C`; the server finishes open requests and closes the database. If port 8787
is in use, the server says so and exits; change `PORT` or stop the other program.

Check that it runs: open `http://127.0.0.1:8787/v1/health` in a browser. The web KeyPanel is at
`http://127.0.0.1:8787/` (unless `PANEL_ENABLED=false`).

## Response format

Every response is JSON with a `requestId` (also in the `X-Request-Id` header and the log):

```json
{ "ok": true, "data": { ... }, "requestId": "..." }
{ "ok": false, "error": { "code": "KEY_EXPIRED", "message": "..." }, "requestId": "..." }
```

## Endpoints

Complete reference with examples, access levels and client requirements: [API.md](API.md).
Endpoints marked *auth* need `Authorization: Bearer <API_KEY>`.

### `GET /v1/health`
`200 { status: "ok", environment, version, uptimeSeconds }`, or `503 SERVICE_UNAVAILABLE`
if the database does not answer.

### `GET /v1/version?clientVersion=1.0.0`
Current and minimum version, last changelog entries; with `clientVersion` also
`compatible` and `updateAvailable`.

### `GET /health`
Same answer as `/v1/health`; short path for uptime monitors and load balancers.

### `GET /v1/games`
All registered experiences from `Games.lua` (placeholders with UniverseId 0 are left out):
`{ systemVersion, games: [{ name, universeId, enabled, minimumSupportedVersion }] }`.

### `GET /v1/games/:universeId`
`{ name, universeId, enabled, systemVersion, minimumSupportedVersion, environment }` or `404 NOT_FOUND`.
`minimumSupportedVersion` is the minimum for this experience (system minimum or the game's `Version`).

### `POST /v1/licenses/verify` *auth*
Body (no other fields allowed, so for example `placeId` is rejected):
```json
{ "key": "ENX-DEV-XXXXX-XXXXX-XXXXX-XXXXX", "universeId": 123456789, "systemVersion": "1.1.0" }
```
Success: `{ licenseId, keyType, environment, activatedAt, expiresAt, expiresInSeconds, recheckAfterSeconds }`
(`expiresAt`/`expiresInSeconds` are `null` for lifetime keys). The key itself is never returned.

### `GET /v1/licenses/:licenseId/status?universeId=&systemVersion=` *auth*
Re-checks a license by its id. Same success data and error codes as verify.

### `POST /v1/tracking/sessions` *auth*
```json
{ "serverId": "...", "universeId": 123, "systemVersion": "1.1.0", "event": "start|heartbeat|end",
  "stats": { "verifyRequests": 0, "verifySuccess": 0, "verifyFailed": 0, "backendErrors": 0 } }
```

### Web panel (public, only when `PANEL_ENABLED=true`)

These power the standalone browser KeyPanel and need **no** API key, so the key never has to
live in a browser. They are rate limited like the other endpoints. See [PANEL.md](PANEL.md).

#### `GET /v1/panel/config`
`{ name, version, environment, status, games: [{ name, universeId }] }` - only enabled,
registered experiences. Used to fill the panel's dropdown and the TEST MODE badge.

#### `POST /v1/panel/verify`
Body `{ key, universeId }` (system version is taken from the config). On success:
`{ valid: true, keyType, environment, expiresAt, expiresInSeconds, lifetime }`. The internal
`licenseId` is **not** returned. Errors use the same codes as `/v1/licenses/verify`.

### Admin key management (protected by `ADMIN_TOKEN`)

The key-generation web page (`/admin`) uses these. They need `Authorization: Bearer <ADMIN_TOKEN>`
and return `404` when `ADMIN_TOKEN` is not set. Anyone with the token can create keys, so serve
them only over HTTPS when public. See [PANEL.md](PANEL.md#admin-page).

| Method | Path | Purpose |
| --- | --- | --- |
| GET | `/v1/admin/context` | environment, version, key types, all registered games |
| GET | `/v1/admin/keys?all=1` | list keys (no plaintext); `all=1` includes revoked |
| POST | `/v1/admin/keys` | create keys: `{ type, count?, universeId, note? }` -> plaintext keys, **once** |
| POST | `/v1/admin/keys/:id/extend` | extend a key: `{ days?, hours? }` (1 hour to 10 years) |
| POST | `/v1/admin/keys/:id/revoke` | revoke a key: `{ reason? }` |
| GET | `/v1/admin/stats` | key states and verification statistics per experience |

The full reference with request/response examples is [API.md](API.md).

## Error codes

| Code | HTTP | Meaning |
| --- | --- | --- |
| `INVALID_REQUEST` | 400 | Missing/wrong fields, unknown fields, bad JSON |
| `UNAUTHORIZED` | 401 | Missing or wrong API key |
| `NOT_FOUND` | 404 | Unknown route, experience or license |
| `PAYLOAD_TOO_LARGE` | 413 | Body over 8 KB |
| `INVALID_KEY` | 403 | Key does not exist |
| `KEY_EXPIRED` | 403 | Key expired |
| `KEY_REVOKED` | 403 | Key revoked |
| `DEV_KEY_IN_PRODUCTION` | 403 | Development key used on a production backend |
| `ENVIRONMENT_MISMATCH` | 403 | Key belongs to another environment |
| `WRONG_UNIVERSE` | 403 | Experience not registered, or key bound to another UniverseId |
| `GAME_DISABLED` | 403 | `Enabled = false` in `Games.lua` |
| `OUTDATED_VERSION` | 426 | Roblox server version below `minimumSupportedVersion` or below the game's `Version` |
| `RATE_LIMITED` | 429 | Too many requests; `retryAfterSeconds` + `Retry-After` header |
| `SERVICE_UNAVAILABLE` | 503 | Database not available |
| `INTERNAL_ERROR` | 500 | Unexpected error (details only in the log) |

## Logs

One JSON object per line in the console and in `LOG_FILE`: time, level, request id, method,
path, status, duration, error code. Fields named like secrets and anything that looks like a
license key are replaced with `[redacted]`.

## Making it reachable from Roblox

- **Studio**: see [ROBLOX.md](ROBLOX.md#studio-and-localhost). Whether `http://localhost` works
  depends on Studio; if not, use a tunnel (for example Cloudflare Tunnel or ngrok) with HTTPS.
- **Live servers** run in Roblox data centers and cannot reach your PC's localhost. You need a
  host with public HTTPS (a VPS or platform with persistent disk for SQLite) and
  `ENCRYPTIX_ENV=production`, `HOST=0.0.0.0` (or behind a reverse proxy with `TRUST_PROXY=true`).
  See the production checklist in [RELEASES.md](RELEASES.md).
