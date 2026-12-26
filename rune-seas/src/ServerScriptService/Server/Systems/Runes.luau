--!strict
-- Everything about owning runes: the dealer, the caster, wild runes, the bag, carving.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Characters = require(script.Parent.Characters)
local Fighters = require(Server.Combat.Fighters)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Glyphs = require(ReplicatedStorage.Shared.Glyphs)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Kinds = require(Server.Combat.Kinds)
local Land = require(ReplicatedStorage.Shared.Land)
local Net = require(Server.Net)
local Passes = require(Server.Passes)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Stock = require(ReplicatedStorage.Shared.Stock)
local Types = require(ReplicatedStorage.Shared.Types)
local World = require(script.Parent.World)

type Profile = Types.Profile
type Wild = { Id: string, Island: string, Position: Vector3, Model: Model, Ends: number }

local Runes = {
	Wild = {} :: { Wild },
}

function Runes.capacity(player: Player): number
	return Game.StorageBase + (if Passes.has(player, "DeepPockets") then Game.StoragePassBonus else 0)
end

function Runes.stored(profile: Profile): number
	local count = 0
	for _, amount in profile.RuneBag do
		count += amount
	end
	return count
end

-- Puts a rune in the bag. Fails when the bag is full or already holds one.
function Runes.store(player: Player, id: string): (boolean, string?)
	local profile = Profiles.get(player)
	if not profile then
		return false, "Error"
	elseif (profile.RuneBag[id] or 0) >= Game.RuneCopies then
		return false, "RuneHeld"
	elseif Runes.stored(profile) >= Runes.capacity(player) then
		return false, "BagFull"
	end
	profile.RuneBag[id] = (profile.RuneBag[id] or 0) + 1
	Profiles.touch(player, "RuneBag")
	return true, nil
end

function Runes.take(player: Player, id: string): boolean
	local profile = Profiles.get(player)
	if not profile or (profile.RuneBag[id] or 0) < 1 then
		return false
	end
	local left = profile.RuneBag[id] - 1
	profile.RuneBag[id] = if left > 0 then left else nil
	Profiles.touch(player, "RuneBag")
	return true
end

local function carve(player: Player, id: string): (boolean, string, any?)
	local profile = Profiles.get(player)
	local fighter = Fighters.of(player)
	if not profile or not fighter or not RuneConfig.Runes[id] then
		return false, "Error"
	elseif profile.Rune == id then
		return false, "AlreadyOwned"
	elseif (fighter.TagUntil or 0) > os.clock() then
		return false, "InCombat"
	elseif not profile.PermRunes[id] and not Runes.take(player, id) then
		return false, "Error"
	end
	if fighter.Travel then
		Kinds.endTravel(fighter)
	end
	if fighter.Form then
		Kinds.endForm(fighter)
	end
	profile.Rune = id
	Profiles.touch(player, "Rune")
	Characters.refresh(player)
	Characters.hold(player, 2)
	local root = fighter.Root
	if root then
		Net.near(root.Position, 300, "Fx", "Carve", fighter.Id, id)
	end
	return true, "Carved", { rune = { "Rune", id } }
end

-- Wild runes ---------------------------------------------------------------------------

local function pillar(id: string, position: Vector3): Model
	local rune = RuneConfig.Runes[id]
	local model = Instance.new("Model")
	model.Name = "WildRune"
	local stone = Instance.new("Part")
	stone.Name = "Stone"
	stone.Size = Vector3.new(3.2, 4.4, 0.9)
	stone.CFrame = CFrame.new(position + Vector3.new(0, 3.4, 0))
	stone.Anchored = true
	stone.CanCollide = false
	stone.Material = Enum.Material.Slate
	stone.Color = Color3.fromRGB(72, 74, 84)
	stone.Parent = model
	for _, stroke in Glyphs[id] do
		local a = Vector3.new((0.5 - stroke[1]) * 2.4, (0.5 - stroke[2]) * 3, 0)
		local b = Vector3.new((0.5 - stroke[3]) * 2.4, (0.5 - stroke[4]) * 3, 0)
		local line = Instance.new("Part")
		line.Name = "Stroke"
		line.Size = Vector3.new(0.24, 0.24, (b - a).Magnitude + 0.2)
		line.CFrame = stone.CFrame * CFrame.lookAt((a + b) / 2, b, if math.abs((b - a).Unit.Y) > 0.95 then Vector3.new(1, 0, 0) else Vector3.new(0, 1, 0))
		line.Size = Vector3.new(0.24, if math.abs((b - a).Unit.Y) > 0.95 then 1.1 else 0.24, line.Size.Z)
		line.Anchored = true
		line.CanCollide = false
		line.Material = Enum.Material.Neon
		line.Color = rune.Color
		line.Parent = model
	end
	local light = Instance.new("PointLight")
	light.Color = rune.Color
	light.Range = 22
	light.Brightness = 3
	light.Parent = stone
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Pick"
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = Shop.WildRune.PickReach
	prompt.RequiresLineOfSight = false
	prompt.ObjectText = "Rune"
	prompt.ActionText = "Take"
	prompt.Parent = stone
	model.PrimaryPart = stone
	model:SetAttribute("Rune", id)
	return model
end

local function announce(player: Player?)
	local list = {}
	for _, wild in Runes.Wild do
		table.insert(list, { wild.Id, wild.Island, wild.Position, wild.Ends })
	end
	if player then
		Net.send(player, "World", "Wild", list)
	else
		Net.all("World", "Wild", list)
	end
