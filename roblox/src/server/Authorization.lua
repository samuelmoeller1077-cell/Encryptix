--[[
	Reusable authorization module (ServerScriptService.EncryptixServer.Authorization)

	The single source of truth for "is this player licensed?". Only server code
	changes the state (via LicenseService). Other server systems just ask:

		local Authorization = require(game.ServerScriptService.EncryptixServer.Authorization)

		if Authorization.isAuthorized(player) then ... end

		-- protect a RemoteEvent: unauthorized calls are ignored
		Authorization.guardRemoteEvent(myRemote, function(player, ...) ... end)

		-- protect a RemoteFunction: unauthorized calls return nil
		Authorization.guardRemoteFunction(myFunction, function(player, ...) return ... end)

		-- react to changes (authorized, expired, revoked, player left)
		Authorization.Changed:Connect(function(player, state, info) ... end)

	See docs/ROBLOX.md for more examples.
]]

local Players = game:GetService("Players")

local Constants = require(game:GetService("ReplicatedStorage"):WaitForChild("EncryptixShared"):WaitForChild("Constants"))
local State = Constants.State

local Authorization = {}
Authorization.State = State

export type LicenseInfo = {
	licenseId: string,
	keyType: string,
	expiresAt: number?, -- unix seconds (os.time), nil = lifetime
}

type Record = {
	state: string,
	license: LicenseInfo?,
	errorCode: string?,
}

local records: { [Player]: Record } = {}
local changedEvent = Instance.new("BindableEvent")

--- Fires (player, state, publicInfo) whenever a player's state changes.
Authorization.Changed = changedEvent.Event

local function getRecord(player: Player): Record
	local r = records[player]
	if not r then
		r = { state = State.Unverified }
		records[player] = r
	end
	return r
end

-- Info that is safe to send to the player's own client (no licenseId)
local function publicInfo(r: Record)
	local license = r.license
	return {
		state = r.state,
		code = r.errorCode,
		license = license and {
			keyType = license.keyType,
			expiresAt = license.expiresAt,
			lifetime = license.expiresAt == nil,
		} or nil,
	}
end

function Authorization.getState(player: Player): string
	return getRecord(player).state
end

--- True only while the player holds a valid, unexpired license.
function Authorization.isAuthorized(player: Player): boolean
	local r = records[player]
	if not r or r.state ~= State.Authorized then
		return false
	end
	local license = r.license
	if license and license.expiresAt and os.time() >= license.expiresAt then
		return false -- expired locally; LicenseService will update the state
	end
	return true
end

function Authorization.getPublicInfo(player: Player)
	return publicInfo(getRecord(player))
end

-- Server-only: the license id is needed for re-checks
function Authorization.getLicense(player: Player): LicenseInfo?
	return getRecord(player).license
end

--- Yields until the player is authorized, leaves, or the timeout passes.
function Authorization.waitForAuthorization(player: Player, timeoutSeconds: number?): boolean
	local deadline = os.clock() + (timeoutSeconds or math.huge)
	while player.Parent and os.clock() < deadline do
		if Authorization.isAuthorized(player) then
			return true
		end
		task.wait(0.25)
	end
	return Authorization.isAuthorized(player)
end

--- Wraps a handler so it only runs for authorized players.
function Authorization.guard(handler: (Player, ...any) -> ...any): (Player, ...any) -> ...any
	return function(player: Player, ...)
		if not Authorization.isAuthorized(player) then
			return nil
		end
		return handler(player, ...)
	end
end

function Authorization.guardRemoteEvent(remote: RemoteEvent, handler: (Player, ...any) -> ()): RBXScriptConnection
	return remote.OnServerEvent:Connect(Authorization.guard(handler))
end

function Authorization.guardRemoteFunction(remote: RemoteFunction, handler: (Player, ...any) -> ...any)
	remote.OnServerInvoke = Authorization.guard(handler)
end

-- Internal: only LicenseService should call this
function Authorization._set(player: Player, state: string, license: LicenseInfo?, errorCode: string?)
	if not player.Parent then
		return
	end
	local r = getRecord(player)
	local changed = r.state ~= state or r.errorCode ~= errorCode or r.license ~= license
	r.state = state
	r.license = license
	r.errorCode = errorCode
	if changed then
		changedEvent:Fire(player, state, publicInfo(r))
	end
end

Players.PlayerRemoving:Connect(function(player)
	if records[player] then
		records[player] = nil
		changedEvent:Fire(player, State.Unverified, { state = State.Unverified })
	end
end)

return Authorization
