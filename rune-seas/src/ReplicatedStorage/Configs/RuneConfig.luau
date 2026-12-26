--!strict
-- The 22 runes. One rune can be carved on a player at a time.
--   Type      Divine (plain), Elemental (reflex: plain hits pass through), Beast (has a Form)
--   Moves     every move has a Kind that Server/Combat/Kinds.luau knows how to run
--             and Client/Fx.luau knows how to draw. Damage is a multiple of weapon power.
-- Names and descriptions live in Text/.
local Types = require(script.Parent.Parent.Shared.Types)

type Move = Types.Move
type Rune = Types.Rune

local ORDER = {
	"Ullr", "Bragi", "Sif", "Eir",
	"Njord", "Ran", "Vidar", "Forseti",
	"Skadi", "Freyr", "Heimdall", "Huginn",
	"Tyr", "Freyja", "Baldr", "Surtr", "Hel",
	"Loki", "Jormungandr", "Fenrir", "Odin", "Thor",
}

-- Mastery needed per key, scaled by rarity.
local UNLOCK: { [string]: number } = { Z = 1, F = 15, X = 30, C = 75, V = 140 }
local RARITY_SCALE: { [string]: number } = { Common = 0.7, Uncommon = 0.85, Rare = 1, Legendary = 1.2, Mythical = 1.45 }

local function move(kind: string, cooldown: number, energy: number, damage: number, extra: { [string]: any }): Move
	local result: any = { Kind = kind, Cooldown = cooldown, Energy = energy, Damage = damage, Mastery = 1 }
	for key, value in extra do
		result[key] = value
	end
	return result
end

