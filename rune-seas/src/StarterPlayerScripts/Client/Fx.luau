--!strict
-- Draws every move, from the same numbers the server hits with (Combat/Kinds.luau).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Bodies = require(script.Parent.Bodies)
local Bursts = require(script.Parent.Bursts)
local Elements = require(script.Parent.Elements)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Link = require(script.Parent.Link)
local MobConfig = require(ReplicatedStorage.Configs.MobConfig)
local Motion = require(script.Parent.Motion)
local Poses = require(script.Parent.Poses)
local Races = require(ReplicatedStorage.Configs.RaceConfig)
local Rng = require(ReplicatedStorage.Shared.Rng)
local Runes = require(ReplicatedStorage.Configs.RuneConfig)
local Sounds = require(script.Parent.Sounds)
local Spark = require(script.Parent.Spark)
local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)

type Look = Bursts.Look
type Cast = {
	Id: number,
	Class: string,
	Weapon: string,
	Key: string,
	Move: Types.Move,
	Origin: Vector3,
	Point: Vector3,
	Direction: Vector3,
	Seed: number,
	Look: Look,
	Mob: boolean,
	-- Where the caster is right now; nil once they are gone.
	Where: () -> Vector3?,
}

local Fx = {}

local v3 = Vector3.new
local rad = math.rad
local WARN = Color3.fromRGB(255, 78, 66)

-- Weapons of the gods that show up in their moves.
local PROPS: { [string]: { [string]: string } } = {
	Thor = { Z = "Hammer", C = "Hammer" }, Odin = { Z = "Spear", V = "Spear" }, Tyr = { V = "Greatsword" }, Forseti = { Z = "Axe", X = "Axe" },
	Skadi = { V = "Trident" }, Surtr = { V = "Greatsword" }, Hel = { V = "Scythe" }, Ullr = {}, Freyr = { C = "Sword" },
}

local function characterOf(id: number): Model?
	local player = Players:GetPlayerByUserId(id)
	return if player then player.Character else nil
end

local function whereIs(id: number): () -> Vector3?
	return function()
		if id < 0 then
			local mob = Bodies.All[id]
			return if mob then Bodies.center(mob) else nil
		end
		local character = characterOf(id)
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		return if root then root.Position else nil
	end
end

local filter = RaycastParams.new()
filter.FilterType = Enum.RaycastFilterType.Exclude

-- The ground under a point, or the point itself when there is none close by.
local function ground(point: Vector3): Vector3
	local bodies: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(bodies, player.Character)
		end
	end
	filter.FilterDescendantsInstances = bodies
	local hit = workspace:Raycast(point + v3(0, 10, 0), v3(0, -60, 0), filter)
	return if hit then hit.Position else v3(point.X, math.max(point.Y - 3, 0.2), point.Z)
end

local function later(seconds: number, run: () -> ())
	if seconds <= 0 then
		run()
	else
		task.delay(seconds, run)
	end
end

local function reach(cast: Cast): Vector3
	local offset = cast.Point - cast.Origin
	local range = cast.Move.Range or 100
	return if offset.Magnitude > range then cast.Origin + offset.Unit * range else cast.Point
end

-- Red ground markings: everything a monster is about to hit is announced.
local function warnDisc(cast: Cast, center: Vector3, radius: number, delay: number)
	if delay < 0.15 then
		return
	end
	local color = if cast.Mob then WARN else cast.Look.Color
	Bursts.circle(center + v3(0, 0.35, 0), radius, radius, color, delay, { Hold = 0.9, Clear = if cast.Mob then 0.1 else 0.45, Thick = 0.4 })
	Spark.paint({ Shape = "Pole", Color = color, From = CFrame.new(center + v3(0, 0.25, 0)), Size = v3(0.5, 0.2, 0.5), Grow = v3(radius * 2, 0.2, radius * 2), Life = delay, Clear = if cast.Mob then 0.62 else 0.8, Fade = 0.55, Ease = 1 })
end

local function boom(cast: Cast, center: Vector3, radius: number)
	Bursts.burst(center, radius, cast.Look, cast.Seed + math.floor(center.X))
	Spark.shake(center, math.clamp(radius / 34, 0.15, 0.9))
	Sounds.at("Blast", center, math.clamp(1.5 - radius / 40, 0.6, 1.4))
