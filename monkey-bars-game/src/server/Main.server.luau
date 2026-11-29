--!strict
-- Server entry point. Starts every server system in the right order.
-- Location: ServerScriptService > Server > Main (Script)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local CourseBuilder = require(script.Parent:WaitForChild("CourseBuilder"))
local MonkeyBarService = require(script.Parent:WaitForChild("MonkeyBarService"))
local CheckpointService = require(script.Parent:WaitForChild("CheckpointService"))

-- 1. RemoteEvents first, so clients waiting on them can carry on.
Remotes.init()

-- 2. Build the course into Workspace.
local course = CourseBuilder.build()

-- 3. Gameplay systems.
MonkeyBarService.init()
CheckpointService.init(course)

print(string.format("[MonkeyBars] Server ready: %d platforms built.", #course.Platforms))
