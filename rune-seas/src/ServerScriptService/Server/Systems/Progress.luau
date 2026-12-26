--!strict
-- Levels, gold, shards, mastery, counters, titles and what a kill is worth.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Check = require(Server.Check)
local Fighters = require(Server.Combat.Fighters)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Mobs = require(script.Parent.Mobs)
local Net = require(Server.Net)
local Passes = require(Server.Passes)
local Profiles = require(Server.Profiles)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Titles = require(ReplicatedStorage.Configs.TitleConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)

type Profile = Types.Profile
type Fighter = Fighters.Fighter

local Progress = {
	-- (player) whenever health, energy or power may have changed
	StatsChanged = Signal.new(),
	-- (player, mob, share of the damage)
	Killed = Signal.new(),
}

-- A player who did this share of the damage gets the full reward.
local FAIR_SHARE = 0.08

function Progress.boosted(profile: Profile): boolean
	return (profile.Timers.XP2 or 0) > os.time()
end

function Progress.addBoost(player: Player, name: string, seconds: number)
	local profile = Profiles.get(player)
	if profile then
		profile.Timers[name] = math.max(os.time(), profile.Timers[name] or 0) + seconds
		Profiles.touch(player, "Timers")
	end
end

function Progress.addGold(player: Player, amount: number, plain: boolean?)
	local profile = Profiles.get(player)
	if not profile then
		return
	end
	if not plain then
		local fighter = Fighters.of(player)
		amount *= 1 + (if fighter then fighter.Bonus.Gold or 0 else 0)
		if Passes.has(player, "DoubleGold") then
			amount *= 2
		end
	end
	profile.Gold += math.floor(amount)
	Profiles.touch(player, "Gold")
end

function Progress.addShards(player: Player, amount: number)
	local profile = Profiles.get(player)
	if profile then
		profile.Shards += math.floor(amount)
		Profiles.touch(player, "Shards")
	end
end

-- Takes gold if there is enough.
function Progress.pay(player: Player, gold: number): boolean
	local profile = Profiles.get(player)
	if not profile or profile.Gold < gold then
		return false
	end
	profile.Gold -= gold
	Profiles.touch(player, "Gold")
	return true
end

function Progress.payShards(player: Player, shards: number): boolean
	local profile = Profiles.get(player)
	if not profile or profile.Shards < shards then
		return false
	end
	profile.Shards -= shards
	Profiles.touch(player, "Shards")
	return true
end

function Progress.addXP(player: Player, amount: number)
	local profile = Profiles.get(player)
	if not profile or profile.Level >= Game.LevelCap then
		return
	end
	if Progress.boosted(profile) then
		amount *= 2
	end
	profile.XP += math.floor(amount)
	local before = profile.Level
	while profile.Level < Game.LevelCap and profile.XP >= Formula.xpNeeded(profile.Level) do
		profile.XP -= Formula.xpNeeded(profile.Level)
		profile.Level += 1
		profile.Points += Game.PointsPerLevel
	end
	if profile.Level >= Game.LevelCap then
		profile.XP = 0
	end
	Profiles.touch(player, "XP")
	if profile.Level > before then
		Profiles.touch(player, "Level", "Points")
		player:SetAttribute("Level", profile.Level)
		Progress.StatsChanged:Fire(player)
		Net.notice(player, "LevelUp", { level = profile.Level }, "Level")
		local fighter = Fighters.of(player)
		if fighter then
			fighter.Level = profile.Level
			task.defer(Fighters.heal, fighter, math.huge)
		end
		Progress.checkTitles(player)
	end
end

function Progress.addMastery(player: Player, key: string, amount: number)
	local profile = Profiles.get(player)
	if not profile then
		return
	end
	if Passes.has(player, "DoubleMastery") then
		amount *= 2
	end
	local entry = profile.Mastery[key]
	if not entry then
		entry = { L = 1, X = 0 }
		profile.Mastery[key] = entry
	end
	if entry.L >= Game.MasteryCap then
		return
	end
	entry.X += math.floor(amount)
	local before = entry.L
	while entry.L < Game.MasteryCap and entry.X >= Formula.masteryNeeded(entry.L) do
		entry.X -= Formula.masteryNeeded(entry.L)
		entry.L += 1
	end
	if entry.L >= Game.MasteryCap then
		entry.X = 0
	end
	Profiles.touch(player, "Mastery")
	if entry.L > before then
		local class, id = string.match(key, "^(%a+):(%a+)$")
		if class and id then
			for moveKey, move in Formula.moves(class, id) or {} do
				if move.Mastery > before and move.Mastery <= entry.L then
					Net.notice(player, "MoveUnlocked", { key = moveKey, weapon = { class, id } }, "Good")
				end
			end
		end
	end
end

-- Titles -----------------------------------------------------------------------------

function Progress.checkTitles(player: Player)
	local profile = Profiles.get(player)
	if not profile then
		return
	end
	for id, title in Titles.Titles do
		if not profile.Titles[id] then
			local earned
			if title.Level then
				earned = profile.Level >= title.Level
			elseif title.Boss then
				earned = (profile.Bosses[title.Boss] or 0) >= title.Need
			else
				earned = (profile.Counters[title.Counter :: string] or 0) >= title.Need
			end
			if earned then
				profile.Titles[id] = true
				Profiles.touch(player, "Titles")
				Net.notice(player, "TitleEarned", { title = { "Title", id } }, "Good")
			end
		end
	end