end

-- Kinds ------------------------------------------------------------------------------------

local Kinds: { [string]: (cast: Cast) -> () } = {}

local function touching(cast: Cast, position: Vector3, radius: number, hit: { [any]: boolean }): boolean
	if cast.Mob then
		for _, player in Players:GetPlayers() do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root and not hit[player] and (root.Position - position).Magnitude < radius + 2 then
				hit[player] = true
				return true
			end
		end
		return false
	end
	for _, mob in Bodies.All do
		if not hit[mob] and (Bodies.center(mob) - position).Magnitude < radius + mob.Radius then
			hit[mob] = true
			return true
		end
	end
	return false
end

local function fly(cast: Cast, direction: Vector3)
	local move = cast.Move
	local position = cast.Where() or cast.Origin
	if not Spark.visible(position) then
		return
	end
	local head = Bursts.head(cast.Look, move.Radius)
	local travelled, last, nextTrail = 0, os.clock(), 0
	local returning = false
	local hit: { [any]: boolean } = {}
	Spark.each(function(now)
		local delta = math.min(now - last, 0.1)
		last = now
		if move.Homing then
			local best: Vector3? = nil
			local bestDistance = 45
			for _, mob in Bodies.All do
				local distance = (Bodies.center(mob) - position).Magnitude
				if distance < bestDistance and not cast.Mob then
					best, bestDistance = Bodies.center(mob), distance
				end
			end
			if best then
				direction = direction:Lerp((best - position).Unit, math.min(1, 7 * delta)).Unit
			end
		end
		position += direction * move.Speed * delta
		travelled += move.Speed * delta
		local struck = touching(cast, position, move.Radius, hit)
		if struck then
			Bursts.circle(position, 0.6, move.Radius * 0.9 + 2, cast.Look.Accent, 0.22, { Count = 8, Thick = 0.35, Tilt = CFrame.Angles(rad(70), now, 0) })
			Spark.puff("Glint", position, cast.Look.Accent, 6, 22, 0.5)
		end
		local over = travelled >= move.Range or (struck and not move.Pierce)
		if over and move.Return and not returning and travelled >= move.Range then
			returning, travelled, over = true, 0, false
			direction = -direction
			table.clear(hit)
		end
		if over then
			head.Remove()
			if move.Burst then
				boom(cast, position, move.Burst)
			end
			return false
		end
		head.Place(CFrame.lookAt(position, position + direction), now)
		if now > nextTrail then
			nextTrail = now + 0.035
			local size = math.clamp(move.Radius * 0.35, 0.5, 4)
			Spark.paint({ Shape = "Ball", Color = cast.Look.Color, From = CFrame.lookAt(position, position + direction), Size = v3(size, size, size * 2), Grow = v3(0.1, 0.1, size), Life = 0.28, Clear = 0.35 })
		end
		return true
	end)
end

function Kinds.Bolt(cast)
	local move = cast.Move
	local count = move.Count or 1
	later(move.Delay or 0, function()
		for index = 1, count do
			local turn = if count > 1 then (index - (count + 1) / 2) * (move.Spread or 0) else 0
			later((index - 1) * (move.Interval or 0), function()
				fly(cast, CFrame.Angles(0, rad(turn), 0) * cast.Direction)
			end)
		end
	end)
end

