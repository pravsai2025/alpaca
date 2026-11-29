--!strict
-- On-screen UI for Phase 1: grip meter, stage banner, stage-complete popup,
-- player stats and a controls hint. Built entirely in code.
-- Location: StarterPlayer > StarterPlayerScripts > Client > HUD (ModuleScript)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local HUD = {}

local player = Players.LocalPlayer

local FONT = Enum.Font.FredokaOne
local PANEL = Color3.fromRGB(28, 24, 48)
local WHITE = Color3.new(1, 1, 1)
local GREEN = Color3.fromRGB(80, 235, 120)
local YELLOW = Color3.fromRGB(255, 210, 60)
local RED = Color3.fromRGB(255, 70, 90)

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function label(props: { [string]: any }): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Font = FONT
	t.TextColor3 = WHITE
	t.TextScaled = true
	for key, value in props do
		(t :: any)[key] = value
	end
	local textStroke = Instance.new("UIStroke")
	textStroke.Thickness = 2
	textStroke.Color = Color3.fromRGB(20, 10, 40)
	textStroke.Parent = t
	return t
end

local function panel(props: { [string]: any }): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = PANEL
	f.BackgroundTransparency = 0.15
	f.BorderSizePixel = 0
	for key, value in props do
		(f :: any)[key] = value
	end
	corner(f, 14)
	stroke(f, Color3.fromRGB(120, 90, 255), 2)
	return f
end

-- Green → yellow → red as grip runs out.
local function gripColor(fraction: number): Color3
	if fraction > 0.5 then
		return YELLOW:Lerp(GREEN, (fraction - 0.5) * 2)
	end
	return RED:Lerp(YELLOW, fraction * 2)
end

function HUD.start(controller: any)
	local gui = Instance.new("ScreenGui")
	gui.Name = "MonkeyBarsHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player:WaitForChild("PlayerGui")

	-- ── Grip meter (bottom centre, only while hanging) ──────────────────────
	local grip = panel({
		Name = "Grip",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -40),
		Size = UDim2.fromOffset(340, 58),
		Visible = false,
		Parent = gui,
	})
	local gripTitle = label({
		Text = "GRIP",
		Size = UDim2.new(0, 70, 1, -16),
		Position = UDim2.fromOffset(12, 8),
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = grip,
	})
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.BackgroundColor3 = Color3.fromRGB(12, 10, 24)
	track.BorderSizePixel = 0
	track.Position = UDim2.fromOffset(84, 14)
	track.Size = UDim2.new(1, -150, 1, -28)
	track.Parent = grip
	corner(track, 10)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = GREEN
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = track
	corner(fill, 10)
	local shine = Instance.new("UIGradient")
	shine.Color = ColorSequence.new(WHITE, Color3.fromRGB(200, 200, 200))
	shine.Rotation = 90
	shine.Parent = fill
	local gripSeconds = label({
		Text = "3.0s",
		Size = UDim2.new(0, 56, 1, -16),
		Position = UDim2.new(1, -62, 0, 8),
		Parent = grip,
	})
	local gripScale = Instance.new("UIScale")
	gripScale.Parent = grip

	-- ── Stage banner (top centre) ───────────────────────────────────────────
	local banner = panel({
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(300, 46),
		Parent = gui,
	})
	local bannerText = label({
		Text = "STAGE 1",
		Size = UDim2.new(1, -20, 1, -12),
		Position = UDim2.fromOffset(10, 6),
		Parent = banner,
	})

	-- ── Stats (top right) ───────────────────────────────────────────────────
	local stats = panel({
		Name = "Stats",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12),
		Size = UDim2.fromOffset(190, 76),
		Parent = gui,
	})
	local gripStat = label({
		Size = UDim2.new(1, -20, 0.5, -6),
		Position = UDim2.fromOffset(10, 6),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = GREEN,
		Parent = stats,
	})
	local launchStat = label({
		Size = UDim2.new(1, -20, 0.5, -6),
		Position = UDim2.new(0, 10, 0.5, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(110, 200, 255),
		Parent = stats,
	})
	local function refreshStats()
		local g = player:GetAttribute("GripTime")
		local l = player:GetAttribute("LaunchPower")
		gripStat.Text = string.format("✋ Grip  %.1fs", if typeof(g) == "number" then g else Config.BaseGripTime)
		launchStat.Text = string.format("🚀 Launch  x%.2f", if typeof(l) == "number" then l else Config.BaseLaunchPower)
	end
	player:GetAttributeChangedSignal("GripTime"):Connect(refreshStats)
	player:GetAttributeChangedSignal("LaunchPower"):Connect(refreshStats)
	refreshStats()

	-- ── Controls hint (bottom left) ─────────────────────────────────────────
	local hintText = if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		then "Jump to catch a bar\nJoystick: swing & shimmy\nLET GO: launch!"
		else "Jump to catch a bar\nW/S: swing   A/D: shimmy\nSPACE: let go & launch!"
	local hint = panel({
		Name = "Hint",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12),
		Size = UDim2.fromOffset(230, 78),
		BackgroundTransparency = 0.35,
		Parent = gui,
	})
	label({
		Text = hintText,
		TextScaled = false,
		TextSize = 17,
		Size = UDim2.new(1, -20, 1, -12),
		Position = UDim2.fromOffset(10, 6),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		Parent = hint,
	})

	-- ── Stage complete popup (centre) ───────────────────────────────────────
	local popup = label({
		Name = "Popup",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.32),
		Size = UDim2.fromOffset(560, 80),
		Text = "",
		TextColor3 = YELLOW,
		Visible = false,
		Parent = gui,
	})
	local popupScale = Instance.new("UIScale")
	popupScale.Parent = popup
	local popupToken = 0
	local function showPopup(text: string)
		popupToken += 1
		local token = popupToken
		popup.Text = text
		popup.Visible = true
		popupScale.Scale = 0.3
		TweenService:Create(popupScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		task.delay(2.2, function()
			if token == popupToken then
				popup.Visible = false
			end
		end)
	end

	Remotes.get(Remotes.Names.StageReached).OnClientEvent:Connect(function(index: number, name: string)
		bannerText.Text = string.format("STAGE %d · %s", index, string.upper(name))
	end)
	Remotes.get(Remotes.Names.StageCompleted).OnClientEvent:Connect(function(index: number, _name: string)
		showPopup(string.format("STAGE %d COMPLETE! 🎉", index))
	end)

	-- ── Per-frame grip meter ────────────────────────────────────────────────
	local wasHanging = false
	RunService.RenderStepped:Connect(function()
		local isHanging, fraction, secondsLeft = controller.getGrip()
		if isHanging ~= wasHanging then
			wasHanging = isHanging
			grip.Visible = isHanging
			if isHanging then
				gripScale.Scale = 0.85
				TweenService:Create(gripScale, TweenInfo.new(0.15, Enum.EasingStyle.Back), { Scale = 1 }):Play()
			end
		end
		if isHanging then
			local color = gripColor(fraction)
			fill.Size = UDim2.fromScale(fraction, 1)
			fill.BackgroundColor3 = color
			gripTitle.TextColor3 = color
			gripSeconds.Text = string.format("%.1fs", secondsLeft)
			-- Shake when almost out of grip.
			if fraction < 0.25 then
				local t = os.clock() * 40
				grip.Position = UDim2.new(0.5, math.sin(t) * 3, 1, -40)
			else
				grip.Position = UDim2.new(0.5, 0, 1, -40)
			end
		end
	end)
end

return HUD
