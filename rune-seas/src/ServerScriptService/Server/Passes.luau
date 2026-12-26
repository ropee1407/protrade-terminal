--!strict
-- Which game passes a player owns. Filled by Systems/Store.
local Passes = {}

local owned: { [Player]: { [string]: boolean } } = {}

function Passes.has(player: Player, pass: string): boolean
	local own = owned[player]
	return own ~= nil and own[pass] == true
end

function Passes.set(player: Player, pass: string)
	local own = owned[player]
	if not own then
		own = {}
		owned[player] = own
	end
	own[pass] = true
	player:SetAttribute("Pass" .. pass, true)
end

function Passes.clear(player: Player)
	owned[player] = nil
end

return Passes
