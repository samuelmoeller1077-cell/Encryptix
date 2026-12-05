--[[
	Encryptix server bootstrap (ServerScriptService.EncryptixServer)
	Creates the remotes, runs the startup checks and connects the KeyPanel to
	the license system. Game systems should use the Authorization module.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("EncryptixShared")
local Constants = require(Shared:WaitForChild("Constants"))

local Authorization = require(script.Authorization)
local Config = require(script.Config)
local LicenseService = require(script.LicenseService)
local ServerStatus = require(script.ServerStatus)
local Tracking = require(script.Tracking)

-- Remotes ------------------------------------------------------------------
local old = ReplicatedStorage:FindFirstChild(Constants.REMOTE_FOLDER)
if old then
	old:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = Constants.REMOTE_FOLDER

local getPanelInfo = Instance.new("RemoteFunction")
getPanelInfo.Name = Constants.Remotes.GetPanelInfo
getPanelInfo.Parent = folder

local submitKey = Instance.new("RemoteFunction")
submitKey.Name = Constants.Remotes.SubmitKey
submitKey.Parent = folder

local stateChanged = Instance.new("RemoteEvent")
stateChanged.Name = Constants.Remotes.StateChanged
stateChanged.Parent = folder

folder.Parent = ReplicatedStorage

-- Panel data (public information only) ---------------------------------------
local function panelInfo(player: Player)
	local s = ServerStatus.get()
	local auth = Authorization.getPublicInfo(player)
	return {
		gameName = s.gameName,
		version = Constants.SYSTEM_VERSION,
		environment = s.environment,
		supportText = Config.SupportText,
		serverStatus = s.value,
		serverCode = s.code,
		updateAvailable = s.updateAvailable,
		latestVersion = s.latestVersion,
		state = auth.state,
		code = auth.code,
		license = auth.license,
	}
end

getPanelInfo.OnServerInvoke = function(player)
	return panelInfo(player)
end

submitKey.OnServerInvoke = function(player, rawKey)
	-- typeof check before anything else: never trust client input
	if typeof(rawKey) ~= "string" then
		return { ok = false, code = "INVALID_KEY_FORMAT", state = Authorization.getState(player) }
	end
	local ok, result = pcall(LicenseService.submit, player, rawKey)
	if not ok then
		warn("[Encryptix] submit error: " .. tostring(result))
		return { ok = false, code = "UNKNOWN", state = Authorization.getState(player) }
	end
	return result
end

-- Push state changes (expired, revoked, re-verified) to the player's own client
Authorization.Changed:Connect(function(player, _state, info)
	if player.Parent then
		stateChanged:FireClient(player, info)
	end
end)

ServerStatus.Changed:Connect(function()
	for _, player in ipairs(Players:GetPlayers()) do
		stateChanged:FireClient(player, { serverUpdate = true, panel = panelInfo(player) })
	end
end)

-- Start ----------------------------------------------------------------------
ServerStatus.start()
Tracking.start()

print(("[Encryptix] v%s server started (UniverseId %d)"):format(Constants.SYSTEM_VERSION, game.GameId))
