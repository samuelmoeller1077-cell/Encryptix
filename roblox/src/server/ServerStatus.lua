--[[
	Startup checks for this server: is the experience registered and enabled,
	and is this Encryptix version still supported? Re-runs while the backend is
	unreachable and refreshes the version info regularly (update notification).
	Never downloads or runs remote code.
]]

local BackendClient = require(script.Parent.BackendClient)
local Config = require(script.Parent.Config)
local GameGuard = require(script.Parent.GameGuard)
local Tracking = require(script.Parent.Tracking)
local Constants = require(game:GetService("ReplicatedStorage"):WaitForChild("EncryptixShared"):WaitForChild("Constants"))

local ServerStatus = {}

local status = {
	value = Constants.ServerStatus.Unavailable,
	code = "BACKEND_UNAVAILABLE" :: string?,
	gameName = "Encryptix",
	environment = "unknown",
	latestVersion = nil :: string?,
	updateAvailable = false,
	checkedOnce = false,
}

local changedEvent = Instance.new("BindableEvent")
ServerStatus.Changed = changedEvent.Event

local function set(value: string, code: string?)
	local changed = status.value ~= value or status.code ~= code
	status.value, status.code = value, code
	if changed then
		changedEvent:Fire(value, code)
	end
end

function ServerStatus.get()
	return table.clone(status)
end

function ServerStatus.isBlocked(): boolean
	return status.value == Constants.ServerStatus.Blocked
end

-- Returns true when the check reached a final answer (ready or blocked)
function ServerStatus.check(): boolean
	local entry, localCode = GameGuard.check()
	if entry then
		status.gameName = entry.name
	end
	if localCode or not entry then
		if localCode == "NOT_REGISTERED" then
			warn(("[Encryptix] UniverseId %d is not in Games.lua - licensing is blocked on this server."):format(game.GameId))
		else
			warn("[Encryptix] licensing is blocked on this server: " .. tostring(localCode))
		end
		set(Constants.ServerStatus.Blocked, localCode or "NOT_REGISTERED")
		return true
	end

	local okGame, gameData = BackendClient.request("GET", "/v1/games/" .. tostring(entry.universeId), nil, false)
	if not okGame then
		Tracking.error(gameData.code)
		if gameData.code == "NOT_FOUND" then
			warn("[Encryptix] Backend does not know this UniverseId. Check that the backend reads the same Games.lua.")
			set(Constants.ServerStatus.Blocked, "NOT_REGISTERED")
			return true
		end
		warn("[Encryptix] startup check failed: " .. tostring(gameData.code) .. " " .. tostring(gameData.message))
		set(Constants.ServerStatus.Unavailable, gameData.code)
		return false
	end
	if type(gameData.enabled) ~= "boolean" or type(gameData.environment) ~= "string" then
		Tracking.error("INVALID_RESPONSE")
		set(Constants.ServerStatus.Unavailable, "INVALID_RESPONSE")
		return false
	end
	status.environment = gameData.environment
	if type(gameData.name) == "string" then
		status.gameName = gameData.name
	end
	if not gameData.enabled then
		set(Constants.ServerStatus.Blocked, "GAME_DISABLED")
		return true
	end
	-- the backend's minimum for THIS experience (system minimum or the game's Version)
	if (Constants.compareVersions(Constants.SYSTEM_VERSION, gameData.minimumSupportedVersion) or 0) < 0 then
		warn(("[Encryptix] This server runs %s, the experience requires %s."):format(Constants.SYSTEM_VERSION, tostring(gameData.minimumSupportedVersion)))
		set(Constants.ServerStatus.Blocked, "OUTDATED_VERSION")
		return true
	end

	local okVer, ver = BackendClient.request("GET", "/v1/version?clientVersion=" .. Constants.SYSTEM_VERSION, nil, false)
	if not okVer or type(ver.client) ~= "table" then
		Tracking.error(okVer and "INVALID_RESPONSE" or ver.code)
		set(Constants.ServerStatus.Unavailable, okVer and "INVALID_RESPONSE" or ver.code)
		return false
	end
	status.latestVersion = type(ver.current) == "string" and ver.current or nil
	status.updateAvailable = ver.client.updateAvailable == true
	if status.updateAvailable then
		warn(("[Encryptix] Update available: running %s, latest is %s"):format(Constants.SYSTEM_VERSION, tostring(status.latestVersion)))
	end
	if ver.client.compatible ~= true then
		set(Constants.ServerStatus.Blocked, "OUTDATED_VERSION")
		return true
	end

	status.checkedOnce = true
	set(Constants.ServerStatus.Ready, nil)
	return true
end

function ServerStatus.start()
	task.spawn(function()
		while not ServerStatus.check() do
			task.wait(Config.StartupRetrySeconds)
		end
		while true do
			task.wait(Config.VersionRefreshSeconds)
			if status.value ~= Constants.ServerStatus.Blocked or status.code == "OUTDATED_VERSION" then
				ServerStatus.check()
			end
		end
	end)
end

return ServerStatus
