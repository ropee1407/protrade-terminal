--!strict
-- What stays on screen while playing: vitals, hotbar, moves, quest, money, messages.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Bodies = require(script.Parent.Bodies)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Input = require(script.Parent.Input)
local Land = require(ReplicatedStorage.Shared.Land)
local Link = require(script.Parent.Link)
local Motion = require(script.Parent.Motion)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Rows = require(script.Parent.Rows)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Sounds = require(script.Parent.Sounds)
local Style = require(script.Parent.Style)
local Text = require(ReplicatedStorage.Shared.Text)
local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)

local player = Players.LocalPlayer
local Color = Style.Color

local Hud = {
	-- Set by Main: opens a menu page.
	Menu = function(_page: string) end,
	-- The raid the player is in: { Wave, Waves, Left, Ends, Rune }
	Raid = nil :: any,
}

type Cell = { Key: string, Shade: Frame?, Time: TextLabel?, Ready: string?, Lock: number? }

local root: Frame
local toasts: Frame
local banner: Frame
local health: Style.Bar
local energy: Style.Bar
local healthText: TextLabel
local energyText: TextLabel
local xpBar: Style.Bar
local levelText: TextLabel
local goldText: TextLabel
local shardText: TextLabel
local chips: Frame
local bossBox: Frame
local bossBar: Style.Bar
local bossName: TextLabel
local raidText: TextLabel
local questBox: Frame
local slotsBox: Frame
local skillsBox: Frame
local riseButton: TextButton? = nil
local cells: { Cell } = {}
local chipLine = ""

local function press(button: GuiButton, down: () -> (), up: (() -> ())?)
	-- InputBegan instead of Activated: attacks must answer on touch, not on release.
	button.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			down()
			if up then
				local release = up
				local link: RBXScriptConnection
				link = input.Changed:Connect(function()
					if input.UserInputState == Enum.UserInputState.End then
						link:Disconnect()
						release()
					end
				end)
			end
		end
	end)
end

