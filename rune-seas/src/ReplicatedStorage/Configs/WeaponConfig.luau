--!strict
-- Fighting styles, blades, ranged weapons and accessories.
--   Power   multiplies weapon power (which comes from stat points)
--   Price   sold for Gold by the shop on Island; Drop names the boss that carries it instead
local Types = require(script.Parent.Parent.Shared.Types)

type Move = Types.Move
type Weapon = Types.Weapon

local function move(kind: string, mastery: number, cooldown: number, energy: number, damage: number, extra: { [string]: any }): Move
	local result: any = { Kind = kind, Mastery = mastery, Cooldown = cooldown, Energy = energy, Damage = damage }
	for key, value in extra do
		result[key] = value
	end
	return result
end

local STYLES: { [string]: Weapon } = {
	Fist = {
		Look = "Fist", Element = "stone", Color = Color3.fromRGB(230, 200, 160), Price = 0, Level = 1, Island = "Hearthhaven", Power = 1,
		Moves = {
			Z = move("Dash", 10, 6, 12, 1.7, { Distance = 34, Time = 0.25, Radius = 7 }),
			X = move("Nova", 40, 10, 22, 2.0, { Radius = 15, Delay = 0.15, Knock = 45 }),
		},
	},
	Glima = {
		Look = "Fist", Element = "stone", Color = Color3.fromRGB(190, 140, 90), Price = 150000, Level = 60, Island = "Saltgrave", Power = 1.12,
		Moves = {
			Z = move("Dash", 15, 6, 14, 2.0, { Distance = 40, Time = 0.25, Radius = 8, Stun = 0.6 }),
			X = move("Leap", 60, 10, 26, 2.8, { Distance = 45, Height = 35, Time = 0.65, Radius = 17, Stun = 0.7 }),
			C = move("Barrage", 120, 17, 38, 0.6, { Range = 14, Width = 14, Ticks = 7, Interval = 0.12, Finish = 1.4, Knock = 60 }),
		},
	},
	FrostPalm = {
		Look = "Fist", Element = "ice", Color = Color3.fromRGB(150, 215, 255), Price = 500000, Level = 150, Island = "Frostmere", Power = 1.2,
		Moves = {
			Z = move("Bolt", 20, 6, 16, 2.1, { Speed = 140, Range = 70, Radius = 8, Slow = 0.4 }),
			X = move("Dash", 70, 9, 26, 2.5, { Distance = 55, Time = 0.3, Radius = 9, Freeze = 0.8 }),
			C = move("Nova", 140, 17, 40, 3.8, { Radius = 25, Delay = 0.25, Freeze = 1.6 }),
		},
	},
	StormFist = {
		Look = "Fist", Element = "lightning", Color = Color3.fromRGB(130, 205, 255), Price = 750000, Level = 300, Island = "Skybough", Power = 1.28,
		Moves = {
			Z = move("Blink", 20, 6, 16, 2.0, { Distance = 55, Radius = 13 }),
			X = move("Chain", 80, 9, 28, 2.4, { Range = 45, Jumps = 4, JumpRange = 26, Stun = 0.4 }),
			C = move("Barrage", 150, 17, 42, 0.68, { Range = 17, Width = 15, Ticks = 9, Interval = 0.1, Finish = 2, Stun = 0.3 }),
		},
	},
	WolfClaw = {
		Look = "Claw", Element = "beast", Color = Color3.fromRGB(120, 135, 165), Price = 2000000, Level = 850, Island = "Ironwood", Power = 1.4,
		Moves = {
			Z = move("Dash", 25, 5, 18, 2.6, { Distance = 60, Time = 0.28, Radius = 10 }),
			X = move("Bolt", 90, 8, 30, 1.25, { Count = 3, Spread = 15, Speed = 190, Range = 80, Radius = 8, Pierce = true }),
			C = move("Barrage", 170, 17, 44, 0.74, { Range = 18, Width = 16, Ticks = 10, Interval = 0.1, Finish = 2.2, Knock = 70 }),
		},
	},
	-- Needs 300 mastery in three other styles, like the genre's "super" style.
	EinherjarArt = {
		Look = "Fist", Element = "gold", Color = Color3.fromRGB(255, 215, 100), Price = 5000000, Level = 1100, Island = "Rimehold", Power = 1.6,
		StylesNeeded = 3, StyleMastery = 300,
		Moves = {
			Z = move("Dash", 40, 5, 20, 3.0, { Distance = 70, Time = 0.28, Radius = 11, Stun = 0.5 }),
			X = move("Leap", 130, 9, 34, 4.2, { Distance = 90, Height = 55, Time = 0.75, Radius = 25, Stun = 0.8 }),
			C = move("Barrage", 240, 17, 50, 0.85, { Range = 21, Width = 18, Ticks = 11, Interval = 0.1, Finish = 3, Knock = 90 }),
		},
	},
}

