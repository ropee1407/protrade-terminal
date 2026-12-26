--!strict
-- Player data. ProfileStore handles session locks, retries and autosaves; systems
-- change the plain table returned by get() and call touch() so the client sees it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Net = require(script.Parent.Net)
local ProfileStore = require(ServerScriptService.Vendor.ProfileStore) :: any
local Save = require(ServerScriptService.ServerConfigs.SaveConfig)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

type Profile = Types.Profile

local VERSION = 1

local TEMPLATE: Profile = {
	Version = VERSION,
	Level = 1, XP = 0, Gold = 0, Shards = 0, Points = 0,
	Stats = { Strike = 0, Guard = 0, Blade = 0, Ranged = 0, Rune = 0 },
	Rune = "", RuneBag = {}, PermRunes = {}, Awakened = {},
	Mastery = {},
	Owned = { Style = { Fist = true }, Blade = {}, Ranged = {}, Accessory = {} },
	Equip = { Style = "Fist", Blade = "", Ranged = "", Accessory = "" },
	Abilities = {}, AuraXP = 0, InstinctXP = 0,
	Race = "", RaceRank = 1, RaceCount = 0,
	Side = "Raider", Bounty = { Raider = 0, Einherjar = 0 },
	Home = "Hearthhaven", Sea = 1,
	Bosses = {}, Counters = {}, Titles = {}, Title = "",
	Boats = {}, Materials = {}, Timers = {}, Chip = "", Codes = {},
	Settings = { Lang = "", PvP = false, Sound = true, Shake = true },
	Crew = "", Receipts = {},
}

-- Index = version found in the save; the step brings it to index + 1.
local MIGRATIONS: { [number]: (data: any) -> () } = {}

local Profiles = {
	Loaded = Signal.new(),
	Leaving = Signal.new(),
}

local store: any = nil
local open: { [Player]: any } = {}
local dirty: { [Player]: { [string]: boolean } } = {}

function Profiles.get(player: Player): Profile?
	local profile = open[player]
	return if profile then profile.Data else nil
end

function Profiles.touch(player: Player, ...: string)
	local keys = dirty[player]
	if keys then
		for index = 1, select("#", ...) do
			keys[(select(index, ...))] = true
		end
	end
end

-- Saves now. Used after purchases and trades.
function Profiles.save(player: Player)
	local profile = open[player]
	if profile then
		profile:Save()
	end
end

-- Saves and waits until the DataStore confirms; true once the data is safe.
function Profiles.saveAndWait(player: Player, isSaved: (saved: any) -> boolean): boolean
	local profile = open[player]
	if not profile then
		return false
	end
	if isSaved(profile.LastSavedData) then
		return true
	end
	profile:Save()
	local deadline = os.clock() + 30
	while os.clock() < deadline and profile:IsActive() do
		if isSaved(profile.LastSavedData) then
			return true
		end
		task.wait(0.25)
	end
	return isSaved(profile.LastSavedData)
end

local function load(player: Player)
	local profile = store:StartSessionAsync("Player_" .. player.UserId, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})
	if not profile then
		-- Never play on an empty profile: saving it could replace the real one.
		player:Kick("Your save is still busy. Please rejoin in a minute. / เซฟยังไม่พร้อม โปรดเข้าใหม่ในอีกสักครู่")
		return
	end
	profile:AddUserId(player.UserId)
	profile:Reconcile()
	local data = profile.Data
	while data.Version < VERSION do
		local step = MIGRATIONS[data.Version]
		assert(step, "No migration from save version " .. tostring(data.Version))
		step(data)
		data.Version += 1
	end
	profile.OnSessionEnd:Connect(function()
		open[player] = nil
		dirty[player] = nil
		player:Kick("Your save was opened somewhere else. / เซฟของคุณถูกเปิดจากที่อื่น")
	end)
	if player.Parent ~= Players then
		profile:EndSession()
		return
	end
	open[player] = profile
	dirty[player] = {}
	Profiles.Loaded:Fire(player, data)
	Net.send(player, "State", data, true)
end

local function leave(player: Player)
	local profile = open[player]
	if profile then
		Profiles.Leaving:Fire(player, profile.Data)
		open[player] = nil
		dirty[player] = nil
		profile:EndSession()
	end
end

function Profiles.start()
	store = ProfileStore.New(if RunService:IsStudio() then Save.StudioStoreName else Save.StoreName, TEMPLATE)
	Players.PlayerAdded:Connect(load)
	Players.PlayerRemoving:Connect(leave)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	task.spawn(function()
		while true do
			task.wait(0.1)
			for player, keys in dirty do
				if next(keys) then
					local data = Profiles.get(player) :: any
					local changed: { [string]: any } = {}
					local gone: { string } = {}
					for key in keys do
						if data[key] == nil then
							table.insert(gone, key)
						else
							changed[key] = data[key]
						end
					end
					dirty[player] = {}
					Net.send(player, "State", changed, false, gone)
				end
			end
		end
	end)
end

return Profiles
