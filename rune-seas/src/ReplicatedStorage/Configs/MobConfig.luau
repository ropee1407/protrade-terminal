--!strict
-- Every monster. Health, damage, XP and gold come from Level through Shared/Formula.
--   Body    shape built by Shared/Figures: Raider, Beast, Golem, Wraith, Flyer, Serpent, Giant, Kraken, Ship
local Types = require(script.Parent.Parent.Shared.Types)

type Mob = Types.Mob
type Move = Types.Move

local rgb = Color3.fromRGB

local function skill(kind: string, cooldown: number, damage: number, extra: { [string]: any }): Move
	local result: any = { Kind = kind, Cooldown = cooldown, Damage = damage, Energy = 0, Mastery = 0 }
	for key, value in extra do
		result[key] = value
	end
	return result
end

local function drop(kind: string, id: string, chance: number)
	return { Kind = kind, Id = id, Chance = chance }
end

local MOBS: { [string]: Mob } = {
	StrayRaider = { Level = 1, Body = "Raider", Scale = 1, Color = rgb(130, 90, 60), Accent = rgb(90, 95, 105), Weapon = "Seax" },
	ShoreWolf = { Level = 8, Body = "Beast", Scale = 0.9, Color = rgb(120, 118, 115), Accent = rgb(75, 72, 70), Speed = 22 },
	ThornBoar = { Level = 15, Body = "Beast", Scale = 1.1, Color = rgb(105, 75, 55), Accent = rgb(225, 215, 190), Speed = 21 },
	WoodTroll = { Level = 30, Body = "Giant", Scale = 0.75, Color = rgb(95, 125, 75), Accent = rgb(80, 60, 40) },
	HarborRaider = { Level = 50, Body = "Raider", Scale = 1, Color = rgb(150, 55, 45), Accent = rgb(170, 170, 175), Weapon = "Sword" },
	AxeReaver = { Level = 70, Body = "Raider", Scale = 1.1, Color = rgb(70, 75, 95), Accent = rgb(190, 150, 70), Weapon = "Axe" },
	FrostDraugr = { Level = 90, Body = "Raider", Scale = 1.05, Color = rgb(110, 145, 165), Accent = rgb(70, 85, 100), Weapon = "Sword", Element = "ice", Undead = true },
	SnowStalker = { Level = 115, Body = "Beast", Scale = 1.15, Color = rgb(235, 240, 248), Accent = rgb(150, 165, 185), Speed = 24 },
	CinderDwarf = { Level = 150, Body = "Raider", Scale = 0.8, Color = rgb(160, 80, 40), Accent = rgb(90, 80, 75), Weapon = "Hammer", Element = "fire" },
	MagmaGolem = { Level = 195, Body = "Golem", Scale = 1.1, Color = rgb(70, 60, 60), Accent = rgb(255, 120, 40), Element = "fire", Speed = 14 },
	BarrowDraugr = { Level = 250, Body = "Raider", Scale = 1.1, Color = rgb(95, 110, 90), Accent = rgb(120, 105, 65), Weapon = "Axe", Undead = true },
	FenWitch = { Level = 300, Body = "Wraith", Scale = 1, Color = rgb(75, 95, 70), Accent = rgb(150, 220, 110), Element = "venom", Ranged = 60 },
	BoughWarden = { Level = 350, Body = "Golem", Scale = 1, Color = rgb(110, 85, 55), Accent = rgb(130, 190, 90), Element = "nature" },
	Stormwing = { Level = 425, Body = "Flyer", Scale = 1.1, Color = rgb(110, 140, 185), Accent = rgb(250, 235, 150), Element = "lightning", Ranged = 65 },
	TideThrall = { Level = 500, Body = "Raider", Scale = 1.05, Color = rgb(60, 120, 130), Accent = rgb(170, 205, 200), Weapon = "Trident", Element = "water", Undead = true },
	DrownedKnight = { Level = 600, Body = "Raider", Scale = 1.2, Color = rgb(55, 80, 105), Accent = rgb(140, 160, 175), Weapon = "Greatsword", Element = "water", Undead = true },
	RimeMarauder = { Level = 700, Body = "Raider", Scale = 1.15, Color = rgb(200, 215, 230), Accent = rgb(80, 110, 150), Weapon = "Axe", Element = "ice" },
	JotunWhelp = { Level = 775, Body = "Giant", Scale = 1, Color = rgb(130, 170, 205), Accent = rgb(220, 235, 250), Element = "ice" },
	WolfKin = { Level = 850, Body = "Beast", Scale = 1.35, Color = rgb(75, 80, 98), Accent = rgb(190, 60, 60), Speed = 26 },
	IronHuntress = { Level = 950, Body = "Raider", Scale = 1.1, Color = rgb(75, 90, 75), Accent = rgb(150, 155, 165), Weapon = "Bow", Element = "hunt", Ranged = 70 },
	PrismSentinel = { Level = 1050, Body = "Golem", Scale = 1.15, Color = rgb(195, 190, 225), Accent = rgb(255, 235, 160), Element = "prism" },
	BifrostShade = { Level = 1150, Body = "Wraith", Scale = 1.15, Color = rgb(95, 85, 135), Accent = rgb(180, 215, 255), Element = "prism", Ranged = 65 },
	MistWraith = { Level = 1250, Body = "Wraith", Scale = 1.2, Color = rgb(150, 162, 178), Accent = rgb(110, 225, 205), Element = "shadow", Ranged = 60 },
	HelHound = { Level = 1375, Body = "Beast", Scale = 1.5, Color = rgb(45, 48, 60), Accent = rgb(100, 230, 205), Element = "shadow", Speed = 27 },
	AshBerserker = { Level = 1500, Body = "Raider", Scale = 1.2, Color = rgb(85, 70, 68), Accent = rgb(255, 110, 50), Weapon = "Greatsword", Element = "fire" },
	SootGiant = { Level = 1625, Body = "Giant", Scale = 1.1, Color = rgb(62, 55, 58), Accent = rgb(255, 140, 60), Element = "fire" },
	ScaleCultist = { Level = 1750, Body = "Wraith", Scale = 1.1, Color = rgb(80, 60, 110), Accent = rgb(140, 210, 90), Element = "venom", Ranged = 65 },
	ReefSerpentkin = { Level = 1875, Body = "Serpent", Scale = 1.1, Color = rgb(70, 140, 100), Accent = rgb(220, 205, 130), Element = "venom" },
	FallenEinherjar = { Level = 2000, Body = "Raider", Scale = 1.2, Color = rgb(150, 145, 130), Accent = rgb(225, 190, 90), Weapon = "Spear", Element = "gold", Undead = true },
	MuspelVanguard = { Level = 2200, Body = "Giant", Scale = 1.15, Color = rgb(120, 45, 30), Accent = rgb(255, 180, 60), Element = "fire" },

	-- Bosses ------------------------------------------------------------------
	MossTroll = {
		Level = 45, Boss = true, Body = "Giant", Scale = 1.5, Color = rgb(80, 120, 70), Accent = rgb(120, 85, 50), Element = "nature",
		Moves = { skill("Nova", 8, 1.6, { Radius = 24, Delay = 0.9, Knock = 45 }), skill("Strike", 11, 1.5, { Radius = 16, Delay = 1.0, Range = 90 }) },
		Drops = { drop("Blade", "MossBlade", 0.12), drop("Accessory", "TrollCharm", 0.12) },
	},
	SkeggiCaptain = {
		Level = 85, Boss = true, Body = "Raider", Scale = 1.7, Color = rgb(150, 45, 40), Accent = rgb(230, 185, 80), Weapon = "Axe", Element = "steel",
		Moves = { skill("Dash", 7, 1.5, { Distance = 55, Time = 0.45, Radius = 11, Delay = 0.6 }), skill("Bolt", 9, 0.9, { Count = 5, Spread = 12, Speed = 90, Range = 110, Radius = 5, Delay = 0.6 }) },
		Drops = { drop("Accessory", "SkeggiHood", 0.12) },
	},
	HrimPale = {
		Level = 140, Boss = true, Body = "Raider", Scale = 1.9, Color = rgb(175, 210, 235), Accent = rgb(90, 125, 170), Weapon = "Greatsword", Element = "ice",
		Moves = { skill("Nova", 9, 1.5, { Radius = 26, Delay = 1.0, Freeze = 1.0 }), skill("Bolt", 7, 0.8, { Count = 5, Spread = 14, Speed = 95, Range = 130, Radius = 5, Slow = 0.4, Delay = 0.5 }) },
		Drops = { drop("Blade", "FrostBrand", 0.1) },
	},
	ForgeTyrant = {
		Level = 235, Boss = true, Body = "Golem", Scale = 2.0, Color = rgb(60, 52, 55), Accent = rgb(255, 130, 45), Element = "fire",
		Moves = { skill("Strike", 7, 1.1, { Count = 5, Interval = 0.25, Delay = 0.9, Radius = 13, Scatter = 26, Range = 110, Burn = 0.2 }), skill("Nova", 11, 1.7, { Radius = 30, Delay = 1.1, Burn = 0.3 }) },
		Drops = { drop("Blade", "ForgeMaul", 0.1), drop("Accessory", "EmberBelt", 0.1), drop("Material", "DwarfCore", 0.15) },
	},
	BarrowKing = {
		Level = 340, Boss = true, Body = "Raider", Scale = 2.0, Color = rgb(85, 100, 80), Accent = rgb(205, 175, 80), Weapon = "Scythe", Element = "shadow", Undead = true,
		Moves = { skill("Field", 10, 0.5, { Radius = 22, Duration = 4, Interval = 0.6, Range = 110, Slow = 0.5, Delay = 0.8 }), skill("Dash", 8, 1.6, { Distance = 60, Time = 0.45, Radius = 13, Delay = 0.6 }) },
		Drops = { drop("Blade", "GraveCleaver", 0.08), drop("Accessory", "BarrowCrown", 0.1), drop("Material", "GraveEmber", 0.15) },
	},
	ThunderHerald = {
		Level = 480, Boss = true, Body = "Flyer", Scale = 2.0, Color = rgb(85, 115, 175), Accent = rgb(255, 240, 150), Element = "lightning",
		Moves = { skill("Strike", 7, 1.0, { Count = 6, Interval = 0.2, Delay = 0.9, Radius = 13, Scatter = 28, Range = 130, Stun = 0.3 }), skill("Nova", 11, 1.6, { Radius = 28, Delay = 1.0, Stun = 0.6 }) },
		Drops = { drop("Ranged", "StormJavelins", 0.08), drop("Accessory", "StormFeather", 0.1) },
	},
	DeepJarl = {
		Level = 675, Boss = true, Body = "Raider", Scale = 2.2, Color = rgb(45, 95, 115), Accent = rgb(200, 225, 220), Weapon = "Trident", Element = "water", Undead = true,
		Moves = { skill("Bolt", 7, 1.4, { Speed = 75, Range = 150, Radius = 15, Pierce = true, Knock = 60, Delay = 0.8 }), skill("Strike", 9, 1.7, { Radius = 22, Delay = 1.0, Range = 120, Pull = 30 }), skill("Nova", 13, 1.8, { Radius = 32, Delay = 1.1, Knock = 70 }) },
		Drops = { drop("Blade", "TideTrident", 0.07), drop("Accessory", "PearlAmulet", 0.08) },
	},
	Rimelord = {
		Level = 840, Boss = true, Body = "Giant", Scale = 1.9, Color = rgb(150, 190, 225), Accent = rgb(235, 245, 255), Element = "ice",
		Moves = { skill("Strike", 8, 1.8, { Radius = 24, Delay = 1.0, Range = 120, Freeze = 1.0 }), skill("Bolt", 7, 0.9, { Count = 6, Spread = 12, Speed = 105, Range = 140, Radius = 6, Slow = 0.4, Delay = 0.6 }) },
		Drops = { drop("Ranged", "RimeBow", 0.07), drop("Accessory", "RimePauldron", 0.08) },
	},
	IronMatriarch = {
		Level = 1030, Boss = true, Body = "Beast", Scale = 3.0, Color = rgb(62, 66, 84), Accent = rgb(205, 60, 65), Element = "beast", Speed = 25,
		Moves = { skill("Dash", 6, 1.6, { Distance = 75, Time = 0.45, Radius = 14, Delay = 0.55 }), skill("Nova", 10, 1.6, { Radius = 32, Delay = 0.9, Stun = 1.0 }) },
		Drops = { drop("Blade", "IronFang", 0.07), drop("Accessory", "WolfPelt", 0.08) },
	},
	FallenWatchman = {
		Level = 1230, Boss = true, Body = "Raider", Scale = 2.3, Color = rgb(215, 205, 235), Accent = rgb(255, 225, 130), Weapon = "Sword", Element = "prism",
		Moves = { skill("Beam", 8, 0.7, { Range = 150, Width = 12, Ticks = 4, Interval = 0.18, Delay = 0.9 }), skill("Strike", 9, 1.1, { Count = 5, Interval = 0.22, Delay = 0.9, Radius = 16, Scatter = 26, Range = 140 }) },
		Drops = { drop("Blade", "PrismEdge", 0.06), drop("Accessory", "WatchmanEye", 0.08) },
	},
	MistGatekeeper = {
		Level = 1475, Boss = true, Body = "Wraith", Scale = 2.6, Color = rgb(120, 135, 160), Accent = rgb(110, 235, 210), Element = "shadow",
		Moves = { skill("Field", 9, 0.55, { Radius = 27, Duration = 4, Interval = 0.5, Range = 130, Pull = 18, Delay = 0.8 }), skill("Bolt", 6, 0.85, { Count = 7, Spread = 12, Speed = 100, Range = 150, Radius = 6, Delay = 0.5 }), skill("Nova", 13, 1.9, { Radius = 36, Delay = 1.1 }) },
		Drops = { drop("Blade", "MistReaper", 0.06), drop("Accessory", "MistShroud", 0.08) },
	},
	AshenWarlord = {
		Level = 1725, Boss = true, Body = "Raider", Scale = 2.4, Color = rgb(70, 58, 60), Accent = rgb(255, 120, 50), Weapon = "Greatsword", Element = "fire",
		Moves = { skill("Dash", 6, 1.6, { Distance = 75, Time = 0.45, Radius = 14, Delay = 0.55, Burn = 0.2 }), skill("Strike", 9, 1.1, { Count = 6, Interval = 0.2, Delay = 0.9, Radius = 15, Scatter = 30, Range = 140, Burn = 0.2 }) },
		Drops = { drop("Material", "MuspelAsh", 0.4) },
	},
	VenomOracle = {
		Level = 1975, Boss = true, Body = "Serpent", Scale = 2.4, Color = rgb(85, 65, 120), Accent = rgb(145, 220, 90), Element = "venom",
		Moves = { skill("Field", 8, 0.55, { Radius = 26, Duration = 5, Interval = 0.55, Range = 140, Slow = 0.4, Burn = 0.15, Delay = 0.8 }), skill("Bolt", 6, 0.9, { Count = 7, Spread = 12, Speed = 105, Range = 150, Radius = 6, Burn = 0.15, Delay = 0.5 }) },
		Drops = { drop("Blade", "VenomKris", 0.05), drop("Accessory", "SerpentCoil", 0.07) },
	},
	MuspelFlamebearer = {
		Level = 2400, Boss = true, Body = "Giant", Scale = 2.6, Color = rgb(110, 38, 26), Accent = rgb(255, 170, 50), Element = "fire",
		Moves = { skill("Strike", 8, 2.0, { Radius = 30, Delay = 1.1, Range = 150, Burn = 0.3 }), skill("Nova", 11, 1.0, { Radius = 42, Delay = 1.0, Ticks = 3, Interval = 0.35, Burn = 0.2 }), skill("Bolt", 6, 1.0, { Count = 6, Spread = 14, Speed = 105, Range = 160, Radius = 8, Burn = 0.2, Delay = 0.6 }) },
		Drops = { drop("Blade", "MuspelBrand", 0.04), drop("Accessory", "FlameTorque", 0.05) },
	},

	-- At sea. Level 0 means "scaled to the player who met it". --------------------
	RaiderLongship = {
		Level = 0, Sea = true, Body = "Ship", Scale = 1, Color = rgb(110, 75, 50), Accent = rgb(175, 45, 45), Element = "steel", Ranged = 130, HealthScale = 5, Speed = 26,
		Moves = { skill("Bolt", 5, 0.8, { Count = 3, Spread = 9, Speed = 95, Range = 150, Radius = 7, Delay = 0.5 }) },
	},
	Nykr = {
		Level = 0, Sea = true, Body = "Serpent", Scale = 1.4, Color = rgb(60, 95, 120), Accent = rgb(190, 220, 225), Element = "water", HealthScale = 1.6, Speed = 48,
	},
	Hafgufa = {
		Level = 0, Sea = true, Boss = true, Body = "Kraken", Scale = 3.4, Color = rgb(60, 75, 100), Accent = rgb(215, 120, 110), Element = "water", Ranged = 150, HealthScale = 1.5, Speed = 12,
		Moves = { skill("Bolt", 6, 1.2, { Speed = 80, Range = 190, Radius = 15, Pierce = true, Knock = 50, Delay = 0.8 }), skill("Strike", 8, 1.6, { Count = 3, Interval = 0.35, Delay = 1.0, Radius = 20, Scatter = 26, Range = 180 }), skill("Nova", 14, 1.8, { Radius = 45, Delay = 1.2, Knock = 80 }) },
		Drops = { drop("Accessory", "HafgufaTooth", 0.1) },
	},
	-- Raid guests. They wear the element of the rune the raid was opened with.
	RaidRaider = { Level = 0, Body = "Raider", Scale = 1.1, Color = rgb(74, 78, 96), Accent = rgb(200, 205, 220), Weapon = "Sword" },
	RaidBeast = { Level = 0, Body = "Beast", Scale = 1.3, Color = rgb(66, 70, 88), Accent = rgb(205, 210, 225), Speed = 25 },
	RaidWraith = { Level = 0, Body = "Wraith", Scale = 1.15, Color = rgb(92, 98, 122), Accent = rgb(215, 220, 235), Ranged = 65 },
	RaidGolem = { Level = 0, Body = "Golem", Scale = 1.2, Color = rgb(80, 84, 100), Accent = rgb(215, 220, 235), HealthScale = 1.3 },
	RaidGiant = {
		Level = 0, Boss = true, Body = "Giant", Scale = 1.9, Color = rgb(70, 74, 92), Accent = rgb(225, 230, 245), HealthScale = 0.6,
		Moves = { skill("Nova", 9, 1.6, { Radius = 30, Delay = 1.0, Knock = 50 }), skill("Strike", 7, 1.0, { Count = 5, Interval = 0.22, Delay = 0.9, Radius = 15, Scatter = 28, Range = 160 }), skill("Bolt", 6, 0.9, { Count = 6, Spread = 13, Speed = 100, Range = 160, Radius = 6, Delay = 0.5 }) },
	},
	-- Wandering champion, scaled to the island it appears on.
	Berserkr = {
		Level = 0, Boss = true, Wanted = true, Body = "Raider", Scale = 1.8, Color = rgb(120, 85, 60), Accent = rgb(215, 65, 55), Weapon = "Axe", Element = "beast", HealthScale = 0.8, Speed = 24,
		Moves = { skill("Dash", 6, 1.5, { Distance = 60, Time = 0.45, Radius = 12, Delay = 0.55 }), skill("Nova", 9, 1.5, { Radius = 25, Delay = 0.9, Stun = 0.6 }) },
	},
}

for id, mob in MOBS do
	mob.Id = id
end

return table.freeze({
	Mobs = MOBS,
	-- How fast monsters come back.
	Respawn = 6,
	BossRespawn = 240,
	Leash = 1.55,
	Aggro = 46,
	BossAggro = 80,
	AttackRange = 9,
	AttackEvery = 1.7,
	Windup = 0.45,
	Speed = 17,
})
