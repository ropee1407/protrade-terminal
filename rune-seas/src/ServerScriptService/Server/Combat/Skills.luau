--!strict
-- Turns "player pressed X with the rune in hand" into a move, after every check.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Damage = require(script.Parent.Damage)
local Fighters = require(script.Parent.Fighters)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Kinds = require(script.Parent.Kinds)
local Net = require(script.Parent.Parent.Net)
local Profiles = require(script.Parent.Parent.Profiles)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)

type Fighter = Fighters.Fighter
type Move = Types.Move
type Profile = Types.Profile

local Skills = {
	-- (player, class, id, key) after a move really happened
	Used = Signal.new(),
}

local VIEW = 420
-- Moves that only make sense while touching the ground or air normally.
local TOGGLES = { Flight = true, Glide = true, Form = true }

function Skills.weapon(profile: Profile, slot: number): (string, string)
	local class = Weapons.Slots[slot]
	if class == "Rune" then
		return class, profile.Rune
	end
	return class, profile.Equip[class] or ""
end

-- Pulls the aim into range and gives back origin, point and direction.
local function aimAt(fighter: Fighter, aim: Vector3): (Vector3, Vector3, Vector3)
	local origin = Fighters.position(fighter)
	local offset = aim - origin
	if offset.Magnitude < 0.5 then
		local look = if fighter.Root then fighter.Root.CFrame.LookVector else Vector3.new(0, 0, -1)
		offset = look * 20
	elseif offset.Magnitude > Game.MaxAim then
		offset = offset.Unit * Game.MaxAim
	end
	return origin, origin + offset, offset.Unit
end

local function basic(player: Player, fighter: Fighter, profile: Profile, class: string, id: string, aim: Vector3)
	local now = os.clock()
	if now < (fighter.NextBasic or 0) then
		return
	end
	local origin, point, direction = aimAt(fighter, aim)
	local power = Formula.power(profile, class, id, fighter.Bonus) * (1 + Fighters.sum(fighter, "Power") - (fighter.Bonus.Power or 0))
	if class == "Style" or class == "Blade" then
		local combo = if now - (fighter.LastBasic or 0) > 1.4 then 1 else (fighter.Combo or 0) % Game.ComboSteps + 1
		fighter.Combo = combo
		fighter.LastBasic = now
		-- A little slack for network jitter.
		fighter.NextBasic = now + (if combo == Game.ComboSteps then Game.ComboPause else Game.ComboInterval) * 0.85
		Net.near(origin, VIEW, "Fx", "Swing", fighter.Id, class, id, combo)
		local ahead = Vector3.new(direction.X, 0, direction.Z)
		ahead = if ahead.Magnitude > 0.05 then ahead.Unit else (fighter.Root :: BasePart).CFrame.LookVector
		local reach = Game.MeleeReach * (if fighter.Form then 1.4 else 1)
		for _, target in Fighters.along(fighter, origin, origin + ahead * reach, 4.5) do
			Damage.apply(fighter, target, {
				Amount = power * (if combo == Game.ComboSteps then 1.45 else 1),
				Class = class, Id = id, Plain = true,
				Stun = if target.Kind == "Mob" then 0.25 else 0.35,
				Push = if combo == Game.ComboSteps then ahead * 38 + Vector3.new(0, 12, 0) else nil,
			})
		end
	else
		local weapon = Weapons.Ranged[id]
		local rate = if weapon then weapon.Rate else 0.42
		fighter.NextBasic = now + rate * 0.85
		fighter.LastBasic = now
		local shot: Move = {
			Kind = "Bolt", Cooldown = 0, Energy = 0, Mastery = 0,
			Damage = if weapon then 1.15 else 0.85,
			Speed = if weapon then weapon.Speed else 170,
			Range = if weapon then weapon.Range else 110,
			Radius = 3.5,
		}
		Net.near(origin, VIEW, "Fx", "Shot", fighter.Id, class, id, origin, direction)
		Kinds.Bolt({
			Caster = fighter, Move = shot, Origin = origin, Point = point, Direction = direction,
			Power = power, Class = class, Id = id, Plain = class ~= "Rune", Seed = 1,
		})
	end
	Skills.Used:Fire(player, class, id, "M1")
