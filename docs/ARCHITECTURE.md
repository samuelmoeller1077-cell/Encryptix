# Architecture

## Parts

```
roblox/src/client/        KeyPanel UI + controller (shows things, decides nothing)
roblox/src/shared/        Constants (version, remote names, key format), Messages (player texts)
roblox/src/server/        Config, GameGuard, Secrets, BackendClient, ServerStatus,
                          LicenseService, Authorization, Tracking, init.server.lua
backend/src/              HTTP API, license logic, key storage, tracking, versioning, logging
backend/public/           Standalone web KeyPanel (browser UI served by the backend)
roblox/src/server/Games.lua  Game registry: UniverseId, name, enabled, minimum version per game
                          (required by the Roblox server, read as plain data by the backend)
config/system.json        System version, minimum supported version, status
```

## Three layers: website, backend, licensing client interface

Encryptix is split into three layers that only talk over the documented HTTP API
([API.md](API.md)). No layer imports code from another, so each can be replaced on its own.

| Layer | Where | Uses | Holds secrets? |
| --- | --- | --- | --- |
| **Backend** (licensing core) | `backend/src/` | SQLite, `Games.lua`, `system.json` | yes: `API_KEY`, `KEY_HASH_SECRET`, `ADMIN_TOKEN` (in `.env`, never committed) |
| **Website** (admin) | `backend/public/admin.*` (page `/admin`) | `/v1/admin/*` with the admin token the operator types in | no, the token lives only in the tab's session |
| **Licensing client interface** | `backend/public/index.html`, `app.js`, `styles.css` (page `/`) | public `/v1/panel/*` only | no |

Inside the backend the parts are modules with one job each:

```
backend/src/http/        transport: routing, JSON, auth checks, rate limits, static files
backend/src/app.ts       route table: maps endpoints to the modules below (no business rules)
backend/src/license/     LicenseService: the verification order (one place, used by every endpoint)
backend/src/keys/        key format, hashing, KeyRepository (create, find, activate, extend, revoke, counts)
backend/src/tracking/    verification events, server sessions, statistics
backend/src/config/      env, Games.lua data parser, system.json, hot reload
backend/src/version/     versions, changelog
backend/src/cli/         setup and key CLI (same repositories, no HTTP)
```

Rules that keep it modular:

- Every verification, from any endpoint or client, goes through `LicenseService`, so all
  clients get the same rules, error codes and tracking.
