--!strict
-- Every remote in the game. The server creates them; the client only looks them up.
return table.freeze({
	-- Server to client unless noted.
	Events = {
		"Act", -- client to server: use a weapon slot
		"State", -- profile keys that changed
		"Fx", -- something visible happened
		"Hits", -- damage numbers
		"Mobs", -- monsters entering, leaving, dying
		"Motion", -- push, dash or teleport the local character
		"Notice", -- a line of text
		"World", -- wild runes, wanted, sea events, raids
		"Trade", -- trade window
	},
	Unreliable = { "MobSync" },
	Functions = { "Call" }, -- client to server: every request with an answer
})
