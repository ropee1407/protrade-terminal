--!strict
-- Builds the seas when the server starts: water, land, towns, scenery and NPCs.
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Builder = require(Server.Builder)
local Fighters = require(Server.Combat.Fighters)
local Figures = require(ReplicatedStorage.Shared.Figures)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Net = require(Server.Net)
local Raid = require(ReplicatedStorage.Configs.RaidConfig)
local Rng = require(ReplicatedStorage.Shared.Rng)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Types = require(ReplicatedStorage.Shared.Types)

type Island = Types.Island
export type Npc = { Kind: string, Island: string, Position: Vector3 }

local World = {
	Npcs = {} :: { Npc },
	-- Set by Characters after both exist; moves a player safely.
	Teleport = nil :: ((player: Player, position: Vector3) -> ())?,
}

local VOXEL = 4
local CHUNK = 32
local DEEP = -24

-- Give other scripts a turn when building takes long.
local turnStarted = os.clock()
local function breathe()
	if os.clock() - turnStarted > 0.02 then
		task.wait()
		turnStarted = os.clock()
	end
end

-- Water and land ----------------------------------------------------------------------------

local function pourSeas(folder: Folder)
	local terrain = workspace.Terrain
	local tile = 500
	for index, sea in Islands.Seas do
		local count = math.ceil(Game.SeaHalfSize * 2 / tile)
		for ix = 0, count - 1 do
			for iz = 0, count - 1 do
				local x = sea.X - Game.SeaHalfSize + (ix + 0.5) * tile
				local z = sea.Z - Game.SeaHalfSize + (iz + 0.5) * tile
				terrain:FillBlock(CFrame.new(x, -6, z), Vector3.new(tile, 12, tile), Enum.Material.Water)
			end
			breathe()
		end
		for fx = -1, 1 do
			for fz = -1, 1 do
				local floor = Instance.new("Part")
				floor.Name = "SeaFloor" .. index
				floor.Size = Vector3.new(2000, 4, 2000)
				floor.CFrame = CFrame.new(sea.X + fx * 2000, -15, sea.Z + fz * 2000)
				floor.Anchored = true
				floor.Color = Color3.fromRGB(24, 58, 84)
				floor.Material = Enum.Material.Sand
				floor.CastShadow = false
				floor.Parent = folder
			end
		end
	end
end

-- Fills one square of columns. `top` gives the surface, `bottom` the underside.
local function writeChunk(island: Island, x0: number, z0: number, columns: number, top: (number, number) -> number, bottom: ((number, number) -> number)?, floorY: number, ceiling: number)
	local heights: { { number } } = {}
	local highest, lowest = -math.huge, math.huge
	for ix = 1, columns + 1 do
		local row = table.create(columns + 1, 0)
		for iz = 1, columns + 1 do
			local height = top(x0 + (ix - 0.5) * VOXEL, z0 + (iz - 0.5) * VOXEL)
			row[iz] = height
			highest = math.max(highest, height)
			lowest = math.min(lowest, height)
		end
		heights[ix] = row
	end
	if highest <= DEEP + 1 and floorY == DEEP then
		return
	end
	if bottom and highest <= 0 then
		return
	end
	local base = Land.base(island)
	local y0 = floorY
	local layers = math.ceil((math.min(ceiling, base + math.max(highest, 0) + 8) - y0) / VOXEL)
	if layers < 1 then
		return
	end
	local air, water = Enum.Material.Air, Enum.Material.Water
	local materials: { { { Enum.Material } } } = table.create(columns) :: any
	local occupancy: { { { number } } } = table.create(columns) :: any
	for ix = 1, columns do
		local materialPlane: { { Enum.Material } } = table.create(layers) :: any
		local occupancyPlane: { { number } } = table.create(layers) :: any
		for iy = 1, layers do
			materialPlane[iy] = table.create(columns, air)
			occupancyPlane[iy] = table.create(columns, 0)
		end
		for iz = 1, columns do
			local height = heights[ix][iz]
			local slope = math.max(math.abs(heights[ix + 1][iz] - height), math.abs(heights[ix][iz + 1] - height)) / VOXEL
			local dx = x0 + (ix - 0.5) * VOXEL
			local dz = z0 + (iz - 0.5) * VOXEL
			local material = (Enum.Material :: any)[Land.material(island, dx, dz, height, slope)]
			local surface = base + height
			local under = if bottom then bottom(dx, dz) else -math.huge
			local empty = bottom ~= nil and height <= 0
			for iy = 1, layers do
				local y = y0 + (iy - 0.5) * VOXEL
				local fill = math.clamp((surface - y) / VOXEL + 0.5, 0, 1)
				if bottom then
					fill = if empty then 0 else math.min(fill, math.clamp((y - under) / VOXEL + 0.5, 0, 1))
				end
				if fill > 0 then
					materialPlane[iy][iz] = if y > surface - 7 then material else Enum.Material.Rock
					occupancyPlane[iy][iz] = fill
				elseif y < 0 and y > -12 then
					materialPlane[iy][iz] = water
					occupancyPlane[iy][iz] = 1
				end
			end
		end
		materials[ix] = materialPlane
		occupancy[ix] = occupancyPlane
	end
	local low = Vector3.new(island.X + x0, y0, island.Z + z0)
	local high = low + Vector3.new(columns, layers, columns) * VOXEL
	workspace.Terrain:WriteVoxels(Region3.new(low, high), VOXEL, materials, occupancy :: any)
	breathe()
