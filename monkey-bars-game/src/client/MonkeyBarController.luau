--!strict
-- The monkey bar mechanics: catching bars, swinging, letting go, and flying.
-- Location: StarterPlayer > StarterPlayerScripts > Client > MonkeyBarController (ModuleScript)
--
-- The local player's character has three modes:
--   Normal  - a regular Roblox humanoid (walking, jumping). Jump near a bar to catch it.
--   Hanging - the character is a pendulum under the bar. We work out the swing
--             ourselves each frame, so it is smooth and the same for everyone.
--   Flying  - after letting go we run our own arc (custom gravity + steering)
--             until you catch another bar or land.
--
-- Controls (work on keyboard, gamepad and touch):
--   Move forward/back  : pump the swing      Move left/right : shimmy along the bar
--   Jump (Space / A / LET GO button) : let go and launch

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local BarUtil = require(Shared:WaitForChild("BarUtil"))
local Remotes = require(Shared:WaitForChild("Remotes"))

type Mode = "Normal" | "Hanging" | "Flying"

local Controller = {}

local player = Players.LocalPlayer
local UP = Vector3.yAxis
local RELEASE_ACTION = "MonkeyBarRelease"

-- Character references
local character: Model? = nil
local humanoid: Humanoid? = nil
local root: BasePart? = nil

-- Mode and swing state
local mode: Mode = "Normal"
local bar: BasePart? = nil
local forward = Vector3.zAxis -- direction we swing and launch toward
local theta = 0 -- swing angle (radians), 0 = straight down, + = forward
local omega = 0 -- swing speed (radians/s)
local along = 0 -- hand position along the bar, from its centre
local holdStart = 0
local blendTime = 0
local blendFrom = CFrame.identity

-- Flight state
local flightPos = Vector3.zero
local flightVel = Vector3.zero
local flightStart = 0
local steerUsed = 0

-- Catch rules
local lastBar: BasePart? = nil -- can't re-catch the bar you just let go of until you land
local lastReleaseAt = 0
local prevHand: Vector3? = nil

local bars: { [BasePart]: boolean } = {}
local castParams = RaycastParams.new()
castParams.FilterType = Enum.RaycastFilterType.Exclude
castParams.RespectCanCollide = true -- bars and rails don't collide, so they're ignored too

local controls: any = nil
local grabRemote: RemoteEvent
local releaseRemote: RemoteEvent

local grabSound: Sound
local launchSound: Sound

-- ── Helpers ─────────────────────────────────────────────────────────────────

local function getControls(): any
	if controls == nil then
		local ok, result = pcall(function()
			local playerModule = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule") :: any)
			return playerModule:GetControls()
		end)
		controls = if ok then result else false
	end
	return controls
end

-- Movement input in world space, relative to the camera (like normal walking).
local function getMoveWorld(): Vector3
	local c = getControls()
	if not c then
		return Vector3.zero
	end
	local move: Vector3 = c:GetMoveVector()
	if move.Magnitude < 0.05 then
		return Vector3.zero
	end
	local camera = workspace.CurrentCamera
	local look = camera.CFrame.LookVector
	local right = camera.CFrame.RightVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local flatRight = Vector3.new(right.X, 0, right.Z)
	if flatLook.Magnitude < 1e-3 or flatRight.Magnitude < 1e-3 then
		return Vector3.zero
	end
	local world = flatRight.Unit * move.X - flatLook.Unit * move.Z
	return if world.Magnitude > 1 then world.Unit else world
end

local function flat(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-3 then f.Unit else fallback
end

local function gripTime(): number
	local value = player:GetAttribute("GripTime")
	return if typeof(value) == "number" then value else Config.BaseGripTime
end

local function launchPower(): number
	local value = player:GetAttribute("LaunchPower")
	return if typeof(value) == "number" then value else Config.BaseLaunchPower
end

local function makeSound(id: string, volume: number): Sound
	local sound = Instance.new("Sound")
	sound.SoundId = id
	sound.Volume = volume
	sound.Parent = SoundService
	return sound
end

local function fovKick()
	local camera = workspace.CurrentCamera
	local base = 70
	camera.FieldOfView = base
	local out = TweenService:Create(
		camera,
		TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ FieldOfView = base + 9 }
	)
	out:Play()
	out.Completed:Once(function()
		TweenService:Create(camera, TweenInfo.new(0.5, Enum.EasingStyle.Sine), { FieldOfView = base }):Play()
	end)
end

local function setPhysicsState()
	if humanoid and humanoid:GetState() ~= Enum.HumanoidStateType.Physics then
		humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	end
end

