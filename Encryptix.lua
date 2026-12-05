--[[ Encryptix v5.0 - Client
	Aufbau:  1 Config  2 Library + Helpers  3 Rarity/Ores  4 Registry  5 Flight  6 Tool/Parry
	         7 Farm-Logik  8 ESP  9 Pages  10 Status  11 Diagnose  12 Wiring

	Die UI-Library wird per loadstring von GitHub geladen (CONFIG.LibraryUrl).
	Fuer Roblox Studio (Command Bar, kein HttpGet) Encryptix_Bundle.lua benutzen -
	dort ist die Library schon eingebaut.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")

for _, key in ipairs({ "__ENX_CLEANUP", "__MEX_CLEANUP" }) do
	local fn = rawget(_G, key)
	if type(fn) == "function" then pcall(fn) end
	_G[key] = nil
end

local player = Players.LocalPlayer
if not player then
	warn("[Encryptix] Kein LocalPlayer. Im Playtest die Command Bar im Client-Kontext benutzen.")
	return
end
local playerGui = player:WaitForChild("PlayerGui")
local living = workspace:FindFirstChild("Living") or workspace:WaitForChild("Living", 5)
local rocks = workspace:FindFirstChild("Rocks") or workspace:WaitForChild("Rocks", 5)
if not living and not rocks then
	warn("[Encryptix] Weder workspace.Living noch workspace.Rocks gefunden.")
	return
end

---------------------------------------------------------------------------
-- 1. Config & Settings
---------------------------------------------------------------------------

local VERSION = "5.0.0"

local CONFIG = {
	-- Raw-Link zu Library.lua in deinem GitHub-Repo (siehe Anleitung)
	LibraryUrl = "https://raw.githubusercontent.com/samuelmoeller1077-cell/Encryptix/refs/heads/main/Library.lua",
	-- Logo: Bild bei Roblox als Decal hochladen und die Image-ID eintragen, z.B. "rbxassetid://1234567890"
	LogoImage = "",
	ToolRemote = "ReplicatedStorage.Shared.Packages.Knit.Services.ToolService.RF.ToolActivated",
	PickaxeArg = "Pickaxe", -- ToolActivated("Pickaxe", nil)
	WeaponArg = "Weapon", -- ToolActivated("Weapon", nil)
	SlotKeys = { Enum.KeyCode.One, Enum.KeyCode.Two },
}

-- Empfohlene Standardwerte ("Reset Settings" stellt genau diese wieder her)
local DEFAULTS = {
	SettingsVersion = 5,
	FlySpeed = 26,
	Movement = "CFrame", -- "CFrame" = direkt positionieren (zuverlaessig) | "Velocity" = Physik
	SpeedGuard = true, -- bei Anti-TP-Rueckteleports automatisch langsamer
	Noclip = false,
	AntiAFK = true,
	FollowHeight = 6,
	UIScale = 1,
	ToggleKey = "RightControl",
	PanicKey = "End",
	Mine = {
		Height = 0, Gap = 1.5, Reach = 4, Interval = 0.2, MaxInFlight = 3, Timeout = 30,
		Targets = {}, Ignore = {}, OnlySelected = false,
		OreTargets = {}, OnlyOres = false, MinRarity = "Any", RarityWeight = 30,
	},
	Attack = {
		Height = 0, Gap = 2, Reach = 5, Interval = 0.25, MaxInFlight = 2, Timeout = 45,
		Targets = {}, Ignore = {}, OnlySelected = false,
		Position = "Behind", OrbitSpeed = 140,
		Defense = "Dodge", AutoParry = true, ParryDelay = 0.02, AnimDodge = true,
		DodgeSpeed = 60, DodgeDistance = 14, DodgeTime = 0.75,
		AreaDodge = true, AreaRadius = 20,
		RetreatHP = 30,
	},
	ESP = {
		Rocks = false, RockOres = true, RockOreOnly = false, RockMinRarity = "Any", RockSelectedOres = false,
		Enemies = false, EnemyHealth = true, EnemyThreat = true,
		Players = false, PlayerHealth = true,
		Names = true, Distance = true, Highlights = true, Boxes = false, Tracers = false, TracerOrigin = "Bottom",
		MaxDistance = 350, MaxObjects = 40, MaxHighlights = 20, TextSize = 13,
	},
}

-- fuellt fehlende Keys auf, behaelt vorhandene Werte (Settings ueberleben ein Neu-Ausfuehren)
local function mergeDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			mergeDefaults(dst[k], v)
		elseif type(dst[k]) ~= type(v) then
			dst[k] = v
		end
	end
	return dst
end

-- setzt alles in-place auf Defaults zurueck (Tabellen-Referenzen bleiben gleich)
local function resetInto(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			if next(v) == nil then table.clear(dst[k]) else resetInto(dst[k], v) end
		else
			dst[k] = v
		end
	end
end

local saved = rawget(_G, "__ENX_SETTINGS")
if type(saved) ~= "table" or saved.SettingsVersion ~= DEFAULTS.SettingsVersion then saved = {} end
local settings = mergeDefaults(saved, DEFAULTS)
_G.__ENX_SETTINGS = settings

---------------------------------------------------------------------------
-- 2. UI-Library (loadstring) & Helpers
---------------------------------------------------------------------------

--[[@LIBRARY_BEGIN]]
local Library
do
	local ok, res = pcall(function()
		local src = game:HttpGet(CONFIG.LibraryUrl, true)
		local fn, err = loadstring(src)
		if not fn then error(err, 0) end
		return fn()
	end)
	if ok and type(res) == "table" and res.CreateWindow then
		Library = res
	else
		warn("[Encryptix] UI-Library konnte nicht geladen werden: " .. tostring(res))
		warn("[Encryptix] CONFIG.LibraryUrl pruefen (raw.githubusercontent.com Link) oder Encryptix_Bundle.lua benutzen.")
		return
	end
end
--[[@LIBRARY_END]]

local T = Library.Theme
local MID = " \u{00B7} "
local DOTS = "..."
local UP = Vector3.new(0, 1, 0)

local destroyed = false
local connections = {}
local Hooks = {} -- Rueckmeldungen aus der Logik an die UI (werden in Abschnitt 9/10 gesetzt)

local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

local function connect(signal, fn)
	local c = signal:Connect(fn)
	connections[#connections + 1] = c
	return c
end

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props or {}) do o[k] = v end
	if parent then o.Parent = parent end
	return o
end

local function notify(title, content, kind, duration)
	pcall(function() Library:Notify({ Title = title, Content = content, Kind = kind, Duration = duration }) end)
end

local function fmtNum(n)
	if n >= 1e6 then return (string.format("%.1fM", n / 1e6):gsub("%.0M", "M")) end
	if n >= 1e3 then return (string.format("%.1fK", n / 1e3):gsub("%.0K", "K")) end
	return tostring(math.floor(n + 0.5))
end

local function fmtTime(s)
	s = math.floor(s)
	return string.format("%d:%02d", s // 60, s % 60)
end

local function flatUnit(v, fallback)
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 1e-3 then return fallback end
	return f.Unit
end

local function keyOf(name)
	local ok, k = pcall(function() return Enum.KeyCode[name] end)
	return ok and k or nil
end

local function getCharacterParts()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return character, humanoid, root
end

local function getTargetPart(model)
	return model and (model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true))
end

-- Abstand von pos zur Oberflaeche (Bounding-Box) eines Parts
local function surfaceDistance(part, pos)
	local rel = part.CFrame:PointToObjectSpace(pos)
	local h = part.Size * 0.5
	local c = Vector3.new(math.clamp(rel.X, -h.X, h.X), math.clamp(rel.Y, -h.Y, h.Y), math.clamp(rel.Z, -h.Z, h.Z))
	return (rel - c).Magnitude
end

---------------------------------------------------------------------------
-- 3. Rarity & Ore data
---------------------------------------------------------------------------

local KNOWN_RARITY = {
	common = 1, uncommon = 2, rare = 3, epic = 4, legendary = 5, mythic = 6, mythical = 6,
	exotic = 7, divine = 8, celestial = 9, secret = 10, godly = 10,
}
local RARITY_COLORS = {
	common = rgb(176, 176, 186), uncommon = rgb(112, 204, 124), rare = rgb(86, 156, 245),
	epic = rgb(176, 108, 240), legendary = rgb(246, 184, 64), mythic = rgb(242, 92, 124),
	mythical = rgb(242, 92, 124), exotic = rgb(84, 222, 214), divine = rgb(255, 236, 150),
	celestial = rgb(150, 206, 255), secret = rgb(255, 255, 255), godly = rgb(255, 120, 60),
}
local NO_RARITY = "\0none"
local oreRarityRank = {} -- lower -> Rang (aus den Ore-Chancen abgeleitet, falls Namen unbekannt)

local function rarityRank(r)
	if r == nil then return nil end
	if type(r) == "number" then return r end
	local k = tostring(r):lower()
	return oreRarityRank[k] or KNOWN_RARITY[k]
end

local function rarityColor(r)
	if r == nil then return T.Faint end
	local k = tostring(r):lower()
	if RARITY_COLORS[k] then return RARITY_COLORS[k] end
	local h = 0
	for i = 1, #k do h = (h * 31 + k:byte(i)) % 360 end
	return Color3.fromHSV(h / 360, 0.45, 0.95)
end

-- Shared.Data.Ore (Chance hoeher = seltener, wie im DestroyRock-Modul)
local OreData
do
	local data = ReplicatedStorage:FindFirstChild("Shared")
	data = data and data:FindFirstChild("Data")
	local mod = data and data:FindFirstChild("Ore")
	if mod and mod:IsA("ModuleScript") then
		local ok, res = pcall(require, mod)
		if ok and type(res) == "table" then OreData = res end
	end
end

local function buildOreRarityRanks()
	table.clear(oreRarityRank)
	if not OreData then return end
	local stats, anyUnknown = {}, false
	for _, e in pairs(OreData) do
		if type(e) == "table" and e.Rarity ~= nil and type(e.Rarity) ~= "number" then
			local k = tostring(e.Rarity):lower()
			local s = stats[k]
			if not s then
				s = { sum = 0, n = 0 }
				stats[k] = s
				if not KNOWN_RARITY[k] then anyUnknown = true end
			end
			local c = tonumber(e.Chance)
			if c and c > 0 then
				s.sum += c
				s.n += 1
			end
		end
	end
	if not anyUnknown then return end -- bekannte Namen reichen
	local list = {}
	for k, s in pairs(stats) do
		if s.n == 0 then return end -- ohne Chancen keine sinnvolle Reihenfolge
		list[#list + 1] = { k = k, avg = s.sum / s.n }
	end
	table.sort(list, function(a, b) return a.avg < b.avg end)
	for i, it in ipairs(list) do oreRarityRank[it.k] = i end
end
buildOreRarityRanks()

local oreCache = {}
local function oreInfo(key)
	if key == nil then return nil end
	if oreCache[key] then return oreCache[key] end
	local entry
	local kd = rawget(_G, "OreKeyData")
	if OreData then
		if type(kd) == "table" and type(kd[key]) == "table" then entry = OreData[kd[key].Index] end
		if not entry and type(OreData[key]) == "table" then entry = OreData[key] end
		if not entry then
			for _, e in pairs(OreData) do
				if type(e) == "table" and (e.Name == key or e.Id == key or e.Key == key) then
					entry = e
					break
				end
			end
		end
	end
	local name = (entry and type(entry.Name) == "string" and entry.Name) or tostring(key)
	local chance = entry and tonumber(entry.Chance) or 0
	local rawRarity = entry and entry.Rarity
	local info = {
		key = name:lower(),
		name = name,
		chance = chance,
		rarity = rawRarity ~= nil and tostring(rawRarity) or nil,
		color = entry and typeof(entry.Color) == "Color3" and entry.Color or nil,
		visual = entry ~= nil and entry.VisualOnly == true,
	}
	info.rank = rarityRank(rawRarity) or (chance > 1 and math.log10(chance) or 0)
	oreCache[key] = info
	return info
end

local function rockOres(model)
	local list = {}
	for _, c in ipairs(model:GetChildren()) do
		if c.Name == "Ore" then
			local info = oreInfo(c:GetAttribute("Ore"))
			if info and not info.visual then list[#list + 1] = info end
		end
	end
	return list
end

-- alle bekannten Erze: key -> info
local function oreCatalogItems()
	local byKey = {}
	local function add(info)
		if info and not info.visual and not byKey[info.key] then byKey[info.key] = info end
	end
	local kd = rawget(_G, "OreKeyData")
	if type(kd) == "table" then
		for k in pairs(kd) do add(oreInfo(k)) end
	end
	if OreData then
		for k, e in pairs(OreData) do
			if type(e) == "table" and e.VisualOnly ~= true then
				local n = (type(e.Name) == "string" and e.Name) or (type(k) == "string" and k) or nil
				if n and not byKey[n:lower()] then add(oreInfo(n)) end
			end
		end
	end
	return byKey
end

-- {"Any", "Common", "Rare", ...} aufsteigend
local function oreRarityOptions()
	local seen, list = {}, {}
	for _, info in pairs(oreCatalogItems()) do
		if info.rarity and not seen[info.rarity] then
			seen[info.rarity] = true
			list[#list + 1] = info.rarity
		end
	end
	table.sort(list, function(a, b) return (rarityRank(a) or 0) < (rarityRank(b) or 0) end)
	table.insert(list, 1, "Any")
	return list
end

---------------------------------------------------------------------------
-- 4. Registry (Rocks + Living)
---------------------------------------------------------------------------

local registry = { Rock = {}, Living = {} }
local regCount = { Rock = 0, Living = 0 }
local scanning = false
local scanId = 0
local onRegistryChanged -- UI

-- Katalog aller Typen: ReplicatedStorage.Assets.Mobs / .Rocks
local CATALOG_FOLDERS = { Rock = "Rocks", Living = "Mobs" }
local catalog = { Rock = {}, Living = {} } -- Typname -> true
local catalogMeta = { Rock = {}, Living = {} } -- Typname -> Rarity-Attribut
local catalogCount = { Rock = 0, Living = 0 }

local function loadCatalog()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	for source, folderName in pairs(CATALOG_FOLDERS) do
		table.clear(catalog[source])
		table.clear(catalogMeta[source])
		catalogCount[source] = 0
		local folder = assets and assets:FindFirstChild(folderName)
		if folder then
			local stack = { folder }
			while #stack > 0 do
				local f = table.remove(stack)
				for _, c in ipairs(f:GetChildren()) do
					if c:IsA("Model") or c:IsA("BasePart") then
						if not catalog[source][c.Name] then
							catalog[source][c.Name] = true
							catalogMeta[source][c.Name] = c:GetAttribute("Rarity")
							catalogCount[source] += 1
						end
					elseif c:IsA("Folder") or c:IsA("Configuration") then
						stack[#stack + 1] = c
					end
				end
			end
		end
	end
end
loadCatalog()

local function stripName(name)
	local s = (name:gsub("[%s_%-]*%d+$", ""))
	return s ~= "" and s or name
end

local function catalogType(model, source)
	local cat = catalog[source]
	if cat[model.Name] then return model.Name end
	local stripped = stripName(model.Name)
	if cat[stripped] then return stripped end
	for _, attr in ipairs({ "Species", "MobName", "MobType", "RockType", "Type" }) do
		local v = model:GetAttribute(attr)
		if typeof(v) == "string" and cat[v] then return v end
	end
	return nil
end

local function isLegacyRock(model)
	local a = model.Parent
	while a and a ~= rocks do
		if a.Name == "SpawnLocations" or a.Name == "SpawnLocation" then return true end
		a = a.Parent
	end
	return false
end

local function rockType(model)
	if not rocks or not model:IsA("Model") then return nil end
	local t = catalogType(model, "Rock")
	if t then return t end
	if isLegacyRock(model) then return stripName(model.Name) end
	-- Fallback ohne Katalog: sieht aus wie ein abbaubarer Rock
	if model.Name ~= "Ore" and (type(model:GetAttribute("Health")) == "number" or model:FindFirstChild("Ore") or model:FindFirstChild("Hitbox")) then
		return stripName(model.Name)
	end
	return nil
end

local function livingType(model)
	if not model:IsA("Model") or Players:GetPlayerFromCharacter(model) then return nil end
	local t = catalogType(model, "Living")
	if t then return t end
	if model:FindFirstChildOfClass("Humanoid") then return stripName(model.Name) end
	return nil
end

-- Erz-Liste pro Rock, 3s gecacht (pickTarget laeuft ueber alle Rocks)
local function entryOres(entry)
	local now = os.clock()
	if not entry.ores or now - entry.oresAt > 3 then
		local ores = rockOres(entry.model)
		local best
		for _, o in ipairs(ores) do
			if not best or o.rank > best.rank or (o.rank == best.rank and o.chance > best.chance) then best = o end
		end
		entry.ores, entry.oresAt, entry.bestOre = ores, now, best
	end
	return entry.ores
end

-- Angriffs-Erkennung --------------------------------------------------------
-- ParryWindow wird in den Mob geklont, kurz bevor er zuschlaegt (rot = nicht blockbar)
local dangerAt = setmetatable({}, { __mode = "k" })
local dangerKind = setmetatable({}, { __mode = "k" }) -- "parryable" | "unblockable" | "unknown"
-- Angriffs-Animationen (Frueh-Warnung, vor dem ParryWindow)
local animAt = setmetatable({}, { __mode = "k" })

local ATTACK_WORDS = { "attack", "swing", "slash", "strike", "smash", "slam", "bite", "punch", "stab", "lunge",
	"charge", "combo", "shoot", "throw", "cast", "spin", "stomp", "swipe", "claw", "heavy", "hit" }
local SAFE_WORDS = { "idle", "walk", "run", "jump", "fall", "climb", "death", "die", "spawn", "hurt", "stun",
	"emote", "react", "flinch", "knock" }

local function isAttackAnim(track)
	local names = track.Name
	local anim = track.Animation
	if anim then names = names .. " " .. anim.Name end
	names = names:lower()
	for _, w in ipairs(SAFE_WORDS) do
		if names:find(w, 1, true) then return false end
	end
	for _, w in ipairs(ATTACK_WORDS) do
		if names:find(w, 1, true) then return true end
	end
	return false
end

local function hookAnimator(entry)
	if entry.animConn or destroyed then return end
	local animator = entry.model:FindFirstChildWhichIsA("Animator", true)
	if not animator then
		entry.animTries = (entry.animTries or 0) + 1
		if entry.animTries <= 5 then
			task.delay(1, function()
				if not destroyed and registry.Living[entry.model] == entry then hookAnimator(entry) end
			end)
		end
		return
	end
	local model = entry.model
	entry.animConn = animator.AnimationPlayed:Connect(function(track)
		if isAttackAnim(track) then animAt[model] = os.clock() end
	end)
end

local function unhook(entry)
	if entry.animConn then
		entry.animConn:Disconnect()
		entry.animConn = nil
	end
end

local function regAdd(model, source, typeName)
	if registry[source][model] or not typeName then return end
	local entry = { model = model, species = typeName, key = typeName:lower(), source = source }
	registry[source][model] = entry
	regCount[source] += 1
	if source == "Living" then hookAnimator(entry) end
	if onRegistryChanged then onRegistryChanged(source) end
end

local function regRemove(model)
	for source, map in pairs(registry) do
		local e = map[model]
		if e then
			unhook(e)
			map[model] = nil
			regCount[source] -= 1
			if onRegistryChanged then onRegistryChanged(source) end
		end
	end
end

local function insideRegisteredRock(inst)
	local p = inst.Parent
	while p and p ~= rocks do
		if registry.Rock[p] then return true end
		p = p.Parent
	end
	return false
end

local function rescan()
	scanId += 1
	local myId = scanId
	loadCatalog()
	for source in pairs(registry) do
		for _, e in pairs(registry[source]) do unhook(e) end
		table.clear(registry[source])
		regCount[source] = 0
	end
	scanning = true

	task.spawn(function()
		if living then
			for _, m in ipairs(living:GetChildren()) do
				regAdd(m, "Living", livingType(m))
			end
		end
		if rocks and rocks.Parent then
			local stack = { { items = rocks:GetChildren(), index = 1 } }
			local processed, visited = 0, 0
			while #stack > 0 and not destroyed and myId == scanId and visited < 60000 do
				local frame = stack[#stack]
				local child = frame.items[frame.index]
				if not child then
					stack[#stack] = nil
				else
					frame.index += 1
					visited += 1
					local t = child:IsA("Model") and rockType(child)
					if t then
						regAdd(child, "Rock", t)
					elseif not child:IsA("BasePart") then
						local kids = child:GetChildren()
						if #kids > 0 then stack[#stack + 1] = { items = kids, index = 1 } end
					end
					processed += 1
					if processed >= 250 then
						processed = 0
						task.wait()
					end
				end
			end
		end
		if myId == scanId then
			scanning = false
			if onRegistryChanged then onRegistryChanged() end
		end
	end)
end

if rocks then
	connect(rocks.DescendantAdded, function(inst)
		if inst:IsA("Model") and not insideRegisteredRock(inst) then
			local t = rockType(inst)
			if t then regAdd(inst, "Rock", t) end
		end
	end)
	connect(rocks.DescendantRemoving, function(inst)
		if registry.Rock[inst] then regRemove(inst) end
	end)
end

if living then
	connect(living.ChildAdded, function(m)
		local t = livingType(m)
		if t then
			regAdd(m, "Living", t)
		elseif m:IsA("Model") then
			task.delay(0.5, function() -- Humanoid repliziert evtl. spaeter
				if not destroyed and m.Parent == living then regAdd(m, "Living", livingType(m)) end
			end)
		end
	end)
	connect(living.ChildRemoved, regRemove)
	connect(living.DescendantAdded, function(d)
		if d.Name ~= "ParryWindow" then return end
		local m = d
		while m and m.Parent ~= living do m = m.Parent end
		if not m or Players:GetPlayerFromCharacter(m) then return end
		dangerAt[m] = os.clock()
		dangerKind[m] = "unknown"
		task.defer(function()
			for _, p in ipairs(d:GetDescendants()) do
				if p:IsA("ParticleEmitter") then
					local c = p.Color.Keypoints[1].Value
					dangerKind[m] = (c.R > 0.9 and c.G < 0.4) and "unblockable" or "parryable"
					return
				end
			end
			dangerKind[m] = "parryable"
		end)
	end)
end

-- Schadenszahlen in workspace.Debris = Treffer-Bestaetigung
local lastDamageNumber = { t = 0, pos = nil }
local function watchDebris(folder)
	connect(folder.ChildAdded, function(c)
		if c:IsA("BasePart") then
			local bg = c:FindFirstChildOfClass("BillboardGui")
			if bg and bg:FindFirstChild("Damage") then
				lastDamageNumber.t, lastDamageNumber.pos = os.clock(), c.Position
			end
		end
	end)
end
do
	local debris = workspace:FindFirstChild("Debris")
	if debris then
		watchDebris(debris)
	else
		task.spawn(function()
			local f = workspace:WaitForChild("Debris", 30)
			if f and not destroyed then watchDebris(f) end
		end)
	end
end


---------------------------------------------------------------------------
-- 5. Flight
--    "CFrame":   setzt die Position jeden Frame selbst -> funktioniert immer
--    "Velocity": LinearVelocity + AlignOrientation (Physik)
--    Speed Guard: erkennt Rueckteleports (Anti-TP) und senkt die Fluggeschwindigkeit
--    Watchdog:    bewegt man sich nicht, wird automatisch auf CFrame gewechselt
---------------------------------------------------------------------------

local flight = { active = false }
local noclip = { parts = {}, original = {} }
local guard = { hits = {}, lastHit = 0 }
local onFlightStopped -- UI

local function registerNoclipPart(o)
	if o:IsA("BasePart") and noclip.original[o] == nil then
		noclip.original[o] = o.CanCollide
		noclip.parts[#noclip.parts + 1] = o
		o.CanCollide = false
	end
end

local function stopNoclip()
	if noclip.conn then noclip.conn:Disconnect() end
	if noclip.addConn then noclip.addConn:Disconnect() end
	noclip.conn, noclip.addConn, noclip.character = nil, nil, nil
	for part, old in pairs(noclip.original) do
		if part.Parent then part.CanCollide = old end
	end
	table.clear(noclip.original)
	table.clear(noclip.parts)
end

local function updateNoclip()
	local character = player.Character
	if destroyed or not character or not (settings.Noclip or flight.active) then
		stopNoclip()
		return
	end
	if noclip.conn and noclip.character == character then return end
	stopNoclip()
	noclip.character = character
	for _, o in ipairs(character:GetDescendants()) do registerNoclipPart(o) end
	noclip.addConn = character.DescendantAdded:Connect(registerNoclipPart)
	noclip.conn = RunService.Stepped:Connect(function()
		local parts = noclip.parts
		for i = #parts, 1, -1 do
			local p = parts[i]
			if p.Parent then
				if p.CanCollide then p.CanCollide = false end
			else
				noclip.original[p] = nil
				parts[i] = parts[#parts]
				parts[#parts] = nil
			end
		end
	end)
end

local function stopFlight()
	local wasActive = flight.active
	local owner = flight.owner
	if flight.conn then flight.conn:Disconnect() end
	for _, k in ipairs({ "velocity", "align", "attachment" }) do
		if flight[k] then pcall(function() flight[k]:Destroy() end) end
	end
	local hum, rootPart = flight.humanoid, flight.root
	local oldAutoRotate, oldPlatformStand = flight.oldAutoRotate, flight.oldPlatformStand
	table.clear(flight)
	flight.active = false
	updateNoclip()

	if wasActive then
		if hum and hum.Parent then
			hum.AutoRotate = oldAutoRotate ~= false
			hum.PlatformStand = oldPlatformStand or false
			hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
		if rootPart and rootPart.Parent then
			rootPart.AssemblyAngularVelocity = Vector3.zero
			rootPart.AssemblyLinearVelocity = Vector3.zero
		end
		if onFlightStopped then onFlightStopped(owner) end
	end
end

-- kurzer Sprint (Ausweichen): fuer `duration` Sekunden schneller
local function flightBurst(speed, duration)
	flight.burstSpeed = speed
	flight.burstUntil = os.clock() + duration
end

-- Server hat uns zurueckgesetzt -> 3x in 6s = langsamer fliegen
local function onRubberband()
	local now = os.clock()
	if now - guard.lastHit < 0.5 then return end
	guard.lastHit = now
	flight.rubberbands = (flight.rubberbands or 0) + 1
	local hits = guard.hits
	hits[#hits + 1] = now
	while hits[1] and now - hits[1] > 6 do table.remove(hits, 1) end
	if settings.SpeedGuard and #hits >= 3 and settings.FlySpeed > 14 then
		table.clear(hits)
		settings.FlySpeed = math.max(14, settings.FlySpeed - 4)
		notify("Speed Guard", "Server pulled you back (anti-teleport). Fly speed lowered to " .. settings.FlySpeed .. ".", "warn", 5)
		if Hooks.refresh then Hooks.refresh() end
	end
end

local function stepFlight(dt)
	local rootPart, model = flight.root, flight.model
	if not rootPart or not rootPart.Parent then
		stopFlight()
		return
	end
	local velocity, align = flight.velocity, flight.align
	local useCFrame = settings.Movement ~= "Velocity"
	if velocity then velocity.Enabled = not useCFrame end
	if align then align.Enabled = not useCFrame end

	local function hold()
		flight.goalDist = nil
		if velocity then velocity.VectorVelocity = Vector3.zero end
		if useCFrame then
			rootPart.AssemblyLinearVelocity = Vector3.zero
			rootPart.AssemblyAngularVelocity = Vector3.zero
			if flight.setPos then rootPart.CFrame = CFrame.new(flight.setPos) * rootPart.CFrame.Rotation end
		end
	end

	if not model or not model.Parent then
		hold()
		return
	end
	local part = flight.part
	if not part or not part.Parent or not part:IsDescendantOf(model) then
		part = flight.partFn and flight.partFn() or getTargetPart(model)
		flight.part = part
	end
	if not part then
		hold()
		return
	end

	local now = os.clock()
	local pos = rootPart.Position
	local targetPos = part.Position
	local goal = flight.posFn and flight.posFn(part, rootPart) or (targetPos + UP * settings.FollowHeight)
	local diff = goal - pos
	local dist = diff.Magnitude
	flight.goalDist = dist

	local speed = settings.FlySpeed
	local burst = flight.burstUntil ~= nil and now < flight.burstUntil
	if burst then speed = math.max(speed, flight.burstSpeed or speed) end

	local flat = Vector3.new(targetPos.X - pos.X, 0, targetPos.Z - pos.Z)
	local face = flat.Magnitude > 0.5 and flat.Unit or flatUnit(rootPart.CFrame.LookVector, Vector3.zAxis)

	if useCFrame then
		-- Rueckteleport erkennen: wir stehen nicht mehr da, wo wir uns hingesetzt haben
		if flight.setPos and (pos - flight.setPos).Magnitude > 6 then onRubberband() end
		local stepLen = math.min(speed * dt, dist)
		local newPos = dist > 0.05 and (pos + diff * (stepLen / dist)) or goal
		rootPart.CFrame = CFrame.lookAt(newPos, newPos + face)
		rootPart.AssemblyLinearVelocity = Vector3.zero
		rootPart.AssemblyAngularVelocity = Vector3.zero
		flight.setPos = newPos
	else
		local last = flight.lastPos
		if last and (pos - last).Magnitude > speed * dt * 1.5 + 8 then onRubberband() end
		flight.lastPos = pos
		local desired = Vector3.zero
		if dist > 0.3 then desired = diff * (math.min(speed, dist * 4) / dist) end
		velocity.VectorVelocity = velocity.VectorVelocity:Lerp(desired, burst and 1 or math.clamp(dt * 10, 0, 1))
		align.CFrame = CFrame.lookAt(Vector3.zero, face)
		flight.setPos = nil
	end

	-- Watchdog: 2.5s ohne Bewegung, obwohl das Ziel weit weg ist
	local wd = flight.watch
	if not wd or dist < 3 then
		flight.watch = { t = now, pos = pos }
	elseif now - wd.t > 2.5 then
		local moved = (pos - wd.pos).Magnitude
		flight.watch = { t = now, pos = pos }
		if moved < 1 then
			flight.stuck = (flight.stuck or 0) + 1
			if not useCFrame then
				settings.Movement = "CFrame"
				notify("Movement", "Physics movement is blocked here - switched to CFrame mode.", "warn", 5)
				if Hooks.refresh then Hooks.refresh() end
			end
		else
			flight.stuck = 0
		end
	end
end

-- partFn: liefert den Part, zu dem geflogen wird (z.B. Haupt-Part eines Rocks)
local function setFlightTarget(model, posFn, owner, partFn)
	if destroyed or not model or not model.Parent then return false end
	local part = partFn and partFn() or getTargetPart(model)
	if not part then return false end
	local _, humanoid, rootPart = getCharacterParts()
	if not humanoid or not rootPart or humanoid.Health <= 0 then return false end

	if not flight.active or flight.root ~= rootPart or not flight.velocity or not flight.velocity.Parent then
		if flight.active then
			local o = flight.owner
			flight.owner = nil
			stopFlight()
			flight.owner = o
		end
		flight.active = true
		flight.humanoid, flight.root = humanoid, rootPart
		flight.oldPlatformStand, flight.oldAutoRotate = humanoid.PlatformStand, humanoid.AutoRotate
		humanoid.AutoRotate = false
		humanoid.PlatformStand = true

		local att = new("Attachment", { Name = "ENX_Att" }, rootPart)
		flight.attachment = att
		flight.velocity = new("LinearVelocity", {
			Name = "ENX_Velocity",
			Attachment0 = att,
			RelativeTo = Enum.ActuatorRelativeTo.World,
			VelocityConstraintMode = Enum.VelocityConstraintMode.Vector,
			MaxForce = math.huge,
			VectorVelocity = Vector3.zero,
			Enabled = settings.Movement == "Velocity",
		}, rootPart)
		local look = rootPart.CFrame.LookVector * Vector3.new(1, 0, 1) + Vector3.new(0, 0, 1e-3)
		flight.align = new("AlignOrientation", {
			Name = "ENX_Align",
			Mode = Enum.OrientationAlignmentMode.OneAttachment,
			Attachment0 = att,
			RigidityEnabled = false,
			Responsiveness = 30,
			MaxTorque = math.huge,
			CFrame = CFrame.lookAt(Vector3.zero, look),
			Enabled = settings.Movement == "Velocity",
		}, rootPart)
		flight.conn = RunService.Heartbeat:Connect(stepFlight)
	end

	flight.owner = owner
	flight.model = model
	flight.part = part
	flight.partFn = partFn
	flight.posFn = posFn
	flight.goalDist = nil
	flight.watch = nil
	updateNoclip()
	return true
end

---------------------------------------------------------------------------
-- 6. Input / Tool / Parry
---------------------------------------------------------------------------

local VIM
do
	local ok, svc = pcall(game.GetService, game, "VirtualInputManager")
	if ok then VIM = svc end
end
local vimUsable = VIM ~= nil

local function pressKey(keyCode)
	if not vimUsable then return false end
	local ok, err = pcall(function()
		VIM:SendKeyEvent(true, keyCode, false, game)
		task.delay(0.06, function() pcall(VIM.SendKeyEvent, VIM, false, keyCode, false, game) end)
	end)
	if not ok then
		vimUsable = false
		warn("[Encryptix] VirtualInputManager nicht nutzbar: " .. tostring(err))
	end
	return ok
end

local cachedRemote
local function resolveRemote()
	if cachedRemote and cachedRemote.Parent then return cachedRemote end
	local cur = game
	for name in string.gmatch(CONFIG.ToolRemote, "[^%.]+") do
		if cur == game then
			local ok, svc = pcall(game.GetService, game, name)
			cur = ok and svc or game:FindFirstChild(name)
		else
			cur = cur:FindFirstChild(name)
		end
		if not cur then return nil end
	end
	if cur:IsA("RemoteFunction") or cur:IsA("RemoteEvent") then
		cachedRemote = cur
		return cur
	end
	return nil
end

-- ToolActivated("Pickaxe"/"Weapon", nil) - ruestet aus UND schlaegt.
-- Mehrere Invokes parallel, damit eine langsame Server-Antwort nicht bremst.
local function swing(m)
	local arg = m.slot == 1 and CONFIG.PickaxeArg or CONFIG.WeaponArg
	local remote = resolveRemote()
	if remote then
		if remote:IsA("RemoteEvent") then
			remote:FireServer(arg, nil)
			return true
		end
		if m.inflight >= m.cfg.MaxInFlight then return false end
		m.inflight += 1
		local done = false
		local function release()
			if not done then
				done = true
				m.inflight = math.max(0, m.inflight - 1)
			end
		end
		task.spawn(function()
			pcall(remote.InvokeServer, remote, arg, nil)
			release()
		end)
		task.delay(1.5, release)
		return true
	end
	-- Fallback ohne Remote
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if not tool then pressKey(CONFIG.SlotKeys[m.slot]) end
	if tool and tool.Enabled then
		pcall(tool.Activate, tool)
		task.delay(0.08, function() if tool.Parent then pcall(tool.Deactivate, tool) end end)
		return true
	end
	return false
end

-- Auto Parry: "ParryCue" in der PlayerGui wird gruen, sobald geblockt werden kann -> F
local parryRemotes
local function getParryRemotes()
	if parryRemotes then return parryRemotes end
	parryRemotes = {}
	local services = ReplicatedStorage:FindFirstChild("Shared")
	for _, n in ipairs({ "Packages", "Knit", "Services" }) do
		services = services and services:FindFirstChild(n)
	end
	if services then
		for _, d in ipairs(services:GetDescendants()) do
			if d:IsA("RemoteFunction") or d:IsA("RemoteEvent") then
				local n = d.Name:lower()
				if (n:find("parry", 1, true) or n:find("block", 1, true)) and not n:find("unblock", 1, true) then
					parryRemotes[#parryRemotes + 1] = d
				end
			end
		end
	end
	return parryRemotes
end

local function parryAvailable()
	return vimUsable or #getParryRemotes() > 0
end

local parryStats = { cues = 0, parries = 0, method = "-" }

local function doParry()
	parryStats.parries += 1
	if pressKey(Enum.KeyCode.F) then
		parryStats.method = "Key F"
		return
	end
	local list = getParryRemotes()
	for _, r in ipairs(list) do
		if r:IsA("RemoteEvent") then
			pcall(r.FireServer, r)
		else
			task.spawn(pcall, r.InvokeServer, r)
		end
	end
	parryStats.method = #list > 0 and ("Remote x" .. #list) or "none"
end

local function isGreen(c)
	return c.G > 0.8 and c.R < 0.35 and c.B < 0.35
end

local function watchParryCue(cue)
	local cfg = settings.Attack
	if destroyed or not cfg.AutoParry then return end
	parryStats.cues += 1
	local fired, conns = false, {}
	local function disconnectAll()
		for _, c in ipairs(conns) do c:Disconnect() end
		table.clear(conns)
	end
	local function fire()
		if fired then return end
		fired = true
		disconnectAll()
		task.delay(cfg.ParryDelay, function()
			if not destroyed and cue.Parent then doParry() end
		end)
	end
	local alreadyGreen = false
	for _, d in ipairs(cue:GetDescendants()) do
		if d:IsA("ImageLabel") then
			if isGreen(d.ImageColor3) then alreadyGreen = true end
			conns[#conns + 1] = d:GetPropertyChangedSignal("ImageColor3"):Connect(function()
				if isGreen(d.ImageColor3) then fire() end
			end)
		end
	end
	conns[#conns + 1] = cue.Destroying:Connect(disconnectAll)
	if alreadyGreen then fire() end
end

connect(playerGui.ChildAdded, function(c)
	if c.Name == "ParryCue" then watchParryCue(c) end
end)

---------------------------------------------------------------------------
-- 7. Farm modes (Auto Mine / Auto Combat)
---------------------------------------------------------------------------

local modes = {
	mine = {
		key = "mine", name = "Auto Mine", verb = "Mining", doneWord = "mined",
		source = "Rock", slot = 1, cfg = settings.Mine,
		enabled = false, runId = 0, hits = 0, done = 0, inflight = 0, skip = {},
	},
	attack = {
		key = "attack", name = "Auto Combat", verb = "Fighting", doneWord = "kills",
		source = "Living", slot = 2, cfg = settings.Attack,
		enabled = false, runId = 0, hits = 0, done = 0, inflight = 0, skip = {},
	},
}
local follow = { enabled = false, model = nil }

local highlight
local function setHighlight(model)
	if destroyed then return end
	if not highlight or not highlight.Parent then
		highlight = new("Highlight", {
			Name = "ENX_Highlight",
			FillColor = T.Accent,
			OutlineColor = T.Accent,
			FillTransparency = 0.85,
			OutlineTransparency = 0.1,
			DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
		}, workspace.CurrentCamera or workspace)
	end
	highlight.Adornee = model
	highlight.Enabled = model ~= nil
end

-- Rock: groesster sichtbarer Part (nicht "Hitbox") = der eigentliche Stein
local function rockMainPart(model)
	local best, bestV
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d.Name ~= "Hitbox" and d.Transparency < 1 then
			local s = d.Size
			local v = s.X * s.Y * s.Z
			if not bestV or v > bestV then best, bestV = d, v end
		end
	end
	return best or getTargetPart(model)
end

local function entryPart(entry)
	local p = entry.part
	if not p or not p.Parent or not p:IsDescendantOf(entry.model) or (entry.source == "Rock" and p.Transparency >= 1) then
		p = entry.source == "Rock" and rockMainPart(entry.model) or getTargetPart(entry.model)
		entry.part = p
	end
	return p
end

-- Abstand zur Oberflaeche des Ziels
local function surfaceGap(entry, part, pos)
	if entry.source == "Rock" then return surfaceDistance(part, pos) end
	return (part.Position - pos).Magnitude - entry.radius
end

-- Abgebaute Rocks werden oft unsichtbar statt geloescht; "Hitbox"-Parts zaehlen nicht
local function rockVisible(entry)
	local p = entry.visPart
	if p and p.Parent and p:IsDescendantOf(entry.model) and p.Transparency < 1 then return true end
	for _, d in ipairs(entry.model:GetDescendants()) do
		if d:IsA("BasePart") and d.Name ~= "Hitbox" and d.Transparency < 1 then
			entry.visPart = d
			return true
		end
	end
	entry.visPart = nil
	return false
end

local function targetHealth(entry)
	local h = entry.model:FindFirstChildOfClass("Humanoid")
	if h then return h.Health end
	local v = entry.model:GetAttribute("Health")
	return type(v) == "number" and v or nil
end

local function isTargetAlive(entry)
	local m = entry.model
	if not m.Parent then return false end
	if entry.source == "Living" then
		local h = m:FindFirstChildOfClass("Humanoid")
		return not h or h.Health > 0
	end
	local hp = m:GetAttribute("Health")
	if type(hp) == "number" and hp <= 0 then return false end
	return rockVisible(entry)
end

local function isAllowed(m, entry)
	local cfg = m.cfg
	if cfg.Ignore[entry.key] then return false end
	if cfg.OnlySelected and next(cfg.Targets) and not cfg.Targets[entry.key] then return false end
	return true
end

-- Prioritaet: 1) gewaehlte Typen  2) gewaehlte Erze  3) Score = Entfernung - Seltenheit * Gewicht
local function pickTarget(m, rootPos)
	local now = os.clock()
	local cfg = m.cfg
	local isMine = m.source == "Rock"
	local hasTargets = next(cfg.Targets) ~= nil
	local hasOreTargets = isMine and next(cfg.OreTargets) ~= nil
	local minRank = isMine and cfg.MinRarity ~= "Any" and rarityRank(cfg.MinRarity) or nil
	local weight = isMine and cfg.RarityWeight or 0
	local best, bTier, bScore
	for model, entry in pairs(registry[m.source]) do
		local skipUntil = m.skip[model]
		if (not skipUntil or skipUntil < now) and model.Parent and isAllowed(m, entry) then
			local part = entryPart(entry)
			if part then
				local tier = (hasTargets and not cfg.Targets[entry.key]) and 2 or 0
				local score = (part.Position - rootPos).Magnitude
				local ok = true
				if isMine then
					local sel, meetsMin = false, minRank == nil
					for _, o in ipairs(entryOres(entry)) do
						if hasOreTargets and cfg.OreTargets[o.key] then sel = true end
						if minRank and o.rank >= minRank then meetsMin = true end
					end
					if not meetsMin then
						ok = false
					elseif hasOreTargets and not sel then
						if cfg.OnlyOres then ok = false else tier += 1 end
					end
					if entry.bestOre then score -= entry.bestOre.rank * weight end
				end
				if ok and (not best or tier < bTier or (tier == bTier and score < bScore)) and isTargetAlive(entry) then
					best, bTier, bScore = entry, tier, score
				end
			end
		end
	end
	if best then
		best.label = best.species .. (best.bestOre and (" (" .. best.bestOre.name .. ")") or "")
	end
	return best
end

-- Bedrohung: der naechste Mob (Ziel oder in AreaRadius), der gerade angreift
-- Rueckgabe: "dodge" | "parry" | nil, model, timestamp
local function findThreat(m, cur, rootPos, now)
	local cfg = m.cfg
	if cfg.Defense == "Off" then return nil end
	local bestModel, bestD, bestKind, bestT
	local function consider(model, t, kind)
		if now - t >= cfg.DodgeTime or not model.Parent then return end
		local p = getTargetPart(model)
		if not p then return end
		local d = (p.Position - rootPos).Magnitude
		if (cur and model == cur.model) or (cfg.AreaDodge and d <= cfg.AreaRadius) then
			if not bestD or d < bestD then bestModel, bestD, bestKind, bestT = model, d, kind, t end
		end
	end
	for model, t in pairs(dangerAt) do consider(model, t, dangerKind[model] or "unknown") end
	if cfg.Defense == "Dodge" and cfg.AnimDodge then
		for model, t in pairs(animAt) do consider(model, t, "anim") end
	end
	if not bestModel then return nil end
	if cfg.Defense == "Parry" and cfg.AutoParry and parryAvailable() and bestKind ~= "unblockable" and bestKind ~= "anim" then
		return "parry", bestModel, bestT
	end
	return "dodge", bestModel, bestT
end

local function standPosition(m, entry, part, rootPart)
	local cfg = m.cfg
	local center = part.Position
	local now = os.clock()
	local dt = entry.lastT and math.min(now - entry.lastT, 0.1) or 0
	entry.lastT = now
	local rootPos = rootPart.Position
	local rel = rootPos - center
	local up = UP * cfg.Height

	-- Ausweichen: zur Seite + weg vom Angreifer, mit Sprint
	local th = m.threat
	if th and th.action == "dodge" then
		local tp = getTargetPart(th.model)
		if tp then
			if m.dodgeKey ~= th.t or m.dodgeModel ~= th.model then
				m.dodgeKey, m.dodgeModel = th.t, th.model
				local away = flatUnit(rootPos - tp.Position, entry.dir or Vector3.xAxis)
				local look = flatUnit(tp.CFrame.LookVector, -away)
				local side = Vector3.new(-look.Z, 0, look.X)
				if side:Dot(away) < 0 then side = -side end
				m.dodgeDir = (away + side * 0.8).Unit
				m.dodgeRadius = th.model == entry.model and entry.radius or 2
				flightBurst(cfg.DodgeSpeed, 0.35)
			end
			m.wasDodging = true
			return tp.Position + m.dodgeDir * (m.dodgeRadius + cfg.Gap + cfg.DodgeDistance) + up
		end
	end

	-- Rueckzug bei wenig HP
	if m.retreating then
		local away = flatUnit(rel, entry.dir or Vector3.xAxis)
		return center + away * (entry.radius + 35) + UP * 4
	end

	local posMode = m.source == "Rock" and "Fixed" or cfg.Position
	if posMode == "Fixed" then
		if not entry.locked or not entry.dir then entry.dir = flatUnit(rel, entry.dir or Vector3.xAxis) end
	else
		if not entry.angle or m.wasDodging then entry.angle = math.atan2(rel.Z, rel.X) end
		m.wasDodging = false
		local maxStep = math.rad(cfg.OrbitSpeed) * dt
		if posMode == "Orbit" then
			entry.angle += maxStep
		else -- Behind: hinter den Gegner (Angriffe gehen meist nach vorne)
			local back = flatUnit(-part.CFrame.LookVector, nil)
			if back then
				local goal = math.atan2(back.Z, back.X)
				local diff = (goal - entry.angle + math.pi) % (2 * math.pi) - math.pi
				entry.angle += math.clamp(diff, -maxStep, maxStep)
			end
		end
		entry.dir = Vector3.new(math.cos(entry.angle), 0, math.sin(entry.angle))
	end
	local rad = entry.radius
	if m.source == "Rock" then
		-- echter Abstand Mitte -> Oberflaeche in Blickrichtung (auch bei langen Steinen)
		local u = part.CFrame:VectorToObjectSpace(entry.dir)
		local h = part.Size * 0.5
		local t = math.huge
		if math.abs(u.X) > 1e-4 then t = math.min(t, h.X / math.abs(u.X)) end
		if math.abs(u.Y) > 1e-4 then t = math.min(t, h.Y / math.abs(u.Y)) end
		if math.abs(u.Z) > 1e-4 then t = math.min(t, h.Z / math.abs(u.Z)) end
		rad = t < math.huge and math.clamp(t, 0.3, 12) or rad
	end
	return center + entry.dir * (rad + cfg.Gap) + up
end

local function prepareEntry(m, entry)
	if entry.source == "Rock" then
		local p = entryPart(entry)
		entry.radius = p and math.clamp(math.max(p.Size.X, p.Size.Z) * 0.5, 0.5, 8) or 2
	else
		local ok, size = pcall(entry.model.GetExtentsSize, entry.model)
		entry.radius = ok and math.clamp(math.max(size.X, size.Z) * 0.5, 0.5, 12) or 2
	end
	entry.dir, entry.locked, entry.angle, entry.lastT = nil, false, nil, nil
	entry.swings, entry.hp, entry.progressAt = 0, targetHealth(entry), os.clock()
	m.dodgeKey, m.dodgeModel, m.wasDodging = nil, nil, false
end

local setModeInfo, refreshHeaderStatus, setModeToggle, setFollowToggle -- UI hooks

local function stopMode(m)
	if not m.enabled then return end
	m.enabled = false
	m.runId += 1
	m.current, m.threat, m.retreating = nil, nil, false
	m.stopT = os.clock()
	if setModeToggle then setModeToggle(m, false) end
	if flight.owner == m.key then stopFlight() end
	setHighlight(follow.enabled and follow.model or nil)
	if setModeInfo then setModeInfo(m, "Off", "idle") end
	if refreshHeaderStatus then refreshHeaderStatus() end
end

local function stopFollow()
	if not follow.enabled then return end
	follow.enabled = false
	if setFollowToggle then setFollowToggle(false) end
	if flight.owner == "follow" then stopFlight() end
	setHighlight(nil)
	if refreshHeaderStatus then refreshHeaderStatus() end
end

local function farmLoop(m, runId)
	local cur
	local nextSwing, bestGoal, bestAt = 0, nil, 0
	local function running() return m.enabled and m.runId == runId and not destroyed end
	local function drop(skipFor)
		if cur and skipFor then m.skip[cur.model] = os.clock() + skipFor end
		cur, m.current, m.threat = nil, nil, nil
	end

	while running() do
		RunService.Heartbeat:Wait()
		if not running() then break end

		local _, humanoid, rootPart = getCharacterParts()
		if not humanoid or not rootPart or humanoid.Health <= 0 then
			drop()
			if flight.owner == m.key then stopFlight() end
			setModeInfo(m, "Waiting for character", "warn")
			task.wait(0.5)
			continue
		end
		local now = os.clock()
		local cfg = m.cfg

		-- Ziel weg / tot / gefiltert -> sofort naechstes
		if cur and not (registry[m.source][cur.model] and isAllowed(m, cur) and isTargetAlive(cur)) then
			if cur.swings > 0 and not isTargetAlive(cur) then m.done += 1 end
			drop()
		end

		if not cur then
			cur = pickTarget(m, rootPart.Position)
			m.current = cur
			if not cur then
				setModeInfo(m, scanning and ("Scanning" .. DOTS) or "No targets", "warn")
				if flight.owner == m.key then stopFlight() end
				setHighlight(nil)
				task.wait(0.3)
				continue
			end
			prepareEntry(m, cur)
			bestGoal, bestAt = nil, now
			setHighlight(cur.model)
		end

		if not flight.active or flight.model ~= cur.model or flight.owner ~= m.key then
			local t = cur
			if not setFlightTarget(t.model, function(p, r) return standPosition(m, t, p, r) end, m.key, function() return entryPart(t) end) then
				drop(10)
				task.wait(0.1)
				continue
			end
		end

		local part = entryPart(cur)
		if not part then
			drop()
			continue
		end

		-- Verteidigung (nur Combat)
		local hpPct = 100
		if m.source == "Living" then
			hpPct = humanoid.Health / math.max(humanoid.MaxHealth, 1) * 100
			if cfg.RetreatHP > 0 then
				if not m.retreating and hpPct < cfg.RetreatHP then
					m.retreating = true
				elseif m.retreating and hpPct >= math.min(100, cfg.RetreatHP + 35) then
					m.retreating = false
				end
			else
				m.retreating = false
			end
			local action, tm, tt = findThreat(m, cur, rootPart.Position, now)
			m.threat = action and { action = action, model = tm, t = tt } or nil
		end

		local surf = surfaceGap(cur, part, rootPart.Position)
		m.surf = surf
		local th = m.threat
		local label = cur.label or cur.species

		if th and th.action == "dodge" then
			bestGoal, bestAt, cur.progressAt = nil, now, now
			nextSwing = 0 -- nach dem Ausweichen sofort kontern
			setModeInfo(m, "Dodging" .. (th.model == cur.model and (" " .. cur.species) or " (nearby attack)"), "warn")
		elseif th and th.action == "parry" then
			bestGoal, bestAt, cur.progressAt = nil, now, now
			setModeInfo(m, "Parrying" .. MID .. parryStats.parries .. " parries", "warn")
		elseif m.retreating then
			bestGoal, bestAt, cur.progressAt = nil, now, now
			setModeInfo(m, string.format("Retreating%sHP %d%% (back at %d%%)", MID, math.floor(hpPct), math.floor(math.min(100, cfg.RetreatHP + 35))), "warn")
		elseif surf <= cfg.Reach then
			bestGoal, bestAt = nil, now
			if m.source == "Rock" then cur.locked = true end
			if now >= nextSwing and swing(m) then
				nextSwing = now + cfg.Interval
				m.hits += 1
				cur.swings += 1
			end
			-- Fortschritt: HP sinkt oder Schadenszahl am Ziel
			local hp = targetHealth(cur)
			if hp and (not cur.hp or hp < cur.hp - 0.01) then cur.hp, cur.progressAt = hp, now end
			local dn = lastDamageNumber
			if dn.pos and dn.t > cur.progressAt and (dn.pos - part.Position).Magnitude < cur.radius + 8 then
				cur.progressAt = dn.t
			end
			if cur.swings > 5 and now - cur.progressAt > cfg.Timeout then
				drop(60) -- kein Schaden -> ueberspringen
				continue
			end
			setModeInfo(m, m.verb .. " " .. label, "active")
		else
			-- kommt man nicht naeher -> Ziel ueberspringen
			cur.progressAt = now
			local gd = flight.goalDist or math.huge
			if not bestGoal or gd < bestGoal - 1 then bestGoal, bestAt = gd, now end
			if now - bestAt > 6 then
				drop(15) -- kommt nicht naeher (blockiert / Rueckteleport)
				continue
			end
			if (flight.stuck or 0) >= 2 then
				setModeInfo(m, "Not moving - check Movement / Fly Speed", "warn")
			else
				setModeInfo(m, "Moving to " .. label .. MID .. math.max(0, math.floor(surf)) .. " studs", "active")
			end
		end
	end
end

local function startMode(m)
	if m.enabled or destroyed then return end
	for _, other in pairs(modes) do
		if other ~= m then stopMode(other) end
	end
	stopFollow()
	m.enabled = true
	m.runId += 1
	m.hits, m.done, m.inflight = 0, 0, 0
	m.startT, m.stopT = os.clock(), nil
	m.retreating, m.threat = false, nil
	table.clear(m.skip)
	if setModeToggle then setModeToggle(m, true) end
	if regCount[m.source] == 0 and not scanning then rescan() end
	refreshHeaderStatus()
	task.spawn(farmLoop, m, m.runId)
end

local function stopAll()
	for _, m in pairs(modes) do stopMode(m) end
	stopFollow()
end

local function startFollow(model)
	if destroyed or not model then return false end
	for _, m in pairs(modes) do stopMode(m) end
	if not setFlightTarget(model, nil, "follow") then return false end
	follow.enabled, follow.model = true, model
	setHighlight(model)
	if setFollowToggle then setFollowToggle(true) end
	refreshHeaderStatus()
	return true
end

onFlightStopped = function(owner)
	if owner == "follow" and follow.enabled then
		follow.enabled = false
		if setFollowToggle then setFollowToggle(false) end
		setHighlight(nil)
		if refreshHeaderStatus then refreshHeaderStatus() end
	end
end
---------------------------------------------------------------------------
-- 8. ESP (Rocks mit Erzen, Gegner, Spieler)
--    Labels/Boxen/Tracer sind 2D-Frames in einer eigenen ScreenGui, die jeden
--    Frame neu positioniert werden. Die Objekt-Liste wird 5x pro Sekunde
--    neu gesammelt (naechste zuerst, MaxObjects / MaxDistance).
---------------------------------------------------------------------------

local ESP = { byModel = {}, pool = {}, hl = {}, hlPool = {}, SIGNS = { -1, 1 } }
ESP.gui = Library:MakeGui("ENX_ESP", 5)
ESP.hlFolder = new("Folder", { Name = "ENX_ESP_Highlights" }, workspace.CurrentCamera or workspace)
ESP.COLORS = { Rock = rgb(205, 215, 232), Living = rgb(255, 116, 116), Player = rgb(112, 172, 255) }

function ESP.escape(s)
	return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

function ESP.hex(c)
	return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end

function ESP.anyOn()
	local c = settings.ESP
	return c.Rocks or c.Enemies or c.Players
end

function ESP.makeDrawer()
	local d = {}
	d.root = new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(260, 30), Visible = false }, ESP.gui)
	d.name = new("TextLabel", {
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = T.Text, Text = "",
		TextStrokeTransparency = 0.3, TextStrokeColor3 = rgb(0, 0, 0), Size = UDim2.new(1, 0, 0, 15),
	}, d.root)
	d.info = new("TextLabel", {
		BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, TextSize = 11, TextColor3 = rgb(200, 210, 228), Text = "",
		TextStrokeTransparency = 0.3, TextStrokeColor3 = rgb(0, 0, 0), RichText = true,
		Position = UDim2.fromOffset(0, 15), Size = UDim2.new(1, 0, 0, 13),
	}, d.root)
	d.barBg = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 30), Size = UDim2.fromOffset(64, 4),
		BackgroundColor3 = rgb(0, 0, 0), BackgroundTransparency = 0.3, BorderSizePixel = 0, Visible = false,
	}, d.root)
	Library.corner(d.barBg, 2)
	d.bar = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.Good, BorderSizePixel = 0 }, d.barBg)
	Library.corner(d.bar, 2)
	d.box = new("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false }, ESP.gui)
	d.boxStroke = new("UIStroke", { Thickness = 1.5, Color = T.Text }, d.box)
	d.tracer = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0, BackgroundTransparency = 0.25, Visible = false }, ESP.gui)
	return d
end

function ESP.hide(d)
	d.root.Visible = false
	d.box.Visible = false
	d.tracer.Visible = false
end

function ESP.collect()
	local c = settings.ESP
	local cam = workspace.CurrentCamera
	local _, _, rp = getCharacterParts()
	local origin = (rp and rp.Position) or (cam and cam.CFrame.Position) or Vector3.zero
	local maxD = c.MaxDistance
	local list = {}
	local function add(o, part)
		local dist = (part.Position - origin).Magnitude
		if dist <= maxD then
			o.part, o.dist = part, dist
			list[#list + 1] = o
		end
	end

	if c.Rocks then
		local minRank = c.RockMinRarity ~= "Any" and rarityRank(c.RockMinRarity) or nil
		local sel = settings.Mine.OreTargets
		local useSel = c.RockSelectedOres and next(sel) ~= nil
		for model, e in pairs(registry.Rock) do
			local p = model.Parent and entryPart(e)
			if p and (p.Position - origin).Magnitude <= maxD and isTargetAlive(e) then
				local ores = entryOres(e)
				local ok = not (c.RockOreOnly and #ores == 0)
				if ok and minRank then
					ok = false
					for _, o in ipairs(ores) do
						if o.rank >= minRank then ok = true break end
					end
				end
				if ok and useSel then
					ok = false
					for _, o in ipairs(ores) do
						if sel[o.key] then ok = true break end
					end
				end
				if ok then add({ model = model, kind = "Rock", entry = e }, p) end
			end
		end
	end

	if c.Enemies then
		for model, e in pairs(registry.Living) do
			local p = model.Parent and entryPart(e)
			if p and isTargetAlive(e) then add({ model = model, kind = "Living", entry = e }, p) end
		end
	end

	if c.Players then
		for _, plr in ipairs(Players:GetPlayers()) do
			local ch = plr ~= player and plr.Character
			local p = ch and ch:FindFirstChild("HumanoidRootPart")
			local h = ch and ch:FindFirstChildOfClass("Humanoid")
			if p and (not h or h.Health > 0) then add({ model = ch, kind = "Player", plr = plr }, p) end
		end
	end

	table.sort(list, function(a, b) return a.dist < b.dist end)
	for i = #list, c.MaxObjects + 1, -1 do list[i] = nil end
	return list
end

-- Text, Farbe und HP-Anteil fuer ein Objekt
function ESP.describe(o, c)
	local name, info, color, hp = "", "", T.Text, nil
	if o.kind == "Rock" then
		local e = o.entry
		local ores = entryOres(e)
		local best = e.bestOre
		name = e.species
		color = best and ((best.rarity and rarityColor(best.rarity)) or best.color) or ESP.COLORS.Rock
		if c.RockOres and #ores > 0 then
			local sorted = table.clone(ores)
			table.sort(sorted, function(a, b) return a.rank > b.rank end)
			local seen, parts = {}, {}
			for _, ore in ipairs(sorted) do
				if not seen[ore.key] then
					seen[ore.key] = true
					if #parts < 3 then
						local oc = (ore.rarity and rarityColor(ore.rarity)) or ore.color or T.Text
						parts[#parts + 1] = string.format('<font color="%s">%s</font>', ESP.hex(oc), ESP.escape(ore.name))
					end
				end
			end
			info = table.concat(parts, ", ")
		end
	else
		local h = o.model:FindFirstChildOfClass("Humanoid")
		local showHp
		if o.kind == "Living" then
			name, color, showHp = o.entry.species, ESP.COLORS.Living, c.EnemyHealth
			if c.EnemyThreat then
				local t = math.max(dangerAt[o.model] or 0, animAt[o.model] or 0)
				if os.clock() - t < 0.7 then
					name = name .. "  ATTACKING"
					color = T.Warn
				end
			end
		else
			name, color, showHp = o.plr.DisplayName, ESP.COLORS.Player, c.PlayerHealth
		end
		if h and showHp then
			hp = h.Health / math.max(h.MaxHealth, 1)
			info = math.floor(h.Health + 0.5) .. " / " .. math.floor(h.MaxHealth + 0.5) .. " HP"
		end
	end
	for _, m in pairs(modes) do
		if m.enabled and m.current and m.current.model == o.model then
			name = "TARGET  " .. name
			color = T.Good
			break
		end
	end
	if c.Distance then
		local d = math.floor(o.dist) .. "m"
		info = info ~= "" and (info .. "  " .. d) or d
	end
	return name, info, color, hp
end

function ESP.updateHighlights(list, c)
	if not ESP.hlFolder.Parent then ESP.hlFolder.Parent = workspace.CurrentCamera or workspace end
	local want = {}
	if c.Highlights then
		local n = 0
		for _, o in ipairs(list) do
			if n >= c.MaxHighlights then break end
			n += 1
			want[o.model] = true
		end
	end
	for model, h in pairs(ESP.hl) do
		if not want[model] then
			h.Adornee = nil
			h.Enabled = false
			ESP.hl[model] = nil
			ESP.hlPool[#ESP.hlPool + 1] = h
		end
	end
	for model in pairs(want) do
		local h = ESP.hl[model]
		if not h then
			h = table.remove(ESP.hlPool) or new("Highlight", {
				FillTransparency = 0.8, OutlineTransparency = 0.1, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			}, ESP.hlFolder)
			ESP.hl[model] = h
			h.Adornee = model
			h.Enabled = true
		end
		local d = ESP.byModel[model]
		local color = d and d.color or T.Accent
		h.FillColor = color
		h.OutlineColor = color
	end
end

function ESP.update()
	if destroyed then return end
	local c = settings.ESP
	local list = ESP.anyOn() and ESP.collect() or {}
	local keep = {}
	local size = c.TextSize
	for _, o in ipairs(list) do
		keep[o.model] = true
		local d = ESP.byModel[o.model]
		if not d then
			d = table.remove(ESP.pool) or ESP.makeDrawer()
			ESP.byModel[o.model] = d
		end
		d.obj = o
		local name, info, color, hp = ESP.describe(o, c)
		d.color = color
		local y = 0
		d.name.Visible = c.Names
		if c.Names then
			d.name.Text = name
			d.name.TextColor3 = color
			d.name.TextSize = size
			d.name.Size = UDim2.new(1, 0, 0, size + 2)
			y = size + 2
		end
		d.info.Visible = info ~= ""
		if info ~= "" then
			d.info.Text = info
			d.info.TextSize = size - 2
			d.info.Position = UDim2.fromOffset(0, y)
			d.info.Size = UDim2.new(1, 0, 0, size)
			y += size
		end
		if hp then
			d.barBg.Visible = true
			d.barBg.Position = UDim2.new(0.5, 0, 0, y + 2)
			d.bar.Size = UDim2.fromScale(math.clamp(hp, 0, 1), 1)
			d.bar.BackgroundColor3 = hp > 0.5 and T.Good or (hp > 0.25 and T.Warn or T.Bad)
			y += 7
		else
			d.barBg.Visible = false
		end
		d.root.Size = UDim2.fromOffset(260, math.max(y, 1))
		d.boxStroke.Color = color
		d.tracer.BackgroundColor3 = color
		-- Box relativ zum Part (Gegner bewegen sich, Box wandert mit)
		if o.kind == "Rock" then
			o.bbOff, o.bbSize = CFrame.identity, o.part.Size
		else
			local ok, cf, bsize = pcall(o.model.GetBoundingBox, o.model)
			if ok then
				o.bbOff, o.bbSize = o.part.CFrame:ToObjectSpace(cf), bsize
			else
				o.bbOff, o.bbSize = CFrame.identity, Vector3.new(4, 6, 2)
			end
		end
	end
	for model, d in pairs(ESP.byModel) do
		if not keep[model] then
			ESP.hide(d)
			d.obj = nil
			ESP.byModel[model] = nil
			ESP.pool[#ESP.pool + 1] = d
		end
	end
	ESP.updateHighlights(list, c)
end

function ESP.render()
	local cam = workspace.CurrentCamera
	if not cam or next(ESP.byModel) == nil then return end
	local c = settings.ESP
	local vp = cam.ViewportSize
	local from
	if c.TracerOrigin == "Center" then
		from = vp / 2
	elseif c.TracerOrigin == "Mouse" then
		from = UIS:GetMouseLocation()
	else
		from = Vector2.new(vp.X / 2, vp.Y - 2)
	end
	for _, d in pairs(ESP.byModel) do
		local o = d.obj
		local part = o and o.part
		if not part or not part.Parent or not o.bbOff then
			ESP.hide(d)
			continue
		end
		local cf = part.CFrame * o.bbOff
		local sp, onScreen = cam:WorldToViewportPoint(cf.Position + Vector3.new(0, o.bbSize.Y * 0.5 + 0.6, 0))
		if not onScreen then
			ESP.hide(d)
			continue
		end
		d.root.Visible = true
		d.root.Position = UDim2.fromOffset(math.floor(sp.X), math.floor(sp.Y))

		if c.Tracers then
			local cp = cam:WorldToViewportPoint(cf.Position)
			local to = Vector2.new(cp.X, cp.Y)
			local delta = to - from
			local len = delta.Magnitude
			d.tracer.Visible = len > 2
			d.tracer.Position = UDim2.fromOffset((from.X + to.X) / 2, (from.Y + to.Y) / 2)
			d.tracer.Size = UDim2.fromOffset(len, 1.5)
			d.tracer.Rotation = math.deg(math.atan2(delta.Y, delta.X))
		else
			d.tracer.Visible = false
		end

		if c.Boxes then
			local h = o.bbSize * 0.5
			local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
			local okBox = true
			for _, sx in ipairs(ESP.SIGNS) do
				for _, sy in ipairs(ESP.SIGNS) do
					for _, sz in ipairs(ESP.SIGNS) do
						local p = cam:WorldToViewportPoint(cf * Vector3.new(h.X * sx, h.Y * sy, h.Z * sz))
						if p.Z <= 0 then okBox = false end
						minX, maxX = math.min(minX, p.X), math.max(maxX, p.X)
						minY, maxY = math.min(minY, p.Y), math.max(maxY, p.Y)
					end
				end
			end
			d.box.Visible = okBox
			if okBox then
				d.box.Position = UDim2.fromOffset(minX, minY)
				d.box.Size = UDim2.fromOffset(maxX - minX, maxY - minY)
			end
		else
			d.box.Visible = false
		end
	end
end

connect(RunService.RenderStepped, function()
	if not destroyed then ESP.render() end
end)
task.spawn(function()
	while not destroyed do
		local ok, err = pcall(ESP.update)
		if not ok then
			warn("[Encryptix] ESP: " .. tostring(err))
			task.wait(2)
		end
		task.wait(0.2)
	end
end)

---------------------------------------------------------------------------
-- 9. Pages
---------------------------------------------------------------------------

Library.RarityColor = rarityColor

local Window = Library:CreateWindow({
	Title = "Encryptix",
	Subtitle = "v" .. VERSION .. MID .. "Mining & Combat",
	Footer = "",
	LogoImage = CONFIG.LogoImage,
	Scale = settings.UIScale,
})

local UI = { refreshers = {}, modes = {} }

function UI.updateFooter()
	Window.Footer.Text = settings.ToggleKey .. "  show / hide\n" .. settings.PanicKey .. "  stop everything"
end

-- Bindings: Controls lesen/schreiben direkt in die Settings ("Reset" setzt sie zurueck)
function UI.bind(fn)
	UI.refreshers[#UI.refreshers + 1] = fn
end

function UI.refreshAll()
	for _, fn in ipairs(UI.refreshers) do pcall(fn) end
end
Hooks.refresh = UI.refreshAll

function UI.toggle(sec, title, desc, tbl, key, onChange)
	local tg = sec:AddToggle({ Title = title, Desc = desc, Default = tbl[key], Callback = function(v)
		tbl[key] = v
		if onChange then onChange(v) end
	end })
	UI.bind(function() tg:Set(tbl[key], true) end)
	return tg
end

function UI.slider(sec, title, desc, tbl, key, min, max, step, suffix, onChange)
	local sl = sec:AddSlider({ Title = title, Desc = desc, Min = min, Max = max, Step = step, Suffix = suffix, Default = tbl[key], Callback = function(v)
		tbl[key] = v
		if onChange then onChange(v) end
	end })
	UI.bind(function() sl:Set(tbl[key], true) end)
	return sl
end

function UI.choice(sec, title, desc, tbl, key, options)
	local dd = sec:AddDropdown({ Title = title, Desc = desc, Options = options, Default = tbl[key], Callback = function(_, first)
		if first ~= nil then tbl[key] = first end
	end })
	UI.bind(function() dd:Set(tbl[key], true) end)
	return dd
end

function UI.picker(sec, spec)
	spec.IsBusy = function() return scanning end
	local p = sec:AddPicker(spec)
	UI.bind(p.Refresh)
	return p
end

-- Item-Provider fuer den Picker
function UI.typeItems(source)
	return function()
		local byKey = {}
		local function get(name)
			local k = name:lower()
			local it = byKey[k]
			if not it then
				local rar = catalogMeta[source][name]
				it = { key = k, name = name, live = 0, rarity = rar ~= nil and tostring(rar) or nil, rank = rarityRank(rar) }
				byKey[k] = it
			end
			return it
		end
		for name in pairs(catalog[source]) do get(name) end
		for _, e in pairs(registry[source]) do
			local it = get(e.species)
			it.live += 1
		end
		return byKey
	end
end

function UI.oreItems()
	local byKey = {}
	local function fromInfo(info)
		local it = byKey[info.key]
		if not it then
			it = {
				key = info.key, name = info.name, live = 0, rarity = info.rarity, rank = info.rank, color = info.color,
				extra = info.chance > 1 and ("1/" .. fmtNum(info.chance)) or nil,
			}
			byKey[info.key] = it
		end
		return it
	end
	for _, info in pairs(oreCatalogItems()) do fromInfo(info) end
	for _, e in pairs(registry.Rock) do
		local seen = {}
		for _, o in ipairs(entryOres(e)) do
			if not seen[o.key] then
				seen[o.key] = true
				local it = fromInfo(o)
				it.live += 1
			end
		end
	end
	return byKey
end

function UI.rescanIfEmpty()
	if regCount.Rock + regCount.Living == 0 and not scanning then rescan() end
end

-- Anti AFK (Player.Idled -> VirtualUser-Klick)
function UI.setAntiAFK(on)
	if UI.afkConn then
		UI.afkConn:Disconnect()
		UI.afkConn = nil
	end
	if on and not destroyed then
		UI.afkConn = player.Idled:Connect(function()
			pcall(function()
				local cam = workspace.CurrentCamera
				VirtualUser:Button2Down(Vector2.zero, cam.CFrame)
				task.wait(1)
				VirtualUser:Button2Up(Vector2.zero, cam.CFrame)
			end)
		end)
	end
end

function UI.modeControl(tab, m, hint)
	local sec = tab:AddSection("Control", true)
	local status = sec:AddParagraph({ Title = "Status: Off", Content = hint .. "\n " })
	local tg = sec:AddToggle({ Title = m.name, Desc = "Start / stop" .. MID .. settings.PanicKey .. " stops everything", Default = false, Callback = function(on)
		if on then
			if not resolveRemote() then
				notify("Encryptix", "ToolActivated remote not found - using the tool fallback.", "warn")
			end
			startMode(m)
		else
			stopMode(m)
		end
	end })
	UI.modes[m.key] = { status = status, toggle = tg, hint = hint }
end

local RARITY_OPTIONS = oreRarityOptions()

-- Mining -------------------------------------------------------------------
do
	local tab = Window:AddTab("Mining")
	local m, cfg = modes.mine, settings.Mine
	UI.modeControl(tab, m, 'Flies to the best rock and swings ToolActivated("Pickaxe").')

	local sec = tab:AddSection("Rocks", true)
	UI.picker(sec, {
		Title = "Rock Types", Desc = "Preferred rock types", Map = cfg.Targets, Items = UI.typeItems("Rock"),
		Empty = "Any", Hint = "all rock types", Sub = "preferred rock types", OnOpen = UI.rescanIfEmpty,
	})
	UI.toggle(sec, "Only Selected Rocks", "Skip rock types that are not selected", cfg, "OnlySelected")
	UI.picker(sec, {
		Title = "Ignore Rocks", Desc = "Never mine these", Map = cfg.Ignore, Items = UI.typeItems("Rock"),
		Empty = "None", Hint = "nothing ignored", Sub = "never mined", OnOpen = UI.rescanIfEmpty,
	})

	sec = tab:AddSection("Ores", true)
	UI.picker(sec, {
		Title = "Ore Types", Desc = "Rocks with these ores are mined first", Map = cfg.OreTargets, Items = UI.oreItems,
		Empty = "Any", Hint = "all ores", Sub = "mined first", OnOpen = UI.rescanIfEmpty,
	})
	UI.toggle(sec, "Only These Ores", "Skip rocks without a selected ore", cfg, "OnlyOres")
	UI.choice(sec, "Min Rarity", "Only rocks with an ore of this rarity or better", cfg, "MinRarity", RARITY_OPTIONS)
	UI.slider(sec, "Rarity Weight", "How many studs further a rock may be per rarity tier", cfg, "RarityWeight", 0, 150, 5)

	sec = tab:AddSection("Speed", true)
	UI.slider(sec, "Swing Interval", "Seconds between pickaxe swings", cfg, "Interval", 0.05, 1.5, 0.05, "s")
	UI.slider(sec, "Parallel Swings", "Swings sent without waiting for the server", cfg, "MaxInFlight", 1, 6, 1)
	UI.slider(sec, "Reach", "Start swinging this close to the rock surface", cfg, "Reach", 1, 12, 0.5)

	sec = tab:AddSection("Position", false)
	UI.slider(sec, "Distance", "Space between you and the rock surface", cfg, "Gap", 0, 6, 0.5)
	UI.slider(sec, "Height", "Offset above the rock center", cfg, "Height", -3, 10, 0.5)
	UI.slider(sec, "Skip After", "Seconds without progress before skipping a rock", cfg, "Timeout", 5, 90, 5, "s")
end

-- Combat -------------------------------------------------------------------
do
	local tab = Window:AddTab("Combat")
	local m, cfg = modes.attack, settings.Attack
	UI.modeControl(tab, m, 'Fights enemies with ToolActivated("Weapon") and dodges their attacks.')

	local sec = tab:AddSection("Enemies", true)
	UI.picker(sec, {
		Title = "Enemy Types", Desc = "Preferred enemies", Map = cfg.Targets, Items = UI.typeItems("Living"),
		Empty = "Any", Hint = "all enemies", Sub = "preferred enemies", OnOpen = UI.rescanIfEmpty,
	})
	UI.toggle(sec, "Only Selected Enemies", "Skip enemy types that are not selected", cfg, "OnlySelected")
	UI.picker(sec, {
		Title = "Ignore Enemies", Desc = "Never attack these", Map = cfg.Ignore, Items = UI.typeItems("Living"),
		Empty = "None", Hint = "nothing ignored", Sub = "never attacked", OnOpen = UI.rescanIfEmpty,
	})

	sec = tab:AddSection("Defense", true)
	UI.choice(sec, "Defense Mode", "Dodge = dash away from every attack" .. MID .. "Parry = block, dodge red attacks", cfg, "Defense", { "Dodge", "Parry", "Off" })
	UI.toggle(sec, "Early Dodge", "Also dodge on attack animations (Dodge mode)", cfg, "AnimDodge")
	UI.slider(sec, "Dodge Speed", "Dash speed while dodging (studs/s)", cfg, "DodgeSpeed", 30, 120, 5)
	UI.slider(sec, "Dodge Distance", "Extra studs away from the attacker", cfg, "DodgeDistance", 4, 30, 1)
	UI.slider(sec, "Dodge Time", "Seconds to stay away after a warning", cfg, "DodgeTime", 0.3, 2, 0.05, "s")
	UI.toggle(sec, "Area Dodge", "Also dodge other enemies attacking nearby", cfg, "AreaDodge")
	UI.slider(sec, "Area Radius", "Range for Area Dodge", cfg, "AreaRadius", 8, 50, 1)
	UI.toggle(sec, "Auto Parry", "Press F when the block cue turns green", cfg, "AutoParry")
	UI.slider(sec, "Parry Delay", "Seconds after the window opens", cfg, "ParryDelay", 0, 0.3, 0.01, "s")
	UI.slider(sec, "Retreat At HP", "Back off below this HP percent (0 = never)", cfg, "RetreatHP", 0, 80, 5, "%")

	sec = tab:AddSection("Positioning", false)
	UI.choice(sec, "Position", "Behind = stay at the enemy's back", cfg, "Position", { "Behind", "Orbit", "Fixed" })
	UI.slider(sec, "Turn Speed", "Degrees per second around the enemy", cfg, "OrbitSpeed", 30, 360, 10)
	UI.slider(sec, "Distance", "Space between you and the enemy", cfg, "Gap", 0, 8, 0.5)
	UI.slider(sec, "Height", "Offset above the enemy center", cfg, "Height", -3, 10, 0.5)

	sec = tab:AddSection("Attack", false)
	UI.slider(sec, "Attack Interval", "Seconds between hits", cfg, "Interval", 0.05, 1.5, 0.05, "s")
	UI.slider(sec, "Parallel Swings", "Swings sent without waiting for the server", cfg, "MaxInFlight", 1, 6, 1)
	UI.slider(sec, "Reach", "Start attacking this close to the enemy", cfg, "Reach", 2, 15, 0.5)
	UI.slider(sec, "Skip After", "Seconds without damage before switching target", cfg, "Timeout", 5, 120, 5, "s")
end

-- ESP ----------------------------------------------------------------------
do
	local tab = Window:AddTab("ESP")
	local cfg = settings.ESP

	local sec = tab:AddSection("Rocks", true)
	UI.toggle(sec, "Rock ESP", "Show rocks with their ores (colored by rarity)", cfg, "Rocks")
	UI.toggle(sec, "Show Ores", "List the best ores under the rock name", cfg, "RockOres")
	UI.toggle(sec, "Only Rocks With Ores", "Hide empty rocks", cfg, "RockOreOnly")
	UI.choice(sec, "Min Rarity", "Only rocks with an ore of this rarity or better", cfg, "RockMinRarity", RARITY_OPTIONS)
	UI.toggle(sec, "Only Selected Ores", "Use the ore selection from the Mining tab", cfg, "RockSelectedOres")

	sec = tab:AddSection("Enemies", true)
	UI.toggle(sec, "Enemy ESP", "Show enemies with name and distance", cfg, "Enemies")
	UI.toggle(sec, "Health Bar", "HP bar and HP numbers", cfg, "EnemyHealth")
	UI.toggle(sec, "Attack Warning", "Turns yellow while the enemy is attacking", cfg, "EnemyThreat")

	sec = tab:AddSection("Players", false)
	UI.toggle(sec, "Player ESP", "Show other players", cfg, "Players")
	UI.toggle(sec, "Health Bar", "HP bar and HP numbers", cfg, "PlayerHealth")

	sec = tab:AddSection("Visuals", true)
	UI.toggle(sec, "Names", "Name above the object", cfg, "Names")
	UI.toggle(sec, "Distance", "Distance in studs", cfg, "Distance")
	UI.toggle(sec, "Highlights", "Colored outline through walls (nearest objects)", cfg, "Highlights")
	UI.toggle(sec, "Boxes", "2D box around each object", cfg, "Boxes")
	UI.toggle(sec, "Tracers", "Line from the screen to each object", cfg, "Tracers")
	UI.choice(sec, "Tracer Origin", "Where the tracer lines start", cfg, "TracerOrigin", { "Bottom", "Center", "Mouse" })

	sec = tab:AddSection("Limits", false)
	UI.slider(sec, "Max Distance", "Hide objects further away", cfg, "MaxDistance", 50, 2000, 25, " studs")
	UI.slider(sec, "Max Objects", "Only the nearest objects are drawn", cfg, "MaxObjects", 5, 120, 5)
	UI.slider(sec, "Max Highlights", "Roblox allows about 30 at once", cfg, "MaxHighlights", 0, 28, 1)
	UI.slider(sec, "Text Size", "Size of the ESP text", cfg, "TextSize", 10, 20, 1)
end

-- Follow -------------------------------------------------------------------
do
	local tab = Window:AddTab("Follow")
	local sec = tab:AddSection("Follow", true)
	local labelToModel, selectedModel, followToggle = {}, nil, nil

	local function targetOptions()
		table.clear(labelToModel)
		local _, _, rp = getCharacterParts()
		local origin = rp and rp.Position or Vector3.zero
		local items = {}
		for model, e in pairs(registry.Living) do
			if model.Parent then
				local p = entryPart(e)
				items[#items + 1] = { model = model, d = p and (p.Position - origin).Magnitude or math.huge }
			end
		end
		table.sort(items, function(a, b) return a.d < b.d end)
		local list = {}
		for i = 1, math.min(#items, 60) do
			local it = items[i]
			local text = string.format("%s  (%s)", it.model.Name, it.d < math.huge and (math.floor(it.d) .. " studs") or "?")
			if labelToModel[text] then text = text .. " #" .. i end
			labelToModel[text] = it.model
			list[#list + 1] = text
		end
		return list
	end

	sec:AddDropdown({
		Title = "Target", Desc = "Nearest enemies first (refreshes when opened)", Options = {}, Placeholder = "Pick a target",
		OnOpen = function(d)
			UI.rescanIfEmpty()
			d:Refresh(targetOptions(), true)
		end,
		Callback = function(_, first)
			selectedModel = first and labelToModel[first] or nil
			if selectedModel and follow.enabled then startFollow(selectedModel) end
		end,
	})
	followToggle = sec:AddToggle({ Title = "Follow", Desc = "Fly to the target and stay above it", Default = false, Callback = function(on)
		if not on then
			stopFollow()
		elseif not selectedModel or not selectedModel.Parent then
			followToggle:Set(false, true)
			notify("Follow", "Pick a target in the dropdown first.", "warn")
		elseif not startFollow(selectedModel) then
			followToggle:Set(false, true)
		end
	end })
	UI.slider(sec, "Height", "Studs above the target", settings, "FollowHeight", 0, 30, 1)

	setFollowToggle = function(on) followToggle:Set(on, true) end
end

-- Settings -----------------------------------------------------------------
do
	local tab = Window:AddTab("Settings")
	local sec = tab:AddSection("Movement", true)
	UI.slider(sec, "Fly Speed", "Studs per second. 26 is safe, higher can trigger anti-teleport", settings, "FlySpeed", 10, 60, 1)
	UI.choice(sec, "Movement", "CFrame = always works" .. MID .. "Velocity = physics based", settings, "Movement", { "CFrame", "Velocity" })
	UI.toggle(sec, "Speed Guard", "Lower the fly speed when the server pulls you back", settings, "SpeedGuard")
	UI.toggle(sec, "Noclip", "Also when not flying", settings, "Noclip", function() updateNoclip() end)

	sec = tab:AddSection("Interface", true)
	UI.slider(sec, "UI Scale", "Size of this window", settings, "UIScale", 0.6, 1.4, 0.05, "x", function(v) Window:SetScale(v) end)
	local kb1 = sec:AddKeybind({ Title = "Toggle UI", Desc = "Show / hide the window", Default = settings.ToggleKey, Callback = function(k)
		settings.ToggleKey = k
		UI.updateFooter()
	end })
	local kb2 = sec:AddKeybind({ Title = "Panic Key", Desc = "Stop every mode at once", Default = settings.PanicKey, Callback = function(k)
		settings.PanicKey = k
		UI.updateFooter()
	end })
	UI.bind(function()
		kb1:Set(settings.ToggleKey, true)
		kb2:Set(settings.PanicKey, true)
		UI.updateFooter()
	end)
	UI.toggle(sec, "Anti AFK", "Prevents the 20 minute idle kick", settings, "AntiAFK", UI.setAntiAFK)

	sec = tab:AddSection("World", true)
	UI.counts = sec:AddParagraph({ Title = "World", Content = "" })
	sec:AddButton({ Title = "Rescan", Desc = "Scan the workspace for rocks and enemies again", Callback = function()
		rescan()
		UI.updateCounts()
	end })
	sec:AddButton({ Title = "Diagnose", Desc = "Print remote, movement, ore and parry info to the Output (F9)", Callback = function()
		UI.runDiagnose()
		notify("Diagnose", "Done. Open the console with F9 (or View > Output in Studio).", "good", 3)
	end })

	sec = tab:AddSection("Script", true)
	sec:AddButton({ Title = "Reset Settings", Desc = "Restore the recommended defaults", Callback = function()
		resetInto(settings, DEFAULTS)
		UI.refreshAll()
		updateNoclip()
		UI.setAntiAFK(settings.AntiAFK)
		Window:SetScale(settings.UIScale)
		notify("Settings", "Recommended defaults restored.", "good", 3)
	end })
	sec:AddButton({ Title = "Unload", Desc = "Stop everything and remove the UI and ESP", Style = "danger", Callback = function()
		Window:Confirm("Unload Encryptix?", "Stops every mode, removes the ESP and closes the interface.", "Unload", function() UI.cleanup() end)
	end })
end

---------------------------------------------------------------------------
-- 10. Status hooks
---------------------------------------------------------------------------

local STATUS_COLOR = { active = T.Good, warn = T.Warn, error = T.Bad, idle = T.Text }

setModeInfo = function(m, msg, kind)
	m.info, m.infoKind = msg, kind
	if m.enabled and not destroyed then Window:SetStatus(m.name .. MID .. msg, kind) end
end

setModeToggle = function(m, on)
	local ui = UI.modes[m.key]
	if ui then ui.toggle:Set(on, true) end
end

refreshHeaderStatus = function()
	if destroyed then return end
	for _, m in pairs(modes) do
		if m.enabled then return end -- Mode-Loop aktualisiert den Status selbst
	end
	if follow.enabled and follow.model then
		Window:SetStatus("Following " .. follow.model.Name, "active")
	else
		Window:SetStatus("Idle", "idle")
	end
end

function UI.updateCounts()
	if UI.counts then
		UI.counts:Set({ Content = regCount.Rock .. " rocks" .. MID .. regCount.Living .. " enemies" .. MID
			.. catalogCount.Rock .. " rock types" .. MID .. catalogCount.Living .. " mob types" .. (scanning and (MID .. "scanning" .. DOTS) or "") })
	end
end

local regQueued = false
onRegistryChanged = function()
	if regQueued or destroyed then return end
	regQueued = true
	task.delay(0.4, function()
		regQueued = false
		if destroyed then return end
		UI.updateCounts()
		if Window.IsPickerOpen() and not scanning then Window.ReloadPicker() end
		if follow.enabled and (not follow.model or not follow.model.Parent) then stopFollow() end
	end)
end

-- Status + Session-Statistik (immer 2 Zeilen, damit nichts springt)
task.spawn(function()
	while not destroyed do
		for key, ui in pairs(UI.modes) do
			local m = modes[key]
			local line1, line2 = ui.hint, " "
			if m.startT then
				local elapsed = (m.enabled and os.clock() or m.stopT or os.clock()) - m.startT
				line1 = string.format("%d %s%s%.1f/min%s%d swings%s%s",
					m.done, m.doneWord, MID, m.done / math.max(elapsed / 60, 1 / 60), MID, m.hits, MID, fmtTime(elapsed))
			end
			if m.enabled then
				local cur = m.current
				line2 = (cur and ("Target: " .. (cur.label or cur.species) .. (m.surf and (MID .. string.format("%.1f", math.max(m.surf, 0)) .. " studs") or "")) or "Target: -")
					.. MID .. settings.FlySpeed .. " studs/s " .. settings.Movement
			end
			ui.status:Set({
				Title = "Status: " .. (m.enabled and (m.info or "Starting") or "Off"),
				Content = line1 .. "\n" .. line2,
				Color = m.enabled and (STATUS_COLOR[m.infoKind or "active"] or STATUS_COLOR.active) or STATUS_COLOR.idle,
			})
		end
		task.wait(0.25)
	end
end)

---------------------------------------------------------------------------
-- 11. Diagnose
---------------------------------------------------------------------------

function UI.runDiagnose()
	print("========== [Encryptix] Diagnose v" .. VERSION .. " ==========")
	local remote = resolveRemote()
	print("Tool remote:", remote and remote:GetFullName() or "NICHT gefunden")
	print("Args:", '"' .. CONFIG.PickaxeArg .. '"', '"' .. CONFIG.WeaponArg .. '"')
	print("UI-Library:", Library.Version or "?")
	print("Movement:", settings.Movement, "| FlySpeed:", settings.FlySpeed, "| Speed Guard:", settings.SpeedGuard,
		"| Rueckteleports:", flight.rubberbands or 0, "| Stuck:", flight.stuck or 0)
	local _, hum, rp = getCharacterParts()
	print("Character:", rp and ("ok, Anchored=" .. tostring(rp.Anchored)) or "fehlt", hum and ("HP " .. math.floor(hum.Health)) or "")
	print("VirtualInputManager:", VIM == nil and "nicht vorhanden" or (vimUsable and "ok" or "blockiert"))
	print("Katalog: " .. catalogCount.Rock .. " Rock-Typen, " .. catalogCount.Living .. " Mob-Typen")
	print("Gespawnt: " .. regCount.Rock .. " Rocks, " .. regCount.Living .. " Enemies")
	local n = 0
	for _ in pairs(oreCatalogItems()) do n += 1 end
	print("Erz-Daten:", OreData and "geladen" or "NICHT geladen", MID .. n .. " Erze" .. MID
		.. "_G.OreKeyData " .. (type(rawget(_G, "OreKeyData")) == "table" and "ok" or "fehlt"))
	local rars = {}
	for _, r in ipairs(oreRarityOptions()) do
		if r ~= "Any" then rars[#rars + 1] = r .. "=" .. tostring(rarityRank(r)) end
	end
	print("Rarities (Rang):", #rars > 0 and table.concat(rars, ", ") or "keine")
	if rp then
		local nearest, nd
		for _, e in pairs(registry.Rock) do
			local p = entryPart(e)
			local d = p and (p.Position - rp.Position).Magnitude
			if d and (not nd or d < nd) then nearest, nd = e, d end
		end
		if nearest then
			local names = {}
			for _, o in ipairs(entryOres(nearest)) do
				names[#names + 1] = o.name .. " [" .. tostring(o.rarity or "-") .. ", 1/" .. fmtNum(o.chance) .. "]"
			end
			local p = entryPart(nearest)
			print("Naechster Rock:", nearest.model:GetFullName(), string.format("(%.0f studs)", nd))
			print("   Haupt-Part:", p and (p:GetFullName() .. " Size " .. tostring(p.Size)) or "-", "| sichtbar:", tostring(isTargetAlive(nearest)))
			print("   Erze:", #names > 0 and table.concat(names, ", ") or "keine sichtbar")
		else
			print("Naechster Rock: keiner registriert (workspace.Rocks pruefen)")
		end
	end
	local hooked = 0
	for _, e in pairs(registry.Living) do
		if e.animConn then hooked += 1 end
	end
	print("Animator-Hooks:", hooked .. "/" .. regCount.Living)
	print("Parry: " .. parryStats.cues .. " Cues, " .. parryStats.parries .. " gedrueckt, Methode: " .. parryStats.method)
	local pr = getParryRemotes()
	print("Parry/Block-Remotes:", #pr)
	for _, r in ipairs(pr) do print("   ", r.ClassName, r:GetFullName()) end
	print("==========================================")
end

---------------------------------------------------------------------------
-- 12. Wiring
---------------------------------------------------------------------------

function UI.cleanup()
	if destroyed then return end
	for _, m in pairs(modes) do
		m.enabled = false
		m.runId += 1
	end
	scanId += 1
	follow.enabled = false
	stopFlight()
	destroyed = true
	stopNoclip()
	UI.setAntiAFK(false)
	for _, src in pairs(registry) do
		for _, e in pairs(src) do unhook(e) end
	end
	for _, c in ipairs(connections) do c:Disconnect() end
	table.clear(connections)
	if highlight then pcall(function() highlight:Destroy() end) end
	pcall(function() ESP.hlFolder:Destroy() end)
	Library:Unload()
	if rawget(_G, "__ENX_CLEANUP") == UI.cleanup then _G.__ENX_CLEANUP = nil end
end
_G.__ENX_CLEANUP = UI.cleanup
Window.OnClose = UI.cleanup

connect(UIS.InputBegan, function(input, processed)
	if processed or Library.Binding or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
	if input.KeyCode == keyOf(settings.ToggleKey) then
		Window:SetVisible(not Window.Visible)
	elseif input.KeyCode == keyOf(settings.PanicKey) then
		stopAll()
		notify("Encryptix", "All modes stopped.", "warn", 2.5)
	end
end)

connect(player.CharacterAdded, function()
	if flight.active then stopFlight() end
	task.defer(updateNoclip)
end)
connect(player.CharacterRemoving, function()
	if flight.active then stopFlight() end
	stopNoclip()
end)

UI.setAntiAFK(settings.AntiAFK)
UI.updateFooter()
refreshHeaderStatus()
rescan()
UI.updateCounts()

notify("Encryptix v" .. VERSION, "Loaded" .. MID .. settings.ToggleKey .. " = UI" .. MID .. settings.PanicKey .. " = stop everything", "good", 5)
print("[Encryptix] v" .. VERSION .. " geladen. " .. settings.ToggleKey .. " = UI, " .. settings.PanicKey .. " = alles stoppen.")
