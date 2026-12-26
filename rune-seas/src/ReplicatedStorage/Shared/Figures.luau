--!strict
-- Sculpts people, monsters, weapons and ships out of rounded parts. No uploaded
-- meshes: everything is built in code, so there is nothing to license.
-- A figure stands on its origin (feet at y = 0) and faces -Z.
export type PartSpec = {
	Shape: string, -- Round, Block, Cylinder (along Y), Wedge
	Size: Vector3,
	Offset: CFrame,
	Color: Color3,
	Material: Enum.Material,
	Limb: string,
	Transparency: number?,
}
export type Spec = { Parts: { PartSpec }, Pivots: { [string]: Vector3 }, Height: number, Stance: string }
export type Look = { Color: Color3, Accent: Color3, Weapon: string?, Undead: boolean?, Seed: number? }
export type Figure = { Model: Model, Parts: { BasePart }, Spec: Spec, Scale: number }

local Figures = {}

local M = Enum.Material
local v3 = Vector3.new
local rgb = Color3.fromRGB
local SKIN = rgb(232, 196, 165)
local BONE = rgb(205, 205, 185)
local STEEL = rgb(178, 184, 196)
local LEATHER = rgb(92, 66, 46)
local DARK = rgb(38, 34, 36)

local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end

local function tilt(x: number, y: number, z: number, rx: number, ry: number, rz: number): CFrame
	return CFrame.new(x, y, z) * CFrame.Angles(math.rad(rx), math.rad(ry), math.rad(rz))
end

local function shade(color: Color3, amount: number): Color3
	local target = if amount < 0 then Color3.new(0, 0, 0) else Color3.new(1, 1, 1)
	return color:Lerp(target, math.abs(amount))
end
Figures.shade = shade

type Add = (shape: string, limb: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?, transparency: number?) -> ()

local function sheet(): ({ PartSpec }, Add)
	local parts: { PartSpec } = {}
	return parts, function(shape, limb, size, offset, color, material, transparency)
		table.insert(parts, {
			Shape = shape, Limb = limb, Size = size, Offset = offset, Color = color,
			Material = material or M.SmoothPlastic, Transparency = transparency,
		})
	end
end

-- Weapons: the hand holds the origin, the business end points up (+Y). -----------

