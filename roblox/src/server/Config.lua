--[[
	Encryptix server configuration (ServerScriptService.EncryptixServer.Config)
	Lives in ServerScriptService, so clients can never read it.
	The API key is NOT stored here: see Secrets.lua.
]]

return {
	-- Backend base URL, no trailing slash.
	-- Development: http://localhost:8787 (Studio)  |  Live servers need a public HTTPS URL.
	BackendUrl = "http://localhost:8787",

	-- Supported experiences, identified ONLY by UniverseId (game.GameId).
	-- Find it with print(game.GameId) in Studio or in the Creator Hub URL.
	-- 0 is a placeholder and never matches.
	Games = {
		{ name = "My Roblox Experience", universeId = 0 },
	},

	-- Name of the experience secret that holds the backend API_KEY
	-- (Creator Hub > your experience > Secrets).
	SecretName = "encryptix_api_key",

	-- Player-side protection against spamming the submit button
	SubmitCooldownSeconds = 2,
	MaxFailuresPerWindow = 5,
	FailureWindowSeconds = 60,
	LockoutSeconds = 30,

	-- If the backend is unreachable during a re-check, players keep access for
	-- this long (their license was valid before). Local expiry always applies.
	RecheckRetrySeconds = 60,

	-- Startup checks are retried while the backend is unreachable
	StartupRetrySeconds = 30,
	VersionRefreshSeconds = 30 * 60,

	-- Tracking (no personal data): session start/end + counters
	TrackingEnabled = true,
	TrackingHeartbeatSeconds = 5 * 60,

	-- Shown in the KeyPanel footer
	SupportText = "Support: coming soon",
}
