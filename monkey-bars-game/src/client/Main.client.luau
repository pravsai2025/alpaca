--!strict
-- Client entry point. Starts every client system.
-- Location: StarterPlayer > StarterPlayerScripts > Client > Main (LocalScript)

local MonkeyBarController = require(script.Parent:WaitForChild("MonkeyBarController"))
local HangPose = require(script.Parent:WaitForChild("HangPose"))
local HUD = require(script.Parent:WaitForChild("HUD"))

MonkeyBarController.start()
HangPose.start()
HUD.start(MonkeyBarController)
