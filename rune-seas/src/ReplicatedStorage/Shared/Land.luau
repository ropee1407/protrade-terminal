--!strict
--!native
-- The shape of every island as a function. Nothing is stored: ask for a height and
-- it is computed from IslandConfig, so server, client and tests always agree.
local Islands = require(script.Parent.Parent.Configs.IslandConfig)
local Types = require(script.Parent.Types)

type Island = Types.Island
type Zone = { X: number, Z: number, Radius: number, Height: number }

local Land = {}

local BLEND = 36
local PIER_WIDTH = 13

local AMPLITUDE = {
	Meadow = 7, Forest = 11, Harbor = 6, Snow = 12, Volcanic = 13, Marsh = 4, Sky = 8, Ruins = 6,
	DarkForest = 12, Crystal = 14, Mist = 8, Reef = 5, Battlefield = 7,
}

local function smooth(from: number, to: number, value: number): number
	local t = math.clamp((value - from) / (to - from), 0, 1)
	return t * t * (3 - 2 * t)
end

function Land.offset(angle: number, distance: number): (number, number)
	local rad = math.rad(angle)
	return math.cos(rad) * distance, math.sin(rad) * distance
end

function Land.base(island: Island): number
	return island.Base or 0
end

-- Flat places: the town first, then each camp. Coordinates are relative to the island.
local zoneCache: { [Island]: { Zone } } = {}
function Land.zones(island: Island): { Zone }
	local cached = zoneCache[island]
	if cached then
		return cached
	end
	local zones: { Zone } = {}
	local tx, tz = Land.offset(island.Town.Angle, island.Town.Distance)
	table.insert(zones, { X = tx, Z = tz, Radius = island.Town.Radius, Height = island.Town.Height })
	for _, camp in island.Camps do
		local x, z = Land.offset(camp.Angle, camp.Distance)
		table.insert(zones, { X = x, Z = z, Radius = camp.Radius, Height = camp.Height })
	end
	zoneCache[island] = zones
	return zones
end

-- Height above the island's own base, for coordinates relative to its centre.
-- Negative means under the sea (or nothing at all for a floating island).
local function relative(island: Island, dx: number, dz: number): number
	local radius = island.Radius
	local seed = island.Seed
	local distance = math.sqrt(dx * dx + dz * dz)
	local coast = math.noise(dx * 0.009 + seed, dz * 0.009, seed * 0.37)
	local inland = 1 - (distance + coast * radius * 0.2) / radius

	local height
	if inland <= 0 then
		height = math.max(-24, inland * radius * 0.4)
	else
		local amplitude = (AMPLITUDE :: any)[island.Biome] or 8
		local hills = math.noise(dx * 0.017, dz * 0.017, seed) * 0.7 + math.noise(dx * 0.045, dz * 0.045, seed + 9) * 0.3
		height = smooth(0, 0.2, inland) * 8 + (hills + 0.35) * amplitude * smooth(0.06, 0.35, inland)
		local px, pz = Land.offset(island.PeakAngle, radius * 0.4)
		local away = math.sqrt((dx - px) ^ 2 + (dz - pz) ^ 2) / (radius * 0.42)
		if away < 1 then
			local ridge = 1 + math.noise(dx * 0.03, dz * 0.03, seed + 21) * 0.45
			height += island.Peak * (1 - away) ^ 1.5 * ridge * smooth(0, 0.12, inland)
		end
	end

	for _, zone in Land.zones(island) do
		local reach = math.sqrt((dx - zone.X) ^ 2 + (dz - zone.Z) ^ 2)
		if reach < zone.Radius + BLEND then
			local weight = 1 - smooth(zone.Radius, zone.Radius + BLEND, reach)
			height += (zone.Height - height) * weight
		end
	end

	-- The road from the town down to the pier. Floating islands end at the edge instead.
	local dockX, dockZ = Land.offset(island.Dock, 1)
	local along = dx * dockX + dz * dockZ
	local across = math.abs(dx * dockZ - dz * dockX)
	if not island.Base and along > 0 and across < PIER_WIDTH + 26 and along < radius * 1.06 then
		local from = island.Town.Distance * 0.8
		local slope = math.clamp((along - from) / (radius * 0.9 - from), 0, 1)
		if along > from then
			local road = island.Town.Height + (3 - island.Town.Height) * slope
			local weight = (1 - smooth(PIER_WIDTH, PIER_WIDTH + 26, across)) * (1 - smooth(radius * 0.94, radius * 1.06, along))
			height += (road - height) * weight
		end
	end
	return height
end
Land.relative = relative

