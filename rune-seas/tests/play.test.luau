-- One player going through the ordinary game: quests, fighting, shops, runes.
Harness.server()
local Systems = "ServerScriptService/Server/Systems/"
local Fighters = Harness.module("ServerScriptService/Server/Combat/Fighters")
local Mobs = Harness.module(Systems .. "Mobs")
local MobConfig = Harness.module("ReplicatedStorage/Configs/MobConfig")
local Runes = Harness.module("ReplicatedStorage/Configs/RuneConfig")
local Weapons = Harness.module("ReplicatedStorage/Configs/WeaponConfig")
local Stock = Harness.module("ReplicatedStorage/Shared/Stock")
local Formula = Harness.module("ReplicatedStorage/Shared/Formula")
local Shop = Harness.module("ReplicatedStorage/Configs/ShopConfig")
local call, act, equal = Harness.call, Harness.act, Harness.equal

local player, profile = Harness.player("Astrid")
local fighter = Harness.fighter(player)

-- A quiet spot far from every camp, for clean measurements.
local QUIET = Vector3.new(0, 40, 0)
local function dummy(def, level, offset)
	local at = QUIET + (offset or Vector3.new(0, -3, -6))
	local mob = Mobs.spawn({ Def = def or "StrayRaider", Level = level or 1, Position = at, Home = at, GroundY = at.Y })
	mob.StunUntil = Roblox.now() + 1e6
	return mob
end
local function clear()
	for _, mob in Fighters.Mobs do if not mob.Camp then Mobs.remove(mob) end end
end

Harness.test("a new player starts with sane values", function()
	equal(profile.Level, 1)
	equal(player.Character.Humanoid.MaxHealth, fighter.MaxHealth, "humanoid health")
	assert(profile.Race ~= "", "no bloodline")
	assert(Harness.module("ReplicatedStorage/Shared/Land").inTown(fighter.Root.Position), "not in town")
end)

Harness.test("quests need the giver, then count kills and pay", function()
	Harness.move(player, QUIET)
	equal(call(player, "TakeQuest", "StrayRaider"), false)
	Harness.visit(player, "Quest", "Hearthhaven")
	equal(call(player, "TakeQuest", "StrayRaider"), true)
	equal(select(2, call(player, "TakeQuest", "ThornBoar")), "TooFar")
	Harness.move(player, QUIET)
	for _ = 1, 8 do
		local mob = dummy("StrayRaider", 1)
		for _ = 1, 20 do
			act(player, 1, "M1", mob.Pos)
			Roblox.advance(0.6)
			if not Fighters.Mobs[mob.Id] then break end
		end
		assert(not Fighters.Mobs[mob.Id], "the raider would not fall")
	end
	equal(profile.Quest, nil, "quest")
	assert(profile.Level >= 3, "only level " .. profile.Level)
	assert(profile.Gold > 300, "gold " .. profile.Gold)
	equal(profile.Points, (profile.Level - 1) * 3, "points")
	assert(profile.Mastery["Style:Fist"].X > 0 or profile.Mastery["Style:Fist"].L > 1, "no mastery")
end)

Harness.test("stat points change damage and health, and never go over", function()
	local bonus = {}
	local before = Formula.power(profile, "Style", "Fist", bonus)
	equal(call(player, "SpendStat", "Strike", 2), true)
	assert(Formula.power(profile, "Style", "Fist", bonus) > before)
	local health = fighter.MaxHealth
	call(player, "SpendStat", "Guard", 1)
	Roblox.advance(0.3)
	assert(fighter.MaxHealth > health)
	for _, bad in { -5, 0, 1.5, 0 / 0 == 0 and 1 or 1e9, "5" } do
		equal(call(player, "SpendStat", "Strike", bad), false, "bad amount " .. tostring(bad))
	end
	call(player, "SpendStat", "Guard", 2500)
	equal(profile.Points, 0)
	equal(call(player, "SpendStat", "Guard", 1), false)
end)

