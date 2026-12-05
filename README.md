# Encryptix

Encryptix V1 is a license and access-control system for **your own Roblox experience**.
Players enter a license key in an in-game KeyPanel; the Roblox **server** checks the key
with the Encryptix backend; game systems ask the `Authorization` module whether a player
is allowed in.

Experiences are identified only by their **UniverseId** (`game.GameId`). PlaceIds are not
used anywhere in identification or verification.

```
Player ── KeyPanel (client) ──remote──▶ Roblox server ──HTTPS──▶ Encryptix backend ──▶ SQLite
                                        Authorization module ◀── result
```

## What is in this repository

| Folder | Content |
| --- | --- |
| `backend/` | TypeScript API (Node.js 23.6+, no npm dependencies), key CLI, tests |
| `backend/public/` | Standalone web KeyPanel (browser UI, no Roblox needed) |
| `roblox/` | Roblox server modules, the KeyPanel UI, shared constants (Rojo layout) |
| `roblox/src/server/Games.lua` | **Game registry**: the one list of supported experiences (UniverseId), read by Roblox and the backend |
| `config/system.json` | System version, minimum supported version, status |
| `docs/` | Detailed guides, see below |
| `CHANGELOG.md` | Version history; the backend reads it for version information |
| `Encryptix.lua`, `Library.lua`, `Loader.lua` | Older standalone client script (unchanged, separate from V1) |

## Quick start (development)

```powershell
cd backend
npm run setup        # creates backend/.env with random secrets (never committed)
npm test             # runs the automated test suite
npm run keys -- generate --type 24h --universe <YourUniverseId>
npm start            # API + web panel at http://127.0.0.1:8787/
```

Register your experience in `roblox/src/server/Games.lua` (UniverseId only), then open
`http://127.0.0.1:8787/` and verify a key in the browser: [docs/PANEL.md](docs/PANEL.md).
Using it *inside* a Roblox experience is optional and needs server scripts in a game you own
([docs/ROBLOX.md](docs/ROBLOX.md)); the backend, keys and web panel work without that.

## Documentation

1. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the parts work together, verification order, security model
2. [docs/BACKEND.md](docs/BACKEND.md): install, configure, start/stop, every endpoint and error code
3. [docs/KEYS.md](docs/KEYS.md): development key CLI (generate, list, status, revoke, stats)
4. [docs/PANEL.md](docs/PANEL.md): the standalone web KeyPanel (verify keys in a browser)
5. [docs/ROBLOX.md](docs/ROBLOX.md): *(optional)* use it inside your own Roblox experience
6. [docs/TESTING.md](docs/TESTING.md): automated tests and the Roblox Studio checklist
7. [docs/RELEASES.md](docs/RELEASES.md): GitHub workflow, versioning, release and production checklist

## Requirements

- Node.js 23.6 or newer (uses built-in TypeScript type stripping, `node:sqlite`, `node:test`)
- Roblox Studio; Rojo is optional
- For live servers: the backend must be reachable over public HTTPS (see docs/BACKEND.md)

## Status

V1 is a development release. The backend and its tests run and pass. The Roblox code has
not been run by the author of this version; test it with [docs/TESTING.md](docs/TESTING.md)
before use. Out of scope for V1: website, Discord bot, payments, key-reward/ad services.

## Security

Never commit `.env`, database files, API keys or real keys. `.gitignore` covers the defaults.
If a secret was committed by accident, rotate it: deleting the file is not enough, because
it stays in Git history.