function Kinds.Beam(cast)
	local move = cast.Move
	local life = ((move.Ticks or 1) - 1) * (move.Interval or 0) + 0.3
	local along = CFrame.lookAt(Vector3.zero, cast.Direction)
	if cast.Mob and move.Delay then
		Spark.paint({ Shape = "Block", Color = WARN, From = CFrame.new(cast.Origin) * along * CFrame.new(0, -1, -move.Range / 2), Size = v3(move.Width, 0.3, move.Range), Life = move.Delay :: number, Clear = 0.65, Fade = 0.4 })
	end
	later(move.Delay or 0, function()
		local pole = along * CFrame.new(0, 0, -move.Range / 2) * CFrame.Angles(rad(90), 0, 0)
		local width = move.Width
		Spark.paint({ Shape = "Pole", Color = cast.Look.Color, From = pole, Size = v3(width * 0.3, move.Range, width * 0.3), Grow = v3(width, move.Range, width), Life = life, Clear = 0.5, Hold = 0.7, Ease = 0.2, Follow = cast.Where })
		Spark.paint({ Shape = "Pole", Color = cast.Look.Accent, From = pole, Size = v3(width * 0.1, move.Range, width * 0.1), Grow = v3(width * 0.45, move.Range, width * 0.45), Life = life, Hold = 0.75, Ease = 0.2, Follow = cast.Where })
		for ring = 1, 3 do
			Bursts.circle(cast.Direction * (4 + ring * 7), width * 0.5, width * 0.95, cast.Look.Accent, life, { Tilt = along * CFrame.Angles(rad(90), 0, 0), Follow = cast.Where, Count = 10, Thick = 0.4, Delay = ring * 0.03, Spin = 2 })
		end
		Spark.shake(cast.Origin, 0.3)
		Sounds.at("Beam", cast.Origin, 1)
	end)
end

function Kinds.Nova(cast)
	local move = cast.Move
	if cast.Mob then
		warnDisc(cast, ground(cast.Origin), move.Radius, move.Delay or 0)
	end
	for tick = 0, (move.Ticks or 1) - 1 do
		later((move.Delay or 0) + tick * (move.Interval or 0), function()
			local place = cast.Where()
			if place then
				local center = ground(place)
				boom(cast, center + v3(0, 0.5, 0), move.Radius * (0.75 + 0.25 * (tick + 1) / (move.Ticks or 1)))
				Bursts.circle(center + v3(0, 0.8, 0), 2, move.Radius, cast.Look.Accent, 0.45)
			end
		end)
	end
end

function Kinds.Strike(cast)
	local move = cast.Move
	for index, point in Rng.scatter(move.Count or 1, move.Scatter, reach(cast), cast.Seed) do
		local delay = (move.Delay or 0) + (index - 1) * (move.Interval or 0)
		local floor = ground(point)
		if cast.Mob or index == 1 then
			warnDisc(cast, floor, move.Radius, delay)
		end
		if cast.Look.Prop then
			Bursts.fall(cast.Look.Prop, floor, move.Radius, cast.Look, delay)
		end
		later(delay, function()
			boom(cast, floor + v3(0, 0.5, 0), move.Radius)
		end)
	end
end

function Kinds.Field(cast)
	local move = cast.Move
	local center = ground(reach(cast))
	local delay = move.Delay or 0
	if cast.Mob then
		warnDisc(cast, center, move.Radius, delay)
	end
	Bursts.circle(center + v3(0, 0.4, 0), move.Radius, move.Radius, cast.Look.Color, move.Duration, { Delay = delay, Hold = 0.9, Spin = move.Duration * 0.8 })
	Bursts.disc(center, move.Radius, cast.Look.Color, move.Duration, 0.78, delay, 0.9)
	local rng = Rng.new(cast.Seed)
	local small: Look = { Color = cast.Look.Color, Accent = cast.Look.Accent, Element = cast.Look.Element }
	for beat = 0, math.floor(move.Duration / 0.45) - 1 do
		later(delay + beat * 0.45, function()
			local angle = rng:Range(0, math.pi * 2)
			local spot = center + v3(math.cos(angle), 0, math.sin(angle)) * move.Radius * rng:Range(0.1, 0.7)
			Bursts.burst(spot + v3(0, 0.5, 0), move.Radius * 0.34, small, math.floor(rng:Range(1, 1e6)))
			if move.Pull then
				-- Streaks run to the middle.
				Bursts.circle(center + v3(0, 1.4, 0), move.Radius, 2, cast.Look.Accent, 0.45, { Spin = 1.4, Count = 12, Clear = 0.3 })
			end
		end)
	end
	Sounds.at("Cast", center, 0.8)
end

function Kinds.Chain(cast)
	-- The path itself arrives as its own message once the server knows the targets.
	Spark.puff("Glint", cast.Origin + cast.Direction * 2, cast.Look.Accent, 8, 20, 0.6)
