# Changelog

All notable changes to Encryptix are documented here.
Format: `## [version] - YYYY-MM-DD`, newest first. The backend reads this file
and returns the latest entries from `GET /v1/version`.

## [1.0.0] - 2026-12-05

- First version of the Encryptix license system (V1)
- Backend API (TypeScript, Node.js built-ins only): health, key verification, license status, game configuration, version information, session tracking
- Development key CLI: generate 1h / 24h / 7d / lifetime keys, list, status, revoke, stats
- Keys stored as HMAC-SHA256 hashes in SQLite; development keys never work in production
- Game identification by Roblox UniverseId only (game.GameId)
- Roblox server modules: license service, reusable authorization module, backend client, tracking, version check
- Roblox KeyPanel UI (blue theme, draggable, responsive, all verification states)
- Automated backend tests and a Roblox testing checklist
