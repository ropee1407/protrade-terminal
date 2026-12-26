--!strict
-- Top players by level and bounty, kept in ordered stores, plus the player list values.
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local Server = script.Parent.Parent
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local Save = require(ServerScriptService.ServerConfigs.SaveConfig)

local Boards = {
	Top = { Level = {}, Bounty = {} } :: { [string]: { { Name: string, Value: number } } },
}

local names: { [number]: string } = {}

local function nameOf(userId: number): string
	if not names[userId] then
		local ok, name = pcall(function()
			return Players:GetNameFromUserIdAsync(userId)
		end)
		names[userId] = if ok then name else "?"
	end
	return names[userId]
end

local function valueOf(profile: any, board: string): number
	return if board == "Level" then profile.Level else math.max(profile.Bounty.Raider, profile.Bounty.Einherjar)
end

local function push(player: Player)
	local profile = Profiles.get(player)
	if not profile then
		return
	end
	for board, storeName in Save.BoardStores :: { [string]: string } do
		local value = valueOf(profile, board)
		if value > 0 then
			local ok, problem = pcall(function()
				DataStoreService:GetOrderedDataStore(storeName):SetAsync(tostring(player.UserId), value)
			end)
			if not ok then
				warn("Board not updated:", problem)
			end
		end
	end
end

local function refresh()
	for board, storeName in Save.BoardStores :: { [string]: string } do
		local ok, page = pcall(function()
			return DataStoreService:GetOrderedDataStore(storeName):GetSortedAsync(false, Save.BoardSize):GetCurrentPage()
		end)
		if ok then
			local list = {}
			for _, entry in page do
				table.insert(list, { Name = nameOf(tonumber(entry.key) or 0), Value = entry.value })
			end
			Boards.Top[board] = list
		end
	end
end

function Boards.init()
	Net.handle("Boards", function()
		return true, nil, nil, Boards.Top
	end, 0.5, 3)
	Profiles.Loaded:Connect(function(player: Player)
		local stats = Instance.new("Folder")
		stats.Name = "leaderstats"
		for _, name in { "Level", "Bounty" } do
			local value = Instance.new("IntValue")
			value.Name = name
			value.Value = (player:GetAttribute(name) :: number?) or 0
			player:GetAttributeChangedSignal(name):Connect(function()
				value.Value = (player:GetAttribute(name) :: number?) or 0
			end)
			value.Parent = stats
		end
		stats.Parent = player
	end)
	Profiles.Leaving:Connect(function(player: Player)
		push(player)
	end)
end

function Boards.start()
	while true do
		for _, player in Players:GetPlayers() do
			push(player)
			task.wait(0.5)
		end
		refresh()
		task.wait(Save.BoardRefresh)
	end
end

return Boards