end

local function streaks(cast: Cast, direction: Vector3, distance: number, seconds: number)
	local from = cast.Where() or cast.Origin
	for index = 0, 5 do
		local spot = from + direction * distance * index / 5
		local size = 1.8 + index * 0.25
		Spark.paint({ Shape = "Ball", Color = if index % 2 == 0 then cast.Look.Color else cast.Look.Accent, From = CFrame.lookAt(spot, spot + direction), Size = v3(size, size * 1.6, distance / 5), Grow = v3(0.2, 0.4, distance / 4), Life = 0.4, Delay = seconds * index / 5, Clear = 0.4 })
	end
end

function Kinds.Dash(cast)
	local move = cast.Move
	later(move.Delay or 0, function()
		local from = cast.Where() or cast.Origin
		local aim = if cast.Mob then cast.Point - from else cast.Direction
		local way = v3(aim.X, 0, aim.Z)
		way = if way.Magnitude > 0.05 then way.Unit else v3(0, 0, -1)
		streaks(cast, way, move.Distance, move.Time)
		Sounds.at("Rush", from, 1)
		later(move.Time, function()
			local place = cast.Where()
			if place then
				Bursts.burst(place, move.Radius * 0.9, cast.Look, cast.Seed)
			end
		end)
	end)
	if cast.Mob and move.Delay then
		local from = cast.Origin
		local way = v3(cast.Point.X - from.X, 0, cast.Point.Z - from.Z)
		if way.Magnitude > 1 then
			local floor = ground(from)
			Spark.paint({ Shape = "Block", Color = WARN, From = CFrame.lookAt(floor, floor + way) * CFrame.new(0, 0.3, -move.Distance / 2), Size = v3(move.Radius * 2, 0.25, move.Distance), Life = move.Delay + move.Time * 0.5, Clear = 0.65, Fade = 0.5 })
		end
	end
end

function Kinds.Leap(cast)
	local move = cast.Move
	Spark.puff("Smoke", cast.Origin - v3(0, 2, 0), cast.Look.Color, 8, 18, 2)
	Sounds.at("Rush", cast.Origin, 0.8)
	later(move.Time, function()
		local place = cast.Where()
		if place then
			local floor = ground(place)
			if cast.Look.Prop then
				Bursts.fall(cast.Look.Prop, floor, move.Radius * 0.7, cast.Look, 0)
			end
			boom(cast, floor + v3(0, 0.5, 0), move.Radius)
		end
	end)
end

local function vanish(from: Vector3, to: Vector3, look: Look)
	for _, spot in { from, to } do
		Spark.puff("Smoke", spot, look.Accent, 9, 16, 1.8)
		Bursts.circle(spot, 3.4, 0.4, look.Color, 0.3, { Tilt = CFrame.Angles(rad(90), 0, 0), Count = 10 })
	end
	Bursts.arc(from, to, look.Color, 0.3, 0.3, Rng.new(math.random(1, 1e6)))
	Sounds.at("Blink", to, 1)
end

function Kinds.Blink(cast)
	local wanted = math.min(cast.Move.Distance, (cast.Point - cast.Origin).Magnitude)
	local to = cast.Origin + cast.Direction * wanted
	vanish(cast.Origin, to, cast.Look)
	if cast.Move.Damage > 0 then
		later(0.12, function()
			boom(cast, cast.Where() or to, cast.Move.Radius)
		end)
	end
end

function Kinds.Barrage(cast)
	local move = cast.Move
	local rng = Rng.new(cast.Seed)
	local way = v3(cast.Direction.X, 0, cast.Direction.Z)
	way = if way.Magnitude > 0.05 then way.Unit else v3(0, 0, -1)
	for tick = 1, move.Ticks do
		later(tick * move.Interval, function()
			local from = cast.Where()
			if not from then
				return
			end
			local frame = CFrame.lookAt(from, from + way) * CFrame.new(rng:Range(-0.35, 0.35) * move.Width, rng:Range(-1.4, 2.4), -2)
			local color = if tick % 2 == 0 then cast.Look.Color else cast.Look.Accent
			Spark.paint({ Shape = "Ball", Color = color, From = frame, To = frame * CFrame.new(0, 0, -move.Range * 0.8), Size = v3(1.4, 1.4, 2.4), Grow = v3(2.4, 2.4, 5), Life = 0.16, Clear = 0.15 })
			if tick == move.Ticks then
				boom(cast, from + way * move.Range * 0.7, move.Width * 0.7)
			end
		end)
	end
	Sounds.at("Rush", cast.Origin, 1.3)
