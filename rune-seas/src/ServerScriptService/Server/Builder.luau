--!strict
-- Small vocabulary for building scenery out of parts, and the props that use it.
local Glyphs = require(game:GetService("ReplicatedStorage").Shared.Glyphs)
local Rng = require(game:GetService("ReplicatedStorage").Shared.Rng)

local Builder = {}

local M = Enum.Material
local rgb = Color3.fromRGB
local v3 = Vector3.new

export type Options = { Shape: string?, Solid: boolean?, Transparency: number?, Name: string?, Shadow: boolean? }

local function turned(x: number, y: number, z: number, rx: number, ry: number, rz: number): CFrame
	return CFrame.new(x, y, z) * CFrame.Angles(math.rad(rx), math.rad(ry), math.rad(rz))
end
Builder.turned = turned

-- Shape: Block (default), Cylinder (stands along Y), Round (ellipsoid), Wedge.
function Builder.put(parent: Instance, frame: CFrame, size: Vector3, color: Color3, material: Enum.Material, options: Options?): BasePart
	local opt: Options = options or {}
	local part: BasePart
	if opt.Shape == "Wedge" then
		part = Instance.new("WedgePart")
	else
		local block = Instance.new("Part")
		if opt.Shape == "Cylinder" then
			-- A real cylinder lies along X, so turn it upright. Collision stays round.
			block.Shape = Enum.PartType.Cylinder
			size = v3(size.Y, size.X, size.Z)
			frame = frame * CFrame.Angles(0, 0, math.rad(90))
		elseif opt.Shape == "Round" then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = block
		end
		part = block
	end
	part.Name = opt.Name or "Part"
	part.Size = size
	part.CFrame = frame
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = opt.Solid ~= false
	part.CanTouch = false
	part.CanQuery = opt.Solid ~= false
	part.Transparency = opt.Transparency or 0
	part.CastShadow = opt.Shadow ~= false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local put = Builder.put
local SOFT: Options = { Shape = "Round", Solid = false }
local ROUND: Options = { Shape = "Round" }
local POST: Options = { Shape = "Cylinder" }
local TRIM: Options = { Solid = false }

export type Palette = { Wood: Color3, Dark: Color3, Roof: Color3, Cloth: Color3, Stone: Color3, Leaf: Color3 }

local function palette(wood: Color3, roof: Color3, cloth: Color3, stone: Color3, leaf: Color3): Palette
	return { Wood = wood, Dark = wood:Lerp(Color3.new(0, 0, 0), 0.35), Roof = roof, Cloth = cloth, Stone = stone, Leaf = leaf }
end

Builder.Palettes = {
	Meadow = palette(rgb(146, 104, 66), rgb(110, 128, 62), rgb(176, 62, 52), rgb(128, 128, 126), rgb(96, 142, 62)),
	Forest = palette(rgb(112, 78, 50), rgb(66, 92, 52), rgb(64, 104, 74), rgb(104, 108, 100), rgb(52, 96, 58)),
	Harbor = palette(rgb(126, 98, 72), rgb(74, 84, 98), rgb(160, 58, 48), rgb(116, 120, 126), rgb(88, 118, 70)),
	Snow = palette(rgb(104, 78, 60), rgb(232, 238, 246), rgb(62, 92, 142), rgb(146, 156, 170), rgb(74, 108, 96)),
	Volcanic = palette(rgb(72, 54, 48), rgb(58, 50, 52), rgb(206, 92, 40), rgb(66, 60, 64), rgb(70, 60, 56)),
	Marsh = palette(rgb(88, 74, 54), rgb(74, 80, 48), rgb(96, 110, 66), rgb(96, 100, 88), rgb(86, 98, 54)),
	Sky = palette(rgb(152, 116, 72), rgb(214, 178, 84), rgb(84, 134, 190), rgb(196, 190, 170), rgb(222, 178, 74)),
	Ruins = palette(rgb(108, 98, 84), rgb(74, 104, 108), rgb(58, 118, 128), rgb(142, 150, 146), rgb(86, 126, 104)),
	DarkForest = palette(rgb(70, 58, 56), rgb(56, 60, 72), rgb(142, 48, 52), rgb(88, 92, 104), rgb(70, 78, 92)),
	Crystal = palette(rgb(120, 108, 132), rgb(170, 160, 214), rgb(226, 196, 110), rgb(176, 172, 200), rgb(158, 190, 236)),
	Mist = palette(rgb(84, 82, 88), rgb(92, 102, 112), rgb(92, 190, 176), rgb(110, 118, 126), rgb(98, 112, 110)),
	Reef = palette(rgb(142, 116, 82), rgb(70, 130, 112), rgb(118, 78, 150), rgb(150, 150, 132), rgb(92, 150, 86)),
	Battlefield = palette(rgb(100, 82, 66), rgb(82, 72, 66), rgb(196, 156, 74), rgb(118, 112, 106), rgb(110, 104, 66)),
} :: { [string]: Palette }

