--[[
	Encryptix KeyPanel controller (StarterPlayerScripts.EncryptixClient)
	Shows the panel, sends the key to the SERVER and displays the answer.
	The client never decides whether a license is valid.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("EncryptixShared")
local Constants = require(Shared:WaitForChild("Constants"))
local Messages = require(Shared:WaitForChild("Messages"))
local KeyPanel = require(script:WaitForChild("KeyPanel"))

local State = Constants.State
local ServerStatus = Constants.ServerStatus

local player = Players.LocalPlayer
local panel = KeyPanel.new(player:WaitForChild("PlayerGui"))

local KEY_TYPE_NAMES = { ["1h"] = "1-hour", ["24h"] = "24-hour", ["7d"] = "7-day", lifetime = "Lifetime" }

local busy = false
local blocked = false
local cooldownToken = 0

local function formatRemaining(seconds: number): string
	if seconds <= 0 then
		return "expired"
	end
	local d = seconds // 86400
	local h = (seconds % 86400) // 3600
	local m = (seconds % 3600) // 60
	if d > 0 then
		return ("%dd %dh"):format(d, h)
	elseif h > 0 then
		return ("%dh %dm"):format(h, m)
	end
	return ("%dm"):format(math.max(1, m))
end

local function licenseText(license: any): string
	if type(license) ~= "table" then
		return "License verified."
	end
	local name = KEY_TYPE_NAMES[license.keyType] or tostring(license.keyType)
	if license.lifetime or license.expiresAt == nil then
		return name .. " license verified. It never expires."
	end
	local remaining = license.expiresAt - os.time()
	return ("%s license verified. Expires in %s (%s)."):format(name, formatRemaining(remaining), os.date("%d %b %H:%M", license.expiresAt))
end

local function setBlocked(code: string)
	blocked = true
	panel:setInputEnabled(false)
	panel:setLoading(false)
	panel:setButtonText("Unavailable")
	panel:setStatus("error", "Verification unavailable on this server")
	panel:showMessage("error", Messages.get(code))
end

local function setReady()
	blocked = false
	panel:setInputEnabled(true)
	panel:setButtonText(nil)
	panel:setStatus("idle", "Waiting for key")
end

-- Disables the button for `seconds` and counts down, then allows a retry
local function startCooldown(seconds: number)
	cooldownToken += 1
	local token = cooldownToken
	panel:setInputEnabled(false)
	task.spawn(function()
		for left = math.ceil(seconds), 1, -1 do
			if token ~= cooldownToken then
				return
			end
			panel:setButtonText(("Try again in %ds"):format(left))
			task.wait(1)
		end
		if token == cooldownToken and not blocked then
			panel:setButtonText(nil)
			panel:setInputEnabled(true)
		end
	end)
end

local function onAuthorized(license: any)
	panel:setLoading(false)
	panel:setStatus("success", "Verified")
	panel:showMessage("success", licenseText(license))
	panel:setInputEnabled(false)
	task.delay(1.6, function()
		panel:hide()
	end)
end

local function applyPanelInfo(info: any)
	if type(info) ~= "table" then
		return
	end
	panel:setInfo(info)
	if info.serverStatus == ServerStatus.Blocked then
		setBlocked(info.serverCode or "UNKNOWN")
	elseif blocked then
		setReady()
		panel:showMessage(nil)
	end
	if info.serverStatus == ServerStatus.Unavailable and not blocked and info.state ~= State.Authorized then
		panel:setStatus("warning", "License server not reachable yet")
	end
end

-- Remotes (wait, but not forever)
local remotes = ReplicatedStorage:WaitForChild(Constants.REMOTE_FOLDER, 20)
if not remotes then
	panel:show()
	setBlocked("NO_RESPONSE")
	panel:showMessage("error", "The license system did not start on this server. Please rejoin.")
	return
end
local getPanelInfo = remotes:WaitForChild(Constants.Remotes.GetPanelInfo) :: RemoteFunction
local submitKey = remotes:WaitForChild(Constants.Remotes.SubmitKey) :: RemoteFunction
local stateChanged = remotes:WaitForChild(Constants.Remotes.StateChanged) :: RemoteEvent

local okInfo, info = pcall(function()
	return getPanelInfo:InvokeServer()
end)
if okInfo and type(info) == "table" then
	applyPanelInfo(info)
	if info.state == State.Authorized then
		return -- already verified (e.g. after respawn): nothing to show
	end
else
	panel:showMessage("warning", Messages.get("NO_RESPONSE"))
end

panel:show()
task.delay(0.4, function()
	panel:focus()
end)

-- Submit -----------------------------------------------------------------------
panel.Submitted:Connect(function(rawText: string)
	if busy or blocked then
		return
	end
	local key = Constants.normalizeKey(rawText)
	if not key then
		panel:setStatus("error", "Invalid format")
		panel:showMessage("error", Messages.get("INVALID_KEY_FORMAT"))
		return
	end

	busy = true
	panel:setLoading(true)
	panel:setStatus("busy", "Verifying key...")
	panel:showMessage(nil)

	local ok, result = pcall(function()
		return submitKey:InvokeServer(key)
	end)
	busy = false

	if not ok or type(result) ~= "table" then
		panel:setLoading(false)
		panel:setStatus("error", "No response")
		panel:showMessage("error", Messages.get("NO_RESPONSE"))
		return
	end

	if result.ok then
		onAuthorized(result.license)
		return
	end

	local code = tostring(result.code or "UNKNOWN")
	panel:setLoading(false)
	if Messages.isBlocking(code) then
		setBlocked(code)
		return
	end
	local isWarning = code == "BACKEND_UNAVAILABLE" or code == "SERVICE_UNAVAILABLE" or code == "RATE_LIMITED" or code == "COOLDOWN"
	panel:setStatus(isWarning and "warning" or "error", isWarning and "Please try again" or "Verification failed")
	panel:showMessage(isWarning and "warning" or "error", Messages.get(code))
	if type(result.retryAfter) == "number" and result.retryAfter > 0 then
		startCooldown(result.retryAfter)
	end
end)

-- Server pushes (license expired / revoked, server status changed) ------------------
stateChanged.OnClientEvent:Connect(function(data)
	if type(data) ~= "table" then
		return
	end
	if data.serverUpdate then
		applyPanelInfo(data.panel)
		return
	end
	if data.state == State.Authorized or data.state == State.Verifying then
		return
	end
	if data.state == State.Denied and (data.code == "KEY_EXPIRED" or data.code == "KEY_REVOKED") and not busy then
		panel:clearKey()
		panel:setInputEnabled(not blocked)
		panel:setButtonText(nil)
		panel:setStatus("error", data.code == "KEY_EXPIRED" and "License expired" or "License revoked")
		panel:showMessage("error", Messages.get(data.code))
		panel:show()
	end
end)
