# Encryptix HTTP API reference

The Encryptix backend is a plain JSON-over-HTTP API. Every part of Encryptix (the verify page,
the admin page, the CLI, the optional Roblox server modules) and any future client talks to
the backend only through the endpoints below. Nothing on the client side holds license logic:
the backend alone decides whether a key is valid.

Base URL in development: `http://127.0.0.1:8787`. In production: your own public **HTTPS**
domain (see [RELEASES.md](RELEASES.md)).

## Conventions

- Request and response bodies are JSON (`Content-Type: application/json`), at most 8 KB.
- Unknown fields in a request body are rejected with `INVALID_REQUEST` (for example `placeId`).
- Experiences are identified by **UniverseId only**. PlaceIds are not accepted anywhere.
- Every response carries a `requestId` (also the `X-Request-Id` header and the log line).

```json
{ "ok": true,  "data": { ... }, "requestId": "..." }
{ "ok": false, "error": { "code": "KEY_EXPIRED", "message": "...", "field": "..." }, "requestId": "..." }
```

`field` is present for validation errors. `RATE_LIMITED` errors add `retryAfterSeconds` and a
`Retry-After` header. Dates are ISO-8601 strings in UTC.

## Access levels

| Level | Endpoints | Credential | Who may hold it |
| --- | --- | --- | --- |
| **Public** | `/health`, `/v1/health`, `/v1/version`, `/v1/games`, `/v1/games/:id`, `/v1/panel/*` | none | anyone, any client |
| **Server** | `/v1/licenses/*`, `/v1/tracking/*` | `Authorization: Bearer <API_KEY>` | trusted servers you run only |
| **Admin** | `/v1/admin/*` | `Authorization: Bearer <ADMIN_TOKEN>` | you (the admin page, scripts you run) |

Rules:

- `API_KEY` and `ADMIN_TOKEN` are secrets. They must **never** be placed in anything you hand
  to end users (a web page, a distributed script, an app). Anything shipped to users can be read.
- A client that end users run uses the **public** client endpoints (`/v1/panel/*`). They need
  no secret and return only what a key holder may see.
- `/v1/panel/*` returns `404` when `PANEL_ENABLED=false`; `/v1/admin/*` returns `404` when
  `ADMIN_TOKEN` is empty.
- All endpoints are rate limited per IP (`RATE_LIMIT_VERIFY_MAX` for verify calls,
  `RATE_LIMIT_GENERAL_MAX` for the rest, per `RATE_LIMIT_WINDOW_MS`).

## Public endpoints

### `GET /health` and `GET /v1/health`
`200 { status: "ok", environment, version, database: "ok", uptimeSeconds }` or
`503 SERVICE_UNAVAILABLE` when the database does not answer.

### `GET /v1/version?clientVersion=1.1.0`
`{ current, minimumSupported, status, changelog: [last 5 entries] }`. With `clientVersion`
also `client: { version, compatible, updateAvailable }`.

### `GET /v1/games`
`{ systemVersion, games: [{ name, universeId, enabled, minimumSupportedVersion }] }`.
Entries with UniverseId `0` (placeholders) are left out.

### `GET /v1/games/:universeId`
`{ name, universeId, enabled, systemVersion, minimumSupportedVersion, environment }` or
`404 NOT_FOUND`.

## Public client endpoints (licensing client interface)

These are the contract for any client that end users run: today the web KeyPanel
(`backend/public/index.html` + `app.js`), later any other compatible client. They need no
secret.

### `GET /v1/panel/config`
```json
{ "name": "Encryptix", "version": "1.1.0", "environment": "development", "status": "operational",
  "games": [{ "name": "My Game", "universeId": 1234567890 }] }
```
Only enabled, registered experiences are listed. `environment: "development"` means test mode.

### `POST /v1/panel/verify`
Request:
```json
{ "key": "ENX-DEV-XXXXX-XXXXX-XXXXX-XXXXX", "universeId": 1234567890 }
```
Success `200`:
```json
{ "valid": true, "keyType": "24h", "environment": "development",
  "expiresAt": "2026-12-06T12:00:00.000Z", "expiresInSeconds": 86399, "lifetime": false }
```
The first successful verification activates the key (its timer starts). Errors use the codes
in the table below (`INVALID_KEY`, `KEY_EXPIRED`, `KEY_REVOKED`, `WRONG_UNIVERSE`,
`GAME_DISABLED`, `RATE_LIMITED`, ...). The internal license id is not returned.

## Server endpoints (`API_KEY`)

### `POST /v1/licenses/verify`
```json
{ "key": "ENX-DEV-XXXXX-XXXXX-XXXXX-XXXXX", "universeId": 1234567890, "systemVersion": "1.1.0" }
```
Success: `{ licenseId, keyType, environment, activatedAt, expiresAt, expiresInSeconds, recheckAfterSeconds }`.
`expiresAt`/`expiresInSeconds` are `null` for lifetime keys. `OUTDATED_VERSION` when
`systemVersion` is below the system minimum or the game's `Version`.

### `GET /v1/licenses/:licenseId/status?universeId=&systemVersion=`
Re-checks a license by id (for periodic re-checks). Same success data and errors as verify.

### `POST /v1/tracking/sessions`
```json
{ "serverId": "...", "universeId": 123, "systemVersion": "1.1.0", "event": "start|heartbeat|end",
  "stats": { "verifyRequests": 0, "verifySuccess": 0, "verifyFailed": 0, "backendErrors": 0 } }
```
Stores per-server counters. No personal data.

