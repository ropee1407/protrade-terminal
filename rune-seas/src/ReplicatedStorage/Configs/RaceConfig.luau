--!strict
-- Six bloodlines. Rank 1 is free, 2 and 3 come from the Race Elder, 4 from the Norn Altar.
--   Passive  shares per rank (index = rank)
--   Active   the T skill, from rank 3
--   Awaken   the Y transformation, rank 4
export type Race = {
	Id: string?,
	Weight: number,
	Color: Color3,
	Passive: { { [string]: any } },
	Active: { [string]: any },
	-- Material that unlocks the bloodline when it is not in the roll.
	Unlock: { Material: string, Gold: number }?,
}

local RACES: { [string]: Race } = {
	Midgarder = {
		Weight = 40, Color = Color3.fromRGB(225, 190, 150),
		Passive = { { Health = 0.04 }, { Health = 0.08, Power = 0.03 }, { Health = 0.12, Power = 0.06 }, { Health = 0.15, Power = 0.08 } },
		Active = { Duration = 8, Power = 0.25, Shield = 0.1, Cooldown = 40 },
	},
	Wolfborn = {
		Weight = 25, Color = Color3.fromRGB(130, 135, 150),
		Passive = { { Speed = 0.08 }, { Speed = 0.14, DashCooldown = 0.2 }, { Speed = 0.2, DashCooldown = 0.35 }, { Speed = 0.25, DashCooldown = 0.45 } },
		Active = { Duration = 8, Speed = 0.7, Power = 0.1, Cooldown = 35 },
	},
	Seaborn = {
		Weight = 20, Color = Color3.fromRGB(90, 170, 190),
		Passive = { { Swim = true, Guard = 0.03 }, { Swim = true, Guard = 0.06, SeaDamage = 0.15 }, { Swim = true, Guard = 0.1, SeaDamage = 0.25 }, { Swim = true, Guard = 0.12, SeaDamage = 0.35 } },
		Active = { Duration = 7, Guard = 0.45, Shield = 0.1, Cooldown = 40 },
	},
	Lightborn = {
		Weight = 15, Color = Color3.fromRGB(245, 235, 190),
		Passive = { { Jumps = 2 }, { Jumps = 3, Energy = 0.1 }, { Jumps = 4, Energy = 0.2, Regen = 0.4 }, { Jumps = 5, Energy = 0.3, Regen = 0.6 } },
		Active = { Duration = 4, Heal = 0.35, Shield = 0.1, Allies = 30, Cooldown = 45 },
	},
	Draugrkin = {
		Weight = 0, Color = Color3.fromRGB(110, 150, 130), Unlock = { Material = "GraveEmber", Gold = 1000000 },
		Passive = { { Lifesteal = 0.03 }, { Lifesteal = 0.05, Night = 0.1 }, { Lifesteal = 0.07, Night = 0.15 }, { Lifesteal = 0.09, Night = 0.2 } },
		Active = { Duration = 8, Lifesteal = 0.2, Speed = 0.3, Cooldown = 40 },
	},
	Dwarfforged = {
		Weight = 0, Color = Color3.fromRGB(200, 130, 80), Unlock = { Material = "DwarfCore", Gold = 2500000 },
		Passive = { { Guard = 0.06 }, { Guard = 0.09, Energy = 0.15 }, { Guard = 0.12, Energy = 0.25 }, { Guard = 0.15, Energy = 0.35 } },
		Active = { Duration = 6, Power = 0.2, Guard = 0.25, Energy = 0.5, Cooldown = 40 },
	},
}
for id, race in RACES do
	race.Id = id
end

return table.freeze({
	Races = RACES,
	Order = { "Midgarder", "Wolfborn", "Seaborn", "Lightborn", "Draugrkin", "Dwarfforged" },
	-- What each rank asks for. Kills are monsters at or above Level.
	Ranks = {
		[2] = { Level = 850, Gold = 500000, Kills = 50, KillLevel = 700 },
		[3] = { Level = 1100, Gold = 2000000, Bosses = { "Rimelord", "IronMatriarch" } },
		[4] = { Level = 1700, Shards = 8000, Material = "MuspelAsh", MaterialCount = 3 },
	},
	RerollShards = 3000,
	Awaken = { Duration = 45, Power = 0.3, Guard = 0.2, Speed = 0.3, Regen = 1.5, KillsToFill = 25 },
	-- Night bonus counts between these clock hours.
	NightFrom = 18,
	NightTo = 6,
})
