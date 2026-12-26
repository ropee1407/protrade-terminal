--!strict
-- The main menu: hero, runes, gear, map, crew, rankings, shop, settings.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Input = require(script.Parent.Input)
local Link = require(script.Parent.Link)
local MapPage = require(script.Parent.MapPage)
local Money = require(ReplicatedStorage.Configs.MonetizationConfig)
local Races = require(ReplicatedStorage.Configs.RaceConfig)
local Rows = require(script.Parent.Rows)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Sounds = require(script.Parent.Sounds)
local Style = require(script.Parent.Style)
local Text = require(ReplicatedStorage.Shared.Text)
local Titles = require(ReplicatedStorage.Configs.TitleConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)
local Window = require(script.Parent.Window)

type Profile = Types.Profile

local player = Players.LocalPlayer
local Color = Style.Color
local ui = Text.ui

local Menus = { Page = "Hero" }

local ORDER = { "Hero", "Rune", "Gear", "Map", "Crew", "Ranks", "Shop", "Settings" }
local ICON = { Gear = "Blade" }
-- Choices inside pages that survive a redraw.
local spend = 1
local gearClass = "Style"
local heroTab = "Stats"

-- Answers that take a trip to the server, kept between redraws.
local crewView: any = nil
local boards: any = nil

local function onSale(): boolean
	for _, list in { Money.Passes, Money.Products, Money.Permanent } :: { { [string]: any } } do
		for _, item in list do
			if item.Id > 0 then
				return true
			end
		end
	end
	return false
end

-- Hero ---------------------------------------------------------------------------------

local function statPage(body: Frame, data: Profile)
	local bonus = Formula.bonus(data)
	local list = Rows.column(body, "Stats")
	Rows.heading(list, ui("PointsLeft", { count = Text.number(data.Points) }), ui("HealthEnergy", { health = Text.number(Formula.maxHealth(data, bonus)), energy = Text.number(Formula.maxEnergy(data, bonus)) }))
	Rows.tabs(list, { "1", "10", "100", "All" }, if spend == math.huge then "All" else tostring(spend), function(id)
		return if id == "All" then ui("AllPoints") else "+" .. id
	end, function(id)
		spend = if id == "All" then math.huge else tonumber(id) :: number
		Window.refresh()
	end)
	for _, stat in Weapons.StatOrder do
		local amount = math.min(spend, data.Points, Game.StatCap - data.Stats[stat])
		Rows.row(list, {
			Title = Text.name("Stat", stat), Tag = Text.number(data.Stats[stat]), TagColor = Color.Accent, Note = Text.name("StatNote", stat),
			Actions = { { Text = if amount > 0 then "+" .. Text.number(amount) else "+", Tone = if amount > 0 then "Main" else nil, Off = amount <= 0, Width = 76, Click = function()
				if amount > 0 then
					Link.ask("SpendStat", stat, amount)
				end
			end } },
		})
	end
	Rows.row(list, {
		Title = ui("ResetStats"), Note = ui("ResetStatsNote", { count = Text.number(Shop.StatReset.Shards) }),
		Actions = { { Text = ui("Reset"), Width = 96, Click = Rows.ask("ResetStats") } },
	})
end

local function racePage(body: Frame, data: Profile)
	local list = Rows.column(body, "Race")
	local race = Races.Races[data.Race]
	if race then
		Rows.row(list, { Glyph = "Race", Color = race.Color, Title = Text.name("Race", data.Race), Tag = ui("Rank", { rank = data.RaceRank }), TagColor = Color.Accent, Note = Text.name("RaceNote", data.Race) })
		Rows.heading(list, ui("RaceNow"))
		Rows.note(list, Rows.bonus(race.Passive[data.RaceRank]), Color.Text)
		local need = (Races.Ranks :: any)[data.RaceRank + 1]
		if need then
			Rows.heading(list, ui("RaceNext", { rank = data.RaceRank + 1 }))
			Rows.note(list, Rows.bonus(race.Passive[data.RaceRank + 1]))
			Rows.note(list, ui(if data.RaceRank == 3 then "RankAtAltar" else "RankAtElder"))
		end
	end
	Rows.heading(list, ui("Abilities"))
	for _, id in { "Leap", "Aura", "Step", "Instinct" } do
		local ability = (Shop.Abilities :: any)[id]
		Rows.row(list, {
			Glyph = if id == "Leap" then "Dash" else id, Color = if data.Abilities[id] then Color.Accent else Color.Dim, Title = Text.name("Ability", id), Note = Text.name("AbilityNote", id),
			Tag = if data.Abilities[id] then ui("Known") else ui("LearnFrom", { npc = Text.name("Npc", ability.Npc), level = ability.Level }), TagColor = if data.Abilities[id] then Color.Good else Color.Dim,
		})
	end