end

-- The move a player would perform, awakened when they paid for it.
function Skills.move(profile: Profile, class: string, id: string, key: string): Move?
	local moves = Formula.moves(class, id)
	local move = moves and moves[key]
	if move and class == "Rune" then
		local awakened = profile.Awakened[id]
		if awakened and awakened[key] then
			return Formula.awaken(move)
		end
	end
	return move
end

function Skills.use(player: Player, slot: any, key: any, aim: Vector3): (boolean, string?)
	local fighter = Fighters.of(player)
	local profile = Profiles.get(player)
	if not fighter or not profile or not Fighters.alive(fighter) or not fighter.Root then
		return false, nil
	end
	local class, id = Skills.weapon(profile, slot)
	if not class or id == "" then
		return false, nil
	end
	local now = os.clock()
	if fighter.StunUntil > now then
		return false, nil
	end
	if key == "M1" then
		basic(player, fighter, profile, class, id, aim)
		return true, nil
	end
	local move = Skills.move(profile, class, id, key)
	if not move then
		return false, nil
	end
	if Formula.mastery(profile, class, id) < move.Mastery then
		return false, "NeedMastery"
	end

	-- Switching a toggle off is always free.
	local turningOff = (move.Kind == "Form" and fighter.Form ~= nil) or (TOGGLES[move.Kind] and move.Kind ~= "Form" and fighter.Travel ~= nil)
	local slotKey = class .. ":" .. id .. ":" .. key
	if not turningOff then
		if (fighter.Cooldowns[slotKey] or 0) > now then
			return false, "Cooldown"
		end
		local cost = Formula.energyCost(move, profile.Level)
		if fighter.Energy < cost then
			return false, "NoEnergy"
		end
		fighter.Energy -= cost
		if class == "Rune" and move.Damage > 0 and fighter.Stealthed then
			Fighters.unbuff(fighter, "Move:" .. id)
		end
	end
	local shorter = math.clamp(Fighters.sum(fighter, "Cooldown"), 0, 0.4)
	local cooldown = move.Cooldown * (1 - shorter)
	fighter.Cooldowns[slotKey] = now + cooldown * 0.97

	local origin, point, direction = aimAt(fighter, aim)
	local seed = math.random(1, 1e6)
	local power = Formula.power(profile, class, id, fighter.Bonus) * (1 + Fighters.sum(fighter, "Power") - (fighter.Bonus.Power or 0))
	Net.near(origin, VIEW, "Fx", "Move", fighter.Id, class, id, key, origin, point, direction, seed, move.Awakened == true)
	Net.send(player, "Fx", "Cooldown", slotKey, cooldown)
	Kinds[move.Kind]({
		Caster = fighter, Move = move, Origin = origin, Point = point, Direction = direction,
		Power = power, Class = class, Id = id, Plain = class ~= "Rune", Seed = seed,
	})
	Skills.Used:Fire(player, class, id, key)
	return true, nil
end

-- Monsters and bosses.
function Skills.cast(mob: Fighter, move: Move, index: number, point: Vector3)
	local origin = Fighters.position(mob)
	local offset = point - origin
	local direction = if offset.Magnitude > 0.1 then offset.Unit else Vector3.new(0, 0, -1)
	local seed = math.random(1, 1e6)
	Net.near(origin, VIEW, "Fx", "Move", mob.Id, "Mob", mob.DefId, index, origin, point, direction, seed, false)
	Kinds[move.Kind]({
		Caster = mob, Move = move, Origin = origin, Point = point, Direction = direction,
		Power = mob.Power, Class = "Mob", Id = mob.DefId, Plain = false, Seed = seed,
	})
end

return Skills