-- Buildings ---------------------------------------------------------------------------

-- A longhouse. The door faces -Z.
function Builder.longhouse(parent: Instance, base: CFrame, p: Palette, length: number, width: number)
	local model = Instance.new("Model")
	model.Name = "Longhouse"
	local wall = 6.5
	put(model, base * CFrame.new(0, 0.4, 0), v3(width + 2, 1.8, length + 2), p.Stone, M.Cobblestone)
	for side = -1, 1, 2 do
		put(model, base * CFrame.new(side * width / 2, wall / 2 + 1, 0), v3(0.9, wall, length), p.Wood, M.WoodPlanks)
		local slope = math.sqrt((width / 2 + 1.6) ^ 2 + 7 ^ 2)
		local angle = math.deg(math.atan2(7, width / 2 + 1.6))
		put(model, base * turned(side * (width / 4 + 0.6), wall + 4.4, 0, 0, 0, -side * angle), v3(slope, 0.9, length + 4), p.Roof, M.Grass)
		for post = -1, 1 do
			put(model, base * CFrame.new(side * (width / 2 + 0.3), wall / 2 + 1, post * length * 0.42), v3(1.1, wall + 0.6, 1.1), p.Dark, M.Wood)
		end
	end
	for tip = -1, 1, 2 do
		local z = tip * length / 2
		if tip == 1 then
			put(model, base * CFrame.new(0, wall / 2 + 1, z), v3(width, wall, 0.9), p.Wood, M.WoodPlanks)
		else
			for side = -1, 1, 2 do
				put(model, base * CFrame.new(side * (width / 4 + 1.1), wall / 2 + 1, z), v3(width / 2 - 2.2, wall, 0.9), p.Wood, M.WoodPlanks)
			end
			put(model, base * CFrame.new(0, wall - 0.1, z), v3(4.4, 2.2, 0.9), p.Wood, M.WoodPlanks)
			put(model, base * CFrame.new(0, 3.2, z + 0.7), v3(4, 4.6, 0.4), p.Dark, M.WoodPlanks)
		end
		for side = -1, 1, 2 do
			-- Gable halves
			put(model, base * CFrame.new(side * width / 4, wall + 1 + 3, z) * CFrame.Angles(0, math.rad(side * 90), 0), v3(0.8, 6.2, width / 2), p.Dark, M.WoodPlanks, { Shape = "Wedge" })
			-- Crossed roof beams
			put(model, base * turned(side * 1.1, wall + 9.3, z + tip * 2, 0, 0, side * 38), v3(0.7, 5.5, 0.7), p.Dark, M.Wood, TRIM)
		end
	end
	put(model, base * CFrame.new(0, wall + 7.9, 0), v3(1, 1, length + 4.4), p.Dark, M.Wood)
	put(model, base * CFrame.new(width * 0.3, 4.2, -length / 2 - 0.6), v3(2.2, 3.4, 0.2), p.Cloth, M.Fabric, TRIM)
	model.Parent = parent
end

function Builder.torch(parent: Instance, base: CFrame)
	put(parent, base * CFrame.new(0, 2.6, 0), v3(0.5, 5.2, 0.5), rgb(70, 52, 40), M.Wood, POST)
	local bowl = put(parent, base * CFrame.new(0, 5.4, 0), v3(1.2, 0.7, 1.2), rgb(60, 58, 62), M.Metal, POST)
	local fire = Instance.new("Fire")
	fire.Size = 3.4
	fire.Heat = 7
	fire.Parent = bowl
	local light = Instance.new("PointLight")
	light.Color = rgb(255, 176, 96)
	light.Range = 26
	light.Brightness = 1.6
	light.Parent = bowl
end

