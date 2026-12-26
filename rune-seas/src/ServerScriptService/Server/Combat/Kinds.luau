--!strict
-- How each kind of move works. Runes, weapons, monsters and bosses all use these.
-- Client/Fx.luau draws the same kinds from the same numbers.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Damage = require(script.Parent.Damage)
local Fighters = require(script.Parent.Fighters)
local Ground = require(script.Parent.Ground)
local Net = require(script.Parent.Parent.Net)
local Rng = require(ReplicatedStorage.Shared.Rng)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Fighters.Fighter
type Move = Types.Move
export type Cast = {
	Caster: Fighter,
	Move: Move,
	Origin: Vector3,
	Point: Vector3,
	Direction: Vector3, -- unit
	Power: number,
	Class: string,
	Id: string,
	Plain: boolean,
	-- Shared with the client so scattered strikes land where they are drawn.
	Seed: number,
}

local Kinds: any = {}

local UP = Vector3.new(0, 1, 0)

local function flat(vector: Vector3): Vector3
	local result = Vector3.new(vector.X, 0, vector.Z)
	return if result.Magnitude > 0.01 then result.Unit else Vector3.new(0, 0, -1)
end

local function strike(cast: Cast, targets: { Fighter }, center: Vector3, scale: number?)
	local move = cast.Move
	for _, target in targets do
		local shove: Vector3? = nil
		if move.Pull then
			local toward = center - Fighters.position(target)
			shove = flat(toward) * math.min(move.Pull, toward.Magnitude * 3)
		elseif move.Knock then
			shove = flat(Fighters.position(target) - center) * move.Knock + UP * move.Knock * 0.35
		end
		Damage.apply(cast.Caster, target, {
			Amount = cast.Power * move.Damage * (scale or 1),
			Class = cast.Class, Id = cast.Id, Plain = cast.Plain,
			Stun = move.Stun, Freeze = move.Freeze, Slow = move.Slow, Burn = move.Burn,
			Lifesteal = move.Lifesteal, Push = shove,
		})
	end
end

-- Moves with a wind-up are dropped when the caster dies during it.
local function after(cast: Cast, seconds: number, run: () -> ())
	if seconds <= 0 then
		run()
	else
		task.delay(seconds, function()
			if Fighters.alive(cast.Caster) then
				run()
			end
		end)
	end
end

local function clampPoint(cast: Cast): Vector3
	local offset = cast.Point - cast.Origin
	local reach = cast.Move.Range or 100
	return if offset.Magnitude > reach then cast.Origin + offset.Unit * reach else cast.Point
end

-- Projectiles. Count + Spread fires a fan; Interval fires them one after another.
local function fly(cast: Cast, direction: Vector3)
	local move = cast.Move
	local hit: { [Fighter]: boolean } = {}
	local position = cast.Origin
	local travelled = 0
	local step = 0.05
	local returning = false
	while travelled < move.Range do
		task.wait(step)
		if move.Homing and not returning then
			local best: Fighter? = nil
			local bestDistance = 45
			for _, target in Fighters.around(cast.Caster, position, 45) do
				local distance = (Fighters.position(target) - position).Magnitude
				if distance < bestDistance and not hit[target] then
					best, bestDistance = target, distance
				end
			end
			if best then
				direction = direction:Lerp((Fighters.position(best) - position).Unit, 0.35).Unit
			end
		end
		local nextPosition = position + direction * move.Speed * step
		travelled += move.Speed * step
		local fresh: { Fighter } = {}
		for _, target in Fighters.along(cast.Caster, position, nextPosition, move.Radius) do
			if not hit[target] then
				hit[target] = true
				table.insert(fresh, target)
			end
		end
		position = nextPosition
		if #fresh > 0 then
			if move.Burst then
				strike(cast, Fighters.around(cast.Caster, position, move.Burst), position)
				return
			end
			if move.Pierce then
				strike(cast, fresh, cast.Origin)
			else
				strike(cast, { fresh[1] }, cast.Origin)
				return
			end
		end
		if travelled >= move.Range and move.Return and not returning then
			returning = true
			travelled = 0
			table.clear(hit)
			direction = -direction
		end
	end
	if move.Burst then
		strike(cast, Fighters.around(cast.Caster, position, move.Burst), position)
	end
end

function Kinds.Bolt(cast: Cast)
	local move = cast.Move
	local count = move.Count or 1
	after(cast, move.Delay or 0, function()
		for index = 1, count do
			local turn = if count > 1 then (index - (count + 1) / 2) * (move.Spread or 0) else 0
			local direction = CFrame.Angles(0, math.rad(turn), 0) * cast.Direction
			task.delay((index - 1) * (move.Interval or 0), fly, cast, direction)
		end
	end)
end

