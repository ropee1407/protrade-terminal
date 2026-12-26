-- The bigger systems: seas, raids, awakening, PvP, crews, trades, receipts, saves.
Harness.server()
local Systems = "ServerScriptService/Server/Systems/"
local Fighters = Harness.module("ServerScriptService/Server/Combat/Fighters")
local Damage = Harness.module("ServerScriptService/Server/Combat/Damage")
local Mobs = Harness.module(Systems .. "Mobs")
local Boats = Harness.module(Systems .. "Boats")
local SeaEvents = Harness.module(Systems .. "SeaEvents")
local Characters = Harness.module(Systems .. "Characters")
local Runes = Harness.module(Systems .. "Runes")
local Trades = Harness.module(Systems .. "Trades")
local Store = Harness.module(Systems .. "Store")
local Profiles = Harness.module("ServerScriptService/Server/Profiles")
local Raid = Harness.module("ReplicatedStorage/Configs/RaidConfig")
local Races = Harness.module("ReplicatedStorage/Configs/RaceConfig")
local Land = Harness.module("ReplicatedStorage/Shared/Land")
local Islands = Harness.module("ReplicatedStorage/Configs/IslandConfig")
local call, act, equal = Harness.call, Harness.act, Harness.equal

local function strong(level)
	return function(profile)
		profile.Level = level
		profile.Gold = 1e8
		profile.Race = "Midgarder"
		profile.Stats = { Strike = 0, Guard = level, Blade = 0, Ranged = 0, Rune = level * 2 }
	end
end
local ana, anaData = Harness.player("Ana", strong(1000))
local bo, boData = Harness.player("Bo", strong(1000))
local function kill(mob, by)
	for _ = 1, 400 do
		if not Fighters.Mobs[mob.Id] then return end
		Damage.apply(Harness.fighter(by), mob, { Amount = mob.MaxHealth, Class = "Style", Id = "Fist" })
	end
	error("could not kill " .. mob.DefId)
end

Harness.test("a boat is bought, driven and sunk", function()
	Harness.visit(ana, "Shipwright", "Hearthhaven")
	equal(call(ana, "BuyBoat", "Karve"), true)
	equal(select(2, call(ana, "BuyBoat", "Karve")), "AlreadyOwned")
	equal(call(ana, "CallBoat", "Drakkar"), false)
	local boat = Boats.Active[ana]
	assert(boat and boat.Model.Parent, "no boat came")
	local ground = Land.height(Islands.Islands.Hearthhaven, boat.Root.Position.X, boat.Root.Position.Z)
	assert(ground == nil or ground < -1, "the boat is on land at height " .. tostring(ground))
	assert(boat.Root.Anchored, "an empty boat must stay put")
	boat.Model.Helm:Sit(ana.Character.Humanoid)
	Roblox.advance(0.3)
	equal(boat.Root.Anchored, false)
	equal(boat.Root:GetNetworkOwner(), ana)
	equal(Boats.under(ana), boat)
	for step = 1, 10 do
		boat.Model:PivotTo(CFrame.new(boat.Root.Position + Vector3.new(0, 0, 100)))
		Roblox.advance(2)
	end
	assert((anaData.Counters.Sailed or 0) >= 900, "sailed " .. tostring(anaData.Counters.Sailed))
	Boats.hurt(boat, 1e9)
	equal(Boats.Active[ana], nil)
	Roblox.advance(1)
end)

Harness.test("every shipwright's berth is on open water", function()
	for _, npc in Harness.module(Systems .. "World").Npcs do
		if npc.Kind == "Shipwright" then
			for userId = 0, 5 do
				local spot = Boats.berth(npc.Island, userId, 15)
				local pier = Land.pier(Islands.Islands[npc.Island])
				local height = Boats.depth(npc.Island, spot)
				assert(height < -4, npc.Island .. " berth " .. userId .. " at height " .. height)
				assert((spot - pier).Magnitude < 200, npc.Island .. " berth is far from the pier")
			end
		end
	end
end)

