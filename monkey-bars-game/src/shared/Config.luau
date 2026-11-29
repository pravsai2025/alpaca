--!strict
-- Shared tuning values for the monkey bar mechanics.
-- Location: ReplicatedStorage > Shared > Config (ModuleScript)
--
-- Every number that changes how the game *feels* lives here, so tuning is a
-- one-file job. The server and the client both read this module.

local Config = {}

-- ── Grip ─────────────────────────────────────────────────────────────────────
-- How long (seconds) a player can hang on one bar before automatically letting go.
-- Grip upgrades (Phase 2) raise the player's "GripTime" attribute above this.
Config.BaseGripTime = 3

-- Extra seconds the server allows before it forces a release. This covers
-- network latency so honest players never get force-released early.
Config.ServerGripTolerance = 0.75

-- ── Launch ───────────────────────────────────────────────────────────────────
-- Velocity added (studs/s) when a player releases a bar on purpose.
-- Launch upgrades (Phase 2) raise the player's "LaunchPower" attribute,
-- which multiplies these two numbers.
Config.BaseLaunchPower = 1
Config.LaunchForward = 16
Config.LaunchUp = 22
-- How much of the swing's own speed carries into the launch (1 = all of it).
Config.MomentumCarry = 1

-- ── Swing (pendulum) ─────────────────────────────────────────────────────────
-- Distance from the bar to the character's HumanoidRootPart while hanging.
Config.HangLength = 4.2
-- Gravity used for the pendulum. Lower than world gravity = floatier swing.
Config.SwingGravity = 110
-- Angular acceleration (rad/s^2) applied while the player "pumps" the swing.
Config.PumpStrength = 7
-- Swing friction. Higher = the swing dies down faster.
Config.SwingDamping = 0.55
-- Largest swing angle in degrees, front or back.
Config.MaxSwingAngle = 80
-- Speed (studs/s) of shimmying sideways along a bar with A/D.
Config.ShimmySpeed = 8
-- Seconds spent easing from where you grabbed into the hanging pose.
Config.GrabBlendTime = 0.12

-- ── Flight (after release) ───────────────────────────────────────────────────
-- Gravity while flying after a release. Lower than world gravity (196.2) so
-- launches arc nicely instead of dropping like a rock.
Config.FlightGravity = 140
-- Sideways steering while flying (studs/s^2), so players can line up with bars.
Config.AirSteer = 30
-- Most sideways speed steering can add.
Config.AirSteerMax = 10

-- ── Grabbing ─────────────────────────────────────────────────────────────────
-- How close (studs) your hands have to be to a bar to catch it.
Config.GrabRadius = 3.5
-- Seconds after a release before you can catch any bar.
Config.RegrabCooldown = 0.18
-- How far (studs) the server lets a grab be from the bar before rejecting it.
-- This is loose on purpose: it allows for lag but still blocks teleport grabs.
Config.ServerGrabMaxDistance = 14

-- ── World ────────────────────────────────────────────────────────────────────
-- CollectionService tag that marks a part as a grabbable bar.
Config.BarTag = "MonkeyBar"
-- Name of the folder in Workspace that the course is built into.
Config.CourseFolderName = "Course"
-- Fall this many studs below a stage's start platform and you go back to the checkpoint.
Config.FallDepth = 30

return Config