local function round(parent: Instance, x: number, y: number, radius: number, color: Color3, clear: number): TextButton
	local button = Style.make("TextButton", {
		Text = "", BackgroundColor3 = color, BackgroundTransparency = clear, Size = UDim2.fromOffset(radius * 2, radius * 2),
		Position = UDim2.new(1, x, 1, y), AnchorPoint = Vector2.new(0.5, 0.5), Parent = parent,
	}) :: TextButton
	Style.make("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = button })
	Style.edge(button, Color3.new(1, 1, 1), 1.5, 0.65)
	return button
end

-- Touch buttons sit around Roblox's own jump button. Returns its centre and a
-- multiplier, both measured from the bottom right corner in design units.
local function around(): (number, number, number)
	local camera = workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(844, 390)
	local jump = if math.min(view.X, view.Y) <= 500 then 70 else 120
	local factor = (if jump == 70 then 1 else 1.3) / Style.Scale
	return -(jump - 10) / Style.Scale, -(jump / 2 + 20) / Style.Scale, factor
end

-- Hotbar --------------------------------------------------------------------------------------

local function drawSlots()
	Style.clear(slotsBox)
	local size = if Style.Compact then 46 else 60
	for slot, class in Weapons.Slots do
		local _, id = Input.weapon(slot)
		local chosen = slot == Input.Slot
		local button = Style.make("TextButton", {
			Name = "Slot" .. slot, Text = "", BackgroundColor3 = if chosen then Color.Lifted else Color.Panel, BackgroundTransparency = if chosen then 0.05 else 0.25,
			Size = UDim2.fromOffset(size, size), Position = UDim2.fromOffset((slot - 1) * (size + 7), 0), Parent = slotsBox,
		}) :: TextButton
		Style.round(button, 9)
		Style.edge(button, if chosen then Color.Accent else Color.Line, if chosen then 2 else 1, if chosen then 0 else 0.3)
		if id ~= "" then
			local glyph, tint = Rows.picture(class, id)
			Style.glyph(button, glyph, tint, size * 0.52, UDim2.new(0.5, 0, 0, size * 0.12), Vector2.new(0.5, 0))
		else
			Style.glyph(button, class, Color.Line, size * 0.46, UDim2.new(0.5, 0, 0, size * 0.15), Vector2.new(0.5, 0))
		end
		Style.text(button, if id ~= "" and class == "Rune" then (string.gsub(Text.name("Rune", id), "^Rune of ", "")) elseif id ~= "" then Text.name(class, id) else Text.name("Slot", class), if Style.Compact then 9 else 11, {
			TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd, TextColor3 = if chosen then Color.Text else Color.Dim,
			Size = UDim2.new(1, -4, 0, 14), Position = UDim2.new(0, 2, 1, -15),
		})
		if not Input.Touch then
			Style.text(button, tostring(slot), 11, { Font = Style.Bold, TextColor3 = Color.Dim, Position = UDim2.fromOffset(5, 1), Size = UDim2.fromOffset(12, 15) })
		end
		press(button, function()
			Input.pick(slot)
		end)
	end
end

-- Moves -----------------------------------------------------------------------------------------

local function shadeOf(parent: Instance, circle: boolean): Frame
	-- Drains downwards as the cooldown runs out.
	local clip = Style.make("CanvasGroup", { Name = "Clip", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = parent })
	Style.make("UICorner", { CornerRadius = if circle then UDim.new(0.5, 0) else UDim.new(0, 7), Parent = clip })
	return Style.make("Frame", { Name = "Shade", BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.35, Size = UDim2.fromScale(1, 0), AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Visible = false, Parent = clip })
end

local POWERS = { "Step", "Aura", "Instinct", "Race", "Awaken" }
local POWER_KEY = { Dash = "Q", Step = "R", Aura = "J", Instinct = "E", Race = "T", Awaken = "Y" }

local function hasPower(data: Types.Profile, name: string): boolean
	if name == "Race" then
		return data.RaceRank >= 3
	elseif name == "Awaken" then
		return data.RaceRank >= 4
	end
	return data.Abilities[name] == true
end

local function powerReady(name: string): string?
	return if name == "Step" or name == "Race" then name else nil
end

local function touchMoves(data: Types.Profile, class: string, id: string, moves: { [string]: Types.Move })
	local jumpX, jumpY, k = around()
	local places: { [string]: { number } } = { Z = { -15, -184 }, X = { -86, -163 }, C = { -143, -116 }, V = { -177, -51 }, F = { -183, 23 } }
	local mastery = Formula.mastery(data, class, id)
	local look = if class == "Rune" then RuneConfig.Runes[id].Color else ((Weapons :: any)[class])[id].Color :: Color3
	local hit = round(skillsBox, jumpX - 98 * k, jumpY - 36 * k, 32 * k, Color.Panel, 0.3)
	hit.Name = "Attack"
	Style.glyph(hit, if class == "Rune" then id else class, look, 34 * k, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	press(hit, function()
		Input.fire(true)
	end, function()
		Input.fire(false)
	end)
	local dash = round(skillsBox, jumpX - 16 * k, jumpY - 98 * k, 23 * k, Color.Panel, 0.35)
	dash.Name = "Dash"
	Style.glyph(dash, "Dash", Color.Text, 24 * k, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	table.insert(cells, { Key = "Dash", Ready = "Dash", Shade = shadeOf(dash, true) })
	press(dash, function()
		Input.power("Dash")
	end)
	for key, place in places do
		local move = moves[key]
		if move then
			local locked = mastery < move.Mastery
			local awake = class == "Rune" and data.Awakened[id] and data.Awakened[id][key]
			local button = round(skillsBox, jumpX + place[1] * k, jumpY + place[2] * k, 26 * k, if locked then Color.Panel else look:Lerp(Color.Panel, 0.6), if locked then 0.5 else 0.2)
			button.Name = "Skill" .. key
			if awake then
				Style.edge(button, Color.Shard, 2.5)
			end
			if locked then
				Style.glyph(button, "Lock", Color.Dim, 18 * k, UDim2.new(0.5, 0, 0, 9 * k), Vector2.new(0.5, 0))
				Style.text(button, tostring(move.Mastery), 11 * k, { TextColor3 = Color.Dim, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 1, -21 * k), Size = UDim2.new(1, 0, 0, 14 * k) })
			else
				Style.text(button, key, 21 * k, { Name = "Key", Font = Style.Bold, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) })
			end
			local shade = shadeOf(button, true)
			local time = Style.text(button, "", 17 * k, { Name = "Time", Font = Style.Bold, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), Visible = false, TextStrokeTransparency = 0.4 })
			table.insert(cells, { Key = key, Shade = shade, Time = time, Ready = class .. ":" .. id .. ":" .. key })
			press(button, function()
				Input.skill(key)
			end)
		end
	end
	local rise = round(skillsBox, jumpX - 250 * k, jumpY - 100 * k, 24 * k, Color.Energy, 0.3)
	rise.Name = "Rise"
	rise.Visible = false
	Style.text(rise, "▲", 20 * k, { TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) })
	press(rise, function()
		Motion.Rise = true
	end, function()
		Motion.Rise = false
	end)
	riseButton = rise
	-- Unlocked powers along the top edge, clear of the thumbs.
	local spot = 0
	for _, name in POWERS do
		if hasPower(data, name) then
			spot += 1
			local button = Style.make("TextButton", { Name = name, Text = "", BackgroundColor3 = Color.Panel, BackgroundTransparency = 0.3, Size = UDim2.fromOffset(40, 40), Position = UDim2.new(1, -100 - spot * 46, 0, 8), Parent = skillsBox }) :: TextButton
			Style.round(button, 9)
			Style.edge(button, Color.Line, 1, 0.3)
			Style.glyph(button, name, Color.Text, 24, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
			table.insert(cells, { Key = name, Shade = shadeOf(button, false), Ready = powerReady(name) })
			press(button, function()
				Input.power(name)
			end)
		end
	end
end

local function keyRow(index: number, key: string, name: string, locked: number?, ready: string?, lit: Color3?)
	local row = Style.make("Frame", { Name = "Move" .. key, BackgroundColor3 = Color.Panel, BackgroundTransparency = 0.25, Size = UDim2.fromOffset(212, 31), Position = UDim2.fromOffset(0, index * 35), Parent = skillsBox })
	Style.round(row, 7)
	if lit then
		Style.edge(row, lit, 1, 0.2)
	end
	local shade = shadeOf(row, false)
	local cap = Style.make("TextLabel", { Text = key, Font = Style.Bold, TextSize = 14, TextColor3 = if locked then Color.Dim else Color.Panel, BackgroundColor3 = if locked then Color.Raised else Color.Text, Size = UDim2.fromOffset(23, 23), Position = UDim2.fromOffset(4, 4), Parent = row })
	Style.round(cap, 5)
	Style.text(row, name, 14, { TextColor3 = if locked then Color.Dim else Color.Text, Position = UDim2.fromOffset(35, 0), Size = UDim2.new(1, -92, 1, 0), TextTruncate = Enum.TextTruncate.AtEnd })
	local time = Style.text(row, if locked then Text.ui("MasteryShort", { count = locked }) else "", 13, { Name = "Time", Font = Style.Bold, TextColor3 = if locked then Color.Dim else Color.Text, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -9, 0, 0), AnchorPoint = Vector2.new(1, 0), Size = UDim2.new(0, 84, 1, 0) })
	table.insert(cells, { Key = key, Shade = shade, Time = if locked then nil else time, Ready = ready })
