--!strict
-- Checkpoints, falling, and stage completion.
-- Location: ServerScriptService > Server > CheckpointService (ModuleScript)
--
-- Player attributes (server-owned, so they replicate to the client for UI):
--   Checkpoint   = index of the platform you respawn on (1 = spawn)
--   HighestStage = furthest stage you have finished
--
-- Phase 3 connects Brainrot rewards to CheckpointService.StageCompleted.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local StageDefinitions = require(Shared:WaitForChild("StageDefinitions"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local CourseBuilder = require(script.Parent:WaitForChild("CourseBuilder"))
local MonkeyBarService = require(script.Parent:WaitForChild("MonkeyBarService"))

local CheckpointService = {}

-- Fires (player, stageIndex) the first time in a session a player finishes a stage.
local stageCompletedEvent = Instance.new("BindableEvent")
CheckpointService.StageCompleted = stageCompletedEvent.Event

local course: CourseBuilder.CourseInfo
local completedThisSession: { [Player]: { [number]: boolean } } = {}
local lastTeleport: { [Player]: number } = {}

local stageReachedRemote: RemoteEvent
local stageCompletedRemote: RemoteEvent

local function getCheckpoint(player: Player): number
	local value = player:GetAttribute("Checkpoint")
	return if typeof(value) == "number" then value else 1
end

local function platformFor(player: Player): CourseBuilder.PlatformInfo
	local index = math.clamp(getCheckpoint(player), 1, #course.Platforms)
	return course.Platforms[index]
end

-- Sends the player back to their checkpoint platform.
function CheckpointService.sendToCheckpoint(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local target = platformFor(player).SpawnCFrame
	lastTeleport[player] = os.clock()
	MonkeyBarService.forceRelease(player, target)
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(target)
end

local function onPadTouched(platform: CourseBuilder.PlatformInfo, hit: BasePart)
	local character = hit:FindFirstAncestorOfClass("Model")
	local player = character and Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local current = getCheckpoint(player)
	if platform.Index <= current then
		return
	end
	-- Must reach checkpoints in order: no skipping ahead by flinging yourself.
	if platform.Index > current + 1 then
		return
	end

	player:SetAttribute("Checkpoint", platform.Index)

	local finishedStage = platform.Index - 1
	local highest = player:GetAttribute("HighestStage")
	if typeof(highest) ~= "number" or finishedStage > highest then
		player:SetAttribute("HighestStage", finishedStage)
	end

	local done = completedThisSession[player]
	if done and not done[finishedStage] then
		done[finishedStage] = true
		local stage = StageDefinitions[finishedStage]
		stageCompletedRemote:FireClient(player, finishedStage, stage and stage.Name or "")
		stageCompletedEvent:Fire(player, finishedStage)
	end

	local nextStage = StageDefinitions[platform.Index]
	if nextStage then
		stageReachedRemote:FireClient(player, platform.Index, nextStage.Name)
	end
end

local function onCharacterAdded(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not root then
		return
	end
	-- Wait a frame so the default spawn finishes, then move to the checkpoint.
	-- (Always move, in case the player spawned before the course was built.)
	task.wait()
	character:PivotTo(platformFor(player).SpawnCFrame)
	local index = getCheckpoint(player)
	local stage = StageDefinitions[index]
	if stage then
		stageReachedRemote:FireClient(player, index, stage.Name)
	end
end

local function setUpPlayer(player: Player)
	completedThisSession[player] = {}
	if player:GetAttribute("Checkpoint") == nil then
		player:SetAttribute("Checkpoint", 1)
	end
	if player:GetAttribute("HighestStage") == nil then
		player:SetAttribute("HighestStage", 0)
	end
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

function CheckpointService.init(courseInfo: CourseBuilder.CourseInfo)
	course = courseInfo
	stageReachedRemote = Remotes.get(Remotes.Names.StageReached)
	stageCompletedRemote = Remotes.get(Remotes.Names.StageCompleted)

	for _, platform in course.Platforms do
		platform.Pad.Touched:Connect(function(hit)
			onPadTouched(platform, hit)
		end)
	end

	for _, player in Players:GetPlayers() do
		setUpPlayer(player)
	end
	Players.PlayerAdded:Connect(setUpPlayer)
	Players.PlayerRemoving:Connect(function(player)
		completedThisSession[player] = nil
		lastTeleport[player] = nil
	end)

	-- Falling check by height (more reliable than touch parts for fast-moving players).
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local fallY = math.min(platformFor(player).TopY, course.LowestY) - Config.FallDepth
				if root.Position.Y < fallY and now - (lastTeleport[player] or 0) > 0.5 then
					CheckpointService.sendToCheckpoint(player)
				end
			end
		end
	end)
end

return CheckpointService
