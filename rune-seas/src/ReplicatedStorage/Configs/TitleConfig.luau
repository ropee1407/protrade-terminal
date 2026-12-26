--!strict
-- Titles are words under a name. They never add power.
export type Title = { Counter: string?, Need: number, Level: number?, Boss: string?, Color: Color3 }

local TITLES: { [string]: Title } = {
	Newcomer = { Need = 0, Level = 1, Color = Color3.fromRGB(210, 210, 215) },
	Seafarer = { Counter = "Sailed", Need = 20000, Color = Color3.fromRGB(110, 180, 220) },
	WolfBane = { Counter = "Kills", Need = 500, Color = Color3.fromRGB(170, 175, 190) },
	Reaper = { Counter = "Kills", Need = 10000, Color = Color3.fromRGB(110, 210, 190) },
	RuneSeeker = { Counter = "RunesFound", Need = 5, Color = Color3.fromRGB(240, 200, 90) },
	RuneKeeper = { Counter = "RunesFound", Need = 50, Color = Color3.fromRGB(235, 90, 110) },
	Duelist = { Counter = "PlayerKills", Need = 10, Color = Color3.fromRGB(230, 110, 90) },
	Warlord = { Counter = "PlayerKills", Need = 250, Color = Color3.fromRGB(200, 60, 60) },
	RaidBrother = { Counter = "Raids", Need = 1, Color = Color3.fromRGB(150, 130, 230) },
	Shardlord = { Counter = "Raids", Need = 50, Color = Color3.fromRGB(180, 120, 255) },
	Hunter = { Counter = "Wanted", Need = 10, Color = Color3.fromRGB(230, 160, 70) },
	KrakenBreaker = { Boss = "Hafgufa", Need = 1, Color = Color3.fromRGB(90, 130, 190) },
	Tidebreaker = { Boss = "DeepJarl", Need = 1, Color = Color3.fromRGB(90, 190, 200) },
	Mistwalker = { Boss = "MistGatekeeper", Need = 1, Color = Color3.fromRGB(165, 180, 205) },
	Dawnbringer = { Boss = "MuspelFlamebearer", Need = 1, Color = Color3.fromRGB(255, 170, 70) },
	Neverdie = { Need = 0, Level = 2500, Color = Color3.fromRGB(255, 230, 140) },
}

return table.freeze({
	Titles = TITLES,
	Order = {
		"Newcomer", "Seafarer", "WolfBane", "Reaper", "RuneSeeker", "RuneKeeper", "Duelist", "Warlord",
		"RaidBrother", "Shardlord", "Hunter", "KrakenBreaker", "Tidebreaker", "Mistwalker", "Dawnbringer", "Neverdie",
	},
})
