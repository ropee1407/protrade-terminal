--!strict
-- The building blocks of menu pages: list rows, chips, headings and icon tiles.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Link = require(script.Parent.Link)
local Runes = require(ReplicatedStorage.Configs.RuneConfig)
local Sounds = require(script.Parent.Sounds)
local Style = require(script.Parent.Style)
local Text = require(ReplicatedStorage.Shared.Text)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)

export type Action = { Text: string, Tone: string?, Off: boolean?, Width: number?, Click: () -> () }
export type Row = {
	Glyph: string?,
	Color: Color3?,
	Title: string,
	TitleColor: Color3?,
	-- Small text to the right of the title
	Tag: string?,
	TagColor: Color3?,
	Note: string?,
	Actions: { Action }?,
	Lit: boolean?,
}

local Rows = {}

local orders: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any

-- Children appear in the order they were made.
function Rows.order(parent: Instance): number
	orders[parent] = (orders[parent] or 0) + 1
	return orders[parent]
end

-- The picture for a thing: a rune's own glyph, or its class icon.
function Rows.picture(class: string, id: string): (string, Color3)
	if class == "Rune" then
		local rune = Runes.Runes[id]
		return id, if rune then Style.visible(rune.Color) else Style.Color.Dim
	end
	local item = ((Weapons :: any)[class] or {})[id]
	return class, if item then Style.visible(item.Color) else Style.Color.Dim
end

function Rows.tile(parent: Instance, glyph: string, color: Color3, size: number, position: UDim2?): Frame
	local tile = Style.make("Frame", { Name = "Tile", BackgroundColor3 = Color3.fromRGB(10, 14, 22), Size = UDim2.fromOffset(size, size), Position = position or UDim2.new(), Parent = parent })
	Style.round(tile, 7)
	Style.edge(tile, color, 1, 0.55)
	Style.glyph(tile, glyph, color, size * 0.66, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	return tile
end

function Rows.heading(parent: Instance, text: string, extra: string?): TextLabel
	local label = Style.text(parent, text, 15, { Name = "Heading", Font = Style.Bold, TextColor3 = Style.Color.Accent, LayoutOrder = Rows.order(parent), Size = UDim2.new(1, -8, 0, 24) })
	if extra then
		Style.text(label, extra, 13, { TextColor3 = Style.Color.Dim, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.fromScale(1, 1) })
	end
	return label
end

function Rows.note(parent: Instance, text: string, color: Color3?): TextLabel
	return Style.note(parent, text, 14, { LayoutOrder = Rows.order(parent), Size = UDim2.new(1, -8, 0, 0), TextColor3 = color or Style.Color.Dim })
end

-- A scrolling column that fills its parent.
function Rows.column(parent: Instance, name: string, gap: number?): ScrollingFrame
	local scroll = Style.scroll(parent, UDim2.fromScale(1, 1))
	scroll.Name = name
	Style.stack(scroll, gap or 6)
	-- Room for the outline of a lit row.
	Style.pad(scroll, 2, 2)
	return scroll
end

function Rows.row(parent: Instance, row: Row): Frame
	local frame = Style.make("Frame", {
		Name = "Row", BackgroundColor3 = if row.Lit then Style.Color.Lifted else Style.Color.Raised, Size = UDim2.new(1, -8, 0, 54),
		AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = Rows.order(parent), Parent = parent,
	})
	Style.round(frame, 8)
	if row.Lit then
		Style.edge(frame, Style.Color.Accent, 1, 0.3)
	end
	local left = 12
	if row.Glyph then
		Rows.tile(frame, row.Glyph, row.Color or Style.Color.Text, 40, UDim2.fromOffset(7, 7))
		left = 57
	end
	local right = 8
	local actions = row.Actions or {}
	for index = #actions, 1, -1 do
		local action = actions[index]
		local width = action.Width or 88
		Style.button(frame, action.Text, {
			Size = UDim2.fromOffset(width, 34), Position = UDim2.new(1, -right, 0, 10), Anchor = Vector2.new(1, 0), Tone = action.Tone, TextSize = 14, Off = action.Off,
		}, function()
			Sounds.ui("Click")
			action.Click()
		end)
		right += width + 6
	end
	local words = Style.box(frame, UDim2.new(1, -left - right - 4, 0, 0), UDim2.fromOffset(left, 0))
	words.Name = "Words"
	words.AutomaticSize = Enum.AutomaticSize.Y
	Style.make("UIPadding", { PaddingTop = UDim.new(0, if row.Note then 7 else 16), PaddingBottom = UDim.new(0, 7), Parent = words })
	Style.stack(words, 1)
	local head = Style.box(words, UDim2.new(1, 0, 0, 20))
	head.Name = "Head"
	head.LayoutOrder = 1
	Style.stack(head, 8, true)
	local title = Style.text(head, row.Title, 15, { Font = Style.Bold, LayoutOrder = 1, Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X })
	title.TextColor3 = row.TitleColor or Style.Color.Text
	if row.Tag then
		Style.text(head, row.Tag, 13, { LayoutOrder = 2, Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, TextColor3 = row.TagColor or Style.Color.Dim })
	end
	if row.Note then
		Style.note(words, row.Note, 13, { LayoutOrder = 2 })
	end
	return frame
end

-- A row of small choice buttons; returns nothing, calls `pick` with the id.
function Rows.tabs(parent: Instance, ids: { string }, chosen: string, label: (id: string) -> string, pick: (id: string) -> ())
	local bar = Style.box(parent, UDim2.new(1, -8, 0, 32))
	bar.Name = "Tabs"
	bar.LayoutOrder = Rows.order(parent)
	Style.stack(bar, 6, true)
	for index, id in ids do
		local width = math.clamp(560 / #ids, 70, 128)
		Style.button(bar, label(id), { Size = UDim2.fromOffset(width, 30), Tone = if id == chosen then "Main" else "Quiet", TextSize = 13, Order = index }, function()
			Sounds.ui("Click")
			pick(id)
		end)
	end
end

function Rows.price(gold: number): string
	return Text.ui("GoldAmount", { amount = Text.short(gold) })
end

-- "+8% Health, +4% Speed" for a bonus table.
function Rows.bonus(bonus: { [string]: any }): string
	local words: { string } = {}
	local keys: { string } = {}
	for key in bonus do
		table.insert(keys, key)
	end
	table.sort(keys)
	for _, key in keys do
		local value = bonus[key]
		if key == "Jumps" then
			table.insert(words, "+" .. value .. " " .. Text.name("Bonus", key))
		elseif type(value) == "number" then
			table.insert(words, "+" .. math.floor(value * 100 + 0.5) .. "% " .. Text.name("Bonus", key))
		else
			table.insert(words, Text.name("Bonus", key))
		end
	end
	return table.concat(words, "  ")
end

-- What a rune is worth knowing before buying it.
function Rows.runeTag(id: string): (string, Color3)
	local rune = Runes.Runes[id]
	return Text.name("Rarity", rune.Rarity) .. " · " .. Text.name("Type", rune.Type), (Runes.RarityColor :: any)[rune.Rarity]
end

-- Runs a request and redraws nothing: the save update that follows does that.
function Rows.ask(action: string, ...: any): () -> ()
	local args = table.pack(...)
	return function()
		Link.ask(action, table.unpack(args, 1, args.n))
	end
end

return Rows