end

local function titlePage(body: Frame, data: Profile)
	local list = Rows.column(body, "Titles", 5)
	for _, id in Titles.Order do
		local title = Titles.Titles[id]
		local owned = data.Titles[id] == true
		local how = if title.Level then ui("TitleLevel", { count = Text.number(title.Level) })
			elseif title.Boss then ui("TitleBoss", { boss = Text.name("Mob", title.Boss) })
			else ui("Title" .. (title.Counter :: string), { count = Text.number(title.Need), have = Text.number(math.min(title.Need, data.Counters[title.Counter :: string] or 0)) })
		Rows.row(list, {
			Title = Text.name("Title", id), TitleColor = if owned then title.Color else Color.Dim, Note = how, Lit = data.Title == id,
			Actions = if owned then { { Text = if data.Title == id then ui("Hide") else ui("Wear"), Tone = if data.Title == id then nil else "Main", Click = Rows.ask("SetTitle", if data.Title == id then "" else id) } } else nil,
		})
	end
end

local function hero(body: Frame, data: Profile)
	local tabs = Style.box(body, UDim2.new(1, 0, 0, 34))
	Rows.tabs(tabs, { "Stats", "Race", "Titles" }, heroTab, function(id)
		return ui("Tab" .. id)
	end, function(id)
		heroTab = id
		Window.refresh()
	end)
	local page = Style.box(body, UDim2.new(1, 0, 1, -40), UDim2.fromOffset(0, 40))
	if heroTab == "Stats" then
		statPage(page, data)
	elseif heroTab == "Race" then
		racePage(page, data)
	else
		titlePage(page, data)
	end
end

-- Runes ----------------------------------------------------------------------------------

local KINDS_WITHOUT_DAMAGE = { Flight = true, Glide = true, Buff = true, Form = true, Blink = true }

-- The five moves of a rune or the moves of a weapon, one line each.
local function moveLines(list: Instance, data: Profile, class: string, id: string)
	local moves = Formula.moves(class, id) or {}
	local mastery = Formula.mastery(data, class, id)
	for _, key in RuneConfig.Keys do
		local move = moves[key]
		if move then
			local open = mastery >= move.Mastery
			local awake = class == "Rune" and data.Awakened[id] and data.Awakened[id][key]
			local shown: Types.Move = if awake then Formula.awaken(move) else move
			local parts = { ui("MoveCooldown", { count = string.format("%g", math.floor(shown.Cooldown * 10 + 0.5) / 10) }), ui("MoveEnergy", { count = math.ceil(Formula.energyCost(shown, data.Level)) }) }
			if not KINDS_WITHOUT_DAMAGE[move.Kind] then
				local hits: number = (shown.Count or 1) * (shown.Ticks or 1)
				table.insert(parts, 1, ui("MoveDamage", { count = math.floor(shown.Damage * 100 + 0.5) .. "%" .. (if hits > 1 then " × " .. hits else "") }))
			end
			Rows.row(list, {
				Title = key .. "  " .. Text.move(id, key), TitleColor = if open then Color.Text else Color.Dim,
				Tag = if not open then ui("MasteryShort", { count = move.Mastery }) elseif awake then ui("AwakenedTag") else nil, TagColor = if awake then Color.Shard else Color.Dim,
				Note = table.concat(parts, "   "),
			})
		end
	end
end

