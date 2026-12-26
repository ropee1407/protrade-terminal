-- One bot plays quests at each level in LEVELS on the real server code and reports what a minute is worth.
-- Run through tools/levelling.mjs, which sets LEVELS and SECONDS.
Harness.server()
local Fighters = Harness.module("ServerScriptService/Server/Combat/Fighters")
local Quests = Harness.module("ReplicatedStorage/Shared/Quests")
local Formula = Harness.module("ReplicatedStorage/Shared/Formula")
local Islands = Harness.module("ReplicatedStorage/Configs/IslandConfig")
local Weapons = Harness.module("ReplicatedStorage/Configs/WeaponConfig")
local Land = Harness.module("ReplicatedStorage/Shared/Land")
local Characters = Harness.module("ServerScriptService/Server/Systems/Characters")

-- A plain player: points shared evenly over Strike, Guard and Blade, no rune, no aura, shop blades only.
local STEP, WALK = 0.1, 26
local player, profile = Harness.player("Walker")

local function blade(level)
	local best = "Seax"
	for id, item in Weapons.Blade do
		if item.Price and item.Price > 0 and item.Level * 1.15 <= level and item.Power > Weapons.Blade[best].Power then
			best = id
		end
	end
	return best
end

local function prepare(level)
	profile.Level, profile.XP, profile.Gold, profile.Quest = level, 0, 0, nil
	profile.Stats = { Strike = level - 1, Guard = level - 1, Blade = level - 1, Ranged = 0, Rune = 0 }
	profile.Equip.Blade = blade(level)
	profile.Owned.Blade[profile.Equip.Blade] = true
	profile.Mastery["Blade:" .. profile.Equip.Blade] = { L = math.clamp(math.floor(level * 0.3), 1, 600), X = 0 }
	Characters.refresh(player)
	Harness.call(player, "Hold", 3)
end

for _, level in LEVELS do
	prepare(level)
	local sea = if level < 700 then 1 elseif level < 1500 then 2 else 3
	local quest = Quests.best(level, sea)
	local island = Islands.Islands[quest.Island]
	local camp
	for _, item in island.Camps do if item.Mob == quest.Mob then camp = item end end
	local center = Land.camp(island, camp)
	local xp, gold, clock, kills, deaths, done = 0, 0, 0, 0, 0, 0
	local lowest = 1
	-- Walking from the giver to the camp and back is time too.
	local trip = (center - Land.town(island)).Magnitude / WALK

	local function visit()
		Harness.visit(player, "Quest", quest.Island)
		Harness.call(player, "TakeQuest", quest.Id)
		clock += trip * 2 + 3
		Harness.move(player, center + Vector3.new(camp.Radius, 3, 0))
	end
	visit()
	local spent = 0
	local nextMove = 0
	while spent < SECONDS do
		local beforeQuest, beforeGold = profile.Quest, profile.Gold
		profile.Level, profile.XP = level, 0
		local fighter = Harness.fighter(player)
		if not fighter or not Fighters.alive(fighter) then
			deaths += 1
			Roblox.advance(6)
			clock += 6 + trip
			Harness.move(player, center + Vector3.new(camp.Radius, 3, 0))
			Harness.call(player, "Hold", 3)
			fighter = Harness.fighter(player)
		end
		local here = fighter.Root.Position
		local target, near
		for _, mob in Fighters.Mobs do
			if mob.DefId == quest.Mob and mob.Health > 0 then
				local away = (mob.Pos - here).Magnitude
				if not near or away < near then target, near = mob, away end
			end
		end
		if target then
			local flat = Vector3.new(target.Pos.X - here.X, 0, target.Pos.Z - here.Z)
			if flat.Magnitude > 7 then
				local at = here + flat.Unit * math.min(WALK * STEP, flat.Magnitude - 6)
				Harness.move(player, Vector3.new(at.X, Land.height(island, at.X, at.Z) + 3, at.Z))
			end
			if flat.Magnitude < 11 then
				Harness.act(player, 3, "M1", target.Pos)
				if spent >= nextMove then
					nextMove = spent + 1.5
					for _, key in { "Z", "X" } do Harness.act(player, 3, key, target.Pos) end
				end
			end
		end
		Roblox.advance(STEP)
		spent += STEP
		clock += STEP
		lowest = math.min(lowest, fighter.Health / fighter.MaxHealth)
		if profile.Level > level or profile.XP > 0 then
			for up = level, profile.Level - 1 do xp += Formula.xpNeeded(up) end
			xp += profile.XP
			kills += 1
		end
		gold += profile.Gold - beforeGold
		if beforeQuest and not profile.Quest then
			done += 1
			visit()
		end
	end
	print(string.format("ROW %d %s %s %.1f %.2f %.0f %d %d %d %.2f", level, quest.Mob, profile.Equip.Blade, clock, clock * Formula.xpNeeded(level) / math.max(1, xp) / 60, gold / clock * 60, done, kills, deaths, lowest))
end