function Kinds.Beam(cast: Cast)
	local move = cast.Move
	after(cast, move.Delay or 0, function()
		for tick = 0, (move.Ticks or 1) - 1 do
			task.delay(tick * (move.Interval or 0), function()
				if Fighters.alive(cast.Caster) then
					local from = Fighters.position(cast.Caster)
					strike(cast, Fighters.along(cast.Caster, from, from + cast.Direction * move.Range, move.Width / 2), from)
				end
			end)
		end
	end)
end

function Kinds.Nova(cast: Cast)
	local move = cast.Move
	for tick = 0, (move.Ticks or 1) - 1 do
		after(cast, (move.Delay or 0) + tick * (move.Interval or 0), function()
			local center = Fighters.position(cast.Caster)
			strike(cast, Fighters.around(cast.Caster, center, move.Radius), center)
		end)
	end
end

function Kinds.Strike(cast: Cast)
	local move = cast.Move
	local center = clampPoint(cast)
	for index, point in Rng.scatter(move.Count or 1, move.Scatter, center, cast.Seed) do
		after(cast, (move.Delay or 0) + (index - 1) * (move.Interval or 0), function()
			strike(cast, Fighters.around(cast.Caster, point, move.Radius), point)
		end)
	end
end

function Kinds.Field(cast: Cast)
	local move = cast.Move
	local center = clampPoint(cast)
	local ticks = math.floor(move.Duration / move.Interval)
	for tick = 0, ticks - 1 do
		after(cast, (move.Delay or 0) + tick * move.Interval, function()
			strike(cast, Fighters.around(cast.Caster, center, move.Radius), center)
			if move.HealAllies then
				if (Fighters.position(cast.Caster) - center).Magnitude <= move.Radius + 4 then
					Fighters.heal(cast.Caster, cast.Caster.MaxHealth * move.HealAllies)
				end
				for _, ally in Fighters.allies(cast.Caster, center, move.Radius) do
					Fighters.heal(ally, ally.MaxHealth * move.HealAllies)
				end
			end
		end)
	end
end

function Kinds.Chain(cast: Cast)
	local move = cast.Move
	local from = cast.Origin
	local hit: { [Fighter]: boolean } = {}
	local current: Fighter? = nil
	local bestScore = math.huge
	for _, target in Fighters.around(cast.Caster, from, move.Range) do
		local offset = Fighters.position(target) - from
		-- Prefer whoever is closest to the aim line.
		local score = offset.Magnitude * (2 - offset.Unit:Dot(cast.Direction))
		if score < bestScore then
			current, bestScore = target, score
		end
	end
	local path = { from }
	local jump = 0
	while current and jump < move.Jumps do
		local target = current :: Fighter
		hit[target] = true
		local spot = Fighters.position(target)
		table.insert(path, spot)
		task.delay(jump * 0.07, strike, cast, { target }, from, 0.88 ^ jump)
		jump += 1
		current = nil
		local nearest = move.JumpRange
		for _, other in Fighters.around(cast.Caster, spot, move.JumpRange) do
			local distance = (Fighters.position(other) - spot).Magnitude
			if not hit[other] and distance < nearest then
				current, nearest = other, distance
			end
		end
	end
	if #path > 1 then
		Net.near(cast.Origin, 400, "Fx", "Path", cast.Caster.Id, cast.Class, cast.Id, path)
	end
end

-- Moves the caster; players do it on their own client, monsters here.
local function carry(caster: Fighter, direction: Vector3, distance: number, seconds: number, height: number)
	if caster.Kind == "Player" then
		if caster.Player then
			Net.send(caster.Player, "Motion", if height > 0 then "Leap" else "Dash", direction, distance, seconds, height)
			caster.MotionUntil = os.clock() + seconds + 0.5
		end
	elseif not caster.Fixed then
		local steps = math.max(1, math.floor(seconds / 0.05))
		for _ = 1, steps do
			caster.Pos += direction * distance / steps
			task.wait(0.05)
		end
	end
end

function Kinds.Dash(cast: Cast)
	local move = cast.Move
	after(cast, move.Delay or 0, function()
		local caster = cast.Caster
		local direction = if caster.Kind == "Mob" then flat(cast.Point - Fighters.position(caster)) else flat(cast.Direction)
		local from = Fighters.position(caster)
		local hit: { [Fighter]: boolean } = {}
		task.spawn(carry, caster, direction, move.Distance, move.Time, 0)
		for step = 1, 4 do
			task.wait(move.Time / 4)
			local a = from + direction * move.Distance * (step - 1) / 4
			local b = from + direction * move.Distance * step / 4
			local fresh: { Fighter } = {}
			for _, target in Fighters.along(caster, a, b, move.Radius) do
				if not hit[target] then
					hit[target] = true
					table.insert(fresh, target)
				end
			end
			strike(cast, fresh, from)
		end
	end)
end

