--!strict
-- What each villager offers. Everything shown here is checked again by the server.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Formula = require(ReplicatedStorage.Shared.Formula)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Link = require(script.Parent.Link)
local Motion = require(script.Parent.Motion)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Races = require(ReplicatedStorage.Configs.RaceConfig)
local Raid = require(ReplicatedStorage.Configs.RaidConfig)
local Rows = require(script.Parent.Rows)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Sea = require(ReplicatedStorage.Configs.SeaConfig)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Stock = require(ReplicatedStorage.Shared.Stock)
local Style = require(script.Parent.Style)
local Text = require(ReplicatedStorage.Shared.Text)
local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)
local Window = require(script.Parent.Window)

type Profile = Types.Profile

local player = Players.LocalPlayer
local Color = Style.Color
local ui = Text.ui

local Talk = {}

type Panel = (list: ScrollingFrame, data: Profile, island: string, kind: string) -> ()

-- A buy button that shows the price and greys out when it cannot be used yet.
local function priced(data: Profile, price: number, level: number?, click: () -> ()): { Rows.Action }
	local poor = data.Gold < price or data.Level < (level or 1)
	return { { Text = Text.short(price), Tone = if poor then nil else "Main", Off = poor, Width = 92, Click = click } }
end

local function levelTag(data: Profile, level: number?): (string?, Color3?)
	if not level then
		return nil, nil
	end
	return ui("LevelShort", { level = level }), if data.Level >= level then Color.Dim else Color.Bad
end

local PANELS: { [string]: Panel } = {}

function PANELS.Quest(list, data, island)
	local current = data.Quest
	for _, quest in Quests.ByIsland[island] do
		local tag, tint = levelTag(data, quest.Level)
		local mine = current ~= nil and current.Id == quest.Id
		local action: Rows.Action = if mine then { Text = ui("Drop"), Click = Rows.ask("DropQuest") } else {
			Text = ui("Accept"), Tone = if data.Level >= quest.Level then "Main" else nil, Off = data.Level < quest.Level, Click = function()
				task.spawn(function()
					if Link.call("TakeQuest", quest.Id) then
						Window.close()
					end
				end)
			end,
		}
		Rows.row(list, {
			Glyph = "Quest", Color = if quest.Boss then Color.Bad else Color.Accent, Title = ui("QuestGoal", { count = quest.Need, mob = Text.name("Mob", quest.Mob) }), Tag = tag, TagColor = tint, Lit = mine,
			Note = ui("QuestPays", { gold = Text.number(Formula.questGold(quest.Level, quest.Boss)), xp = Text.number(Formula.questXP(quest.Level, quest.Boss)) }), Actions = { action },
		})
	end
	Rows.row(list, {
		Title = ui("HomeTitle"), Note = ui("HomeNote"),
		Actions = { { Text = if data.Home == island then ui("HomeHere") else ui("HomeSetHere"), Off = data.Home == island, Width = 104, Click = Rows.ask("SetHome") } },
	})
end

function PANELS.Dealer(list, data)
	local clock = Rows.note(list, "")
	local window = Stock.window(Link.time())
	Window.every(function()
		clock.Text = ui("Restock", { time = Text.clock(Stock.secondsLeft(Link.time())) })
		if Stock.window(Link.time()) ~= window then
			Window.refresh()
		end
	end)
	for _, id in Stock.at(Link.time()) do
		local rune = RuneConfig.Runes[id]
		local tag, tint = Rows.runeTag(id)
		Rows.row(list, {
			Glyph = id, Color = rune.Color, Title = Text.name("Rune", id), Tag = tag, TagColor = tint, Note = Text.name("RuneNote", id),
			Actions = if (data.RuneBag[id] or 0) > 0 then { { Text = ui("InBag"), Off = true, Click = function() end } } else priced(data, rune.Price, nil, Rows.ask("DealerBuy", id)),
		})
	end
	Rows.note(list, ui("DealerNote"))
end

local lastCast = ""

