--!strict
-- The sea chart. Coastlines are drawn from the same height function that builds the land.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Motion = require(script.Parent.Motion)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Style = require(script.Parent.Style)
local Text = require(ReplicatedStorage.Shared.Text)
local Types = require(ReplicatedStorage.Shared.Types)
local Window = require(script.Parent.Window)

local Color = Style.Color

local MapPage = {
	-- Wild runes, kept up to date by Tags: { runeId, island, position, ends }
	Wild = {} :: { { any } },
}

local HALF = 2700
local LAND: { [string]: Color3 } = {
	Meadow = Color3.fromRGB(112, 158, 84), Forest = Color3.fromRGB(70, 120, 66), Harbor = Color3.fromRGB(134, 150, 104), Snow = Color3.fromRGB(214, 226, 238),
	Volcanic = Color3.fromRGB(96, 74, 74), Marsh = Color3.fromRGB(88, 98, 70), Sky = Color3.fromRGB(222, 186, 92), Ruins = Color3.fromRGB(150, 150, 136),
	DarkForest = Color3.fromRGB(58, 78, 68), Crystal = Color3.fromRGB(178, 168, 222), Mist = Color3.fromRGB(122, 134, 150), Reef = Color3.fromRGB(208, 190, 140), Battlefield = Color3.fromRGB(140, 104, 82),
}

local shownSea = 0

-- One strip per row of the coastline: shore, then high ground on top.
local function coast(parent: Frame, island: Types.Island, x: number, y: number, scale: number)
	local color = LAND[island.Biome]
	local rows = 11
	local tall = island.Radius * 1.1 * scale / rows
	for _, layer in { { 0.5, 0.25 }, { 14, 0 } } do
		for row = -rows, rows do
			local dz = row * island.Radius * 1.1 / rows
			local first: number?, last: number? = nil, nil
			for column = -14, 14 do
				local dx = column * island.Radius * 1.1 / 14
				if Land.relative(island, dx, dz) > layer[1] then
					first = first or dx
					last = dx
				end
			end
			if first and last then
				Style.make("Frame", {
					BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), layer[2]), Size = UDim2.fromOffset((last - first) * scale + 2, tall + 0.8),
					Position = UDim2.fromOffset(x + first * scale - 1, y + dz * scale - tall / 2), Parent = parent,
				})
			end
		end
	end
end

local function dot(parent: Frame, color: Color3, size: number): Frame
	local mark = Style.make("Frame", { BackgroundColor3 = color, Size = UDim2.fromOffset(size, size), AnchorPoint = Vector2.new(0.5, 0.5), Rotation = 45, ZIndex = 5, Parent = parent })
	Style.edge(mark, Color3.new(0, 0, 0), 1.5)
	return mark
end

function MapPage.build(body: Frame, data: Types.Profile)
	local here = Motion.root()
	if shownSea == 0 then
		shownSea = if here then Land.seaAt(here.Position) else data.Sea
	end
	local side = math.min(Style.Height - 90, 440)
	local sea = Islands.Seas[shownSea]
	local chart = Style.make("Frame", { Name = "Chart", BackgroundColor3 = Color3.fromRGB(26, 58, 84), Size = UDim2.fromOffset(side, side), ClipsDescendants = true, Parent = body }) :: Frame
	Style.round(chart, 8)
	local scale = side / (HALF * 2)
	local function place(position: Vector3): (number, number)
		return (position.X - sea.X + HALF) * scale, (position.Z - sea.Z + HALF) * scale
	end
	for line = 1, 5 do
		Style.make("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.93, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromScale(0, line / 6), Parent = chart })
		Style.make("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.93, Size = UDim2.new(0, 1, 1, 0), Position = UDim2.fromScale(line / 6, 0), Parent = chart })
	end
	local quest = data.Quest and Quests.All[data.Quest.Id]
	local target = if quest then quest.Island else nil
	if not target then
		local best = Quests.best(data.Level, shownSea)
		target = best and best.Island
	end
	for _, id in Islands.Order do
		local island = Islands.Islands[id]
		if island.Sea == shownSea then
			local x, y = place(Vector3.new(island.X, 0, island.Z))
			coast(chart, island, x, y, scale)
			local lit = id == target
			Style.text(chart, Text.name("Island", id), 12, { Font = Style.Bold, ZIndex = 4, TextColor3 = if lit then Color.Accent else Color.Text, TextStrokeTransparency = 0.35, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(x, y + island.Radius * scale + 1), AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(130, 15) })
			Style.text(chart, Text.ui("LevelShort", { level = island.Level }), 11, { ZIndex = 4, TextColor3 = if data.Level >= island.Level then Color.Good else Color.Bad, TextStrokeTransparency = 0.35, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(x, y + island.Radius * scale + 14), AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(130, 14) })
		end
	end
	if quest and Islands.Islands[quest.Island].Sea == shownSea then
		local island = Islands.Islands[quest.Island]
		for _, camp in island.Camps do
			if camp.Mob == quest.Mob then
				local x, y = place(Land.camp(island, camp))
				dot(chart, Color.Accent, 9).Position = UDim2.fromOffset(x, y)
			end
		end
	end
	for _, wild in MapPage.Wild do
		local position: Vector3 = wild[3]
		if Players.LocalPlayer:GetAttribute("PassRuneCompass") and Land.seaAt(position) == shownSea then
			local x, y = place(position)
			dot(chart, Color.Shard, 9).Position = UDim2.fromOffset(x, y)
		end
	end
	local me = dot(chart, Color.Text, 10)
	Window.every(function()
		local root = Motion.root()
		me.Visible = root ~= nil and Land.seaAt(root.Position) == shownSea
		if root then
			local x, y = place(root.Position)
			me.Position = UDim2.fromOffset(math.clamp(x, 6, side - 6), math.clamp(y, 6, side - 6))
		end
	end)

	local info = Style.box(body, UDim2.new(1, -side - 12, 1, 0), UDim2.fromOffset(side + 12, 0))
	info.Name = "Info"
	Style.stack(info, 6)
	for index, other in Islands.Seas do
		local open = data.Level >= other.Level
		Style.button(info, Text.name("Sea", other.Id), { Size = UDim2.new(1, 0, 0, 32), Tone = if index == shownSea then "Main" else nil, TextSize = 13, Order = index, Off = not open and index ~= shownSea }, function()
			shownSea = index
			Window.refresh()
		end)
	end
	local legend = {
		{ Color.Text, "MapYou" }, { Color.Accent, "MapQuest" },
	}
	if Players.LocalPlayer:GetAttribute("PassRuneCompass") then
		table.insert(legend, { Color.Shard, "MapRune" } :: { any })
	end
	for index, entry in legend do
		local row = Style.box(info, UDim2.new(1, 0, 0, 18))
		row.LayoutOrder = 10 + index
		dot(row, entry[1] :: any, 8).Position = UDim2.fromOffset(9, 9)
		Style.text(row, Text.ui(entry[2] :: any), 13, { TextColor3 = Color.Dim, Position = UDim2.fromOffset(22, 0) })
	end
	if sea.Level > 1 then
		Style.note(info, Text.ui("SeaNeeds", { level = sea.Level }), 13, { LayoutOrder = 20 })
	end
end

-- A fresh look each time the menu opens.
Window.Closed:Connect(function()
	shownSea = 0
end)

return MapPage