local RUNES: { [string]: Rune } = {
	-- Common -----------------------------------------------------------------
	Ullr = {
		Type = "Divine", Rarity = "Common", Price = 5000, Element = "hunt",
		Color = Color3.fromRGB(214, 190, 120), Accent = Color3.fromRGB(120, 88, 48),
		Passive = { Speed = 0.06 },
		Moves = {
			Z = move("Bolt", 5, 14, 0.75, { Count = 3, Spread = 9, Speed = 190, Range = 170, Radius = 3 }),
			X = move("Bolt", 8, 22, 2.6, { Speed = 260, Range = 240, Radius = 4, Pierce = true, Knock = 30 }),
			C = move("Strike", 12, 30, 0.6, { Count = 8, Interval = 0.12, Delay = 0.45, Radius = 9, Scatter = 16, Range = 150 }),
			V = move("Field", 24, 48, 0.62, { Radius = 26, Duration = 4, Interval = 0.4, Range = 150, Slow = 0.4 }),
			F = move("Dash", 6, 16, 0.8, { Distance = 70, Time = 0.45, Radius = 7 }),
		},
	},
	Bragi = {
		Type = "Divine", Rarity = "Common", Price = 12000, Element = "sound",
		Color = Color3.fromRGB(240, 170, 90), Accent = Color3.fromRGB(150, 70, 110),
		Passive = { Cooldown = 0.06 },
		Moves = {
			Z = move("Bolt", 5, 14, 1.9, { Speed = 130, Range = 120, Radius = 8, Pierce = true, Knock = 25 }),
			X = move("Nova", 9, 24, 2.0, { Radius = 22, Delay = 0.25, Stun = 1.1 }),
			C = move("Buff", 22, 30, 0, { Duration = 10, Power = 0.2, Speed = 0.25, Allies = 40 }),
			V = move("Beam", 24, 50, 0.95, { Range = 130, Width = 12, Ticks = 6, Interval = 0.18, Knock = 12 }),
			F = move("Leap", 7, 18, 1.1, { Distance = 65, Height = 40, Time = 0.7, Radius = 14 }),
		},
	},
	Sif = {
		Type = "Divine", Rarity = "Common", Price = 30000, Element = "nature",
		Color = Color3.fromRGB(245, 205, 70), Accent = Color3.fromRGB(110, 150, 60),
		Passive = { Regen = 0.4 },
		Moves = {
			Z = move("Bolt", 5, 14, 0.62, { Count = 4, Spread = 7, Speed = 170, Range = 140, Radius = 3 }),
			X = move("Field", 11, 26, 0.42, { Radius = 17, Duration = 3.2, Interval = 0.4, Range = 90, Slow = 0.6 }),
			C = move("Buff", 20, 30, 0, { Duration = 6, Heal = 0.25, Allies = 30 }),
			V = move("Nova", 24, 48, 1.5, { Radius = 34, Delay = 0.35, Ticks = 3, Interval = 0.28, Knock = 40 }),
			F = move("Dash", 6, 16, 0.8, { Distance = 60, Time = 0.4, Radius = 8 }),
		},
	},
	Eir = {
		Type = "Divine", Rarity = "Common", Price = 60000, Element = "light",
		Color = Color3.fromRGB(150, 240, 190), Accent = Color3.fromRGB(235, 255, 245),
		Passive = { Regen = 0.8 },
		Moves = {
			Z = move("Chain", 6, 16, 1.35, { Range = 90, Jumps = 3, JumpRange = 32 }),
			X = move("Buff", 16, 28, 0, { Duration = 4, Heal = 0.3, Shield = 0.15 }),
			C = move("Field", 18, 34, 0.4, { Radius = 20, Duration = 5, Interval = 0.5, Range = 60, HealAllies = 0.03 }),
			V = move("Strike", 24, 48, 4.6, { Radius = 24, Delay = 0.7, Range = 150, Stun = 1.2 }),
			F = move("Dash", 6, 16, 0.6, { Distance = 65, Time = 0.4, Radius = 7 }),
		},
	},
	-- Uncommon ---------------------------------------------------------------
	Njord = {
		Type = "Elemental", Rarity = "Uncommon", Price = 110000, Element = "wind",
		Color = Color3.fromRGB(190, 230, 235), Accent = Color3.fromRGB(90, 150, 170),
		Passive = { Speed = 0.1 },
		Moves = {
			Z = move("Bolt", 5, 16, 1.0, { Count = 2, Spread = 10, Speed = 170, Range = 150, Radius = 6, Pierce = true }),
			X = move("Field", 11, 28, 0.42, { Radius = 20, Duration = 3, Interval = 0.35, Range = 110, Pull = 26 }),
			C = move("Nova", 12, 30, 2.7, { Radius = 26, Delay = 0.15, Knock = 90 }),
			V = move("Strike", 25, 52, 1.05, { Count = 6, Interval = 0.22, Delay = 0.5, Radius = 15, Scatter = 22, Range = 170, Knock = 35 }),
			F = move("Flight", 3, 10, 0, { Speed = 95, Drain = 0.03 }),
		},
	},
	Ran = {
		Type = "Divine", Rarity = "Uncommon", Price = 160000, Element = "water",
		Color = Color3.fromRGB(70, 150, 210), Accent = Color3.fromRGB(180, 230, 240),
		-- Ran is the sea: her bearer swims safely.
		Passive = { Swim = true, SeaDamage = 0.2 },
		Moves = {
			Z = move("Bolt", 5, 16, 2.0, { Speed = 150, Range = 150, Radius = 7, Burst = 12 }),
			X = move("Strike", 10, 26, 1.8, { Radius = 20, Delay = 0.4, Range = 130, Pull = 45, Stun = 0.8 }),
			C = move("Field", 15, 34, 0.5, { Radius = 23, Duration = 4, Interval = 0.4, Range = 120, Pull = 20, Slow = 0.4 }),
			V = move("Bolt", 25, 52, 5.4, { Speed = 85, Range = 200, Radius = 24, Pierce = true, Knock = 80 }),
			F = move("Glide", 4, 12, 0, { Speed = 78, Drain = 0.02 }),
		},
	},
	Vidar = {
		Type = "Divine", Rarity = "Uncommon", Price = 220000, Element = "stone",
		Color = Color3.fromRGB(150, 150, 165), Accent = Color3.fromRGB(70, 74, 90),
		Passive = { Guard = 0.08 },
		Moves = {
			Z = move("Dash", 6, 16, 2.1, { Distance = 45, Time = 0.28, Radius = 8, Knock = 45 }),
			X = move("Nova", 9, 26, 2.7, { Radius = 21, Delay = 0.2, Stun = 0.9 }),
			C = move("Leap", 13, 34, 3.6, { Distance = 80, Height = 55, Time = 0.8, Radius = 22, Stun = 0.6 }),
			V = move("Barrage", 25, 52, 0.62, { Range = 18, Width = 16, Ticks = 10, Interval = 0.13, Finish = 2.2, Knock = 90 }),
			F = move("Blink", 5, 16, 0, { Distance = 75 }),
		},
	},
	Forseti = {
		Type = "Divine", Rarity = "Uncommon", Price = 320000, Element = "gold",
		Color = Color3.fromRGB(255, 215, 90), Accent = Color3.fromRGB(255, 250, 225),
		Passive = { Boss = 0.08 },
		Moves = {
			Z = move("Bolt", 5, 16, 2.1, { Speed = 165, Range = 150, Radius = 6, Pierce = true, Return = true }),
			X = move("Strike", 9, 26, 2.8, { Radius = 14, Delay = 0.4, Range = 140, Stun = 0.8 }),
			C = move("Field", 16, 36, 0.52, { Radius = 25, Duration = 4, Interval = 0.45, Range = 90, Slow = 0.55 }),
			V = move("Strike", 25, 54, 1.5, { Count = 5, Interval = 0.24, Delay = 0.5, Radius = 17, Scatter = 20, Range = 160 }),
			F = move("Dash", 6, 16, 0.9, { Distance = 70, Time = 0.42, Radius = 7 }),
		},
	},
	-- Rare -------------------------------------------------------------------
	Skadi = {
		Type = "Elemental", Rarity = "Rare", Price = 480000, Element = "ice",
		Color = Color3.fromRGB(150, 215, 255), Accent = Color3.fromRGB(240, 250, 255),
		Passive = { WaterWalk = true },
		Moves = {
			Z = move("Bolt", 5, 18, 0.88, { Count = 3, Spread = 8, Speed = 185, Range = 160, Radius = 4, Slow = 0.4 }),
			X = move("Nova", 10, 30, 2.5, { Radius = 24, Delay = 0.25, Freeze = 1.6 }),
			C = move("Field", 15, 36, 0.5, { Radius = 25, Duration = 4.4, Interval = 0.4, Range = 130, Slow = 0.6 }),
			V = move("Strike", 26, 56, 6.0, { Radius = 27, Delay = 0.8, Range = 160, Freeze = 1.8 }),
			F = move("Glide", 4, 12, 0, { Speed = 88, Drain = 0.02 }),
		},
	},
	Freyr = {
		Type = "Divine", Rarity = "Rare", Price = 650000, Element = "nature",
		Color = Color3.fromRGB(150, 210, 80), Accent = Color3.fromRGB(255, 225, 110),
		Passive = { Regen = 0.6, Gold = 0.05 },
		Moves = {
			Z = move("Bolt", 5, 18, 2.3, { Speed = 160, Range = 150, Radius = 5, Burst = 13 }),
			X = move("Beam", 10, 30, 0.72, { Range = 150, Width = 9, Ticks = 4, Interval = 0.13 }),
			C = move("Strike", 15, 36, 3.2, { Radius = 21, Delay = 0.45, Range = 130, Freeze = 1.5 }),
			V = move("Nova", 26, 56, 2.1, { Radius = 38, Delay = 0.5, Ticks = 3, Interval = 0.3, Burn = 0.5 }),
			F = move("Leap", 6, 18, 1.0, { Distance = 95, Height = 45, Time = 0.8, Radius = 14 }),
		},
	},
	Heimdall = {
		Type = "Elemental", Rarity = "Rare", Price = 820000, Element = "prism",
		Color = Color3.fromRGB(255, 240, 180), Accent = Color3.fromRGB(150, 200, 255),
		Passive = { Sight = 1 },
		Moves = {
			Z = move("Bolt", 4.5, 18, 2.2, { Speed = 320, Range = 230, Radius = 4, Burst = 9 }),
			X = move("Beam", 10, 30, 0.8, { Range = 200, Width = 8, Ticks = 4, Interval = 0.12 }),
			C = move("Bolt", 14, 36, 0.5, { Count = 10, Spread = 3, Interval = 0.09, Speed = 280, Range = 190, Radius = 4 }),
			V = move("Strike", 26, 56, 1.4, { Count = 5, Interval = 0.16, Delay = 0.6, Radius = 20, Scatter = 10, Range = 190 }),
			F = move("Flight", 3, 10, 0, { Speed = 145, Drain = 0.035 }),
		},
	},
	Huginn = {
		Type = "Beast", Rarity = "Rare", Price = 980000, Element = "shadow",
		Color = Color3.fromRGB(60, 62, 90), Accent = Color3.fromRGB(140, 120, 220),
		Passive = { Speed = 0.08 },
		Moves = {
			Z = move("Bolt", 5, 18, 0.58, { Count = 5, Spread = 6, Speed = 210, Range = 150, Radius = 3 }),
			X = move("Dash", 8, 26, 2.8, { Distance = 85, Time = 0.45, Radius = 10, Knock = 40 }),
			C = move("Nova", 13, 34, 1.5, { Radius = 25, Delay = 0.2, Ticks = 2, Interval = 0.25, Knock = 60 }),
			V = move("Form", 20, 40, 0, { Duration = 60, Power = 0.25, Guard = 0.15, Speed = 0.25, Drain = 0.02, Shape = "Raven" }),
			F = move("Flight", 3, 10, 0, { Speed = 125, Drain = 0.025 }),
		},
	},
	-- Legendary --------------------------------------------------------------
	Tyr = {
		Type = "Divine", Rarity = "Legendary", Price = 1300000, Element = "steel",
		Color = Color3.fromRGB(215, 225, 240), Accent = Color3.fromRGB(200, 60, 60),
		Passive = { Guard = 0.06, Power = 0.05 },
		Moves = {
			Z = move("Dash", 6, 20, 2.6, { Distance = 60, Time = 0.3, Radius = 9 }),
			X = move("Bolt", 8, 28, 2.9, { Speed = 190, Range = 170, Radius = 11, Pierce = true }),
			C = move("Orbit", 18, 40, 0.55, { Duration = 6, Interval = 0.35, Radius = 16, Count = 5 }),
			V = move("Strike", 28, 60, 7.4, { Radius = 26, Delay = 0.85, Range = 170, Stun = 1.4, Knock = 60 }),
			F = move("Blink", 5, 16, 0, { Distance = 95 }),
		},
	},
	Freyja = {
		Type = "Divine", Rarity = "Legendary", Price = 1550000, Element = "arcane",
		Color = Color3.fromRGB(240, 130, 190), Accent = Color3.fromRGB(255, 220, 150),
		Passive = { Regen = 0.6, Power = 0.03 },
		Moves = {
			Z = move("Bolt", 5, 20, 0.85, { Count = 3, Spread = 14, Speed = 150, Range = 170, Radius = 5, Homing = true }),
			X = move("Strike", 10, 30, 2.8, { Radius = 19, Delay = 0.4, Range = 140, Stun = 1.6 }),
			C = move("Buff", 22, 36, 0, { Duration = 8, Heal = 0.2, Shield = 0.25, Power = 0.15, Allies = 35 }),
			V = move("Strike", 28, 60, 1.35, { Count = 6, Interval = 0.18, Delay = 0.5, Radius = 18, Scatter = 22, Range = 170 }),
			F = move("Flight", 3, 10, 0, { Speed = 120, Drain = 0.028 }),
		},
	},
	Baldr = {
		Type = "Elemental", Rarity = "Legendary", Price = 1800000, Element = "light",
		Color = Color3.fromRGB(255, 250, 210), Accent = Color3.fromRGB(255, 200, 90),
		Passive = { Guard = 0.05, Regen = 0.4 },
		Moves = {
			Z = move("Beam", 5.5, 20, 0.85, { Range = 130, Width = 8, Ticks = 3, Interval = 0.1 }),
			X = move("Nova", 10, 30, 2.9, { Radius = 27, Delay = 0.2, Stun = 1.4 }),
			C = move("Buff", 24, 38, 0, { Duration = 3, Invulnerable = true, Heal = 0.12 }),
			V = move("Strike", 28, 60, 7.2, { Radius = 30, Delay = 0.9, Range = 180, Burn = 0.5 }),
			F = move("Flight", 3, 10, 0, { Speed = 135, Drain = 0.03 }),
		},
	},
	Surtr = {
		Type = "Elemental", Rarity = "Legendary", Price = 2050000, Element = "fire",
		Color = Color3.fromRGB(255, 120, 40), Accent = Color3.fromRGB(255, 215, 90),
		Passive = { Burn = 0.15 },
		Moves = {
			Z = move("Bolt", 5, 20, 2.5, { Speed = 165, Range = 170, Radius = 5, Burst = 15, Burn = 0.4 }),
			X = move("Dash", 8, 28, 2.7, { Distance = 75, Time = 0.4, Radius = 10, Burn = 0.4 }),
			C = move("Field", 16, 38, 0.6, { Radius = 25, Duration = 5, Interval = 0.45, Range = 130, Burn = 0.3 }),
			V = move("Nova", 28, 60, 2.4, { Radius = 42, Delay = 0.55, Ticks = 3, Interval = 0.3, Burn = 0.6, Knock = 40 }),
			F = move("Flight", 3, 10, 0, { Speed = 125, Drain = 0.03 }),
		},
	},
	Hel = {
		Type = "Elemental", Rarity = "Legendary", Price = 2300000, Element = "shadow",
		Color = Color3.fromRGB(95, 215, 195), Accent = Color3.fromRGB(40, 40, 64),
		Passive = { Lifesteal = 0.05 },
		Moves = {
			Z = move("Bolt", 5, 20, 0.95, { Count = 3, Spread = 10, Speed = 150, Range = 160, Radius = 5, Homing = true }),
			X = move("Field", 11, 32, 0.55, { Radius = 21, Duration = 3.6, Interval = 0.4, Range = 130, Pull = 24, Slow = 0.4 }),
			C = move("Chain", 14, 36, 2.6, { Range = 110, Jumps = 4, JumpRange = 36, Lifesteal = 0.25 }),
			V = move("Strike", 28, 60, 1.9, { Count = 4, Interval = 0.3, Delay = 0.6, Radius = 24, Scatter = 14, Range = 170, Slow = 0.5 }),
			F = move("Blink", 4.5, 14, 0, { Distance = 110 }),
		},
	},
	-- Mythical ---------------------------------------------------------------
	Loki = {
		Type = "Divine", Rarity = "Mythical", Price = 2700000, Element = "trick",
		Color = Color3.fromRGB(90, 220, 110), Accent = Color3.fromRGB(230, 200, 80),
		Passive = { Cooldown = 0.08, Speed = 0.05 },
		Moves = {
			Z = move("Bolt", 5, 22, 0.62, { Count = 5, Spread = 12, Speed = 170, Range = 170, Radius = 4, Homing = true }),
			X = move("Blink", 8, 28, 3.1, { Distance = 90, Radius = 16, Stun = 0.8 }),
			C = move("Orbit", 18, 42, 0.7, { Duration = 7, Interval = 0.35, Radius = 19, Count = 4 }),
			V = move("Nova", 30, 64, 1.45, { Radius = 38, Delay = 0.3, Ticks = 6, Interval = 0.2 }),
			F = move("Buff", 18, 26, 0, { Duration = 6, Stealth = true, Speed = 0.6 }),
		},
	},
	Jormungandr = {
		Type = "Beast", Rarity = "Mythical", Price = 3000000, Element = "venom",
		Color = Color3.fromRGB(110, 190, 70), Accent = Color3.fromRGB(70, 50, 110),
		Passive = { Swim = true, Burn = 0.2, SeaDamage = 0.25 },
		Moves = {
			Z = move("Bolt", 5, 22, 2.8, { Speed = 160, Range = 170, Radius = 6, Burst = 14, Burn = 0.6 }),
			X = move("Field", 11, 34, 0.62, { Radius = 24, Duration = 4.5, Interval = 0.45, Range = 140, Burn = 0.35, Slow = 0.35 }),
			C = move("Strike", 14, 40, 4.4, { Radius = 22, Delay = 0.45, Range = 150, Stun = 1.0, Knock = 50 }),
			V = move("Form", 22, 46, 0, { Duration = 75, Power = 0.4, Guard = 0.3, Speed = 0.15, Drain = 0.02, Shape = "Serpent" }),
			F = move("Glide", 4, 12, 0, { Speed = 105, Drain = 0.02 }),
		},
	},
	Fenrir = {
		Type = "Beast", Rarity = "Mythical", Price = 3300000, Element = "beast",
		Color = Color3.fromRGB(120, 135, 165), Accent = Color3.fromRGB(190, 60, 70),
		Passive = { Speed = 0.12, Lifesteal = 0.04 },
		Moves = {
			Z = move("Dash", 5, 22, 3.0, { Distance = 70, Time = 0.32, Radius = 11, Lifesteal = 0.15 }),
			X = move("Bolt", 8, 30, 1.2, { Count = 3, Spread = 14, Speed = 200, Range = 150, Radius = 9, Pierce = true }),
			C = move("Nova", 14, 40, 3.5, { Radius = 32, Delay = 0.3, Stun = 1.6 }),
			V = move("Form", 22, 46, 0, { Duration = 75, Power = 0.45, Guard = 0.2, Speed = 0.35, Drain = 0.02, Shape = "Wolf" }),
			F = move("Leap", 5, 18, 1.6, { Distance = 120, Height = 45, Time = 0.8, Radius = 17 }),
		},
	},
	Odin = {
		Type = "Divine", Rarity = "Mythical", Price = 3700000, Element = "arcane",
		Color = Color3.fromRGB(110, 150, 255), Accent = Color3.fromRGB(235, 235, 255),
		Passive = { Power = 0.06, Sight = 1 },
		Moves = {
			Z = move("Bolt", 5, 24, 3.1, { Speed = 280, Range = 240, Radius = 6, Pierce = true }),
			X = move("Field", 12, 34, 0.68, { Radius = 25, Duration = 3.4, Interval = 0.35, Range = 140, Pull = 34 }),
			C = move("Strike", 15, 42, 0.78, { Count = 8, Interval = 0.13, Delay = 0.35, Radius = 13, Scatter = 20, Range = 170 }),
			V = move("Strike", 32, 68, 9.0, { Radius = 32, Delay = 1.0, Range = 200, Stun = 1.5, Knock = 80 }),
			F = move("Blink", 4, 14, 0, { Distance = 130 }),
		},
	},
	Thor = {
		Type = "Elemental", Rarity = "Mythical", Price = 4200000, Element = "lightning",
		Color = Color3.fromRGB(120, 200, 255), Accent = Color3.fromRGB(255, 245, 160),
		Passive = { Power = 0.05, Speed = 0.06 },
		Moves = {
			Z = move("Bolt", 5, 24, 1.6, { Speed = 210, Range = 170, Radius = 8, Pierce = true, Return = true, Stun = 0.3 }),
			X = move("Chain", 9, 32, 2.7, { Range = 130, Jumps = 6, JumpRange = 40, Stun = 0.5 }),
			C = move("Leap", 14, 42, 4.7, { Distance = 110, Height = 70, Time = 0.85, Radius = 28, Stun = 0.9 }),
			V = move("Strike", 32, 68, 1.5, { Count = 7, Interval = 0.2, Delay = 0.55, Radius = 20, Scatter = 28, Range = 200, Stun = 0.4 }),
			F = move("Flight", 3, 10, 0, { Speed = 160, Drain = 0.035 }),
		},
	},
}

