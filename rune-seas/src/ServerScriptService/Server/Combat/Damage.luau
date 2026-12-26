--!strict
-- The one function that takes health away, and the rules around it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")

local Fighters = require(script.Parent.Fighters)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Net = require(script.Parent.Parent.Net)
local Races = require(ReplicatedStorage.Configs.RaceConfig)
local Runes = require(ReplicatedStorage.Configs.RuneConfig)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)

type Fighter = Fighters.Fighter
export type Hit = {
	Amount: number,
	Class: string?,
	Id: string?,
	-- A bare hit: fist, blade, arrow. Elemental runes let these pass through.
	Plain: boolean?,
	Stun: number?,
	Freeze: number?,
	Slow: number?,
	Burn: number?,
	Lifesteal: number?,
	Push: Vector3?,
}

local Damage = {}

local function isElemental(fighter: Fighter): boolean
	local rune = Runes.Runes[fighter.RuneId or ""]
	return rune ~= nil and rune.Type == "Elemental"
end

local function isNight(): boolean
	local clock = Lighting.ClockTime
	return clock >= Races.NightFrom or clock < Races.NightTo
end

local function show(source: Fighter, target: Fighter, amount: number, tone: string)
	local position = Fighters.position(target)
	for _, side in { source, target } do
		if side.Player then
			Net.send(side.Player, "Hits", target.Id, math.floor(amount + 0.5), position, tone)
		end
	end
end

local function push(target: Fighter, shove: Vector3)
	if target.Kind == "Player" then
		if target.Player then
			Net.send(target.Player, "Motion", "Push", shove)
		end
	elseif not target.Boss and not target.Fixed then
		target.Pos += Vector3.new(shove.X, 0, shove.Z) * 0.16
	end
end

-- Returns the damage done; 0 when it was dodged or blocked.
function Damage.apply(source: Fighter, target: Fighter, hit: Hit): number
	if not Fighters.alive(target) or not Fighters.hostile(source, target) then
		return 0
	end
	local now = os.clock()
	if target.SafeUntil > now or Fighters.has(target, "Invulnerable") then
		show(source, target, 0, "Block")
		return 0
	end

	local amount = hit.Amount
	if source.Kind == "Player" then
		if source.AuraOn then
			amount *= 1 + Shop.Aura.Damage[source.AuraStage or 1]
		end
		if target.Boss then
			amount *= 1 + Fighters.sum(source, "Boss")
		end
		if target.Sea then
			amount *= 1 + Fighters.sum(source, "SeaDamage")
		end
		if isNight() then
			amount *= 1 + Fighters.sum(source, "Night")
		end
	end

	if target.Kind == "Player" then
		if hit.Plain and isElemental(target) then
			local through
			if source.Kind == "Player" then
				through = source.AuraOn == true
			else
				through = source.Boss == true or not Formula.reflexes(target.Level, source.Level)
			end
			if not through then
				show(source, target, 0, "Reflex")
				return 0
			end
		end
		if target.InstinctOn and (target.Dodges or 0) > 0 then
			target.Dodges -= 1
			target.DodgeAt = now
			target.InstinctGain = (target.InstinctGain or 0) + 1
			show(source, target, 0, "Dodge")
			return 0
		end
		if source.Kind == "Player" then
			amount *= Game.PvpDamage
			source.TagUntil = now + Game.CombatTagSeconds
			target.TagUntil = now + Game.CombatTagSeconds
			target.TaggedBy = source
		end
	end
	amount *= 1 - math.clamp(Fighters.sum(target, "Guard"), -0.5, 0.75)
	amount = math.max(1, amount)

	local dealt = amount
	if target.Shield > 0 then
		local soaked = math.min(target.Shield, amount)
		target.Shield -= soaked
		amount -= soaked
	end
	target.LastHurt = now
	if source.Kind == "Player" then
		source.LastHurt = now
	end

	if target.Kind == "Mob" and source.Player then
		local dealtBy = target.Dealt
		dealtBy[source.Player] = (dealtBy[source.Player] or 0) + math.min(dealt, target.Health)
		if hit.Class and hit.Id and hit.Id ~= "" then
			local used = target.Used[source.Player]
			if not used then
				used = {}
				target.Used[source.Player] = used
			end
			local key = Formula.masteryKey(hit.Class, hit.Id)
			used[key] = (used[key] or 0) + dealt
		end
		if not target.Target then
			target.Target = source
		end
	end

	target.Health -= amount
	if target.Humanoid then
		target.Humanoid.Health = math.max(0, target.Health)
	end
	show(source, target, dealt, if hit.Plain then "Plain" else "Skill")

	local steal = (hit.Lifesteal or 0) + Fighters.sum(source, "Lifesteal")
	if steal > 0 and source.Kind == "Player" then
		-- Healing from one hit is capped so big hits on big groups stay fair.
		Fighters.heal(source, math.min(dealt * steal, source.MaxHealth * 0.06))
	end

	if target.Health <= 0 then
		Fighters.fell(target, source)
		return dealt
	end

	local hold = math.max(hit.Stun or 0, hit.Freeze or 0)
	if hold > 0 then
		if target.Boss then
			hold *= 0.25
		elseif target.Kind == "Player" then
			hold *= 0.6
		end
		target.StunUntil = math.max(target.StunUntil, now + hold)
		if hit.Freeze then
			target.FrozenUntil = target.StunUntil
		end
		if target.Player then
			target.Player:SetAttribute("Stunned", true)
		end
	end
	if hit.Slow and hit.Slow > 0 then
		target.SlowAmount = if target.Boss then hit.Slow * 0.4 else hit.Slow
		target.SlowUntil = now + 1.6
	end
	local burn = (hit.Burn or 0) + (if hit.Class == "Rune" then Fighters.sum(source, "Burn") else 0)
	if burn > 0 and not hit.Plain then
		local entry = { Until = now + 3, PerSecond = hit.Amount * burn / 3, Source = source }
		for index, old in target.Burns do
			if old.Source == source then
				entry.PerSecond = math.max(entry.PerSecond, old.PerSecond)
				table.remove(target.Burns, index)
				break
			end
		end
		table.insert(target.Burns, entry)
	end
	if hit.Push and not (target.Kind == "Player" and Fighters.has(target, "Steady")) then
		push(target, hit.Push)
	end
	return dealt
end

-- Fire and venom, called a few times per second for each burning fighter.
function Damage.burn(target: Fighter, delta: number)
	local now = os.clock()
	for index = #target.Burns, 1, -1 do
		local burn = target.Burns[index]
		if burn.Until <= now or not Fighters.alive(target) then
			table.remove(target.Burns, index)
		else
			local amount = burn.PerSecond * delta * (if target.Kind == "Player" and burn.Source.Kind == "Player" then Game.PvpDamage else 1)
			if target.Kind == "Mob" and burn.Source.Player then
				target.Dealt[burn.Source.Player] = (target.Dealt[burn.Source.Player] or 0) + math.min(amount, target.Health)
			end
			target.Health -= amount
			if target.Humanoid then
				target.Humanoid.Health = math.max(0, target.Health)
			end
			show(burn.Source, target, amount, "Burn")
			if target.Health <= 0 then
				Fighters.fell(target, burn.Source)
				return
			end
		end
	end
end

return Damage
