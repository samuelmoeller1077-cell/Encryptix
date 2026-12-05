--[[
	Identifies the current experience by its UniverseId (game.GameId) and looks it
	up in the game registry (Games.lua). PlaceIds are never used.
]]

local Games = require(script.Parent.Games)
local Constants = require(game:GetService("ReplicatedStorage"):WaitForChild("EncryptixShared"):WaitForChild("Constants"))

local GameGuard = {}

export type GameEntry = { name: string, universeId: number, enabled: boolean, version: string }

local ALLOWED_FIELDS = { Name = true, UniverseId = true, Enabled = true, Version = true }

-- Validates the registry once. Returns the entries or nil and an error text.
local function validate(): ({ GameEntry }?, string?)
	if type(Games) ~= "table" or #Games == 0 then
		return nil, "Games.lua must return a list with at least one game"
	end
	local list: { GameEntry } = {}
	local seen = {}
	for i, e in ipairs(Games) do
		local where = "game #" .. i
		if type(e) ~= "table" then
			return nil, where .. " must be a table"
		end
		if e.PlaceId ~= nil then
			return nil, where .. ": PlaceId is not supported, use UniverseId (game.GameId)"
		end
		for k in pairs(e) do
			if not ALLOWED_FIELDS[k] then
				return nil, ("%s: unknown field %q"):format(where, tostring(k))
			end
		end
		if type(e.Name) ~= "string" or e.Name == "" then
			return nil, where .. ": Name must be a text"
		end
		if type(e.UniverseId) ~= "number" or e.UniverseId < 0 or e.UniverseId % 1 ~= 0 then
			return nil, where .. ": UniverseId must be a whole number"
		end
		if type(e.Enabled) ~= "boolean" then
			return nil, where .. ": Enabled must be true or false"
		end
		if Constants.compareVersions(e.Version, "0.0.0") == nil then
			return nil, where .. ': Version must look like "1.0.0"'
		end
		if e.UniverseId ~= 0 then
			if seen[e.UniverseId] then
				return nil, ("UniverseId %d is listed twice"):format(e.UniverseId)
			end
			seen[e.UniverseId] = true
		end
		table.insert(list, { name = e.Name, universeId = e.UniverseId, enabled = e.Enabled, version = e.Version })
	end
	return list, nil
end

local entries, registryError = validate()
if registryError then
	warn("[Encryptix] Games.lua is invalid: " .. registryError)
end

--[[
	Checks this server's experience against the registry.
	Returns (entry, nil) when it may verify keys, otherwise (entry or nil, code):
	  CONFIG_ERROR      Games.lua is invalid
	  NOT_REGISTERED    game.GameId is 0 (unpublished) or not in Games.lua
	  GAME_DISABLED     Enabled = false
	  OUTDATED_VERSION  this code is older than the game's Version
]]
function GameGuard.check(): (GameEntry?, string?)
	if not entries then
		return nil, "CONFIG_ERROR"
	end
	local universeId = game.GameId
	if typeof(universeId) ~= "number" or universeId <= 0 then
		return nil, "NOT_REGISTERED" -- unpublished place
	end
	for _, entry in ipairs(entries) do
		if entry.universeId == universeId then
			if not entry.enabled then
				return entry, "GAME_DISABLED"
			end
			if (Constants.compareVersions(Constants.SYSTEM_VERSION, entry.version) or -1) < 0 then
				return entry, "OUTDATED_VERSION"
			end
			return entry, nil
		end
	end
	return nil, "NOT_REGISTERED"
end

-- Returns the registry entry for this experience, or nil
function GameGuard.currentGame(): GameEntry?
	local entry = GameGuard.check()
	return entry
end

function GameGuard.universeId(): number
	return game.GameId
end

return GameGuard
