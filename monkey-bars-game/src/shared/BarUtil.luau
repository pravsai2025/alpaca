--!strict
-- Geometry helpers for monkey bars, shared by client and server.
-- Location: ReplicatedStorage > Shared > BarUtil (ModuleScript)
--
-- A bar is a cylinder Part. Roblox cylinders run along the part's X axis,
-- so the bar's direction is CFrame.RightVector and its length is Size.X.

local BarUtil = {}

-- Returns the point on the bar's centre line closest to `point`,
-- and that point's signed offset along the bar from its centre.
function BarUtil.closestPoint(bar: BasePart, point: Vector3): (Vector3, number)
	local axis = bar.CFrame.RightVector
	local half = bar.Size.X / 2
	local along = math.clamp((point - bar.Position):Dot(axis), -half, half)
	return bar.Position + axis * along, along
end

-- Distance from `point` to the bar's centre line.
function BarUtil.distance(bar: BasePart, point: Vector3): number
	local closest = BarUtil.closestPoint(bar, point)
	return (point - closest).Magnitude
end

-- The horizontal direction that is square to the bar, picked to point the
-- same way as `hint` (usually the player's velocity or facing). This is the
-- "forward" direction the player swings toward.
function BarUtil.swingForward(bar: BasePart, hint: Vector3): Vector3
	local axis = bar.CFrame.RightVector
	local forward = axis:Cross(Vector3.yAxis)
	if forward.Magnitude < 1e-3 then
		forward = bar.CFrame.LookVector
	end
	forward = Vector3.new(forward.X, 0, forward.Z).Unit
	if forward:Dot(hint) < 0 then
		forward = -forward
	end
	return forward
end

return BarUtil
