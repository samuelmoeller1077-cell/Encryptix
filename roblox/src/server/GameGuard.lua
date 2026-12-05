--[[
	Identifies the current experience by its UniverseId (game.GameId) and compares
	it with Config.Games. PlaceIds are never used.
]]

local Config = require(script.Parent.Config)

local GameGuard = {}

export type GameEntry = { name: string, universeId: number }

-- Returns the configured entry for this experience, or nil
function GameGuard.currentGame(): GameEntry?
	local universeId = game.GameId
	if typeof(universeId) ~= "number" or universeId <= 0 then
		return nil -- unpublished place (GameId 0) or placeholder
	end
	for _, entry in ipairs(Config.Games) do
		if entry.universeId == universeId then
			return entry
		end
	end
	return nil
end

function GameGuard.universeId(): number
	return game.GameId
end

return GameGuard