function Figures.weapon(look: string, color: Color3, accent: Color3?): { PartSpec }
	local parts, add = sheet()
	local trim = accent or rgb(214, 176, 92)
	local function grip(length: number, down: number)
		add("Cylinder", "Weapon", v3(0.28, length, 0.28), at(0, length / 2 - down, 0), LEATHER, M.Wood)
	end
	if look == "Seax" then
		grip(0.9, 0.45)
		add("Block", "Weapon", v3(0.14, 1.6, 0.42), at(0, 1.25, 0), color, M.Metal)
		add("Wedge", "Weapon", v3(0.14, 0.5, 0.42), at(0, 2.3, 0), color, M.Metal)
	elseif look == "Sword" or look == "Greatsword" then
		local s = if look == "Sword" then 1 else 1.55
		grip(1.1 * s, 0.6 * s)
		add("Round", "Weapon", v3(0.42, 0.42, 0.42) * s, at(0, -0.68 * s, 0), trim, M.Metal)
		add("Block", "Weapon", v3(0.24, 0.2, 1.25) * s, at(0, 0.55 * s, 0), trim, M.Metal)
		add("Block", "Weapon", v3(0.13, 2.7, 0.46) * s, at(0, 2 * s, 0), color, M.Metal)
		add("Block", "Weapon", v3(0.15, 2.3, 0.12) * s, at(0, 1.85 * s, 0), shade(color, -0.25), M.Metal)
		add("Wedge", "Weapon", v3(0.13, 0.55, 0.23) * s, tilt(0, 3.62 * s, -0.115 * s, 0, 0, 0), color, M.Metal)
		add("Wedge", "Weapon", v3(0.13, 0.55, 0.23) * s, tilt(0, 3.62 * s, 0.115 * s, 0, 180, 0), color, M.Metal)
	elseif look == "Axe" or look == "Hatchets" or look == "ThrowAxe" then
		local s = if look == "Axe" then 1.25 else 0.8
		grip(3.2 * s, 0.7 * s)
		add("Block", "Weapon", v3(0.24, 0.6, 0.7) * s, at(0, 2.1 * s, -0.3 * s), color, M.Metal)
		add("Wedge", "Weapon", v3(0.16, 0.55, 0.8) * s, tilt(0, 2.6 * s, -0.85 * s, 0, 180, 0), color, M.Metal)
		add("Wedge", "Weapon", v3(0.16, 0.75, 0.8) * s, tilt(0, 1.55 * s, -0.85 * s, 180, 0, 0), color, M.Metal)
		add("Block", "Weapon", v3(0.16, 0.5, 0.8) * s, at(0, 2.1 * s, -0.85 * s), color, M.Metal)
		add("Cylinder", "Weapon", v3(0.34, 0.2, 0.34) * s, at(0, 2.5 * s, 0), trim, M.Metal)
	elseif look == "Hammer" then
		grip(3.4, 0.8)
		add("Block", "Weapon", v3(1, 1.15, 2.1), at(0, 2.7, 0), color, M.Metal)
		add("Block", "Weapon", v3(1.12, 1.27, 0.25), at(0, 2.7, -0.75), trim, M.Metal)
		add("Block", "Weapon", v3(1.12, 1.27, 0.25), at(0, 2.7, 0.75), trim, M.Metal)
	elseif look == "Scythe" then
		grip(5.6, 1.6)
		add("Block", "Weapon", v3(0.16, 0.55, 1.3), tilt(0, 3.95, -0.6, 14, 0, 0), color, M.Metal)
		add("Block", "Weapon", v3(0.14, 0.45, 1.1), tilt(0, 3.55, -1.65, 32, 0, 0), color, M.Metal)
		add("Wedge", "Weapon", v3(0.12, 0.4, 1), tilt(0, 2.92, -2.42, 52, 180, 0), color, M.Metal)
	elseif look == "Spear" or look == "Trident" then
		grip(6.2, 2)
		add("Cylinder", "Weapon", v3(0.4, 0.3, 0.4), at(0, 4.2, 0), trim, M.Metal)
		add("Block", "Weapon", v3(0.14, 1.1, 0.34), at(0, 4.85, 0), color, M.Metal)
		add("Wedge", "Weapon", v3(0.14, 0.6, 0.34), at(0, 5.65, 0), color, M.Metal)
		if look == "Trident" then
			add("Block", "Weapon", v3(0.2, 0.2, 1.5), at(0, 4.35, 0), color, M.Metal)
			for side = -1, 1, 2 do
				add("Block", "Weapon", v3(0.14, 1, 0.2), at(0, 4.85, 0.68 * side), color, M.Metal)
			end
		end
	elseif look == "Bow" then
		add("Block", "Weapon", v3(0.3, 0.9, 0.3), at(0, 0, 0), LEATHER, M.Wood)
		for side = -1, 1, 2 do
			add("Block", "Weapon", v3(0.22, 1.3, 0.26), tilt(0, 0.98 * side, 0.12, 16 * side, 0, 0), color, M.Wood)
			add("Block", "Weapon", v3(0.18, 1.1, 0.2), tilt(0, 2 * side, 0.58, 34 * side, 0, 0), color, M.Wood)
		end
		add("Block", "Weapon", v3(0.05, 4.9, 0.05), at(0, 0, 0.88), rgb(235, 230, 215), M.Fabric)
	elseif look == "Crossbow" then
		add("Block", "Weapon", v3(0.4, 0.45, 2.6), at(0, 0.1, -0.7), LEATHER, M.Wood)
		add("Block", "Weapon", v3(2.8, 0.22, 0.3), at(0, 0.25, -1.7), color, M.Metal)
		add("Block", "Weapon", v3(2.6, 0.05, 0.05), at(0, 0.32, -1.3), rgb(235, 230, 215), M.Fabric)
	elseif look == "Claw" then
		for index = -1, 1 do
			add("Wedge", "Weapon", v3(0.1, 1.3, 0.24), at(0.22 * index, 0.8, 0), color, M.Metal)
		end
	end
	return parts
end

-- Bodies --------------------------------------------------------------------

type Body = (add: Add, look: Look) -> ({ [string]: Vector3 }, number)

local BIPED = {
	Body = v3(0, 2.2, 0), Head = v3(0, 4.3, 0), LeftArm = v3(-1.2, 4, 0), RightArm = v3(1.2, 4, 0),
	LeftLeg = v3(-0.5, 2.1, 0), RightLeg = v3(0.5, 2.1, 0),
}

