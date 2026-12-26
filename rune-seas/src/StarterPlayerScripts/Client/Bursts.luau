--!strict
-- How each element looks: what an impact leaves behind and what a projectile is made of.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Figures = require(ReplicatedStorage.Shared.Figures)
local Rng = require(ReplicatedStorage.Shared.Rng)
local Spark = require(script.Parent.Spark)

export type Look = { Color: Color3, Accent: Color3, Element: string, Rune: string?, Prop: string? }
type Burst = (center: Vector3, radius: number, look: Look, rng: Rng.Rng) -> ()

local Bursts = {}

local M = Enum.Material
local rad = math.rad
local v3 = Vector3.new
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local function around(rng: Rng.Rng, reach: number): Vector3
	local angle = rng:Range(0, math.pi * 2)
	local distance = math.sqrt(rng:Next()) * reach
	return v3(math.cos(angle) * distance, 0, math.sin(angle) * distance)
end

export type RingOptions = { Thick: number?, Delay: number?, Count: number?, Tilt: CFrame?, Clear: number?, Hold: number?, Follow: (() -> Vector3?)?, Spin: number? }

-- A ring of short bars that runs outwards.
function Bursts.circle(center: Vector3, from: number, to: number, color: Color3, life: number, options: RingOptions?)
	local o: RingOptions = options or {}
	local count = o.Count or math.clamp(math.floor(to * 0.9), 10, 22)
	local thick = o.Thick or math.max(0.25, to * 0.035)
	local tilt = CFrame.new(center) * (o.Tilt or CFrame.identity)
	for index = 1, count do
		local angle = CFrame.Angles(0, index / count * math.pi * 2, 0)
		local later = CFrame.Angles(0, index / count * math.pi * 2 + (o.Spin or 0), 0)
		Spark.paint({
			Shape = "Block", Color = color, From = tilt * angle * CFrame.new(0, 0, -from), To = tilt * later * CFrame.new(0, 0, -to),
			Size = v3(math.pi * 2 * from / count * 1.1, thick, thick), Grow = v3(math.pi * 2 * to / count * 1.1, thick * 0.6, thick * 0.6),
			Life = life, Delay = o.Delay, Clear = o.Clear, Hold = o.Hold, Follow = o.Follow,
		})
	end
end

-- A soft disc on the ground.
function Bursts.disc(center: Vector3, radius: number, color: Color3, life: number, clear: number, delay: number?, hold: number?)
	Spark.paint({ Shape = "Pole", Color = color, From = CFrame.new(center + v3(0, 0.15, 0)), Size = v3(radius * 1.2, 0.2, radius * 1.2), Grow = v3(radius * 2, 0.2, radius * 2), Life = life, Clear = clear, Delay = delay, Hold = hold or 0.4 })
end

-- A jagged line between two points.
function Bursts.arc(from: Vector3, to: Vector3, color: Color3, thick: number, life: number, rng: Rng.Rng, delay: number?)
	local length = (to - from).Magnitude
	if length < 0.5 then
		return
	end
	local joints = math.clamp(math.floor(length / 7), 2, 8)
	local last = from
	for index = 1, joints do
		local point = from:Lerp(to, index / joints)
		if index < joints then
			local wild = math.min(length * 0.09, 4)
			point += v3(rng:Range(-wild, wild), rng:Range(-wild, wild), rng:Range(-wild, wild))
		end
		local gap = (point - last).Magnitude
		Spark.paint({ Shape = "Block", Color = color, From = CFrame.lookAt((last + point) / 2, point), Size = v3(thick, thick, gap + thick), Grow = v3(thick * 0.2, thick * 0.2, gap + thick), Life = life, Delay = delay, Hold = 0.2 })
		last = point
	end
end

-- A spike that shoots out of the ground.
local function spike(base: Vector3, lean: CFrame, height: number, width: number, color: Color3, life: number, delay: number?, material: Enum.Material?)
	local frame = CFrame.new(base) * lean
	Spark.paint({ Shape = "Block", Color = color, Material = material, From = frame * CFrame.Angles(0, rad(45), 0), To = frame * CFrame.new(0, height * 0.42, 0) * CFrame.Angles(0, rad(45), 0), Size = v3(width, 0.2, width), Grow = v3(width, height, width), Life = life, Delay = delay, Hold = 0.6, Ease = 0.18 })
	Spark.paint({ Shape = "Ball", Color = color, Material = material, From = frame, To = frame * CFrame.new(0, height * 0.92, 0), Size = v3(width, 0.2, width), Grow = v3(width * 0.9, height * 0.4, width * 0.9), Life = life, Delay = delay, Hold = 0.6, Ease = 0.18 })
