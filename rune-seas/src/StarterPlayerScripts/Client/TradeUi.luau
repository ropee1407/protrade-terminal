--!strict
-- The trade table, and the small cards that ask "will you join / trade / raid?".
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Configs.GameConfig)
local Link = require(script.Parent.Link)
local Rows = require(script.Parent.Rows)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Sounds = require(script.Parent.Sounds)
local Style = require(script.Parent.Style)
local Text = require(ReplicatedStorage.Shared.Text)
local Window = require(script.Parent.Window)

local Color = Style.Color
local ui = Text.ui

local TradeUi = {}

type Deal = { With: string, Mine: { string }, Theirs: { string }, MineReady: boolean, TheirsReady: boolean, Fair: boolean }
local deal: Deal? = nil

local function total(ids: { string }): number
	local sum = 0
	for _, id in ids do
		sum += RuneConfig.Runes[id].Price
	end
	return sum
end

local function side(parent: Frame, title: string, ids: { string }, ready: boolean, x: number, mine: boolean)
	local box = Style.make("Frame", { Name = if mine then "Mine" else "Theirs", BackgroundColor3 = Color.Raised, Size = UDim2.new(0.5, -6, 0, 156), Position = UDim2.new(x, if x > 0 then 6 else 0, 0, 0), Parent = parent })
	Style.round(box, 9)
	Style.edge(box, if ready then Color.Good else Color.Line, if ready then 2 else 1)
	Style.text(box, title, 15, { Font = Style.Bold, Position = UDim2.fromOffset(12, 7), Size = UDim2.new(1, -110, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd })
	Style.text(box, if ready then ui("Ready") else ui("NotReady"), 13, { TextColor3 = if ready then Color.Good else Color.Dim, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -12, 0, 7), AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(96, 20) })
	for slot = 1, Game.TradeSlots do
		local id = ids[slot]
		local tile = Style.make("TextButton", { Name = "Offer" .. slot, Text = "", BackgroundColor3 = Color.Panel, Size = UDim2.new(0.25, -9, 0, 88), Position = UDim2.new((slot - 1) * 0.25, 7, 0, 34), Parent = box }) :: TextButton
		Style.round(tile, 7)
		if id then
			local rune = RuneConfig.Runes[id]
			Style.edge(tile, (RuneConfig.RarityColor :: any)[rune.Rarity], 1.5)
			Style.glyph(tile, id, rune.Color, 40, UDim2.new(0.5, 0, 0, 12), Vector2.new(0.5, 0))
			Style.text(tile, (string.gsub(Text.name("Rune", id), "^Rune of ", "")), 11, { TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 0, 1, -24), Size = UDim2.new(1, 0, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd })
			if mine then
				tile.Activated:Connect(function()
					Link.ask("TradeOffer", id)
				end)
			end
		end
	end
	Style.text(box, ui("TradeValue", { amount = Text.number(total(ids)) }), 13, { TextColor3 = Color.Dim, Position = UDim2.new(0, 12, 1, -28), Size = UDim2.new(1, -24, 0, 20) })
end

local function build(body: Frame)
	local now = deal
	local data = Link.Data
	if not now or not data then
		return
	end
	side(body, ui("TradeYou"), now.Mine, now.MineReady, 0, true)
	side(body, now.With, now.Theirs, now.TheirsReady, 0.5, false)
	Style.text(body, if now.Fair then ui("TradeHint") else ui("TradeUnfair"), 13, { TextColor3 = if now.Fair then Color.Dim else Color.Accent, Position = UDim2.fromOffset(2, 162) })
	local list = Rows.column(Style.box(body, UDim2.new(1, 0, 1, -234), UDim2.fromOffset(0, 186)), "Bag", 5)
	local any = false
	for _, id in RuneConfig.Order do
		if (data.RuneBag[id] or 0) > 0 and not table.find(now.Mine, id) then
			any = true
			local tag, tint = Rows.runeTag(id)
			Rows.row(list, { Glyph = id, Color = RuneConfig.Runes[id].Color, Title = Text.name("Rune", id), Tag = tag, TagColor = tint, Actions = { { Text = ui("Offer"), Off = #now.Mine >= Game.TradeSlots, Click = Rows.ask("TradeOffer", id) } } })
		end
	end
	if not any then
		Rows.note(list, ui("BagEmpty"))
	end
	Style.button(body, ui("Cancel"), { Size = UDim2.new(0.5, -6, 0, 38), Position = UDim2.fromScale(0, 1), Anchor = Vector2.new(0, 1) }, Rows.ask("TradeCancel"))
	Style.button(body, if now.MineReady then ui("Waiting") else ui("Confirm"), { Size = UDim2.new(0.5, -6, 0, 38), Position = UDim2.fromScale(1, 1), Anchor = Vector2.new(1, 1), Tone = if now.Fair and not now.MineReady then "Main" else nil, Off = not now.Fair or now.MineReady }, Rows.ask("TradeConfirm"))
end

-- Invitations ----------------------------------------------------------------------------------

local cards: Frame

function TradeUi.invite(line: string, seconds: number, accept: () -> ())
	Style.clear(cards)
	Sounds.ui("Good")
	local card = Style.panel(cards, UDim2.fromOffset(330, 0))
	card.Name = "Invite"
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundTransparency = 0.04
	Style.pad(card, 14, 11)
	Style.stack(card, 9)
	Style.note(card, line, 15, { TextColor3 = Color.Text, LayoutOrder = 1 })
	local row = Style.box(card, UDim2.new(1, 0, 0, 34))
	row.LayoutOrder = 2
	Style.button(row, ui("Decline"), { Size = UDim2.new(0.5, -4, 1, 0) }, function()
		card:Destroy()
	end)
	Style.button(row, ui("Accept"), { Size = UDim2.new(0.5, -4, 1, 0), Position = UDim2.fromScale(1, 0), Anchor = Vector2.new(1, 0), Tone = "Main" }, function()
		card:Destroy()
		accept()
	end)
	task.delay(seconds, function()
		card:Destroy()
	end)
end

function TradeUi.start()
	local root = Style.screen("Cards", 30)
	cards = Style.box(root, UDim2.fromOffset(330, 120), UDim2.fromScale(0.5, 0.2), Vector2.new(0.5, 0))
	Link.on("Trade", function(next: Deal?)
		local before = deal
		deal = next
		if next then
			Window.open({
				Id = "Trade", Width = 640, Height = 480, Build = build, Watch = { RuneBag = true },
				Title = function()
					return ui("TradeTitle", { name = if deal then deal.With else "" })
				end,
				OnClose = function()
					-- Closing the window calls the trade off.
					if deal then
						deal = nil
						Link.ask("TradeCancel")
					end
				end,
			})
		elseif before and Window.Page and Window.Page.Id == "Trade" then
			Window.close()
		end
	end)
	Link.on("World", function(kind: string, a: any, b: any, c: any, d: any)
		if kind == "RaidInvite" then
			TradeUi.invite(ui("AskRaid", { name = b, rune = Text.name("Rune", c) }), d, Rows.ask("JoinRaid", a))
		elseif kind == "CrewInvite" then
			TradeUi.invite(ui("AskCrew", { name = b, crew = a }), 30, Rows.ask("CrewAccept"))
		elseif kind == "TradeInvite" then
			TradeUi.invite(ui("AskTrade", { name = a }), 20, Rows.ask("TradeAccept"))
		end
	end)
end

return TradeUi