local function runes(body: Frame, data: Profile)
	local list = Rows.column(body, "Runes")
	local rune = RuneConfig.Runes[data.Rune]
	if rune then
		local tag, tint = Rows.runeTag(data.Rune)
		Rows.heading(list, ui("RuneCarved"), ui("MasteryLong", { count = Formula.mastery(data, "Rune", data.Rune) }))
		Rows.row(list, { Glyph = data.Rune, Color = rune.Color, Title = Text.name("Rune", data.Rune), Tag = tag, TagColor = tint, Note = Text.name("RuneNote", data.Rune) .. "\n" .. Rows.bonus(rune.Passive), Lit = true })
		moveLines(list, data, "Rune", data.Rune)
	else
		Rows.note(list, ui("NoRuneYet"))
	end
	local count = 0
	for _, amount in data.RuneBag do
		count += amount
	end
	local most = Game.StorageBase + (if player:GetAttribute("PassDeepPockets") then Game.StoragePassBonus else 0)
	Rows.heading(list, ui("RuneBag"), count .. " / " .. most)
	if count == 0 then
		Rows.note(list, ui("BagEmpty"))
	elseif data.Rune ~= "" then
		Rows.note(list, ui("CarveWarning"))
	end
	for _, id in RuneConfig.Order do
		local permanent = data.PermRunes[id] == true
		if id ~= data.Rune and ((data.RuneBag[id] or 0) > 0 or permanent) then
			local tag, tint = Rows.runeTag(id)
			Rows.row(list, {
				Glyph = id, Color = RuneConfig.Runes[id].Color, Title = Text.name("Rune", id), Tag = if permanent then tag .. " · " .. ui("Permanent") else tag, TagColor = tint, Note = Text.name("RuneNote", id),
				Actions = { { Text = ui("Carve"), Tone = "Main", Click = function()
					Link.ask("Carve", id)
					Window.close()
				end } },
			})
		end
	end
end

-- Gear -------------------------------------------------------------------------------------

function Menus.source(class: string, id: string): string
	local item = (Weapons :: any)[class][id]
	if item.Drop then
		return ui("DropsFrom", { boss = Text.name("Mob", item.Drop) })
	elseif item.Island then
		return ui("SoldAt", { island = Text.name("Island", item.Island) })
	end
	return ""
end

local function gear(body: Frame, data: Profile)
	local tabs = Style.box(body, UDim2.new(1, 0, 0, 34))
	Rows.tabs(tabs, { "Style", "Blade", "Ranged", "Accessory" }, gearClass, function(id)
		return Text.name("Slot", id)
	end, function(id)
		gearClass = id
		Window.refresh()
	end)
	local list = Rows.column(Style.box(body, UDim2.new(1, 0, 1, -40), UDim2.fromOffset(0, 40)), "Gear" .. gearClass)
	local ids: { string } = {}
	for id in (Weapons :: any)[gearClass] do
		table.insert(ids, id)
	end
	local class = gearClass
	table.sort(ids, function(a, b)
		local one, two = (Weapons :: any)[class][a], (Weapons :: any)[class][b]
		local ownA, ownB = data.Owned[class][a] == true, data.Owned[class][b] == true
		if ownA ~= ownB then
			return ownA
		end
		local x, y = one.Power or one.Level or 9999, two.Power or two.Level or 9999
		return if x == y then a < b else x < y
	end)
	for _, id in ids do
		local item = (Weapons :: any)[class][id]
		local owned = data.Owned[class][id] == true
		local worn = data.Equip[class] == id
		local tag = if class == "Accessory" then nil else ui("PowerTag", { count = string.format("%.2f", item.Power) })
		local note = if class == "Accessory" then Rows.bonus(item.Bonus) elseif owned then ui("MasteryLong", { count = Formula.mastery(data, class, id) }) else ""
		if not owned then
			note = if note == "" then Menus.source(class, id) else note .. "\n" .. Menus.source(class, id)
		end
		Rows.row(list, {
			Glyph = class, Color = if owned then item.Color else Color.Line, Title = Text.name(class, id), TitleColor = if owned then Color.Text else Color.Dim, Tag = tag, Note = note, Lit = worn,
			Actions = if not owned then nil elseif worn then (if class == "Style" then nil else { { Text = ui("TakeOff"), Click = Rows.ask("Equip", class, "") } }) else { { Text = ui("Equip"), Tone = "Main", Click = Rows.ask("Equip", class, id) } },
		})
		if worn and class ~= "Accessory" then
			moveLines(list, data, class, id)
		end
	end
