--!strict
-- Trading stored runes. Nothing moves until both players confirm the same offer,
-- and any change clears both confirmations.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Check = require(Server.Check)
local Fighters = require(Server.Combat.Fighters)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Runes = require(script.Parent.Runes)

type Trade = { A: Player, B: Player, Offers: { [Player]: { string } }, Ready: { [Player]: boolean }, ChangedAt: number }

local Trades = {}

local open: { [Player]: Trade } = {}
local requests: { [Player]: { From: Player, Until: number } } = {}

-- Confirm unlocks this long after the last change, so nobody is rushed by a swap.
local SETTLE = 3

local function value(offer: { string }): number
	local total = 0
	for _, id in offer do
		total += RuneConfig.Runes[id].Price
	end
	return total
end

function Trades.fair(a: { string }, b: { string }): boolean
	local x, y = value(a), value(b)
	if x == 0 or y == 0 then
		return false
	end
	return math.abs(x - y) <= math.max(x, y) * Game.TradeValueRatio
end

local function show(trade: Trade)
	for _, player in { trade.A, trade.B } do
		local other = if player == trade.A then trade.B else trade.A
		Net.send(player, "Trade", {
			With = other.DisplayName, Mine = trade.Offers[player], Theirs = trade.Offers[other],
			MineReady = trade.Ready[player] == true, TheirsReady = trade.Ready[other] == true,
			Fair = Trades.fair(trade.Offers[player], trade.Offers[other]),
		})
	end
end

local function close(trade: Trade, key: string?)
	for _, player in { trade.A, trade.B } do
		if open[player] == trade then
			open[player] = nil
			if player.Parent then
				Net.send(player, "Trade", nil)
				if key then
					Net.notice(player, key)
				end
			end
		end
	end
end

local function canTrade(player: Player): boolean
	local profile = Profiles.get(player)
	local fighter = Fighters.of(player)
	return profile ~= nil and profile.Level >= Game.TradeMinLevel and open[player] == nil
		and fighter ~= nil and (fighter.TagUntil or 0) < os.clock()
end

-- Checks everything again, then swaps in one go without yielding.
local function swap(trade: Trade): boolean
	local a, b = Profiles.get(trade.A), Profiles.get(trade.B)
	if not a or not b then
		return false
	end
	local mine, theirs = trade.Offers[trade.A], trade.Offers[trade.B]
	if not Trades.fair(mine, theirs) then
		return false
	end
	for profile, offer in { [a] = mine, [b] = theirs } do
		for _, id in offer do
			if (profile.RuneBag[id] or 0) < 1 then
				return false
			end
		end
	end
	for _, side in { { a, trade.A, mine, theirs }, { b, trade.B, theirs, mine } } :: { { any } } do
		local profile, player, out, into = side[1], side[2], side[3], side[4]
		if Runes.stored(profile) - #out + #into > Runes.capacity(player) then
			return false
		end
		for _, id in into do
			local kept = (profile.RuneBag[id] or 0) - (if table.find(out, id) then 1 else 0)
			if kept >= Game.RuneCopies then
				return false
			end
		end
	end
	for _, id in mine do
		Runes.take(trade.A, id)
	end
	for _, id in theirs do
		Runes.take(trade.B, id)
	end
	for _, id in theirs do
		assert(Runes.store(trade.A, id))
	end
	for _, id in mine do
		assert(Runes.store(trade.B, id))
	end
	-- Save both at once to keep the two records in step.
	Profiles.save(trade.A)
	Profiles.save(trade.B)
	return true
end

function Trades.init()
	Net.handle("TradeAsk", function(player: Player, other: any)
		local target = Check.player(other)
		if not target or target == player then
			return false, "Error"
		elseif not canTrade(player) or not canTrade(target) then
			return false, "CannotTrade", { level = Game.TradeMinLevel }
		end
		requests[target] = { From = player, Until = os.clock() + 30 }
		Net.send(target, "World", "TradeInvite", player.DisplayName)
		return true, "InviteSent"
	end, 0.5, 3)

	Net.handle("TradeAccept", function(player: Player)
		local request = requests[player]
		requests[player] = nil
		if not request or request.Until < os.clock() or not request.From.Parent or not canTrade(player) or not canTrade(request.From) then
			return false, "Error"
		end
		local trade: Trade = { A = request.From, B = player, Offers = { [request.From] = {}, [player] = {} }, Ready = {}, ChangedAt = os.clock() }
		open[request.From] = trade
		open[player] = trade
		show(trade)
		return true
	end)

	Net.handle("TradeOffer", function(player: Player, id: any)
		local trade = open[player]
		local profile = Profiles.get(player)
		if not trade or not profile or type(id) ~= "string" or not RuneConfig.Runes[id] then
			return false, "Error"
		end
		local offer = trade.Offers[player]
		local index = table.find(offer, id)
		if index then
			table.remove(offer, index)
		elseif #offer >= Game.TradeSlots or (profile.RuneBag[id] or 0) < 1 then
			return false, "Error"
		else
			table.insert(offer, id)
		end
		trade.Ready = {}
		trade.ChangedAt = os.clock()
		show(trade)
		return true
	end, 6, 10)

	Net.handle("TradeConfirm", function(player: Player)
		local trade = open[player]
		if not trade then
			return false, "Error"
		elseif not Trades.fair(trade.Offers[trade.A], trade.Offers[trade.B]) then
			return false, "TradeUnfair"
		elseif os.clock() - trade.ChangedAt < SETTLE then
			return false, "TradeWait"
		end
		trade.Ready[player] = true
		if trade.Ready[trade.A] and trade.Ready[trade.B] then
			close(trade, if swap(trade) then "TradeDone" else "TradeFailed")
		else
			show(trade)
		end
		return true
	end)

	Net.handle("TradeCancel", function(player: Player)
		local trade = open[player]
		if trade then
			close(trade, "TradeCancelled")
		end
		return true
	end)

	Players.PlayerRemoving:Connect(function(player)
		requests[player] = nil
		local trade = open[player]
		if trade then
			close(trade, "TradeCancelled")
		end
	end)
end

return Trades
