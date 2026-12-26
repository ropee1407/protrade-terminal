--!strict
-- Everyone who can hit or be hit: players and monsters share one record so skills
-- never need to know which is which.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Configs.GameConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Signal = require(ReplicatedStorage.Shared.Signal)

export type Buff = { Until: number, Values: { [string]: any }, Tag: string }
export type Fighter = {
	Kind: string, -- "Player" or "Mob"
	Id: number, -- UserId, or a negative number for monsters
	Level: number,
	Size: number, -- body radius
	Pos: Vector3, -- monsters only; use Fighters.position()
	Health: number,
	MaxHealth: number,
	Shield: number,
	Energy: number,
	MaxEnergy: number,
	Bonus: { [string]: any },
	Buffs: { Buff },
	StunUntil: number,
	SlowUntil: number,
	SlowAmount: number,
	SafeUntil: number,
	Burns: { { Until: number, PerSecond: number, Source: Fighter } },
	Cooldowns: { [string]: number },
	LastHurt: number,
	Player: Player?,
	Humanoid: Humanoid?,
	Root: BasePart?,
	[string]: any,
}

local Fighters = {
	Players = {} :: { [Player]: Fighter },
	Mobs = {} :: { [number]: Fighter },
	-- (victim, killer?)
	Died = Signal.new(),
}

function Fighters.blank(kind: string, id: number): Fighter
	return {
		Kind = kind, Id = id, Level = 1, Size = 2, Pos = Vector3.zero,
		Health = 100, MaxHealth = 100, Shield = 0, Energy = 100, MaxEnergy = 100,
		Bonus = {}, Buffs = {}, StunUntil = 0, SlowUntil = 0, SlowAmount = 0, SafeUntil = 0,
		Burns = {}, Cooldowns = {}, LastHurt = -100,
	}
end

-- The middle of a fighter's body.
function Fighters.position(fighter: Fighter): Vector3
	if fighter.Kind == "Player" then
		local root = fighter.Root
		return if root then root.Position else fighter.Pos
	end
	return fighter.Pos + Vector3.new(0, fighter.Size * 1.2, 0)
end

function Fighters.alive(fighter: Fighter): boolean
	if fighter.Kind == "Player" then
		local humanoid = fighter.Humanoid
		return humanoid ~= nil and humanoid.Health > 0 and fighter.Root ~= nil and fighter.Root.Parent ~= nil
	end
	return fighter.Health > 0 and Fighters.Mobs[fighter.Id] == fighter
end

-- Passive bonus plus every running buff.
function Fighters.sum(fighter: Fighter, key: string): number
	local total = fighter.Bonus[key]
	local sum = if type(total) == "number" then total else 0
	local now = os.clock()
	for _, buff in fighter.Buffs do
		if buff.Until > now then
			local value = buff.Values[key]
			if type(value) == "number" then
				sum += value
			end
		end
	end
	return sum
end

function Fighters.has(fighter: Fighter, key: string): boolean
	if fighter.Bonus[key] then
		return true
	end
	local now = os.clock()
	for _, buff in fighter.Buffs do
		if buff.Until > now and buff.Values[key] then
			return true
		end
	end
	return false
end

-- A buff with the same tag replaces the old one.
function Fighters.buff(fighter: Fighter, tag: string, seconds: number, values: { [string]: any })
	Fighters.unbuff(fighter, tag)
	table.insert(fighter.Buffs, { Tag = tag, Until = os.clock() + seconds, Values = values })
end

function Fighters.unbuff(fighter: Fighter, tag: string)
	for index = #fighter.Buffs, 1, -1 do
		if fighter.Buffs[index].Tag == tag then
			table.remove(fighter.Buffs, index)
		end
	end
end

function Fighters.heal(fighter: Fighter, amount: number)
	if not Fighters.alive(fighter) then
		return
	end
	fighter.Health = math.min(fighter.MaxHealth, fighter.Health + amount)
	if fighter.Humanoid then
		fighter.Humanoid.Health = fighter.Health
	end
end

local function pvpReady(fighter: Fighter): boolean
	return fighter.Level >= Game.PvpMinLevel and fighter.PvP == true and not Land.inTown(Fighters.position(fighter))
end

-- May `source` hurt `target`?
function Fighters.hostile(source: Fighter, target: Fighter): boolean
	if source == target then
		return false
	end
	if source.Kind ~= target.Kind then
		return true
	end
	if source.Kind == "Mob" then
		return false
	end
	if source.Raid or target.Raid then
		return false
	end
	if source.Side == "Einherjar" and target.Side == "Einherjar" then
		return false
	end
	if source.Crew ~= nil and source.Crew ~= "" and source.Crew == target.Crew then
		return false
	end
	return pvpReady(source) and pvpReady(target)
end

local function each(source: Fighter, visit: (Fighter) -> ())
	for _, target in Fighters.Players do
		if Fighters.alive(target) and Fighters.hostile(source, target) then
			visit(target)
		end
	end
	if source.Kind == "Player" then
		for _, target in Fighters.Mobs do
			visit(target)
		end
	end
end

-- Enemies inside an upright cylinder.
function Fighters.around(source: Fighter, center: Vector3, radius: number): { Fighter }
	local found: { Fighter } = {}
	each(source, function(target)
		local offset = Fighters.position(target) - center
		if math.abs(offset.Y) <= radius + 12 + target.Size and offset.X * offset.X + offset.Z * offset.Z <= (radius + target.Size) ^ 2 then
			table.insert(found, target)
		end
	end)
	return found
end

-- Enemies within `width` of a segment.
function Fighters.along(source: Fighter, from: Vector3, to: Vector3, width: number): { Fighter }
	local found: { Fighter } = {}
	local line = to - from
	local length2 = math.max(line:Dot(line), 1e-6)
	each(source, function(target)
		local position = Fighters.position(target)
		local share = math.clamp((position - from):Dot(line) / length2, 0, 1)
		local gap = position - (from + line * share)
		if gap.Magnitude <= width + target.Size then
			table.insert(found, target)
		end
	end)
	return found
end

-- Players who fight on the caster's side.
function Fighters.allies(source: Fighter, center: Vector3, radius: number): { Fighter }
	local found: { Fighter } = {}
	if source.Kind ~= "Player" then
		return found
	end
	for _, other in Fighters.Players do
		if other ~= source and Fighters.alive(other) and not Fighters.hostile(source, other) and (Fighters.position(other) - center).Magnitude <= radius then
			table.insert(found, other)
		end
	end
	return found
end

-- Announces a death once, whichever path noticed it first.
function Fighters.fell(victim: Fighter, killer: Fighter?)
	if victim.Dead then
		return
	end
	victim.Dead = true
	victim.Health = 0
	Fighters.Died:Fire(victim, killer)
end

function Fighters.of(player: Player): Fighter?
	return Fighters.Players[player]
end

function Fighters.byId(id: number): Fighter?
	if id < 0 then
		return Fighters.Mobs[id]
	end
	local player = Players:GetPlayerByUserId(id)
	return if player then Fighters.Players[player] else nil
end

return Fighters
