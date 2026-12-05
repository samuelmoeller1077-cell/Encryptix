--[[
	Player-facing messages for every error code (backend codes + Roblox-side codes).
	Technical details stay in the server output, never in these texts.
]]

local Messages = {}

local TEXT = {
	-- input / client side
	INVALID_KEY_FORMAT = "Enter a key in the format ENX-XXXXX-XXXXX-XXXXX-XXXXX.",
	COOLDOWN = "Please wait a moment before trying again.",
	ALREADY_VERIFYING = "Your key is already being checked.",
	ALREADY_AUTHORIZED = "You are already verified.",
	NO_RESPONSE = "The game server did not answer. Please try again.",

	-- key results
	INVALID_KEY = "This key is not valid. Check it for typos and try again.",
	KEY_EXPIRED = "This key has expired. Please use a new key.",
	KEY_REVOKED = "This key has been revoked.",
	DEV_KEY_IN_PRODUCTION = "Test keys cannot be used on this server.",
	ENVIRONMENT_MISMATCH = "This key cannot be used on this server.",
	WRONG_UNIVERSE = "This key is not valid for this experience.",

	-- experience / server state
	NOT_REGISTERED = "This experience is not registered with Encryptix.",
	GAME_DISABLED = "Key verification is currently disabled for this experience.",
	OUTDATED_VERSION = "This server runs an outdated Encryptix version. Please join a newer server.",
	RATE_LIMITED = "Too many attempts. Please wait a moment and try again.",

	-- backend problems
	BACKEND_UNAVAILABLE = "The license server cannot be reached right now. Please try again shortly.",
	SERVICE_UNAVAILABLE = "The license server is temporarily unavailable. Please try again shortly.",
	INVALID_RESPONSE = "The license server sent an unexpected response. Please try again.",
	INVALID_REQUEST = "The request was rejected. Please try again.",
	INTERNAL_ERROR = "The license server had a problem. Please try again later.",

	-- configuration problems (the owner has to fix these)
	UNAUTHORIZED = "This server is not configured correctly. Please contact support.",
	CONFIG_ERROR = "This server is not configured correctly. Please contact support.",
	HTTP_DISABLED = "This server is not configured correctly. Please contact support.",

	UNKNOWN = "Something went wrong. Please try again.",
}

-- Codes after which the player cannot simply try again on this server
local BLOCKING = {
	NOT_REGISTERED = true,
	GAME_DISABLED = true,
	OUTDATED_VERSION = true,
	UNAUTHORIZED = true,
	CONFIG_ERROR = true,
	HTTP_DISABLED = true,
}

function Messages.get(code: string?): string
	return TEXT[code or "UNKNOWN"] or TEXT.UNKNOWN
end

function Messages.isBlocking(code: string?): boolean
	return BLOCKING[code or ""] == true
end

return Messages