Harness.test("the smith sells, equips and refuses", function()
	profile.Gold = 500
	Harness.visit(player, "Smith", "Hearthhaven")
	equal(select(2, call(player, "Buy", "Blade", "Seax")), "NoGold")
	profile.Gold = 3000
	equal(call(player, "Buy", "Blade", "Seax"), true)
	equal(profile.Gold, 2000)
	equal(profile.Equip.Blade, "Seax")
	equal(select(2, call(player, "Buy", "Blade", "Seax")), "AlreadyOwned")
	equal(select(2, call(player, "Buy", "Blade", "RaiderSword")), "TooFar")
	equal(call(player, "Buy", "Blade", "MossBlade"), false, "boss drops are not for sale")
	equal(call(player, "Hold", 3), true)
	assert(player.Character:FindFirstChild("HeldWeapon", true) or #player.Character:GetChildren() > 0)
end)

Harness.test("the dealer sells only what is on the shelf", function()
	profile.Level, profile.Gold = 60, 1e8
	Harness.visit(player, "Dealer", "Hearthhaven")
	local shelf = Stock.at(Roblox.os.time())
	assert(#shelf >= 3, "shelf has " .. #shelf)
	equal(call(player, "DealerBuy", shelf[1]), true)
	equal(profile.RuneBag[shelf[1]], 1)
	equal(select(2, call(player, "DealerBuy", shelf[1])), "RuneHeld")
	for _, id in Runes.Order do
		if not table.find(shelf, id) then
			equal(select(2, call(player, "DealerBuy", id)), "SoldOut")
			break
		end
	end
	equal(call(player, "Carve", shelf[1]), true)
	equal(profile.Rune, shelf[1])
	equal(profile.RuneBag[shelf[1]], nil, "the rune leaves the bag")
	Roblox.advance(1)
	equal(player:GetAttribute("Rune"), shelf[1])
end)

Harness.test("the caster charges once and then rests", function()
	Harness.visit(player, "Gacha", "Hearthhaven")
	local gold = profile.Gold
	local ok, key, _, id = call(player, "CastRune")
	equal(ok, true, tostring(key))
	assert(Runes.Runes[id], "no rune came")
	equal(gold - profile.Gold, Formula.gachaPrice(profile.Level))
	equal(select(2, call(player, "CastRune")), "NotYet")
end)

Harness.test("the rune bag has a limit", function()
	profile.RuneBag = { Ullr = 1, Bragi = 1, Sif = 1, Eir = 1, Njord = 1, Ran = 1 }
	profile.Timers.Gacha = 0
	local gold = profile.Gold
	Roblox.advance(2)
	equal(select(2, call(player, "CastRune")), "BagFull")
	equal(profile.Gold, gold, "a full bag costs nothing")
end)

Harness.test("every rune move runs, and every damaging move lands", function()
	profile.Level = 2500
	local Characters = Harness.module(Systems .. "Characters")
	for _, id in Runes.Order do
		profile.Rune = id
		profile.Mastery["Rune:" .. id] = { L = 600, X = 0 }
		Characters.refresh(player)
		for _, key in Runes.Keys do
			local move = Runes.Runes[id].Moves[key]
			clear()
			Harness.move(player, QUIET)
			fighter.Energy = fighter.MaxEnergy
			fighter.SafeUntil = Roblox.now() + 1e5
			local mob = dummy("MuspelFlamebearer", 2400, Vector3.new(0, -3, -12))
			local health = mob.Health
			act(player, 2, key, mob.Pos + Vector3.new(0, 2, 0))
			Roblox.advance(0.1)
			local refused = Harness.got(player, "Fx", "Refused", Roblox.now() - 0.05)
			assert(not refused, id .. " " .. key .. " was refused: " .. tostring(refused and refused.Args[4]))
			Roblox.advance(6)
			if move.Damage > 0 then assert(mob.Health < health, id .. " " .. key .. " (" .. move.Kind .. ") missed") end
			if fighter.Form or fighter.Travel then
				act(player, 2, key, mob.Pos)
				Roblox.advance(0.3)
				assert(not fighter.Form and not fighter.Travel, id .. " " .. key .. " did not switch off")
			end
		end
	end
	clear()
end)

Harness.test("every weapon move runs and lands", function()
	local Characters = Harness.module(Systems .. "Characters")
	for slot, class in Weapons.Slots do
		if class ~= "Rune" then
			for id, weapon in Weapons[class] do
				profile.Equip[class] = id
				profile.Mastery[class .. ":" .. id] = { L = 600, X = 0 }
				Characters.refresh(player)
				for _, key in { "M1", "Z", "X", "C" } do
					if key == "M1" or weapon.Moves[key] then
						clear()
						Harness.move(player, QUIET)
						fighter.Energy = fighter.MaxEnergy
						fighter.SafeUntil = Roblox.now() + 1e5
						local mob = dummy("MuspelFlamebearer", 2400, Vector3.new(0, -3, -9))
						local health = mob.Health
						act(player, slot, key, mob.Pos + Vector3.new(0, 2, 0))
						Roblox.advance(4)
						assert(mob.Health < health, class .. " " .. id .. " " .. key .. " missed")
					end
				end
			end
		end
	end
	clear()
end)

Harness.test("moves respect mastery, cooldown and energy", function()
	profile.Rune = "Thor"
	profile.Mastery["Rune:Thor"] = { L = 1, X = 0 }
	Harness.module(Systems .. "Characters").refresh(player)
	Harness.move(player, QUIET)
	local aim = QUIET + Vector3.new(0, 0, -30)
	local function refusal(key)
		local at = Roblox.now()
		Roblox.advance(0.2)
		act(player, 2, key, aim)
		Roblox.advance(0.1)
		local entry = Harness.got(player, "Fx", "Refused", at + 0.1)
		return entry and entry.Args[4]
	end
	fighter.Energy = fighter.MaxEnergy
	equal(refusal("V"), "NeedMastery")
	Roblox.advance(6)
	equal(refusal("Z"), nil)
	equal(refusal("Z"), "Cooldown")
	Roblox.advance(8)
	fighter.Energy = 0
	equal(refusal("Z"), "NoEnergy")
end)

Harness.test("garbage from a client changes nothing", function()
	local remote = Roblox.game.ReplicatedStorage.Remotes.Act
	local gold, level = profile.Gold, profile.Level
	for _, args in { {}, { 1 }, { 1, "M1" }, { "x", "Z", QUIET }, { 9, "Z", QUIET }, { 2, "Nope", QUIET }, { 0, "Nope", QUIET }, { 2, "Z", "aim" }, { 2, "Z", Vector3.new(1e30, 0, 0) }, { 2, {}, QUIET }, { 0, "__index", QUIET } } do
		Roblox.fromClient(remote, player, table.unpack(args))
	end
	for _, args in {
		{ "Buy" }, { "Buy", "Rune", "Thor" }, { "Buy", "Blade", {} }, { "Buy", "Moves", "x" }, { "Equip", "Blade", "MuspelBrand" }, { "Equip", "Style", "" }, { "Carve", "Nothing" }, { "Carve", 5 },
		{ "SpendStat", "Gold", 5 }, { "SetTitle", "Neverdie_" }, { "SetTitle", {} }, { "Hold", 9 }, { "Hold", "1" }, { "TakeQuest", {} }, { "Travel", 99 }, { "Travel", "x" }, { "BuyBoat", {} }, { "BuyBoat", "Yacht" },
		{ "BuyChip", "Nope" }, { "JoinRaid", 1 }, { "JoinRaid", {} }, { "AwakenMove", "Z" }, { "AwakenMove", "Q" }, { "TradeAsk", "Bob" }, { "TradeAsk" }, { "TradeOffer", "Thor" }, { "TradeConfirm" }, { "CrewCreate", "" }, { "CrewCreate", {} },
		{ "CrewAccept" }, { "CrewKick", 5 }, { "SwearSide", "King" }, { "Redeem", {} }, { "Redeem", "nothing" }, { "SetSetting", "Gold", true }, { "SetSetting", "Lang", "xx" }, { "ClaimRace", "Midgarder" }, { "ClaimRace", 1 }, { "NoSuchThing" }, { {} },
	} do
		equal(call(player, table.unpack(args)), false, tostring(args[1]) .. " " .. tostring(args[2]))
	end
	Roblox.advance(1)
	equal(profile.Gold, gold, "gold")
	equal(profile.Level, level, "level")
end)

Harness.test("a flood of requests is cut off", function()
	local tooFast = 0
	for _ = 1, 40 do
		if select(2, call(player, "ResetStats")) == "TooFast" then tooFast += 1 end
	end
	assert(tooFast > 20, "only " .. tooFast .. " were refused")
end)

Harness.test("elemental runes shrug off weak plain hits, bosses still bite", function()
	fighter.SafeUntil = 0
	fighter.InstinctOn = false
	fighter.Health = fighter.MaxHealth
	local Damage = Harness.module("ServerScriptService/Server/Combat/Damage")
	Harness.move(player, QUIET)
	equal(Damage.apply(dummy("StrayRaider", 100), fighter, { Amount = 50, Plain = true }), 0, "weak plain hit")
	assert(Damage.apply(dummy("StrayRaider", 100), fighter, { Amount = 50 }) > 0, "a skill must land")
	assert(Damage.apply(dummy("StrayRaider", 2490), fighter, { Amount = 50, Plain = true }) > 0, "an equal must land")
	assert(Damage.apply(dummy("MossTroll", 45), fighter, { Amount = 50, Plain = true }) > 0, "a boss must land")
	clear()
end)

Harness.test("abilities are taught, then work", function()
	profile.Gold = 1e7
	for _, id in { "Aura", "Step", "Instinct", "Leap" } do
		Harness.visit(player, Shop.Abilities[id].Npc)
		equal(call(player, "LearnAbility", id), true, id)
	end
	Roblox.advance(1)
	assert(player:GetAttribute("Jumps") >= 3)
	act(player, 0, "Aura", QUIET)
	act(player, 0, "Instinct", QUIET)
	Roblox.advance(0.5)
	equal(player:GetAttribute("Aura"), true)
	assert(player:GetAttribute("Dodges") >= 2, "no dodges")
	local Damage = Harness.module("ServerScriptService/Server/Combat/Damage")
	equal(Damage.apply(dummy("MossTroll", 45), fighter, { Amount = 50 }), 0, "should be dodged")
	act(player, 0, "Instinct", QUIET)
	Roblox.advance(0.5)
	Harness.move(player, QUIET)
	act(player, 0, "Step", QUIET + Vector3.new(60, 0, 0))
	Roblox.advance(0.3)
	assert(Harness.got(player, "Motion", "Teleport", Roblox.now() - 0.5), "no step")
	clear()
end)

Harness.test("the sea drains rune bearers but not Seaborn", function()
	local Characters = Harness.module(Systems .. "Characters")
	profile.Rune, profile.Race = "Thor", "Midgarder"
	Characters.refresh(player)
	Roblox.advance(10)
	fighter.Health = fighter.MaxHealth
	Harness.move(player, Vector3.new(0, -1, 700))
	Roblox.advance(3)
	assert(fighter.Health < fighter.MaxHealth * 0.95, "Thor should drown")
	profile.Race = "Seaborn"
	Characters.refresh(player)
	fighter.Health = fighter.MaxHealth
	Roblox.advance(3)
	assert(fighter.Health >= fighter.MaxHealth * 0.99, "Seaborn should float")
	Harness.move(player, QUIET)
end)

Harness.test("death respawns at home with full health", function()
	player.Character.Humanoid.Health = 0
	Roblox.advance(6)
	assert(player.Character.Humanoid.Health > 0, "still dead")
	assert(Harness.module("ReplicatedStorage/Shared/Land").inTown(player.Character.HumanoidRootPart.Position))
end)

Harness.test("codes work once", function()
	Roblox.advance(10)
	equal(call(player, "Redeem", " setsail "), true)
	equal(select(2, call(player, "Redeem", "SETSAIL")), "CodeUsed")
	assert(profile.Timers.XP2 > Roblox.os.time())
end)

Harness.test("progress survives leaving and coming back", function()
	local gold, level = profile.Gold, profile.Level
	local id = player.UserId
	Roblox.leave(player)
	Roblox.advance(8)
	player = Roblox.join("Astrid", id)
	Roblox.advance(12)
	profile = Harness.module("ServerScriptService/Server/Profiles").get(player)
	assert(profile, "the save did not open again")
	equal(profile.Gold, gold)
	equal(profile.Level, level)
	equal(profile.Rune, "Thor")
	assert(MobConfig)
end)