function PANELS.Gacha(list, data)
	local price = Formula.gachaPrice(data.Level)
	if lastCast ~= "" then
		local tag, tint = Rows.runeTag(lastCast)
		Rows.row(list, { Glyph = lastCast, Color = RuneConfig.Runes[lastCast].Color, Title = Text.name("Rune", lastCast), Tag = tag, TagColor = tint, Note = ui("CastNote"), Lit = true })
	end
	local ready = data.Timers.Gacha or 0
	local wait = ready > Link.time()
	local able = not wait and data.Level >= Shop.Gacha.MinLevel and data.Gold >= price
	Rows.row(list, {
		Glyph = "Rune", Color = Color.Accent, Title = ui("CastTitle"), Note = ui("CastRule", { level = Shop.Gacha.MinLevel }),
		Actions = { { Text = Text.short(price), Tone = if able then "Main" else nil, Off = not able, Width = 92, Click = function()
			if able then
				task.spawn(function()
					local ok, id = Link.call("CastRune")
					if ok and type(id) == "string" then
						lastCast = id
						if Window.Page and Window.Page.Id == "Talk" then
							Window.refresh()
						end
					end
				end)
			end
		end } },
	})
	if wait then
		local clock = Rows.note(list, "")
		Window.every(function()
			clock.Text = ui("CastAgain", { time = Text.clock(ready - Link.time()) })
			if ready <= Link.time() then
				Window.refresh()
			end
		end)
	end
	Rows.heading(list, ui("Odds"))
	for _, rarity in RuneConfig.Rarities do
		local share = (Shop.Gacha.Odds :: any)[rarity]
		local names: { string } = {}
		for _, id in RuneConfig.Order do
			if RuneConfig.Runes[id].Rarity == rarity then
				table.insert(names, (string.gsub(Text.name("Rune", id), "^Rune of ", "")))
			end
		end
		Rows.row(list, { Title = Text.name("Rarity", rarity), TitleColor = (RuneConfig.RarityColor :: any)[rarity], Tag = string.format("%.1f%%", share * 100), TagColor = Color.Text, Note = table.concat(names, ", ") })
	end
	Rows.note(list, ui("OddsNote"))
end

local function wares(class: string): Panel
	return function(list, data, island)
		local ids: { string } = {}
		for id, item in (Weapons :: any)[class] do
			if item.Price and item.Island == island then
				table.insert(ids, id)
			end
		end
		table.sort(ids, function(a: string, b: string)
			return (Weapons :: any)[class][a].Price < (Weapons :: any)[class][b].Price
		end)
		for _, id in ids do
			local item = (Weapons :: any)[class][id]
			local owned = data.Owned[class][id] == true
			local tag, tint = levelTag(data, item.Level)
			local note = if class == "Accessory" then Rows.bonus(item.Bonus) else ui("PowerTag", { count = string.format("%.2f", item.Power) })
			Rows.row(list, {
				Glyph = class, Color = item.Color, Title = Text.name(class, id), Tag = tag, TagColor = tint, Note = note,
				Actions = if owned then { { Text = ui("Owned"), Off = true, Click = function() end } } else priced(data, item.Price, item.Level, Rows.ask("Buy", class, id)),
			})
		end
	end
end
PANELS.Smith = wares("Blade")
PANELS.Fletcher = wares("Ranged")
PANELS.Tailor = wares("Accessory")

local function master(list: ScrollingFrame, data: Profile, _island: string, kind: string)
	local id = (Shop.Styles :: any)[kind]
	local style = Weapons.Style[id]
	local owned = data.Owned.Style[id] == true
	local tag, tint = levelTag(data, style.Level)
	Rows.row(list, {
		Glyph = "Style", Color = style.Color, Title = Text.name("Style", id), Tag = tag, TagColor = tint, Note = ui("PowerTag", { count = string.format("%.2f", style.Power) }),
		Actions = if owned then { { Text = ui("Known"), Off = true, Click = function() end } } else priced(data, style.Price or 0, style.Level, Rows.ask("Buy", "Style", id)),
	})
	if style.StylesNeeded then
		Rows.note(list, ui("NeedStyles", { count = style.StylesNeeded, mastery = style.StyleMastery }))
	end
	for _, key in RuneConfig.Keys do
		if style.Moves[key] then
			Rows.row(list, { Title = key .. "  " .. Text.move(id, key), Tag = ui("MasteryShort", { count = style.Moves[key].Mastery }) })
		end
	end