local BLADES: { [string]: Weapon } = {
	Seax = {
		Look = "Seax", Element = "steel", Color = Color3.fromRGB(200, 205, 215), Price = 1000, Level = 1, Island = "Hearthhaven", Power = 1,
		Moves = { Z = move("Dash", 20, 6, 12, 1.8, { Distance = 36, Time = 0.25, Radius = 7 }), X = move("Bolt", 70, 9, 20, 1.9, { Speed = 150, Range = 70, Radius = 6 }) },
	},
	RaiderSword = {
		Look = "Sword", Element = "steel", Color = Color3.fromRGB(190, 195, 205), Price = 12000, Level = 20, Island = "Thornwood", Power = 1.08,
		Moves = { Z = move("Bolt", 25, 6, 14, 2.0, { Speed = 160, Range = 85, Radius = 7, Pierce = true }), X = move("Nova", 80, 10, 22, 2.4, { Radius = 17, Delay = 0.15 }) },
	},
	TwinHatchets = {
		Look = "Hatchets", Element = "steel", Color = Color3.fromRGB(170, 175, 185), Price = 45000, Level = 70, Island = "Saltgrave", Power = 1.13,
		Moves = { Z = move("Dash", 25, 6, 14, 2.2, { Distance = 50, Time = 0.28, Radius = 8 }), X = move("Barrage", 90, 12, 28, 0.55, { Range = 14, Width = 14, Ticks = 8, Interval = 0.1, Finish = 1 }) },
	},
	DaneAxe = {
		Look = "Axe", Element = "steel", Color = Color3.fromRGB(160, 168, 180), Price = 180000, Level = 160, Island = "Emberdeep", Power = 1.2,
		Moves = { Z = move("Nova", 30, 7, 18, 2.6, { Radius = 18, Delay = 0.2, Knock = 35 }), X = move("Leap", 110, 11, 30, 3.2, { Distance = 55, Height = 40, Time = 0.7, Radius = 18, Stun = 0.6 }) },
	},
	MossBlade = {
		Look = "Sword", Element = "nature", Color = Color3.fromRGB(110, 160, 80), Drop = "MossTroll", Power = 1.16,
		Moves = { Z = move("Bolt", 25, 6, 14, 2.1, { Speed = 150, Range = 90, Radius = 8, Slow = 0.3 }), X = move("Strike", 90, 11, 26, 2.8, { Radius = 15, Delay = 0.35, Range = 80, Stun = 0.8 }) },
	},
	FrostBrand = {
		Look = "Sword", Element = "ice", Color = Color3.fromRGB(150, 215, 255), Drop = "HrimPale", Power = 1.22,
		Moves = { Z = move("Bolt", 30, 6, 16, 2.3, { Speed = 170, Range = 110, Radius = 8, Slow = 0.4 }), X = move("Nova", 110, 11, 30, 3.0, { Radius = 21, Delay = 0.2, Freeze = 1.1 }) },
	},
	ForgeMaul = {
		Look = "Hammer", Element = "fire", Color = Color3.fromRGB(255, 130, 60), Drop = "ForgeTyrant", Power = 1.28,
		Moves = { Z = move("Strike", 35, 7, 20, 2.9, { Radius = 15, Delay = 0.3, Range = 60, Burn = 0.3 }), X = move("Leap", 130, 12, 34, 3.8, { Distance = 60, Height = 45, Time = 0.75, Radius = 22, Burn = 0.4 }) },
	},
	GraveCleaver = {
		Look = "Scythe", Element = "shadow", Color = Color3.fromRGB(110, 200, 180), Drop = "BarrowKing", Power = 1.32,
		Moves = { Z = move("Dash", 35, 6, 20, 2.7, { Distance = 60, Time = 0.3, Radius = 10, Lifesteal = 0.1 }), X = move("Nova", 140, 12, 34, 3.5, { Radius = 24, Delay = 0.2, Lifesteal = 0.1 }) },
	},
	TideTrident = {
		Look = "Trident", Element = "water", Color = Color3.fromRGB(80, 170, 220), Drop = "DeepJarl", Power = 1.38,
		Moves = { Z = move("Bolt", 40, 6, 22, 2.8, { Speed = 200, Range = 140, Radius = 7, Pierce = true }), X = move("Strike", 150, 12, 36, 3.9, { Radius = 23, Delay = 0.45, Range = 120, Knock = 60 }) },
	},
	Rimeglaive = {
		Look = "Spear", Element = "ice", Color = Color3.fromRGB(190, 230, 255), Price = 900000, Level = 750, Island = "Rimehold", Power = 1.36,
		Moves = { Z = move("Dash", 40, 6, 22, 2.8, { Distance = 65, Time = 0.3, Radius = 9 }), X = move("Bolt", 150, 10, 34, 1.3, { Count = 3, Spread = 10, Speed = 190, Range = 130, Radius = 6, Slow = 0.4 }) },
	},
	IronFang = {
		Look = "Sword", Element = "beast", Color = Color3.fromRGB(110, 120, 145), Drop = "IronMatriarch", Power = 1.44,
		Moves = { Z = move("Dash", 45, 5.5, 22, 3.0, { Distance = 70, Time = 0.3, Radius = 10 }), X = move("Barrage", 170, 13, 38, 0.72, { Range = 18, Width = 16, Ticks = 9, Interval = 0.1, Finish = 2 }) },
	},
	PrismEdge = {
		Look = "Sword", Element = "prism", Color = Color3.fromRGB(230, 220, 255), Drop = "FallenWatchman", Power = 1.5,
		Moves = { Z = move("Beam", 45, 6, 24, 0.95, { Range = 120, Width = 8, Ticks = 3, Interval = 0.1 }), X = move("Strike", 180, 13, 40, 1.6, { Count = 3, Interval = 0.2, Delay = 0.4, Radius = 18, Scatter = 12, Range = 140 }) },
	},
	MistReaper = {
		Look = "Scythe", Element = "shadow", Color = Color3.fromRGB(150, 165, 190), Drop = "MistGatekeeper", Power = 1.55,
		Moves = { Z = move("Bolt", 45, 6, 24, 3.1, { Speed = 170, Range = 140, Radius = 11, Pierce = true, Lifesteal = 0.08 }), X = move("Field", 180, 14, 40, 0.62, { Radius = 23, Duration = 3.2, Interval = 0.35, Range = 90, Pull = 20 }) },
	},
	AshenGreatsword = {
		Look = "Greatsword", Element = "fire", Color = Color3.fromRGB(255, 140, 80), Price = 4500000, Level = 1550, Island = "Emberwake", Power = 1.58,
		Moves = { Z = move("Bolt", 50, 6, 26, 3.2, { Speed = 180, Range = 150, Radius = 11, Pierce = true, Burn = 0.3 }), X = move("Leap", 190, 13, 42, 4.6, { Distance = 80, Height = 55, Time = 0.8, Radius = 26, Burn = 0.5 }) },
	},
	VenomKris = {
		Look = "Seax", Element = "venom", Color = Color3.fromRGB(130, 200, 90), Drop = "VenomOracle", Power = 1.66,
		Moves = { Z = move("Dash", 50, 5, 24, 3.2, { Distance = 75, Time = 0.28, Radius = 10, Burn = 0.6 }), X = move("Barrage", 200, 13, 42, 0.82, { Range = 17, Width = 16, Ticks = 10, Interval = 0.09, Finish = 2.2, Burn = 0.4 }) },
	},
	MuspelBrand = {
		Look = "Greatsword", Element = "fire", Color = Color3.fromRGB(255, 90, 40), Drop = "MuspelFlamebearer", Power = 1.8,
		Moves = { Z = move("Bolt", 55, 6, 28, 3.6, { Speed = 200, Range = 180, Radius = 13, Pierce = true, Burn = 0.5 }), X = move("Strike", 220, 15, 48, 6.2, { Radius = 30, Delay = 0.6, Range = 140, Burn = 0.8, Stun = 0.8 }) },
	},
}