end

local function removeWild(wild: Wild)
	local index = table.find(Runes.Wild, wild)
	if index then
		table.remove(Runes.Wild, index)
		wild.Model:Destroy()
		announce()
	end
end

function Runes.drop(sea: number): Wild
	local homes: { string } = {}
	for _, id in Islands.Order do
		if Islands.Islands[id].Sea == sea then
			table.insert(homes, id)
		end
	end
	local islandId = homes[math.random(1, #homes)]
	local island = Islands.Islands[islandId]
	-- Somewhere on dry land, away from the town.
	local position = Land.camp(island, island.Camps[1])
	for _ = 1, 40 do
		local x, z = Land.offset(math.random() * 360, island.Radius * (0.25 + math.random() * 0.5))
		local height = Land.height(island, island.X + x, island.Z + z)
		if height and height > Land.base(island) + 5 then
			local spot = Vector3.new(island.X + x, height, island.Z + z)
			if (spot - Land.town(island)).Magnitude > island.Town.Radius + 25 then
				position = spot
				break
			end
		end
	end
	local id = Stock.roll(Shop.WildRune.Odds :: any, math.random(), math.random())
	local model = pillar(id, position)
	local wild: Wild = { Id = id, Island = islandId, Position = position, Model = model, Ends = os.time() + Shop.WildRune.DespawnSeconds }
	local prompt = (model.PrimaryPart :: BasePart):FindFirstChild("Pick") :: ProximityPrompt
	prompt.Triggered:Connect(function(player: Player)
		Runes.pick(player, wild)
	end)
	model.Parent = workspace
	table.insert(Runes.Wild, wild)
	announce()
	Net.noticeAll("RuneFell", { sea = { "Sea", Islands.Seas[sea].Id } }, "Drop")
	task.delay(Shop.WildRune.DespawnSeconds, removeWild, wild)
	return wild
end

function Runes.pick(player: Player, wild: Wild): boolean
	local fighter = Fighters.of(player)
	if not fighter or not Fighters.alive(fighter) or not table.find(Runes.Wild, wild) then
		return false
	end
	if (Fighters.position(fighter) - wild.Position).Magnitude > Shop.WildRune.PickReach + 12 then
		return false
	end
	local ok, why = Runes.store(player, wild.Id)
	if not ok then
		Net.notice(player, why or "Error", nil, "Bad")
		return false
	end
	removeWild(wild)
	Progress.count(player, "RunesFound", 1)
	Net.notice(player, "RuneFound", { rune = { "Rune", wild.Id } }, "Drop")
	return true
end

function Runes.init()
	Net.handle("DealerBuy", function(player: Player, id: any)
		local profile = Profiles.get(player)
		local rune = if type(id) == "string" then RuneConfig.Runes[id] else nil
		if not profile or not rune then
			return false, "Error"
		elseif not World.near(player, "Dealer") then
			return false, "TooFar"
		elseif not table.find(Stock.at(os.time()), id) then
			return false, "SoldOut"
		elseif profile.Gold < rune.Price then
			return false, "NoGold"
		end
		local ok, why = Runes.store(player, id)
		if not ok then
			return false, why
		end
		Progress.pay(player, rune.Price)
		return true, "Bought", { item = { "Rune", id } }
	end)

	Net.handle("CastRune", function(player: Player)
		local profile = Profiles.get(player)
		if not profile then
			return false, "Error"
		elseif not World.near(player, "Gacha") then
			return false, "TooFar"
		elseif profile.Level < Shop.Gacha.MinLevel then
			return false, "NeedLevel", { level = Shop.Gacha.MinLevel }
		elseif (profile.Timers.Gacha or 0) > os.time() then
			return false, "NotYet"
		elseif Runes.stored(profile) >= Runes.capacity(player) then
			return false, "BagFull"
		end
		local price = Formula.gachaPrice(profile.Level)
		if profile.Gold < price then
			return false, "NoGold"
		end
		-- A rune that is already in the bag is rolled again, so gold never buys nothing.
		local id = ""
		for _ = 1, 60 do
			id = Stock.roll(Shop.Gacha.Odds :: any, math.random(), math.random())
			if not profile.RuneBag[id] then
				break
			end
		end
		local ok, why = Runes.store(player, id)
		if not ok then
			return false, why
		end
		Progress.pay(player, price)
		profile.Timers.Gacha = os.time() + Shop.Gacha.CooldownSeconds
		Profiles.touch(player, "Timers")
		return true, "CastResult", { rune = { "Rune", id } }, id
	end)

	Net.handle("Carve", function(player: Player, id: any)
		if type(id) ~= "string" then
			return false, "Error"
		end
		return carve(player, id)
	end)

	Profiles.Loaded:Connect(function(player: Player)
		announce(player)
	end)
end

function Runes.start()
	while not workspace:GetAttribute("WorldReady") do
		task.wait(1)
	end
	task.wait(Shop.WildRune.FirstSeconds)
	while true do
		for sea = 1, #Islands.Seas do
			if #Players:GetPlayers() > 0 then
				Runes.drop(sea)
			end
		end
		local weekday = os.date("!*t").wday
		task.wait(if weekday == 1 or weekday == 7 then Shop.WildRune.WeekendSeconds else Shop.WildRune.EverySeconds)
	end
end

return Runes