function Builder.bonfire(parent: Instance, base: CFrame)
	for stone = 0, 7 do
		local angle = math.rad(stone * 45)
		put(parent, base * CFrame.new(math.cos(angle) * 3, 0.4, math.sin(angle) * 3), v3(1.6, 1.3, 1.6), rgb(110, 110, 114), M.Slate, ROUND)
	end
	for log = 0, 2 do
		put(parent, base * turned(0, 1, 0, 68, log * 60, 0), v3(0.7, 4.6, 0.7), rgb(80, 56, 40), M.Wood, POST)
	end
	local heart = put(parent, base * CFrame.new(0, 1.2, 0), v3(1.6, 1.2, 1.6), rgb(255, 130, 50), M.Neon, SOFT)
	local fire = Instance.new("Fire")
	fire.Size = 9
	fire.Heat = 12
	fire.Parent = heart
	local light = Instance.new("PointLight")
	light.Color = rgb(255, 166, 90)
	light.Range = 46
	light.Brightness = 2.2
	light.Parent = heart
end

-- A standing stone with one of our picture-runes on it.
function Builder.runestone(parent: Instance, base: CFrame, glyph: string, color: Color3, scale: number)
	put(parent, base * CFrame.new(0, 4.4 * scale, 0), v3(5, 8.8, 1.5) * scale, rgb(98, 100, 108), M.Slate)
	put(parent, base * CFrame.new(0, 8.9 * scale, 0), v3(5, 2.4, 1.5) * scale, rgb(98, 100, 108), M.Slate, ROUND)
	put(parent, base * CFrame.new(0, 0.5 * scale, 0), v3(7, 1.4, 3.4) * scale, rgb(84, 86, 92), M.Slate, ROUND)
	for _, stroke in Glyphs[glyph] do
		local a = v3((0.5 - stroke[1]) * 3.8, (0.5 - stroke[2]) * 5 + 5, -0.78) * scale
		local b = v3((0.5 - stroke[3]) * 3.8, (0.5 - stroke[4]) * 5 + 5, -0.78) * scale
		local line = b - a
		local angle = math.atan2(line.Y, line.X)
		put(parent, base * CFrame.new((a + b) / 2) * CFrame.Angles(0, 0, angle), v3(line.Magnitude + 0.3 * scale, 0.32 * scale, 0.12), color, M.Neon, TRIM)
	end
end

function Builder.pier(parent: Instance, start: Vector3, direction: Vector3, length: number, p: Palette)
	local base = CFrame.lookAt(start, start + direction)
	put(parent, base * CFrame.new(0, 0, -length / 2), v3(12, 0.9, length), p.Wood, M.WoodPlanks)
	put(parent, base * CFrame.new(0, 0, -length + 5), v3(34, 0.9, 10), p.Wood, M.WoodPlanks)
	for step = 0, math.floor(length / 14) do
		for side = -1, 1, 2 do
			put(parent, base * CFrame.new(side * 6, -4, -step * 14 - 2), v3(1.1, 13, 1.1), p.Dark, M.Wood, POST)
		end
	end
	Builder.torch(parent, base * CFrame.new(-15, 0.4, -length + 2))
	Builder.torch(parent, base * CFrame.new(15, 0.4, -length + 2))
end

function Builder.stall(parent: Instance, base: CFrame, p: Palette)
	put(parent, base * CFrame.new(0, 1.6, 0), v3(7, 0.5, 2.4), p.Wood, M.WoodPlanks)
	put(parent, base * CFrame.new(0, 0.8, 0), v3(6.6, 1.6, 1.8), p.Dark, M.WoodPlanks)
	for side = -1, 1, 2 do
		put(parent, base * CFrame.new(side * 3.4, 3.6, 1), v3(0.4, 7.2, 0.4), p.Dark, M.Wood, POST)
		put(parent, base * CFrame.new(side * 3.4, 3.2, -1.6), v3(0.4, 6.4, 0.4), p.Dark, M.Wood, POST)
	end
	for stripe = -2, 2 do
		put(parent, base * turned(stripe * 1.55, 6.9, -0.3, -15, 0, 0), v3(1.55, 0.2, 4.4), if stripe % 2 == 0 then p.Cloth else rgb(236, 226, 204), M.Fabric, TRIM)
	end
end