end

local function drawSkills()
	Style.clear(skillsBox)
	table.clear(cells)
	riseButton = nil
	local data = Link.Data
	local class, id = Input.weapon()
	local moves = Formula.moves(class, id)
	if not data or not moves then
		return
	end
	if Input.Touch then
		touchMoves(data, class, id, moves)
		return
	end
	local mastery = Formula.mastery(data, class, id)
	local head = Style.make("Frame", { Name = "Head", BackgroundTransparency = 1, Size = UDim2.fromOffset(212, 32), Parent = skillsBox })
	Style.text(head, Text.name(class, id), 15, { Font = Style.Bold, TextColor3 = if class == "Rune" then RuneConfig.Runes[id].Color else Color.Text, Size = UDim2.new(1, -80, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd, TextStrokeTransparency = 0.7 })
	Style.text(head, Text.ui("MasteryShort", { count = mastery }), 13, { TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(1, 0, 0, 20), TextStrokeTransparency = 0.6 })
	local entry = data.Mastery[class .. ":" .. id]
	Style.bar(head, Color.Accent, UDim2.new(1, 0, 0, 4), UDim2.fromOffset(0, 23)).Set(if entry then entry.X / Formula.masteryNeeded(entry.L) else 0)
	local index = 1
	for _, key in RuneConfig.Keys do
		local move = moves[key]
		if move then
			local awake = class == "Rune" and data.Awakened[id] and data.Awakened[id][key]
			keyRow(index, key, Text.move(id, key), if mastery < move.Mastery then move.Mastery else nil, class .. ":" .. id .. ":" .. key, if awake then Color.Shard else nil)
			index += 1
		end
	end
	keyRow(index, "Q", Text.ui("DashName"), nil, "Dash")
	for _, name in POWERS do
		if hasPower(data, name) then
			index += 1
			keyRow(index, (POWER_KEY :: any)[name], if name == "Race" or name == "Awaken" then Text.ui(name .. "Name") else Text.name("Ability", name), nil, powerReady(name))
		end
	end
	skillsBox.Size = UDim2.fromOffset(212, (index + 1) * 35)
end

-- Quest -------------------------------------------------------------------------------------------

local function drawQuest()
	Style.clear(questBox)
	local data = Link.Data
	if not data then
		return
	end
	local width = if Style.Compact then 196 else 236
	local small = if Style.Compact then 11 else 13
	local card = Style.panel(questBox, UDim2.new(0, width, 0, 0))
	card.Name = "Card"
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundTransparency = 0.3
	Style.pad(card, 10, if Style.Compact then 6 else 9)
	Style.stack(card, 3)
	local quest = data.Quest
	local info = quest and Quests.All[quest.Id]
	if quest and info then
		Style.note(card, Text.ui("QuestGoal", { count = info.Need, mob = Text.name("Mob", info.Mob) }), if Style.Compact then 13 else 15, { Font = Style.Bold, TextColor3 = Color.Text, LayoutOrder = 1 })
		local bar = Style.bar(card, Color.Accent, UDim2.new(1, 0, 0, 6))
		bar.Frame.LayoutOrder = 2
		bar.Set(quest.Count / info.Need)
		Style.text(card, quest.Count .. " / " .. info.Need .. "   " .. Text.name("Island", info.Island), small, { TextColor3 = Color.Dim, LayoutOrder = 3 })
		Style.text(card, Text.ui("QuestPays", { gold = Text.short(Formula.questGold(info.Level, info.Boss)), xp = Text.short(Formula.questXP(info.Level, info.Boss)) }), small, { TextColor3 = Color.Accent, LayoutOrder = 4 })
	else
		local best = Quests.best(data.Level, data.Sea)
		if best then
			Style.text(card, Text.ui("NextQuest"), small, { TextColor3 = Color.Accent, Font = Style.Bold, LayoutOrder = 1 })
			Style.note(card, Text.ui("NextQuestAt", { island = Text.name("Island", best.Island), mob = Text.name("Mob", best.Mob) }), if Style.Compact then 12 else 14, { TextColor3 = Color.Text, LayoutOrder = 2 })
		end
	end
	if data.Points > 0 then
		local points = Style.button(card, Text.ui("SpendPoints", { count = data.Points }), { Size = UDim2.new(1, 0, 0, 28), Tone = "Main", TextSize = small, Order = 5 }, function()
			Hud.Menu("Hero")
		end)
		points.Name = "Points"
	end
end

-- Numbers ------------------------------------------------------------------------------------------

local function drawMoney()
	local data = Link.Data
	if data then
		levelText.Text = Text.ui("LevelShort", { level = data.Level })
		goldText.Text = Text.short(data.Gold)
		shardText.Text = Text.short(data.Shards)
		xpBar.Set(data.XP / Formula.xpNeeded(data.Level))
	end
end

local function money(parent: Frame, glyph: string, color: Color3, x: number, y: number): TextLabel
	Style.glyph(parent, glyph, color, 17, UDim2.fromOffset(x, y + 1))
	return Style.text(parent, "0", 15, { Font = Style.Bold, Position = UDim2.fromOffset(x + 22, y), Size = UDim2.fromOffset(90, 19) })
end

local function icon(parent: Instance, page: string, glyph: string, position: UDim2, size: number, anchor: Vector2?)
	local button = Style.make("TextButton", { Name = "Open" .. page, Text = "", BackgroundColor3 = Color.Panel, BackgroundTransparency = 0.25, Size = UDim2.fromOffset(size, size), Position = position, AnchorPoint = anchor or Vector2.zero, Parent = parent }) :: TextButton
	Style.round(button, 9)
	Style.edge(button, Color.Line, 1, 0.3)
	Style.glyph(button, glyph, Color.Text, size * 0.58, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	button.Activated:Connect(function()
		Hud.Menu(page)
	end)
end

local function build()
	Style.clear(root) -- keeps the UIScale
	local compact = Style.Compact
	-- Vitals and hotbar, bottom centre
	local width = if compact then 238 else 300
	local slot = if compact then 46 else 60
	local barWidth = slot * 4 + 21
	local lift = if compact then 5 else 14
	slotsBox = Style.box(root, UDim2.fromOffset(barWidth, slot), UDim2.new(0.5, 0, 1, -lift), Vector2.new(0.5, 1))
	slotsBox.Name = "Slots"
	local tall = if compact then 15 else 20
	energy = Style.bar(root, Color.Energy, UDim2.fromOffset(width, tall - 5), UDim2.new(0.5, 0, 1, -lift - slot - 7), Vector2.new(0.5, 1))
	health = Style.bar(root, Color.Health, UDim2.fromOffset(width, tall), UDim2.new(0.5, 0, 1, -lift - slot - 7 - tall), Vector2.new(0.5, 1))
	health.Frame.Name, energy.Frame.Name = "Health", "Energy"
	healthText = Style.text(health.Frame, "", tall - 6, { Font = Style.Bold, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), TextStrokeTransparency = 0.6 })
	energyText = Style.text(energy.Frame, "", tall - 8, { Font = Style.Bold, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), TextStrokeTransparency = 0.6 })
	chips = Style.box(root, UDim2.fromOffset(600, 22), UDim2.new(0.5, 0, 1, -lift - slot - 13 - tall * 2), Vector2.new(0.5, 1))
	chips.Name = "Chips"
	Style.stack(chips, 6, true, Enum.HorizontalAlignment.Center)

	-- Level and money
	local top = Style.topBar()
	local purse = Style.box(root, UDim2.fromOffset(260, 50), if compact then UDim2.fromOffset(12, top + 2) else UDim2.new(0, 16, 1, -108))
	purse.Name = "Purse"
	levelText = Style.text(purse, "", if compact then 16 else 20, { Font = Style.Bold, Size = UDim2.fromOffset(110, 24), TextStrokeTransparency = 0.6 })
	xpBar = Style.bar(purse, Color.Accent, UDim2.fromOffset(if compact then 196 else 236, 6), UDim2.fromOffset(0, 26))
	goldText = money(purse, "Gold", Color.Accent, if compact then 76 else 98, 3)
	shardText = money(purse, "Shard", Color.Shard, if compact then 144 else 176, 3)

	if compact then
		icon(root, "Hero", "Menu", UDim2.new(1, -12, 0, 8), 40, Vector2.new(1, 0))
		icon(root, "Map", "Map", UDim2.new(1, -58, 0, 8), 40, Vector2.new(1, 0))
	else
		local bar = Style.box(root, UDim2.fromOffset(260, 42), UDim2.new(0, 16, 1, -58))
		bar.Name = "Pages"
		for index, page in { "Hero", "Rune", "Gear", "Map", "Crew", "Settings" } do
			icon(bar, page, if page == "Gear" then "Blade" else page, UDim2.fromOffset((index - 1) * 44, 0), 38)
		end
	end

	-- Chat owns the top left of a desktop, so the quest sits at mid-height.
	questBox = Style.box(root, UDim2.fromOffset(240, 120), if compact then UDim2.fromOffset(12, top + 40) else UDim2.new(0, 16, 0.5, -20))
	questBox.Name = "Quest"

	skillsBox = if Input.Touch then Style.box(root, UDim2.fromScale(1, 1)) else Style.box(root, UDim2.fromOffset(212, 220), UDim2.new(1, -16, 1, -14), Vector2.new(1, 1))
	skillsBox.Name = "Skills"

	bossBox = Style.box(root, UDim2.fromOffset(if compact then 300 else 430, 42), UDim2.new(0.5, 0, 0, if compact then 8 else 16), Vector2.new(0.5, 0))
	bossBox.Name = "Boss"
	bossBox.Visible = false
	bossName = Style.text(bossBox, "", if compact then 14 else 17, { Font = Style.Bold, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 22), TextStrokeTransparency = 0.4 })
	bossBar = Style.bar(bossBox, Color.Health, UDim2.new(1, 0, 0, if compact then 9 else 12), UDim2.fromOffset(0, 24))
	raidText = Style.text(root, "", if compact then 13 else 16, { Name = "Raid", Font = Style.Bold, TextColor3 = Color.Shard, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0.5, 0, 0, if compact then 48 else 62), AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(420, 22), TextStrokeTransparency = 0.4 })

	toasts = Style.box(root, UDim2.fromOffset(if compact then 330 else 460, 180), UDim2.new(0.5, 0, 0, if compact then 72 else 92), Vector2.new(0.5, 0))
	toasts.Name = "Toasts"
	Style.stack(toasts, 5, false, Enum.HorizontalAlignment.Center)
	banner = Style.box(root, UDim2.fromOffset(620, 90), UDim2.fromScale(0.5, if compact then 0.3 else 0.26), Vector2.new(0.5, 0))
	banner.Name = "Banner"

	drawSlots()
	drawSkills()
	drawQuest()
	drawMoney()
	chipLine = ""
