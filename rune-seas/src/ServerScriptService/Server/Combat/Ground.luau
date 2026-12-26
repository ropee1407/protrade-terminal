--!strict
-- Ground heights for monsters and landing spots for teleports.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Land = require(ReplicatedStorage.Shared.Land)

local Ground = {}

-- Island height at a point; the sea surface where there is no land.
function Ground.at(x: number, z: number, y: number?): number
	local island, away = Land.nearest(Vector3.new(x, 0, z))
	if away > 60 then
		return 0
	end
	if island.Base and (y or 0) < island.Base - 120 then
		return math.max(0, Land.isletHeight(x - island.X, z - island.Z))
	end
	return math.max(0, Land.height(island, x, z) or (if island.Base then -1e4 else 0))
end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude

-- Shortens a blink so it stops at walls and never ends underground.
function Ground.clear(from: Vector3, to: Vector3): Vector3
	local characters: { Instance } = {}
	for _, player in game:GetService("Players"):GetPlayers() do
		if player.Character then
			table.insert(characters, player.Character)
		end
	end
	params.FilterDescendantsInstances = characters
	local offset = to - from
	if offset.Magnitude < 1 then
		return from
	end
	local wall = workspace:Raycast(from, offset, params)
	if wall then
		to = wall.Position - offset.Unit * 3
	end
	local floor = workspace:Raycast(to + Vector3.new(0, 4, 0), Vector3.new(0, -9, 0), params)
	if floor then
		to = Vector3.new(to.X, math.max(to.Y, floor.Position.Y + 3.2), to.Z)
	end
	return to
end

return Ground