end

-- Crew and other players ------------------------------------------------------------------------

local function loadCrew()
	task.spawn(function()
		local ok, crew = Link.call("CrewView")
		crewView = if ok then crew else nil
		if Window.Page and Window.Page.Id == "Menu" and Menus.Page == "Crew" then
			Window.refresh()
		end
	end)
end

local function crew(body: Frame, data: Profile)
	local list = Rows.column(body, "Crew")
	Rows.heading(list, ui("YourCrew"))
	if data.Crew == "" then
		local row = Style.box(list, UDim2.new(1, -8, 0, 38))
		row.LayoutOrder = Rows.order(list)
		local box = Style.make("TextBox", {
			Name = "CrewName", Text = "", PlaceholderText = ui("CrewNameHint"), PlaceholderColor3 = Color.Dim, TextColor3 = Color.Text, TextSize = 15, Font = Style.Font, ClearTextOnFocus = false,
			BackgroundColor3 = Color.Raised, Size = UDim2.new(1, -110, 1, 0), TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
		}) :: TextBox
		Style.round(box, 7)
		Style.pad(box, 10, 0)
		Style.button(row, ui("Create"), { Size = UDim2.fromOffset(102, 38), Position = UDim2.fromScale(1, 0), Anchor = Vector2.new(1, 0), Tone = "Main" }, function()
			Link.ask("CrewCreate", box.Text)
		end)
	else
		local view = crewView
		Rows.row(list, { Glyph = "Crew", Color = Color.Accent, Title = data.Crew, Note = ui("CrewNote"), Actions = { { Text = ui("Leave"), Click = Rows.ask("CrewLeave") } } })
		if view and view.Name == data.Crew then
			for userId, name in view.Members do
				local leader = tostring(view.Leader) == userId
				local mine = tostring(view.Leader) == tostring(player.UserId)
				Rows.row(list, {
					Title = name, Tag = if leader then ui("Leader") else nil, TagColor = Color.Accent,
					Actions = if mine and not leader then { { Text = ui("Remove"), Click = function()
						task.spawn(function()
							Link.call("CrewKick", userId)
							loadCrew()
						end)
					end } } else nil,
				})
			end
		end
	end
	Rows.heading(list, ui("PlayersHere"))
	local others = 0
	for _, other in Players:GetPlayers() do
		if other ~= player then
			others += 1
			local actions: { Rows.Action } = {}
			if data.Crew ~= "" and other:GetAttribute("Crew") ~= data.Crew then
				table.insert(actions, { Text = ui("Invite"), Click = Rows.ask("CrewInvite", other) })
			end
			table.insert(actions, { Text = ui("Trade"), Click = Rows.ask("TradeAsk", other) })
			local side = other:GetAttribute("Side")
			Rows.row(list, {
				Title = other.DisplayName, Tag = ui("LevelShort", { level = other:GetAttribute("Level") or 1 }),
				Note = (if side == "Raider" or side == "Einherjar" then ui("Fame" .. side, { count = Text.short((other:GetAttribute("Bounty") :: number?) or 0) }) else "") .. (if other:GetAttribute("Crew") ~= "" and other:GetAttribute("Crew") then "   " .. tostring(other:GetAttribute("Crew")) else ""),
				Actions = actions,
			})
		end
	end
	if others == 0 then
		Rows.note(list, ui("NobodyHere"))
	end
end

-- Rankings ------------------------------------------------------------------------------------------

local board = "Level"

