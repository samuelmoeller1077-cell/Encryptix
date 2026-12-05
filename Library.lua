--[[ Encryptix UI Library v5.0 (Blue)

	Laden (Executor):
		local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/<NAME>/<REPO>/main/Library.lua", true))()

	Design-Regeln, damit nichts springt oder verbuggt:
		- feste Fenstergroesse, eine UIScale passt das Fenster an den Bildschirm an
		- keine UIListLayouts / AutomaticSize: jede Zeile hat eine feste Hoehe,
		  Sections und Seiten werden von Hand positioniert
		- Dropdowns, Picker, Dialog und Tooltip liegen im Fenster selbst
		- alle Verbindungen landen in Library.Connections -> Library:Unload() raeumt alles weg

	API:
		Library:Notify({ Title, Content, Duration, Kind = "info" | "good" | "warn" | "bad" })
		local W = Library:CreateWindow({ Title, Subtitle, Footer, Logo })
		W:SetStatus(text, kind)  W:SetVisible(bool)  W:Minimize(bool)  W:SetScale(n)
		W:Confirm(title, text, okText, onOk)   W.OnClose = function() end
		W.ReloadPicker()  W.IsPickerOpen()
		local Tab = W:AddTab("Name")
		local S = Tab:AddSection("Title", true | false)
		S:AddToggle   { Title, Desc, Default, Callback(v) }               -> :Set(v, silent) :Get()
		S:AddSlider   { Title, Desc, Min, Max, Step, Default, Suffix, Callback(v) }
		S:AddDropdown { Title, Desc, Options, Default, Multi, Placeholder, OnOpen(d), Callback(list, first) }
		S:AddButton   { Title, Desc, Style = "danger", Callback() }
		S:AddParagraph{ Title, Content }                                   -> :Set({ Title, Content, Color })
		S:AddKeybind  { Title, Desc, Default = "RightControl", Callback(name) }
		S:AddPicker   { Title, Desc, Map, Items(), Empty, Hint, Sub, OnOpen() } -> :Refresh()
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")

local Library = { Version = "5.0.0", Guis = {}, Connections = {}, Binding = false }

local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

local T = {
	Bg = rgb(9, 13, 21),
	Panel = rgb(12, 17, 27),
	Card = rgb(16, 22, 34),
	Field = rgb(10, 14, 23),
	Hover = rgb(22, 31, 48),
	Active = rgb(28, 40, 62),
	Line = rgb(30, 41, 62),
	LineHi = rgb(58, 80, 116),
	Text = rgb(228, 235, 248),
	Sub = rgb(130, 146, 174),
	Faint = rgb(80, 94, 122),
	Accent = rgb(62, 138, 255),
	AccentHi = rgb(112, 172, 255),
	AccentDim = rgb(24, 46, 88),
	Off = rgb(34, 46, 68),
	Good = rgb(88, 212, 148),
	Warn = rgb(240, 188, 88),
	Bad = rgb(240, 94, 110),
	White = rgb(255, 255, 255),
	Black = rgb(0, 0, 0),
}
Library.Theme = T

local F = { Regular = Enum.Font.Gotham, Medium = Enum.Font.GothamMedium, Bold = Enum.Font.GothamBold }
Library.Fonts = F

local STATUS = { active = T.Good, good = T.Good, warn = T.Warn, error = T.Bad, bad = T.Bad, idle = T.Sub, info = T.Accent }
Library.StatusColors = STATUS

local MID = "  \u{00B7}  "
local NO_RARITY = "\0none"
local SORTS = { "Rarity", "Name", "Spawned" }

-- wird vom Hauptscript ueberschrieben (Rarity -> Farbe)
function Library.RarityColor(r)
	if r == nil then return T.Faint end
	local k = tostring(r):lower()
	local h = 0
	for i = 1, #k do h = (h * 31 + k:byte(i)) % 360 end
	return Color3.fromHSV(h / 360, 0.45, 0.95)
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function connect(signal, fn)
	local c = signal:Connect(fn)
	Library.Connections[#Library.Connections + 1] = c
	return c
end

local function new(class, props, parent)
	local o = Instance.new(class)
	if props then
		for k, v in pairs(props) do o[k] = v end
	end
	if parent then o.Parent = parent end
	return o
end

local function corner(o, r) return new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end

local function stroke(o, color, transparency, thickness)
	return new("UIStroke", {
		Color = color or T.Line, Transparency = transparency or 0, Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, o)
end

local function pad(o, l, t, r, b)
	return new("UIPadding", {
		PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t),
		PaddingRight = UDim.new(0, r), PaddingBottom = UDim.new(0, b),
	}, o)
end

local function tween(o, props, t, style)
	local tw = TweenService:Create(o, TweenInfo.new(t or 0.16, style or Enum.EasingStyle.Quint, Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function textSize(text, size, font, width)
	local ok, v = pcall(TextService.GetTextSize, TextService, text, size, font, Vector2.new(width or 4000, 4000))
	if ok then return v end
	return Vector2.new(#text * size * 0.55, size)
end

local function label(parent, props)
	local l = new("TextLabel", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Font = F.Medium, TextSize = 13, Text = "",
		TextColor3 = T.Text, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	if props then
		for k, v in pairs(props) do l[k] = v end
	end
	l.Parent = parent
	return l
end

local function hitbox(parent, z)
	return new("TextButton", {
		Name = "Hit", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = z or 1,
	}, parent)
end

local function glyphBar(parent, color, w, h, rot, x, y)
	return new("Frame", {
		BackgroundColor3 = color, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, x or 0, 0.5, y or 0), Size = UDim2.fromOffset(w, h), Rotation = rot or 0,
	}, parent)
end

-- "v"-Pfeil aus zwei Linien (unabhaengig von der Schrift)
local function chevron(parent, color, props)
	local h = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(12, 12) })
	if props then
		for k, v in pairs(props) do h[k] = v end
	end
	glyphBar(h, color, 7, 2, 45, -2, 0)
	glyphBar(h, color, 7, 2, -45, 2, 0)
	h.Parent = parent
	return h
end

local function cross(parent, color, props)
	local h = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(12, 12) })
	if props then
		for k, v in pairs(props) do h[k] = v end
	end
	glyphBar(h, color, 12, 2, 45)
	glyphBar(h, color, 12, 2, -45)
	h.Parent = parent
	return h
end

local function textButton(parent, text, style, props)
	local primary, danger = style == "primary", style == "danger"
	local base = primary and T.Accent or danger and T.Bad or T.Field
	local hover = primary and T.AccentHi or danger and rgb(255, 122, 134) or T.Hover
	local b = new("TextButton", {
		Text = text, Font = F.Bold, TextSize = 12, TextColor3 = (primary or danger) and T.White or T.Text,
		BackgroundColor3 = base, AutoButtonColor = false, BorderSizePixel = 0,
	}, parent)
	if props then
		for k, v in pairs(props) do b[k] = v end
	end
	corner(b, 6)
	if not (primary or danger) then stroke(b, T.Line) end
	connect(b.MouseEnter, function() tween(b, { BackgroundColor3 = hover }, 0.12) end)
	connect(b.MouseLeave, function() tween(b, { BackgroundColor3 = base }, 0.12) end)
	return b
end

-- Zahlen-Animation (fuer Hoehen, die kein Tween koennen)
local function animate(duration, step)
	local t0 = os.clock()
	local conn
	conn = RunService.Heartbeat:Connect(function()
		local a = math.clamp((os.clock() - t0) / duration, 0, 1)
		local ok, stop = pcall(step, 1 - (1 - a) ^ 3)
		if not ok or stop == false or a >= 1 then conn:Disconnect() end
	end)
	return conn
end

local function viewport()
	local cam = workspace.CurrentCamera
	return cam and cam.ViewportSize or Vector2.new(1280, 720)
end

local function trim(s) return (s:match("^%s*(.-)%s*$") or "") end

local function titleCase(s) return (tostring(s):gsub("^%l", string.upper)) end

local function keyName(k)
	if typeof(k) == "EnumItem" then return k.Name end
	return tostring(k or "None")
end

Library.new, Library.corner, Library.stroke, Library.pad = new, corner, stroke, pad
Library.tween, Library.label, Library.textSize, Library.connect = tween, label, textSize, connect

---------------------------------------------------------------------------
-- GUI-Container (gethui > CoreGui > PlayerGui)
---------------------------------------------------------------------------

local function guiParent()
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and typeof(h) == "Instance" then return h end
	local cg
	pcall(function() cg = (cloneref and cloneref(game:GetService("CoreGui"))) or game:GetService("CoreGui") end)
	if cg then
		local probe = Instance.new("Folder")
		local can = pcall(function() probe.Parent = cg end)
		probe:Destroy()
		if can then return cg end
	end
	local lp = Players.LocalPlayer
	return lp and lp:FindFirstChildOfClass("PlayerGui")
end
Library.GuiParent = guiParent

function Library:MakeGui(name, order)
	local sg = new("ScreenGui", {
		Name = name, ResetOnSpawn = false, IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = order or 50,
	})
	pcall(function()
		if syn and syn.protect_gui then syn.protect_gui(sg) end
	end)
	local parent = guiParent()
	local old = parent and parent:FindFirstChild(name)
	if old and old:IsA("ScreenGui") then pcall(function() old:Destroy() end) end
	if not (parent and pcall(function() sg.Parent = parent end)) then
		sg.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	end
	self.Guis[#self.Guis + 1] = sg
	return sg
end

function Library:Unload()
	for _, c in ipairs(self.Connections) do pcall(function() c:Disconnect() end) end
	table.clear(self.Connections)
	for _, g in ipairs(self.Guis) do pcall(function() g:Destroy() end) end
	table.clear(self.Guis)
end

---------------------------------------------------------------------------
-- Notifications (unten rechts, gestapelt)
---------------------------------------------------------------------------

local notify = { list = {} }
local NOTE_W = 300

local function notifyHolder()
	if notify.holder and notify.holder.Parent and notify.holder.Parent.Parent then return notify.holder end
	local gui = Library:MakeGui("ENX_Notify", 300)
	notify.holder = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1), Size = UDim2.fromScale(1, 1),
	}, gui)
	notify.scale = new("UIScale", {}, notify.holder)
	local function fit()
		local v = viewport()
		notify.scale.Scale = math.clamp(math.min(v.X / 1100, v.Y / 620), 0.6, 1)
	end
	fit()
	if workspace.CurrentCamera then
		connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), fit)
	end
	return notify.holder
