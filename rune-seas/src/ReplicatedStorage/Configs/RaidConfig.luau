--!strict
-- Raids: buy a rune chip, clear five waves with up to four players, earn Shards,
-- spend them on awakened moves of the rune you carry.
return table.freeze({
	MinLevel = 700,
	ChipGold = 100000,
	ChipCooldown = 2 * 3600,
	-- A stored rune can pay for a chip instead.
	SwapRarities = { Common = true, Uncommon = true, Rare = true, Legendary = true, Mythical = true },
	Players = 4,
	Seconds = 900,
	Slots = 4,
	-- Arena slots float far above the Jotun Sea.
	Arena = { X = 17500, Y = 1500, Z = 4000, Gap = 900, Radius = 95 },
	JoinReach = 40,
	JoinSeconds = 12,
	Shards = 1000,
	ShardsPerWave = 60,
	-- Monster level = average player level * LevelScale + wave * WaveLevels.
	LevelScale = 0.85,
	WaveLevels = 25,
	Waves = {
		{ { Body = "Raider", Count = 5 } },
		{ { Body = "Raider", Count = 5 }, { Body = "Beast", Count = 3 } },
		{ { Body = "Wraith", Count = 4 }, { Body = "Beast", Count = 4 } },
		{ { Body = "Golem", Count = 3 }, { Body = "Raider", Count = 5 } },
		{ { Body = "Golem", Count = 2 }, { Body = "Giant", Count = 1, Boss = true } },
	},
	-- Health of raid monsters per extra player.
	PlayerHealth = 0.7,
})