local function ranks(body: Frame)
	local tabs = Style.box(body, UDim2.new(1, 0, 0, 34))
	Rows.tabs(tabs, { "Level", "Bounty" }, board, function(id)
		return ui("Board" .. id)
	end, function(id)
		board = id
		Window.refresh()
	end)
	local list = Rows.column(Style.box(body, UDim2.new(1, 0, 1, -40), UDim2.fromOffset(0, 40)), "Ranks", 4)
	local top = boards and boards[board]
	if not top or #top == 0 then
		Rows.note(list, ui("NoRanks"))
		return
	end
	for place, entry in top do
		local row = Style.make("Frame", { Name = "Rank", BackgroundColor3 = if entry.Name == player.Name then Color.Lifted else Color.Raised, Size = UDim2.new(1, -8, 0, 32), LayoutOrder = place, Parent = list })
		Style.round(row, 6)
		Style.text(row, tostring(place), 14, { Font = Style.Bold, TextColor3 = if place <= 3 then Color.Accent else Color.Dim, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0, 40, 1, 0) })
		Style.text(row, entry.Name, 15, { Position = UDim2.fromOffset(52, 0), Size = UDim2.new(1, -200, 1, 0) })
		Style.text(row, Text.number(entry.Value), 15, { Font = Style.Bold, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -12, 0, 0), AnchorPoint = Vector2.new(1, 0), Size = UDim2.new(0, 140, 1, 0) })
	end
end

-- Robux shop --------------------------------------------------------------------------------------------

local function shop(body: Frame, data: Profile)
	local list = Rows.column(body, "Shop")
	Rows.note(list, ui("ShopNote"))
	for _, id in Money.PassOrder do
		local item = Money.Passes[id]
		if item.Id > 0 then
			local owned = player:GetAttribute("Pass" .. id) == true
			Rows.row(list, { Title = Text.name("Pass", id), Note = Text.name("PassNote", id), Actions = { { Text = if owned then ui("Owned") else item.Robux .. " R$", Off = owned, Tone = if owned then nil else "Main", Click = function()
				if not owned then
					MarketplaceService:PromptGamePassPurchase(player, item.Id)
				end
			end } } })
		end
	end
	for _, id in Money.ProductOrder do
		local item = Money.Products[id]
		if item.Id > 0 then
			Rows.row(list, { Title = Text.name("Product", id), Actions = { { Text = item.Robux .. " R$", Tone = "Main", Click = function()
				MarketplaceService:PromptProductPurchase(player, item.Id)
			end } } })
		end
	end
	local headed = false
	for _, id in RuneConfig.Order do
		local item = Money.Permanent[id]
		if item and item.Id > 0 then
			if not headed then
				headed = true
				Rows.heading(list, ui("PermanentRunes"))
				Rows.note(list, ui("PermanentNote"))
			end
			local owned = data.PermRunes[id] == true
			local tag, tint = Rows.runeTag(id)
			Rows.row(list, { Glyph = id, Color = RuneConfig.Runes[id].Color, Title = Text.name("Rune", id), Tag = tag, TagColor = tint, Actions = { { Text = if owned then ui("Owned") else item.Robux .. " R$", Off = owned, Tone = if owned then nil else "Main", Click = function()
				if not owned then
					MarketplaceService:PromptProductPurchase(player, item.Id)
				end
			end } } })
		end
	end
end

-- Settings ---------------------------------------------------------------------------------------------------

local function settings(body: Frame, data: Profile)
	local list = Rows.column(body, "Settings")
	Rows.row(list, { Title = "Language / ภาษา", Actions = {
		{ Text = "ไทย", Tone = if Text.Lang == "th" then "Main" else nil, Click = function()
			Link.setLanguage("th")
			Link.ask("SetSetting", "Lang", "th")
		end },
		{ Text = "English", Tone = if Text.Lang == "en" then "Main" else nil, Click = function()
			Link.setLanguage("en")
			Link.ask("SetSetting", "Lang", "en")
		end },
	} })
	for _, name in { "Sound", "Shake", "PvP" } do
		local on = data.Settings[name] == true
		Rows.row(list, { Title = ui("Set" .. name), Note = if name == "PvP" then ui("SetPvPNote", { level = Game.PvpMinLevel }) else nil, Actions = { { Text = if on then ui("On") else ui("Off"), Tone = if on then "Main" else nil, Click = Rows.ask("SetSetting", name, not on) } } })
	end
	Rows.heading(list, ui("Codes"))
	local row = Style.box(list, UDim2.new(1, -8, 0, 38))
	row.LayoutOrder = Rows.order(list)
	local box = Style.make("TextBox", {
		Name = "Code", Text = "", PlaceholderText = ui("CodeHint"), PlaceholderColor3 = Color.Dim, TextColor3 = Color.Text, TextSize = 15, Font = Style.Font, ClearTextOnFocus = false,
		BackgroundColor3 = Color.Raised, Size = UDim2.new(1, -110, 1, 0), TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
	}) :: TextBox
	Style.round(box, 7)
	Style.pad(box, 10, 0)
	Style.button(row, ui("Redeem"), { Size = UDim2.fromOffset(102, 38), Position = UDim2.fromScale(1, 0), Anchor = Vector2.new(1, 0), Tone = "Main" }, function()
		Link.ask("Redeem", box.Text)
	end)
	if not Input.Touch then
		Rows.heading(list, ui("Keys"))
		Rows.note(list, ui("KeysNote"))
	end
