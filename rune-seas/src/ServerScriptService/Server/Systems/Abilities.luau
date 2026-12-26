--!strict
-- Aura, instinct, dashes, bloodline skills, and the teachers who sell them.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Characters = require(script.Parent.Characters)
local Fighters = require(Server.Combat.Fighters)
local Ground = require(Server.Combat.Ground)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local Races = require(ReplicatedStorage.Configs.RaceConfig)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local World = require(script.Parent.World)

type Fighter = Fighters.Fighter
type Profile = Types.Profile

local Abilities = {}

local handlers: { [string]: (player: Player, fighter: Fighter, profile: Profile, now: number, aim: Vector3) -> () } = {}

local function ready(fighter: Fighter, key: string, now: number, cooldown: number, energy: number): boolean
	if (fighter.Cooldowns[key] or 0) > now or fighter.Energy < energy or fighter.StunUntil > now then
		return false
	end
	fighter.Energy -= energy
	fighter.Cooldowns[key] = now + cooldown * 0.95
	return true
end

function handlers.Dash(_, fighter, _, now)
	local cooldown = Shop.Dash.Cooldown * (1 - (fighter.Bonus.DashCooldown or 0))
	if ready(fighter, "Dash", now, cooldown, Shop.Dash.Energy) then
		fighter.MotionUntil = math.max(fighter.MotionUntil or 0, now + 0.6)
	end
end

function handlers.Leap(_, fighter, _, now)
	ready(fighter, "Leap", now, 0.1, Shop.Leap.Energy)
end

function handlers.Step(player, fighter, profile, now, aim)
	if not profile.Abilities.Step or not ready(fighter, "Step", now, Shop.Step.Cooldown, Shop.Step.Energy) then
		return
	end
	local from = Fighters.position(fighter)
	local offset = aim - from
	if offset.Magnitude < 1 then
		return
	end
	local to = Ground.clear(from, from + offset.Unit * math.min(offset.Magnitude, Shop.Step.Distance))
	fighter.MotionUntil = now + 1
	Net.send(player, "Motion", "Teleport", to)
	Net.near(from, 300, "Fx", "Step", fighter.Id, from, to)
	Net.send(player, "Fx", "Cooldown", "Step", Shop.Step.Cooldown)
end

function handlers.Aura(player, fighter, profile)
	if profile.Abilities.Aura then
		fighter.AuraOn = not fighter.AuraOn
		player:SetAttribute("Aura", fighter.AuraOn)
	end
end

function handlers.Instinct(player, fighter, profile, now)
	if profile.Abilities.Instinct then
		fighter.InstinctOn = not fighter.InstinctOn
		if fighter.InstinctOn then
			fighter.Dodges = math.min(fighter.Dodges or math.huge, Shop.Instinct.Dodges[fighter.InstinctStage or 1])
			fighter.DodgeAt = now
		end
		player:SetAttribute("Instinct", fighter.InstinctOn)
	end
end

function handlers.Race(player, fighter, profile, now)
	local race = Races.Races[profile.Race]
	if not race or profile.RaceRank < 3 or not ready(fighter, "Race", now, race.Active.Cooldown, 0) then
		return
	end
	local active = race.Active
	local receivers = { fighter }
	if active.Allies then
		for _, ally in Fighters.allies(fighter, Fighters.position(fighter), active.Allies) do
			table.insert(receivers, ally)
		end
	end
	for _, target in receivers do
		Fighters.buff(target, "Race", active.Duration, { Power = active.Power, Speed = active.Speed, Guard = active.Guard, Lifesteal = active.Lifesteal })
		if active.Shield then
			target.Shield = math.max(target.Shield, target.MaxHealth * active.Shield)
			target.ShieldUntil = now + active.Duration
		end
		if active.Heal then
			Fighters.heal(target, target.MaxHealth * active.Heal)
		end
	end
	if active.Energy then
		fighter.Energy = math.min(fighter.MaxEnergy, fighter.Energy + fighter.MaxEnergy * active.Energy)
	end
	Net.near(Fighters.position(fighter), 300, "Fx", "Race", fighter.Id, profile.Race, active.Duration)
	Net.send(player, "Fx", "Cooldown", "Race", active.Cooldown)
end

function handlers.Awaken(player, fighter, profile)
	if profile.RaceRank < 4 or ((player:GetAttribute("AwakenGauge") :: number?) or 0) < 1 then
		return
	end
	local awaken = Races.Awaken
	player:SetAttribute("AwakenGauge", 0)
	Fighters.buff(fighter, "Awaken", awaken.Duration, { Power = awaken.Power, Guard = awaken.Guard, Speed = awaken.Speed, Regen = awaken.Regen })
	player:SetAttribute("Awakened", true)
	Net.near(Fighters.position(fighter), 400, "Fx", "Race", fighter.Id, profile.Race, awaken.Duration)
	task.delay(awaken.Duration, function()
		if player.Parent then
			player:SetAttribute("Awakened", nil)
		end
	end)
end