end

local function raise(island: Island)
	local reach = math.ceil(island.Radius * 1.25 / (CHUNK * VOXEL)) * CHUNK * VOXEL
	-- WriteVoxels only accepts corners on the world's own 4-stud grid.
	local gridX, gridZ = island.X % VOXEL, island.Z % VOXEL
	for x0 = -reach - gridX, reach - 1, CHUNK * VOXEL do
		for z0 = -reach - gridZ, reach - 1, CHUNK * VOXEL do
			if island.Base then
				writeChunk(island, x0, z0, CHUNK, function(dx, dz)
					return Land.relative(island, dx, dz)
				end, function(dx, dz)
					return Land.underside(island, dx, dz)
				end, math.floor((island.Base - 140) / VOXEL) * VOXEL, island.Base + 400)
			else
				writeChunk(island, x0, z0, CHUNK, function(dx, dz)
					return Land.relative(island, dx, dz)
				end, nil, DEEP, 400)
			end
		end
	end
	if island.Base then
		-- The landing islet below.
		local ground: Island = table.clone(island)
		ground.Base = nil
		for x0 = -128 - gridX, 127, CHUNK * VOXEL do
			for z0 = -128 - gridZ, 127, CHUNK * VOXEL do
				writeChunk(ground, x0, z0, CHUNK, Land.isletHeight, nil, DEEP, 60)
			end
		end
	end
end

-- People --------------------------------------------------------------------------------------

local NPC_LOOK: { [string]: { Color: Color3, Accent: Color3, Body: string? } } = {
	Quest = { Color = Color3.fromRGB(70, 110, 170), Accent = Color3.fromRGB(230, 190, 80) },
	Dealer = { Color = Color3.fromRGB(110, 60, 140), Accent = Color3.fromRGB(240, 210, 120) },
	Gacha = { Color = Color3.fromRGB(60, 60, 80), Accent = Color3.fromRGB(150, 220, 210), Body = "Wraith" },
	Smith = { Color = Color3.fromRGB(120, 70, 45), Accent = Color3.fromRGB(150, 150, 158) },
	Fletcher = { Color = Color3.fromRGB(80, 110, 65), Accent = Color3.fromRGB(170, 130, 80) },
	Tailor = { Color = Color3.fromRGB(170, 80, 95), Accent = Color3.fromRGB(235, 220, 195) },
	Shipwright = { Color = Color3.fromRGB(65, 120, 135), Accent = Color3.fromRGB(215, 200, 165) },
	Side = { Color = Color3.fromRGB(200, 170, 80), Accent = Color3.fromRGB(240, 240, 245) },
	Ability = { Color = Color3.fromRGB(45, 50, 75), Accent = Color3.fromRGB(120, 180, 255) },
	Seer = { Color = Color3.fromRGB(95, 80, 135), Accent = Color3.fromRGB(200, 230, 255), Body = "Wraith" },
	SeaGuide = { Color = Color3.fromRGB(40, 75, 110), Accent = Color3.fromRGB(230, 235, 240) },
	RaidSage = { Color = Color3.fromRGB(50, 90, 95), Accent = Color3.fromRGB(150, 255, 225), Body = "Wraith" },
	RaceElder = { Color = Color3.fromRGB(150, 145, 135), Accent = Color3.fromRGB(205, 90, 70) },
	NornAltar = { Color = Color3.fromRGB(70, 60, 90), Accent = Color3.fromRGB(255, 225, 150), Body = "Wraith" },
}
local MASTER_LOOK: { Color: Color3, Accent: Color3, Body: string? } = { Color = Color3.fromRGB(150, 50, 45), Accent = Color3.fromRGB(225, 185, 90) }

