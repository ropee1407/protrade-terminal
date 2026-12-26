--!strict
-- Trouble on open water, and the wandering champion on land.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Boats = require(script.Parent.Boats)
local Fighters = require(Server.Combat.Fighters)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Mobs = require(script.Parent.Mobs)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local Sea = require(ReplicatedStorage.Configs.SeaConfig)

type Fighter = Fighters.Fighter

local SeaEvents = {}

-- 0 near the middle of a sea, 3 at its edge.
function SeaEvents.danger(position: Vector3): number
	local sea = Islands.Seas[Land.seaAt(position)]
	local away = Vector3.new(position.X - sea.X, 0, position.Z - sea.Z).Magnitude
	local danger = 0
	for level, distance in Sea.Danger do
		if away >= distance then
			danger = level
		end
	end
	return danger
end

function SeaEvents.begin(player: Player, event: any, position: Vector3): { Fighter }
	local profile = Profiles.get(player)
	local level = if profile then profile.Level else 1
	local danger = SeaEvents.danger(position)
	local group: { Fighter } = {}
	for index = 1, event.Count do
		local angle = math.rad(360 / event.Count * index + math.random(0, 40))
		local spot = Vector3.new(position.X + math.cos(angle) * 130, 0, position.Z + math.sin(angle) * 130)
		table.insert(group, Mobs.spawn({
			Def = event.Mob, Level = math.clamp(level + danger * Sea.DangerLevels, 1, Game.LevelCap),
			Position = spot, Home = spot, Leash = 520, Group = group, Event = event,
		}))
	end
	Net.near(position, 500, "Notice", "SeaEvent", { event = { "Event", event.Id } }, "Danger")
	task.delay(event.Seconds, function()
		for _, mob in group do
			if Fighters.Mobs[mob.Id] then
				Mobs.remove(mob)
			end
		end
	end)
	return group
end

function SeaEvents.pick(level: number, danger: number, roll: number): any?
	local total = 0
	for _, event in Sea.Events :: { any } do
		if level >= (event.Level or 1) then
			total += event.Weight[danger + 1]
		end
	end
	roll *= total
	for _, event in Sea.Events :: { any } do
		if level >= (event.Level or 1) then
			roll -= event.Weight[danger + 1]
			if roll < 0 then
				return event
			end
		end
	end
	return nil
end

-- Wanted ------------------------------------------------------------------------------------

local wanted: { [number]: Fighter } = {}

function SeaEvents.release(sea: number): Fighter
	local homes: { string } = {}
	for _, id in Islands.Order do
		if Islands.Islands[id].Sea == sea then
			table.insert(homes, id)
		end
	end
	local id = homes[math.random(1, #homes)]
	local island = Islands.Islands[id]
	local camp = island.Camps[math.random(1, 2)]
	local position = Land.camp(island, camp)
	local mob = Mobs.spawn({
		Def = "Berserkr", Level = island.Level + 20, Position = position, Home = position, Leash = 150,
	})
	wanted[sea] = mob
	Net.noticeAll("WantedSeen", { island = { "Island", id } }, "Danger")
	Net.all("World", "Wanted", sea, id, position, os.time() + Sea.Wanted.StaySeconds)
	task.delay(Sea.Wanted.StaySeconds, function()
		if wanted[sea] == mob then
			wanted[sea] = nil
			if Fighters.Mobs[mob.Id] then
				Mobs.remove(mob)
			end
			Net.all("World", "Wanted", sea, nil)
		end
	end)
	return mob
end

function SeaEvents.init()
	Progress.Killed:Connect(function(player: Player, mob: Fighter)
		if mob.Event then
			Progress.addShards(player, mob.Event.Shards / mob.Event.Count * (1 + SeaEvents.danger(mob.Pos) * 0.25))
			Progress.count(player, "SeaKills", 1)
		elseif mob.Def.Wanted then
			Progress.addShards(player, Sea.Wanted.Shards)
			Progress.addGold(player, Formula.questGold(mob.Level) * Sea.Wanted.Gold)
			Progress.count(player, "Wanted", 1)
			Net.notice(player, "WantedDown", { shards = Sea.Wanted.Shards }, "Good")
		end
	end)
	Mobs.Died:Connect(function(mob: Fighter)
		for sea, champion in wanted do
			if champion == mob then
				wanted[sea] = nil
				Net.all("World", "Wanted", sea, nil)
			end
		end
	end)
end

function SeaEvents.start()
	while not workspace:GetAttribute("WorldReady") do
		task.wait(1)
	end
	task.spawn(function()
		task.wait(Sea.Wanted.FirstSeconds)
		while true do
			for sea = 1, #Islands.Seas do
				local here = false
				for player in Fighters.Players do
					local profile = Profiles.get(player)
					here = here or (profile ~= nil and profile.Sea == sea)
				end
				if here and not wanted[sea] then
					SeaEvents.release(sea)
				end
			end
			task.wait(Sea.Wanted.EverySeconds)
		end
	end)

	-- Monsters chew on boats that sit next to them.
	task.spawn(function()
		while true do
			task.wait(1)
			for _, boat in table.clone(Boats.Active) do
				for _, mob in Fighters.Mobs do
					if mob.Sea and (mob.Pos - boat.Root.Position).Magnitude < 40 + mob.Size then
						Boats.hurt(boat, boat.MaxHealth * 0.02 + mob.Power * 0.5)
						break
					end
				end
			end
		end
	end)

	local busy: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(player)
		busy[player] = nil
	end)
	while true do
		task.wait(Sea.RollSeconds)
		for owner, boat in Boats.Active do
			local driver = boat.Driver
			local position = boat.Root.Position
			local _, shore = Land.nearest(position)
			if driver and shore > Sea.OpenWater and (busy[owner] or 0) < os.clock() and math.random() > Sea.Calm then
				local profile = Profiles.get(driver)
				local event = SeaEvents.pick(if profile then profile.Level else 1, SeaEvents.danger(position), math.random())
				if event then
					busy[owner] = os.clock() + event.Seconds
					SeaEvents.begin(driver, event, position)
				end
			end
		end
	end
end

return SeaEvents