function Abilities.init()
	Characters.ability = function(player: Player, key: string, aim: Vector3)
		local fighter = Fighters.of(player)
		local profile = Profiles.get(player)
		local handler = handlers[key]
		if handler and fighter and profile and Fighters.alive(fighter) then
			handler(player, fighter, profile, os.clock(), aim)
		end
	end

	Net.handle("LearnAbility", function(player: Player, id: any)
		local profile = Profiles.get(player)
		local ability = if type(id) == "string" then (Shop.Abilities :: any)[id] else nil
		if not profile or not ability then
			return false, "Error"
		end
		if not World.near(player, ability.Npc) then
			return false, "TooFar"
		elseif profile.Abilities[id] then
			return false, "AlreadyOwned"
		elseif profile.Level < ability.Level then
			return false, "NeedLevel", { level = ability.Level }
		elseif not Progress.pay(player, ability.Price) then
			return false, "NoGold"
		end
		profile.Abilities[id] = true
		Profiles.touch(player, "Abilities")
		Characters.refresh(player)
		return true, "Learned", { item = { "Ability", id } }
	end)

	-- Kills charge the awakening gauge and count towards the second rank.
	Progress.Killed:Connect(function(player: Player, mob: Fighter)
		local profile = Profiles.get(player)
		if not profile then
			return
		end
		if profile.RaceRank == 1 and mob.Level >= (Races.Ranks :: any)[2].KillLevel then
			profile.RaceCount += 1
			Profiles.touch(player, "RaceCount")
		elseif profile.RaceRank >= 4 and not player:GetAttribute("Awakened") then
			local gain = (if mob.Boss then 6 else 1) / Races.Awaken.KillsToFill
			player:SetAttribute("AwakenGauge", math.min(1, ((player:GetAttribute("AwakenGauge") :: number?) or 0) + gain))
		end
	end)

	Net.handle("RankUp", function(player: Player)
		local profile = Profiles.get(player)
		if not profile then
			return false, "Error"
		end
		local rank = profile.RaceRank + 1
		local need = (Races.Ranks :: any)[rank]
		if not need then
			return false, "MaxRank"
		end
		if not World.near(player, if rank == 4 then "NornAltar" else "RaceElder") then
			return false, "TooFar"
		elseif profile.Level < need.Level then
			return false, "NeedLevel", { level = need.Level }
		elseif need.Kills and profile.RaceCount < need.Kills then
			return false, "NeedKills", { count = need.Kills - profile.RaceCount }
		end
		for _, boss in need.Bosses or {} do
			if (profile.Bosses[boss] or 0) < 1 then
				return false, "NeedBoss", { boss = { "Mob", boss } }
			end
		end
		if need.Material and (profile.Materials[need.Material] or 0) < need.MaterialCount then
			return false, "NeedMaterial", { item = { "Material", need.Material }, count = need.MaterialCount }
		end
		if need.Gold and not Progress.pay(player, need.Gold) then
			return false, "NoGold"
		elseif need.Shards and not Progress.payShards(player, need.Shards) then
			return false, "NoShards"
		end
		if need.Material then
			profile.Materials[need.Material] -= need.MaterialCount
			Profiles.touch(player, "Materials")
		end
		profile.RaceRank = rank
		Profiles.touch(player, "RaceRank")
		Characters.refresh(player)
		return true, "RankedUp", { rank = rank }
	end)

	Net.handle("RerollRace", function(player: Player)
		local profile = Profiles.get(player)
		if not profile or not World.near(player, "RaceElder") then
			return false, "TooFar"
		elseif not Progress.payShards(player, Races.RerollShards) then
			return false, "NoShards"
		end
		local before = profile.Race
		repeat
			profile.Race = Characters.rollRace()
		until profile.Race ~= before
		profile.RaceRank, profile.RaceCount = 1, 0
		Profiles.touch(player, "Race", "RaceRank", "RaceCount")
		Characters.refresh(player)
		return true, "NewRace", { race = { "Race", profile.Race } }
	end)

	-- The two bloodlines that are earned, not rolled.
	Net.handle("ClaimRace", function(player: Player, id: any)
		local profile = Profiles.get(player)
		local race = if type(id) == "string" then Races.Races[id] else nil
		if not profile or not race or not race.Unlock then
			return false, "Error"
		elseif not World.near(player, "RaceElder") then
			return false, "TooFar"
		elseif profile.Race == id then
			return false, "AlreadyOwned"
		elseif (profile.Materials[race.Unlock.Material] or 0) < 1 then
			return false, "NeedMaterial", { item = { "Material", race.Unlock.Material }, count = 1 }
		elseif not Progress.pay(player, race.Unlock.Gold) then
			return false, "NoGold"
		end
		profile.Materials[race.Unlock.Material] -= 1
		profile.Race, profile.RaceRank, profile.RaceCount = id, 1, 0
		Profiles.touch(player, "Materials", "Race", "RaceRank", "RaceCount")
		Characters.refresh(player)
		return true, "NewRace", { race = { "Race", id } }
	end)
end

return Abilities