local function person(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local cloth, metal = look.Color, look.Accent
	local skin = if look.Undead then BONE:Lerp(cloth, 0.35) else SKIN
	local eyes = if look.Undead then rgb(120, 255, 225) else DARK
	for side, limb in { [-1] = "LeftLeg", [1] = "RightLeg" } do
		add("Round", limb, v3(0.95, 2.3, 1), at(0.5 * side, 1.25, 0), shade(cloth, -0.4), M.Fabric)
		add("Round", limb, v3(0.95, 0.75, 1.4), at(0.5 * side, 0.36, -0.15), LEATHER, M.Leather)
	end
	for side, limb in { [-1] = "LeftArm", [1] = "RightArm" } do
		add("Round", limb, v3(1, 1.35, 1), at(1.32 * side, 3.65, 0), cloth, M.Fabric)
		add("Round", limb, v3(0.72, 1.6, 0.72), at(1.42 * side, 2.85, 0), skin)
		add("Round", limb, v3(0.68, 0.68, 0.72), at(1.44 * side, 2.12, 0), LEATHER, M.Leather)
	end
	add("Round", "Body", v3(2.35, 2.8, 1.5), at(0, 3.15, 0), cloth, M.Fabric)
	add("Round", "Body", v3(2.3, 1.2, 1.5), at(0, 2.15, 0), shade(cloth, -0.2), M.Fabric)
	add("Cylinder", "Body", v3(2.14, 0.3, 1.45), at(0, 2.55, 0), LEATHER, M.Leather)
	add("Block", "Body", v3(0.42, 0.36, 0.2), at(0, 2.55, -0.72), metal, M.Metal)
	add("Round", "Body", v3(2.5, 0.85, 1.7), at(0, 4.15, 0.05), shade(metal, -0.25), M.Fabric)
	add("Block", "Body", v3(1.9, 2.7, 0.14), tilt(0, 2.95, 0.9, -7, 0, 0), shade(metal, -0.4), M.Fabric)
	add("Round", "Head", v3(1.4, 1.5, 1.4), at(0, 4.95, 0), skin)
	add("Round", "Head", v3(1.5, 1.05, 1.52), at(0, 5.35, 0.02), metal, M.Metal)
	add("Cylinder", "Head", v3(1.56, 0.2, 1.56), at(0, 5.22, 0.02), shade(metal, -0.3), M.Metal)
	add("Block", "Head", v3(0.18, 0.5, 0.14), at(0, 5, -0.72), shade(metal, -0.3), M.Metal)
	if not look.Undead then
		add("Round", "Head", v3(1.05, 1, 0.7), at(0, 4.42, -0.42), shade(cloth, -0.25):Lerp(rgb(150, 95, 45), 0.6), M.Fabric)
	else
		add("Round", "Head", v3(0.8, 0.5, 0.6), at(0, 4.4, -0.35), skin)
	end
	for side = -1, 1, 2 do
		add("Round", "Head", v3(0.2, 0.2, 0.14), at(0.28 * side, 4.98, -0.64), eyes, if look.Undead then M.Neon else M.SmoothPlastic)
	end
	return BIPED, 6
end

local BODIES: { [string]: Body } = {}

BODIES.Raider = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local pivots, height = person(add, look)
	local weapon = look.Weapon
	if weapon == "Seax" or weapon == "Sword" or weapon == "Axe" then
		add("Cylinder", "LeftArm", v3(2.3, 0.24, 2.3), tilt(-1.75, 2.7, -0.35, 0, 0, 90), look.Accent, M.Wood)
		add("Round", "LeftArm", v3(0.45, 0.75, 0.75), at(-1.92, 2.7, -0.35), STEEL, M.Metal)
	end
	return pivots, height
end

BODIES.Giant = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local hide, trim = look.Color, look.Accent
	for side, limb in { [-1] = "LeftLeg", [1] = "RightLeg" } do
		add("Round", limb, v3(1.9, 3, 1.9), at(1.05 * side, 1.6, 0), shade(hide, -0.15))
		add("Round", limb, v3(1.9, 1, 2.6), at(1.05 * side, 0.45, -0.3), shade(hide, -0.3))
	end
	for side, limb in { [-1] = "LeftArm", [1] = "RightArm" } do
		add("Round", limb, v3(2, 2.6, 2), at(2.75 * side, 6.2, 0), hide)
		add("Round", limb, v3(1.6, 3.4, 1.6), at(3.05 * side, 4.2, -0.1), shade(hide, 0.06))
		add("Round", limb, v3(1.7, 1.5, 1.7), at(3.1 * side, 2.55, -0.2), shade(hide, -0.1))
	end
	add("Round", "Body", v3(4.9, 5, 3.6), at(0, 5, 0), hide)
	add("Round", "Body", v3(4.2, 2.9, 3.6), at(0, 4, -0.35), shade(hide, 0.12))
	add("Cylinder", "Body", v3(4.2, 1.1, 3.3), at(0, 2.95, 0), LEATHER, M.Leather)
	add("Round", "Body", v3(5.2, 1.6, 3.6), at(0, 7, 0.2), trim, M.Fabric)
	add("Round", "Head", v3(2.4, 2.5, 2.4), at(0, 8.2, -0.5), hide)
	add("Round", "Head", v3(2, 1.4, 1.4), at(0, 7.5, -1.1), trim, M.Fabric)
	add("Round", "Head", v3(0.7, 0.7, 0.9), at(0, 8.1, -1.75), shade(hide, -0.12))
	for side = -1, 1, 2 do
		add("Round", "Head", v3(0.36, 0.36, 0.25), at(0.52 * side, 8.55, -1.55), rgb(255, 230, 120), M.Neon)
		add("Wedge", "Head", v3(0.5, 1.5, 0.6), tilt(1.15 * side, 9.2, -0.4, -12, 0, -26 * side), BONE)
	end
	add("Cylinder", "RightArm", v3(0.9, 5.4, 0.9), tilt(3.1, 2.6, -2.4, 78, 0, 0), LEATHER, M.Wood)
	add("Round", "RightArm", v3(1.9, 2.6, 1.9), tilt(3.1, 3.2, -5, 78, 0, 0), shade(trim, -0.3), M.Slate)
	return {
		Body = v3(0, 3, 0), Head = v3(0, 7.2, 0), LeftArm = v3(-2.6, 6.8, 0), RightArm = v3(2.6, 6.8, 0),
		LeftLeg = v3(-1.05, 3, 0), RightLeg = v3(1.05, 3, 0),
	}, 9.6
end

BODIES.Golem = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local rock, core = look.Color, look.Accent
	for side, limb in { [-1] = "LeftLeg", [1] = "RightLeg" } do
		add("Block", limb, v3(1.4, 1.7, 1.5), tilt(0.95 * side, 0.85, 0, 0, 8 * side, 0), shade(rock, -0.2), M.Slate)
	end
	for side, limb in { [-1] = "LeftArm", [1] = "RightArm" } do
		add("Block", limb, v3(1.6, 1.7, 1.7), tilt(2.35 * side, 4.5, 0, 10, 12 * side, 14 * side), rock, M.Slate)
		add("Block", limb, v3(1.3, 1.9, 1.4), tilt(2.6 * side, 3, -0.15, 0, -8 * side, 0), shade(rock, 0.08), M.Slate)
		add("Block", limb, v3(1.9, 1.4, 1.9), tilt(2.7 * side, 1.7, -0.25, 6, 10 * side, 0), shade(rock, -0.1), M.Slate)
		add("Block", limb, v3(1.36, 0.22, 1.46), at(2.6 * side, 3.95, -0.1), core, M.Neon)
	end
	add("Block", "Body", v3(3.3, 2.4, 2.3), tilt(0, 4.1, 0, 0, 4, 0), rock, M.Slate)
	add("Block", "Body", v3(2.5, 1.5, 1.9), tilt(0, 2.4, 0, 0, -6, 0), shade(rock, -0.12), M.Slate)
	add("Round", "Body", v3(1.3, 1.3, 0.8), at(0, 4.1, -1.05), core, M.Neon)
	add("Block", "Body", v3(2.6, 0.18, 2), at(0, 3.02, 0), core, M.Neon)
	add("Block", "Head", v3(1.4, 1.2, 1.4), tilt(0, 5.85, -0.25, 0, 6, 0), shade(rock, 0.06), M.Slate)
	for side = -1, 1, 2 do
		add("Block", "Head", v3(0.3, 0.2, 0.12), at(0.32 * side, 5.92, -0.98), core, M.Neon)
	end
	return {
		Body = v3(0, 1.8, 0), Head = v3(0, 5.3, 0), LeftArm = v3(-2.1, 5, 0), RightArm = v3(2.1, 5, 0),
		LeftLeg = v3(-0.95, 1.7, 0), RightLeg = v3(0.95, 1.7, 0),
	}, 6.6
end

BODIES.Beast = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local fur, trim = look.Color, look.Accent
	add("Round", "Body", v3(1.9, 2, 3.2), at(0, 2.3, 0.5), fur, M.Fabric)
	add("Round", "Body", v3(2.1, 2.3, 2), at(0, 2.5, -0.75), shade(fur, 0.05), M.Fabric)
	add("Round", "Body", v3(1.1, 1, 3), at(0, 3.25, 0), shade(trim, -0.1), M.Fabric)
	add("Round", "Head", v3(1.5, 1.5, 1.6), at(0, 3.25, -2), fur, M.Fabric)
	add("Round", "Head", v3(0.85, 0.75, 1.4), at(0, 2.95, -2.85), shade(fur, 0.12), M.Fabric)
	add("Round", "Head", v3(0.4, 0.34, 0.34), at(0, 3.1, -3.5), DARK)
	for side = -1, 1, 2 do
		add("Wedge", "Head", v3(0.34, 0.85, 0.5), tilt(0.5 * side, 4.15, -1.8, 0, 0, -10 * side), fur, M.Fabric)
		add("Round", "Head", v3(0.24, 0.2, 0.2), at(0.42 * side, 3.5, -2.72), trim, M.Neon)
		add("Wedge", "Head", v3(0.12, 0.34, 0.14), tilt(0.24 * side, 2.62, -3.2, 180, 0, 0), BONE)
	end
	local legs: { [string]: Vector3 } = { FrontLeft = v3(-0.7, 0, -1.1), FrontRight = v3(0.7, 0, -1.1), BackLeft = v3(-0.7, 0, 1.4), BackRight = v3(0.7, 0, 1.4) }
	local pivots: { [string]: Vector3 } = { Body = v3(0, 2.2, 0), Head = v3(0, 2.8, -1.4), Tail = v3(0, 2.8, 1.9) }
	for limb, place in legs do
		add("Round", limb, v3(0.85, 1.7, 1), at(place.X, 1.6, place.Z), shade(fur, -0.08), M.Fabric)
		add("Round", limb, v3(0.55, 1.4, 0.6), at(place.X, 0.75, place.Z), shade(fur, -0.18), M.Fabric)
		add("Round", limb, v3(0.66, 0.4, 0.85), at(place.X, 0.2, place.Z - 0.12), trim)
		pivots[limb] = v3(place.X, 2, place.Z)
	end
	add("Round", "Tail", v3(0.65, 0.65, 2.1), tilt(0, 2.75, 2.85, 24, 0, 0), shade(fur, -0.05), M.Fabric)
	return pivots, 4.4
end

BODIES.Wraith = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local robe, glow = look.Color, look.Accent
	add("Round", "Body", v3(2.7, 2.6, 2.3), at(0, 1.9, 0.1), shade(robe, -0.15), M.Fabric)
	add("Round", "Body", v3(2.1, 3.3, 1.7), at(0, 3.2, 0), robe, M.Fabric)
	add("Round", "Body", v3(1.5, 1.9, 1.3), at(0, 0.95, 0.35), shade(robe, -0.3), M.Fabric, 0.35)
	add("Round", "Body", v3(2.4, 0.9, 1.7), at(0, 4.35, 0), shade(robe, 0.1), M.Fabric)
	add("Round", "Head", v3(1.7, 1.9, 1.8), at(0, 5.2, 0.1), shade(robe, -0.1), M.Fabric)
	add("Round", "Head", v3(1.15, 1.3, 0.8), at(0, 5.1, -0.5), DARK)
	for side, limb in { [-1] = "LeftArm", [1] = "RightArm" } do
		add("Round", "Head", v3(0.24, 0.24, 0.16), at(0.24 * side, 5.2, -0.88), glow, M.Neon)
		add("Round", limb, v3(0.9, 2.1, 1.1), tilt(1.3 * side, 3.5, -0.3, 30, 0, 12 * side), robe, M.Fabric)
		add("Round", limb, v3(0.5, 0.6, 0.6), at(1.45 * side, 2.7, -0.95), glow, M.Neon)
	end
	add("Round", "Body", v3(0.6, 0.6, 0.3), at(0, 3.9, -0.8), glow, M.Neon)
	return { Body = v3(0, 2, 0), Head = v3(0, 4.5, 0), LeftArm = v3(-1.1, 4.2, 0), RightArm = v3(1.1, 4.2, 0) }, 6.2
end

BODIES.Flyer = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local plume, trim = look.Color, look.Accent
	add("Round", "Body", v3(1.9, 2.8, 1.8), at(0, 3.2, 0), plume, M.Fabric)
	add("Round", "Body", v3(1.4, 1.9, 0.9), at(0, 3.1, -0.65), shade(plume, 0.35), M.Fabric)
	add("Round", "Head", v3(1.3, 1.35, 1.35), at(0, 5, -0.2), plume, M.Fabric)
	add("Wedge", "Head", v3(0.4, 0.45, 0.8), tilt(0, 4.85, -1.1, 0, 180, 0), trim)
	add("Wedge", "Head", v3(0.24, 0.8, 0.9), at(0, 5.85, 0.2), trim)
	for side = -1, 1, 2 do
		add("Round", "Head", v3(0.22, 0.22, 0.16), at(0.36 * side, 5.12, -0.78), rgb(255, 235, 140), M.Neon)
		local wing = if side < 0 then "LeftWing" else "RightWing"
		add("Round", wing, v3(3, 0.55, 1.6), tilt(2 * side, 4.1, 0.35, 0, 0, 10 * side), plume, M.Fabric)
		for feather = 1, 4 do
			add("Block", wing, v3(0.62, 0.12, 2.5 - feather * 0.18), tilt((0.7 + feather * 0.75) * side, 4 + feather * 0.1, 1.5, 6, 8 * side, 0), shade(plume, -0.12 * (feather % 2) - 0.05), M.Fabric)
		end
		local leg = if side < 0 then "LeftLeg" else "RightLeg"
		add("Round", leg, v3(0.6, 1.3, 0.7), at(0.5 * side, 1.7, 0), shade(plume, -0.2), M.Fabric)
		add("Block", leg, v3(0.5, 0.3, 1), at(0.5 * side, 1, -0.2), trim)
	end
	add("Block", "Body", v3(1.1, 0.16, 1.9), tilt(0, 2.1, 1.3, -28, 0, 0), shade(plume, -0.2), M.Fabric)
	return {
		Body = v3(0, 3, 0), Head = v3(0, 4.4, 0), LeftWing = v3(-0.7, 4.1, 0.2), RightWing = v3(0.7, 4.1, 0.2),
		LeftLeg = v3(-0.5, 2.2, 0), RightLeg = v3(0.5, 2.2, 0),
	}, 6
end

BODIES.Serpent = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local scale, trim = look.Color, look.Accent
	local coils: { { number } } = { { 0, 0.8, 2.9, 1.5 }, { 1, 0.85, 1.9, 1.75 }, { 0.9, 1, 0.6, 1.95 }, { 0, 1.5, -0.1, 2.05 }, { -0.35, 2.6, 0.1, 1.95 }, { -0.15, 3.8, 0.2, 1.8 }, { 0, 4.9, -0.1, 1.6 } }
	for index, coil in coils do
		add("Round", if index > 4 then "Head" else "Body", v3(coil[4], coil[4] * 0.95, coil[4] * 1.05), at(coil[1], coil[2], coil[3]), if index % 2 == 0 then scale else shade(scale, -0.12))
		if index > 3 then
			add("Round", if index > 4 then "Head" else "Body", v3(coil[4] * 0.7, coil[4] * 0.8, 0.5), at(coil[1], coil[2], coil[3] - coil[4] * 0.42), trim)
		end
	end
	add("Round", "Tail", v3(0.9, 0.8, 2), at(-0.7, 0.5, 4), shade(scale, -0.2))
	add("Round", "Head", v3(1.7, 1.2, 2.3), at(0, 5.95, -0.7), scale)
	add("Round", "Head", v3(2.9, 1.7, 0.5), at(0, 5.3, 0.25), shade(scale, 0.1))
	for side = -1, 1, 2 do
		add("Round", "Head", v3(0.3, 0.34, 0.3), at(0.6 * side, 6.25, -1.35), rgb(255, 220, 90), M.Neon)
		add("Wedge", "Head", v3(0.14, 0.55, 0.2), tilt(0.36 * side, 5.3, -1.6, 180, 0, 0), BONE)
	end
	return { Body = v3(0, 1, 1), Head = v3(0, 2, 0), Tail = v3(-0.3, 0.6, 3) }, 6.8
end

BODIES.Kraken = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local hide, trim = look.Color, look.Accent
	add("Round", "Body", v3(6, 7, 6), at(0, 3.6, 0), hide)
	add("Round", "Body", v3(5, 4, 5), at(0, 6.3, 0.5), shade(hide, 0.08))
	add("Round", "Body", v3(4.4, 1.6, 2), at(0, 1.8, -2.4), shade(hide, -0.25))
	for side = -1, 1, 2 do
		add("Round", "Body", v3(1.3, 1.3, 0.8), at(1.5 * side, 3.9, -2.75), rgb(255, 225, 110), M.Neon)
		add("Round", "Body", v3(0.45, 0.95, 0.4), at(1.5 * side, 3.9, -3.12), DARK)
	end
	for tooth = -2, 2 do
		add("Wedge", "Body", v3(0.4, 0.8, 0.4), tilt(0.75 * tooth, 1.6, -3.25, 180, 0, 0), BONE)
	end
	local pivots: { [string]: Vector3 } = { Body = v3(0, 2, 0) }
	for arm = 1, 6 do
		local angle = math.rad(arm * 60 + 30)
		local limb = "Arm" .. arm
		pivots[limb] = v3(math.cos(angle) * 2.8, 0.6, math.sin(angle) * 2.8)
		for piece = 1, 5 do
			local reach = 2.6 + piece * 1.15
			local lift = 0.4 + math.max(0, piece - 2) ^ 1.6 * 0.62
			local size = 1.75 - piece * 0.22
			add("Round", limb, v3(size, size * 1.2, size) * 1.05, at(math.cos(angle) * reach, lift, math.sin(angle) * reach), if piece % 2 == 0 then hide else trim)
		end
	end
	return pivots, 9
end

BODIES.Ship = function(add: Add, look: Look): ({ [string]: Vector3 }, number)
	local wood, cloth = look.Color, look.Accent
	for _, part in Figures.hull(v3(13, 4.5, 38), wood, cloth) do
		add(part.Shape, "Body", part.Size, part.Offset, part.Color, part.Material, part.Transparency)
	end
	for side = -1, 1, 2 do
		for row = -2, 2 do
			add("Round", "Body", v3(1.3, 2.4, 1.2), at(4 * side, 5.6, row * 5), shade(cloth, -0.35), M.Fabric)
			add("Round", "Body", v3(1.1, 1.1, 1.1), at(4 * side, 7.1, row * 5), SKIN)
			add("Round", "Body", v3(1.2, 0.8, 1.2), at(4 * side, 7.5, row * 5), STEEL, M.Metal)
		end
	end
	return { Body = v3(0, 2, 0) }, 24
end

-- A clinker-built longship. Origin at the waterline, centre of the keel. Size = beam, depth, length.
function Figures.hull(size: Vector3, wood: Color3, sail: Color3): { PartSpec }
	local parts, add = sheet()
	local beam, depth, length = size.X, size.Y, size.Z
	local dark = shade(wood, -0.25)
	add("Block", "Body", v3(beam * 0.72, 0.6, length * 0.72), at(0, 0.6, 0), wood, M.WoodPlanks)
	add("Block", "Body", v3(beam * 0.4, depth * 0.5, length * 0.7), at(0, -depth * 0.1, 0), dark, M.WoodPlanks)
	for side = -1, 1, 2 do
		for strake = 0, 2 do
			local rise = strake * depth * 0.27
			add("Block", "Body", v3(0.4, depth * 0.32, length * (0.72 + strake * 0.03)), tilt((beam * 0.36 + strake * beam * 0.05) * side, 0.5 + rise, 0, 0, 0, -16 * side), if strake % 2 == 0 then wood else dark, M.WoodPlanks)
			for tip = -1, 1, 2 do
				add("Block", "Body", v3(0.4, depth * 0.32, length * 0.2), tilt((beam * 0.21 + strake * beam * 0.04) * side, 0.7 + rise + depth * 0.1, length * 0.43 * tip, -7 * tip, -24 * side * tip, -12 * side), if strake % 2 == 0 then wood else dark, M.WoodPlanks)
			end
		end
		for shield = -2, 2 do
			add("Cylinder", "Body", v3(depth * 0.62, 0.3, depth * 0.62), tilt((beam * 0.5 + 0.3) * side, depth * 0.72, shield * length * 0.125, 0, 0, 90), if shield % 2 == 0 then sail else rgb(222, 205, 165), M.Wood)
		end
	end
	for tip = -1, 1, 2 do
		add("Block", "Body", v3(0.7, depth * 1.5, 0.9), tilt(0, depth * 0.75, length * 0.5 * tip, 20 * tip, 0, 0), dark, M.Wood)
		add("Round", "Body", v3(0.95, 1.5, 1.7), at(0, depth * 1.55, length * (0.5 + 0.045) * tip), dark, M.Wood)
	end
	add("Wedge", "Body", v3(0.6, 0.8, 1.3), tilt(0, depth * 1.5, -length * 0.5 - 1.7, 0, 180, 0), dark, M.Wood)
	add("Cylinder", "Body", v3(0.6, length * 0.55, 0.6), at(0, length * 0.275, 0), dark, M.Wood)
	add("Cylinder", "Body", v3(0.4, beam * 1.25, 0.4), tilt(0, length * 0.5, 0, 0, 0, 90), dark, M.Wood)
	local width = beam * 1.15 / 5
	for stripe = -2, 2 do
		local billow = 0.9 - math.abs(stripe) * 0.35
		add("Block", "Body", v3(width, length * 0.32, 0.22), tilt(stripe * width, length * 0.33, -billow, 0, -6 * stripe, 0), if stripe % 2 == 0 then sail else rgb(236, 228, 208), M.Fabric)
	end
	return parts
end

-- Assembly --------------------------------------------------------------------

function Figures.spec(body: string, look: Look): Spec
	local parts, add = sheet()
	local make = BODIES[body] or BODIES.Raider
	local pivots, height = make(add, look)
	if look.Weapon and body == "Raider" then
		local color = look.Accent:Lerp(STEEL, 0.55)
		for _, part in Figures.weapon(look.Weapon, color) do
			part.Limb = "RightArm"
			-- The fist sits at (1.44, 2.12, 0); weapons point forward and a little up.
			part.Offset = CFrame.new(1.44, 2.12, -0.1) * CFrame.Angles(math.rad(-72), 0, 0) * part.Offset
			table.insert(parts, part)
		end
	end
	return { Parts = parts, Pivots = pivots, Height = height, Stance = body }
end

function Figures.part(spec: PartSpec, scale: number): BasePart
	local part: BasePart
	if spec.Shape == "Wedge" then
		part = Instance.new("WedgePart")
	else
		local block = Instance.new("Part")
		if spec.Shape == "Cylinder" then
			-- Specs stand along Y; the mesh keeps the part's own axes simple.
			local mesh = Instance.new("CylinderMesh")
			mesh.Parent = block
		elseif spec.Shape == "Round" then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = block
		end
		part = block
	end
	part.Size = spec.Size * scale
	part.Color = spec.Color
	part.Material = spec.Material
	part.Transparency = spec.Transparency or 0
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = spec.Size.Magnitude * scale > 2
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

function Figures.build(spec: Spec, scale: number, name: string): Figure
	local model = Instance.new("Model")
	model.Name = name
	local parts: { BasePart } = {}
	for index, piece in spec.Parts do
		local part = Figures.part(piece, scale)
		part.Name = piece.Limb
		part.Anchored = true
		part.Parent = model
		parts[index] = part
	end
	return { Model = model, Parts = parts, Spec = spec, Scale = scale }
end

-- World CFrames for a pose. `angles` turns limbs around their pivots.
function Figures.pose(figure: Figure, root: CFrame, angles: { [string]: CFrame }, out: { CFrame })
	local scale = figure.Scale
	local limbs: { [string]: CFrame } = {}
	local body = angles.Body
	for limb, pivot in figure.Spec.Pivots do
		local turn = angles[limb]
		local joint = CFrame.new(pivot * scale)
		local frame = if turn then joint * turn * joint:Inverse() else CFrame.identity
		if body and limb ~= "Body" then
			local waist = CFrame.new(figure.Spec.Pivots.Body * scale)
			-- Legs stay planted when the body leans.
			if not string.find(limb, "Leg") and not string.find(limb, "Front") and not string.find(limb, "Back") then
				frame = waist * body * waist:Inverse() * frame
			end
		end
		limbs[limb] = root * frame
	end
	for index, piece in figure.Spec.Parts do
		local offset = piece.Offset
		out[index] = (limbs[piece.Limb] or root) * (offset.Rotation + offset.Position * scale)
	end
end

function Figures.place(figure: Figure, root: CFrame, angles: { [string]: CFrame }?)
	local frames: { CFrame } = {}
	Figures.pose(figure, root, angles or {}, frames)
	for index, part in figure.Parts do
		part.CFrame = frames[index]
	end
end

return Figures