local RANGED: { [string]: Weapon } = {
	HuntingBow = {
		Look = "Bow", Element = "hunt", Color = Color3.fromRGB(150, 105, 60), Price = 2000, Level = 5, Island = "Hearthhaven", Power = 0.92, Speed = 210, Range = 150, Rate = 0.6,
		Moves = { Z = move("Bolt", 20, 6, 12, 1.9, { Speed = 260, Range = 190, Radius = 4, Pierce = true }), X = move("Bolt", 80, 10, 22, 0.7, { Count = 4, Spread = 8, Speed = 210, Range = 150, Radius = 4 }) },
	},
	ThrowingAxes = {
		Look = "ThrowAxe", Element = "steel", Color = Color3.fromRGB(175, 180, 190), Price = 25000, Level = 50, Island = "Saltgrave", Power = 1.02, Speed = 150, Range = 100, Rate = 0.5,
		Moves = { Z = move("Bolt", 25, 6, 14, 0.85, { Count = 3, Spread = 12, Speed = 160, Range = 110, Radius = 5 }), X = move("Bolt", 90, 10, 24, 2.6, { Speed = 130, Range = 120, Radius = 9, Pierce = true, Return = true }) },
	},
	YewLongbow = {
		Look = "Bow", Element = "hunt", Color = Color3.fromRGB(110, 75, 45), Price = 160000, Level = 130, Island = "Frostmere", Power = 1.12, Speed = 250, Range = 200, Rate = 0.6,
		Moves = { Z = move("Bolt", 30, 6, 16, 2.4, { Speed = 320, Range = 260, Radius = 5, Pierce = true }), X = move("Strike", 110, 12, 30, 0.6, { Count = 7, Interval = 0.1, Delay = 0.4, Radius = 9, Scatter = 14, Range = 170 }) },
	},
	ForgeCrossbow = {
		Look = "Crossbow", Element = "fire", Color = Color3.fromRGB(150, 110, 80), Price = 420000, Level = 220, Island = "Emberdeep", Power = 1.22, Speed = 280, Range = 180, Rate = 0.55,
		Moves = { Z = move("Bolt", 35, 6, 18, 2.4, { Speed = 280, Range = 190, Radius = 5, Burst = 13, Burn = 0.3 }), X = move("Bolt", 130, 12, 32, 0.5, { Count = 8, Interval = 0.08, Spread = 2, Speed = 280, Range = 180, Radius = 4 }) },
	},
	StormJavelins = {
		Look = "Spear", Element = "lightning", Color = Color3.fromRGB(140, 205, 255), Drop = "ThunderHerald", Power = 1.34, Speed = 240, Range = 190, Rate = 0.6,
		Moves = { Z = move("Bolt", 40, 6, 20, 2.7, { Speed = 300, Range = 230, Radius = 6, Pierce = true, Stun = 0.3 }), X = move("Strike", 150, 12, 36, 1.4, { Count = 3, Interval = 0.2, Delay = 0.4, Radius = 16, Scatter = 10, Range = 180 }) },
	},
	RimeBow = {
		Look = "Bow", Element = "ice", Color = Color3.fromRGB(170, 220, 255), Drop = "Rimelord", Power = 1.46, Speed = 270, Range = 210, Rate = 0.55,
		Moves = { Z = move("Bolt", 45, 6, 22, 1.05, { Count = 3, Spread = 7, Speed = 280, Range = 210, Radius = 5, Slow = 0.4 }), X = move("Strike", 170, 13, 38, 4.2, { Radius = 23, Delay = 0.5, Range = 180, Freeze = 1.2 }) },
	},
	RavenBow = {
		Look = "Bow", Element = "shadow", Color = Color3.fromRGB(70, 66, 100), Price = 6000000, Level = 1700, Island = "Emberwake", Power = 1.62, Speed = 290, Range = 230, Rate = 0.5,
		Moves = { Z = move("Bolt", 50, 6, 24, 0.75, { Count = 5, Spread = 10, Speed = 230, Range = 220, Radius = 5, Homing = true }), X = move("Field", 200, 14, 42, 0.66, { Radius = 25, Duration = 3.6, Interval = 0.35, Range = 180 }) },
	},
}

