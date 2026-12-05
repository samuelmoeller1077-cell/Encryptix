# GitHub, versioning and releases

## Branches

- `main`: working, released state.
- Feature branches (for example `v1-license-system`): new work; merge into `main` with a pull request.

```powershell
git switch -c my-feature
git add .
git status            # check that no .env, .db or secrets are listed
git commit -m "Describe the change"
git push -u origin my-feature
```

Then open a pull request on GitHub and merge it when the tests pass.

## Never commit

API keys, `KEY_HASH_SECRET`, `backend/.env`, database files, `EncryptixLocalSecrets`, real
license keys. `.gitignore` covers these. Run `git status` before every commit. If a secret was
committed: rotate it immediately (new `API_KEY`, update the Roblox secret). Removing the file
later does not remove it from history.

## Versioning (semantic versioning)

`MAJOR.MINOR.PATCH`: MAJOR for breaking changes (old Roblox servers stop working), MINOR for new
features, PATCH for fixes.

The version appears in three places, which must match for a release (a test checks 1 and 2):
1. `config/system.json` -> `version` (and `minimumSupportedVersion` when old servers must stop;
   a single experience can require more with its `Version` in `Games.lua`)
2. `roblox/src/shared/Constants.lua` -> `SYSTEM_VERSION`
3. `CHANGELOG.md` -> new `## [x.y.z] - YYYY-MM-DD` section at the top

Live Roblox servers keep running their old code until they shut down. The backend tells them
an update exists (banner in the panel); raising `minimumSupportedVersion` blocks outdated
servers. Encryptix never downloads or runs code remotely; you publish the place yourself.

## Release steps

1. `npm test` passes; the Roblox checklist (`docs/TESTING.md`) is done in Studio.
2. Update the three version places and the changelog.
3. Commit, merge to `main`, tag: `git tag v1.0.0` and `git push origin v1.0.0`.
4. On GitHub: Releases > Draft a new release > choose the tag, paste the changelog section.
5. Deploy the backend, then publish the Roblox place.

## Production checklist (before real players)

- [ ] Backend on a host with public **HTTPS** and persistent storage for the SQLite file
- [ ] `ENCRYPTIX_ENV=production`, new random `API_KEY` and `KEY_HASH_SECRET` (not the development ones)
- [ ] Behind a reverse proxy: `TRUST_PROXY=true`, otherwise `false`
- [ ] Database backups (copy `encryptix.db` regularly)
- [ ] Roblox secret `encryptix_api_key` set in the Creator Dashboard, domain restricted
- [ ] `Config.BackendUrl` points to the HTTPS URL
- [ ] `EncryptixLocalSecrets` removed from the place
- [ ] A way to issue production keys (V1 only has development keys; this is V2 work)
