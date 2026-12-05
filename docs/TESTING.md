# Testing

## Automated backend tests

```powershell
cd backend
npm test
```

The tests start the real HTTP server on a random port with an in-memory database and a
controllable clock, so nothing touches your `data/` folder. They cover:

| # | Case | Expected |
| --- | --- | --- |
| 1 | Valid development key | accepted, activated, expiry returned |
| 2 | Invalid key | `INVALID_KEY` |
| 3 | Expired key (created expired, and after its duration) | `KEY_EXPIRED` |
| 4 | Revoked key (verify and status re-check) | `KEY_REVOKED` |
| 5 | Development key on a production backend | `DEV_KEY_IN_PRODUCTION` |
| 6 | Key bound to another UniverseId / unregistered UniverseId | `WRONG_UNIVERSE` |
| 7 | Database unavailable | `SERVICE_UNAVAILABLE`, no success |
| 8 | Too many requests | `RATE_LIMITED` + `Retry-After` |
| 9 | Invalid requests (missing fields, wrong types, extra fields such as `placeId`, bad JSON) | `INVALID_REQUEST` |
| 10 | Simultaneous verifications of one key | all succeed, activated exactly once |
| 11 | Disabled experience | `GAME_DISABLED` |
| 12 | Outdated system version | `OUTDATED_VERSION` |

| 12b | Game with its own `Version` higher than the system minimum | `OUTDATED_VERSION` for that game only |

Plus: Games.lua parser (documented format, comments, rejects function calls/operators/variables,
duplicate keys), registry rules (duplicate UniverseId, PlaceId refused, unknown fields, disabled
games, versions), the repository's real `Games.lua`/`system.json` being valid and matching
`Constants.lua`, the web panel (`/v1/panel/config` and `/v1/panel/verify` without an API key,
hidden disabled games, static page served, path traversal refused, panel can be disabled),
the admin API (`/v1/admin/*`: token required, generate/list/revoke, generated keys verify,
bad input and unregistered universes refused, 404 when ADMIN_TOKEN is unset; extending unused,
active and expired keys, lifetime/revoked/unknown keys and bad durations refused; statistics
per experience),
wrong/missing API key, status endpoint, health, game config, version info, tracking,
and unit tests for key format, hashing, semver, changelog parsing, config validation and
log redaction.

Optional type check (needs TypeScript installed): `npx -p typescript tsc --noEmit -p backend`.

## Roblox Studio checklist

Preparation: backend running (`npm start`), UniverseId set in `Games.lua`,
HTTP allowed, `EncryptixLocalSecrets` in ServerStorage, a few keys generated:

```powershell
npm run keys -- generate --type 1h
npm run keys -- generate --type lifetime
npm run keys -- generate --type 24h --expired
npm run keys -- generate --type 7d --universe 1
```

Press **Play** and tick each item.

**Startup**
- [ ] Output shows `[Encryptix] v1.0.0 server started (UniverseId ...)` with your id
- [ ] Panel appears centered, blue, with TEST MODE badge and `v1.0.0 development`
- [ ] No red errors in Output

**Panel**
- [ ] Panel can be dragged by the header and stays on screen
- [ ] In the Device emulator (phone) the panel scales down and stays usable
- [ ] Input field highlights when focused; Enter submits

**Keys**
- [ ] Empty / `abc` -> "invalid format" message, no request in backend log
- [ ] Unknown well-formed key -> "This key is not valid"
- [ ] 1h key in lowercase with spaces -> accepted, shows "1-hour license verified. Expires in 59m", panel closes
- [ ] Lifetime key (new Play session) -> "never expires"
- [ ] Expired key -> "This key has expired"
- [ ] Key bound to universe 1 -> wrong experience message
- [ ] Revoke the active key with the CLI while playing -> within 15 min the panel returns with "revoked"
- [ ] Clicking Verify repeatedly while loading sends only one request
- [ ] 5 wrong keys within a minute -> "Try again in Ns" countdown, button locked

**Server problems**
- [ ] Stop the backend, submit a key -> "license server not reachable" warning, retry possible
- [ ] Wrong `ApiKey` in EncryptixLocalSecrets -> panel locked, Output shows `UNAUTHORIZED`
- [ ] Remove EncryptixLocalSecrets -> panel locked, Output shows `CONFIG_ERROR`
- [ ] `Enabled = false` in Games.lua (in Studio and in the repo file the backend reads), new Play -> locked "disabled"
- [ ] `minimumSupportedVersion` `"2.0.0"`, new Play -> locked "outdated"
- [ ] UniverseId in Games.lua changed to 0 -> locked "not registered"
- [ ] Game `Version = "9.0.0"` in Games.lua -> backend refuses the file (higher than the system version) and keeps the old one; Studio copy -> locked "outdated"
- [ ] Same UniverseId twice in Games.lua -> Output shows "Games.lua is invalid", panel locked
- [ ] HTTP Requests off -> panel locked, Output shows `HTTP_DISABLED`

**Authorization**
- [ ] A test script using `Authorization.waitForAuthorization` continues only after verifying
- [ ] A guarded RemoteEvent ignores calls before verifying, works after
- [ ] After respawn (reset character) the panel does not reappear

**Tracking**
- [ ] `npm run keys -- stats` shows the verification counts and "Requests sent (Roblox)" of the session (after the server stops or a 5-min heartbeat)

## Admin key-management page (browser)

Backend running with an `ADMIN_TOKEN` in `.env`, at least one experience in `Games.lua`.

- [ ] Open `http://127.0.0.1:8787/admin` -> only the sign-in box shows
- [ ] Wrong token -> "Wrong admin token", no access
- [ ] Correct token -> dashboard with TEST MODE, create form and key list
- [ ] Generate 2x 24h keys -> both shown once with Copy, warning "shown only once"
- [ ] A generated key verifies on `/` (the public panel)
- [ ] "show revoked" lists revoked keys; Revoke on an active key moves it to revoked
- [ ] Overview shows experiences, keys and verifications; Refresh updates after a verify on `/`
- [ ] Experiences table lists every Games.lua entry (disabled ones marked), with key counts
- [ ] "Add an experience" helper shows a Games.lua entry with the typed name and UniverseId
- [ ] Extend an unused key by 3 days -> Expires shows "on first use (+3d)"
- [ ] Extend an active key by 2 days -> expiry moves 2 days later
- [ ] Lifetime keys have no Extend button
- [ ] Sign out -> back to the sign-in box; reopening the page stays signed out
- [ ] `ADMIN_TOKEN` empty in `.env`, restart -> `/admin` sign-in fails with "admin is disabled"

## Web KeyPanel (browser, no Roblox)

Backend running, at least one enabled experience in `Games.lua`, a key generated.

- [ ] Open `http://127.0.0.1:8787/` -> blue panel, TEST MODE badge, version shown
- [ ] The experience dropdown lists your enabled games (disabled ones are missing)
- [ ] Empty / short key -> "invalid format", no request sent
- [ ] Valid key -> green "Verified" with key type and expiry (or "never expires")
- [ ] Unknown key -> "This key is not valid"
- [ ] Revoked key -> "revoked" message
- [ ] Stop the backend, submit -> "Cannot reach the backend" warning
- [ ] `PANEL_ENABLED=false`, restart -> `/` and `/v1/panel/*` return 404

Reset everything afterwards (`enabled: true`, minimum `1.0.0`, correct UniverseId).
