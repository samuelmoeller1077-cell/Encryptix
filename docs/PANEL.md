# Web KeyPanel (standalone, no Roblox)

Encryptix ships a self-contained web page where anyone can enter a license key and have your
backend verify it. It runs in a normal browser, needs no Roblox, and is served by the backend
itself from `backend/public/`.

```
Browser (backend/public) ──POST /v1/panel/verify──▶ your backend ──▶ SQLite
                         ◀── valid / error ────────
```

## What it does

- Lists your registered experiences from `Games.lua` (a dropdown; UniverseId only).
- Takes a license key, verifies it against the selected experience, and shows the result:
  key type, whether it is lifetime, and when it expires.
- Shows the system version and a **TEST MODE** badge while the backend runs in development.
- Blue Encryptix design, loading state, status line, friendly error messages, retry countdown
  when the backend rate-limits.

## What it does NOT do

It only **shows** whether a key is valid. It does not and cannot enforce access inside a Roblox
game: a web page has no control over what happens in your experience. Enforcing access inside a
game needs server code in a game you own (that part is optional, see [ROBLOX.md](ROBLOX.md)).
The panel is useful as the public "enter your key" page, for testing keys, and as the base for
a later website or admin dashboard.

## Use it

1. Register at least one experience in `roblox/src/server/Games.lua` with a real UniverseId
   and `Enabled = true` (a `UniverseId = 0` placeholder is hidden from the panel).
2. Start the backend: `npm start` in `backend/`.
3. Open `http://127.0.0.1:8787/` in a browser.
4. Pick the experience, paste a key (make one with `npm run keys -- generate --type 24h`), and
   press **Verify key**.

## Security

- The panel uses `GET /v1/panel/config` and `POST /v1/panel/verify`. These are **public** (no
  API key), so the secret API key never has to sit in a browser. The machine-to-machine
  endpoint `POST /v1/licenses/verify` still requires the API key.
- Verifying is rate limited per IP (`RATE_LIMIT_VERIFY_MAX`). Keys are long and random, so
  guessing through the panel is impractical, but keep the limit sensible in production.
- The response never includes the internal `licenseId`, only what a key holder may see.
- Turn the panel (and both public endpoints) off with `PANEL_ENABLED=false` if you want a
  machine-only backend.

## Make it reachable for others

By default the backend listens on `127.0.0.1` (your machine only). To let other people open the
panel, host the backend on a server with public **HTTPS** (see the production checklist in
[RELEASES.md](RELEASES.md)) and set `HOST`, `ENCRYPTIX_ENV=production` and fresh secrets. The
page is static, so any reverse proxy or CDN in front of the backend also works.

## Customize

- Colors: the variables at the top of `backend/public/styles.css`.
- Texts and messages: `backend/public/app.js` (the `MESSAGES` object) and `index.html`.
- Footer support text: `index.html` (`#supportText`).