## Admin endpoints (`ADMIN_TOKEN`)

| Method | Path | Body | Result |
| --- | --- | --- | --- |
| GET | `/v1/admin/context` | - | `{ environment, version, keyTypes, games }` (disabled games included) |
| GET | `/v1/admin/stats` | - | statistics, see below |
| GET | `/v1/admin/keys?all=1` | - | `{ keys: [...] }` without plaintext; `all=1` adds revoked keys |
| POST | `/v1/admin/keys` | `{ type, count?, universeId, note? }` | `201 { created: [{ id, key, ... }] }`: plaintext keys, **shown once** |
| POST | `/v1/admin/keys/:id/extend` | `{ days?, hours? }` | `{ id, addedHours, activatedAt, expiresAt, pendingExtraHours }` |
| POST | `/v1/admin/keys/:id/revoke` | `{ reason? }` | `{ id, status: "revoked", revokeReason }` |

- `type`: `1h`, `24h`, `7d` or `lifetime`. `count`: 1-50. `universeId` must be in `Games.lua`.
- Keys are created in the backend's environment (`ENX-DEV-` in development, `ENX-` in production).

### Extending keys

`days` and/or `hours` are whole numbers; the total must be 1 hour to 10 years.

- **Unused key** (timer not started): the time is stored and added when the key is first used.
  `expiresAt` stays `null`, `pendingExtraHours` shows the stored time.
- **Active key**: the expiry moves later by the given time.
- **Expired key**: extended from *now*, so the key works again immediately.
- Lifetime and revoked keys are refused (`INVALID_REQUEST`); unknown ids give `NOT_FOUND`.

### Statistics (`GET /v1/admin/stats`)

```json
{
  "environment": "development",
  "generatedAt": "2026-12-05T18:00:00.000Z",
  "totals": { "games": 1, "enabledGames": 1, "keys": 3, "activeKeys": 1, "unusedKeys": 2,
              "verifications": 2, "verificationsLast24h": 2, "failedLast24h": 1 },
  "games": [{
    "name": "My Game", "universeId": 1234567890, "enabled": true, "minimumSupportedVersion": "1.0.0",
    "keys": { "total": 3, "unused": 2, "active": 1, "expired": 0, "revoked": 0, "lifetime": 0 },
    "verifications": { "total": 2, "successful": 1, "failed": 1,
                       "failuresByCode": { "INVALID_KEY": 1 },
                       "last24h": { "total": 2, "successful": 1, "failed": 1 } },
    "sessions": { "total": 0, "open": 0, "reportedRequests": 0, "reportedBackendErrors": 0 }
  }]
}
```
Key counts cover the backend's current environment. Verifications count every attempt through
`/v1/panel/verify` and `/v1/licenses/verify` (so failed attempts are tracked per experience).

## Error codes

| Code | HTTP | Meaning |
| --- | --- | --- |
| `INVALID_REQUEST` | 400 | Missing/wrong/unknown fields, bad JSON, refused operation (e.g. extending a lifetime key) |
| `UNAUTHORIZED` | 401 | Missing or wrong `API_KEY` / `ADMIN_TOKEN` |
| `NOT_FOUND` | 404 | Unknown route, experience, license or key; admin/panel switched off |
| `PAYLOAD_TOO_LARGE` | 413 | Body over 8 KB |
| `INVALID_KEY` | 403 | Key does not exist |
| `KEY_EXPIRED` | 403 | Key expired |
| `KEY_REVOKED` | 403 | Key revoked |
| `DEV_KEY_IN_PRODUCTION` | 403 | Development key used on a production backend |
| `ENVIRONMENT_MISMATCH` | 403 | Key belongs to another environment |
| `WRONG_UNIVERSE` | 403 | Experience not registered, or key bound to another UniverseId |
| `GAME_DISABLED` | 403 | `Enabled = false` in `Games.lua` |
| `OUTDATED_VERSION` | 426 | Version below the system minimum or the game's `Version` |
| `RATE_LIMITED` | 429 | Too many requests; wait `retryAfterSeconds` |
| `SERVICE_UNAVAILABLE` | 503 | Database not available. Never treated as success |
| `INTERNAL_ERROR` | 500 | Unexpected error (details only in the server log) |

## Client integration requirements

What any licensing client must do to use this backend, independent of where it runs:

1. **Make HTTPS requests** with a JSON body and read the JSON response. In production the
   backend must be reachable over public HTTPS; `127.0.0.1` only works on your own machine.
2. **Use only the public client endpoints** (`GET /v1/panel/config`, `POST /v1/panel/verify`).
   Never embed `API_KEY` or `ADMIN_TOKEN` in a client that users receive.
3. **Send the UniverseId** of the experience the key is for (from `/v1/panel/config`), never a
   PlaceId.
4. **Normalize input** before sending: trim, uppercase. The backend also accepts lowercase and
   spaces, and checks the format itself.
5. **Show every outcome**, not only success: map each error `code` to a message, honor
   `RATE_LIMITED` (`retryAfterSeconds`), and treat network errors and `SERVICE_UNAVAILABLE` as
   "not verified". Never show success without a `200` with `valid: true`.
6. **Show the version and test mode** from `/v1/panel/config` (`version`, `environment`).
7. **Know the limit of client-side checks**: a client only *displays* the backend's answer.
   Whoever controls the device a client runs on can change what it does. Anything that must
   really be protected has to be enforced by a server you control, using the server endpoints.

The web KeyPanel (`backend/public/app.js`) is the reference implementation of these rules.