end
for kind in Shop.Styles :: { [string]: string } do
	PANELS[kind] = master
end

function PANELS.Shipwright(list, data)
	for _, id in Sea.BoatOrder do
		local boat = Sea.Boats[id]
		local tag, tint = levelTag(data, boat.Level)
		Rows.row(list, {
			Glyph = "Map", Color = boat.Sail, Title = Text.name("Boat", id), Tag = tag, TagColor = tint, Note = ui("BoatNote", { speed = boat.Speed, seats = boat.Seats, health = Text.number(boat.Health) }),
			Actions = if data.Boats[id] then { { Text = ui("CallBoat"), Tone = "Main", Click = function()
				Link.ask("CallBoat", id)
				Window.close()
			end } } else priced(data, boat.Price, boat.Level, Rows.ask("BuyBoat", id)),
		})
	end
	Rows.note(list, ui("BoatHelp"))
end

function PANELS.Side(list, data)
	for _, side in { "Raider", "Einherjar" } do
		local mine = data.Side == side
		Rows.row(list, {
			Glyph = "Crew", Color = if side == "Raider" then Color.Bad else Color.Energy, Title = Text.name("Side", side), Note = Text.name("SideNote", side), Lit = mine,
			Tag = ui("Fame" .. side, { count = Text.short(data.Bounty[side] or 0) }),
			Actions = { { Text = if mine then ui("Sworn") else ui("Swear"), Tone = if mine then nil else "Main", Off = mine, Click = Rows.ask("SwearSide", side) } },
		})
	end
	Rows.note(list, ui("SideHelp"))
end

function PANELS.Ability(list, data, _island, kind)
	for _, id in { "Leap", "Aura", "Step", "Instinct" } do
		local ability = (Shop.Abilities :: any)[id]
		if ability.Npc == kind then
			local tag, tint = levelTag(data, ability.Level)
			Rows.row(list, {
				Glyph = if id == "Leap" then "Dash" else id, Color = Color.Accent, Title = Text.name("Ability", id), Tag = tag, TagColor = tint, Note = Text.name("AbilityNote", id),
				Actions = if data.Abilities[id] then { { Text = ui("Known"), Off = true, Click = function() end } } else priced(data, ability.Price, ability.Level, Rows.ask("LearnAbility", id)),
			})
		end
	end
end
PANELS.Seer = PANELS.Ability

function PANELS.SeaGuide(list, data, island)
	local here = Islands.Islands[island].Sea
	for index, sea in Islands.Seas do
		local boss = (sea :: any).Boss
		local beaten = not boss or (data.Bosses[boss] or 0) > 0
		local open = data.Level >= sea.Level and beaten
		Rows.row(list, {
			Glyph = "Map", Color = if open then Color.Energy else Color.Line, Title = Text.name("Sea", sea.Id), Tag = ui("LevelShort", { level = sea.Level }), TagColor = if data.Level >= sea.Level then Color.Good else Color.Bad,
			Note = if boss then ui("SeaBoss", { boss = Text.name("Mob", boss) }) .. (if beaten then "  ✓" else "") else ui("SeaFirst"),
			Actions = if index == here then { { Text = ui("Here"), Off = true, Click = function() end } } else { { Text = ui("Sail"), Tone = if open then "Main" else nil, Off = not open, Click = function()
				if open then
					Link.ask("Travel", index)
					Window.close()
				end
			end } },
		})
	end
end

local payWith = "Gold"