function Kinds.Leap(cast: Cast)
	local move = cast.Move
	local caster = cast.Caster
	local offset = Vector3.new(cast.Point.X - cast.Origin.X, 0, cast.Point.Z - cast.Origin.Z)
	local distance = math.min(move.Distance, math.max(8, offset.Magnitude))
	local direction = flat(offset)
	local from = Fighters.position(caster)
	task.spawn(carry, caster, direction, distance, move.Time, move.Height)
	after(cast, move.Time, function()
		local landing = from + direction * distance
		-- Trust the real position when it is near the expected one.
		local actual = Fighters.position(caster)
		if (actual - landing).Magnitude < 45 then
			landing = actual
		end
		strike(cast, Fighters.around(caster, landing, move.Radius), landing)
	end)
end

function Kinds.Blink(cast: Cast)
	local move = cast.Move
	local caster = cast.Caster
	local from = Fighters.position(caster)
	local wanted = math.min(move.Distance, (cast.Point - from).Magnitude)
	local to = Ground.clear(from, from + cast.Direction * wanted)
	if caster.Player then
		Net.send(caster.Player, "Motion", "Teleport", to)
		caster.MotionUntil = os.clock() + 1
	elseif not caster.Fixed then
		caster.Pos = Vector3.new(to.X, caster.Pos.Y, to.Z)
	end
	if move.Damage > 0 and move.Radius then
		task.delay(0.12, function()
			strike(cast, Fighters.around(caster, to, move.Radius :: number), to)
		end)
	end
end

function Kinds.Barrage(cast: Cast)
	local move = cast.Move
	for tick = 1, move.Ticks do
		after(cast, tick * move.Interval, function()
			local from = Fighters.position(cast.Caster)
			local last = tick == move.Ticks
			strike(
				if last then cast else (setmetatable({ Move = setmetatable({ Knock = false }, { __index = move }) }, { __index = cast }) :: any),
				Fighters.along(cast.Caster, from, from + flat(cast.Direction) * move.Range, move.Width / 2),
				from,
				if last then (move.Finish or 1) / move.Damage else 1
			)
		end)
	end
end

function Kinds.Orbit(cast: Cast)
	local move = cast.Move
	for tick = 1, math.floor(move.Duration / move.Interval) do
		after(cast, tick * move.Interval, function()
			local center = Fighters.position(cast.Caster)
			strike(cast, Fighters.around(cast.Caster, center, move.Radius), center)
		end)
	end
end

local BUFF_KEYS = { "Power", "Speed", "Guard", "Invulnerable", "Stealth", "Lifesteal", "Regen" }

function Kinds.Buff(cast: Cast)
	local move = cast.Move
	local caster = cast.Caster
	local values: { [string]: any } = {}
	for _, key in BUFF_KEYS do
		values[key] = move[key]
	end
	local receivers = { caster }
	if move.Allies then
		for _, ally in Fighters.allies(caster, Fighters.position(caster), move.Allies) do
			table.insert(receivers, ally)
		end
	end
	for _, fighter in receivers do
		Fighters.buff(fighter, "Move:" .. cast.Id, move.Duration, values)
		if move.Shield then
			fighter.Shield = math.max(fighter.Shield, fighter.MaxHealth * move.Shield)
			fighter.ShieldUntil = os.clock() + move.Duration
		end
		if move.Heal then
			for part = 1, 4 do
				task.delay((part - 1) * move.Duration / 8, Fighters.heal, fighter, fighter.MaxHealth * move.Heal / 4)
			end
		end
	end
	if move.Stealth and caster.Player then
		caster.Player:SetAttribute("Stealth", true)
	end
end

-- Forms, flight and gliding are switches: the same key turns them off again.
function Kinds.Form(cast: Cast)
	local caster = cast.Caster
	local player = caster.Player
	if not player then
		return
	end
	if caster.Form then
		Kinds.endForm(caster)
		return
	end
	local move = cast.Move
	caster.Form = { Shape = move.Shape, Until = os.clock() + move.Duration, Drain = move.Drain }
	Fighters.buff(caster, "Form", move.Duration, { Power = move.Power, Guard = move.Guard, Speed = move.Speed })
	player:SetAttribute("Form", move.Shape)
end

function Kinds.endForm(caster: Fighter)
	caster.Form = nil
	Fighters.unbuff(caster, "Form")
	if caster.Player then
		caster.Player:SetAttribute("Form", nil)
	end
end

local function travel(cast: Cast)
	local caster = cast.Caster
	local player = caster.Player
	if not player then
		return
	end
	if caster.Travel then
		Kinds.endTravel(caster)
		return
	end
	caster.Travel = { Kind = cast.Move.Kind, Speed = cast.Move.Speed, Drain = cast.Move.Drain }
	player:SetAttribute("TravelSpeed", cast.Move.Speed)
	player:SetAttribute("Travel", cast.Move.Kind)
end
Kinds.Flight = travel
Kinds.Glide = travel

function Kinds.endTravel(caster: Fighter)
	caster.Travel = nil
	caster.MotionUntil = os.clock() + 1
	if caster.Player then
		caster.Player:SetAttribute("Travel", nil)
	end
end

return Kinds