end

function Kinds.Orbit(cast)
	local move = cast.Move
	local count = move.Count or 4
	local heads: { Bursts.Head } = {}
	for index = 1, count do
		heads[index] = Bursts.head(cast.Look, 6)
	end
	local start = os.clock()
	Spark.each(function(now)
		local place = cast.Where()
		local age = now - start
		if not place or age > move.Duration then
			for _, head in heads do
				head.Remove()
			end
			return false
		end
		local grow = math.min(1, age * 3)
		for index, head in heads do
			local angle = age * 5 + index / count * math.pi * 2
			local spot = place + v3(math.cos(angle), 0.1 + math.sin(age * 3 + index) * 0.1, math.sin(angle)) * move.Radius * 0.75 * grow
			head.Place(CFrame.lookAt(spot, spot + v3(-math.sin(angle), 0, math.cos(angle))), now)
		end
		return true
	end)
end

local function bless(cast: Cast)
	for ring = 0, 2 do
		Bursts.circle(v3(0, -2.6 + ring * 2.4, 0), 1.5, 4.4, if ring == 1 then cast.Look.Accent else cast.Look.Color, 0.7, { Delay = ring * 0.1, Follow = cast.Where, Count = 12, Spin = 1.6 })
	end
	Spark.paint({ Shape = "Pole", Color = cast.Look.Color, From = CFrame.new(0, 4, 0), Size = v3(7, 14, 7), Grow = v3(1, 18, 1), Life = 0.7, Clear = 0.55, Follow = cast.Where })
	Spark.puff("Glint", cast.Origin, cast.Look.Accent, 18, 16, 0.7)
	Sounds.at("Cast", cast.Origin, 1.2)
end

function Kinds.Buff(cast)
	bless(cast)
end

function Kinds.Form(cast)
	bless(cast)
	Bursts.burst(ground(cast.Origin), 14, cast.Look, cast.Seed)
	Spark.shake(cast.Origin, 0.5)
end

function Kinds.Flight(cast)
	Bursts.circle(cast.Origin - v3(0, 2.4, 0), 1, 7, cast.Look.Accent, 0.4)
	Spark.puff("Smoke", cast.Origin - v3(0, 2.4, 0), cast.Look.Accent, 8, 18, 1.8)
end
Kinds.Glide = Kinds.Flight

-- Messages -------------------------------------------------------------------------------------

local PLAIN: Types.Move = { Kind = "Bolt", Cooldown = 0, Energy = 0, Damage = 1, Mastery = 0, Speed = 85, Range = 95, Radius = 3.5 }

local function lookOf(class: string, id: string, key: string): Look?
	if class == "Rune" then
		local rune = Runes.Runes[id]
		if not rune then
			return nil
		end
		return { Color = rune.Color, Accent = rune.Accent, Element = rune.Element, Rune = id, Prop = (PROPS[id] or {})[key] }
	elseif class == "Mob" then
		local def = MobConfig.Mobs[id]
		local element = Elements.of(def and def.Element or "")
		return { Color = element.Color, Accent = element.Accent, Element = if def and def.Element then def.Element else "steel" }
	end
	local weapon = ((Weapons :: any)[class] or {})[id] :: Types.Weapon?
	if not weapon then
		return nil
	end
	local thrown = class == "Ranged" and (weapon.Look == "ThrowAxe" or weapon.Look == "Spear")
	return { Color = weapon.Color, Accent = weapon.Color:Lerp(Color3.new(1, 1, 1), 0.5), Element = weapon.Element, Prop = if thrown then weapon.Look else nil }
end