-- Pendulum position and facing for the current swing.
local function swingCFrame(currentBar: BasePart): (CFrame, Vector3)
	local L = Config.HangLength
	local pivot = currentBar.CFrame:PointToWorldSpace(Vector3.new(along, 0, 0))
	local s, c = math.sin(theta), math.cos(theta)
	local pos = pivot + forward * (L * s) - UP * (L * c)
	local tangent = forward * c + UP * s -- direction of travel for +omega
	local bodyUp = UP * c - forward * s -- points from body to the bar
	return CFrame.lookAt(pos, pos + tangent, bodyUp), tangent
end

-- ── Mode changes ────────────────────────────────────────────────────────────

local releaseBar: (launched: boolean) -> ()

local function endFlight(velocity: Vector3)
	if mode ~= "Flying" then
		return
	end
	mode = "Normal"
	prevHand = nil
	if humanoid and root then
		humanoid.AutoRotate = true
		root.AssemblyLinearVelocity = velocity
		root.AssemblyAngularVelocity = Vector3.zero
		humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
	end
end

local function startFlight(velocity: Vector3, facing: Vector3)
	if not root then
		return
	end
	mode = "Flying"
	flightPos = root.Position
	flightVel = velocity
	flightStart = os.clock()
	steerUsed = 0
	prevHand = nil
	local heading = flat(velocity, flat(facing, Vector3.zAxis))
	root.CFrame = CFrame.lookAt(flightPos, flightPos + heading)
	root.AssemblyLinearVelocity = velocity
	root.AssemblyAngularVelocity = Vector3.zero
end

