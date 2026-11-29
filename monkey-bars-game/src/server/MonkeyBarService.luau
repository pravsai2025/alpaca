--!strict
-- Server side of the monkey bars: checks every grab and enforces the grip timer.
-- Location: ServerScriptService > Server > MonkeyBarService (ModuleScript)
--
-- The swing runs on the client so it feels instant, but the server decides:
--   * whether a grab is allowed (real bar, close enough, not spammed)
--   * how long you can hang (the GripTime attribute, set by the server only)
-- If a client hangs past its grip time, the server makes it let go.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local BarUtil = require(Shared:WaitForChild("BarUtil"))
local Remotes = require(Shared:WaitForChild("Remotes"))

type HangState = {
	Bar: BasePart,
	StartedAt: number,
}

local MonkeyBarService = {}

local hanging: { [Player]: HangState } = {}
local lastGrabAt: { [Player]: number } = {}

local MIN_GRAB_INTERVAL = 0.08

local forceReleaseRemote: RemoteEvent

local function getRoot(player: Player): (Model?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return character, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return character, root
	end
	return character, nil
end

local function setHanging(player: Player, value: boolean)
	local character = player.Character
	if character then
		character:SetAttribute("Hanging", value)
	end
end

local function clear(player: Player)
	if hanging[player] then
		hanging[player] = nil
		setHanging(player, false)
	end
end

-- Seconds this player may hang on one bar. Phase 2 upgrades write the attribute.
function MonkeyBarService.getGripTime(player: Player): number
	local value = player:GetAttribute("GripTime")
	return if typeof(value) == "number" then value else Config.BaseGripTime
end

-- Makes the player let go right now (grip ran out, teleport, etc.).
-- `teleportTo` also moves them there on their own client, so the client's
-- flight code can't put them back where they were.
function MonkeyBarService.forceRelease(player: Player, teleportTo: CFrame?)
	clear(player)
	forceReleaseRemote:FireClient(player, teleportTo)
end

function MonkeyBarService.isHanging(player: Player): boolean
	return hanging[player] ~= nil
end

local function onGrab(player: Player, bar: unknown)
	-- Never trust what the client sends: check the type, then the facts.
	if typeof(bar) ~= "Instance" then
		return
	end
	local barPart = bar :: Instance
	if not barPart:IsA("BasePart") or not CollectionService:HasTag(barPart, Config.BarTag) then
		return
	end
	local course = workspace:FindFirstChild(Config.CourseFolderName)
	if not course or not barPart:IsDescendantOf(course) then
		return
	end

	local now = os.clock()
	if now - (lastGrabAt[player] or 0) < MIN_GRAB_INTERVAL then
		return
	end

	local _, root = getRoot(player)
	if not root then
		return
	end

	local handPos = root.Position + Vector3.yAxis * Config.HangLength
	local distance = math.min(BarUtil.distance(barPart, handPos), BarUtil.distance(barPart, root.Position))
	if distance > Config.ServerGrabMaxDistance then
		-- Too far away to be real. Tell the client to drop it.
		MonkeyBarService.forceRelease(player)
		return
	end

	lastGrabAt[player] = now
	hanging[player] = { Bar = barPart, StartedAt = now }
	setHanging(player, true)
end

local function onRelease(player: Player, _launched: unknown)
	clear(player)
end

local function setUpPlayer(player: Player)
	if player:GetAttribute("GripTime") == nil then
		player:SetAttribute("GripTime", Config.BaseGripTime)
	end
	if player:GetAttribute("LaunchPower") == nil then
		player:SetAttribute("LaunchPower", Config.BaseLaunchPower)
	end
	player.CharacterAdded:Connect(function()
		hanging[player] = nil
	end)
end

function MonkeyBarService.init()
	forceReleaseRemote = Remotes.get(Remotes.Names.ForceRelease)
	Remotes.get(Remotes.Names.BarGrab).OnServerEvent:Connect(onGrab)
	Remotes.get(Remotes.Names.BarRelease).OnServerEvent:Connect(onRelease)

	for _, player in Players:GetPlayers() do
		setUpPlayer(player)
	end
	Players.PlayerAdded:Connect(setUpPlayer)
	Players.PlayerRemoving:Connect(function(player)
		hanging[player] = nil
		lastGrabAt[player] = nil
	end)

	-- Grip timer: the server's word is final.
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		for player, state in hanging do
			local limit = MonkeyBarService.getGripTime(player) + Config.ServerGripTolerance
			if now - state.StartedAt > limit or not state.Bar.Parent then
				MonkeyBarService.forceRelease(player)
			end
		end
	end)
end

return MonkeyBarService
