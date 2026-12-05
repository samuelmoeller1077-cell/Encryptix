# Roblox setup

The Roblox part runs inside **your own experience**: server modules check licenses, the
KeyPanel lets players enter a key, and your game code asks `Authorization`.

## Files and where they go

| Repository | Studio location | Type |
| --- | --- | --- |
| `roblox/src/shared/` | `ReplicatedStorage.EncryptixShared` | Folder |
| `shared/Constants.lua`, `shared/Messages.lua` | inside it | ModuleScript |
| `roblox/src/server/init.server.lua` | `ServerScriptService.EncryptixServer` | **Script** |
| `server/*.lua` (all others, including `Games.lua`) | children of `EncryptixServer` | ModuleScript |
| `roblox/src/client/init.client.lua` | `StarterPlayer.StarterPlayerScripts.EncryptixClient` | **LocalScript** |
| `client/KeyPanel.lua`, `client/Theme.lua` | children of `EncryptixClient` | ModuleScript |

Names must match exactly (without `.lua`, `init.server`/`init.client` become the parent script).

### Option A: Rojo
Install Rojo and its Studio plugin, then in `roblox/`: `rojo serve` and click Connect in the
plugin. `default.project.json` maps everything automatically.

### Option B: manually
Create the folders/scripts from the table in Studio and paste the file contents. Server
modules must be children of the `EncryptixServer` **Script**, client modules children of the
`EncryptixClient` **LocalScript**.

## 1. Find your UniverseId

The UniverseId is the experience id, **not** the PlaceId. In Studio, run in the command bar:

```lua
print(game.GameId)
```

(The place must be published; unpublished places return 0.) It is also shown on the Creator
Dashboard for the experience.

## 2. Configure

Your experience is entered in **one** file: `roblox/src/server/Games.lua`.

```lua
local Games = {
	{
		Name = "My Roblox Experience",   -- shown in the KeyPanel
		UniverseId = 1234567890,         -- your game.GameId, NOT the PlaceId
		Enabled = true,                  -- false blocks verification
		Version = "1.0.0",               -- minimum Encryptix version for this experience
	},
}

return Games
```

- More experiences later: copy the `{ ... },` block. Every UniverseId only once.
- Keep it plain data (no function calls or variables), because the backend reads the same
  file as data. `PlaceId` fields are refused.
- The Roblox server uses the copy inside your place (`EncryptixServer.Games`), the backend uses
  the file in the repository. After a change, update both: with Rojo that happens
  automatically, otherwise paste the file into the ModuleScript again.

In `roblox/src/server/Config.lua` only set `BackendUrl`.

A server whose UniverseId is not in `Games.lua` blocks verification with "This experience is
not registered"; `Enabled = false` shows "disabled"; a `Version` higher than the code's
`SYSTEM_VERSION` shows "outdated".

## 3. Allow HTTP

Game Settings > Security > **Allow HTTP Requests** = on.

## 4. API key (secret)

The backend's `API_KEY` from `backend/.env` must reach the Roblox server **without** being in
any script that clients can see.

**Live servers:** Creator Dashboard > your experience > Configure > Secrets: add a secret named
`encryptix_api_key` (value: the `API_KEY`), and restrict its domain to your backend's domain.
`Secrets.lua` reads it with `HttpService:GetSecret` and sends it as `Bearer` header.

**Studio:** the secret store may not be available in Studio. Fallback: create a ModuleScript
`ServerStorage.EncryptixLocalSecrets`:

```lua
return { ApiKey = "paste API_KEY from backend/.env here" }
```

It is only read in Studio, and ServerStorage is never replicated to clients. **Remove it
before publishing** and never commit it (`.gitignore` blocks files named like it).

## Studio and localhost

`Config.BackendUrl = "http://localhost:8787"` with `npm start` running is the simplest test.
If Studio refuses the request (HttpError / "Http requests to this host are not allowed"),
run a tunnel that gives an HTTPS URL to your local port, set `TRUST_PROXY=true` in
`backend/.env`, and use that URL as `BackendUrl`.

## 5. Use Authorization in your game

`Authorization` is server-only (`ServerScriptService.EncryptixServer.Authorization`).

```lua
local Authorization = require(game.ServerScriptService.EncryptixServer.Authorization)

-- simple check
if Authorization.isAuthorized(player) then
	giveTools(player)
end

-- wait for verification (returns false after the timeout or when the player leaves)
Players.PlayerAdded:Connect(function(player)
	if Authorization.waitForAuthorization(player, 300) then
		teleportToLobby(player)
	else
		player:Kick("No valid license")  -- your choice; Encryptix never kicks by itself
	end
end)

-- protect a RemoteEvent: unverified players' calls are ignored
Authorization.guardRemoteEvent(remotes.BuyItem, function(player, itemId)
	shop.buy(player, itemId)
end)

-- protect a RemoteFunction (unverified players get nil)
Authorization.guardRemoteFunction(remotes.GetInventory, function(player)
	return inventory.get(player)
end)

-- react to changes (verified, expired, revoked)
Authorization.Changed:Connect(function(player, state, info)
	if state ~= "authorized" then
		removePremiumItems(player)
	end
end)

-- details (licenseId stays on the server)
local license = Authorization.getLicense(player)   -- { keyType, expiresAt, ... } or nil
local state = Authorization.getState(player)        -- "unverified" | "verifying" | "authorized" | "denied"
```

Always check on the **server**. Hiding a button on the client is not protection.

## KeyPanel behavior

- Opens when the player joins (not again after respawn if verified).
- Shows: brand, key field, Verify button with spinner, status line, messages, expiry after
  success, update banner, version, support text, **TEST MODE** badge when the backend runs
  in development.
- Format is checked before sending; the button is locked while a request runs and during
  cooldowns (countdown shown).
- Draggable by the header, scales down on small screens.
- Closes 1.6 s after success; reopens if the license expires or is revoked.
- Server problems that a retry cannot fix (not registered, disabled, outdated, configuration)
  lock the panel with an explanation.

Texts are in `shared/Messages.lua`, colors in `client/Theme.lua`, the support text in
`server/Config.lua` (`SupportText`).

## Server output

The server logs to the Output window with `[Encryptix]`: start, verified players, technical
failures (`CONFIG_ERROR`, `BACKEND_UNAVAILABLE`, ...). Players only see friendly messages.