end

-- Messages -------------------------------------------------------------------------------------------

local TONES: { [string]: { Color: Color3, Sound: string? } } = {
	Good = { Color = Color.Good }, Bad = { Color = Color.Bad, Sound = "Bad" }, Quest = { Color = Color.Accent, Sound = "Good" },
	Drop = { Color = Color.Shard, Sound = "Level" }, Danger = { Color = Color.Bad, Sound = "Level" }, Level = { Color = Color.Accent, Sound = "Level" },
}
local lastToast = ""
local lastAt = 0
local shown = 0

-- Big words in the upper middle: level ups and arriving at an island.
function Hud.banner(title: string, note: string, color: Color3)
	Style.clear(banner)
	local big = if Style.Compact then 27 else 38
	local a = Style.text(banner, title, big, { Font = Enum.Font.BuilderSansExtraBold, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Center, TextStrokeTransparency = 0.5 })
	local b = Style.text(banner, note, big * 0.45, { TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, big * 1.3), TextStrokeTransparency = 0.6 })
	task.delay(2.4, function()
		for _, label in { a, b } do
			if label.Parent then
				Style.tween(label, 0.7, { TextTransparency = 1, TextStrokeTransparency = 1 })
			end
		end
	end)
end

function Hud.toast(line: string, tone: string?)
	local style: { Color: Color3, Sound: string? } = TONES[tone or ""] or { Color = Color.Text }
	local now = os.clock()
	if line == lastToast and now - lastAt < 1.5 then
		return
	end
	lastToast, lastAt = line, now
	if style.Sound then
		Sounds.ui(style.Sound)
	end
	shown += 1
	local list: { GuiObject } = {}
	for _, child in toasts:GetChildren() do
		if child:IsA("GuiObject") then
			table.insert(list, child)
		end
	end
	table.sort(list, function(a: GuiObject, b: GuiObject)
		return a.LayoutOrder < b.LayoutOrder
	end)
	while #list >= (if Style.Compact then 3 else 4) do
		(table.remove(list, 1) :: GuiObject):Destroy()
	end
	local size = if Style.Compact then 13 else 15
	local label = Style.make("TextLabel", {
		Name = "Toast", Text = line, TextSize = size, Font = Style.Bold, TextColor3 = style.Color, BackgroundColor3 = Color.Panel, BackgroundTransparency = 0.18,
		AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(), TextWrapped = true, LayoutOrder = shown, Parent = toasts,
	}) :: TextLabel
	Style.round(label, 7)
	Style.pad(label, 13, 5)
	Style.make("UISizeConstraint", { MaxSize = Vector2.new(if Style.Compact then 326 else 456, 200), Parent = label })
	task.delay(2.6 + #line * 0.02, function()
		if label.Parent then
			Style.tween(label, 0.4, { TextTransparency = 1, BackgroundTransparency = 1 })
			task.wait(0.45)
			label:Destroy()
		end
	end)