for class, list in { Style = STYLES, Blade = BLADES, Ranged = RANGED } :: { [string]: { [string]: Weapon } } do
	for id, weapon in list do
		weapon.Id = id
		weapon.Class = class
	end
end

export type Accessory = {
	Id: string?,
	Price: number?,
	Island: string?,
	Drop: string?,
	Level: number?,
	Bonus: { [string]: number },
	Color: Color3,
}

-- Bonuses are shares (0.05 = 5%).
local ACCESSORIES: { [string]: Accessory } = {
	WoolCloak = { Price = 4000, Island = "Thornwood", Level = 15, Color = Color3.fromRGB(120, 60, 60), Bonus = { Health = 0.05 } },
	HarborRing = { Price = 60000, Island = "Saltgrave", Level = 70, Color = Color3.fromRGB(230, 190, 80), Bonus = { Gold = 0.1 } },
	TrollCharm = { Drop = "MossTroll", Color = Color3.fromRGB(110, 160, 80), Bonus = { Health = 0.07, Regen = 0.3 } },
	SkeggiHood = { Drop = "SkeggiCaptain", Color = Color3.fromRGB(150, 60, 50), Bonus = { Blade = 0.08, Speed = 0.04 } },
	SnowMantle = { Price = 250000, Island = "Frostmere", Level = 130, Color = Color3.fromRGB(230, 240, 250), Bonus = { Health = 0.08, Guard = 0.04 } },
	EmberBelt = { Drop = "ForgeTyrant", Color = Color3.fromRGB(220, 110, 50), Bonus = { Strike = 0.1, Health = 0.05 } },
	BarrowCrown = { Drop = "BarrowKing", Color = Color3.fromRGB(170, 160, 90), Bonus = { Rune = 0.08, Energy = 0.1 } },
	StormFeather = { Drop = "ThunderHerald", Color = Color3.fromRGB(150, 210, 255), Bonus = { Speed = 0.1, Ranged = 0.08 } },
	PearlAmulet = { Drop = "DeepJarl", Color = Color3.fromRGB(200, 225, 235), Bonus = { Rune = 0.1, Health = 0.08 } },
	RimePauldron = { Drop = "Rimelord", Color = Color3.fromRGB(180, 215, 240), Bonus = { Guard = 0.08, Health = 0.12 } },
	WolfPelt = { Drop = "IronMatriarch", Color = Color3.fromRGB(110, 115, 130), Bonus = { Strike = 0.12, Blade = 0.12, Speed = 0.06 } },
	WatchmanEye = { Drop = "FallenWatchman", Color = Color3.fromRGB(230, 215, 255), Bonus = { Ranged = 0.14, Rune = 0.1 } },
	MistShroud = { Drop = "MistGatekeeper", Color = Color3.fromRGB(150, 160, 185), Bonus = { Guard = 0.1, Regen = 0.6 } },
	SerpentCoil = { Drop = "VenomOracle", Color = Color3.fromRGB(110, 180, 90), Bonus = { Rune = 0.15, Energy = 0.2 } },
	HafgufaTooth = { Drop = "Hafgufa", Color = Color3.fromRGB(225, 220, 200), Bonus = { Blade = 0.15, Ranged = 0.12, Health = 0.1 } },
	FlameTorque = { Drop = "MuspelFlamebearer", Color = Color3.fromRGB(255, 120, 60), Bonus = { Strike = 0.15, Blade = 0.15, Rune = 0.15, Ranged = 0.15 } },
}
for id, accessory in ACCESSORIES do
	accessory.Id = id
end

return table.freeze({
	Style = STYLES,
	Blade = BLADES,
	Ranged = RANGED,
	Accessory = ACCESSORIES,
	Classes = { "Style", "Blade", "Ranged" },
	-- Which stat feeds which weapon class.
	Stat = { Style = "Strike", Blade = "Blade", Ranged = "Ranged", Rune = "Rune" },
	StatOrder = { "Strike", "Guard", "Blade", "Ranged", "Rune" },
	Slots = { "Style", "Rune", "Blade", "Ranged" },
})
