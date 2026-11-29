--!strict
-- One place that names every RemoteEvent, so client and server always agree.
-- Location: ReplicatedStorage > Shared > Remotes (ModuleScript)
--
-- The server calls Remotes.init() once, which creates the events in
-- ReplicatedStorage > Remotes. Clients call Remotes.get(name), which waits for them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.Names = {
	BarGrab = "BarGrab", -- client -> server: (bar: BasePart)
	BarRelease = "BarRelease", -- client -> server: (launched: boolean)
	ForceRelease = "ForceRelease", -- server -> client: grip ran out or you were teleported
	StageReached = "StageReached", -- server -> client: (stageIndex: number, stageName: string)
	StageCompleted = "StageCompleted", -- server -> client: (stageIndex: number, stageName: string)
}

local FOLDER_NAME = "Remotes"

function Remotes.init()
	assert(RunService:IsServer(), "Remotes.init() is server-only")
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	for _, name in Remotes.Names do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

function Remotes.get(name: string): RemoteEvent
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	return folder:WaitForChild(name) :: RemoteEvent
end

return Remotes