end

-- Every frame -----------------------------------------------------------------------------------------

local function chipList(): { { string | Color3 } }
	local list: { { string | Color3 } } = {}
	local data = Link.Data
	local rootPart = Motion.root()
	if not data or not rootPart then
		return list
	end
	local function add(key: string, color: Color3, args: { [string]: any }?)
		table.insert(list, { Text.ui(key, args), color })
	end
	if player:GetAttribute("Tagged") then
		add("ChipCombat", Color.Bad)
	elseif Land.inTown(rootPart.Position) then
		add("ChipSafe", Color.Good)
	end
	if player:GetAttribute("Stunned") then
		add("ChipStunned", Color.Bad)
	end
	if player:GetAttribute("Swimming") and data.Rune ~= "" then
		local bonus = Formula.bonus(data)
		if not bonus.Swim and not bonus.WaterWalk then
			add("ChipDrowning", Color.Bad)
		end
	end
	local shield = (player:GetAttribute("Shield") :: number?) or 0
	if shield > 0 then
		add("ChipShield", Color.Energy, { amount = Text.short(shield) })
	end
	if player:GetAttribute("Aura") then
		add("ChipAura", Color.Accent, { stage = player:GetAttribute("AuraStage") or 1 })
	end
	if player:GetAttribute("Instinct") then
		add("ChipInstinct", Color.Good, { count = player:GetAttribute("Dodges") or 0 })
	end
	if player:GetAttribute("Awakened") then
		add("ChipAwakened", Color.Shard)
	elseif data.RaceRank >= 4 then
		add("ChipGauge", Color.Shard, { share = math.floor(((player:GetAttribute("AwakenGauge") :: number?) or 0) * 100) })
	end
	local boost = (data.Timers.XP2 or 0) - Link.time()
	if boost > 0 then
		add("ChipBoost", Color.Accent, { time = Text.clock(boost) })
	end
	return list