end

local function drops(center: Vector3, radius: number, color: Color3, amount: number, size: number, rng: Rng.Rng, shape: string, material: Enum.Material?)
	for _ = 1, amount do
		local out = around(rng, radius)
		Spark.paint({
			Shape = shape, Color = color, Material = material, From = CFrame.new(center + out * 0.2) * CFrame.Angles(rng:Range(0, 3), rng:Range(0, 3), 0),
			To = CFrame.new(center + out * 1.1 + v3(0, radius * rng:Range(0.4, 1), 0)), Size = v3(size, size, size) * rng:Range(0.6, 1.3),
			Life = rng:Range(0.5, 0.8), Fall = radius * 0.9, Spin = CFrame.Angles(rng:Range(-5, 5), rng:Range(-5, 5), 0), Hold = 0.5,
		})
	end
end

local function pop(center: Vector3, radius: number, color: Color3, life: number, clear: number?)
	Spark.paint({ Shape = "Ball", Color = color, From = CFrame.new(center), Size = v3(1, 1, 1) * radius * 0.4, Grow = v3(2, 1.7, 2) * radius * 0.85, Life = life, Clear = clear or 0.35, Ease = 0.4 })
end

local ELEMENTS: { [string]: Burst } = {}

function ELEMENTS.fire(center, radius, look, rng)
	pop(center, radius, look.Color, 0.4)
	pop(center, radius * 0.6, look.Accent, 0.3, 0.1)
	for _ = 1, 7 do
		local out = around(rng, radius * 0.8)
		local size = radius * rng:Range(0.2, 0.42)
		Spark.paint({ Shape = "Ball", Color = look.Color:Lerp(look.Accent, rng:Next()), From = CFrame.new(center + out * 0.5), To = CFrame.new(center + out + v3(0, radius * rng:Range(0.5, 1.1), 0)), Size = v3(size, size, size), Grow = v3(size * 0.2, size * 0.6, size * 0.2), Life = rng:Range(0.45, 0.8), Clear = 0.1 })
	end
	Spark.puff("Fire", center, look.Color, 14, radius * 2.2, radius * 0.32)
	Spark.puff("Smoke", center, Color3.fromRGB(70, 60, 60), 6, radius, radius * 0.35)
end

function ELEMENTS.ice(center, radius, look, rng)
	for index = 1, 9 do
		local angle = CFrame.Angles(0, index / 9 * math.pi * 2 + rng:Range(-0.2, 0.2), 0)
		local reach = radius * rng:Range(0.3, 0.85)
		spike(center + angle * v3(0, 0, -reach), angle * CFrame.Angles(rad(-28 * reach / radius), 0, 0), radius * rng:Range(0.45, 0.8), radius * 0.12, look.Color:Lerp(look.Accent, rng:Next()), 1.1, nil, M.Glass)
	end
	spike(center, CFrame.identity, radius * 1.05, radius * 0.2, look.Accent, 1.1, nil, M.Glass)
	Bursts.disc(center, radius, look.Accent, 1.1, 0.55)
	Spark.puff("Glint", center, look.Accent, 16, radius * 2, radius * 0.08)
end

function ELEMENTS.lightning(center, radius, look, rng)
	local sky = center + v3(rng:Range(-8, 8), 62, rng:Range(-8, 8))
	Bursts.arc(sky, center, look.Accent, radius * 0.07, 0.28, rng)
	Bursts.arc(sky, center, look.Color, radius * 0.16, 0.34, rng)
	for index = 1, 5 do
		local angle = index / 5 * math.pi * 2 + rng:Range(-0.3, 0.3)
		Bursts.arc(center + v3(0, 0.6, 0), center + v3(math.cos(angle) * radius, 0.8, math.sin(angle) * radius), look.Color, radius * 0.035, 0.36, rng, 0.03)
	end
	pop(center, radius * 0.6, look.Accent, 0.22, 0.15)
	Spark.flash(center + v3(0, 4, 0), look.Color, radius * 3, 0.3)
	Spark.puff("Glint", center, look.Accent, 14, radius * 3, radius * 0.07)