function PANELS.RaidSage(list, data)
	if data.Chip ~= "" then
		Rows.row(list, {
			Glyph = data.Chip, Color = RuneConfig.Runes[data.Chip].Color, Title = ui("RaidReady", { rune = Text.name("Rune", data.Chip) }), Note = ui("RaidRule", { players = Raid.Players, minutes = Raid.Seconds // 60 }), Lit = true,
			Actions = { { Text = ui("StartRaid"), Tone = "Main", Width = 104, Click = function()
				Link.ask("StartRaid")
				Window.close()
			end } },
		})
	end
	local rune = RuneConfig.Runes[data.Rune]
	if rune then
		Rows.heading(list, ui("AwakenTitle", { rune = Text.name("Rune", data.Rune) }), ui("ShardCount", { count = Text.number(data.Shards) }))
		local done = (data.Counters["Raid_" .. data.Rune] or 0) > 0
		if not done then
			Rows.note(list, ui("NeedRaid", { rune = Text.name("Rune", data.Rune) }))
		end
		local owned = data.Awakened[data.Rune] or {}
		for _, key in RuneConfig.Awaken.Order do
			local cost = (RuneConfig.Awaken.Cost :: any)[key]
			local able = done and data.Shards >= cost
			Rows.row(list, {
				Glyph = data.Rune, Color = if owned[key] then Color.Shard else rune.Color, Title = key .. "  " .. Text.move(data.Rune, key),
				Actions = if owned[key] then { { Text = ui("AwakenedTag"), Off = true, Click = function() end } } else { { Text = Text.number(cost) .. " ◆", Tone = if able then "Main" else nil, Off = not able, Click = Rows.ask("AwakenMove", key) } },
			})
		end
	end
	if data.Chip ~= "" then
		return
	end
	Rows.heading(list, ui("ChipTitle"))
	Rows.note(list, ui("ChipNote", { level = Raid.MinLevel, shards = Text.number(Raid.Shards) }))
	local wallets = { "Gold" }
	for _, id in RuneConfig.Order do
		if (data.RuneBag[id] or 0) > 0 then
			table.insert(wallets, id)
		end
	end
	if not table.find(wallets, payWith) then
		payWith = "Gold"
	end
	for _, id in wallets do
		local ready = data.Timers.Chip or 0
		Rows.row(list, {
			Glyph = id, Color = if id == "Gold" then Color.Accent else RuneConfig.Runes[id].Color, Lit = payWith == id,
			Title = if id == "Gold" then ui("PayGold", { amount = Text.number(Raid.ChipGold) }) else ui("PayRune", { rune = Text.name("Rune", id) }),
			Note = if id == "Gold" and ready > Link.time() then ui("ChipWait", { time = Text.clock(ready - Link.time()) }) else nil,
			Actions = { { Text = if payWith == id then ui("Chosen") else ui("Choose"), Off = payWith == id, Click = function()
				payWith = id
				Window.refresh()
			end } },
		})
	end
	Rows.heading(list, ui("ChipWhich"))
	local order = table.clone(RuneConfig.Order)
	local mine = table.find(order, data.Rune)
	if mine then
		table.insert(order, 1, table.remove(order, mine) :: string)
	end
	for _, id in order do
		Rows.row(list, {
			Glyph = id, Color = RuneConfig.Runes[id].Color, Title = Text.name("Rune", id), Tag = if id == data.Rune then ui("YourRune") else nil, TagColor = Color.Accent,
			Actions = { { Text = ui("GetChip"), Tone = "Main", Off = data.Level < Raid.MinLevel, Click = Rows.ask("BuyChip", id, if payWith == "Gold" then nil else payWith) } },
		})
	end
end

local function needs(list: ScrollingFrame, data: Profile, need: any)
	local function line(done: boolean, text: string)
		Rows.note(list, (if done then "✓  " else "•  ") .. text, if done then Color.Good else Color.Text)
	end
	line(data.Level >= need.Level, ui("NeedLevel", { level = Text.number(need.Level) }))
	if need.Kills then
		line(data.RaceCount >= need.Kills, ui("RankKills", { have = math.min(data.RaceCount, need.Kills), count = need.Kills, level = need.KillLevel }))
	end
	for _, boss in need.Bosses or {} do
		line((data.Bosses[boss] or 0) > 0, ui("NeedBoss", { boss = Text.name("Mob", boss) }))
	end
	if need.Material then
		line((data.Materials[need.Material] or 0) >= need.MaterialCount, Text.name("Material", need.Material) .. "  " .. (data.Materials[need.Material] or 0) .. " / " .. need.MaterialCount)
	end
	if need.Gold then
		line(data.Gold >= need.Gold, ui("GoldAmount", { amount = Text.number(need.Gold) }))
	end
	if need.Shards then
		line(data.Shards >= need.Shards, ui("ShardCount", { count = Text.number(need.Shards) }))
	end
end

function PANELS.RaceElder(list, data, _island, kind)
	local race = Races.Races[data.Race]
	Rows.row(list, { Glyph = "Race", Color = race.Color, Title = Text.name("Race", data.Race), Tag = ui("Rank", { rank = data.RaceRank }), TagColor = Color.Accent, Note = Rows.bonus(race.Passive[data.RaceRank]) })
	local rank = data.RaceRank + 1
	local need = (Races.Ranks :: any)[rank]
	if not need then
		Rows.note(list, ui("MaxRank"))
	elseif (rank == 4) ~= (kind == "NornAltar") then
		Rows.note(list, ui(if rank == 4 then "RankAtAltar" else "RankAtElder"))
	else
		Rows.heading(list, ui("RaceNext", { rank = rank }))
		Rows.note(list, Rows.bonus(race.Passive[rank]) .. (if rank == 3 then "\n" .. ui("RankGivesActive") elseif rank == 4 then "\n" .. ui("RankGivesAwaken") else ""))
		needs(list, data, need)
		Style.button(list, ui("RankUp"), { Tone = "Main", Size = UDim2.fromOffset(180, 36), Order = Rows.order(list) }, Rows.ask("RankUp"))
	end
	if kind == "NornAltar" then
		return
	end
	Rows.heading(list, ui("RaceChange"))
	Rows.row(list, { Title = ui("RaceReroll"), Note = ui("RaceRerollNote"), Actions = { { Text = Text.number(Races.RerollShards) .. " ◆", Tone = if data.Shards >= Races.RerollShards then "Main" else nil, Off = data.Shards < Races.RerollShards, Click = Rows.ask("RerollRace") } } })
	for _, id in Races.Order do
		local other = Races.Races[id]
		local unlock = other.Unlock
		if unlock and data.Race ~= id then
			local able = data.Gold >= unlock.Gold and (data.Materials[unlock.Material] or 0) > 0
			Rows.row(list, {
				Glyph = "Race", Color = other.Color, Title = Text.name("Race", id), Note = Text.name("RaceNote", id) .. "\n" .. ui("RacePrice", { material = Text.name("Material", unlock.Material), gold = Text.short(unlock.Gold) }),
				Actions = { { Text = ui("RaceTake"), Tone = if able then "Main" else nil, Off = not able, Click = Rows.ask("ClaimRace", id) } },
			})
		end
	end
end
PANELS.NornAltar = PANELS.RaceElder

function Talk.open(kind: string, island: string, at: Vector3)
	local panel = PANELS[kind]
	if not panel then
		return
	end
	if kind ~= "Gacha" then
		lastCast = ""
	end
	Window.open({
		Id = "Talk", Width = 600, Height = 480, Fit = true,
		Title = function()
			return Text.name("Npc", kind)
		end,
		Build = function(body: Frame)
			local data = Link.Data
			if data then
				panel(Rows.column(body, "Talk" .. kind), data, island, kind)
			end
			-- Walking away ends the conversation.
			Window.every(function()
				local root = Motion.root()
				if root and (root.Position - at).Magnitude > Shop.InteractReach + 6 then
					Window.close()
				end
			end)
		end,
		Watch = { Gold = true, Shards = true, Level = true, Quest = true, Home = true, RuneBag = true, Rune = true, Owned = true, Boats = true, Abilities = true, Side = true, Chip = true, Timers = true, Awakened = true, Race = true, RaceRank = true, RaceCount = true, Materials = true, Bosses = true, Sea = true },
	})
end

function Talk.start()
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
		if prompt.Name ~= "Talk" or who ~= player then
			return
		end
		local post = prompt.Parent :: BasePart
		local model = post:FindFirstAncestorOfClass("Model")
		local kind = model and model:GetAttribute("Kind")
		local island = model and model:GetAttribute("Island")
		if type(kind) == "string" and type(island) == "string" then
			Talk.open(kind, island, post.Position)
		end
	end)
end

return Talk
