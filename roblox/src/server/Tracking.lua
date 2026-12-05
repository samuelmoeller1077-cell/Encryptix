--[[
	Basic tracking for this experience, keyed by UniverseId.
	Collects NO personal data: no user ids, names or chat. Only per-server
	counters, sent at server start, every few minutes and at shutdown.
]]

local HttpService = game:GetService("HttpService")

local BackendClient = require(script.Parent.BackendClient)
local Config = require(script.Parent.Config)
local Constants = require(game:GetService("ReplicatedStorage"):WaitForChild("EncryptixShared"):WaitForChild("Constants"))

local Tracking = {}

local counters = { verifyRequests = 0, verifySuccess = 0, verifyFailed = 0, backendErrors = 0 }
local serverId = (game.JobId ~= "" and game.JobId) or HttpService:GenerateGUID(false)
local lastSent = ""
local started = false

local BACKEND_ERROR_CODES = {
	BACKEND_UNAVAILABLE = true,
	INVALID_RESPONSE = true,
	INTERNAL_ERROR = true,
	SERVICE_UNAVAILABLE = true,
	HTTP_DISABLED = true,
	CONFIG_ERROR = true,
	UNAUTHORIZED = true,
}

-- Call once per verification request sent to the backend
function Tracking.request()
	counters.verifyRequests += 1
end

function Tracking.verification(success: boolean)
	if success then
		counters.verifySuccess += 1
	else
		counters.verifyFailed += 1
	end
end

-- Call with any error code; only backend/infrastructure problems are counted
function Tracking.error(code: string?)
	if code and BACKEND_ERROR_CODES[code] then
		counters.backendErrors += 1
	end
end

function Tracking.counters()
	return table.clone(counters)
end

local function send(event: string)
	if not Config.TrackingEnabled or game.GameId <= 0 then
		return
	end
	local snapshot = HttpService:JSONEncode(counters)
	if event == "heartbeat" and snapshot == lastSent then
		return -- nothing new, skip the request
	end
	local ok, err = BackendClient.request("POST", "/v1/tracking/sessions", {
		serverId = serverId,
		universeId = game.GameId,
		systemVersion = Constants.SYSTEM_VERSION,
		event = event,
		stats = counters,
	}, true)
	if ok then
		lastSent = snapshot
	else
		warn("[Encryptix] tracking '" .. event .. "' failed: " .. tostring(err.code))
	end
end

function Tracking.start()
	if started then
		return
	end
	started = true
	task.spawn(send, "start")
	task.spawn(function()
		while true do
			task.wait(Config.TrackingHeartbeatSeconds)
			send("heartbeat")
		end
	end)
	game:BindToClose(function()
		send("end")
	end)
end

return Tracking