local function onReleaseAction(_name: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin and mode == "Hanging" and os.clock() - holdStart > 0.08 then
		releaseBar(true)
	end
	return Enum.ContextActionResult.Sink
end

local function grab(target: BasePart)
	if not (humanoid and root and character) then
		return
	end
	local velocity = if mode == "Flying" then flightVel else root.AssemblyLinearVelocity
	local hint = flat(velocity, flat(root.CFrame.LookVector, Vector3.zAxis))
	if Vector3.new(velocity.X, 0, velocity.Z).Magnitude < 2 then
		hint = flat(root.CFrame.LookVector, hint)
	end

	forward = BarUtil.swingForward(target, hint)
	local pivot, offset = BarUtil.closestPoint(target, root.Position)
	local limit = math.max(target.Size.X / 2 - 0.8, 0)
	along = math.clamp(offset, -limit, limit)

	-- Start the swing where the body already is, carrying its momentum.
	local d = root.Position - pivot
	local maxStart = math.rad(70)
	theta = math.clamp(math.atan2(d:Dot(forward), -d.Y), -maxStart, maxStart)
	local tangent = forward * math.cos(theta) + UP * math.sin(theta)
	omega = math.clamp(velocity:Dot(tangent) / Config.HangLength, -9, 9)

	mode = "Hanging"
	bar = target
	holdStart = os.clock()
	blendTime = 0
	blendFrom = root.CFrame
	prevHand = nil

	humanoid.AutoRotate = false
	setPhysicsState()
	character:SetAttribute("Hanging", true) -- instant arm pose locally; the server sets it for everyone
	grabSound:Play()

	ContextActionService:BindActionAtPriority(
		RELEASE_ACTION,
		onReleaseAction,
		true,
		Enum.ContextActionPriority.High.Value,
		Enum.KeyCode.Space,
		Enum.KeyCode.ButtonA
	)
	ContextActionService:SetTitle(RELEASE_ACTION, "LET GO")
	ContextActionService:SetPosition(RELEASE_ACTION, UDim2.new(1, -150, 1, -150))

	grabRemote:FireServer(target)
end

releaseBar = function(launched: boolean)
	if mode ~= "Hanging" then
		return
	end
	local currentBar = bar
	local tangent = forward * math.cos(theta) + UP * math.sin(theta)
	local velocity = tangent * (Config.HangLength * omega * Config.MomentumCarry)
	local facing = forward

	if launched then
		-- Hold back while letting go to launch backwards instead.
		if getMoveWorld():Dot(forward) < -0.5 then
			facing = -forward
		end
		-- Launch power scales distance fully, and height more gently, so
		-- upgraded players go far without shooting into the sky.
		local power = launchPower()
		velocity += facing * (Config.LaunchForward * power) + UP * (Config.LaunchUp * math.sqrt(power))
		launchSound:Play()
		fovKick()
	end

	mode = "Normal" -- startFlight switches to Flying
	bar = nil
	lastBar = currentBar
	lastReleaseAt = os.clock()
	ContextActionService:UnbindAction(RELEASE_ACTION)
	if character then
		character:SetAttribute("Hanging", false)
	end
	releaseRemote:FireServer(launched)

	-- Stand upright before flying.
	if root then
		local pos = root.Position
		root.CFrame = CFrame.lookAt(pos, pos + flat(facing, Vector3.zAxis))
	end
	startFlight(velocity, facing)
end

-- Catch the closest bar the hands are touching. `fromHand`→`toHand` is the
-- hands' path this frame, so fast players can't fly straight through a bar.
local function tryGrab(fromHand: Vector3, toHand: Vector3): boolean
	if os.clock() - lastReleaseAt < Config.RegrabCooldown then
		return false
	end
	local mid = (fromHand + toHand) / 2
	local best: BasePart? = nil
	local bestDistance = Config.GrabRadius
	for candidate in bars do
		if candidate ~= lastBar and candidate.Parent then
			local d = math.min(BarUtil.distance(candidate, toHand), BarUtil.distance(candidate, mid))
			if d < bestDistance then
				best, bestDistance = candidate, d
			end
		end
	end
	if best then
		grab(best)
		return true
	end
	return false
end

-- ── Per-frame updates ───────────────────────────────────────────────────────

local function updateNormal()
	if not (humanoid and root) then
		return
	end
	if humanoid.FloorMaterial ~= Enum.Material.Air then
		lastBar = nil -- touching the ground resets the "same bar" rule
		prevHand = nil
		return
	end
	local state = humanoid:GetState()
	if state ~= Enum.HumanoidStateType.Jumping and state ~= Enum.HumanoidStateType.Freefall then
		prevHand = nil
		return
	end
	local hand = root.Position + UP * Config.HangLength
	tryGrab(prevHand or hand, hand)
	prevHand = hand
end

local function updateHanging(dt: number)
	local currentBar = bar
	if not (root and currentBar and currentBar.Parent) then
		releaseBar(false)
		return
	end
	setPhysicsState()

	local move = getMoveWorld()
	local axis = currentBar.CFrame.RightVector
	local pushForward = move:Dot(forward)
	local pushSide = move:Dot(axis)

	-- Pumping: pushing the way you're already moving adds a lot of energy,
	-- pushing against it adds a little. Holding forward builds a big swing.
	local pump = 0
	if math.abs(pushForward) > 0.1 then
		local withMotion = omega * pushForward >= 0 or math.abs(omega) < 0.6
		pump = Config.PumpStrength * pushForward * (if withMotion then 1 else 0.35)
	end

	local L = Config.HangLength
	local alpha = -(Config.SwingGravity / L) * math.sin(theta) - Config.SwingDamping * omega + pump
	omega += alpha * dt
	theta += omega * dt
	local maxAngle = math.rad(Config.MaxSwingAngle)
	if theta > maxAngle then
		theta = maxAngle
		omega = math.min(omega, 0)
	elseif theta < -maxAngle then
		theta = -maxAngle
		omega = math.max(omega, 0)
	end

	local limit = math.max(currentBar.Size.X / 2 - 0.8, 0)
	along = math.clamp(along + pushSide * Config.ShimmySpeed * dt, -limit, limit)

	local target, tangent = swingCFrame(currentBar)
	local cf = target
	if blendTime < Config.GrabBlendTime then
		blendTime += dt
		local k = math.clamp(blendTime / Config.GrabBlendTime, 0, 1)
		k = k * k * (3 - 2 * k) -- smoothstep
		cf = blendFrom:Lerp(target, k)
	end
	root.CFrame = cf
	root.AssemblyLinearVelocity = tangent * (L * omega)
	root.AssemblyAngularVelocity = Vector3.zero

	if os.clock() - holdStart >= gripTime() then
		releaseBar(false) -- grip gave out: drop with whatever swing you had
	end
end

local function updateFlying(dt: number)
	if not root then
		return
	end
	setPhysicsState()

	local heading = flat(flightVel, flat(root.CFrame.LookVector, Vector3.zAxis))
	local side = heading:Cross(UP) -- to the right of the heading

	-- A little sideways steering to line up with the next bar.
	local steer = getMoveWorld():Dot(side)
	if math.abs(steer) > 0.1 then
		local wanted = math.clamp(steerUsed + steer * Config.AirSteer * dt, -Config.AirSteerMax, Config.AirSteerMax)
		flightVel += side * (wanted - steerUsed)
		steerUsed = wanted
	end

	flightVel -= UP * (Config.FlightGravity * dt)
	local delta = flightVel * dt

	-- Sphere covering legs to chest, so we land on platforms and stop at walls.
	if delta.Magnitude > 1e-4 then
		local hit = workspace:Spherecast(flightPos - UP, 2, delta, castParams)
		if hit then
			local stopAt = flightPos + delta.Unit * math.max(hit.Distance - 0.05, 0)
			root.CFrame = CFrame.lookAt(stopAt, stopAt + heading)
			if hit.Normal.Y > 0.55 then
				endFlight(Vector3.new(flightVel.X * 0.4, math.min(flightVel.Y, 0) * 0.2, flightVel.Z * 0.4))
			else
				local slide = flightVel - hit.Normal * flightVel:Dot(hit.Normal)
				endFlight(slide * 0.5)
			end
			return
		end
	end

	local fromHand = flightPos + UP * Config.HangLength
	flightPos += delta
	local toHand = flightPos + UP * Config.HangLength

	root.CFrame = CFrame.lookAt(flightPos, flightPos + heading)
	root.AssemblyLinearVelocity = flightVel
	root.AssemblyAngularVelocity = Vector3.zero

	if tryGrab(fromHand, toHand) then
		return
	end
	if os.clock() - flightStart > 6 then
		endFlight(flightVel)
	end
end

local function onStep(dt: number)
	if not (humanoid and root) or humanoid.Health <= 0 then
		return
	end
	dt = math.min(dt, 1 / 20) -- don't explode after a lag spike
	if mode == "Hanging" then
		updateHanging(dt)
	elseif mode == "Flying" then
		updateFlying(dt)
	else
		updateNormal()
	end
end

-- ── Setup ───────────────────────────────────────────────────────────────────

local function resetState()
	if mode == "Hanging" then
		ContextActionService:UnbindAction(RELEASE_ACTION)
	end
	mode = "Normal"
	bar = nil
	lastBar = nil
	prevHand = nil
end

local function onCharacterAdded(newCharacter: Model)
	resetState()
	character = newCharacter
	humanoid = newCharacter:WaitForChild("Humanoid") :: Humanoid
	root = newCharacter:WaitForChild("HumanoidRootPart") :: BasePart
	castParams.FilterDescendantsInstances = { newCharacter }
	local thisHumanoid = humanoid :: Humanoid
	thisHumanoid.Died:Connect(function()
		if humanoid == thisHumanoid then
			resetState()
		end
	end)
end

local function onForceRelease(teleportTo: unknown)
	if mode == "Hanging" then
		releaseBar(false)
	end
	if typeof(teleportTo) == "CFrame" and character and root then
		endFlight(Vector3.zero)
		mode = "Normal"
		lastBar = nil
		character:PivotTo(teleportTo)
		root.AssemblyLinearVelocity = Vector3.zero
		if humanoid then
			humanoid.AutoRotate = true
			humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
		end
	end
end

-- For the UI: (isHanging, fraction of grip left 0..1, seconds left)
function Controller.getGrip(): (boolean, number, number)
	if mode ~= "Hanging" then
		return false, 1, gripTime()
	end
	local total = gripTime()
	local left = math.max(total - (os.clock() - holdStart), 0)
	return true, left / total, left
end

function Controller.getMode(): Mode
	return mode
end

function Controller.start()
	grabRemote = Remotes.get(Remotes.Names.BarGrab)
	releaseRemote = Remotes.get(Remotes.Names.BarRelease)
	Remotes.get(Remotes.Names.ForceRelease).OnClientEvent:Connect(onForceRelease)

	grabSound = makeSound("rbxasset://sounds/clickfast.wav", 0.6)
	launchSound = makeSound("rbxasset://sounds/swoosh.wav", 0.7)

	local function addBar(instance: Instance)
		if instance:IsA("BasePart") then
			bars[instance] = true
		end
	end
	for _, instance in CollectionService:GetTagged(Config.BarTag) do
		addBar(instance)
	end
	CollectionService:GetInstanceAddedSignal(Config.BarTag):Connect(addBar)
	CollectionService:GetInstanceRemovedSignal(Config.BarTag):Connect(function(instance)
		bars[instance :: BasePart] = nil
	end)

	if player.Character then
		task.spawn(onCharacterAdded, player.Character)
	end
	player.CharacterAdded:Connect(onCharacterAdded)

	-- Touch players: the jump button also lets go (the LET GO button is the main one).
	UserInputService.JumpRequest:Connect(function()
		if UserInputService.TouchEnabled and mode == "Hanging" and os.clock() - holdStart > 0.25 then
			releaseBar(true)
		end
	end)

	RunService.PreSimulation:Connect(onStep)
end

return Controller