end

function ELEMENTS.water(center, radius, look, rng)
	Spark.paint({ Shape = "Ball", Color = look.Color, Material = M.Glass, From = CFrame.new(center), Size = v3(radius, radius * 0.6, radius), Grow = v3(radius * 2, radius * 0.9, radius * 2), Life = 0.55, Clear = 0.35 })
	Spark.paint({ Shape = "Pole", Color = look.Accent, From = CFrame.new(center), To = CFrame.new(center + v3(0, radius * 0.7, 0)), Size = v3(radius * 0.8, 1, radius * 0.8), Grow = v3(radius * 0.4, radius * 1.6, radius * 0.4), Life = 0.5, Clear = 0.4 })
	drops(center, radius, look.Accent, 10, radius * 0.13, rng, "Ball", M.Glass)
	Bursts.circle(center + v3(0, 0.5, 0), radius * 0.3, radius, look.Accent, 0.6)
end

function ELEMENTS.wind(center, radius, look, rng)
	for index = 0, 3 do
		Bursts.circle(center + v3(0, 0.6 + index * radius * 0.28, 0), radius * 0.25, radius * (1 - index * 0.17), if index % 2 == 0 then look.Accent else look.Color, 0.6, { Delay = index * 0.04, Spin = 2.4, Clear = 0.25, Count = 12, Tilt = CFrame.Angles(rng:Range(-0.2, 0.2), 0, rng:Range(-0.2, 0.2)) })
	end
	Spark.puff("Smoke", center, WHITE, 8, radius * 2, radius * 0.25)
end

function ELEMENTS.stone(center, radius, look, rng)
	drops(center, radius, look.Color, 9, radius * 0.2, rng, "Block", M.Slate)
	for index = 1, 6 do
		local angle = CFrame.Angles(0, index / 6 * math.pi * 2, 0)
		spike(center + angle * v3(0, 0, -radius * 0.6), angle * CFrame.Angles(rad(-34), 0, 0), radius * 0.4, radius * 0.2, look.Accent, 0.9, nil, M.Slate)
	end
	Bursts.circle(center + v3(0, 0.4, 0), radius * 0.2, radius, look.Color, 0.45)
	Spark.puff("Smoke", center, look.Color, 9, radius * 1.6, radius * 0.3)
end

function ELEMENTS.nature(center, radius, look, rng)
	for index = 1, 6 do
		local angle = CFrame.Angles(0, index / 6 * math.pi * 2 + rng:Range(-0.3, 0.3), 0)
		spike(center + angle * v3(0, 0, -radius * rng:Range(0.4, 0.8)), angle * CFrame.Angles(rad(22), 0, rad(rng:Range(-20, 20))), radius * rng:Range(0.5, 0.8), radius * 0.1, look.Accent:Lerp(Color3.fromRGB(96, 74, 44), 0.35), 1, nil, M.Wood)
	end
	for index = 1, 12 do
		local angle = index / 12 * math.pi * 2
		local spot = v3(math.cos(angle), 0, math.sin(angle)) * radius
		Spark.paint({ Shape = "Ball", Color = look.Color, From = CFrame.new(center + spot * 0.2), To = CFrame.new(center + spot * 0.9 + v3(0, radius * rng:Range(0.3, 0.9), 0)), Size = v3(0.2, radius * 0.06, radius * 0.18), Spin = CFrame.Angles(4, 5, 2), Life = 0.9, Hold = 0.5 })
	end
	Bursts.disc(center, radius, look.Color, 0.7, 0.6)
end

function ELEMENTS.light(center, radius, look, _rng)
	Spark.paint({ Shape = "Pole", Color = look.Accent, From = CFrame.new(center + v3(0, 28, 0)), Size = v3(radius * 0.9, 56, radius * 0.9), Grow = v3(radius * 0.1, 56, radius * 0.1), Life = 0.6, Clear = 0.35 })
	Spark.paint({ Shape = "Pole", Color = WHITE, From = CFrame.new(center + v3(0, 28, 0)), Size = v3(radius * 0.4, 56, radius * 0.4), Grow = v3(0.1, 56, 0.1), Life = 0.5, Clear = 0.05 })
	for index = 1, 8 do
		local angle = CFrame.Angles(0, index / 8 * math.pi * 2, 0)
		Spark.paint({ Shape = "Block", Color = look.Color, From = CFrame.new(center + v3(0, 1, 0)) * angle * CFrame.new(0, 0, -radius * 0.3), To = CFrame.new(center + v3(0, 1, 0)) * angle * CFrame.new(0, 0, -radius * 0.75), Size = v3(radius * 0.06, 0.2, radius * 0.2), Grow = v3(0.1, 0.1, radius * 0.6), Life = 0.5 })
	end
	Bursts.disc(center, radius, look.Color, 0.6, 0.5)
	Spark.flash(center + v3(0, 5, 0), look.Accent, radius * 3, 0.5)
	Spark.puff("Glint", center, WHITE, 12, radius * 1.6, radius * 0.08)