-- World height of the ground, or nil where there is none (open sea, or beside a floating island).
function Land.height(island: Island, x: number, z: number): number?
	local height = relative(island, x - island.X, z - island.Z)
	if island.Base then
		return if height > 0 then island.Base + height else nil
	end
	return if height > -1 then height else nil
end

-- Underside of a floating island.
function Land.underside(island: Island, dx: number, dz: number): number
	local share = math.min(1, math.sqrt(dx * dx + dz * dz) / island.Radius)
	local rough = math.noise(dx * 0.025, dz * 0.025, island.Seed + 40)
	return Land.base(island) - 6 - (1 - share * share) * 85 * (1 + rough * 0.5)
end

-- The small landing islet under a floating island.
function Land.isletHeight(dx: number, dz: number): number
	local share = math.sqrt(dx * dx + dz * dz) / Islands.Islet.Radius
	return if share < 1.3 then Islands.Islet.Height * (1 - smooth(0.55, 1.15, share)) - 6 * smooth(0.95, 1.3, share) else -24
end

function Land.town(island: Island): Vector3
	local x, z = Land.offset(island.Town.Angle, island.Town.Distance)
	return Vector3.new(island.X + x, Land.base(island) + island.Town.Height, island.Z + z)
end

function Land.camp(island: Island, camp: Types.Camp): Vector3
	local x, z = Land.offset(camp.Angle, camp.Distance)
	return Vector3.new(island.X + x, Land.base(island) + camp.Height, island.Z + z)
end

-- Where the pier starts and the direction it runs.
function Land.pier(island: Island): (Vector3, Vector3)
	local dx, dz = Land.offset(island.Dock, 1)
	local start = if island.Base then Islands.Islet.Radius * 0.8 else island.Radius * 0.88
	return Vector3.new(island.X + dx * start, 4, island.Z + dz * start), Vector3.new(dx, 0, dz)
end

-- The nearest island and how far its shore is.
function Land.nearest(position: Vector3): (Island, number)
	local best: Island = Islands.Islands.Hearthhaven
	local bestDistance = math.huge
	for _, id in Islands.Order do
		local island = Islands.Islands[id]
		local distance = math.sqrt((position.X - island.X) ^ 2 + (position.Z - island.Z) ^ 2) - island.Radius
		if distance < bestDistance then
			best, bestDistance = island, distance
		end
	end
	return best, bestDistance
end

function Land.seaAt(position: Vector3): number
	local best, bestDistance = 1, math.huge
	for index, sea in Islands.Seas do
		local distance = math.abs(position.X - sea.X) + math.abs(position.Z - sea.Z)
		if distance < bestDistance then
			best, bestDistance = index, distance
		end
	end
	return best
end

-- Towns are safe: no player damage, no monsters.
function Land.inTown(position: Vector3): boolean
	local island, away = Land.nearest(position)
	if away > 0 then
		return false
	end
	local town = Land.town(island)
	return (Vector3.new(position.X, town.Y, position.Z) - town).Magnitude < island.Town.Radius + 8 and math.abs(position.Y - town.Y) < 60
end

-- Terrain material name for a spot.
local SURFACE = {
	Meadow = { "Grass", "Ground", "Rock", "Sand" },
	Forest = { "LeafyGrass", "Mud", "Rock", "Sand" },
	Harbor = { "Grass", "Ground", "Slate", "Sand" },
	Snow = { "Snow", "Glacier", "Rock", "Snow" },
	Volcanic = { "Basalt", "Ground", "Basalt", "Basalt" },
	Marsh = { "Mud", "LeafyGrass", "Rock", "Mud" },
	Sky = { "Grass", "LeafyGrass", "Limestone", "Grass" },
	Ruins = { "Limestone", "Sand", "Slate", "Sand" },
	DarkForest = { "Ground", "LeafyGrass", "Slate", "Mud" },
	Crystal = { "Salt", "Glacier", "Slate", "Salt" },
	Mist = { "Slate", "Mud", "Slate", "Slate" },
	Reef = { "Sand", "Grass", "Limestone", "Sand" },
	Battlefield = { "Ground", "Mud", "Rock", "Sand" },
}
function Land.material(island: Island, dx: number, dz: number, height: number, slope: number): string
	local set = (SURFACE :: any)[island.Biome]
	if height < 3.5 and not island.Base then
		return set[4]
	elseif slope > 1.25 then
		if island.Biome == "Volcanic" and math.noise(dx * 0.03, dz * 0.03, 77) > 0.25 then
			return "CrackedLava"
		end
		return set[3]
	elseif math.noise(dx * 0.022, dz * 0.022, island.Seed + 60) > 0.28 then
		return set[2]
	end
	return set[1]
end

return Land