function Builder.crates(parent: Instance, base: CFrame, p: Palette)
	put(parent, base * turned(0, 1.3, 0, 0, 12, 0), v3(2.6, 2.6, 2.6), p.Wood, M.WoodPlanks)
	put(parent, base * turned(2.7, 1, 0.4, 0, -20, 0), v3(2, 2, 2), p.Dark, M.WoodPlanks)
	put(parent, base * CFrame.new(-2.4, 1.5, 0.6), v3(2.2, 3, 2.2), p.Wood, M.Wood, POST)
end

-- Growth and rubble --------------------------------------------------------------------------

type Prop = (parent: Instance, base: CFrame, p: Palette, rng: Rng.Rng) -> ()

local function pine(leaf: Color3, cap: Color3?): Prop
	return function(parent, base, p, rng)
		local s = rng:Range(0.85, 1.5)
		put(parent, base * CFrame.new(0, 4 * s, 0), v3(1.5, 9, 1.5) * s, p.Dark, M.Wood, POST)
		for layer = 0, 3 do
			local width = (11 - layer * 2.5) * s
			put(parent, base * CFrame.new(0, (6 + layer * 3.2) * s, 0), v3(width, 4.6 * s, width), if layer % 2 == 1 and cap then cap :: Color3 else leaf:Lerp(Color3.new(1, 1, 1), layer * 0.04), M.LeafyGrass, SOFT)
		end
	end
end

local function oak(leaf: Color3): Prop
	return function(parent, base, p, rng)
		local s = rng:Range(0.9, 1.4)
		put(parent, base * CFrame.new(0, 4.5 * s, 0), v3(2, 10, 2) * s, p.Dark, M.Wood, POST)
		put(parent, base * CFrame.new(0, 11 * s, 0), v3(12, 8, 12) * s, leaf, M.LeafyGrass, SOFT)
		put(parent, base * CFrame.new(3.6 * s, 9 * s, 1.5 * s), v3(8, 5.5, 8) * s, leaf:Lerp(Color3.new(0, 0, 0), 0.12), M.LeafyGrass, SOFT)
		put(parent, base * CFrame.new(-3.4 * s, 9.4 * s, -1.8 * s), v3(7.6, 5.6, 7.6) * s, leaf:Lerp(Color3.new(1, 1, 1), 0.08), M.LeafyGrass, SOFT)
	end
end

local function rock(color: Color3?, glow: Color3?): Prop
	return function(parent, base, p, rng)
		local s = rng:Range(0.7, 1.9)
		put(parent, base * turned(0, 1.2 * s, 0, rng:Range(-14, 14), rng:Range(0, 360), rng:Range(-14, 14)), v3(5, 4, 4.2) * s, color or p.Stone, M.Slate)
		put(parent, base * turned(2.4 * s, 0.7 * s, 1 * s, 0, rng:Range(0, 360), 12), v3(3, 2.2, 2.8) * s, (color or p.Stone):Lerp(Color3.new(0, 0, 0), 0.14), M.Slate)
		if glow then
			put(parent, base * turned(0, 1.3 * s, 0, 0, rng:Range(0, 360), 30), v3(5.2, 0.35, 3.4) * s, glow, M.Neon, TRIM)
		end
	end
end

local function deadTree(color: Color3): Prop
	return function(parent, base, _, rng)
		local s = rng:Range(0.8, 1.4)
		put(parent, base * turned(0, 5 * s, 0, rng:Range(-6, 6), 0, rng:Range(-6, 6)), v3(1.6, 11, 1.6) * s, color, M.Wood, POST)
		for branch = 0, 2 do
			put(parent, base * CFrame.new(0, (6 + branch * 1.6) * s, 0) * CFrame.Angles(0, math.rad(branch * 125 + rng:Range(0, 40)), 0) * turned(0, 1.6 * s, -1.6 * s, -48, 0, 0), v3(0.6, 5, 0.6) * s, color, M.Wood, { Shape = "Cylinder", Solid = false })
		end
	end
end