end

function ELEMENTS.prism(center, radius, _look, _rng)
	local hues = { 0, 0.09, 0.15, 0.36, 0.55, 0.74 }
	for index, hue in hues do
		local color = Color3.fromHSV(hue, 0.55, 1)
		local angle = CFrame.Angles(0, index / #hues * math.pi * 2, 0)
		local foot = center + angle * v3(0, 0, -radius * 0.55)
		Spark.paint({ Shape = "Block", Color = color, From = CFrame.new(foot) * angle * CFrame.Angles(0, rad(45), 0), To = CFrame.new(foot + v3(0, radius * 0.6, 0)) * angle * CFrame.Angles(0, rad(45), 0), Size = v3(radius * 0.18, 0.5, radius * 0.18), Grow = v3(radius * 0.07, radius * 1.4, radius * 0.07), Life = 0.65, Delay = index * 0.025, Hold = 0.4 })
		Bursts.circle(center + v3(0, 0.4 + index * 0.25, 0), radius * 0.2, radius * (0.55 + index * 0.08), color, 0.5, { Delay = index * 0.03, Count = 10, Thick = 0.3 })
	end
	Spark.puff("Glint", center, WHITE, 14, radius * 2.4, radius * 0.08)
end

function ELEMENTS.shadow(center, radius, look, rng)
	Spark.paint({ Shape = "Ball", Color = look.Accent, Material = M.SmoothPlastic, From = CFrame.new(center), Size = v3(2, 2, 2) * radius * 0.85, Grow = v3(0.4, 0.4, 0.4), Life = 0.5, Clear = 0.35, Fade = 0, Ease = 1.6 })
	for index = 1, 8 do
		local out = around(rng, radius * 0.9)
		Spark.paint({ Shape = "Ball", Color = if index % 2 == 0 then look.Color else look.Accent, From = CFrame.new(center + out), To = CFrame.new(center + out * 0.7 + v3(0, radius * rng:Range(0.7, 1.4), 0)), Size = v3(radius * 0.2, radius * 0.2, radius * 0.2), Grow = v3(0.1, radius * 0.5, 0.1), Life = rng:Range(0.6, 1), Clear = 0.15 })
	end
	Bursts.circle(center + v3(0, 0.4, 0), radius, radius * 0.4, look.Color, 0.6)
	Spark.puff("Smoke", center, look.Accent, 12, radius * 1.4, radius * 0.4)
end

function ELEMENTS.venom(center, radius, look, rng)
	Bursts.disc(center, radius, look.Color, 1, 0.35, nil, 0.55)
	Bursts.disc(center + v3(0, 0.1, 0), radius * 0.6, look.Accent, 1, 0.5, nil, 0.55)
	for _ = 1, 10 do
		local out = around(rng, radius * 0.85)
		local size = radius * rng:Range(0.08, 0.24)
		Spark.paint({ Shape = "Ball", Color = look.Color:Lerp(WHITE, rng:Range(0, 0.35)), From = CFrame.new(center + out), To = CFrame.new(center + out + v3(0, radius * rng:Range(0.3, 0.9), 0)), Size = v3(0.2, 0.2, 0.2), Grow = v3(size, size, size), Life = rng:Range(0.5, 1), Clear = 0.15, Hold = 0.75, Delay = rng:Range(0, 0.2) })
	end
	Spark.puff("Smoke", center, look.Color, 7, radius, radius * 0.35)
end

function ELEMENTS.gold(center, radius, look, _rng)
	for index = 1, 6 do
		local angle = CFrame.new(center) * CFrame.Angles(0, index / 6 * math.pi * 2, 0)
		Spark.paint({ Shape = "Block", Color = look.Color, Material = M.Metal, From = angle * CFrame.new(0, -1, -radius * 0.8), To = angle * CFrame.new(0, radius * 0.35, -radius * 0.8), Size = v3(radius * 0.5, 0.4, 0.5), Grow = v3(radius * 0.5, radius * 0.75, 0.5), Life = 0.9, Hold = 0.6, Ease = 0.2 })
	end
	pop(center, radius * 0.6, look.Accent, 0.35, 0.3)
	Bursts.circle(center + v3(0, 0.4, 0), radius * 0.2, radius, look.Color, 0.5)
	Spark.puff("Glint", center, look.Color, 16, radius * 2, radius * 0.09)
end

function ELEMENTS.steel(center, radius, look, rng)
	for index = 1, 6 do
		local turn = CFrame.new(center + v3(0, radius * 0.25, 0)) * CFrame.Angles(rad(rng:Range(-50, 50)), rng:Range(0, math.pi * 2), 0)
		Spark.paint({ Shape = "Block", Color = if index % 3 == 0 then look.Accent else look.Color, From = turn, Size = v3(0.35, 0.14, radius * 0.3), Grow = v3(0.05, 0.05, radius * 2.1), Life = 0.34, Delay = index * 0.035, Ease = 0.3 })
	end
	Bursts.circle(center + v3(0, 0.4, 0), radius * 0.4, radius, look.Color, 0.35)
	Spark.puff("Glint", center, WHITE, 10, radius * 2.6, radius * 0.06)
end

function ELEMENTS.arcane(center, radius, look, _rng)
	Bursts.circle(center + v3(0, 0.3, 0), radius * 0.7, radius, look.Color, 0.9, { Spin = 1.6, Hold = 0.5 })
	Bursts.circle(center + v3(0, 0.5, 0), radius * 0.4, radius * 0.62, look.Accent, 0.9, { Spin = -2.2, Hold = 0.5 })
	if look.Rune then
		Spark.glyph(look.Rune, CFrame.new(center + v3(0, 0.7, 0)) * CFrame.Angles(rad(-90), 0, 0), radius * 0.8, look.Accent, 0.9)
	end
	pop(center, radius * 0.7, look.Color, 0.4, 0.45)
	Spark.puff("Glint", center, look.Accent, 14, radius * 1.8, radius * 0.09)
end

function ELEMENTS.sound(center, radius, look, rng)
	for index = 0, 3 do
		Bursts.circle(center + v3(0, 1.4, 0), radius * 0.1, radius, if index % 2 == 0 then look.Color else look.Accent, 0.5, { Delay = index * 0.08, Thick = 0.45, Tilt = CFrame.Angles(rad(rng:Range(-8, 8)), 0, rad(rng:Range(-8, 8))) })
	end
	Spark.puff("Glint", center, look.Color, 10, radius * 2, radius * 0.08)
end

function ELEMENTS.trick(center, radius, look, _rng)
	Spark.puff("Smoke", center, look.Color, 14, radius * 1.8, radius * 0.45)
	for index = 1, 7 do
		local angle = CFrame.Angles(0, index / 7 * math.pi * 2, 0)
		Spark.paint({ Shape = "Wedge", Color = if index % 2 == 0 then look.Accent else look.Color, From = CFrame.new(center + v3(0, 1.5, 0)) * angle, To = CFrame.new(center + v3(0, 1.5, 0)) * angle * CFrame.new(0, 0, -radius), Size = v3(0.2, radius * 0.09, radius * 0.34), Spin = CFrame.Angles(0, 0, 9), Life = 0.5, Hold = 0.5 })
	end
	pop(center, radius * 0.7, look.Color, 0.3, 0.5)
end

function ELEMENTS.beast(center, radius, look, rng)
	local turn = CFrame.new(center + v3(0, radius * 0.4, 0)) * CFrame.Angles(0, rng:Range(0, math.pi * 2), 0)
	for claw = -1, 1 do
		for piece = -2, 2 do
			local bend = turn * CFrame.new(claw * radius * 0.3 + math.abs(piece) * radius * 0.05, -piece * radius * 0.2, piece * radius * 0.26) * CFrame.Angles(rad(-38), 0, rad(10 * piece))
			Spark.paint({ Shape = "Block", Color = if claw == 0 then look.Accent else look.Color, From = bend, Size = v3(0.1, radius * 0.1, radius * 0.1), Grow = v3(0.2, radius * 0.12 * (1.4 - math.abs(piece) * 0.4), radius * 0.36), Life = 0.42, Delay = (piece + 2) * 0.03, Hold = 0.4, Ease = 0.25 })
		end
	end
	Bursts.circle(center + v3(0, 0.4, 0), radius * 0.3, radius, look.Color, 0.4)
	Spark.puff("Smoke", center, look.Color, 6, radius * 1.6, radius * 0.25)
end

function ELEMENTS.hunt(center, radius, look, rng)
	for _ = 1, 5 do
		local lean = CFrame.new(center + around(rng, radius * 0.8)) * CFrame.Angles(rad(rng:Range(-24, 24)), 0, rad(rng:Range(-24, 24)))
		Spark.paint({ Shape = "Pole", Color = look.Accent, Material = M.Wood, From = lean * CFrame.new(0, 24, 0), To = lean * CFrame.new(0, 2.2, 0), Size = v3(0.3, 5, 0.3), Life = 0.9, Hold = 0.7, Ease = 0.12 })
		Spark.paint({ Shape = "Block", Color = look.Color, From = lean * CFrame.new(0, 26, 0), To = lean * CFrame.new(0, 4.4, 0), Size = v3(0.9, 1.1, 0.12), Life = 0.9, Hold = 0.7, Ease = 0.12 })
	end
	Bursts.circle(center + v3(0, 0.3, 0), radius * 0.2, radius * 0.9, look.Color, 0.35)
	Spark.puff("Smoke", center, Color3.fromRGB(190, 175, 145), 5, radius, radius * 0.22)
end

function Bursts.burst(center: Vector3, radius: number, look: Look, seed: number?)
	if Spark.visible(center) then
		(ELEMENTS[look.Element] or ELEMENTS.steel)(center, radius, look, Rng.new(seed or math.random(1, 1e6)))
	end
end

-- Projectiles ----------------------------------------------------------------------------------

type Bit = { Shape: string, Color: Color3, Size: Vector3, Offset: CFrame, Clear: number?, Material: Enum.Material? }
export type Head = { Place: (frame: CFrame, now: number) -> (), Remove: () -> () }

local function crescent(look: Look, width: number): { Bit }
	local bits: { Bit } = {}
	for index = -3, 3 do
		local bend = CFrame.Angles(0, rad(index * 19), 0) * CFrame.new(0, 0, -width * 0.62)
		table.insert(bits, { Shape = "Block", Color = if math.abs(index) < 2 then look.Accent else look.Color, Size = v3(width * 0.27, 0.25, width * (0.3 - math.abs(index) * 0.07)), Offset = CFrame.new(0, 0, width * 0.45) * bend })
	end
	return bits
end

local HEADS: { [string]: (look: Look, r: number) -> ({ Bit }, number) } = {
	-- parts, spin in turns per second around the flight line
	fire = function(look, r)
		return { { Shape = "Ball", Color = look.Accent, Size = v3(r, r, r) * 1.1, Offset = CFrame.identity }, { Shape = "Ball", Color = look.Color, Size = v3(r * 1.8, r * 1.8, r * 2.8), Offset = CFrame.new(0, 0, r * 0.5), Clear = 0.45 } }, 0
	end,
	ice = function(look, r)
		return { { Shape = "Block", Color = look.Color, Material = M.Glass, Size = v3(r * 0.6, r * 0.6, r * 3), Offset = CFrame.Angles(0, 0, rad(45)) }, { Shape = "Block", Color = look.Accent, Size = v3(r * 0.3, r * 0.3, r * 3.8), Offset = CFrame.Angles(0, 0, rad(45)) } }, 0.6
	end,
	hunt = function(look, r)
		return { { Shape = "Pole", Color = look.Accent, Material = M.Wood, Size = v3(0.22, 4, 0.22), Offset = CFrame.Angles(rad(90), 0, 0) }, { Shape = "Ball", Color = look.Color, Size = v3(0.6, 0.6, 1.6), Offset = CFrame.new(0, 0, -2) }, { Shape = "Ball", Color = look.Color, Size = v3(r * 0.6, r * 0.6, r * 2.4), Offset = CFrame.new(0, 0, 0.6), Clear = 0.7 }, { Shape = "Block", Color = look.Color, Size = v3(0.7, 0.1, 0.9), Offset = CFrame.new(0, 0, 1.8) } }, 1.2
	end,
	water = function(look, r)
		return { { Shape = "Ball", Color = look.Color, Material = M.Glass, Size = v3(r * 2, r * 2, r * 2.6), Offset = CFrame.identity, Clear = 0.25 }, { Shape = "Ball", Color = look.Accent, Size = v3(r, r, r * 1.4), Offset = CFrame.new(0, 0, -r * 0.3), Clear = 0.1 } }, 0
	end,
	light = function(look, r)
		return { { Shape = "Ball", Color = WHITE, Size = v3(r * 0.6, r * 0.6, r * 4.4), Offset = CFrame.identity }, { Shape = "Ball", Color = look.Accent, Size = v3(r * 1.2, r * 1.2, r * 5.4), Offset = CFrame.identity, Clear = 0.5 } }, 0
	end,
	stone = function(look, r)
		return { { Shape = "Block", Color = look.Color, Material = M.Slate, Size = v3(r * 1.3, r * 1.2, r * 1.4), Offset = CFrame.Angles(0.5, 0.4, 0) }, { Shape = "Block", Color = look.Accent, Material = M.Slate, Size = v3(r, r * 1.3, r), Offset = CFrame.new(r * 0.3, r * 0.2, 0) * CFrame.Angles(1, 0.2, 0.5) } }, 1.5
	end,
	nature = function(look, r)
		return { { Shape = "Ball", Color = look.Color, Size = v3(r * 0.8, r * 0.8, r * 2), Offset = CFrame.identity }, { Shape = "Ball", Color = look.Accent, Size = v3(r * 1.8, 0.2, r), Offset = CFrame.new(0, 0, r * 0.7) }, { Shape = "Ball", Color = look.Accent, Size = v3(0.2, r * 1.8, r), Offset = CFrame.new(0, 0, r * 0.7) } }, 1.5
	end,
	gold = function(look, r)
		return { { Shape = "Pole", Color = look.Color, Material = M.Metal, Size = v3(r * 2.2, 0.5, r * 2.2), Offset = CFrame.identity }, { Shape = "Pole", Color = look.Accent, Size = v3(r * 1.2, 0.6, r * 1.2), Offset = CFrame.identity } }, 0
	end,
	arcane = function(look, r)
		return { { Shape = "Ball", Color = look.Accent, Size = v3(r, r, r) * 1.2, Offset = CFrame.identity }, { Shape = "Ball", Color = look.Color, Size = v3(r, r, r) * 2.2, Offset = CFrame.identity, Clear = 0.6 }, { Shape = "Block", Color = look.Accent, Size = v3(r * 3, 0.15, 0.3), Offset = CFrame.identity }, { Shape = "Block", Color = look.Accent, Size = v3(0.15, r * 3, 0.3), Offset = CFrame.identity } }, 1.6
	end,
	shadow = function(look, r)
		return { { Shape = "Ball", Color = look.Accent:Lerp(BLACK, 0.4), Material = M.SmoothPlastic, Size = v3(r, r, r) * 1.5, Offset = CFrame.identity }, { Shape = "Ball", Color = look.Color, Size = v3(r * 2.1, r * 2.1, r * 3), Offset = CFrame.new(0, 0, r * 0.4), Clear = 0.6 } }, 0
	end,
	venom = function(look, r)
		return { { Shape = "Ball", Color = look.Color, Size = v3(r, r, r) * 1.7, Offset = CFrame.identity, Clear = 0.1 }, { Shape = "Ball", Color = look.Accent, Size = v3(r, r, r) * 0.9, Offset = CFrame.new(r * 0.3, r * 0.5, r) }, { Shape = "Ball", Color = look.Color, Size = v3(r, r, r) * 0.7, Offset = CFrame.new(-r * 0.4, -r * 0.2, r * 1.6) } }, 1
	end,
	trick = function(look, r)
		return { { Shape = "Wedge", Color = look.Color, Size = v3(0.25, r * 0.7, r * 2.4), Offset = CFrame.new(0, 0, -r * 0.4) * CFrame.Angles(0, math.pi, 0) }, { Shape = "Block", Color = look.Accent, Size = v3(0.35, r, 0.3), Offset = CFrame.new(0, 0, r * 0.9) } }, 2.2
	end,
	lightning = function(look, r)
		return { { Shape = "Block", Color = look.Accent, Size = v3(r * 0.35, r * 0.35, r * 1.8), Offset = CFrame.new(0, 0, -r) * CFrame.Angles(0.4, 0.4, 0) }, { Shape = "Block", Color = look.Color, Size = v3(r * 0.4, r * 0.4, r * 1.8), Offset = CFrame.new(0, r * 0.2, r * 0.4) * CFrame.Angles(-0.5, -0.4, 0) }, { Shape = "Ball", Color = look.Color, Size = v3(r, r, r) * 1.6, Offset = CFrame.identity, Clear = 0.6 } }, 4
	end,
	wind = function(look, r) return crescent(look, r * 3), 0 end,
	steel = function(look, r) return crescent(look, r * 3), 0 end,
	beast = function(look, r) return crescent(look, r * 3), 0 end,
	sound = function(look, r)
		local bits: { Bit } = {}
		for index = 1, 10 do
			local spin = CFrame.Angles(0, 0, index / 10 * math.pi * 2)
			table.insert(bits, { Shape = "Block", Color = if index % 2 == 0 then look.Color else look.Accent, Size = v3(r * 1.1, 0.35, 0.5), Offset = spin * CFrame.new(0, r * 1.5, 0) })
		end
		return bits, 0.5
	end,
}
HEADS.prism = HEADS.light

-- Builds what flies: an elemental shape, or a weapon such as Thor's hammer.
function Bursts.head(look: Look, radius: number): Head
	local r = math.clamp(radius, 2, 16) * 0.42
	local bits: { Bit } = {}
	local spin = 0
	local tumble = false
	if look.Prop then
		local scale = math.clamp(radius / 3.4, 1, 4)
		for _, piece in Figures.weapon(look.Prop, look.Color, look.Accent) do
			table.insert(bits, {
				Shape = if piece.Shape == "Round" then "Ball" elseif piece.Shape == "Cylinder" then "Pole" else piece.Shape, Color = piece.Color, Material = if piece.Material == M.Metal then M.Neon else piece.Material,
				Size = piece.Size * scale, Offset = CFrame.Angles(rad(-90), 0, 0) * (piece.Offset.Rotation + piece.Offset.Position * scale),
			})
		end
		tumble = look.Prop ~= "Spear" and look.Prop ~= "Trident"
	else
		bits, spin = (HEADS[look.Element] or HEADS.steel)(look, r)
	end
	local parts: { BasePart } = {}
	for index, bit in bits do
		parts[index] = Spark.take(bit.Shape, bit.Color, bit.Size, bit.Clear, bit.Material)
	end
	return {
		Place = function(frame: CFrame, now: number)
			local turned = frame
			if tumble then
				turned = frame * CFrame.Angles(-now * 16, 0, 0)
			elseif spin > 0 then
				turned = frame * CFrame.Angles(0, 0, now * spin * math.pi * 2)
			end
			for index, part in parts do
				part.CFrame = turned * bits[index].Offset
			end
		end,
		Remove = function()
			for index, part in parts do
				Spark.give(bits[index].Shape, part)
			end
		end,
	}
end

-- A god's weapon falls out of the sky and stands there for a moment.
function Bursts.fall(prop: string, point: Vector3, radius: number, look: Look, delay: number)
	local scale = math.clamp(radius / 4.2, 2, 8)
	local down = CFrame.new(point) * CFrame.Angles(math.pi, 0.5, 0)
	local lift = if prop == "Hammer" then 3.3 else 5.2
	for _, piece in Figures.weapon(prop, look.Color, look.Accent) do
		local offset = piece.Offset.Rotation + (piece.Offset.Position - v3(0, lift, 0)) * scale
		local shape = if piece.Shape == "Round" then "Ball" elseif piece.Shape == "Cylinder" then "Pole" else piece.Shape
		Spark.paint({ Shape = shape, Color = piece.Color, Material = if piece.Material == M.Metal then M.Neon else piece.Material, From = CFrame.new(0, 85, 0) * down * offset, To = down * offset, Size = piece.Size * scale, Life = 0.24, Delay = math.max(0, delay - 0.22), Fade = 0, Ease = 1.6 })
		Spark.paint({ Shape = shape, Color = piece.Color, Material = if piece.Material == M.Metal then M.Neon else piece.Material, From = down * offset, Size = piece.Size * scale, Life = 0.9, Delay = delay, Hold = 0.55 })
	end
end

return Bursts