end

local function restackNotes()
	local y = -16
	for _, it in ipairs(notify.list) do
		tween(it.card, { Position = UDim2.new(1, -16, 1, y) }, 0.25)
		y -= it.h + 8
	end
end

function Library:Notify(cfg)
	cfg = cfg or {}
	local title = tostring(cfg.Title or "Encryptix")
	local content = tostring(cfg.Content or cfg.Description or "")
	local duration = tonumber(cfg.Duration or cfg.Delay) or 4
	local color = STATUS[cfg.Kind or "info"] or T.Accent
	local ok, holder = pcall(notifyHolder)
	if not ok or not holder then return end

	local textW = NOTE_W - 34
	local ch = content ~= "" and math.ceil(textSize(content, 12, F.Regular, textW).Y) or 0
	local h = 12 + 16 + (ch > 0 and (4 + ch) or 0) + 14
	local card = new("Frame", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, NOTE_W + 40, 1, -16), Size = UDim2.fromOffset(NOTE_W, h),
		BackgroundColor3 = T.Panel, BorderSizePixel = 0,
	}, holder)
	corner(card, 8)
	stroke(card, T.Line)
	new("Frame", { BackgroundColor3 = color, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 10), Size = UDim2.new(0, 3, 1, -20) }, card)
	label(card, { Text = title, Font = F.Bold, TextSize = 13, Position = UDim2.fromOffset(16, 12), Size = UDim2.new(1, -32, 0, 16) })
	if ch > 0 then
		label(card, {
			Text = content, Font = F.Regular, TextSize = 12, TextColor3 = T.Sub, TextWrapped = true,
			TextTruncate = Enum.TextTruncate.None, TextYAlignment = Enum.TextYAlignment.Top,
			Position = UDim2.fromOffset(16, 32), Size = UDim2.new(1, -34, 0, ch),
		})
	end
	local timeBar = new("Frame", {
		BackgroundColor3 = color, BackgroundTransparency = 0.35, BorderSizePixel = 0,
		Position = UDim2.new(0, 10, 1, -3), Size = UDim2.new(1, -20, 0, 2),
	}, card)

	local item = { card = card, h = h, alive = true }
	table.insert(notify.list, 1, item)
	while #notify.list > 5 do
		local last = table.remove(notify.list)
		last.alive = false
		pcall(function() last.card:Destroy() end)
	end
	restackNotes()
	tween(timeBar, { Size = UDim2.new(0, 0, 0, 2) }, duration, Enum.EasingStyle.Linear)

	local function close()
		if not item.alive then return end
		item.alive = false
		local i = table.find(notify.list, item)
		if i then table.remove(notify.list, i) end
		restackNotes()
		tween(card, { Position = UDim2.new(1, NOTE_W + 40, 1, card.Position.Y.Offset) }, 0.25)
		task.delay(0.3, function() pcall(function() card:Destroy() end) end)
	end
	hitbox(card, 2).Activated:Connect(close)
	task.delay(duration, close)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local WIN_W, WIN_H = 690, 460
local SIDE_W, TOP_H = 160, 48
local CONTENT_W = WIN_W - SIDE_W
local PAGE_PAD, SEC_GAP, SEC_X = 12, 10, 12
local SEC_W = CONTENT_W - SEC_X - 16
local HEADER_H = 40
local P = 14 -- Innenabstand der Zeilen
local ROW_TEXT_W = SEC_W - P * 2

