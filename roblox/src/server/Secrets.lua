--[[
	Provides the Authorization header for backend requests.

	Live servers: the API key comes from the experience secret store
	(HttpService:GetSecret). The value never exists as plain text in any script.

	Roblox Studio fallback: a ModuleScript named "EncryptixLocalSecrets" in
	ServerStorage that returns { ApiKey = "..." }. ServerStorage is never sent to
	clients. Do not publish the place with that module inside.
]]

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(script.Parent.Config)

local Secrets = {}

local cachedHeader: any = nil
local source = "none"

function Secrets.getAuthHeader(): any
	if cachedHeader ~= nil then
		return cachedHeader
	end

	local ok, secret = pcall(function()
		return HttpService:GetSecret(Config.SecretName)
	end)
	if ok and secret ~= nil then
		cachedHeader = secret:AddPrefix("Bearer ")
		source = "secret-store"
		return cachedHeader
	end

	if RunService:IsStudio() then
		local mod = ServerStorage:FindFirstChild("EncryptixLocalSecrets")
		if mod and mod:IsA("ModuleScript") then
			local okReq, data = pcall(require, mod)
			if okReq and type(data) == "table" and type(data.ApiKey) == "string" and #data.ApiKey >= 32 then
				cachedHeader = "Bearer " .. data.ApiKey
				source = "studio-module"
				return cachedHeader
			end
		end
	end

	return nil
end

-- For diagnostics only: tells WHERE the key came from, never the key itself
function Secrets.source(): string
	return source
end

return Secrets
