--!strict
-- Builds the whole obstacle course from StageDefinitions when the server starts,
-- so nothing has to be placed by hand in Studio.
-- Location: ServerScriptService > Server > CourseBuilder (ModuleScript)
--
-- Layout: the course runs along +Z. Platform 1 is the spawn. Stage N's bars
-- lead from platform N to platform N+1, so the finish of one stage is the
-- start of the next. Every platform has a glowing checkpoint pad.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local StageDefinitions = require(Shared:WaitForChild("StageDefinitions"))

export type PlatformInfo = {
	Index: number, -- 1 = spawn platform; platform N+1 is the finish of stage N
	Part: BasePart,
	Pad: BasePart,
	SpawnCFrame: CFrame, -- where players stand when sent back to this checkpoint
	TopY: number,
}

export type CourseInfo = {
	Folder: Folder,
	Platforms: { PlatformInfo },
	LowestY: number,
}

local CourseBuilder = {}

local ORIGIN = Vector3.new(0, 80, 0)
local PLATFORM_LENGTH = 28
local PLATFORM_WIDTH = 26
local PLATFORM_THICKNESS = 2
local BAR_THICKNESS = 0.7
local DEFAULT_BAR_WIDTH = 12
local POST_DEPTH = 45

local METAL = Color3.fromRGB(60, 64, 78)

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(p :: any)[key] = value
	end
	return p
end

-- A cylinder between two points (used for rails and posts).
local function rod(name: string, a: Vector3, b: Vector3, thickness: number, color: Color3, parent: Instance): Part
	local length = (b - a).Magnitude
	-- Cylinders run along X, so aim the part's RightVector from a to b.
	-- (Use a different "up" for vertical rods so lookAt never gets parallel vectors.)
	local dir = (b - a).Unit
	local up = if math.abs(dir.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
	local cf = CFrame.lookAt((a + b) / 2, b, up) * CFrame.Angles(0, math.rad(90), 0)
	local p = part({
		Name = name,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(length, thickness, thickness),
		CFrame = cf,
		Color = color,
		Material = Enum.Material.Metal,
		Parent = parent,
	})
	return p
end

local function buildPlatform(index: number, frontZ: number, topY: number, color: Color3, label: string, parent: Instance): PlatformInfo
	local center = Vector3.new(0, topY - PLATFORM_THICKNESS / 2, frontZ + PLATFORM_LENGTH / 2)
	local platform = part({
		Name = "Platform" .. index,
		Size = Vector3.new(PLATFORM_WIDTH, PLATFORM_THICKNESS, PLATFORM_LENGTH),
		Position = center,
		Color = color:Lerp(Color3.new(1, 1, 1), 0.55),
		Material = Enum.Material.SmoothPlastic,
		Parent = parent,
	})

	-- Coloured trim round the edge so platforms read clearly against the pit.
	local trim = part({
		Name = "Trim",
		Size = Vector3.new(PLATFORM_WIDTH + 0.6, PLATFORM_THICKNESS * 0.6, PLATFORM_LENGTH + 0.6),
		Position = center - Vector3.new(0, PLATFORM_THICKNESS * 0.35, 0),
		Color = color,
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanQuery = false,
		Parent = platform,
	})
	trim.CastShadow = false

	-- Checkpoint pad: touching it saves your progress (CheckpointService handles that).
	local pad = part({
		Name = "CheckpointPad",
		Size = Vector3.new(PLATFORM_WIDTH - 4, 0.3, 6),
		Position = Vector3.new(0, topY + 0.15, frontZ + PLATFORM_LENGTH / 2),
		Color = color,
		Material = Enum.Material.Neon,
		CanCollide = false,
		Parent = platform,
	})
	pad:SetAttribute("PlatformIndex", index)

	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromScale(14, 3)
	sign.StudsOffsetWorldSpace = Vector3.new(0, 7, 0)
	sign.AlwaysOnTop = false
	sign.LightInfluence = 0
	sign.MaxDistance = 250
	sign.Parent = pad
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = label
	text.TextScaled = true
	text.Font = Enum.Font.FredokaOne
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Parent = sign
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = color:Lerp(Color3.new(0, 0, 0), 0.5)
	stroke.Parent = text

	-- Players stand at the back of the platform, facing down the course.
	local spawnPos = Vector3.new(0, topY + 3.5, frontZ + PLATFORM_LENGTH * 0.25)
	return {
		Index = index,
		Part = platform,
		Pad = pad,
		SpawnCFrame = CFrame.lookAt(spawnPos, spawnPos + Vector3.zAxis),
		TopY = topY,
	}
end

local function buildBar(stageIndex: number, barIndex: number, position: Vector3, width: number, color: Color3, parent: Instance): Part
	local bar = part({
		Name = string.format("Bar_%d_%d", stageIndex, barIndex),
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(width, BAR_THICKNESS, BAR_THICKNESS),
		-- Identity rotation: cylinder axis = world X, square to the course (+Z).
		CFrame = CFrame.new(position),
		Color = color,
		Material = Enum.Material.Neon,
		-- Bars don't collide: you catch them by getting your hands close.
		-- That stops heads bonking on bars and players standing on top of them.
		CanCollide = false,
		CanQuery = true,
		CanTouch = false,
		Parent = parent,
	})
	bar:SetAttribute("Stage", stageIndex)
	CollectionService:AddTag(bar, Config.BarTag)

	-- Support posts on both ends, down into the pit.
	local half = width / 2 + 0.45
	for _, side in { -1, 1 } do
		local top = position + Vector3.new(side * half, 0.6, 0)
		rod("Post", top, top - Vector3.new(0, POST_DEPTH, 0), 0.9, METAL, bar)
	end
	return bar
end

local function setUpLighting()
	Lighting.ClockTime = 14.5
	Lighting.Brightness = 2.2
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 170)
	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		local atmosphere = Instance.new("Atmosphere")
		atmosphere.Density = 0.3
		atmosphere.Haze = 1.2
		atmosphere.Color = Color3.fromRGB(200, 215, 255)
		atmosphere.Decay = Color3.fromRGB(120, 140, 200)
		atmosphere.Parent = Lighting
	end
	if not Lighting:FindFirstChildOfClass("BloomEffect") then
		local bloom = Instance.new("BloomEffect")
		bloom.Intensity = 0.6
		bloom.Size = 24
		bloom.Threshold = 1.6
		bloom.Parent = Lighting
	end