end

local nextSlow = 0
local islandShown = ""

local function slow()
	-- Status chips
	local list = chipList()
	local words: { string } = {}
	for _, chip in list do
		table.insert(words, chip[1] :: string)
	end
	local line = table.concat(words, "|")
	if line ~= chipLine then
		chipLine = line
		Style.clear(chips)
		for index, chip in list do
			local label = Style.make("TextLabel", { Text = chip[1], TextSize = if Style.Compact then 11 else 13, Font = Style.Bold, TextColor3 = chip[2], BackgroundColor3 = Color.Panel, BackgroundTransparency = 0.3, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, if Style.Compact then 18 else 21), LayoutOrder = index, Parent = chips })
			Style.round(label, 6)
			Style.make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), Parent = label })
		end
	end
	-- Nearest boss
	local rootPart = Motion.root()
	local found: Bodies.Mob? = nil
	if rootPart then
		local best = 150
		for _, mob in Bodies.All do
			local distance = (mob.Pos - rootPart.Position).Magnitude
			if (mob.Boss or mob.Def.Body == "Ship") and distance < best then
				found, best = mob, distance
			end
		end
		local island, away = Land.nearest(rootPart.Position)
		local id = if away < 20 and not Hud.Raid then island.Id :: string else ""
		if id ~= islandShown then
			islandShown = id
			if id ~= "" then
				Hud.banner(Text.name("Island", id), Text.ui("IslandLevel", { level = island.Level }), Color.Text)
			end
		end
	end
	bossBox.Visible = found ~= nil
	if found then
		bossName.Text = Text.name("Mob", found.DefId) .. "  " .. Text.ui("LevelShort", { level = found.Level })
		bossBar.Set(found.Share)
	end
	local raid = Hud.Raid
	raidText.Text = if raid then Text.ui("RaidStatus", { wave = raid.Wave, waves = raid.Waves, left = raid.Left, time = Text.clock(raid.Ends - Link.time()) }) else ""
	if riseButton then
		riseButton.Visible = player:GetAttribute("Travel") == "Flight"
	end
