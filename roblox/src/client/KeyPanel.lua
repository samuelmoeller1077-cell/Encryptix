--[[
	Encryptix KeyPanel UI. Builds the interface in code and exposes a small API.
	It contains no license logic: the controller (init.client.lua) decides what to show.

	API:
		local panel = KeyPanel.new(playerGui)
		panel:setInfo({ gameName, version, environment, supportText, updateAvailable, latestVersion })
		panel:setLoading(bool)
		panel:setStatus(kind, text)          -- kind: "idle" | "busy" | "success" | "error" | "warning"
		panel:showMessage(kind, text)        -- kind: "error" | "success" | "warning" | "info" | nil (hide)
		panel:setInputEnabled(bool)
		panel:setButtonText(text)
		panel:getKey() / panel:clearKey() / panel:focus()
		panel.Submitted:Connect(function(text) end)
		panel:show() / panel:hide() / panel:destroy()
]]

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Theme = require(script.Parent.Theme)
local Constants = require(game:GetService("ReplicatedStorage"):WaitForChild("EncryptixShared"):WaitForChild("Constants"))

local C, F, S = Theme.Color, Theme.Font, Theme.Size

local KeyPanel = {}
KeyPanel.__index = KeyPanel

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(class)
	for k, v in pairs(props) do
		(o :: any)[k] = v
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function corner(parent: Instance, radius: number)
	return new("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function stroke(parent: Instance, color: Color3, thickness: number?)
	return new("UIStroke", { Color = color, Thickness = thickness or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
end

local function text(parent: Instance, props: { [string]: any })
	local base = {
		BackgroundTransparency = 1,
		Font = F.Medium,
		TextSize = 14,
		TextColor3 = C.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		Text = "",
	}
	for k, v in pairs(props) do
		base[k] = v
	end
	return new("TextLabel", base, parent)
end

local function tween(o: Instance, props: { [string]: any }, info: TweenInfo?)
	local t = TweenService:Create(o, info or Theme.Tween, props)
	t:Play()
	return t
end

local STATUS_COLORS = { idle = C.Faint, busy = C.Accent, success = C.Success, error = C.Error, warning = C.Warning }
local MESSAGE_COLORS = { error = C.Error, success = C.Success, warning = C.Warning, info = C.Accent }

-- Layout (fixed heights so nothing jumps)
local PAD = S.Padding
local W = S.PanelWidth
local HEADER_H = 76
local Y_LABEL = HEADER_H + 20
local Y_INPUT = Y_LABEL + 22
local Y_BUTTON = Y_INPUT + S.ControlHeight + 12
local Y_STATUS = Y_BUTTON + S.ControlHeight + 16
local Y_MESSAGE = Y_STATUS + 30
local FOOTER_H = 44

function KeyPanel.new(parentGui: Instance)
	local self = setmetatable({}, KeyPanel)
	self._connections = {}
	self._submitted = Instance.new("BindableEvent")
	self.Submitted = self._submitted.Event
	self._enabled = true
	self._loading = false
	self._messageH = 0
	self._bannerH = 0

	local gui = new("ScreenGui", {
		Name = "EncryptixKeyPanel",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 50,
		Enabled = false,
	}, parentGui)
	self.Gui = gui

	self.Backdrop = new("Frame", {
		BackgroundColor3 = C.Backdrop,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Active = true,
	}, gui)

	local panel = new("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(W, 400),
		BackgroundColor3 = C.Panel,
		BorderSizePixel = 0,
		Active = true,
	}, gui)
	corner(panel, S.Radius)
	stroke(panel, C.Line)
	self.Panel = panel
	self.Scale = new("UIScale", {}, panel)

	-- Header ---------------------------------------------------------------
	local header = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, HEADER_H) }, panel)
	new("Frame", { BackgroundColor3 = C.Line, BorderSizePixel = 0, Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1) }, header)

	local logo = new("Frame", {
		BackgroundColor3 = C.LogoInner,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(PAD, 18),
		Size = UDim2.fromOffset(40, 40),
	}, header)
	corner(logo, 20)
	stroke(logo, C.Accent, 2)
	text(logo, {
		Text = "E",
		Font = F.Black,
		TextSize = 22,
		TextColor3 = C.Accent,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	})
	text(header, { Text = "Encryptix", Font = F.Bold, TextSize = 18, Position = UDim2.fromOffset(PAD + 54, 19), Size = UDim2.fromOffset(200, 20) })
	self.Subtitle = text(header, {
		Text = "License verification",
		Font = F.Regular,
		TextSize = 13,
		TextColor3 = C.SubText,
		Position = UDim2.fromOffset(PAD + 54, 40),
		Size = UDim2.fromOffset(220, 16),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	local badge = new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PAD, 0, 26),
		Size = UDim2.fromOffset(86, 24),
		BackgroundColor3 = C.TestMode,
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
		Visible = false,
	}, header)
	corner(badge, 12)
	stroke(badge, C.TestMode, 1).Transparency = 0.4
	text(badge, {
		Text = "TEST MODE",
		Font = F.Bold,
		TextSize = 11,
		TextColor3 = C.TestMode,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	})
	self.TestBadge = badge

	-- Key input ------------------------------------------------------------
	text(panel, { Text = "License key", Font = F.Medium, TextSize = 13, TextColor3 = C.SubText, Position = UDim2.fromOffset(PAD, Y_LABEL), Size = UDim2.new(1, -PAD * 2, 0, 16) })

	local inputFrame = new("Frame", {
		BackgroundColor3 = C.Field,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(PAD, Y_INPUT),
		Size = UDim2.new(1, -PAD * 2, 0, S.ControlHeight),
	}, panel)
	corner(inputFrame, 8)
	self.InputStroke = stroke(inputFrame, C.Line)
	self.Input = new("TextBox", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -28, 1, 0),
		Font = F.Mono,
		TextSize = 15,
		TextColor3 = C.Text,
		PlaceholderText = Constants.KEY_PLACEHOLDER,
		PlaceholderColor3 = C.Faint,
		Text = "",
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, inputFrame)

	-- Submit button --------------------------------------------------------
	local button = new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = C.Accent,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(PAD, Y_BUTTON),
		Size = UDim2.new(1, -PAD * 2, 0, S.ControlHeight),
		Text = "",
	}, panel)
	corner(button, 8)
	self.Button = button
	self.ButtonLabel = text(button, {
		Text = "Verify key",
		Font = F.Bold,
		TextSize = 15,
		TextColor3 = Color3.new(1, 1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	})
	local spinner = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.5, -70, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundTransparency = 1,
		Visible = false,
	}, button)
	corner(spinner, 8)
	local spinStroke = stroke(spinner, Color3.new(1, 1, 1), 2)
	self.SpinnerGradient = new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.5, 0.2),
			NumberSequenceKeypoint.new(0.55, 1),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, spinStroke)
	self.Spinner = spinner

	-- Status row -----------------------------------------------------------
	self.StatusDot = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(PAD, Y_STATUS + 9),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = C.Faint,
		BorderSizePixel = 0,
	}, panel)
	corner(self.StatusDot, 4)
	self.StatusText = text(panel, {
		Text = "Waiting for key",
		TextSize = 13,
		TextColor3 = C.SubText,
		Position = UDim2.fromOffset(PAD + 16, Y_STATUS),
		Size = UDim2.new(1, -PAD * 2 - 16, 0, 18),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	-- Message box (error / success / info) ------------------------------------
	local msg = new("Frame", {
		BackgroundColor3 = C.Surface,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(PAD, Y_MESSAGE),
		Size = UDim2.new(1, -PAD * 2, 0, 0),
		Visible = false,
		ClipsDescendants = true,
	}, panel)
	corner(msg, 8)
	self.MessageBar = new("Frame", { BackgroundColor3 = C.Accent, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 0), Size = UDim2.new(0, 3, 1, 0) }, msg)
	self.MessageText = text(msg, {
		Font = F.Regular,
		TextSize = 13,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(14, 10),
		Size = UDim2.new(1, -26, 1, -20),
	})
	self.Message = msg

	-- Update banner --------------------------------------------------------
	self.Banner = new("Frame", {
		BackgroundColor3 = C.AccentDim,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(PAD, Y_MESSAGE),
		Size = UDim2.new(1, -PAD * 2, 0, 30),
		Visible = false,
	}, panel)
	corner(self.Banner, 8)
	self.BannerText = text(self.Banner, {
		TextSize = 12,
		TextColor3 = C.Text,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -24, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	-- Footer ---------------------------------------------------------------
	local footer = new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, FOOTER_H) }, panel)
	new("Frame", { BackgroundColor3 = C.Line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1) }, footer)
	self.VersionText = text(footer, { Text = "v" .. Constants.SYSTEM_VERSION, TextSize = 12, TextColor3 = C.Faint, Position = UDim2.fromOffset(PAD, 0), Size = UDim2.new(0.4, -PAD, 1, 0) })
	self.SupportText = text(footer, {
		Text = "Support: coming soon",
		TextSize = 12,
		TextColor3 = C.Faint,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PAD, 0, 0),
		Size = UDim2.new(0.6, -PAD, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	self:_wire(header, button, inputFrame)
	self:_layout()
	self:_fitScreen()
	return self
end

function KeyPanel:_connect(signal: RBXScriptSignal, fn: (...any) -> ())
	local c = signal:Connect(fn)
	table.insert(self._connections, c)
	return c
end

function KeyPanel:_wire(header: Frame, button: TextButton, inputFrame: Frame)
	-- button states
	self:_connect(button.MouseEnter, function()
		if self._enabled and not self._loading then
			tween(button, { BackgroundColor3 = C.AccentHover })
		end
	end)
	self:_connect(button.MouseLeave, function()
		if self._enabled and not self._loading then
			tween(button, { BackgroundColor3 = C.Accent })
		end
	end)
	self:_connect(button.MouseButton1Down, function()
		if self._enabled and not self._loading then
			tween(button, { BackgroundColor3 = C.AccentPressed })
		end
	end)
	self:_connect(button.Activated, function()
		self:_submit()
	end)

	-- input focus + Enter to submit
	self:_connect(self.Input.Focused, function()
		tween(self.InputStroke, { Color = C.Accent })
	end)
	self:_connect(self.Input.FocusLost, function(enterPressed)
		tween(self.InputStroke, { Color = C.Line })
		if enterPressed then
			self:_submit()
		end
	end)

	-- dragging by the header
	local dragging, dragStart, startPos
	self:_connect(header.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, dragStart, startPos = true, input.Position, self.Panel.Position
		end
	end)
	self:_connect(UserInputService.InputChanged, function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position - dragStart
			local vp = self.Gui.AbsoluteSize
			local x = math.clamp(startPos.X.Offset + delta.X, -vp.X / 2 + 60, vp.X / 2 - 60)
			local y = math.clamp(startPos.Y.Offset + delta.Y, -vp.Y / 2 + 40, vp.Y / 2 - 40)
			self.Panel.Position = UDim2.new(0.5, x, 0.5, y)
		end
	end)
	self:_connect(UserInputService.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)

	-- responsive scale
	local camera = workspace.CurrentCamera
	if camera then
		self:_connect(camera:GetPropertyChangedSignal("ViewportSize"), function()
			self:_fitScreen()
		end)
	end

	-- spinner animation (only while loading)
	self:_connect(RunService.RenderStepped, function(dt)
		if self._loading then
			self.SpinnerGradient.Rotation = (self.SpinnerGradient.Rotation + dt * 360) % 360
		end
	end)
end

function KeyPanel:_submit()
	if not self._enabled or self._loading then
		return -- prevents repeated submissions
	end
	self._submitted:Fire(self.Input.Text)
end

function KeyPanel:_layout()
	local y = Y_MESSAGE
	self.Message.Position = UDim2.fromOffset(PAD, y)
	if self._messageH > 0 then
		y += self._messageH + 10
	end
	self.Banner.Position = UDim2.fromOffset(PAD, y)
	if self._bannerH > 0 then
		y += self._bannerH + 10
	end
	local height = y + 8 + FOOTER_H
	tween(self.Panel, { Size = UDim2.fromOffset(W, height) })
	self._height = height
end

function KeyPanel:_fitScreen()
	local camera = workspace.CurrentCamera
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	local h = self._height or 400
	self.Scale.Scale = math.clamp(math.min((vp.X - 24) / W, (vp.Y - 24) / h), 0.55, 1)
end

-- Public API -----------------------------------------------------------------

function KeyPanel:setInfo(info: { [string]: any })
	self.TestBadge.Visible = info.environment == "development"
	if type(info.gameName) == "string" then
		self.Subtitle.Text = "License verification" .. "  |  " .. info.gameName
	end
	self.VersionText.Text = "v" .. tostring(info.version or Constants.SYSTEM_VERSION) .. (info.environment == "development" and "  development" or "")
	if type(info.supportText) == "string" then
		self.SupportText.Text = info.supportText
	end
	if info.updateAvailable and info.latestVersion then
		self.BannerText.Text = "Update available: v" .. tostring(info.latestVersion) .. " (this server runs v" .. tostring(info.version) .. ")"
		self.Banner.Visible = true
		self._bannerH = 30
	else
		self.Banner.Visible = false
		self._bannerH = 0
	end
	self:_layout()
end

function KeyPanel:setStatus(kind: string, statusText: string)
	tween(self.StatusDot, { BackgroundColor3 = STATUS_COLORS[kind] or C.Faint })
	self.StatusText.Text = statusText
	self.StatusText.TextColor3 = (kind == "idle") and C.SubText or C.Text
end

function KeyPanel:showMessage(kind: string?, messageText: string?)
	if not kind or not messageText or messageText == "" then
		self.Message.Visible = false
		self._messageH = 0
		self:_layout()
		return
	end
	local width = W - PAD * 2 - 26
	local size = game:GetService("TextService"):GetTextSize(messageText, 13, F.Regular, Vector2.new(width, 1000))
	self._messageH = math.max(40, size.Y + 20)
	self.MessageBar.BackgroundColor3 = MESSAGE_COLORS[kind] or C.Accent
	self.MessageText.Text = messageText
	self.Message.Size = UDim2.new(1, -PAD * 2, 0, self._messageH)
	self.Message.Visible = true
	self:_layout()
end

function KeyPanel:setLoading(loading: boolean)
	self._loading = loading
	self.Spinner.Visible = loading
	self.ButtonLabel.Text = loading and "Verifying..." or self._buttonText or "Verify key"
	self:_paintButton()
end

function KeyPanel:setInputEnabled(enabled: boolean)
	self._enabled = enabled
	self.Input.TextEditable = enabled
	self.Input.TextColor3 = enabled and C.Text or C.Faint
	self:_paintButton()
end

function KeyPanel:setButtonText(label: string?)
	self._buttonText = label
	if not self._loading then
		self.ButtonLabel.Text = label or "Verify key"
	end
end

function KeyPanel:_paintButton()
	local active = self._enabled and not self._loading
	tween(self.Button, { BackgroundColor3 = active and C.Accent or (self._loading and C.AccentPressed or C.Disabled) })
	self.ButtonLabel.TextColor3 = (active or self._loading) and Color3.new(1, 1, 1) or C.Faint
	self.Button.AutoButtonColor = false
end

function KeyPanel:getKey(): string
	return self.Input.Text
end

function KeyPanel:clearKey()
	self.Input.Text = ""
end

function KeyPanel:focus()
	if self._enabled then
		self.Input:CaptureFocus()
	end
end

function KeyPanel:show()
	if self.Gui.Enabled then
		return
	end
	self.Gui.Enabled = true
	self.Panel.Position = UDim2.new(0.5, 0, 0.5, 16)
	tween(self.Panel, { Position = UDim2.fromScale(0.5, 0.5) }, TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out))
	tween(self.Backdrop, { BackgroundTransparency = 0.45 }, TweenInfo.new(0.3))
end

function KeyPanel:hide()
	if not self.Gui.Enabled then
		return
	end
	tween(self.Backdrop, { BackgroundTransparency = 1 }, TweenInfo.new(0.25))
	local t = tween(self.Panel, { Position = UDim2.new(0.5, 0, 0.5, 16) }, TweenInfo.new(0.25))
	t.Completed:Once(function()
		if self.Backdrop.BackgroundTransparency >= 0.99 then
			self.Gui.Enabled = false
		end
	end)
end

function KeyPanel:destroy()
	for _, c in ipairs(self._connections) do
		c:Disconnect()
	end
	self.Gui:Destroy()
end

return KeyPanel
