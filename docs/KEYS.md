# Development keys (CLI)

The key CLI creates **development keys** for testing. It only runs when
`ENCRYPTIX_ENV=development`, and the backend refuses development keys in production.

All commands run in `backend/`. The `--` passes the options to the script.

## Key format and types

`ENX-DEV-XXXXX-XXXXX-XXXXX-XXXXX`: 20 random symbols from an alphabet without the easily
confused characters `0 O 1 I L`. Input is case-insensitive and spaces are ignored.

| Type | Duration |
| --- | --- |
| `1h` | 1 hour |
| `24h` | 24 hours |
| `7d` | 7 days |
| `lifetime` | never expires |

The timer of timed keys starts on the **first successful verification**, not at creation.

Only an HMAC-SHA256 hash of the key is stored. The plaintext key is printed **once**, when it
is generated. Copy it then; it cannot be shown again.

## Commands

```powershell
npm run keys -- generate --type 24h
npm run keys -- generate --type 7d --count 3 --note "tester group A"
npm run keys -- generate --type lifetime --universe 123456789
npm run keys -- generate --type 1h --expired        # already expired, for testing
npm run keys -- list                                # active keys
npm run keys -- list --all                          # including revoked/expired
npm run keys -- status key_1a2b3c4d5e6f             # by id ...
npm run keys -- status ENX-DEV-XXXXX-XXXXX-XXXXX-XXXXX   # ... or by key
npm run keys -- extend key_1a2b3c4d5e6f --days 7         # add time ...
npm run keys -- extend ENX-DEV-XXXXX-XXXXX-XXXXX-XXXXX --hours 12   # ... by id or key
npm run keys -- revoke key_1a2b3c4d5e6f --reason "leaked"
npm run keys -- stats                               # verification counts
npm run keys -- stats --universe 123456789
npm run keys -- help
```

| Option | Meaning |
| --- | --- |
| `--type` | `1h`, `24h`, `7d`, `lifetime` (required for generate) |
| `--count` | 1 to 50 keys at once |
| `--note` | Free text, stored with the key |
| `--universe` | The UniverseId the key belongs to. Default: the first registered UniverseId in `Games.lua` that is not 0. Every key works in exactly one experience |
| `--expired` | Creates the key already expired (tests) |
| `--reason` | Revoke reason |
| `--days` / `--hours` | Extension time (whole numbers, together 1 hour to 10 years) |

`extend` adds time: to an **unused** key the time is added when it is first used, an **active**
key gets a later expiry, an **expired** key is extended from now and works again. Lifetime and
revoked keys cannot be extended. The admin page has the same function (Extend button).

`status` shows type, state (unused / active / expired / revoked), creation, activation,
expiry and remaining time.

The CLI uses the same database as the server (`DATABASE_PATH`). It can run while the server
runs; revoked keys are refused immediately and active sessions end at their next re-check
(at most 15 minutes).

## Rules

- Never post real keys in Git, issues, screenshots or chats.
- `--expired` and dev keys are for testing; production keys need a V2 issuing flow.
- Changing `KEY_HASH_SECRET` makes every existing key invalid.