local function person(folder: Instance, kind: string, islandId: string, position: Vector3, facing: Vector3)
	local look = NPC_LOOK[kind] or MASTER_LOOK
	local figure = Figures.build(Figures.spec(look.Body or "Raider", { Color = look.Color, Accent = look.Accent }), 1, kind)
	local flat = Vector3.new(facing.X, position.Y, facing.Z)
	Figures.place(figure, CFrame.lookAt(position, flat))
	local post = Instance.new("Part")
	post.Name = "Post"
	post.Size = Vector3.new(3, 6, 3)
	post.CFrame = CFrame.lookAt(position + Vector3.new(0, 3, 0), flat + Vector3.new(0, 3, 0))
	post.Transparency = 1
	post.Anchored = true
	post.CanCollide = true
	post.Parent = figure.Model
	figure.Model.PrimaryPart = post
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Talk"
	prompt.ActionText = "Talk"
	prompt.ObjectText = kind
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = post
	figure.Model:SetAttribute("Kind", kind)
	figure.Model:SetAttribute("Island", islandId)
	figure.Model.Parent = folder
	CollectionService:AddTag(figure.Model, "Npc")
	table.insert(World.Npcs, { Kind = kind, Island = islandId, Position = position })
end

local PIER_LENGTH = 70

-- The spot nearest the peak where the landmark leaves every camp and the town clear.
local function landmarkSpot(island: Island, room: number): (number, number)
	if island.Base then
		return 0, 0
	end
	if island.Id == "DrownedBastion" then
		-- These ruins are the boss's own ring.
		for _, camp in island.Camps do
			if camp.Count == 1 then
				return Land.offset(camp.Angle, camp.Distance)
			end
		end
	end
	local peakX, peakZ = Land.offset(island.PeakAngle, island.Radius * 0.4)
	local townX, townZ = Land.offset(island.Town.Angle, island.Town.Distance)
	local bestX, bestZ, best = peakX, peakZ, math.huge
	for x = -island.Radius, island.Radius, 8 do
		for z = -island.Radius, island.Radius, 8 do
			local away = math.sqrt((x - peakX) ^ 2 + (z - peakZ) ^ 2)
			if away < best and Land.relative(island, x, z) > 6 and math.sqrt((x - townX) ^ 2 + (z - townZ) ^ 2) > island.Town.Radius + room + 8 then
				local clear = true
				for _, camp in island.Camps do
					local campX, campZ = Land.offset(camp.Angle, camp.Distance)
					clear = clear and math.sqrt((x - campX) ^ 2 + (z - campZ) ^ 2) > camp.Radius + room
				end
				if clear then
					bestX, bestZ, best = x, z, away
				end
			end
		end
	end
	return bestX, bestZ
end