end

local function step()
	local humanoid = Motion.humanoid()
	local now = os.clock()
	if humanoid then
		local share = humanoid.Health / math.max(1, humanoid.MaxHealth)
		health.Set(share)
		healthText.Text = Text.number(math.ceil(humanoid.Health)) .. " / " .. Text.number(humanoid.MaxHealth)
		-- Low health beats like a heart.
		health.Fill.BackgroundColor3 = if share < 0.3 then Color.Health:Lerp(Color3.new(1, 1, 1), 0.35 + 0.35 * math.sin(now * 9)) else Color.Health
	end
	local have, most = (player:GetAttribute("Energy") :: number?) or 0, (player:GetAttribute("MaxEnergy") :: number?) or 100
	energy.Set(have / math.max(1, most))
	energyText.Text = Text.number(have) .. " / " .. Text.number(most)
	for _, cell in cells do
		local ready = cell.Ready
		local shade = cell.Shade
		if ready and shade then
			local left, length = 0, 1
			if ready == "Dash" then
				left, length = Motion.DashReady - now, Shop.Dash.Cooldown
			elseif Input.Ready[ready] then
				left, length = Input.Ready[ready].At - now, Input.Ready[ready].Length
			end
			local waiting = left > 0
			if shade.Visible ~= waiting then
				shade.Visible = waiting
				if cell.Time then
					cell.Time.Visible = waiting
				end
			end
			if waiting then
				shade.Size = UDim2.fromScale(1, math.clamp(left / length, 0, 1))
				if cell.Time then
					cell.Time.Text = if left >= 10 then tostring(math.ceil(left)) else string.format("%.1f", left)
				end
			end
		end
	end
	if now > nextSlow then
		nextSlow = now + 0.2
		slow()
	end
end

function Hud.start()
	root = Style.screen("Hud", 5)
	-- Roblox's own health bar and tool bar would sit on top of these.
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	build()
	Link.Relabel:Connect(build)
	Style.Resized:Connect(build)
	Input.Picked:Connect(function()
		drawSlots()
		drawSkills()
	end)
	Link.Changed:Connect(function(changed: { [string]: boolean })
		if changed.Rune or changed.Equip then
			drawSlots()
		end
		if changed.Rune or changed.Equip or changed.Mastery or changed.Awakened or changed.Abilities or changed.RaceRank then
			drawSkills()
		end
		if changed.Quest or changed.Points or changed.Level or changed.Sea then
			drawQuest()
		end
		drawMoney()
	end)
	Link.Toast:Connect(function(key: string, args: any, tone: string?)
		if key == "LevelUp" then
			Hud.banner(Text.ui("LevelShort", args), Text.ui("LevelUp", args), Color.Accent)
			Sounds.ui("Level")
		else
			Hud.toast(Text.notice(key, args), tone)
		end
	end)
	RunService.RenderStepped:Connect(step)
end

return Hud
