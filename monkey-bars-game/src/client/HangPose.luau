--!strict
-- Raises characters' arms over their heads while they hang on a bar.
-- Location: StarterPlayer > StarterPlayerScripts > Client > HangPose (ModuleScript)
--
-- No animation upload needed: we turn the shoulder joints (Motor6D.C0) while
-- the character's "Hanging" attribute is true. Every client does this for
-- every character, so all players see each other hanging properly.
-- Works with both R15 and R6 rigs.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local HangPose = {}

type Joint = { Motor: Motor6D, Rest: CFrame, Raised: CFrame }

local function findJoints(character: Model): { Joint }
	local joints: { Joint } = {}
	local function add(motor: Instance?, raise: CFrame)
		if motor and motor:IsA("Motor6D") then
			table.insert(joints, { Motor = motor, Rest = motor.C0, Raised = motor.C0 * raise })
		end
	end

	local rightArm = character:FindFirstChild("RightUpperArm")
	local leftArm = character:FindFirstChild("LeftUpperArm")
	if rightArm or leftArm then
		-- R15: shoulder frames line up with the torso, so turning half a circle
		-- about X swings the arm from down to straight up (slightly spread).
		add(rightArm and rightArm:FindFirstChild("RightShoulder"), CFrame.Angles(math.pi, 0, -0.12))
		add(leftArm and leftArm:FindFirstChild("LeftShoulder"), CFrame.Angles(math.pi, 0, 0.12))
	else
		-- R6: the shoulder's swing axis is its local Z.
		local torso = character:FindFirstChild("Torso")
		add(torso and torso:FindFirstChild("Right Shoulder"), CFrame.Angles(0, 0, math.pi))
		add(torso and torso:FindFirstChild("Left Shoulder"), CFrame.Angles(0, 0, -math.pi))
	end
	return joints
end

local function watchCharacter(character: Model)
	-- Joints are created as the rig loads; wait briefly for them.
	local joints: { Joint } = {}
	for _ = 1, 50 do
		joints = findJoints(character)
		if #joints >= 2 then
			break
		end
		task.wait(0.1)
	end
	if #joints == 0 then
		return
	end

	local info = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function apply()
		local raised = character:GetAttribute("Hanging") == true
		for _, joint in joints do
			if joint.Motor.Parent then
				TweenService:Create(joint.Motor, info, { C0 = if raised then joint.Raised else joint.Rest }):Play()
			end
		end
	end
	character:GetAttributeChangedSignal("Hanging"):Connect(apply)
	apply()
end

local function watchPlayer(player: Player)
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

function HangPose.start()
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)
end

return HangPose