local function settle(folder: Folder, islandId: string, island: Island)
	local palette = Builder.Palettes[island.Biome]
	local town = Land.town(island)
	local rng = Rng.new(island.Seed * 101)
	local townRadius = island.Town.Radius
	local dockX, dockZ = Land.offset(island.Dock, 1)
	local dockAngle = math.atan2(dockZ, dockX)

	Builder.bonfire(folder, CFrame.new(town))
	local pier, seaward = Land.pier(island)
	Builder.pier(folder, pier, seaward, PIER_LENGTH, palette)

	-- Houses stand on the rim and leave the road to the pier open.
	local houses = if townRadius > 65 then 7 else 5
	for house = 1, houses do
		local angle = dockAngle + math.rad(360 / (houses + 1) * house)
		local spot = town + Vector3.new(math.cos(angle), 0, math.sin(angle)) * (townRadius * 0.86)
		Builder.longhouse(folder, CFrame.lookAt(spot, town), palette, rng:Range(18, 25), rng:Range(12, 15))
		local side = angle + math.rad(180 / (houses + 1))
		local torch = town + Vector3.new(math.cos(side), 0, math.sin(side)) * (townRadius * 0.7)
		Builder.torch(folder, CFrame.new(torch))
		if house % 2 == 1 then
			Builder.crates(folder, CFrame.lookAt(torch + Vector3.new(4, 0, 3), town), palette)
		end
	end

	-- NPCs form a ring around the fire; the shipwright and guide wait at the pier.
	local ring: { string } = {}
	for _, kind in island.Npcs do
		if kind == "Shipwright" then
			person(folder, kind, islandId, pier + seaward * 12 + Vector3.new(-seaward.Z, 0, seaward.X) * 4 + Vector3.new(0, 0.45, 0), pier - seaward * 20)
		elseif kind == "SeaGuide" then
			person(folder, kind, islandId, pier + seaward * 12 - Vector3.new(-seaward.Z, 0, seaward.X) * 4 + Vector3.new(0, 0.45, 0), pier - seaward * 20)
		else
			table.insert(ring, kind)
		end
	end
	for index, kind in ring do
		local angle = dockAngle + math.rad(360 / (#ring + 1) * index)
		local spot = town + Vector3.new(math.cos(angle), 0, math.sin(angle)) * (townRadius * 0.45)
		person(folder, kind, islandId, spot, town)
		if kind == "Dealer" or kind == "Smith" or kind == "Fletcher" or kind == "Tailor" then
			Builder.stall(folder, CFrame.lookAt(spot, town) * CFrame.new(0, 0, -2.6) * CFrame.Angles(0, math.rad(180), 0), palette)
		elseif kind == "Gacha" or kind == "RaidSage" or kind == "NornAltar" then
			local glyph = if kind == "Gacha" then "Loki" elseif kind == "RaidSage" then "Odin" else "Hel"
			Builder.runestone(folder, CFrame.lookAt(spot, town) * CFrame.new(0, 0, 4), glyph, RuneConfig.Runes[glyph].Color, 1)
		end
	end

	-- Trees, rocks and ruins, kept out of the flat places and off the road.
	local props = Builder.Scatter[island.Biome]
	local placed = 0
	for _ = 1, 160 do
		if placed >= 38 then
			break
		end
		local dx, dz = Land.offset(rng:Range(0, 360), island.Radius * math.sqrt(rng:Range(0.02, 0.8)))
		local open = Land.relative(island, dx, dz) > 4
		for index, zone in Land.zones(island) do
			local reach = math.sqrt((dx - zone.X) ^ 2 + (dz - zone.Z) ^ 2)
			if reach < zone.Radius + (if index == 1 then 14 else 4) then
				open = false
			end
		end
		local along = dx * dockX + dz * dockZ
		if along > 0 and math.abs(dx * dockZ - dz * dockX) < 18 then
			open = false
		end
		if open then
			placed += 1
			local y = Land.base(island) + Land.relative(island, dx, dz)
			local base = CFrame.new(island.X + dx, y - 0.4, island.Z + dz) * CFrame.Angles(0, rng:Range(0, math.pi * 2), 0)
			props[rng:Int(1, #props)](folder, base, palette, rng)
		end
	end
	-- Camp fires mark where the monsters live; boss rings get standing stones.
	for _, camp in island.Camps do
		local center = Land.camp(island, camp)
		if camp.Count == 1 then
			for stone = 0, 7 do
				local angle = math.rad(stone * 45 + 22)
				local spot = center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * camp.Radius * 0.96
				Builder.put(folder, CFrame.lookAt(spot, center) * CFrame.new(0, 5, 0) * CFrame.Angles(math.rad(rng:Range(-6, 6)), 0, math.rad(rng:Range(-6, 6))), Vector3.new(4.4, 12, 2.6), palette.Stone, Enum.Material.Slate)
			end
		else
			local edge = center + Vector3.new(camp.Radius * 0.9, 0, 0)
			Builder.put(folder, CFrame.new(edge) * CFrame.new(0, 5, 0), Vector3.new(0.5, 11, 0.5), palette.Dark, Enum.Material.Wood, { Shape = "Cylinder" })
			Builder.put(folder, CFrame.new(edge) * CFrame.new(2.2, 8.4, 0), Vector3.new(4.2, 3.6, 0.2), palette.Cloth, Enum.Material.Fabric, { Solid = false })
		end
		breathe()
	end
	local landmark = Builder.Landmarks[islandId]
	if landmark then
		local px, pz = landmarkSpot(island, Builder.LandmarkRadius[islandId] or 20)
		landmark(folder, CFrame.new(island.X + px, if island.Base then island.Base else Land.relative(island, px, pz) - 4, island.Z + pz), palette)
	end

	if island.Base then
		-- Wind lifts between the islet and the bough.
		local below = Vector3.new(island.X - dockX * 20, Islands.Islet.Height, island.Z - dockZ * 20)
		local above = town + Vector3.new(math.cos(dockAngle), 0, math.sin(dockAngle)) * townRadius * 0.75
		World.lift(folder, below, above + Vector3.new(0, 4, 0))
		World.lift(folder, above, below + Vector3.new(0, 4, 0))
	end
end

function World.lift(folder: Instance, from: Vector3, to: Vector3)
	local pad = Builder.put(folder, CFrame.new(from + Vector3.new(0, 0.3, 0)), Vector3.new(12, 0.8, 12), Color3.fromRGB(150, 220, 255), Enum.Material.Neon, { Shape = "Cylinder", Transparency = 0.3, Name = "WindLift" })
	Builder.put(folder, CFrame.new(from + Vector3.new(0, 20, 0)), Vector3.new(9, 40, 9), Color3.fromRGB(200, 235, 255), Enum.Material.Neon, { Shape = "Cylinder", Transparency = 0.85, Solid = false, Shadow = false })
	local post = Builder.put(folder, CFrame.new(from + Vector3.new(0, 3, 0)), Vector3.new(1, 1, 1), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, { Transparency = 1, Solid = false, Name = "LiftPost" })
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Lift"
	prompt.ActionText = "Ride the wind"
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = post
	prompt.Triggered:Connect(function(player: Player)
		if World.Teleport then
			World.Teleport(player, to)
		end
	end)
	CollectionService:AddTag(prompt, "Lift")
	assert(pad)
end

-- Raid rooms: four identical platforms high above the second sea.
function World.arena(slot: number): Vector3
	return Vector3.new(Raid.Arena.X + slot * Raid.Arena.Gap, Raid.Arena.Y, Raid.Arena.Z)
end

local function buildArenas(folder: Folder)
	for slot = 1, Raid.Slots do
		local center = World.arena(slot)
		local radius = Raid.Arena.Radius
		Builder.put(folder, CFrame.new(center - Vector3.new(0, 6, 0)), Vector3.new(radius * 2.3, 12, radius * 2.3), Color3.fromRGB(70, 74, 92), Enum.Material.Slate, { Shape = "Cylinder" })
		Builder.put(folder, CFrame.new(center - Vector3.new(0, 0.15, 0)), Vector3.new(radius * 1.1, 0.6, radius * 1.1), Color3.fromRGB(94, 100, 124), Enum.Material.Marble, { Shape = "Cylinder" })
		for stone = 0, 11 do
			local angle = math.rad(stone * 30)
			local spot = center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * radius * 1.08
			local glyph = RuneConfig.Order[stone + 11]
			Builder.runestone(folder, CFrame.lookAt(spot, center), glyph, RuneConfig.Runes[glyph].Color, 1.7)
			-- Walls nobody sees keep everyone on the platform.
			Builder.put(folder, CFrame.lookAt(spot, center) * CFrame.new(0, 40, 5), Vector3.new(radius * 0.62, 90, 2), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, { Transparency = 1, Shadow = false })
		end
		breathe()
	end
end

-- Questions other systems ask -------------------------------------------------------------------

-- The island whose NPC of this kind is within reach, or nil.
function World.near(player: Player, kind: string): string?
	local fighter = Fighters.of(player)
	if not fighter or not Fighters.alive(fighter) then
		return nil
	end
	local position = Fighters.position(fighter)
	for _, npc in World.Npcs do
		if npc.Kind == kind and (npc.Position - position).Magnitude <= Shop.InteractReach then
			return npc.Island
		end
	end
	return nil
end

function World.init()
	Lighting.ClockTime = 9
	Net.handle("Travel", function(player: Player, index: any)
		return World.travel(player, index)
	end)
end

-- Replaced by Boats, which owns sea travel.
World.travel = function(_player: Player, _index: any): (boolean, string)
	return false, "Error"
end

function World.start()
	local folder = Instance.new("Folder")
	folder.Name = "World"
	folder.Parent = workspace
	pourSeas(folder)
	for _, id in Islands.Order do
		local island = Islands.Islands[id]
		local place = Instance.new("Folder")
		place.Name = id
		raise(island)
		settle(place, id, island)
		place.Parent = folder
		breathe()
	end
	buildArenas(folder)
	workspace:SetAttribute("WorldReady", true)
	-- A day lasts 20 minutes.
	while true do
		task.wait(0.5)
		Lighting.ClockTime = (Lighting.ClockTime + 0.5 * 24 / 1200) % 24
	end
end

return World
