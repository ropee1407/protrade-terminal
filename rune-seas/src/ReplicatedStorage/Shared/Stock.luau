--!strict
-- What the Rune Dealer sells right now. Built from the UTC clock alone, so every
-- server (and the client countdown) agrees without talking to each other.
local Configs = script.Parent.Parent.Configs
local Runes = require(Configs.RuneConfig)
local Shop = require(Configs.ShopConfig)
local Rng = require(script.Parent.Rng)

local Stock = {}

function Stock.window(now: number): number
	return now // Shop.Dealer.RestockSeconds
end

function Stock.secondsLeft(now: number): number
	return Shop.Dealer.RestockSeconds - now % Shop.Dealer.RestockSeconds
end

function Stock.at(now: number): { string }
	local rng = Rng.new(Stock.window(now) * 7919 + 17)
	local shelf: { string } = {}
	local missing: { string } = {}
	for _, id in Runes.Order do
		local rarity = Runes.Runes[id].Rarity
		if rng:Next() < (Shop.Dealer.Chance :: any)[rarity] then
			table.insert(shelf, id)
		elseif rarity == "Common" or rarity == "Uncommon" then
			table.insert(missing, id)
		end
	end
	while #shelf < Shop.Dealer.MinStock and #missing > 0 do
		table.insert(shelf, 1, table.remove(missing, rng:Int(1, #missing)) :: string)
	end
	return shelf
end

-- Picks a rune with the given rarity odds.
function Stock.roll(odds: { [string]: number }, roll: number, pick: number): string
	local total = 0
	local rarity = "Common"
	for _, name in Runes.Rarities do
		total += odds[name]
		if roll < total then
			rarity = name
			break
		end
	end
	local pool: { string } = {}
	for _, id in Runes.Order do
		if Runes.Runes[id].Rarity == rarity then
			table.insert(pool, id)
		end
	end
	return pool[math.clamp(math.floor(pick * #pool) + 1, 1, #pool)]
end

return Stock