function Library:CreateWindow(cfg)
	cfg = cfg or {}
	local W = { Tabs = {}, Visible = true, Minimized = false, ScaleMult = 1 }
	local gui = self:MakeGui("ENX_Window", 100)
	W.Gui = gui

	local vp = viewport()
	local root = new("Frame", {
		Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(math.floor(vp.X / 2), math.floor(vp.Y / 2)),
		Size = UDim2.fromOffset(WIN_W, WIN_H), BackgroundColor3 = T.Bg, BorderSizePixel = 0, Active = true, ClipsDescendants = true,
	}, gui)
	corner(root, 10)
	stroke(root, T.Line)
	local scale = new("UIScale", {}, root)
	W.Root = root

	local function clampPos(x, y)
		local v = viewport()
		local s = scale.Scale
		local hw, hh = WIN_W * s / 2, WIN_H * s / 2
		x = math.clamp(x, -hw + 120, v.X + hw - 120)
		y = math.clamp(y, hh, math.max(hh, v.Y + hh - TOP_H * s))
		return UDim2.fromOffset(math.floor(x), math.floor(y))
	end

	function W:SetScale(mult)
		W.ScaleMult = tonumber(mult) or W.ScaleMult
		local v = viewport()
		local fit = math.min((v.X - 24) / WIN_W, (v.Y - 24) / WIN_H, 1)
		scale.Scale = math.clamp(fit * W.ScaleMult, 0.4, 1.6)
		root.Position = clampPos(root.Position.X.Offset, root.Position.Y.Offset)
	end
	W:SetScale(cfg.Scale or 1)
	if workspace.CurrentCamera then
		connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), function() W:SetScale() end)
	end

	-- Topbar ----------------------------------------------------------------
	local top = new("Frame", { Name = "Top", BackgroundColor3 = T.Panel, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, TOP_H) }, root)
	new("Frame", { BackgroundColor3 = T.Line, BorderSizePixel = 0, Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1) }, top)
	-- Logo: eigenes Bild (cfg.LogoImage = "rbxassetid://...") oder runder "E"-Kreis im gleichen Stil
	local logo = new("Frame", { BackgroundColor3 = rgb(6, 10, 22), BorderSizePixel = 0, Position = UDim2.fromOffset(13, 10), Size = UDim2.fromOffset(28, 28) }, top)
	corner(logo, 14)
	if cfg.LogoImage and cfg.LogoImage ~= "" then
		logo.BackgroundTransparency = 1
		local img = new("ImageLabel", { BackgroundTransparency = 1, Image = cfg.LogoImage, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Fit }, logo)
		corner(img, 14)
	else
		stroke(logo, T.Accent, 0, 2)
		new("UIGradient", { Color = ColorSequence.new(rgb(14, 28, 64), rgb(5, 8, 18)), Rotation = 45 }, logo)
		label(logo, { Text = cfg.Logo or "E", Font = Enum.Font.GothamBlack, TextSize = 16, TextColor3 = T.Accent, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) })
	end
	label(top, { Text = cfg.Title or "Encryptix", Font = F.Bold, TextSize = 15, Position = UDim2.fromOffset(50, 9), Size = UDim2.fromOffset(180, 17) })
	label(top, { Text = cfg.Subtitle or "", Font = F.Medium, TextSize = 11, TextColor3 = T.Sub, Position = UDim2.fromOffset(50, 27), Size = UDim2.fromOffset(180, 13) })

	local pill = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -86, 0.5, 0), Size = UDim2.fromOffset(250, 28),
		BackgroundColor3 = T.Field, BorderSizePixel = 0,
	}, top)
	corner(pill, 14)
	stroke(pill, T.Line)
	local statusDot = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 12, 0.5, 0), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = T.Sub, BorderSizePixel = 0 }, pill)
	corner(statusDot, 4)
	local statusText = label(pill, { Text = "Idle", TextSize = 12, Position = UDim2.fromOffset(28, 0), Size = UDim2.new(1, -40, 1, 0) })

	local function topButton(x, danger)
		local b = new("TextButton", {
			Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, x, 0.5, 0),
			Size = UDim2.fromOffset(30, 30), BackgroundColor3 = danger and T.Bad or T.Hover, BackgroundTransparency = 1, BorderSizePixel = 0,
		}, top)
		corner(b, 7)
		connect(b.MouseEnter, function() tween(b, { BackgroundTransparency = danger and 0.2 or 0 }, 0.12) end)
		connect(b.MouseLeave, function() tween(b, { BackgroundTransparency = 1 }, 0.12) end)
		return b
	end
	local closeBtn = topButton(-12, true)
	cross(closeBtn, T.Text, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) })
	local minBtn = topButton(-46, false)
	glyphBar(minBtn, T.Text, 12, 2)

	-- Ziehen (nur der linke Teil der Topbar, damit Buttons nicht stoeren)
	local handle = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -350, 1, 0) }, top)
	local drag
	connect(handle.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			drag = { start = input.Position, pos = root.Position }
		end
	end)
	connect(UIS.InputChanged, function(input)
		if drag and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - drag.start
			root.Position = clampPos(drag.pos.X.Offset + d.X, drag.pos.Y.Offset + d.Y)
		end
	end)
	connect(UIS.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then drag = nil end
	end)

	-- Sidebar ---------------------------------------------------------------
	local side = new("Frame", { BackgroundColor3 = T.Panel, BorderSizePixel = 0, Position = UDim2.fromOffset(0, TOP_H), Size = UDim2.new(0, SIDE_W, 1, -TOP_H) }, root)
	new("Frame", { BackgroundColor3 = T.Line, BorderSizePixel = 0, Position = UDim2.new(1, -1, 0, 0), Size = UDim2.new(0, 1, 1, 0) }, side)
	local tabHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 12), Size = UDim2.new(1, -20, 1, -60) }, side)
	local indicator = new("Frame", { BackgroundColor3 = T.Accent, BorderSizePixel = 0, Size = UDim2.fromOffset(3, 18), Position = UDim2.fromOffset(0, 8), Visible = false, ZIndex = 3 }, tabHolder)
	corner(indicator, 2)
	W.Footer = label(side, {
		Text = cfg.Footer or "", Font = F.Medium, TextSize = 11, TextColor3 = T.Faint, TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None, TextYAlignment = Enum.TextYAlignment.Bottom,
		Position = UDim2.new(0, 16, 1, -44), Size = UDim2.new(1, -28, 0, 32),
	})

	local content = new("Frame", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(SIDE_W, TOP_H), Size = UDim2.new(1, -SIDE_W, 1, -TOP_H), ClipsDescendants = true,
	}, root)

	-- Tooltip ---------------------------------------------------------------
	local tip = label(root, {
		Font = F.Regular, TextSize = 12, BackgroundColor3 = T.Panel, BackgroundTransparency = 0, TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 50, Visible = false,
	})
	corner(tip, 6)
	stroke(tip, T.LineHi)
	pad(tip, 8, 6, 8, 6)
	local tipToken = 0

	local function moveTip()
		if not tip.Visible then return end
		local s = scale.Scale
		local rel = (UIS:GetMouseLocation() - root.AbsolutePosition) / s
		local tw, th = tip.Size.X.Offset, tip.Size.Y.Offset
		local x = math.clamp(rel.X + 14, 4, WIN_W - tw - 4)
		local y = rel.Y + 18
		if y + th > WIN_H - 4 then y = rel.Y - th - 8 end
		tip.Position = UDim2.fromOffset(x, y)
	end

	local function showTip(text, delay)
		tipToken += 1
		local my = tipToken
		task.delay(delay or 0.4, function()
			if my ~= tipToken or not root.Parent then return end
			local s = textSize(text, 12, F.Regular, 280)
			tip.Text = text
			tip.Size = UDim2.fromOffset(math.ceil(math.min(s.X, 280)) + 18, math.ceil(s.Y) + 14)
			tip.Visible = true
			moveTip()
		end)
	end

	local function hideTip()
		tipToken += 1
		tip.Visible = false
	end
	connect(UIS.InputChanged, function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement then moveTip() end
	end)

	-- Dropdown-Popup --------------------------------------------------------
	local block = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = 20, Visible = false,
	}, root)
	local pop = { rows = {} }
	pop.frame = new("Frame", { BackgroundColor3 = T.Card, BorderSizePixel = 0, ZIndex = 21, Visible = false, ClipsDescendants = true }, root)
	corner(pop.frame, 8)
	stroke(pop.frame, T.LineHi)
	pop.search = new("TextBox", {
		Font = F.Medium, TextSize = 12, Text = "", PlaceholderText = "Search...", PlaceholderColor3 = T.Faint, TextColor3 = T.Text,
		TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = T.Field, BorderSizePixel = 0, ClearTextOnFocus = false,
		Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 0, 28),
	}, pop.frame)
	corner(pop.search, 6)
	stroke(pop.search, T.Line)
	pad(pop.search, 9, 0, 9, 0)
	pop.list = new("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = T.LineHi,
		CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
	}, pop.frame)
	pop.empty = label(pop.list, { Text = "No matches", TextColor3 = T.Faint, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 28), Visible = false })

	local renderPopup

	local function closePopup()
		local d = pop.d
		if not d then return end
		pop.d = nil
		pop.frame.Visible = false
		block.Visible = false
		pcall(d._setOpen, d, false)
	end
	W.ClosePopup = closePopup

	local function makePopRow(i)
		local r = {}
		r.frame = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundColor3 = T.Hover, BackgroundTransparency = 1, BorderSizePixel = 0,
			Size = UDim2.new(1, -6, 0, 26),
		}, pop.list)
		corner(r.frame, 5)
		r.text = label(r.frame, { TextSize = 12, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -40, 1, 0) })
		r.box = new("Frame", {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(14, 14),
			BackgroundColor3 = T.Field, BorderSizePixel = 0,
		}, r.frame)
		r.boxCorner = corner(r.box, 4)
		r.boxStroke = stroke(r.box, T.LineHi)
		r.fill = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(6, 6),
			BackgroundColor3 = T.White, BorderSizePixel = 0, Visible = false,
		}, r.box)
		r.fillCorner = corner(r.fill, 2)
		connect(r.frame.MouseEnter, function() r.frame.BackgroundTransparency = 0 end)
		connect(r.frame.MouseLeave, function() r.frame.BackgroundTransparency = 1 end)
		connect(r.frame.Activated, function()
			local d = pop.d
			if not d or r.opt == nil then return end
			if d.Multi then
				d:Toggle(r.opt)
				renderPopup()
			else
				d:Set(r.opt)
				closePopup()
			end
		end)
		pop.rows[i] = r
		return r
	end

	renderPopup = function()
		local d = pop.d
		if not d then return end
		local q = trim(pop.search.Text):lower()
		local list = {}
		for _, opt in ipairs(d.Options) do
			if q == "" or tostring(opt):lower():find(q, 1, true) then list[#list + 1] = opt end
		end
		for i, opt in ipairs(list) do
			local r = pop.rows[i] or makePopRow(i)
			local on = d:IsSelected(opt)
			r.opt = opt
			r.frame.Visible = true
			r.frame.Position = UDim2.fromOffset(0, (i - 1) * 28)
			r.text.Text = tostring(opt)
			r.text.TextColor3 = on and T.Text or T.Sub
			r.text.Font = on and F.Bold or F.Medium
			r.boxCorner.CornerRadius = UDim.new(0, d.Multi and 4 or 7)
			r.fillCorner.CornerRadius = UDim.new(0, d.Multi and 2 or 3)
			r.box.BackgroundColor3 = on and T.Accent or T.Field
			r.boxStroke.Color = on and T.Accent or T.LineHi
			r.fill.Visible = on
		end
		for i = #list + 1, #pop.rows do
			pop.rows[i].opt = nil
			pop.rows[i].frame.Visible = false
		end
		pop.empty.Visible = #list == 0
		pop.list.CanvasSize = UDim2.fromOffset(0, math.max(#list, 1) * 28)
	end
	connect(pop.search:GetPropertyChangedSignal("Text"), function() renderPopup() end)
	connect(block.Activated, closePopup)

	local function openDropdown(d)
		if pop.d == d then
			closePopup()
			return
		end
		closePopup()
		hideTip()
		pop.d = d
		local s = scale.Scale
		local rel = (d.Button.AbsolutePosition - root.AbsolutePosition) / s
		local bw, bh = d.Button.AbsoluteSize.X / s, d.Button.AbsoluteSize.Y / s
		local useSearch = #d.Options > 7
		local rowsH = math.min(math.max(#d.Options, 1), 8) * 28
		local h = rowsH + 8 + (useSearch and 36 or 0)
		local w = math.max(bw, 200)
		local x = math.clamp(rel.X + bw - w, 8, WIN_W - w - 8)
		local y = rel.Y + bh + 4
		if y + h > WIN_H - 8 then y = math.max(TOP_H + 4, rel.Y - h - 4) end
		pop.frame.Position = UDim2.fromOffset(x, y)
		pop.search.Visible = useSearch
		pop.search.Text = ""
		pop.list.Position = UDim2.fromOffset(4, useSearch and 40 or 4)
		pop.list.Size = UDim2.new(1, -6, 1, useSearch and -44 or -8)
		pop.list.CanvasPosition = Vector2.zero
		block.Visible = true
		pop.frame.Visible = true
		renderPopup()
		pop.frame.Size = UDim2.fromOffset(w, math.min(h, 16))
		tween(pop.frame, { Size = UDim2.fromOffset(w, h) }, 0.18)
		pcall(d._setOpen, d, true)
	end

	-- Dialog ----------------------------------------------------------------
	local dlg = {}
	dlg.back = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = T.Black, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = 40, Visible = false,
	}, root)
	dlg.box = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(340, 150),
		BackgroundColor3 = T.Panel, BorderSizePixel = 0, ZIndex = 41, Visible = false,
	}, root)
	corner(dlg.box, 10)
	stroke(dlg.box, T.LineHi)
	dlg.title = label(dlg.box, { Font = F.Bold, TextSize = 15, Position = UDim2.fromOffset(18, 16), Size = UDim2.new(1, -36, 0, 18) })
	dlg.text = label(dlg.box, {
		Font = F.Regular, TextSize = 12, TextColor3 = T.Sub, TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
		TextYAlignment = Enum.TextYAlignment.Top, Position = UDim2.fromOffset(18, 42), Size = UDim2.new(1, -36, 0, 52),
	})
	dlg.cancel = textButton(dlg.box, "Cancel", nil, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -112, 1, -14), Size = UDim2.fromOffset(90, 30) })
	dlg.ok = textButton(dlg.box, "OK", "danger", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -14), Size = UDim2.fromOffset(90, 30) })

	local function closeDialog()
		dlg.onOk = nil
		dlg.box.Visible = false
		tween(dlg.back, { BackgroundTransparency = 1 }, 0.15)
		task.delay(0.15, function()
			if not dlg.box.Visible then dlg.back.Visible = false end
		end)
	end

	function W:Confirm(title, text, okText, onOk)
		closePopup()
		dlg.title.Text = title or "Confirm"
		dlg.text.Text = text or ""
		dlg.ok.Text = okText or "OK"
		dlg.onOk = onOk
		dlg.back.Visible = true
		dlg.box.Visible = true
		tween(dlg.back, { BackgroundTransparency = 0.45 }, 0.15)
	end
	connect(dlg.back.Activated, closeDialog)
	connect(dlg.cancel.Activated, closeDialog)
	connect(dlg.ok.Activated, function()
		local fn = dlg.onOk
		closeDialog()
		if fn then task.spawn(fn) end
	end)

	-- Picker (Suche, Rarity-Chips, Sortierung, All / None) -------------------
	local PW, PH = WIN_W - 40, WIN_H - 40
	local pk = { open = false, rows = {}, chips = {}, rarity = {}, liveOnly = false, sort = "Rarity", items = {} }
	pk.back = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = T.Black, BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ZIndex = 30, Visible = false,
	}, root)
	pk.frame = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(PW, PH),
		BackgroundColor3 = T.Panel, BorderSizePixel = 0, ZIndex = 31, Visible = false,
	}, root)
	corner(pk.frame, 10)
	stroke(pk.frame, T.LineHi)
	pk.title = label(pk.frame, { Font = F.Bold, TextSize = 15, Position = UDim2.fromOffset(16, 14), Size = UDim2.new(1, -130, 0, 18) })
	pk.sub = label(pk.frame, { Font = F.Medium, TextSize = 11, TextColor3 = T.Sub, Position = UDim2.fromOffset(16, 34), Size = UDim2.new(1, -130, 0, 14) })
	pk.done = textButton(pk.frame, "Done", "primary", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 14), Size = UDim2.fromOffset(84, 30) })
	pk.none = textButton(pk.frame, "None", nil, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 58), Size = UDim2.fromOffset(56, 30) })
	pk.all = textButton(pk.frame, "All", nil, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -78, 0, 58), Size = UDim2.fromOffset(56, 30) })
	pk.sortBtn = textButton(pk.frame, "Sort: Rarity", nil, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -140, 0, 58), Size = UDim2.fromOffset(110, 30) })
	pk.search = new("TextBox", {
		Font = F.Medium, TextSize = 12, Text = "", PlaceholderText = "Search name or rarity...", PlaceholderColor3 = T.Faint,
		TextColor3 = T.Text, TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = T.Field, BorderSizePixel = 0,
		ClearTextOnFocus = false, Position = UDim2.fromOffset(16, 58), Size = UDim2.new(1, -(16 + 256 + 8), 0, 30),
	}, pk.frame)
	corner(pk.search, 6)
	local searchStroke = stroke(pk.search, T.Line)
	pad(pk.search, 10, 0, 10, 0)
	connect(pk.search.Focused, function() searchStroke.Color = T.Accent end)
	connect(pk.search.FocusLost, function() searchStroke.Color = T.Line end)
	pk.chipBox = new("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(16, 96), Size = UDim2.new(1, -32, 0, 26),
		ScrollBarThickness = 0, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.X,
	}, pk.frame)
	pk.list = new("ScrollingFrame", {
		BackgroundColor3 = T.Field, BorderSizePixel = 0, Position = UDim2.fromOffset(16, 130), Size = UDim2.new(1, -32, 1, -130 - 34),
		ScrollBarThickness = 3, ScrollBarImageColor3 = T.LineHi, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
	}, pk.frame)
	corner(pk.list, 8)
	stroke(pk.list, T.Line)
	pk.empty = label(pk.list, { TextXAlignment = Enum.TextXAlignment.Center, TextSize = 12, TextColor3 = T.Faint, Size = UDim2.new(1, 0, 0, 40), Visible = false })
	pk.footer = label(pk.frame, {
		Font = F.Medium, TextSize = 11, TextColor3 = T.Faint, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -10), Size = UDim2.new(1, -32, 0, 14),
	})

	local renderPicker

	local function pickerCount()
		local n = 0
		for _, on in pairs(pk.spec.Map) do
			if on then n += 1 end
		end
		return n
	end

	local function updatePickerHeader()
		local n = pickerCount()
		pk.sub.Text = (n == 0 and ("Nothing selected" .. MID .. (pk.spec.Hint or "")) or (n .. " selected")) .. MID .. (pk.spec.Sub or "")
		pk.sortBtn.Text = "Sort: " .. pk.sort
	end

	local function paintPickRow(r)
		local it = r.item
		local on = pk.spec.Map[it.key] == true
		local rc = Library.RarityColor
		r.frame.BackgroundColor3 = on and T.AccentDim or T.Hover
		r.frame.BackgroundTransparency = on and 0.25 or (r.hover and 0.2 or 1)
		r.box.BackgroundColor3 = on and T.Accent or T.Field
		r.boxStroke.Color = on and T.Accent or T.LineHi
		r.fill.Visible = on
		r.dot.Visible = it.rarity ~= nil or it.color ~= nil
		r.dot.BackgroundColor3 = it.color or rc(it.rarity)
		r.name.Text = it.name
		r.name.TextColor3 = on and T.Text or rgb(196, 206, 224)
		r.rar.Text = it.rarity or ""
		r.rar.TextColor3 = rc(it.rarity)
		r.extra.Text = it.extra or ""
		r.live.Text = it.live > 0 and (it.live .. " live") or "-"
		r.live.TextColor3 = it.live > 0 and T.Good or T.Faint
	end

	local function makePickRow(i)
		local fr = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundColor3 = T.Hover, BackgroundTransparency = 1, BorderSizePixel = 0,
			Position = UDim2.fromOffset(4, 4 + (i - 1) * 32), Size = UDim2.new(1, -12, 0, 30),
		}, pk.list)
		corner(fr, 6)
		local r = { frame = fr }
		r.box = new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 10, 0.5, 0), Size = UDim2.fromOffset(16, 16),
			BackgroundColor3 = T.Field, BorderSizePixel = 0,
		}, fr)
		corner(r.box, 4)
		r.boxStroke = stroke(r.box, T.LineHi)
		r.fill = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(8, 8),
			BackgroundColor3 = T.White, BorderSizePixel = 0, Visible = false,
		}, r.box)
		corner(r.fill, 2)
		r.dot = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 36, 0.5, 0), Size = UDim2.fromOffset(8, 8), BorderSizePixel = 0 }, fr)
		corner(r.dot, 4)
		r.name = label(fr, { TextSize = 13, Position = UDim2.fromOffset(52, 0), Size = UDim2.new(1, -52 - 250, 1, 0) })
		r.rar = label(fr, { Font = F.Bold, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -142, 0, 0), Size = UDim2.fromOffset(104, 30) })
		r.extra = label(fr, { TextSize = 11, TextColor3 = T.Faint, TextXAlignment = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -76, 0, 0), Size = UDim2.fromOffset(60, 30) })
		r.live = label(fr, { TextSize = 11, TextXAlignment = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.fromOffset(60, 30) })
		connect(fr.MouseEnter, function()
			r.hover = true
			if r.item then paintPickRow(r) end
		end)
		connect(fr.MouseLeave, function()
			r.hover = false
			if r.item then paintPickRow(r) end
		end)
		connect(fr.Activated, function()
			local it = r.item
			if not it or not pk.spec then return end
			local map = pk.spec.Map
			map[it.key] = (not map[it.key]) or nil
			paintPickRow(r)
			updatePickerHeader()
		end)
		pk.rows[i] = r
		return r
	end

	local function visibleItems()
		local q = trim(pk.search.Text):lower()
		local hasRarity = next(pk.rarity) ~= nil
		local list = {}
		for _, it in ipairs(pk.items) do
			local ok = not (pk.liveOnly and it.live <= 0)
			if ok and hasRarity and not pk.rarity[it.rarity or NO_RARITY] then ok = false end
			if ok and q ~= "" and not it.lname:find(q, 1, true) and not (it.rarity and it.rarity:lower():find(q, 1, true)) then ok = false end
			if ok then list[#list + 1] = it end
		end
		local sort = pk.sort
		table.sort(list, function(a, b)
			if sort == "Rarity" then
				local ra, rb = a.rank or -1, b.rank or -1
				if ra ~= rb then return ra > rb end
			elseif sort == "Spawned" then
				if a.live ~= b.live then return a.live > b.live end
			end
			return a.lname < b.lname
		end)
		return list
	end

	renderPicker = function()
		if not pk.open then return end
		local list = visibleItems()
		for i, it in ipairs(list) do
			local r = pk.rows[i] or makePickRow(i)
			r.item = it
			r.frame.Visible = true
			paintPickRow(r)
		end
		for i = #list + 1, #pk.rows do
			pk.rows[i].item = nil
			pk.rows[i].frame.Visible = false
		end
		pk.empty.Visible = #list == 0
		pk.empty.Text = (pk.spec.IsBusy and pk.spec.IsBusy()) and "Scanning..." or "Nothing matches the filters"
		pk.list.CanvasSize = UDim2.fromOffset(0, 8 + #list * 32)
		pk.footer.Text = "Showing " .. #list .. " of " .. #pk.items .. MID .. "click a row to toggle" .. MID .. "All / None only affect visible rows"
		updatePickerHeader()
	end

	local function makeChip(text, color, isOn, onClick, x)
		local w = math.ceil(textSize(text, 11, F.Bold).X) + 24
		local b = new("TextButton", {
			AutoButtonColor = false, BorderSizePixel = 0, Font = F.Bold, TextSize = 11, Text = text,
			Position = UDim2.fromOffset(x, 1), Size = UDim2.fromOffset(w, 24),
		}, pk.chipBox)
		corner(b, 12)
		local s = stroke(b, color)
		local on = isOn
		local function paint()
			b.BackgroundColor3 = on and color or T.Field
			b.TextColor3 = on and T.Bg or color
			s.Transparency = on and 1 or 0.4
		end
		paint()
		connect(b.Activated, function()
			on = not on
			paint()
			onClick(on)
		end)
		pk.chips[#pk.chips + 1] = b
		return w
	end

	local function buildChips()
		for _, c in ipairs(pk.chips) do c:Destroy() end
		table.clear(pk.chips)
		local x = 0
		x += makeChip("Spawned only", T.Good, pk.liveOnly, function(on)
			pk.liveOnly = on
			renderPicker()
		end, x) + 6
		local counts, ranks, hasNone = {}, {}, false
		for _, it in ipairs(pk.items) do
			if it.rarity then
				counts[it.rarity] = (counts[it.rarity] or 0) + 1
				ranks[it.rarity] = it.rank or 0
			else
				hasNone = true
			end
		end
		local list = {}
		for r in pairs(counts) do list[#list + 1] = r end
		table.sort(list, function(a, b) return ranks[a] < ranks[b] end)
		for _, r in ipairs(list) do
			x += makeChip(r .. "  " .. counts[r], Library.RarityColor(r), pk.rarity[r] == true, function(on)
				pk.rarity[r] = on or nil
				renderPicker()
			end, x) + 6
		end
		if hasNone and #list > 0 then
			x += makeChip("No rarity", T.Sub, pk.rarity[NO_RARITY] == true, function(on)
				pk.rarity[NO_RARITY] = on or nil
				renderPicker()
			end, x) + 6
		end
		pk.chipBox.CanvasSize = UDim2.fromOffset(x, 0)
	end

	local function reloadPicker()
		if not pk.open then return end
		local ok, byKey = pcall(pk.spec.Items)
		if not ok or type(byKey) ~= "table" then byKey = {} end
		for k, on in pairs(pk.spec.Map) do
			if on and not byKey[k] then byKey[k] = { key = k, name = titleCase(k), live = 0 } end
		end
		local items = {}
		for k, it in pairs(byKey) do
			it.key = it.key or k
			it.name = tostring(it.name or k)
			it.lname = it.name:lower()
			it.live = it.live or 0
			items[#items + 1] = it
		end
		pk.items = items
		buildChips()
		renderPicker()
	end

	local function closePicker()
		if not pk.open then return end
		pk.open = false
		pk.frame.Visible = false
		tween(pk.back, { BackgroundTransparency = 1 }, 0.15)
		task.delay(0.15, function()
			if not pk.open then pk.back.Visible = false end
		end)
		local spec = pk.spec
		if spec and spec._onClose then pcall(spec._onClose) end
	end

	function W:OpenPicker(spec)
		closePopup()
		hideTip()
		pk.spec = spec
		pk.open = true
		pk.liveOnly = false
		table.clear(pk.rarity)
		pk.title.Text = spec.Title or ""
		pk.search.Text = ""
		pk.list.CanvasPosition = Vector2.zero
		pk.chipBox.CanvasPosition = Vector2.zero
		pk.back.Visible = true
		pk.frame.Visible = true
		tween(pk.back, { BackgroundTransparency = 0.45 }, 0.15)
		pk.frame.Size = UDim2.fromOffset(PW - 24, PH - 16)
		tween(pk.frame, { Size = UDim2.fromOffset(PW, PH) }, 0.2)
		reloadPicker()
	end

	local searchToken = 0
	connect(pk.search:GetPropertyChangedSignal("Text"), function()
		searchToken += 1
		local my = searchToken
		task.delay(0.12, function()
			if my == searchToken then renderPicker() end
		end)
	end)
	connect(pk.done.Activated, closePicker)
	connect(pk.back.Activated, closePicker)
	connect(pk.sortBtn.Activated, function()
		local i = table.find(SORTS, pk.sort) or 1
		pk.sort = SORTS[i % #SORTS + 1]
		renderPicker()
	end)
	connect(pk.all.Activated, function()
		for _, it in ipairs(visibleItems()) do pk.spec.Map[it.key] = true end
		renderPicker()
	end)
	connect(pk.none.Activated, function()
		for _, it in ipairs(visibleItems()) do pk.spec.Map[it.key] = nil end
		renderPicker()
	end)

	W.ReloadPicker = reloadPicker
	function W.IsPickerOpen() return pk.open end

	-- Minimiert: kleine Pille oben in der Mitte -------------------------------
	local mini = new("TextButton", {
		Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 14),
		Size = UDim2.fromOffset(150, 36), BackgroundColor3 = T.Panel, BorderSizePixel = 0, Visible = false,
	}, gui)
	corner(mini, 18)
	stroke(mini, T.Accent, 0.2)
	local miniDot = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 14, 0.5, 0), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = T.Sub, BorderSizePixel = 0 }, mini)
	corner(miniDot, 4)
	label(mini, { Text = cfg.Title or "Encryptix", Font = F.Bold, TextSize = 13, Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -40, 1, 0) })
	local miniDrag
	connect(mini.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			miniDrag = { start = input.Position, pos = mini.Position, moved = false }
		end
	end)
	connect(UIS.InputChanged, function(input)
		if miniDrag and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - miniDrag.start
			if d.Magnitude > 4 then miniDrag.moved = true end
			if miniDrag.moved then
				mini.Position = UDim2.new(miniDrag.pos.X.Scale, miniDrag.pos.X.Offset + d.X, miniDrag.pos.Y.Scale, miniDrag.pos.Y.Offset + d.Y)
			end
		end
	end)
	connect(UIS.InputEnded, function(input)
		if miniDrag and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			local moved = miniDrag.moved
			miniDrag = nil
			if not moved then W:Minimize(false) end
		end
	end)

	-- Window-API ------------------------------------------------------------
	function W:SetStatus(msg, kind)
		local c = STATUS[kind or "idle"] or T.Sub
		statusText.Text = tostring(msg or "")
		statusDot.BackgroundColor3 = c
		miniDot.BackgroundColor3 = c
	end

	function W:Minimize(on)
		W.Minimized = on == true
		closePopup()
		closePicker()
		hideTip()
		root.Visible = not W.Minimized
		mini.Visible = W.Minimized
	end

	function W:SetVisible(v)
		W.Visible = v == true
		if not W.Visible then
			closePopup()
			hideTip()
		elseif W.Minimized then
			W:Minimize(false)
		end
		gui.Enabled = W.Visible
	end

	function W:SelectTab(i, instant)
		local tab = W.Tabs[i]
		if not tab then return end
		closePopup()
		hideTip()
		W.Current = i
		for j, t in ipairs(W.Tabs) do
			local on = j == i
			t.Page.Visible = on
			t.Selected = on
			tween(t.Button, { BackgroundTransparency = on and 0 or 1, BackgroundColor3 = T.AccentDim }, 0.15)
			tween(t.Label, { TextColor3 = on and T.Text or T.Sub }, 0.15)
		end
		indicator.Visible = true
		local target = UDim2.fromOffset(0, (i - 1) * 38 + 8)
		if instant then indicator.Position = target else tween(indicator, { Position = target }, 0.22) end
	end

	connect(minBtn.Activated, function() W:Minimize(true) end)
	connect(closeBtn.Activated, function()
		W:Confirm("Unload " .. (cfg.Title or "UI") .. "?", "Stops every mode, removes the ESP and closes the interface. Run the script again to reload it.", "Unload", function()
			if W.OnClose then W.OnClose() else Library:Unload() end
		end)
	end)

	---------------------------------------------------------------------------
	-- Tabs & Sections
	---------------------------------------------------------------------------

	function W:AddTab(tcfg)
		if type(tcfg) == "string" then tcfg = { Name = tcfg } end
		tcfg = tcfg or {}
		local idx = #W.Tabs + 1
		local Tab = { Name = tcfg.Name or ("Tab " .. idx), Sections = {}, Index = idx, Selected = false }

		local btn = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundColor3 = T.AccentDim, BackgroundTransparency = 1, BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, (idx - 1) * 38), Size = UDim2.new(1, 0, 0, 34),
		}, tabHolder)
		corner(btn, 7)
		local txt = label(btn, { Text = Tab.Name, Font = F.Medium, TextSize = 13, TextColor3 = T.Sub, Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -24, 1, 0) })
		local page = new("ScrollingFrame", {
			BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), CanvasSize = UDim2.new(),
			ScrollBarThickness = 3, ScrollBarImageColor3 = T.LineHi, ScrollingDirection = Enum.ScrollingDirection.Y, Visible = false,
		}, content)
		Tab.Button, Tab.Label, Tab.Page = btn, txt, page

		connect(btn.MouseEnter, function()
			if not Tab.Selected then tween(btn, { BackgroundTransparency = 0.6, BackgroundColor3 = T.Hover }, 0.12) end
		end)
		connect(btn.MouseLeave, function()
			if not Tab.Selected then tween(btn, { BackgroundTransparency = 1 }, 0.12) end
		end)
		connect(btn.Activated, function() W:SelectTab(idx) end)
		connect(page:GetPropertyChangedSignal("CanvasPosition"), function()
			closePopup()
			hideTip()
		end)

		function Tab:Layout()
			local y = PAGE_PAD
			for _, s in ipairs(Tab.Sections) do
				s.Frame.Position = UDim2.fromOffset(SEC_X, y)
				y += s:Height() + SEC_GAP
			end
			page.CanvasSize = UDim2.fromOffset(0, y - SEC_GAP + PAGE_PAD)
		end

		function Tab:AddSection(stitle, scfg)
			if type(scfg) ~= "table" then scfg = { Open = scfg } end
			local S = { Items = {}, Open = scfg.Open ~= false, bodyH = 0, animId = 0 }
			S.k = S.Open and 1 or 0

			local fr = new("Frame", {
				BackgroundColor3 = T.Card, BorderSizePixel = 0, Size = UDim2.fromOffset(SEC_W, HEADER_H), ClipsDescendants = true,
			}, page)
			corner(fr, 8)
			stroke(fr, T.Line)
			local head = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, HEADER_H) }, fr)
			new("Frame", { BackgroundColor3 = T.Accent, BorderSizePixel = 0, Position = UDim2.fromOffset(P, 15), Size = UDim2.fromOffset(3, 10) }, head)
			label(head, { Text = stitle or "Section", Font = F.Bold, TextSize = 13, Position = UDim2.fromOffset(P + 10, 0), Size = UDim2.new(1, -(P + 60), 1, 0) })
			local chev = chevron(head, T.Sub, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -P, 0.5, 0), Rotation = S.Open and 180 or 0 })
			local headLine = new("Frame", { BackgroundColor3 = T.Line, BorderSizePixel = 0, Position = UDim2.fromOffset(0, HEADER_H - 1), Size = UDim2.new(1, 0, 0, 1) }, fr)
			local body = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, HEADER_H), Size = UDim2.new(1, 0, 0, 0) }, fr)
			S.Frame, S.Body = fr, body
			Tab.Sections[#Tab.Sections + 1] = S

			function S:Height() return HEADER_H + math.floor(S.bodyH * S.k + 0.5) end

			local function applyHeight()
				fr.Size = UDim2.fromOffset(SEC_W, S:Height())
				headLine.Visible = S.k > 0.01 and S.bodyH > 0
				Tab:Layout()
			end

			function S:Relayout()
				local y, first = 4, true
				for _, it in ipairs(S.Items) do
					if it.Hidden then
						it.Frame.Visible = false
					else
						it.Frame.Visible = true
						it.Frame.Position = UDim2.fromOffset(0, y)
						it.Div.Visible = not first
						first = false
						y += it.Height
					end
				end
				S.bodyH = first and 0 or (y + 4)
				body.Size = UDim2.new(1, 0, 0, S.bodyH)
				applyHeight()
			end

			function S:SetOpen(open, instant)
				S.Open = open
				tween(chev, { Rotation = open and 180 or 0 }, 0.2)
				S.animId += 1
				local my, from, to = S.animId, S.k, open and 1 or 0
				if instant then
					S.k = to
					applyHeight()
					return
				end
				animate(0.22, function(a)
					if S.animId ~= my then return false end
					S.k = from + (to - from) * a
					applyHeight()
				end)
			end
			connect(head.Activated, function()
				closePopup()
				S:SetOpen(not S.Open)
			end)

			-- Zeilen-Basis ----------------------------------------------------
			local function makeRow(h, title, desc, rightW, fixedTop)
				local row = { Height = h }
				local f = new("Frame", { BackgroundColor3 = T.Hover, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, h) }, body)
				row.Frame = f
				row.Div = new("Frame", { BackgroundColor3 = T.Line, BackgroundTransparency = 0.4, BorderSizePixel = 0, Position = UDim2.fromOffset(P, 0), Size = UDim2.new(1, -P * 2, 0, 1) }, f)
				local hasDesc = desc ~= nil and desc ~= ""
				local textW = ROW_TEXT_W - (rightW or 0)
				if fixedTop or hasDesc then
					row.TitleLabel = label(f, { Text = title or "", Position = UDim2.fromOffset(P, 8), Size = UDim2.new(1, -(P * 2 + (rightW or 0)), 0, 16) })
				else
					row.TitleLabel = label(f, { Text = title or "", Position = UDim2.fromOffset(P, 0), Size = UDim2.new(1, -(P * 2 + (rightW or 0)), 0, h) })
				end
				if hasDesc then
					row.DescLabel = label(f, {
						Text = desc, Font = F.Regular, TextSize = 12, TextColor3 = T.Sub,
						Position = UDim2.fromOffset(P, 26), Size = UDim2.new(1, -(P * 2 + (rightW or 0)), 0, 14),
					})
				end
				local long = hasDesc and textSize(desc, 12, F.Regular).X > textW
				-- Hover auf der Zeile und auf allem, was sie ueberdeckt (Klickflaechen)
				function row.HoverOn(obj)
					connect(obj.MouseEnter, function()
						tween(f, { BackgroundTransparency = 0.35 }, 0.1)
						if long then showTip(desc) end
					end)
					connect(obj.MouseLeave, function()
						tween(f, { BackgroundTransparency = 1 }, 0.1)
						hideTip()
					end)
				end
				row.HoverOn(f)
				return row, f, hasDesc
			end

			local function addItem(row)
				S.Items[#S.Items + 1] = row
				S:Relayout()
			end

			local function descOf(o) return o.Desc or o.Content or o.Description end

			-- Toggle ----------------------------------------------------------
			function S:AddToggle(o)
				o = o or {}
				local desc = descOf(o)
				local cb = o.Callback or function() end
				local row, f = makeRow((desc and desc ~= "") and 48 or 38, o.Title, desc, 56)
				local sw = new("Frame", {
					AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -P, 0.5, 0), Size = UDim2.fromOffset(40, 22),
					BackgroundColor3 = T.Off, BorderSizePixel = 0,
				}, f)
				corner(sw, 11)
				local swStroke = stroke(sw, T.Line)
				local knob = new("Frame", {
					AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(16, 16),
					BackgroundColor3 = T.Sub, BorderSizePixel = 0,
				}, sw)
				corner(knob, 8)
				local Tg = { Value = o.Default == true, Row = row }
				local function paint(anim)
					local on = Tg.Value
					local swProps = { BackgroundColor3 = on and T.Accent or T.Off }
					local kProps = { Position = UDim2.new(0, on and 21 or 3, 0.5, 0), BackgroundColor3 = on and T.White or T.Sub }
					swStroke.Color = on and T.Accent or T.Line
					if anim then
						tween(sw, swProps, 0.18)
						tween(knob, kProps, 0.18)
					else
						for k, v in pairs(swProps) do sw[k] = v end
						for k, v in pairs(kProps) do knob[k] = v end
					end
				end
				function Tg:Set(v, silent)
					v = v == true
					local changed = v ~= Tg.Value
					Tg.Value = v
					paint(true)
					if changed and not silent then task.spawn(cb, v) end
				end
				function Tg:Get() return Tg.Value end
				local hb = hitbox(f, 2)
				row.HoverOn(hb)
				connect(hb.Activated, function() Tg:Set(not Tg.Value) end)
				paint(false)
				addItem(row)
				return Tg
			end

			-- Slider ----------------------------------------------------------
			function S:AddSlider(o)
				o = o or {}
				local desc = descOf(o)
				local cb = o.Callback or function() end
				local hasDesc = desc ~= nil and desc ~= ""
				local h = hasDesc and 64 or 50
				local row, f = makeRow(h, o.Title, desc, 84, true)
				local min, max = tonumber(o.Min) or 0, tonumber(o.Max) or 100
				if max <= min then max = min + 1 end
				local step = tonumber(o.Step or o.Increment) or 1
				local suffix = o.Suffix or ""

				local box = new("TextBox", {
					Font = F.Bold, TextSize = 12, TextColor3 = T.Text, Text = "", ClearTextOnFocus = false,
					BackgroundColor3 = T.Field, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -P, 0, 6), Size = UDim2.fromOffset(70, 22),
				}, f)
				corner(box, 5)
				local boxStroke = stroke(box, T.Line)
				local track = new("Frame", {
					BackgroundColor3 = T.Off, BorderSizePixel = 0, Position = UDim2.new(0, P, 0, h - 17), Size = UDim2.new(1, -P * 2, 0, 6),
				}, f)
				corner(track, 3)
				local fill = new("Frame", { BackgroundColor3 = T.Accent, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, track)
				corner(fill, 3)
				new("UIGradient", { Color = ColorSequence.new(T.Accent, T.AccentHi) }, fill)
				local knob = new("Frame", {
					AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(14, 14),
					BackgroundColor3 = T.White, BorderSizePixel = 0, ZIndex = 2,
				}, track)
				corner(knob, 7)
				stroke(knob, T.Accent, 0, 2)
				local hit = new("TextButton", {
					Text = "", AutoButtonColor = false, BackgroundTransparency = 1, BorderSizePixel = 0,
					Position = UDim2.new(0, P - 6, 0, h - 28), Size = UDim2.new(1, -(P * 2) + 12, 0, 26), ZIndex = 3,
				}, f)

				local Sl = { Value = min, Row = row }
				local decimals = step >= 1 and 0 or (step >= 0.1 and 1 or 2)
				local function snap(v)
					v = math.clamp(v, min, max)
					v = min + math.floor((v - min) / step + 0.5) * step
					v = math.clamp(v, min, max)
					return tonumber(string.format("%." .. decimals .. "f", v))
				end
				local function fmt(v)
					if decimals == 0 then return tostring(math.floor(v + 0.5)) end
					local s = string.format("%." .. decimals .. "f", v)
					s = s:gsub("0+$", ""):gsub("%.$", "")
					return s
				end
				local function paint()
					local a = (Sl.Value - min) / (max - min)
					fill.Size = UDim2.fromScale(a, 1)
					knob.Position = UDim2.fromScale(a, 0.5)
					if not box:IsFocused() then box.Text = fmt(Sl.Value) .. suffix end
				end
				function Sl:Set(v, silent)
					v = snap(tonumber(v) or Sl.Value)
					local changed = v ~= Sl.Value
					Sl.Value = v
					paint()
					if changed and not silent then task.spawn(cb, v) end
				end
				function Sl:Get() return Sl.Value end

				local dragging = false
				local function fromX(x)
					local w = track.AbsoluteSize.X
					if w <= 0 then return end
					Sl:Set(min + (max - min) * math.clamp((x - track.AbsolutePosition.X) / w, 0, 1))
				end
				connect(hit.InputBegan, function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
						dragging = true
						tween(knob, { Size = UDim2.fromOffset(18, 18) }, 0.12)
						fromX(input.Position.X)
					end
				end)
				connect(UIS.InputChanged, function(input)
					if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
						fromX(input.Position.X)
					end
				end)
				connect(UIS.InputEnded, function(input)
					if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
						dragging = false
						tween(knob, { Size = UDim2.fromOffset(14, 14) }, 0.12)
					end
				end)
				connect(box.Focused, function()
					boxStroke.Color = T.Accent
					box.Text = fmt(Sl.Value)
				end)
				connect(box.FocusLost, function()
					boxStroke.Color = T.Line
					local n = tonumber((box.Text:gsub("[^%d%.%-]", "")))
					box.Text = ""
					Sl:Set(n or Sl.Value)
					box.Text = fmt(Sl.Value) .. suffix
				end)

				Sl.Value = snap(tonumber(o.Default) or min)
				paint()
				addItem(row)
				return Sl
			end

			-- Dropdown --------------------------------------------------------
			function S:AddDropdown(o)
				o = o or {}
				local desc = descOf(o)
				local cb = o.Callback or function() end
				local row, f = makeRow((desc and desc ~= "") and 48 or 38, o.Title, desc, 176)
				local btn = new("TextButton", {
					Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -P, 0.5, 0),
					Size = UDim2.fromOffset(166, 28), BackgroundColor3 = T.Field, BorderSizePixel = 0, ZIndex = 2,
				}, f)
				corner(btn, 6)
				local btnStroke = stroke(btn, T.Line)
				local vt = label(btn, { TextSize = 12, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -32, 1, 0) })
				local chev = chevron(btn, T.Sub, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -9, 0.5, 0) })
				connect(btn.MouseEnter, function() tween(btn, { BackgroundColor3 = T.Hover }, 0.1) end)
				connect(btn.MouseLeave, function() tween(btn, { BackgroundColor3 = T.Field }, 0.1) end)

				local D = { Options = o.Options or {}, Multi = o.Multi == true, Button = btn, Row = row }
				if D.Multi then
					D.Value = {}
					if type(o.Default) == "table" then
						for _, v in ipairs(o.Default) do D.Value[v] = true end
					end
				else
					D.Value = type(o.Default) == "table" and o.Default[1] or o.Default
				end

				function D:IsSelected(opt)
					if D.Multi then return D.Value[opt] == true end
					return D.Value == opt
				end

				function D:List()
					if not D.Multi then return { D.Value } end
					local l = {}
					for _, opt in ipairs(D.Options) do
						if D.Value[opt] then l[#l + 1] = opt end
					end
					return l
				end

				local function updateText()
					local text, empty
					if D.Multi then
						local l = D:List()
						empty = #l == 0
						text = empty and (o.Placeholder or "None") or (#l <= 2 and table.concat(l, ", ") or (#l .. " selected"))
					else
						empty = D.Value == nil
						text = empty and (o.Placeholder or "Select") or tostring(D.Value)
					end
					vt.Text = text
					vt.TextColor3 = empty and T.Faint or T.Text
				end

				local function fire()
					local l = D:List()
					task.spawn(cb, l, l[1])
				end

				function D:Set(v, silent)
					if D.Multi then
						D.Value = {}
						if type(v) == "table" then
							for _, x in ipairs(v) do D.Value[x] = true end
						end
					else
						if type(v) == "table" then v = v[1] end
						D.Value = v
					end
					updateText()
					if pop.d == D then renderPopup() end
					if not silent then fire() end
				end

				function D:Toggle(opt)
					if D.Multi then
						D.Value[opt] = (not D.Value[opt]) or nil
					else
						D.Value = opt
					end
					updateText()
					fire()
				end

				function D:Refresh(list, keep)
					D.Options = list or {}
					if not keep then
						if D.Multi then
							for v in pairs(D.Value) do
								if not table.find(D.Options, v) then D.Value[v] = nil end
							end
						elseif D.Value ~= nil and not table.find(D.Options, D.Value) then
							D.Value = nil
						end
					end
					updateText()
					if pop.d == D then renderPopup() end
				end

				function D:_setOpen(open)
					tween(chev, { Rotation = open and 180 or 0 }, 0.15)
					btnStroke.Color = open and T.Accent or T.Line
				end

				connect(btn.Activated, function()
					if pop.d ~= D and o.OnOpen then pcall(o.OnOpen, D) end
					openDropdown(D)
				end)
				updateText()
				addItem(row)
				return D
			end

			-- Button ----------------------------------------------------------
			function S:AddButton(o)
				o = o or {}
				local desc = descOf(o)
				local cb = o.Callback or function() end
				local row, f = makeRow((desc and desc ~= "") and 48 or 38, o.Title, desc, 40)
				if o.Style == "danger" then row.TitleLabel.TextColor3 = T.Bad end
				local arrow = chevron(f, o.Style == "danger" and T.Bad or T.Accent, {
					AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -P - 4, 0.5, 0), Rotation = -90,
				})
				local hb = hitbox(f, 2)
				row.HoverOn(hb)
				local B = { Row = row }
				connect(hb.Activated, function()
					f.BackgroundColor3 = T.Active
					f.BackgroundTransparency = 0
					tween(f, { BackgroundTransparency = 0.35 }, 0.3)
					task.delay(0.3, function() f.BackgroundColor3 = T.Hover end)
					arrow.Position = UDim2.new(1, -P, 0.5, 0)
					tween(arrow, { Position = UDim2.new(1, -P - 4, 0.5, 0) }, 0.25)
					task.spawn(cb)
				end)
				function B:SetTitle(t) row.TitleLabel.Text = t end
				addItem(row)
				return B
			end

			-- Paragraph -------------------------------------------------------
			function S:AddParagraph(o)
				o = o or {}
				local row, f = makeRow(40, "", nil, 0, true)
				row.TitleLabel.Font = F.Bold
				local cl = label(f, {
					Font = F.Regular, TextSize = 12, TextColor3 = T.Sub, TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
					TextYAlignment = Enum.TextYAlignment.Top, Position = UDim2.fromOffset(P, 28), Size = UDim2.new(1, -P * 2, 0, 0),
				})
				local Pg = { Row = row, Title = "", Content = "" }
				function Pg:Set(v)
					if type(v) == "string" then v = { Content = v } end
					v = v or {}
					if v.Title ~= nil then
						Pg.Title = tostring(v.Title)
						row.TitleLabel.Text = Pg.Title
					end
					if v.Color then row.TitleLabel.TextColor3 = v.Color end
					if v.Content ~= nil and tostring(v.Content) ~= Pg.Content then
						Pg.Content = tostring(v.Content)
						cl.Text = Pg.Content
					end
					local ch = Pg.Content ~= "" and math.ceil(textSize(Pg.Content, 12, F.Regular, ROW_TEXT_W).Y) or 0
					cl.Size = UDim2.new(1, -P * 2, 0, ch)
					local h = 8 + 16 + (ch > 0 and (4 + ch) or 0) + 10
					if h ~= row.Height then
						row.Height = h
						f.Size = UDim2.new(1, 0, 0, h)
						if table.find(S.Items, row) then S:Relayout() end
					end
				end
				Pg:Set({ Title = o.Title or "", Content = o.Content or o.Desc or "" })
				addItem(row)
				return Pg
			end

			-- Keybind ---------------------------------------------------------
			function S:AddKeybind(o)
				o = o or {}
				local desc = descOf(o)
				local cb = o.Callback or function() end
				local row, f = makeRow((desc and desc ~= "") and 48 or 38, o.Title, desc, 120)
				local btn = new("TextButton", {
					Text = "", Font = F.Bold, TextSize = 12, TextColor3 = T.Text, AutoButtonColor = false,
					AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -P, 0.5, 0), Size = UDim2.fromOffset(110, 28),
					BackgroundColor3 = T.Field, BorderSizePixel = 0, ZIndex = 2,
				}, f)
				corner(btn, 6)
				local bs = stroke(btn, T.Line)
				local K = { Value = keyName(o.Default), Row = row }
				local waiting = false
				local function paint()
					btn.Text = waiting and "Press a key..." or K.Value
					btn.TextColor3 = waiting and T.Accent or T.Text
					bs.Color = waiting and T.Accent or T.Line
				end
				function K:Set(v, silent)
					K.Value = keyName(v)
					paint()
					if not silent then task.spawn(cb, K.Value) end
				end
				connect(btn.Activated, function()
					waiting = true
					Library.Binding = true
					paint()
				end)
				connect(UIS.InputBegan, function(input)
					if not waiting or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
					waiting = false
					task.delay(0.1, function() Library.Binding = false end)
					if input.KeyCode ~= Enum.KeyCode.Escape then
						K:Set(input.KeyCode)
					else
						paint()
					end
				end)
				paint()
				addItem(row)
				return K
			end

			-- Picker (oeffnet das grosse Auswahl-Fenster) ---------------------
			function S:AddPicker(spec)
				spec = spec or {}
				spec.Map = spec.Map or {}
				local desc = descOf(spec)
				local row, f = makeRow((desc and desc ~= "") and 48 or 38, spec.Title, desc, 176)
				local btn = new("TextButton", {
					Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -P, 0.5, 0),
					Size = UDim2.fromOffset(166, 28), BackgroundColor3 = T.Field, BorderSizePixel = 0, ZIndex = 2,
				}, f)
				corner(btn, 6)
				stroke(btn, T.Line)
				local vt = label(btn, { TextSize = 12, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -40, 1, 0) })
				local count = label(btn, {
					Font = F.Bold, TextSize = 11, TextColor3 = T.Accent, TextXAlignment = Enum.TextXAlignment.Right,
					AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -9, 0, 0), Size = UDim2.fromOffset(28, 28),
				})
				connect(btn.MouseEnter, function() tween(btn, { BackgroundColor3 = T.Hover }, 0.1) end)
				connect(btn.MouseLeave, function() tween(btn, { BackgroundColor3 = T.Field }, 0.1) end)
				local Pk = { Row = row }
				function Pk.Refresh()
					local keys = {}
					for k, on in pairs(spec.Map) do
						if on then keys[#keys + 1] = k end
					end
					table.sort(keys)
					if #keys == 0 then
						vt.Text = spec.Empty or "Any"
						vt.TextColor3 = T.Faint
						count.Text = ""
					else
						local names = {}
						for i = 1, math.min(#keys, 2) do names[i] = titleCase(keys[i]) end
						vt.Text = table.concat(names, ", ") .. (#keys > 2 and ", ..." or "")
						vt.TextColor3 = T.Text
						count.Text = tostring(#keys)
					end
				end
				spec._onClose = Pk.Refresh
				connect(btn.Activated, function()
					if spec.OnOpen then pcall(spec.OnOpen) end
					W:OpenPicker(spec)
				end)
				Pk.Refresh()
				addItem(row)
				return Pk
			end

			function S:AddLabel(text)
				local row = makeRow(30, text, nil, 0)
				row.TitleLabel.TextColor3 = T.Sub
				row.TitleLabel.TextSize = 12
				addItem(row)
				return { Set = function(_, t) row.TitleLabel.Text = t end }
			end

			S:Relayout()
			return S
		end

		W.Tabs[idx] = Tab
		if idx == 1 then W:SelectTab(1, true) end
		return Tab
	end

	W.CreateTab = W.AddTab
	W:SetStatus("Idle", "idle")

	-- kleine Einblend-Animation
	root.Size = UDim2.fromOffset(WIN_W, WIN_H - 20)
	tween(root, { Size = UDim2.fromOffset(WIN_W, WIN_H) }, 0.3)

	return W
end

return Library