local function crystal(colors: { Color3 }): Prop
	return function(parent, base, _, rng)
		local s = rng:Range(0.8, 2.2)
		for spike = 0, 2 do
			local color = colors[rng:Int(1, #colors)]
			local height = (9 - spike * 2.4) * s
			local lean = base * CFrame.Angles(0, math.rad(spike * 120 + rng:Range(0, 50)), 0) * turned(0, height * 0.4, -spike * 1.1 * s, -8 - spike * 14, 0, 0)
			put(parent, lean, v3(1.9 * s, height, 1.9 * s), color, M.Glass, { Transparency = 0.12 })
			put(parent, lean, v3(0.7 * s, height * 1.04, 0.7 * s), color:Lerp(Color3.new(1, 1, 1), 0.4), M.Neon, TRIM)
		end
	end
end

local function pillarRuin(parent: Instance, base: CFrame, p: Palette, rng: Rng.Rng)
	local height = rng:Range(6, 17)
	put(parent, base * CFrame.new(0, 0.6, 0), v3(5, 1.6, 5), p.Stone, M.Limestone)
	put(parent, base * turned(0, height / 2 + 1, 0, rng:Range(-5, 5), 0, rng:Range(-5, 5)), v3(3.2, height, 3.2), p.Stone, M.Limestone, POST)
	if rng:Next() < 0.4 then
		put(parent, base * turned(5, 1.4, 2, 0, rng:Range(0, 360), 90), v3(3, 7, 3), p.Stone, M.Limestone, POST)
	end
end

local function grave(parent: Instance, base: CFrame, p: Palette, rng: Rng.Rng)
	put(parent, base * turned(0, 1.7, 0, rng:Range(-9, 9), 0, rng:Range(-9, 9)), v3(2.4, 4, 0.7), p.Stone, M.Slate)
	put(parent, base * CFrame.new(0, 0.3, -2.6), v3(3.2, 1.3, 5.4), p.Leaf:Lerp(rgb(70, 60, 46), 0.5), M.Ground, ROUND)
end

local function coral(parent: Instance, base: CFrame, _: Palette, rng: Rng.Rng)
	local tint = ({ rgb(232, 116, 128), rgb(236, 170, 90), rgb(150, 110, 200), rgb(90, 190, 176) })[rng:Int(1, 4)]
	local s = rng:Range(0.8, 1.7)
	for arm = 0, 3 do
		put(parent, base * CFrame.Angles(0, math.rad(arm * 90 + rng:Range(0, 40)), 0) * turned(0, 2.6 * s, -1.2 * s, -26, 0, 0), v3(1.1, 5.6, 1.1) * s, tint, M.Pebble, { Shape = "Cylinder", Solid = arm == 0 })
		put(parent, base * CFrame.Angles(0, math.rad(arm * 90 + 20), 0) * CFrame.new(0, 5 * s, -2.4 * s), v3(2, 1.6, 2) * s, tint:Lerp(Color3.new(1, 1, 1), 0.2), M.Pebble, SOFT)
	end
end

local function palm(parent: Instance, base: CFrame, p: Palette, rng: Rng.Rng)
	local s = rng:Range(0.9, 1.3)
	put(parent, base * turned(0, 6 * s, 0, 6, 0, 0), v3(1.3, 13, 1.3) * s, p.Wood, M.Wood, POST)
	for leaf = 0, 5 do
		put(parent, base * CFrame.new(0, 12.6 * s, 0.7 * s) * CFrame.Angles(0, math.rad(leaf * 60), 0) * turned(0, -0.4 * s, -3.2 * s, -18, 0, 0), v3(1.9, 0.4, 7) * s, p.Leaf, M.LeafyGrass, SOFT)
	end
end

local function warDebris(parent: Instance, base: CFrame, p: Palette, rng: Rng.Rng)
	if rng:Next() < 0.5 then
		put(parent, base * turned(0, 4, 0, rng:Range(-16, 16), 0, rng:Range(-16, 16)), v3(0.4, 9, 0.4), p.Dark, M.Wood, POST)
		put(parent, base * turned(0, 6, -0.3, 0, rng:Range(0, 360), 0), v3(3.2, 4, 0.2), p.Cloth, M.Fabric, TRIM)
	else
		put(parent, base * turned(0, 1, 0, 62, rng:Range(0, 360), 0), v3(4, 0.5, 4), p.Cloth, M.Wood, POST)
		put(parent, base * turned(2, 1.8, 0, 24, rng:Range(0, 360), 10), v3(0.5, 4.6, 0.2), rgb(170, 174, 184), M.Metal, TRIM)
	end
end

local function bush(leaf: Color3): Prop
	return function(parent, base, _, rng)
		local s = rng:Range(0.8, 1.5)
		put(parent, base * CFrame.new(0, 0.9 * s, 0), v3(4.4, 3, 4) * s, leaf, M.LeafyGrass, SOFT)
		put(parent, base * CFrame.new(1.6 * s, 0.7 * s, 0.8 * s), v3(3, 2.2, 3) * s, leaf:Lerp(Color3.new(1, 1, 1), 0.1), M.LeafyGrass, SOFT)
	end
end

local WHITE = rgb(236, 242, 250)
Builder.Scatter = {
	Meadow = { oak(rgb(104, 152, 66)), oak(rgb(128, 164, 72)), bush(rgb(96, 146, 64)), rock() },
	Forest = { pine(rgb(48, 98, 60)), pine(rgb(62, 112, 62)), pine(rgb(40, 86, 58)), bush(rgb(66, 110, 58)), rock() },
	Harbor = { pine(rgb(70, 110, 68)), bush(rgb(100, 128, 72)), rock(), rock() },
	Snow = { pine(rgb(70, 112, 100), WHITE), pine(rgb(58, 98, 92), WHITE), pine(WHITE), rock(rgb(168, 182, 200)) },
	Volcanic = { deadTree(rgb(52, 42, 42)), rock(rgb(60, 54, 58), rgb(255, 116, 44)), rock(rgb(52, 48, 52)), rock(rgb(66, 58, 60)) },
	Marsh = { deadTree(rgb(92, 82, 62)), grave, grave, bush(rgb(98, 112, 58)), deadTree(rgb(78, 72, 58)) },
	Sky = { oak(rgb(226, 184, 80)), oak(rgb(240, 206, 110)), bush(rgb(206, 170, 80)), rock(rgb(204, 200, 184)) },
	Ruins = { pillarRuin, pillarRuin, rock(), bush(rgb(84, 128, 104)) },
	DarkForest = { pine(rgb(66, 74, 90)), pine(rgb(56, 62, 78)), deadTree(rgb(58, 52, 56)), rock(rgb(80, 84, 98)) },
	Crystal = { crystal({ rgb(168, 150, 236), rgb(140, 200, 250), rgb(244, 216, 140) }), crystal({ rgb(236, 160, 200), rgb(150, 220, 210) }), rock(rgb(184, 180, 208)) },
	Mist = { deadTree(rgb(82, 84, 90)), deadTree(rgb(98, 98, 104)), grave, rock(rgb(104, 112, 120)) },
	Reef = { palm, coral, coral, rock(rgb(168, 160, 136)) },
	Battlefield = { warDebris, warDebris, deadTree(rgb(84, 70, 60)), rock() },
} :: { [string]: { Prop } }

-- One big thing per special island --------------------------------------------------------------

Builder.Landmarks = {
	-- The trunk of the world tree, from the sea to the floating bough.
	Skybough = function(parent: Instance, base: CFrame, p: Palette)
		local bark = rgb(116, 88, 60)
		for piece = 0, 8 do
			local width = 44 - piece * 2.4
			put(parent, base * turned(math.sin(piece) * 5, -420 + 24 + piece * 42, 78 + math.cos(piece * 1.3) * 5, 0, piece * 23, 0), v3(width, 48, width), if piece % 2 == 0 then bark else bark:Lerp(Color3.new(0, 0, 0), 0.12), M.Wood, POST)
		end
		for root = 0, 5 do
			put(parent, base * CFrame.new(0, -414, 78) * CFrame.Angles(0, math.rad(root * 60), 0) * turned(0, 6, -28, -62, 0, 0), v3(11, 48, 11), bark, M.Wood, POST)
		end
		put(parent, base * CFrame.new(0, 96, 78), v3(170, 70, 150), rgb(222, 178, 78), M.LeafyGrass, SOFT)
		put(parent, base * CFrame.new(54, 74, 40), v3(100, 44, 90), rgb(236, 198, 102), M.LeafyGrass, SOFT)
		put(parent, base * CFrame.new(-58, 80, 60), v3(104, 48, 96), rgb(208, 162, 66), M.LeafyGrass, SOFT)
		put(parent, base * CFrame.new(0, 30, 78), v3(24, 110, 24), bark, M.Wood, POST)
		assert(p)
	end,
	ShatteredBifrost = function(parent: Instance, base: CFrame, _: Palette)
		local bands = { rgb(240, 92, 92), rgb(246, 166, 82), rgb(250, 226, 110), rgb(120, 214, 130), rgb(110, 176, 250), rgb(168, 130, 240) }
		for segment = 0, 13 do
			-- Pieces are missing where the bridge broke.
			if segment ~= 5 and segment ~= 9 and segment ~= 10 then
				local angle = math.rad(segment * 9.5)
				local x, y = math.cos(angle) * 210 - 60, math.sin(angle) * 150 - 14
				for band, color in bands do
					put(parent, base * CFrame.new(x, y, (band - 3.5) * 4.6 - 40) * CFrame.Angles(0, 0, angle + math.rad(90)), v3(30, 1.6, 4.6), color, M.Neon, { Transparency = 0.22, Shadow = false })
				end
			end
		end
	end,
	Vigrid = function(parent: Instance, base: CFrame, _: Palette)
		local steel = rgb(150, 154, 166)
		put(parent, base * turned(0, 62, 0, 8, 0, 6), v3(4, 120, 17), steel, M.Metal)
		put(parent, base * turned(-11.5, 124, 16, 8, 0, 6), v3(8, 5, 52), rgb(178, 142, 74), M.Metal)
		put(parent, base * turned(-14, 142, 18, 8, 0, 6), v3(5, 32, 5), rgb(84, 62, 50), M.Wood, POST)
		put(parent, base * turned(-16, 160, 20, 8, 0, 6), v3(11, 11, 11), rgb(178, 142, 74), M.Metal, ROUND)
	end,
	Emberdeep = function(parent: Instance, base: CFrame, _: Palette)
		local stone = rgb(74, 66, 70)
		for tier = 0, 3 do
			put(parent, base * turned(0, 10 + tier * 18, 0, 0, tier * 15, 0), v3(38 - tier * 7, 20, 38 - tier * 7), stone, M.Basalt)
			put(parent, base * turned(0, 20 + tier * 18, 0, 0, tier * 15, 0), v3(35 - tier * 7, 1.4, 35 - tier * 7), rgb(255, 122, 46), M.Neon, TRIM)
		end
		local mouth = put(parent, base * CFrame.new(0, 83, 0), v3(12, 6, 12), rgb(255, 140, 60), M.Neon, POST)
		local smoke = Instance.new("Smoke")
		smoke.Color = rgb(60, 54, 56)
		smoke.Opacity = 0.3
		smoke.RiseVelocity = 14
		smoke.Size = 24
		smoke.Parent = mouth
	end,
	Rimehold = function(parent: Instance, base: CFrame, _: Palette)
		for tower = 0, 4 do
			local angle = math.rad(tower * 72)
			local height = if tower == 0 then 96 else 62
			put(parent, base * CFrame.new(math.cos(angle) * 24, height / 2, math.sin(angle) * 24) * CFrame.Angles(0, angle, 0), v3(11, height, 11), rgb(176, 210, 238), M.Ice, { Transparency = 0.08 })
			put(parent, base * CFrame.new(math.cos(angle) * 24, height + 6, math.sin(angle) * 24) * CFrame.Angles(0, angle + math.rad(45), 0), v3(6, 14, 6), rgb(214, 234, 250), M.Glacier)
		end
		put(parent, base * CFrame.new(0, 18, 0), v3(38, 36, 38), rgb(150, 190, 224), M.Ice)
	end,
	Hearthhaven = function(parent: Instance, base: CFrame, _: Palette)
		Builder.runestone(parent, base * CFrame.Angles(0, math.rad(180), 0), "Odin", rgb(120, 176, 255), 3.2)
	end,
	DrownedBastion = function(parent: Instance, base: CFrame, p: Palette)
		for wall = 0, 6 do
			local angle = math.rad(wall * 40 - 120)
			local height = 18 + (wall * 37) % 23
			put(parent, base * CFrame.new(math.cos(angle) * 66, height / 2, math.sin(angle) * 66) * CFrame.Angles(0, -angle, 0), v3(6, height, 34), p.Stone, M.Limestone)
			put(parent, base * CFrame.new(math.cos(angle) * 66, height + 2, math.sin(angle) * 66) * CFrame.Angles(0, -angle, math.rad(8)), v3(7, 4, 9), p.Stone:Lerp(Color3.new(0, 0, 0), 0.12), M.Limestone)
		end
	end,
} :: { [string]: (parent: Instance, base: CFrame, p: Palette) -> () }
Builder.Landmarks.Emberwake = Builder.Landmarks.Emberdeep
-- How much ground each one covers.
Builder.LandmarkRadius = { Emberdeep = 27, Emberwake = 27, Rimehold = 34, Vigrid = 24, Hearthhaven = 8, ShatteredBifrost = 6 } :: { [string]: number }

return Builder
