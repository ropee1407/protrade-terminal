--!strict
-- Everything bought with Gold or Shards that is not a weapon.
return table.freeze({
	Dealer = {
		-- The shelf changes on the same UTC clock on every server.
		RestockSeconds = 4 * 3600,
		-- Chance for each rarity to be on the shelf.
		Chance = { Common = 0.75, Uncommon = 0.45, Rare = 0.24, Legendary = 0.1, Mythical = 0.035 },
		MinStock = 3,
	},
	Gacha = {
		-- Paid with Gold only. Gold is never sold for Robux.
		PriceBase = 25000,
		PricePerLevel = 150,
		MinLevel = 50,
		CooldownSeconds = 2 * 3600,
		Odds = { Common = 0.46, Uncommon = 0.3, Rare = 0.16, Legendary = 0.065, Mythical = 0.015 },
	},
	WildRune = {
		-- One rune drops on a random island of each sea.
		EverySeconds = 3600,
		WeekendSeconds = 2700,
		DespawnSeconds = 1200,
		FirstSeconds = 600,
		PickReach = 14,
		Odds = { Common = 0.5, Uncommon = 0.28, Rare = 0.15, Legendary = 0.055, Mythical = 0.015 },
	},
	Abilities = {
		-- Leap: extra jumps in mid-air. Step: long blink-dash. Aura: hits bite elementals.
		Leap = { Price = 10000, Level = 1, Npc = "Ability", Order = 1 },
		Aura = { Price = 25000, Level = 80, Npc = "Ability", Order = 2 },
		Step = { Price = 100000, Level = 90, Npc = "Ability", Order = 3 },
		Instinct = { Price = 750000, Level = 300, Npc = "Seer", Order = 4 },
	},
	Leap = { Jumps = 3, Energy = 6 },
	Dash = { Cooldown = 1.6, Distance = 26, Energy = 5 },
	Step = { Cooldown = 5, Distance = 90, Energy = 18 },
	Aura = {
		-- Experience needed for stages 0-5, damage share per stage.
		Stages = { 0, 4000, 14000, 34000, 70000, 130000 },
		Damage = { 0.08, 0.14, 0.2, 0.26, 0.32, 0.4 },
	},
	Instinct = {
		Stages = { 0, 1000, 3000, 7000, 15000 },
		Dodges = { 2, 3, 5, 7, 10 },
		RechargeSeconds = 9,
		Range = 260,
		Drain = 0,
	},
	StatReset = { Shards = 2500 },
	-- NPC stock
	Styles = { GlimaMaster = "Glima", FrostMaster = "FrostPalm", StormMaster = "StormFist", WolfMaster = "WolfClaw", EinherjarMaster = "EinherjarArt" },
	InteractReach = 24,
})
