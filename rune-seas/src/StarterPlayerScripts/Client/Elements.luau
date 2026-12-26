--!strict
-- The colour and character of each element, shared by effects, raids and markers.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Runes = require(ReplicatedStorage.Configs.RuneConfig)

export type Element = { Color: Color3, Accent: Color3 }

local rgb = Color3.fromRGB
local OTHERS: { [string]: Element } = {
	steel = { Color = rgb(205, 215, 230), Accent = rgb(255, 255, 255) },
	[""] = { Color = rgb(225, 225, 230), Accent = rgb(255, 255, 255) },
}

local Elements = {}

function Elements.of(name: string): Element
	local known = OTHERS[name]
	if known then
		return known
	end
	-- The strongest rune of an element sets its colour.
	for index = #Runes.Order, 1, -1 do
		local rune = Runes.Runes[Runes.Order[index]]
		if rune.Element == name then
			OTHERS[name] = { Color = rune.Color, Accent = rune.Accent }
			return OTHERS[name]
		end
	end
	return OTHERS[""]
end

return Elements