local function onMove(id: number, class: string, weapon: string, key: any, origin: Vector3, point: Vector3, direction: Vector3, seed: number, awakened: boolean)
	local look = lookOf(class, weapon, tostring(key))
	local move: Types.Move? = nil
	if class == "Mob" then
		local moves = MobConfig.Mobs[weapon] and MobConfig.Mobs[weapon].Moves
		move = if key == 0 then PLAIN else moves and moves[key]
		local mob = Bodies.All[id]
		if mob and look then
			local element = Elements.of(mob.Element)
			look.Color, look.Accent = element.Color, element.Accent
			look.Element = if mob.Element ~= "" then mob.Element else "steel"
		end
	else
		local moves = Formula.moves(class, weapon)
		move = moves and moves[key]
		if move and awakened then
			move = Formula.awaken(move)
		end
	end
	if not move or not look or not Kinds[move.Kind] then
		return
	end
	local cast: Cast = {
		Id = id, Class = class, Weapon = weapon, Key = tostring(key), Move = move, Origin = origin, Point = point, Direction = direction,
		Seed = seed, Look = look, Mob = class == "Mob", Where = whereIs(id),
	}
	if class == "Rune" then
		-- The god's rune lights up over the caster; bigger for the great moves.
		local great = key == "V" or awakened
		local lift = if great then 9 else 5.5
		Spark.glyph(weapon, CFrame.lookAt(v3(0, lift, 0), v3(0, lift, 0) - direction * v3(1, 0, 1) - v3(0, 0, 0.001)), if great then 8 else 3.2, look.Accent, if great then 1.1 else 0.6, 0, cast.Where)
	end
	if id > 0 then
		local held = if move.Kind == "Barrage" then move.Ticks * move.Interval elseif move.Kind == "Leap" then move.Time + 0.2 else nil
		Poses.kind(characterOf(id), move.Kind, held)
	end
	Kinds[move.Kind](cast)
end

local function onSwing(id: number, class: string, weapon: string, combo: number)
	local look = lookOf(class, weapon, "M1")
	local character = characterOf(id)
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not look or not root then
		return
	end
	local info = ((Weapons :: any)[class])[weapon] :: Types.Weapon
	Poses.swing(character, class, info.Look, combo)
	local frame = root.CFrame
	if class == "Blade" or info.Look == "Claw" then
		local tilt = if combo == 1 then 38 elseif combo == 2 then -8 elseif combo == 3 then -42 else 88
		local from = if combo % 2 == 1 then 1 else -1
		for piece = -4, 4 do
			local bend = frame * CFrame.Angles(0, 0, rad(tilt)) * CFrame.Angles(0, rad(piece * 15 * from), 0) * CFrame.new(0, 0, -6.6)
			Spark.paint({ Shape = "Block", Color = if math.abs(piece) < 2 then look.Accent else look.Color, From = bend, Size = v3(1.9, 0.12, 0.3), Grow = v3(1.9, 0.05, 1.7 - math.abs(piece) * 0.3), Life = 0.2, Delay = 0.05 + (piece + 4) * 0.012, Clear = 0.15 })
		end
	else
		local out = frame * CFrame.new(if combo % 2 == 1 then 0.8 else -0.8, 0.8, -2)
		Spark.paint({ Shape = "Ball", Color = look.Accent, From = out, To = out * CFrame.new(0, 0, -4), Size = v3(0.8, 0.8, 1), Grow = v3(2, 2, 3), Life = 0.18, Delay = 0.06, Clear = 0.3 })
		if combo == 4 then
			Bursts.circle((frame * CFrame.new(0, -1.5, -5)).Position, 1, 6, look.Color, 0.3)
		end
	end
	Sounds.at("Swing", root.Position, 0.9 + combo * 0.06)
end

local function onShot(id: number, class: string, weapon: string, origin: Vector3, direction: Vector3)
	local look = lookOf(class, weapon, "M1")
	if not look then
		return
	end
	local info = Weapons.Ranged[weapon]
	look.Prop = if class == "Ranged" then look.Prop else nil
	Poses.swing(characterOf(id), class, if info then info.Look else "", 1)
	fly({
		Id = id, Class = class, Weapon = weapon, Key = "M1", Origin = origin, Point = origin + direction, Direction = direction, Seed = 1, Look = look, Mob = false, Where = whereIs(id),
		Move = { Kind = "Bolt", Cooldown = 0, Energy = 0, Damage = 1, Mastery = 0, Speed = if info then info.Speed else 170, Range = if info then info.Range else 110, Radius = 3.5 },
	}, direction)
	Sounds.at(if class == "Ranged" then "Bow" else "Cast", origin, 1.3)