for id, rune in RUNES do
	local scale = RARITY_SCALE[rune.Rarity]
	for key, def in rune.Moves do
		(def :: any).Mastery = math.max(1, math.floor(UNLOCK[key] * scale + 0.5))
	end
	(rune :: any).Id = id
end

return table.freeze({
	Order = ORDER,
	Runes = RUNES,
	Keys = { "Z", "X", "C", "V", "F" },
	Rarities = { "Common", "Uncommon", "Rare", "Legendary", "Mythical" },
	RarityColor = {
		Common = Color3.fromRGB(190, 195, 205),
		Uncommon = Color3.fromRGB(110, 200, 130),
		Rare = Color3.fromRGB(90, 160, 255),
		Legendary = Color3.fromRGB(240, 170, 70),
		Mythical = Color3.fromRGB(235, 90, 110),
	},
	-- Weapon power by rarity, the counterpart of Power on blades.
	Power = { Common = 1, Uncommon = 1.07, Rare = 1.16, Legendary = 1.27, Mythical = 1.4 },
	-- Awakened moves (bought with Shards in the raid room).
	Awaken = {
		Cost = { Z = 500, F = 1500, X = 2500, C = 4000, V = 6000 },
		Order = { "Z", "F", "X", "C", "V" },
		Damage = 1.35,
		Radius = 1.25,
		Cooldown = 0.9,
	},
})