- A new client (another web page, an app, a server integration) needs **no backend change**:
  it uses the public client endpoints, or the server endpoints if it is a trusted server.
  Its requirements are listed in [API.md](API.md#client-integration-requirements).
- The website and the CLI share the repositories, so a key created in one is visible in the other.
- The two web pages are static files. They can be moved to any static host or CDN; they only
  need the backend's URL (same origin today).

### Client runtimes

The client interface is defined by the HTTP contract, not by one program. What a client can
do depends on where it runs:

- **Runs anywhere with HTTPS:** key input, calling `/v1/panel/verify`, showing loading,
  success, error, expiry and version. The bundled web KeyPanel does exactly this in a browser.
- **Depends on the host runtime:** *where* the UI is drawn and *what* a successful check
  unlocks. A web page can only draw inside the browser; it cannot show anything inside Roblox
  or another program. A UI inside a host program has to be built with that host's own UI and
  HTTP facilities, and only within what that host officially allows.
- **Never on a client:** the decision itself and any secret. The backend decides; a client
  displays the answer.

### Why the client decides nothing

Anything on the client can be changed by an exploiter. The client only sends a string to
the server. The server validates it, asks the backend with a secret API key the client never
sees, and stores the result in `Authorization`. Game code checks `Authorization` on the server.

## A verification, step by step

1. **Server startup** (`ServerStatus`): `GameGuard` checks that `game.GameId` is listed in
   `Games.lua` and that the entry is enabled and allows this version. Then `GET /v1/games/:universeId` and `GET /v1/version` confirm that the
   backend knows the experience, that it is enabled and that this server's version is
   supported. Result: `ready`, `blocked` (with a code) or `unavailable` (retried every 30 s).
2. **Player opens the panel**: the client calls `GetPanelInfo` (game name, version, TEST
   MODE, server status, current state).
3. **Player submits a key**: client checks the format and sends it with `SubmitKey`.
4. **Server checks** (`LicenseService.submit`), in this order: already authorized, already
   verifying, failure lockout, submit cooldown, key format, server blocked.
5. **Backend request**: `POST /v1/licenses/verify` with `key`, `universeId`, `systemVersion`
   and `Authorization: Bearer <API key>`.
6. **Backend checks** (`licenseService.ts`), in this order:
   1. experience registered (`WRONG_UNIVERSE`), enabled (`GAME_DISABLED`)
   2. system version supported: at least `minimumSupportedVersion` and at least the game's
      `Version` from Games.lua (`OUTDATED_VERSION`)
   3. key exists (`INVALID_KEY`, also for malformed keys)
   4. revoked (`KEY_REVOKED`)
   5. environment: development keys are refused in production (`DEV_KEY_IN_PRODUCTION`),
      other mismatches `ENVIRONMENT_MISMATCH`
   6. key bound to a different UniverseId (`WRONG_UNIVERSE`)
   7. expired (`KEY_EXPIRED`)
   8. first use: timed keys are activated now (their timer starts here, atomically)
7. **Result**: `Authorization` is set to `authorized` (or `denied` with the code), the client
   gets a safe result and shows success or the error message.
8. **Re-check**: before `recheckAfterSeconds` (at most 15 min, never past expiry) the server
   calls `GET /v1/licenses/:licenseId/status`. Expired or revoked keys end access and the
   panel reappears. If the backend is down, access continues until the local expiry time.

## Security model

| Threat | Protection |
| --- | --- |
| Client fakes authorization | Only the server sets state; game code checks on the server |
| API key leaks to clients | Key lives in the Roblox secret store (or ServerStorage in Studio only) |
| Database leak exposes keys | Keys stored as HMAC-SHA256 hashes with a server-side secret; plaintext shown once |
| Key guessing | Large key space (20 random symbols), per-player cooldown and lockout, backend rate limit per IP |
| Key shared to other games | Key can be bound to one UniverseId; unregistered UniverseIds are refused |
| Dev keys in production | Refused when `ENCRYPTIX_ENV=production`; CLI refuses to run outside development |
| Fake success on errors | Backend errors return error codes (`SERVICE_UNAVAILABLE`, `INTERNAL_ERROR`), never success |
| Remote code execution | Version checks only report; nothing is downloaded or executed |
| Personal data | Tracking stores counters per UniverseId/server only, no user IDs or names |

## Game registry (Games.lua)

One Lua file lists every supported experience. The Roblox server `require`s it; the backend
reads the same file with a small data parser (`backend/src/config/luaTable.ts`) that accepts
only strings, numbers, booleans and tables and **never executes** anything. Both sides check:
UniverseId is a whole number and unique, `PlaceId` is refused, unknown fields are refused,
`Version` looks like `1.2.3`. `0` is the placeholder and never matches. The backend reloads
the file when it changes and keeps the last valid version if the new one is broken.

The registry is kept apart from the database: it is configuration under version control,
the database holds keys and tracking.

## Database (SQLite)

- `license_keys`: hash, preview (`ENX-DEV-ABCD…WXYZ`), type, environment, optional UniverseId,
  status, source (`cli`, later `website`/`discord`), note, timestamps, revoke reason.
- `verification_events`: time, UniverseId, result code (no key, no player).
- `game_sessions`: per server: start, last heartbeat, counters.

Migrations are versioned in `backend/src/db/database.ts`.

## Ready for V2

The `source` column, the reusable `KeyRepository` and the shared `licenseService` are where a
website or Discord bot would plug in later. Nothing for them is implemented in V1.
