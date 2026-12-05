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


## Admin page

`/admin` is a separate, password-protected page where **you** create keys in the browser
instead of the command line.

- Sign in with the `ADMIN_TOKEN` from `backend/.env` (`npm run setup` generates one). The token
  is kept only in the tab's session, sent as a Bearer header, and never stored in a cookie.
- Create keys (type, count, experience, optional note). The plaintext keys are shown **once** -
  copy them then.
- List keys (with their state: unused / active / expired / revoked), **extend** keys by days
  and revoke any active key.
- **Overview**: experiences, keys (active / unused), verifications in the last 24 hours and in
  total.
- **Experiences**: every entry of `Games.lua` with status, minimum version, key counts and
  verification results. The page reads the registry but cannot change it: edit `Games.lua` in
  the repository (for example on GitHub); the backend reloads it automatically. The
  "Add an experience" helper builds a correctly formatted entry to paste.
- Endpoints: `GET /v1/admin/context`, `GET /v1/admin/stats`, `GET /v1/admin/keys`,
  `POST /v1/admin/keys`, `POST /v1/admin/keys/:id/extend`, `POST /v1/admin/keys/:id/revoke`.
  They return `404` unless `ADMIN_TOKEN` is set. Details: [API.md](API.md).

Because anyone with the token can mint keys, treat it like a password: keep it secret, make it
long and random, and only expose `/admin` over HTTPS.

## Making the pages public

By default the backend listens on `127.0.0.1` (your machine only). To let other people reach the
verify panel or the admin page, you host the backend yourself on a server with a public domain
and **HTTPS** (I cannot host it for you). Steps:

1. Put the backend on a host with public HTTPS and persistent storage (see the production
   checklist in [RELEASES.md](RELEASES.md)). Set `ENCRYPTIX_ENV=production`, `HOST=0.0.0.0`
   (or keep `127.0.0.1` behind a reverse proxy with `TRUST_PROXY=true`), and fresh secrets.
2. The verify panel is then at `https://your-domain/` and the admin page at
   `https://your-domain/admin`.
3. Keep `ADMIN_TOKEN` secret. To hide the admin page entirely, leave `ADMIN_TOKEN` empty; to hide
   the public verify panel, set `PANEL_ENABLED=false`.
