--!strict
-- Taking and dropping quests. Progress counts the kills and pays.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local QuestList = require(ReplicatedStorage.Shared.Quests)
local World = require(script.Parent.World)

local Quests = {}

function Quests.init()
	Net.handle("TakeQuest", function(player: Player, id: any)
		local profile = Profiles.get(player)
		local quest = if type(id) == "string" then QuestList.All[id] else nil
		if not profile or not quest then
			return false, "Error"
		end
		if World.near(player, "Quest") ~= quest.Island then
			return false, "TooFar"
		end
		if profile.Level < quest.Level then
			return false, "NeedLevel", { level = quest.Level }
		end
		profile.Quest = { Id = quest.Id, Count = 0 }
		Profiles.touch(player, "Quest")
		return true, "QuestTaken"
	end)
	Net.handle("DropQuest", function(player: Player)
		local profile = Profiles.get(player)
		if not profile then
			return false, "Error"
		end
		profile.Quest = nil
		Profiles.touch(player, "Quest")
		return true
	end)
	Net.handle("SetHome", function(player: Player)
		local profile = Profiles.get(player)
		local island = World.near(player, "Quest")
		if not profile or not island then
			return false, "TooFar"
		end
		profile.Home = island
		profile.Sea = Islands.Islands[island].Sea
		Profiles.touch(player, "Home", "Sea")
		return true, "HomeSet"
	end)
end

return Quests