end

function CourseBuilder.build(): CourseInfo
	local old = workspace:FindFirstChild(Config.CourseFolderName)
	if old then
		old:Destroy()
	end
	-- Remove the default baseplate so the course floats in the sky.
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end

	setUpLighting()

	local folder = Instance.new("Folder")
	folder.Name = Config.CourseFolderName

	local platforms: { PlatformInfo } = {}
	local lowestY = ORIGIN.Y

	-- Platform 1: spawn.
	local firstColor = StageDefinitions[1] and StageDefinitions[1].Color or Color3.fromRGB(85, 200, 255)
	local current = buildPlatform(1, ORIGIN.Z, ORIGIN.Y, firstColor, "START", folder)
	table.insert(platforms, current)

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(6, 0.2, 6)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.CFrame = CFrame.new(current.SpawnCFrame.Position - Vector3.new(0, 3.4, 0))
	spawn.Parent = folder

	for stageIndex, stage in StageDefinitions do
		local stageFolder = Instance.new("Folder")
		stageFolder.Name = string.format("Stage%d_%s", stageIndex, (stage.Name:gsub("%s", "")))
		stageFolder.Parent = folder

		local backZ = current.Part.Position.Z + PLATFORM_LENGTH / 2
		local z = backZ
		local y = current.TopY + stage.FirstBarHeight
		local previousRailPoints: { Vector3 }? = nil

		for barIndex, spec in stage.Bars do
			z += spec.Gap
			if barIndex > 1 then
				y += spec.Rise or 0
			end
			local width = spec.Width or DEFAULT_BAR_WIDTH
			buildBar(stageIndex, barIndex, Vector3.new(0, y, z), width, stage.Color, stageFolder)

			-- Side rails link the post tops, so the bars read as one monkey-bar frame.
			local half = width / 2 + 0.45
			local railPoints = {
				Vector3.new(-half, y + 0.6, z),
				Vector3.new(half, y + 0.6, z),
			}
			if previousRailPoints then
				for i = 1, 2 do
					local railFrom = previousRailPoints[i]
					local railTo = railPoints[i]
					local rail = rod("Rail", railFrom, railTo, 0.5, METAL, stageFolder)
					rail.CanCollide = false
					rail.CanQuery = false
				end
			end
			previousRailPoints = railPoints
			lowestY = math.min(lowestY, y)
		end

		local finishTop = y - stage.EndDrop
		local finishFront = z + stage.EndGap
		local isLast = stageIndex == #StageDefinitions
		local nextColor = if isLast then stage.Color else StageDefinitions[stageIndex + 1].Color
		local label = if isLast
			then string.format("STAGE %d CLEAR!", stageIndex)
			else string.format("STAGE %d: %s", stageIndex + 1, StageDefinitions[stageIndex + 1].Name:upper())
		current = buildPlatform(stageIndex + 1, finishFront, finishTop, nextColor, label, folder)
		table.insert(platforms, current)
		lowestY = math.min(lowestY, finishTop)
	end

	-- First platform's sign shows stage 1's name.
	local firstSign = platforms[1].Pad:FindFirstChild("Sign")
	local firstLabel = firstSign and firstSign:FindFirstChildOfClass("TextLabel")
	if firstLabel and StageDefinitions[1] then
		firstLabel.Text = "STAGE 1: " .. StageDefinitions[1].Name:upper()
	end

	-- Glowing slime pit under the whole course. Falling in sends you back.
	local courseEnd = current.Part.Position.Z + PLATFORM_LENGTH
	local pitLength = courseEnd - ORIGIN.Z + 200
	part({
		Name = "Pit",
		Size = Vector3.new(400, 2, pitLength),
		Position = Vector3.new(0, lowestY - Config.FallDepth - 15, ORIGIN.Z + pitLength / 2 - 100),
		Color = Color3.fromRGB(150, 60, 255),
		Material = Enum.Material.Neon,
		Parent = folder,
	})

	folder.Parent = workspace
	return {
		Folder = folder,
		Platforms = platforms,
		LowestY = lowestY,
	}
end

return CourseBuilder
