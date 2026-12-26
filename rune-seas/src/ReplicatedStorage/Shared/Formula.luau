--!strict
-- Every number that comes from a level or a stat. Pure: same input, same output.
local Configs = script.Parent.Parent.Configs
local Game = require(Configs.GameConfig)
local Runes = require(Configs.RuneConfig)
local Weapons = require(Configs.WeaponConfig)
local Races = require(Configs.RaceConfig)
local Types = require(script.Parent.Types)

type Profile = Types.Profile
type Move = Types.Move
export type Bonus = { [string]: any }

local Formula = {}

-- Progress ------------------------------------------------------------------

function Formula.xpNeeded(level: number): number
	return math.floor(70 + 32 * level + 0.95 * level * level)
end

-- How many levels one quest is worth to a player who is exactly at its level.
function Formula.questLevels(level: number): number
	if level < 700 then
		return 2.3 - 1.25 * (level / 700) ^ 0.7
	elseif level < 1500 then
		return 1.05 - 0.3 * (level - 700) / 800
	end
	return 0.75 - 0.2 * (level - 1500) / 1000
end

function Formula.questXP(level: number, boss: boolean?): number
	return math.floor(Formula.xpNeeded(level) * Formula.questLevels(level) * (if boss then 1.6 else 1))
end

function Formula.questGold(level: number, boss: boolean?): number
	return math.floor((350 + 25 * level) * (if boss then 2.5 else 1))
end

function Formula.mobXP(level: number, boss: boolean?): number
	return math.floor(Formula.xpNeeded(level) * Formula.questLevels(level) * (if boss then 0.5 else 0.05))
end

function Formula.mobGold(level: number, boss: boolean?): number
	return math.floor((20 + 1.4 * level) * (if boss then 12 else 1))
end

function Formula.masteryNeeded(mastery: number): number
	return math.floor(20 + 4 * mastery + 0.1 * mastery * mastery)
end

function Formula.masteryXP(level: number, boss: boolean?): number
	return math.floor((12 + 0.6 * level) * (if boss then 8 else 1))
end

-- Monsters --------------------------------------------------------------------

function Formula.mobHealth(level: number, boss: boolean?): number
	local health = 50 + 11 * level + 0.004 * level * level
	return math.floor(health * (if boss then 14 else 1))
end

function Formula.mobDamage(level: number, boss: boolean?): number
	return (6 + 0.35 * level) * (if boss then 2.1 else 1)
end

-- Players ---------------------------------------------------------------------

local function add(into: Bonus, from: { [string]: any }?)
	if not from then
		return
	end
	for key, value in from do
		if type(value) == "number" then
			into[key] = (into[key] or 0) + value
		else
			into[key] = value
		end
	end
end
Formula.add = add

-- Everything passive: bloodline, carved rune, accessory.
function Formula.bonus(profile: Profile): Bonus
	local bonus: Bonus = {}
	local race = Races.Races[profile.Race]
	if race then
		add(bonus, race.Passive[math.clamp(profile.RaceRank, 1, #race.Passive)])
	end
	local rune = Runes.Runes[profile.Rune]
	if rune then
		add(bonus, rune.Passive)
	end
	local accessory = Weapons.Accessory[profile.Equip.Accessory or ""]
	if accessory then
		add(bonus, accessory.Bonus)
	end
	return bonus
end

function Formula.maxHealth(profile: Profile, bonus: Bonus): number
	local base = Game.BaseHealth + Game.HealthPerLevel * (profile.Level - 1) + Game.HealthPerGuard * profile.Stats.Guard
	return math.floor(base * (1 + (bonus.Health or 0)))
end

function Formula.maxEnergy(profile: Profile, bonus: Bonus): number
	local base = Game.BaseEnergy + Game.EnergyPerLevel * (profile.Level - 1) + Game.EnergyPerStrike * profile.Stats.Strike
	return math.floor(base * (1 + (bonus.Energy or 0)))
end

function Formula.energyCost(move: Move, level: number): number
	return move.Energy * (1 + level * Game.EnergyCostGrowth)
end

function Formula.masteryKey(class: string, id: string): string
	return class .. ":" .. id
end

function Formula.mastery(profile: Profile, class: string, id: string): number
	local entry = profile.Mastery[class .. ":" .. id]
	return if entry then entry.L else 1
end

-- The damage of one plain hit with a weapon.
function Formula.power(profile: Profile, class: string, id: string, bonus: Bonus): number
	local stat = (Weapons.Stat :: any)[class] :: string
	local weaponPower = 1
	if class == "Rune" then
		local rune = Runes.Runes[id]
		weaponPower = if rune then (Runes.Power :: any)[rune.Rarity] else 1
	else
		local weapon = ((Weapons :: any)[class] :: { [string]: Types.Weapon })[id]
		weaponPower = if weapon then weapon.Power else 1
	end
	local points = profile.Stats[stat] or 0
	return (Game.PowerBase + points * Game.PowerPerPoint)
		* weaponPower
		* (1 + Formula.mastery(profile, class, id) * Game.MasteryDamage)
		* (1 + (bonus.Power or 0) + (bonus[stat] or 0))
end

function Formula.moves(class: string, id: string): { [string]: Move }?
	if class == "Rune" then
		local rune = Runes.Runes[id]
		return if rune then rune.Moves else nil
	end
	local list = (Weapons :: any)[class] :: { [string]: Types.Weapon }?
	local weapon = list and list[id]
	return if weapon then weapon.Moves else nil
end

function Formula.element(class: string, id: string): string
	if class == "Rune" then
		local rune = Runes.Runes[id]
		return if rune then rune.Element else "stone"
	end
	local list = (Weapons :: any)[class] :: { [string]: Types.Weapon }?
	local weapon = list and list[id]
	return if weapon then weapon.Element else "stone"
end

-- An awakened copy of a move: stronger, wider, quicker.
function Formula.awaken(move: Move): Move
	local copy = table.clone(move)
	copy.Damage = move.Damage * Runes.Awaken.Damage
	copy.Cooldown = move.Cooldown * Runes.Awaken.Cooldown
	if move.Radius then
		copy.Radius = move.Radius * Runes.Awaken.Radius
	end
	if move.Width then
		copy.Width = move.Width * Runes.Awaken.Radius
	end
	if move.Kind == "Flight" or move.Kind == "Glide" then
		copy.Speed = move.Speed * 1.2
	elseif move.Kind == "Blink" or move.Kind == "Dash" or move.Kind == "Leap" then
		copy.Distance = move.Distance * 1.25
	elseif move.Kind == "Buff" or move.Kind == "Form" then
		copy.Duration = move.Duration * 1.35
	end
	if move.Count and move.Kind == "Bolt" then
		copy.Count = move.Count + 1
	end
	copy.Awakened = true
	return copy
end

-- Elemental reflex: a plain hit from a weak enough monster passes through.
function Formula.reflexes(playerLevel: number, mobLevel: number): boolean
	return playerLevel >= mobLevel * Game.ElementalLevelRatio and playerLevel >= mobLevel + Game.ElementalLevelGap
end

-- Stage (1-based) reached for an amount of experience.
function Formula.stage(stages: { number }, xp: number): number
	local stage = 1
	for index, need in stages do
		if xp >= need then
			stage = index
		end
	end
	return stage
end

function Formula.gachaPrice(level: number): number
	local Shop = require(Configs.ShopConfig)
	return Shop.Gacha.PriceBase + Shop.Gacha.PricePerLevel * (level - 1)
end

return Formula
