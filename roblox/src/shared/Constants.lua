--[[
	Encryptix shared constants (ReplicatedStorage.EncryptixShared.Constants)
	Visible to clients: NEVER put secrets, URLs with tokens or API keys here.
]]

local Constants = {}

-- Version of this Encryptix code. The backend refuses versions below
-- config/system.json -> minimumSupportedVersion and below the game's Version in Games.lua.
Constants.SYSTEM_VERSION = "1.1.0"

Constants.REMOTE_FOLDER = "EncryptixRemotes"
Constants.Remotes = {
	GetPanelInfo = "GetPanelInfo", -- RemoteFunction: client asks for panel data
	SubmitKey = "SubmitKey", -- RemoteFunction: client submits a key, server verifies
	StateChanged = "StateChanged", -- RemoteEvent: server tells client its state changed
}

Constants.State = {
	Unverified = "unverified",
	Verifying = "verifying",
	Authorized = "authorized",
	Denied = "denied",
}

-- Server status as seen by the KeyPanel
Constants.ServerStatus = {
	Ready = "ready",
	Blocked = "blocked", -- wrong experience, disabled or outdated: no retry possible
	Unavailable = "unavailable", -- backend not reachable at the moment
}

Constants.KEY_MAX_LENGTH = 64
Constants.KEY_PLACEHOLDER = "ENX-XXXXX-XXXXX-XXXXX-XXXXX"

--[[
	Normalizes user input and checks the key format.
	Accepts ENX-XXXXX-XXXXX-XXXXX-XXXXX and ENX-DEV-XXXXX-XXXXX-XXXXX-XXXXX.
	Returns the normalized key or nil. This is only a convenience check:
	the backend decides whether a key is valid.
]]
function Constants.normalizeKey(input: any): string?
	if typeof(input) ~= "string" or #input > Constants.KEY_MAX_LENGTH * 2 then
		return nil
	end
	local key = string.upper((string.gsub(input, "%s", "")))
	if #key > Constants.KEY_MAX_LENGTH or string.sub(key, 1, 4) ~= "ENX-" then
		return nil
	end
	local rest = string.sub(key, 5)
	if string.sub(rest, 1, 4) == "DEV-" then
		rest = string.sub(rest, 5)
	end
	if not string.match(rest, "^%w%w%w%w%w%-%w%w%w%w%w%-%w%w%w%w%w%-%w%w%w%w%w$") then
		return nil
	end
	return key
end

-- Compares "1.2.3" style versions: -1 if a < b, 0 if equal, 1 if a > b, nil if invalid
function Constants.compareVersions(a: any, b: any): number?
	if typeof(a) ~= "string" or typeof(b) ~= "string" then
		return nil
	end
	local a1, a2, a3 = string.match(a, "^(%d+)%.(%d+)%.(%d+)$")
	local b1, b2, b3 = string.match(b, "^(%d+)%.(%d+)%.(%d+)$")
	if not a1 or not b1 then
		return nil
	end
	local pa = { tonumber(a1), tonumber(a2), tonumber(a3) }
	local pb = { tonumber(b1), tonumber(b2), tonumber(b3) }
	for i = 1, 3 do
		if pa[i] ~= pb[i] then
			return if pa[i] < pb[i] then -1 else 1
		end
	end
	return 0
end

return Constants
