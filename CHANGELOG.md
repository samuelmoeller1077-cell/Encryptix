# Changelog

All notable changes to Encryptix are documented here.
Format: `## [version] - YYYY-MM-DD`, newest first. The backend reads this file
and returns the latest entries from `GET /v1/version`.

## [1.1.0] - 2026-12-05

- Game registry `roblox/src/server/Games.lua`: the single list of supported experiences (Name, UniverseId, Enabled, Version). Used by the Roblox server and read as plain data by the backend (never executed). Duplicate UniverseIds, PlaceId fields and unknown fields are refused.
- Per-game `Version`: an experience can require a newer Encryptix version than the system minimum.
- `config/games.json` replaced by `config/system.json` (system version only); games moved to Games.lua. New backend settings `SYSTEM_CONFIG_PATH` and `GAMES_REGISTRY_PATH` (defaults work without changes).
- Tracking counts verification requests per server (`verifyRequests`); 1.0.0 servers stay compatible.
- Key CLI: default UniverseId is the first registered one that is not 0.
- Standalone web KeyPanel (`backend/public/`), served by the backend at `/`: a browser page to
  verify keys without Roblox, with a game picker, TEST MODE badge and expiry display.
- Public, rate-limited endpoints `GET /v1/panel/config` and `POST /v1/panel/verify` (no API key,
  no internal licenseId exposed). Turn them off with `PANEL_ENABLED=false`.
- Admin key-management web page (`/admin`): create, list and revoke keys in the browser,
  protected by `ADMIN_TOKEN`. New endpoints `GET /v1/admin/context`, `GET /v1/admin/keys`,
  `POST /v1/admin/keys`, `POST /v1/admin/keys/:id/revoke` (404 when `ADMIN_TOKEN` is unset).
- `npm run setup` now also generates a random `ADMIN_TOKEN`.
- `GET /v1/games` lists all registered experiences with their minimum version; `GET /health` alias for monitors.
- Key extensions: `POST /v1/admin/keys/:id/extend` and `npm run keys -- extend <id> --days N --hours N`. Unused keys get the time when first used; active keys move their expiry; expired keys are extended from now. Lifetime and revoked keys are refused.
- Admin statistics `GET /v1/admin/stats`: per experience key states (unused, active, expired, revoked), verifications total and last 24 hours, failures by code, reported sessions.
- Admin page: overview tiles, experiences table from Games.lua with per-game statistics, Games.lua entry helper, Extend button and pending extension shown in the key list.
- API reference `docs/API.md` with access levels, every endpoint, error codes and client integration requirements.

## [1.0.0] - 2026-12-05

- First version of the Encryptix license system (V1)
- Backend API (TypeScript, Node.js built-ins only): health, key verification, license status, game configuration, version information, session tracking
- Development key CLI: generate 1h / 24h / 7d / lifetime keys, list, status, revoke, stats
- Keys stored as HMAC-SHA256 hashes in SQLite; development keys never work in production
- Game identification by Roblox UniverseId only (game.GameId)
- Roblox server modules: license service, reusable authorization module, backend client, tracking, version check
- Roblox KeyPanel UI (blue theme, draggable, responsive, all verification states)
- Automated backend tests and a Roblox testing checklist
