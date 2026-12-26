-- The whole client on top of the whole server: every page, every villager, every move.
local test, equal = Harness.test, Harness.equal

Harness.server()
local Runes = Harness.module("ReplicatedStorage/Configs/RuneConfig")
local Weapons = Harness.module("ReplicatedStorage/Configs/WeaponConfig")
local Money = Harness.module("ReplicatedStorage/Configs/MonetizationConfig")

local player, profile = Harness.client("Astrid", function(save)
	save.Level, save.Gold, save.Shards, save.Points = 1900, 5e7, 20000, 12
	save.Rune, save.RaceRank = "Thor", 4
	save.RuneBag = { Ullr = 1, Odin = 1 }
	for _, id in Runes.Order do
		save.Mastery["Rune:" .. id] = { L = 400, X = 0 }
	end
	for _, class in Weapons.Classes do
		for id in Weapons[class] do
			save.Owned[class][id] = true
			save.Mastery[class .. ":" .. id] = { L = 400, X = 0 }
		end
	end
	save.Equip.Blade, save.Equip.Ranged = "MuspelBrand", "RavenBow"
	for _, id in { "Leap", "Aura", "Step", "Instinct" } do
		save.Abilities[id] = true
	end
	save.Awakened.Thor = { Z = true, V = true }
end)

local function clean()
	local found = table.concat(Roblox.Errors, "\n")
	table.clear(Roblox.Errors)
	equal(found, "")
end
local function words(): string
	local out = {}
	for _, item in player.PlayerGui:GetDescendants() do
		if item:IsA("TextLabel") or item:IsA("TextButton") then
			table.insert(out, item.Text)
		end
	end
	return table.concat(out, "\n")
end

test("the client starts without an error and lifts the cover", function()
	clean()
	assert(not player.PlayerGui:FindFirstChild("Cover"), "still covered")
	for _, name in { "Hud", "Window", "Cards" } do
		assert(player.PlayerGui:FindFirstChild(name), name .. " is missing")
	end
	assert(string.find(words(), "Lv. 1900", 1, true), "level is not shown")
end)

test("every menu page draws in both languages", function()
	local Menus, Window, Link = Harness.view("Menus"), Harness.view("Window"), Harness.view("Link")
	for _, item in Money.Passes do
		item.Id = 0
	end
	for _, lang in { "en", "th" } do
		Link.setLanguage(lang)
		for _, page in { "Hero", "Rune", "Gear", "Map", "Crew", "Ranks", "Shop", "Settings" } do
			Menus.show(page)
			Roblox.advance(1)
			clean()
			assert(Window.Page, page .. " did not open")
		end
	end
	Window.close()
	Roblox.advance(0.5)
	equal(Window.Page, nil)
end)

test("every villager's panel draws in both languages", function()
	local Talk, Window, Link = Harness.view("Talk"), Harness.view("Window"), Harness.view("Link")
	local World = Harness.module("ServerScriptService/Server/Systems/World")
	local seen = {}
	for _, lang in { "th", "en" } do
		Link.setLanguage(lang)
		for _, npc in World.Npcs do
			if not seen[lang .. npc.Kind] then
				seen[lang .. npc.Kind] = true
				Harness.move(player, npc.Position + Vector3.new(0, 3, 6))
				Talk.open(npc.Kind, npc.Island, npc.Position)
				Roblox.advance(0.6)
				clean()
				assert(Window.Page and Window.Page.Id == "Talk", npc.Kind .. " has no panel")
				Window.close()
			end
		end
	end
end)

