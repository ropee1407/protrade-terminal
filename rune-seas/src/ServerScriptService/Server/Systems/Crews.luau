--!strict
-- Crews: a name, a leader, up to twelve members, saved in their own store.
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local TextService = game:GetService("TextService")

local Server = script.Parent.Parent
local Characters = require(script.Parent.Characters)
local Check = require(Server.Check)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local Save = require(ServerScriptService.ServerConfigs.SaveConfig)

type Crew = { Name: string, Leader: number, Members: { [string]: string } }

local Crews = {}

local store: DataStore? = nil
local invites: { [Player]: { Crew: string, Until: number } } = {}

-- UpdateAsync with a few retries. Returns ok and the stored value.
local function update(key: string, change: (Crew?) -> Crew?): (boolean, Crew?)
	local target = store
	if not target then
		return false, nil
	end
	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return target:UpdateAsync(key, change :: any)
		end)
		if ok then
			return true, result :: any
		end
		warn("Crew store failed:", result)
		task.wait(attempt)
	end
	return false, nil
end

local function keyOf(name: string): string
	return string.lower((string.gsub(name, "%s+", " ")))
end

local function count(crew: Crew): number
	local total = 0
	for _ in crew.Members do
		total += 1
	end
	return total
end

local function join(player: Player, name: string)
	local profile = Profiles.get(player)
	if profile then
		profile.Crew = name
		Profiles.touch(player, "Crew")
		Characters.refresh(player)
	end
end

local function leave(player: Player, name: string)
	update(keyOf(name), function(crew)
		if not crew then
			return nil
		end
		crew.Members[tostring(player.UserId)] = nil
		if crew.Leader == player.UserId then
			local heir = next(crew.Members)
			crew.Leader = if heir then tonumber(heir) :: number else 0
		end
		return crew
	end)
	join(player, "")
end

function Crews.init()
	Net.handle("CrewCreate", function(player: Player, text: any)
		local profile = Profiles.get(player)
		local wanted = Check.text(text, 20)
		if not profile or profile.Crew ~= "" then
			return false, "Error"
		end
		wanted = wanted and string.match(wanted, "^%s*(.-)%s*$")
		if not wanted or #wanted < 3 or not string.match(wanted, "^[%w ]+$") then
			return false, "CrewNameBad"
		end
		-- Player-written text must pass Roblox's filter unchanged before others see it.
		local filtered, clean = pcall(function()
			return TextService:FilterStringAsync(wanted :: string, player.UserId):GetNonChatStringForBroadcastAsync()
		end)
		local name: string = wanted
		if not filtered or clean ~= name then
			return false, "CrewNameBad"
		end
		local mine = false
		local ok = update(keyOf(name), function(crew)
			if crew and count(crew) > 0 then
				mine = false
				return nil
			end
			mine = true
			return { Name = name, Leader = player.UserId, Members = { [tostring(player.UserId)] = player.Name } }
		end)
		if not ok then
			return false, "TryLater"
		elseif not mine then
			return false, "CrewNameTaken"
		end
		join(player, name)
		return true, "CrewMade", { name = name }
	end, 0.2, 2)

	Net.handle("CrewInvite", function(player: Player, other: any)
		local profile = Profiles.get(player)
		local target = Check.player(other)
		local theirs = target and Profiles.get(target)
		if not profile or profile.Crew == "" or not target or target == player or not theirs then
			return false, "Error"
		elseif theirs.Crew ~= "" then
			return false, "HasCrew"
		end
		invites[target] = { Crew = profile.Crew, Until = os.clock() + 60 }
		Net.send(target, "World", "CrewInvite", profile.Crew, player.DisplayName)
		return true, "InviteSent"
	end)

	Net.handle("CrewAccept", function(player: Player)
		local profile = Profiles.get(player)
		local invite = invites[player]
		invites[player] = nil
		if not profile or not invite or invite.Until < os.clock() or profile.Crew ~= "" then
			return false, "Error"
		end
		local joined = false
		local ok = update(keyOf(invite.Crew), function(crew)
			joined = crew ~= nil and count(crew) > 0 and count(crew) < Game.CrewSize
			if not joined or not crew then
				return nil
			end
			crew.Members[tostring(player.UserId)] = player.Name
			return crew
		end)
		if not ok then
			return false, "TryLater"
		elseif not joined then
			return false, "CrewFull"
		end
		join(player, invite.Crew)
		return true, "CrewJoined", { name = invite.Crew }
	end)

	Net.handle("CrewLeave", function(player: Player)
		local profile = Profiles.get(player)
		if not profile or profile.Crew == "" then
			return false, "Error"
		end
		leave(player, profile.Crew)
		return true, "CrewLeft"
	end, 0.5, 2)

	Net.handle("CrewKick", function(player: Player, userId: any)
		local profile = Profiles.get(player)
		if not profile or profile.Crew == "" or type(userId) ~= "string" or userId == tostring(player.UserId) then
			return false, "Error"
		end
		local removed = false
		update(keyOf(profile.Crew), function(crew)
			removed = crew ~= nil and crew.Leader == player.UserId and crew.Members[userId] ~= nil
			if not removed or not crew then
				return nil
			end
			crew.Members[userId] = nil
			return crew
		end)
		local target = Players:GetPlayerByUserId(tonumber(userId) or 0)
		if removed and target then
			join(target, "")
		end
		return removed, if removed then "CrewKicked" else "Error"
	end)

	Net.handle("CrewView", function(player: Player)
		local profile = Profiles.get(player)
		if not profile or profile.Crew == "" or not store then
			return false, "Error"
		end
		local target = store :: DataStore
		local ok, crew = pcall(function()
			return target:GetAsync(keyOf(profile.Crew))
		end)
		if not ok or not crew then
			return false, "TryLater"
		end
		return true, nil, nil, crew
	end, 0.5, 3)

	-- A member who was removed while offline finds out on the next visit.
	Profiles.Loaded:Connect(function(player: Player, profile: any)
		if profile.Crew ~= "" and store then
			local target = store :: DataStore
			local ok, crew: any = pcall(function()
				return target:GetAsync(keyOf(profile.Crew))
			end)
			if ok and (not crew or not crew.Members[tostring(player.UserId)]) then
				join(player, "")
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		invites[player] = nil
	end)
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Save.CrewStore)
	end)
	if ok then
		store = result
	else
		warn("Crews are off, DataStore is not available:", result)
	end
end

return Crews