end

function Progress.count(player: Player, counter: string, amount: number)
	local profile = Profiles.get(player)
	if profile then
		profile.Counters[counter] = (profile.Counters[counter] or 0) + amount
		Profiles.touch(player, "Counters")
		Progress.checkTitles(player)
	end
end

-- Items --------------------------------------------------------------------------------

function Progress.own(player: Player, kind: string, id: string): boolean
	local profile = Profiles.get(player)
	if not profile then
		return false
	end
	if kind == "Material" then
		profile.Materials[id] = (profile.Materials[id] or 0) + 1
		Profiles.touch(player, "Materials")
		return true
	end
	if profile.Owned[kind][id] then
		return false
	end
	profile.Owned[kind][id] = true
	Profiles.touch(player, "Owned")
	return true
end

-- Kills ----------------------------------------------------------------------------------

local function questStep(player: Player, profile: Profile, mob: Fighter)
	local quest = profile.Quest
	if not quest or quest.Id ~= mob.DefId then
		return
	end
	quest.Count += 1
	local info = Quests.All[quest.Id]
	if quest.Count >= info.Need then
		profile.Quest = nil
		local gold = Formula.questGold(info.Level, info.Boss)
		local xp = Formula.questXP(info.Level, info.Boss)
		Progress.addGold(player, gold)
		Progress.addXP(player, xp)
		Progress.count(player, "Quests", 1)
		Net.notice(player, "QuestDone", { gold = gold, xp = xp }, "Quest")
	end
	Profiles.touch(player, "Quest")
end

local function reward(player: Player, mob: Fighter, share: number)
	local profile = Profiles.get(player)
	if not profile then
		return
	end
	local boss = mob.Boss == true
	-- Shared monsters pay everyone who really fought.
	Progress.addXP(player, Formula.mobXP(mob.Level, boss))
	Progress.addGold(player, Formula.mobGold(mob.Level, boss))

	local used = mob.Used[player]
	if used then
		local total = 0
		for _, amount in used do
			total += amount
		end
		local pool = Formula.masteryXP(mob.Level, boss)
		for key, amount in used do
			Progress.addMastery(player, key, pool * amount / total)
		end
	end

	local fighter = Fighters.of(player)
	if fighter and fighter.AuraOn then
		local last = Shop.Aura.Stages[#Shop.Aura.Stages]
		if profile.AuraXP < last then
			local before = Formula.stage(Shop.Aura.Stages, profile.AuraXP)
			profile.AuraXP = math.min(last, profile.AuraXP + 10 + math.floor(mob.Level * 0.05) * (if boss then 5 else 1))
			local after = Formula.stage(Shop.Aura.Stages, profile.AuraXP)
			Profiles.touch(player, "AuraXP")
			if after > before then
				fighter.AuraStage = after
				player:SetAttribute("AuraStage", after)
				Net.notice(player, "AuraStage", { stage = after - 1 }, "Good")
			end
		end
	end

	if boss then
		profile.Bosses[mob.DefId] = (profile.Bosses[mob.DefId] or 0) + 1
		Profiles.touch(player, "Bosses")
	end
	for _, drop in mob.Def.Drops or {} do
		if math.random() < drop.Chance and Progress.own(player, drop.Kind, drop.Id) then
			Net.notice(player, "Dropped", { item = { drop.Kind, drop.Id } }, "Drop")
		end
	end
	Progress.count(player, "Kills", 1)
	questStep(player, profile, mob)
	Progress.Killed:Fire(player, mob, share)
end

function Progress.init()
	Mobs.Died:Connect(function(mob: Fighter)
		for player, dealt in mob.Dealt do
			local share = dealt / mob.MaxHealth
			if share >= FAIR_SHARE and player.Parent then
				reward(player, mob, share)
			end
		end
	end)

	Net.handle("SpendStat", function(player: Player, stat: any, amount: any)
		local profile = Profiles.get(player)
		local points = Check.integer(amount, 1, Game.StatCap)
		if not profile or not points or type(stat) ~= "string" or not table.find(Weapons.StatOrder, stat) then
			return false, "Error"
		end
		points = math.min(points, profile.Points, Game.StatCap - profile.Stats[stat])
		if points < 1 then
			return false, "NoPoints"
		end
		profile.Points -= points
		profile.Stats[stat] += points
		Profiles.touch(player, "Points", "Stats")
		Progress.StatsChanged:Fire(player)
		return true
	end, 10, 20)

	Net.handle("ResetStats", function(player: Player)
		if not Progress.payShards(player, Shop.StatReset.Shards) then
			return false, "NoShards"
		end
		Progress.resetStats(player)
		return true, "StatsReset"
	end)

	Net.handle("SetTitle", function(player: Player, id: any)
		local profile = Profiles.get(player)
		if not profile or type(id) ~= "string" or (id ~= "" and not profile.Titles[id]) then
			return false, "Error"
		end
		profile.Title = id
		player:SetAttribute("Title", id)
		Profiles.touch(player, "Title")
		return true
	end)
end

function Progress.resetStats(player: Player)
	local profile = Profiles.get(player)
	if profile then
		for stat, points in profile.Stats do
			profile.Points += points
			profile.Stats[stat] = 0
		end
		Profiles.touch(player, "Points", "Stats")
		Progress.StatsChanged:Fire(player)
	end
end

return Progress