end

local HANDLERS: { [string]: (...any) -> () } = {
	Move = onMove,
	Swing = onSwing,
	Shot = onShot,
	Path = function(_id: number, class: string, weapon: string, points: { Vector3 })
		local look = lookOf(class, weapon, "")
		if look then
			for index = 2, #points do
				local rng = Rng.new(index * 77)
				Bursts.arc(points[index - 1], points[index], look.Accent, 0.5, 0.35, rng, (index - 2) * 0.07)
				Bursts.arc(points[index - 1], points[index], look.Color, 0.9, 0.45, rng, (index - 2) * 0.07)
				task.delay((index - 2) * 0.07, Bursts.circle, points[index], 0.8, 5, look.Color, 0.3, nil)
			end
			Sounds.at("Blast", points[2], 1.4)
		end
	end,
	Step = function(_id: number, from: Vector3, to: Vector3)
		vanish(from, to, { Color = Color3.fromRGB(150, 160, 210), Accent = Color3.fromRGB(60, 62, 90), Element = "shadow" })
	end,
	Race = function(id: number, race: string, seconds: number)
		local info = Races.Races[race]
		local where = whereIs(id)
		local place = where()
		if info and place then
			local cast: any = { Origin = place, Where = where, Look = { Color = info.Color, Accent = info.Color:Lerp(Color3.new(1, 1, 1), 0.5), Element = "light" } }
			bless(cast)
			Poses.kind(characterOf(id), "Buff")
			if seconds > 20 then
				Bursts.burst(place, 16, cast.Look)
				Spark.shake(place, 0.7)
			end
		end
	end,
	Carve = function(id: number, rune: string)
		local info = Runes.Runes[rune]
		local where = whereIs(id)
		local place = where()
		if info and place then
			local look: Look = { Color = info.Color, Accent = info.Accent, Element = info.Element, Rune = rune }
			Bursts.burst(ground(place), 13, look)
			Spark.glyph(rune, CFrame.new(0, 10, 0), 10, info.Color, 2.4, 0.1, where)
			Spark.flash(place, info.Color, 50, 1.2)
			Poses.kind(characterOf(id), "Form")
			Sounds.at("Carve", place, 1)
		end
	end,
	Wreck = function(position: Vector3)
		Bursts.burst(position, 20, { Color = Color3.fromRGB(110, 75, 48), Accent = Color3.fromRGB(70, 50, 35), Element = "stone" })
		Bursts.burst(position, 16, { Color = Color3.fromRGB(120, 180, 220), Accent = Color3.fromRGB(230, 245, 255), Element = "water" })
		Sounds.at("Blast", position, 0.7)
	end,
}

function Fx.start()
	Link.on("Fx", function(kind: string, ...: any)
		local handler = HANDLERS[kind]
		if handler then
			handler(...)
		end
	end)
	-- The local player's own dashes and air jumps, without waiting for the server.
	Motion.Moved:Connect(function(kind: string, from: Vector3, way: Vector3)
		if kind == "Dash" then
			for index = 0, 3 do
				local spot = from + way.Unit * index * 6
				Spark.paint({ Shape = "Ball", Color = Color3.fromRGB(225, 232, 245), From = CFrame.lookAt(spot, spot + way), Size = v3(1.6, 3.6, 3), Grow = v3(0.2, 0.4, 7), Life = 0.3, Delay = index * 0.04, Clear = 0.6 })
			end
			Sounds.at("Rush", from, 1.5)
		elseif kind == "Leap" then
			Bursts.circle(from, 0.8, 4.4, Color3.fromRGB(225, 235, 250), 0.32, { Clear = 0.3, Count = 10 })
			Sounds.at("Rush", from, 1.8)
		end
	end)
end

return Fx