end

-- Frame -----------------------------------------------------------------------------------------------------------

local PAGES: { [string]: (body: Frame, data: Profile) -> () } = {
	Hero = hero, Rune = runes, Gear = gear, Map = MapPage.build, Crew = crew, Ranks = ranks, Shop = shop, Settings = settings,
}

local function build(body: Frame)
	local data = Link.Data
	if not data then
		return
	end
	local rail = if Style.Compact then 116 else 138
	local nav = Style.box(body, UDim2.new(0, rail, 1, 0))
	nav.Name = "Nav"
	Style.stack(nav, 4)
	for index, id in ORDER do
		if id ~= "Shop" or onSale() then
			local chosen = id == Menus.Page
			local button = Style.make("TextButton", { Name = id, Text = "", BackgroundColor3 = Color.Lifted, BackgroundTransparency = if chosen then 0 else 1, Size = UDim2.new(1, 0, 0, 38), LayoutOrder = index, Parent = nav }) :: TextButton
			Style.round(button, 8)
			local tint = if chosen then Color.Accent else Color.Dim
			Style.glyph(button, (ICON :: any)[id] or id, tint, 20, UDim2.fromOffset(10, 9))
			Style.text(button, ui("Page" .. id), if Style.Compact then 13 else 15, { Font = Style.Bold, TextColor3 = if chosen then Color.Text else Color.Dim, Position = UDim2.fromOffset(39, 0), Size = UDim2.new(1, -40, 1, 0) })
			button.Activated:Connect(function()
				Sounds.ui("Click")
				Menus.show(id)
			end)
		end
	end
	local page = Style.box(body, UDim2.new(1, -rail - 14, 1, 0), UDim2.fromOffset(rail + 14, 0))
	page.Name = "Page"
	PAGES[Menus.Page](page, data)
end

local WATCH: { [string]: { [string]: boolean } } = {
	Hero = { Points = true, Stats = true, Titles = true, Title = true, Race = true, RaceRank = true, Abilities = true, Level = true },
	Rune = { Rune = true, RuneBag = true, PermRunes = true, Awakened = true }, Gear = { Owned = true, Equip = true }, Map = { Quest = true, Sea = true },
	Crew = { Crew = true }, Ranks = {}, Shop = { PermRunes = true }, Settings = { Settings = true },
}

function Menus.show(id: string)
	if not PAGES[id] then
		id = "Hero"
	end
	Menus.Page = id
	if id == "Crew" and Link.Data and Link.Data.Crew ~= "" then
		loadCrew()
	elseif id == "Ranks" then
		task.spawn(function()
			local ok, top = Link.call("Boards")
			if ok then
				boards = top
				if Window.Page and Window.Page.Id == "Menu" and Menus.Page == "Ranks" then
					Window.refresh()
				end
			end
		end)
	end
	Window.open({ Id = "Menu", Title = function()
		return ui("Page" .. Menus.Page)
	end, Width = 780, Height = 500, Build = build, Watch = WATCH[id] })
end

function Menus.toggle(id: string)
	if Window.Page and Window.Page.Id == "Menu" and Menus.Page == id then
		Window.close()
	else
		Menus.show(id)
	end
end

function Menus.start()
	Input.Opened:Connect(Menus.toggle)
	Link.Changed:Connect(function(changed: { [string]: boolean })
		if changed.Crew and Menus.Page == "Crew" and Window.Page and Window.Page.Id == "Menu" and Link.Data and Link.Data.Crew ~= "" then
			loadCrew()
		end
	end)
end

return Menus
