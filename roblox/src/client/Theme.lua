--[[ Encryptix KeyPanel theme: dark blue surfaces, one blue accent. ]]

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

return {
	Color = {
		Backdrop = rgb(3, 6, 12),
		Panel = rgb(12, 17, 28),
		Surface = rgb(17, 24, 38),
		Field = rgb(9, 13, 22),
		Line = rgb(32, 44, 66),
		LineStrong = rgb(58, 82, 120),
		Text = rgb(230, 237, 250),
		SubText = rgb(136, 151, 178),
		Faint = rgb(84, 98, 126),
		Accent = rgb(62, 138, 255),
		AccentHover = rgb(96, 160, 255),
		AccentPressed = rgb(44, 112, 220),
		AccentDim = rgb(24, 46, 86),
		Disabled = rgb(34, 46, 68),
		Success = rgb(84, 210, 146),
		Warning = rgb(240, 186, 84),
		Error = rgb(240, 96, 110),
		TestMode = rgb(240, 176, 64),
		LogoInner = rgb(6, 10, 22),
	},
	Font = {
		Regular = Enum.Font.Gotham,
		Medium = Enum.Font.GothamMedium,
		Bold = Enum.Font.GothamBold,
		Black = Enum.Font.GothamBlack,
		Mono = Enum.Font.Code,
	},
	Size = {
		PanelWidth = 420,
		Padding = 24,
		Radius = 12,
		ControlHeight = 42,
	},
	Tween = TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
}
