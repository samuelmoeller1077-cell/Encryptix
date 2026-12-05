--[[
	Encryptix shared constants (ReplicatedStorage.EncryptixShared.Constants)
	Visible to clients: NEVER put secrets, URLs with tokens or API keys here.
]]

local Constants = {}

-- Must match a version the backend accepts (config/games.json -> minimumSupportedVersion)
Constants.SYSTEM_VERSION = "1.0.0"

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

return Constants
