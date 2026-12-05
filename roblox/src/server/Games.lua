--[[
	Encryptix game registry: the ONE place where supported experiences are listed.

	Used by:
	  - the Roblox server (GameGuard requires this module)
	  - the backend (reads this file as data; it never runs it)

	Each entry:
	  Name       - display name shown in the KeyPanel
	  UniverseId - the experience id = game.GameId (NOT the PlaceId from the URL).
	               Find it in Studio: print(game.GameId)
	  Enabled    - false blocks verification for this experience
	  Version    - minimum Encryptix version servers of this experience must run, "1.0.0"

	Rules (checked by the backend and the Roblox server):
	  - every UniverseId only once
	  - 0 is a placeholder and never matches
	  - keep this file plain data: only strings, numbers, true/false and tables
	    (no function calls, no variables except the final "return Games")

	Add another experience by copying one entry block.
]]

local Games = {
	{
		Name = "My Roblox Experience",
		UniverseId = 0, -- replace with your experience's UniverseId
		Enabled = true,
		Version = "1.0.0",
	},
}

return Games
