--[[
	The only module that talks to the Encryptix backend.
	Returns (true, data) on success or (false, err) where err = { code, message, status, ... }.
	It never turns a failure into a success.
]]

local HttpService = game:GetService("HttpService")

local Config = require(script.Parent.Config)
local Secrets = require(script.Parent.Secrets)

local BackendClient = {}

export type BackendError = { code: string, message: string?, status: number?, retryAfterSeconds: number? }

local function urlEncode(s: string): string
	return HttpService:UrlEncode(s)
end
BackendClient.urlEncode = urlEncode

function BackendClient.request(method: string, path: string, body: { [string]: any }?, needsAuth: boolean): (boolean, any)
	local headers: { [string]: any } = { Accept = "application/json" }
	if body ~= nil then
		headers["Content-Type"] = "application/json"
	end
	if needsAuth then
		local auth = Secrets.getAuthHeader()
		if auth == nil then
			return false, { code = "CONFIG_ERROR", message = "API key secret '" .. Config.SecretName .. "' not found" }
		end
		headers.Authorization = auth
	end

	local okReq, response = pcall(function()
		return HttpService:RequestAsync({
			Url = Config.BackendUrl .. path,
			Method = method,
			Headers = headers,
			Body = body and HttpService:JSONEncode(body) or nil,
		})
	end)
	if not okReq then
		local msg = tostring(response)
		if string.find(string.lower(msg), "not enabled", 1, true) then
			return false, { code = "HTTP_DISABLED", message = "Enable 'Allow HTTP Requests' in Game Settings > Security" }
		end
		return false, { code = "BACKEND_UNAVAILABLE", message = msg }
	end

	local okJson, decoded = pcall(function()
		return HttpService:JSONDecode(response.Body)
	end)
	if not okJson or type(decoded) ~= "table" or type(decoded.ok) ~= "boolean" then
		return false, { code = "INVALID_RESPONSE", message = "Response is not Encryptix JSON", status = response.StatusCode }
	end

	if decoded.ok == true then
		if type(decoded.data) ~= "table" then
			return false, { code = "INVALID_RESPONSE", message = "Missing data", status = response.StatusCode }
		end
		return true, decoded.data
	end

	local err = decoded.error
	if type(err) ~= "table" or type(err.code) ~= "string" then
		return false, { code = "INVALID_RESPONSE", message = "Missing error code", status = response.StatusCode }
	end
	err.status = response.StatusCode
	return false, err
end

return BackendClient