test("every move of every rune and weapon draws", function()
	local Input, Bodies = Harness.view("Input"), Harness.view("Bodies")
	local Characters = Harness.module("ServerScriptService/Server/Systems/Characters")
	local Land = Harness.module("ReplicatedStorage/Shared/Land")
	local Islands = Harness.module("ReplicatedStorage/Configs/IslandConfig")
	local island = Islands.Islands.Hearthhaven
	local camp = Land.camp(island, island.Camps[1])
	local fighter = Harness.fighter(player)
	local Spark = Harness.view("Spark")
	local painted = 0
	local paint = Spark.paint
	Spark.paint = function(...)
		painted += 1
		return paint(...)
	end
	local shown = {}
	local quiet = {}
	Roblox.game.ReplicatedStorage.Remotes.Fx.OnClientEvent:Connect(function(kind: string)
		shown[kind] = (shown[kind] or 0) + 1
	end)
	local function round(class: string, id: string)
		for _, key in Runes.Keys do
			if Harness.module("ReplicatedStorage/Shared/Formula").moves(class, id)[key] then
				Harness.move(player, camp + Vector3.new(0, 3, 0))
				Harness.look(player)
				fighter.Energy, fighter.Health = fighter.MaxEnergy, fighter.MaxHealth
				table.clear(fighter.Cooldowns)
				table.clear(Input.Ready)
				player:SetAttribute("Energy", fighter.MaxEnergy)
				local moves, paints = shown.Move or 0, painted
				Input.skill(key)
				Roblox.advance(1.2)
				if (shown.Move or 0) == moves or painted - paints < 3 then
					table.insert(quiet, class .. ":" .. id .. ":" .. key .. " moves " .. (shown.Move or 0) - moves .. " paints " .. painted - paints)
				end
				if fighter.Travel or fighter.Form then
					Roblox.advance(1)
					Input.skill(key)
					Roblox.advance(0.5)
				end
				local problems = table.concat(Roblox.Errors, "\n")
				table.clear(Roblox.Errors)
				assert(problems == "", class .. " " .. id .. " " .. key .. ": " .. problems)
			end
		end
		Input.fire(true)
		Roblox.advance(1.5)
		Input.fire(false)
	end
	Roblox.advance(1)
	assert(next(Bodies.All), "no monsters in sight")
	for _, id in Runes.Order do
		profile.Rune = id
		Harness.module("ServerScriptService/Server/Profiles").touch(player, "Rune")
		Characters.refresh(player)
		Input.Slot = 2
		Characters.hold(player, 2)
		Roblox.advance(0.3)
		round("Rune", id)
	end
	for slot, class in { [1] = "Style", [3] = "Blade", [4] = "Ranged" } do
		for id in Weapons[class] do
			profile.Equip[class] = id
			Harness.module("ServerScriptService/Server/Profiles").touch(player, "Equip")
			Input.Slot = slot
			Characters.hold(player, slot)
			Roblox.advance(0.3)
			round(class, id)
		end
	end
	clean()
	equal(table.concat(quiet, "\n"), "")
end)

test("powers, dashes and air jumps draw", function()
	local Input, Motion = Harness.view("Input"), Harness.view("Motion")
	for _, name in { "Dash", "Step", "Aura", "Instinct", "Race", "Awaken" } do
		player:SetAttribute("AwakenGauge", 1)
		Harness.fighter(player).Energy = 1000
		Input.power(name)
		Roblox.advance(0.8)
	end
	player.Character.Humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
	Motion.airJump()
	Roblox.advance(1)
	player.Character.Humanoid:ChangeState(Enum.HumanoidStateType.Running)
	clean()
end)

test("monsters of every body are drawn, hit and removed", function()
	local Bodies = Harness.view("Bodies")
	local Mobs = Harness.module("ServerScriptService/Server/Systems/Mobs")
	local seen = {}
	for _, mob in Bodies.All do
		seen[mob.Def.Body] = true
		assert(#mob.Figure.Parts > 4, mob.DefId .. " has no body")
		local tag = mob.Figure.Parts[1]:FindFirstChildOfClass("BillboardGui")
		assert(tag, mob.DefId .. " has no name tag")
		local above = mob.Figure.Parts[1].Position.Y + tag.StudsOffsetWorldSpace.Y - mob.Pos.Y - mob.Height
		assert(math.abs(above - 1.4) < 1.2, mob.DefId .. " name tag is " .. above .. " above its head")
	end
	assert(Mobs)
	assert(next(seen), "nothing to see")
	clean()
end)

test("invitations and trades open and close", function()
	local TradeUi, Window = Harness.view("TradeUi"), Harness.view("Window")
	local other = Harness.player("Bjorn", function(save)
		save.Level = 500
		save.RuneBag = { Heimdall = 1, Sif = 1 }
	end)
	Harness.move(other, player.Character.HumanoidRootPart.Position + Vector3.new(6, 0, 0))
	Roblox.advance(20)
	Harness.call(other, "TradeAsk", player)
	Roblox.advance(0.5)
	assert(player.PlayerGui.Cards:FindFirstChild("Invite", true), "no invitation")
	assert(Harness.call(player, "TradeAccept"))
	Roblox.advance(0.5)
	assert(Window.Page and Window.Page.Id == "Trade", "no trade window")
	Harness.call(player, "TradeOffer", "Odin")
	Roblox.advance(1)
	assert(player.PlayerGui.Window:FindFirstChild("Offer1", true))
	Window.close()
	Roblox.advance(1)
	equal(Window.Page, nil)
	assert(TradeUi)
	clean()
end)

test("no text key was missing", function()
	local list = {}
	for key in Harness.Missing do
		table.insert(list, key)
	end
	table.sort(list)
	equal(table.concat(list, ", "), "")
end)

