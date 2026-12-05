--[[
	Server-side license flow: validates the submitted key, asks the backend,
	updates Authorization and re-checks licenses before they expire.
	The client only sends a string; everything else is decided here.
]]

local Players = game:GetService("Players")

local Authorization = require(script.Parent.Authorization)
local BackendClient = require(script.Parent.BackendClient)
local Config = require(script.Parent.Config)
local GameGuard = require(script.Parent.GameGuard)
local ServerStatus = require(script.Parent.ServerStatus)
local Tracking = require(script.Parent.Tracking)
local Constants = require(game:GetService("ReplicatedStorage"):WaitForChild("EncryptixShared"):WaitForChild("Constants"))

local State = Constants.State

local LicenseService = {}

local KEY_TYPES = { ["1h"] = true, ["24h"] = true, ["7d"] = true, lifetime = true }
-- results that mean "this license is no longer valid"
local LICENSE_ENDING = {
	INVALID_KEY = true,
	KEY_EXPIRED = true,
	KEY_REVOKED = true,
	WRONG_UNIVERSE = true,
	DEV_KEY_IN_PRODUCTION = true,
	ENVIRONMENT_MISMATCH = true,
	GAME_DISABLED = true,
	OUTDATED_VERSION = true,
}

type Throttle = { busy: boolean, lastSubmit: number, failures: { number }, lockedUntil: number, recheckToken: number }
local throttles: { [Player]: Throttle } = {}

local function throttleOf(player: Player): Throttle
	local t = throttles[player]
	if not t then
		t = { busy = false, lastSubmit = 0, failures = {}, lockedUntil = 0, recheckToken = 0 }
		throttles[player] = t
	end
	return t
end

-- Checks the backend answer before trusting it
local function parseLicense(data: any): Authorization.LicenseInfo?
	if type(data) ~= "table" or type(data.licenseId) ~= "string" or not string.match(data.licenseId, "^key_%x+$") then
		return nil
	end
	if not KEY_TYPES[data.keyType] or type(data.recheckAfterSeconds) ~= "number" or data.recheckAfterSeconds <= 0 then
		return nil
	end
	local expiresIn = data.expiresInSeconds
	if expiresIn ~= nil and type(expiresIn) ~= "number" then
		return nil
	end
	return {
		licenseId = data.licenseId,
		keyType = data.keyType,
		expiresAt = expiresIn and (os.time() + math.floor(expiresIn)) or nil,
		recheckAfter = math.clamp(math.floor(data.recheckAfterSeconds), 5, 3600),
	} :: any
end

local scheduleRecheck

local function recheck(player: Player, token: number)
	local t = throttles[player]
	if not t or t.recheckToken ~= token or not player.Parent then
		return
	end
	local license = Authorization.getLicense(player)
	if not license then
		return
	end
	local path = ("/v1/licenses/%s/status?universeId=%d&systemVersion=%s"):format(
		BackendClient.urlEncode(license.licenseId),
		GameGuard.universeId(),
		BackendClient.urlEncode(Constants.SYSTEM_VERSION)
	)
	local ok, result = BackendClient.request("GET", path, nil, true)
	if t.recheckToken ~= token or not player.Parent then
		return
	end
	if ok then
		local fresh = parseLicense(result)
		if fresh then
			Authorization._set(player, State.Authorized, fresh)
			scheduleRecheck(player, (fresh :: any).recheckAfter)
			return
		end
		result = { code = "INVALID_RESPONSE" }
	end
	Tracking.error(result.code)
	if LICENSE_ENDING[result.code] then
		Authorization._set(player, State.Denied, nil, result.code)
		return
	end
	-- backend problem: keep access until the local expiry, then deny
	if license.expiresAt and os.time() >= license.expiresAt then
		Authorization._set(player, State.Denied, nil, "KEY_EXPIRED")
		return
	end
	warn("[Encryptix] license re-check failed (" .. tostring(result.code) .. "), retrying")
	scheduleRecheck(player, Config.RecheckRetrySeconds)
end

scheduleRecheck = function(player: Player, seconds: number)
	local t = throttleOf(player)
	t.recheckToken += 1
	local token = t.recheckToken
	local license = Authorization.getLicense(player)
	-- never wait past the local expiry
	if license and license.expiresAt then
		seconds = math.min(seconds, math.max(1, license.expiresAt - os.time()))
	end
	task.delay(seconds, recheck, player, token)
end

export type SubmitResult = { ok: boolean, code: string?, state: string, license: any?, retryAfter: number? }

--- Handles a key submitted by a player. Returns a result that is safe to send to that client.
function LicenseService.submit(player: Player, rawKey: any): SubmitResult
	local t = throttleOf(player)
	local now = os.clock()
	local function result(ok: boolean, code: string?, retryAfter: number?): SubmitResult
		local info = Authorization.getPublicInfo(player)
		return { ok = ok, code = code, state = info.state, license = info.license, retryAfter = retryAfter }
	end

	if Authorization.isAuthorized(player) then
		return result(true, "ALREADY_AUTHORIZED")
	end
	if t.busy then
		return result(false, "ALREADY_VERIFYING")
	end
	if now < t.lockedUntil then
		return result(false, "COOLDOWN", math.ceil(t.lockedUntil - now))
	end
	if now - t.lastSubmit < Config.SubmitCooldownSeconds then
		return result(false, "COOLDOWN", math.ceil(Config.SubmitCooldownSeconds - (now - t.lastSubmit)))
	end
	t.lastSubmit = now

	local key = Constants.normalizeKey(rawKey)
	if not key then
		return result(false, "INVALID_KEY_FORMAT")
	end
	if ServerStatus.isBlocked() then
		return result(false, ServerStatus.get().code)
	end

	t.busy = true
	Authorization._set(player, State.Verifying, nil, nil)
	Tracking.request()
	local ok, data = BackendClient.request("POST", "/v1/licenses/verify", {
		key = key,
		universeId = GameGuard.universeId(),
		systemVersion = Constants.SYSTEM_VERSION,
	}, true)
	t.busy = false
	if not player.Parent then
		return result(false, "UNKNOWN")
	end

	if ok then
		local license = parseLicense(data)
		if license then
			Tracking.verification(true)
			table.clear(t.failures)
			Authorization._set(player, State.Authorized, license)
			scheduleRecheck(player, (license :: any).recheckAfter)
			print(("[Encryptix] %s verified (%s key)"):format(player.Name, license.keyType))
			return result(true, nil)
		end
		data = { code = "INVALID_RESPONSE" }
	end

	local code = data.code or "UNKNOWN"
	Tracking.verification(false)
	Tracking.error(code)
	if code ~= "INVALID_KEY" and code ~= "KEY_EXPIRED" and code ~= "KEY_REVOKED" then
		-- technical details only in the server output
		warn(("[Encryptix] verification for %s failed: %s %s"):format(player.Name, code, tostring(data.message or "")))
	end
	Authorization._set(player, State.Denied, nil, code)

	-- count failures to stop key guessing
	table.insert(t.failures, now)
	while t.failures[1] and now - t.failures[1] > Config.FailureWindowSeconds do
		table.remove(t.failures, 1)
	end
	if #t.failures >= Config.MaxFailuresPerWindow then
		t.lockedUntil = now + Config.LockoutSeconds
		table.clear(t.failures)
	end
	return result(false, code, code == "RATE_LIMITED" and tonumber(data.retryAfterSeconds) or nil)
end

Players.PlayerRemoving:Connect(function(player)
	local t = throttles[player]
	if t then
		t.recheckToken += 1 -- cancels pending re-checks
		throttles[player] = nil
	end
end)

return LicenseService
