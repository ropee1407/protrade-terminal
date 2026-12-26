--!strict
-- Rune raids and awakening.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Characters = require(script.Parent.Characters)
local Fighters = require(Server.Combat.Fighters)
local Mobs = require(script.Parent.Mobs)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local Raid = require(ReplicatedStorage.Configs.RaidConfig)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Runes = require(script.Parent.Runes)
local Signal = require(ReplicatedStorage.Shared.Signal)
local World = require(script.Parent.World)

type Fighter = Fighters.Fighter
type Run = { Slot: number, Rune: string, Players: { Player }, Wave: number, Mobs: { Fighter }, Ends: number, Open: boolean, Finished: boolean }

local Raids = {
	Finished = Signal.new(),
}

local runs: { [number]: Run } = {}

local function runOf(player: Player): Run?
	for _, run in runs do
		if table.find(run.Players, player) then
			return run
		end
	end
	return nil
end

local function present(run: Run): { Player }
	local list = {}
	for _, player in run.Players do
		local fighter = Fighters.of(player)
		if player.Parent and fighter and Fighters.alive(fighter) and fighter.Raid == run.Slot then
			table.insert(list, player)
		end
	end
	return list
end

local function tell(run: Run)
	local left = 0
	for _, mob in run.Mobs do
		if Fighters.Mobs[mob.Id] then
			left += 1
		end
	end
	for _, player in run.Players do
		if player.Parent then
			Net.send(player, "World", "Raid", { Wave = run.Wave, Waves = #Raid.Waves, Left = left, Ends = run.Ends, Rune = run.Rune })
		end
	end
end

local function finish(run: Run, won: boolean)
	if run.Finished then
		return
	end
	run.Finished = true
	for _, mob in run.Mobs do
		if Fighters.Mobs[mob.Id] then
			Mobs.remove(mob)
		end
	end
	for _, player in run.Players do
		local fighter = Fighters.of(player)
		if player.Parent and fighter then
			local stayed = fighter.Raid == run.Slot
			fighter.Raid = nil
			Net.send(player, "World", "Raid", nil)
			if won and stayed then
				Progress.addShards(player, Raid.Shards)
				Progress.count(player, "Raids", 1)
				Progress.count(player, "Raid_" .. run.Rune, 1)
				Net.notice(player, "RaidWon", { shards = Raid.Shards }, "Good")
			elseif not won then
				Net.notice(player, "RaidLost", nil, "Bad")
			end
			local profile = Profiles.get(player)
			if stayed and profile and Fighters.alive(fighter) then
				task.delay(4, function()
					if player.Parent then
						Characters.teleport(player, Characters.spawnPoint(profile))
					end
				end)
			end
		end
	end
	runs[run.Slot] = nil
	Raids.Finished:Fire(run, won)
end

local function nextWave(run: Run)
	run.Wave += 1
	run.Mobs = {}
	local center = World.arena(run.Slot)
	local fighters = present(run)
	local levels = 0
	for _, player in fighters do
		levels += (Profiles.get(player) :: any).Level
	end
	local average = levels / math.max(1, #fighters)
	local level = math.floor(average * Raid.LevelScale + run.Wave * Raid.WaveLevels)
	local element = RuneConfig.Runes[run.Rune].Element
	local number = 0
	for _, group in Raid.Waves[run.Wave] do
		for _ = 1, group.Count do
			number += 1
			local angle = math.rad(number * 47)
			local reach = if group.Boss then 0 else 45
			local spot = center + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
			table.insert(run.Mobs, Mobs.spawn({
				Def = "Raid" .. group.Body, Level = level, Position = spot, Home = spot,
				Leash = 400, GroundY = center.Y, Group = run.Mobs, Element = element,
				HealthScale = 1 + (#fighters - 1) * Raid.PlayerHealth,
			}))
		end
	end
	for _, player in fighters do
		Net.notice(player, "RaidWave", { wave = run.Wave, waves = #Raid.Waves }, "Danger")
	end
	tell(run)
end

local function drive(run: Run)
	nextWave(run)
	while not run.Finished do
		task.wait(0.5)
		if #present(run) == 0 or os.time() >= run.Ends then
			finish(run, false)
			return
		end
		local left = 0
		for _, mob in run.Mobs do
			if Fighters.Mobs[mob.Id] then
				left += 1
			end
		end
		tell(run)
		if left == 0 then
			for _, player in present(run) do
				Progress.addShards(player, Raid.ShardsPerWave)
			end
			if run.Wave >= #Raid.Waves then
				finish(run, true)
				return
			end
			task.wait(3)
			nextWave(run)
		end
	end
end

local function near(player: Player, host: Player): boolean
	local a, b = Fighters.of(player), Fighters.of(host)
	return a ~= nil and b ~= nil and Fighters.alive(a) and Fighters.alive(b)
		and (Fighters.position(a) - Fighters.position(b)).Magnitude <= Raid.JoinReach
end

function Raids.init()
	Net.handle("BuyChip", function(player: Player, runeId: any, swap: any)
		local profile = Profiles.get(player)
		if not profile or type(runeId) ~= "string" or not RuneConfig.Runes[runeId] then
			return false, "Error"
		elseif not World.near(player, "RaidSage") then
			return false, "TooFar"
		elseif profile.Level < Raid.MinLevel then
			return false, "NeedLevel", { level = Raid.MinLevel }
		elseif profile.Chip ~= "" then
			return false, "ChipHeld"
		end
		if type(swap) == "string" then
			-- Paying with a stored rune skips the wait.
			if not Runes.take(player, swap) then
				return false, "Error"
			end
		else
			if (profile.Timers.Chip or 0) > os.time() then
				return false, "NotYet"
			elseif not Progress.pay(player, Raid.ChipGold) then
				return false, "NoGold"
			end
			profile.Timers.Chip = os.time() + Raid.ChipCooldown
			Profiles.touch(player, "Timers")
		end
		profile.Chip = runeId
		Profiles.touch(player, "Chip")
		return true, "ChipBought", { rune = { "Rune", runeId } }
	end)

	Net.handle("StartRaid", function(player: Player)
		local profile = Profiles.get(player)
		if not profile or profile.Chip == "" then
			return false, "NoChip"
		elseif not World.near(player, "RaidSage") then
			return false, "TooFar"
		elseif runOf(player) then
			return false, "Error"
		end
		local slot: number? = nil
		for index = 1, Raid.Slots do
			if not runs[index] then
				slot = index
				break
			end
		end
		if not slot then
			return false, "RaidFull"
		end
		local run: Run = {
			Slot = slot, Rune = profile.Chip, Players = { player }, Wave = 0, Mobs = {},
			Ends = os.time() + Raid.JoinSeconds + Raid.Seconds, Open = true, Finished = false,
		}
		runs[slot] = run
		profile.Chip = ""
		Profiles.touch(player, "Chip")
		for other in Fighters.Players do
			local theirs = Profiles.get(other)
			if other ~= player and theirs and theirs.Level >= Raid.MinLevel and near(other, player) then
				Net.send(other, "World", "RaidInvite", slot, player.DisplayName, run.Rune, Raid.JoinSeconds)
			end
		end
		task.delay(Raid.JoinSeconds, function()
			run.Open = false
			for index, member in run.Players do
				local fighter = Fighters.of(member)
				if member.Parent and fighter and Fighters.alive(fighter) then
					fighter.Raid = slot
					local angle = math.rad(index * 90)
					task.spawn(Characters.teleport, member, World.arena(slot) + Vector3.new(math.cos(angle) * 14, 5, math.sin(angle) * 14))
				end
			end
			task.wait(5)
			drive(run)
		end)
		return true, "RaidOpening", { seconds = Raid.JoinSeconds }
	end)

	Net.handle("JoinRaid", function(player: Player, slot: any)
		local run = if type(slot) == "number" then runs[slot] else nil
		local profile = Profiles.get(player)
		if not run or not run.Open or not profile or profile.Level < Raid.MinLevel or runOf(player) then
			return false, "Error"
		elseif #run.Players >= Raid.Players then
			return false, "RaidFull"
		elseif not near(player, run.Players[1]) then
			return false, "TooFar"
		end
		table.insert(run.Players, player)
		return true, "RaidJoined"
	end)

	Net.handle("AwakenMove", function(player: Player, key: any)
		local profile = Profiles.get(player)
		if not profile or type(key) ~= "string" or profile.Rune == "" then
			return false, "Error"
		elseif not World.near(player, "RaidSage") then
			return false, "TooFar"
		elseif (profile.Counters["Raid_" .. profile.Rune] or 0) < 1 then
			return false, "NeedRaid", { rune = { "Rune", profile.Rune } }
		end
		local cost = (RuneConfig.Awaken.Cost :: any)[key]
		local owned = profile.Awakened[profile.Rune] or {}
		if not cost or owned[key] then
			return false, "AlreadyOwned"
		elseif not Progress.payShards(player, cost) then
			return false, "NoShards"
		end
		owned[key] = true
		profile.Awakened[profile.Rune] = owned
		Profiles.touch(player, "Awakened")
		return true, "MoveAwakened", { key = key }
	end)

	-- Dying in a raid ends it for that player.
	Fighters.Died:Connect(function(victim: Fighter)
		if victim.Kind == "Player" then
			victim.Raid = nil
		end
	end)
	Profiles.Loaded:Connect(function(player: Player)
		player.CharacterAdded:Connect(function()
			local fighter = Fighters.of(player)
			if fighter then
				fighter.Raid = nil
			end
		end)
	end)
end

return Raids
