--!strict
-- Types shared by server and client.

export type Move = {
	Kind: string,
	Cooldown: number,
	Energy: number,
	Damage: number,
	Mastery: number,
	[string]: any,
}

export type Rune = {
	Id: string?,
	Type: string,
	Rarity: string,
	Price: number,
	Element: string,
	Color: Color3,
	Accent: Color3,
	Passive: { [string]: any },
	Moves: { [string]: Move },
}

export type Weapon = {
	Id: string?,
	-- "Style" | "Blade" | "Ranged"
	Class: string?,
	Look: string,
	Element: string,
	Color: Color3,
	Price: number?,
	Level: number?,
	Island: string?,
	Drop: string?,
	Power: number,
	Moves: { [string]: Move },
	[string]: any,
}

export type Camp = {
	Mob: string,
	Angle: number,
	Distance: number,
	Radius: number,
	Height: number,
	Count: number,
}

export type Island = {
	Id: string?,
	Sea: number,
	X: number,
	Z: number,
	Radius: number,
	Biome: string,
	Level: number,
	Seed: number,
	Peak: number,
	PeakAngle: number,
	Base: number?,
	Town: { Angle: number, Distance: number, Radius: number, Height: number },
	Dock: number,
	Camps: { Camp },
	Npcs: { string },
}

export type Mob = {
	Id: string?,
	Level: number,
	Boss: boolean?,
	Body: string,
	Scale: number,
	Color: Color3,
	Accent: Color3,
	Element: string?,
	Ranged: number?,
	Speed: number?,
	Moves: { Move }?,
	Drops: { { Kind: string, Id: string, Chance: number } }?,
	[string]: any,
}

export type Weaponized = { Class: string, Id: string }

export type Profile = {
	Version: number,
	Level: number,
	XP: number,
	Gold: number,
	Shards: number,
	Points: number,
	Stats: { [string]: number },
	Rune: string,
	RuneBag: { [string]: number },
	PermRunes: { [string]: boolean },
	Awakened: { [string]: { [string]: boolean } },
	Mastery: { [string]: { L: number, X: number } },
	Owned: { [string]: { [string]: boolean } },
	Equip: { [string]: string },
	Abilities: { [string]: boolean },
	AuraXP: number,
	InstinctXP: number,
	Race: string,
	RaceRank: number,
	RaceCount: number,
	Side: string,
	Bounty: { [string]: number },
	Home: string,
	Sea: number,
	Quest: { Id: string, Count: number }?,
	Bosses: { [string]: number },
	Counters: { [string]: number },
	Titles: { [string]: boolean },
	Title: string,
	Boats: { [string]: boolean },
	Materials: { [string]: number },
	Timers: { [string]: number },
	Chip: string,
	Codes: { [string]: boolean },
	Settings: { [string]: any },
	Crew: string,
	Receipts: { string },
}

return {}