Harness.test("sea events appear, hurt and pay", function()
	local middle = Vector3.new(1500, 3, -1800)
	Harness.move(ana, middle)
	for _, id in { "Nykr", "RaiderLongship", "Hafgufa" } do
		local Sea = Harness.module("ReplicatedStorage/Configs/SeaConfig")
		for _, event in Sea.Events do
			if event.Mob == id then
				local shards = anaData.Shards
				local group = SeaEvents.begin(ana, event, middle)
				equal(#group, event.Count)
				Roblox.advance(3)
				for _, mob in group do kill(mob, ana) end
				Roblox.advance(0.5)
				assert(anaData.Shards > shards, id .. " paid nothing")
			end
		end
	end
	equal(anaData.Bosses.Hafgufa, 1)
	assert(anaData.Titles.KrakenBreaker, "no title for the Hafgufa")
end)

Harness.test("the wanted champion comes and pays", function()
	local mob = SeaEvents.release(1)
	Harness.move(ana, mob.Pos + Vector3.new(0, 5, 10))
	Roblox.advance(1)
	kill(mob, ana)
	Roblox.advance(0.5)
	equal(anaData.Counters.Wanted, 1)
end)

Harness.test("seas open by level and boss", function()
	Harness.visit(ana, "SeaGuide", "DrownedBastion")
	equal(select(2, call(ana, "Travel", 3)), "NeedLevel")
	equal(select(2, call(ana, "Travel", 2)), "NeedBoss")
	anaData.Bosses.DeepJarl = 1
	equal(call(ana, "Travel", 2), true)
	Roblox.advance(2)
	equal(anaData.Sea, 2)
	equal(Land.seaAt(Fighters.position(Harness.fighter(ana))), 2)
end)

Harness.test("a raid: chip, friends, five waves, shards, awakening", function()
	boData.Bosses.DeepJarl = 1
	Harness.visit(ana, "RaidSage", "Rimehold")
	Harness.visit(bo, "RaidSage", "Rimehold")
	equal(select(2, call(ana, "StartRaid")), "NoChip")
	anaData.Rune = "Thor"
	equal(call(ana, "BuyChip", "Thor"), true)
	equal(select(2, call(ana, "BuyChip", "Thor")), "ChipHeld")
	equal(select(2, call(ana, "AwakenMove", "Z")), "NeedRaid")
	equal(call(ana, "StartRaid"), true)
	local invite = Harness.got(bo, "World", "RaidInvite")
	assert(invite, "Bo was not asked")
	equal(call(bo, "JoinRaid", invite.Args[2]), true)
	Roblox.advance(Raid.JoinSeconds + 6)
	local shards = anaData.Shards
	for wave = 1, 5 do
		local seen = 0
		for _ = 1, 40 do
			for _, mob in Fighters.Mobs do
				if mob.GroundY then
					seen += 1
					equal(mob.Element, "lightning")
					Harness.move(ana, mob.Pos + Vector3.new(0, 4, 6))
					Damage.apply(Harness.fighter(bo), mob, { Amount = mob.MaxHealth * 0.2 })
					kill(mob, ana)
				end
			end
			if seen > 0 then break end
			Roblox.advance(0.5)
		end
		assert(seen > 0, "wave " .. wave .. " was empty")
		Roblox.advance(4.5)
	end
	equal(anaData.Counters.Raids, 1)
	equal(anaData.Counters.Raid_Thor, 1)
	assert(anaData.Shards >= shards + 1000, "shards " .. anaData.Shards - shards)
	equal(boData.Counters.Raids, 1, "Bo's raid")
	Roblox.advance(6)
	Harness.visit(ana, "RaidSage", "Rimehold")
	anaData.Shards = 20000
	equal(call(ana, "AwakenMove", "Z"), true)
	equal(select(2, call(ana, "AwakenMove", "Z")), "AlreadyOwned")
	equal(anaData.Shards, 19500)
	local Skills = Harness.module("ServerScriptService/Server/Combat/Skills")
	assert(Skills.move(anaData, "Rune", "Thor", "Z").Awakened, "Z is not awakened")
end)

Harness.test("an abandoned raid closes and frees its room", function()
	anaData.Timers.Chip = 0
	equal(call(ana, "BuyChip", "Loki"), true)
	equal(call(ana, "StartRaid"), true)
	Roblox.advance(Raid.JoinSeconds + 8)
	ana.Character.Humanoid.Health = 0
	Roblox.advance(8)
	for _, mob in Fighters.Mobs do assert(not mob.GroundY, "raid monsters were left behind") end
	anaData.Timers.Chip = 0
	Harness.visit(ana, "RaidSage", "Rimehold")
	equal(call(ana, "BuyChip", "Loki"), true)
	equal(call(ana, "StartRaid"), true)
	Roblox.advance(1)
	Harness.move(ana, Vector3.new(14000, 60, 0))
	Roblox.advance(40)
	ana.Character.Humanoid.Health = 0
	Roblox.advance(8)
end)

local wild = Vector3.new(14000, 60, 20)
Harness.test("PvP needs both sides willing, and respects sides and towns", function()
	Harness.move(ana, wild)
	Harness.move(bo, wild + Vector3.new(0, 0, 8))
	Roblox.advance(4)
	local a, b = Harness.fighter(ana), Harness.fighter(bo)
	equal(Damage.apply(a, b, { Amount = 100 }), 0, "off by default")
	call(ana, "SetSetting", "PvP", true)
	equal(Damage.apply(a, b, { Amount = 100 }), 0, "one side only")
	call(bo, "SetSetting", "PvP", true)
	assert(Damage.apply(a, b, { Amount = 100 }) > 0, "both agreed")
	equal(select(2, call(bo, "SetSetting", "PvP", false)), "InCombat")
	a.Side, b.Side = "Einherjar", "Einherjar"
	equal(Damage.apply(a, b, { Amount = 100 }), 0, "two Einherjar")
	a.Side, b.Side = "Raider", "Raider"
	Harness.move(bo, Land.town(Islands.Islands.Rimehold) + Vector3.new(0, 4, 0))
	equal(Damage.apply(a, b, { Amount = 100 }), 0, "town is safe")
	Harness.move(bo, wild + Vector3.new(0, 0, 8))
end)

Harness.test("bounty is paid once per rival per quarter hour", function()
	local a, b = Harness.fighter(ana), Harness.fighter(bo)
	Damage.apply(a, b, { Amount = 1e9 })
	Roblox.advance(0.5)
	local first = anaData.Bounty.Raider
	assert(first > 0, "no bounty")
	equal(anaData.Counters.PlayerKills, 1, "one death, one kill")
	Roblox.advance(8)
	Harness.move(bo, wild + Vector3.new(0, 0, 8))
	Harness.move(ana, wild)
	Roblox.advance(4)
	b = Harness.fighter(bo)
	assert(Damage.apply(a, b, { Amount = 1e9 }) > 0, "second fight did not start")
	Roblox.advance(0.5)
	equal(anaData.Counters.PlayerKills, 2)
	equal(anaData.Bounty.Raider, first, "farming the same friend must not pay")
	Roblox.advance(8)
end)

Harness.test("crews: name filter, invite, limit, leave, kick", function()
	equal(call(ana, "CrewCreate", "BadWord crew"), false)
	Roblox.advance(8)
	equal(call(ana, "CrewCreate", "Iron Oars"), true)
	Roblox.advance(8)
	equal(select(2, call(bo, "CrewCreate", "iron  oars")), "CrewNameTaken")
	equal(call(ana, "CrewInvite", bo), true)
	equal(call(bo, "CrewAccept"), true)
	equal(boData.Crew, "Iron Oars")
	equal(Damage.apply(Harness.fighter(ana), Harness.fighter(bo), { Amount = 10 }), 0, "crew mates")
	local ok, _, _, crew = call(ana, "CrewView")
	equal(ok, true)
	equal(crew.Members[tostring(bo.UserId)], "Bo")
	equal(call(bo, "CrewKick", tostring(ana.UserId)), false, "only the leader kicks")
	equal(call(ana, "CrewKick", tostring(bo.UserId)), true)
	equal(boData.Crew, "")
	equal(call(ana, "CrewLeave"), true)
	equal(anaData.Crew, "")
end)

Harness.test("a trade swaps exactly what both confirmed", function()
	Roblox.advance(20)
	anaData.RuneBag = { Skadi = 1, Ullr = 1 }
	boData.RuneBag = { Freyr = 1 }
	equal(call(ana, "TradeAsk", bo), true)
	equal(call(bo, "TradeAccept"), true)
	call(ana, "TradeOffer", "Ullr")
	call(bo, "TradeOffer", "Freyr")
	equal(select(2, call(ana, "TradeConfirm")), "TradeUnfair")
	call(ana, "TradeOffer", "Ullr")
	call(ana, "TradeOffer", "Skadi")
	equal(call(ana, "TradeOffer", "Thor"), false, "not owned")
	equal(select(2, call(ana, "TradeConfirm")), "TradeWait")
	Roblox.advance(4)
	equal(call(ana, "TradeConfirm"), true)
	-- A last-second change must cancel the other side's yes.
	call(bo, "TradeOffer", "Freyr")
	call(bo, "TradeOffer", "Freyr")
	Roblox.advance(4)
	equal(call(bo, "TradeConfirm"), true)
	equal(boData.RuneBag.Freyr, 1, "Ana's old yes must not count")
	equal(call(ana, "TradeConfirm"), true)
	equal(anaData.RuneBag.Freyr, 1)
	equal(anaData.RuneBag.Skadi, nil)
	equal(boData.RuneBag.Skadi, 1)
	equal(boData.RuneBag.Freyr, nil)
	equal(anaData.RuneBag.Ullr, 1)
	assert(Trades.fair({ "Thor" }, { "Odin" }) and not Trades.fair({ "Thor" }, { "Ullr" }) and not Trades.fair({}, {}))
end)

Harness.test("a rune carved during a trade cannot be traded away", function()
	Roblox.advance(5)
	equal(call(ana, "TradeAsk", bo), true)
	equal(call(bo, "TradeAccept"), true)
	call(ana, "TradeOffer", "Freyr")
	call(bo, "TradeOffer", "Skadi")
	Roblox.advance(4)
	equal(call(ana, "Carve", "Freyr"), true)
	call(ana, "TradeConfirm")
	call(bo, "TradeConfirm")
	Roblox.advance(1)
	equal(boData.RuneBag.Skadi, 1, "Bo keeps the rune")
	equal(boData.RuneBag.Freyr, nil)
end)

Harness.test("wild runes can be picked up once", function()
	local drop = Runes.drop(2)
	Harness.move(ana, wild + Vector3.new(500, 0, 0))
	equal(Runes.pick(ana, drop), false, "too far")
	anaData.RuneBag = {}
	Harness.move(ana, drop.Position + Vector3.new(0, 3, 4))
	equal(Runes.pick(ana, drop), true)
	equal(anaData.RuneBag[drop.Id], 1)
	equal(Runes.pick(ana, drop), false, "already gone")
end)

Harness.test("wild runes always land on dry ground outside towns", function()
	for index = 1, 60 do
		local drop = Runes.drop(index % 3 + 1)
		local island = Islands.Islands[drop.Island]
		local height = Land.height(island, drop.Position.X, drop.Position.Z)
		assert(height and height > 2, drop.Island .. " " .. tostring(height))
		assert(not Land.inTown(drop.Position))
	end
end)

Harness.test("bloodline ranks ask for what they say", function()
	local function rankUp()
		Roblox.advance(1)
		local ok, why = call(ana, "RankUp")
		equal(ok, true, tostring(why))
	end
	anaData.Level = 2000
	anaData.Gold = 1e8
	Roblox.advance(2)
	Harness.visit(ana, "RaceElder", "Rimehold")
	equal(select(2, call(ana, "RankUp")), "NeedKills")
	anaData.RaceCount = 50
	rankUp()
	equal(select(2, call(ana, "RankUp")), "NeedBoss")
	anaData.Bosses.Rimelord, anaData.Bosses.IronMatriarch = 1, 1
	rankUp()
	act(ana, 0, "Race", wild)
	Roblox.advance(0.3)
	assert(Harness.got(ana, "Fx", "Race"), "the bloodline skill did nothing")
	equal(select(2, call(ana, "RankUp")), "TooFar")
	Harness.visit(ana, "NornAltar", "Emberwake")
	equal(select(2, call(ana, "RankUp")), "NeedMaterial")
	anaData.Materials.MuspelAsh = 3
	anaData.Shards = 8000
	rankUp()
	equal(anaData.RaceRank, 4)
	ana:SetAttribute("AwakenGauge", 1)
	act(ana, 0, "Awaken", wild)
	Roblox.advance(0.3)
	equal(ana:GetAttribute("Awakened"), true)
	equal(select(2, call(ana, "RankUp")), "MaxRank")
	Roblox.advance(Races.Awaken.Duration + 1)
	equal(ana:GetAttribute("Awakened"), nil)
end)

Harness.test("a receipt pays once, and only after the save is safe", function()
	local Money = Harness.module("ReplicatedStorage/Configs/MonetizationConfig")
	for _, list in { Money.Passes, Money.Products, Money.Permanent } do
		for id, item in list do equal(item.Id, 0, id .. " must stay off sale until the owner adds a real ID") end
	end
	local info = { ProductId = 555, PlayerId = ana.UserId, PurchaseId = "p-1" }
	local function receipt()
		local answer
		Roblox.task.spawn(function() answer = Store.receipt(info) end)
		for _ = 1, 900 do
			if answer then return answer.Name end
			Roblox.advance(0.1)
		end
		return "never"
	end
	equal(receipt(), "NotProcessedYet", "unknown product")
	Store.sell(555, function(player) Harness.module(Systems .. "Progress").addShards(player, 2500) end)
	local before = anaData.Shards
	Roblox.StoreFails = true
	equal(receipt(), "NotProcessedYet", "the store is down")
	Roblox.StoreFails = false
	Roblox.advance(10)
	equal(receipt(), "PurchaseGranted")
	equal(receipt(), "PurchaseGranted", "asked again")
	equal(anaData.Shards, before + 2500, "paid more than once")
	info.PurchaseId = "p-2"
	equal(receipt(), "PurchaseGranted")
	equal(anaData.Shards, before + 5000)
	info.PlayerId = 42
	info.PurchaseId = "p-3"
	equal(receipt(), "NotProcessedYet", "buyer is gone")
end)

Harness.test("two servers cannot open the same save", function()
	local ProfileStore = Harness.module("ServerScriptService/Vendor/ProfileStore")
	local Save = Harness.module("ServerScriptService/ServerConfigs/SaveConfig")
	local key = "Player_" .. ana.UserId
	local entry = Roblox.Stores[Save.StoreName][key]
	assert(entry, "nothing saved")
	assert(entry.Value.MetaData and entry.Value.MetaData.ActiveSession, "no session lock in the save")
	assert(ProfileStore)
end)

Harness.test("running far too fast is put back, honest running is not", function()
	Harness.move(bo, wild)
	local fighter = Harness.fighter(bo)
	fighter.MotionUntil = 0
	Roblox.advance(2)
	local root = bo.Character.HumanoidRootPart
	local start = root.Position
	for _ = 1, 20 do
		root.CFrame = root.CFrame + Vector3.new(13, 0, 0)
		Roblox.advance(0.5)
	end
	assert(root.Position.X > start.X + 200, "an honest runner was held back")
	local at = root.Position
	for _ = 1, 20 do
		root.CFrame = root.CFrame + Vector3.new(400, 0, 0)
		Roblox.advance(0.5)
	end
	assert(root.Position.X < at.X + 1700, "a cheater got " .. root.Position.X - at.X)
end)

Harness.test("saves are flushed when players leave during trouble", function()
	boData.Gold = 123456
	Roblox.leave(bo)
	Roblox.advance(10)
	local Save = Harness.module("ServerScriptService/ServerConfigs/SaveConfig")
	equal(Roblox.Stores[Save.StoreName]["Player_" .. bo.UserId].Value.Data.Gold, 123456)
	equal(Profiles.get(bo), nil)
end)
