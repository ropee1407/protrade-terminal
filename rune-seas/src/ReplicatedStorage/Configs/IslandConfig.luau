--!strict
-- Three seas, fifteen islands. The land itself is computed from these numbers by
-- Shared/Land.luau, so the server, the client and the tests agree on every height.
-- Angles are degrees; distances are studs from the island centre.
local Types = require(script.Parent.Parent.Shared.Types)

type Island = Types.Island
type Camp = Types.Camp

local function camp(mob: string, angle: number, distance: number, radius: number, height: number, count: number): Camp
	return { Mob = mob, Angle = angle, Distance = distance, Radius = radius, Height = height, Count = count }
end

local function town(angle: number, distance: number, radius: number, height: number)
	return { Angle = angle, Distance = distance, Radius = radius, Height = height }
end

local ISLANDS: { [string]: Island } = {
	-- Midgard Sea, levels 1-700 ---------------------------------------------
	Hearthhaven = {
		Sea = 1, X = 0, Z = 0, Radius = 270, Biome = "Meadow", Level = 1, Seed = 11, Peak = 70, PeakAngle = 200,
		Town = town(20, 110, 70, 12), Dock = 20,
		Camps = { camp("StrayRaider", 120, 125, 42, 16, 7), camp("ShoreWolf", 275, 145, 42, 14, 7) },
		Npcs = { "Quest", "Dealer", "Gacha", "Smith", "Shipwright", "Side", "Fletcher" },
	},
	Thornwood = {
		Sea = 1, X = 1150, Z = -520, Radius = 285, Biome = "Forest", Level = 15, Seed = 23, Peak = 85, PeakAngle = 330,
		Town = town(180, 175, 52, 11), Dock = 180,
		Camps = { camp("ThornBoar", 90, 130, 44, 18, 7), camp("WoodTroll", 235, 110, 44, 22, 7), camp("MossTroll", 330, 95, 46, 34, 1) },
		Npcs = { "Quest", "Smith", "Shipwright", "Tailor" },
	},
	Saltgrave = {
		Sea = 1, X = 520, Z = -1750, Radius = 280, Biome = "Harbor", Level = 50, Seed = 31, Peak = 60, PeakAngle = 80,
		Town = town(90, 160, 66, 10), Dock = 90,
		Camps = { camp("HarborRaider", 200, 130, 44, 13, 7), camp("AxeReaver", 315, 125, 44, 18, 7), camp("SkeggiCaptain", 262, 185, 44, 12, 1) },
		Npcs = { "Quest", "Dealer", "Smith", "Fletcher", "Shipwright", "GlimaMaster", "Tailor", "Gacha" },
	},
	Frostmere = {
		Sea = 1, X = -1050, Z = -1500, Radius = 310, Biome = "Snow", Level = 90, Seed = 47, Peak = 120, PeakAngle = 250,
		Town = town(45, 185, 58, 12), Dock = 45,
		Camps = { camp("FrostDraugr", 130, 150, 46, 18, 7), camp("SnowStalker", 335, 150, 46, 26, 7), camp("HrimPale", 200, 120, 50, 44, 1) },
		Npcs = { "Quest", "Ability", "FrostMaster", "Fletcher", "Shipwright", "Tailor" },
	},
	Emberdeep = {
		Sea = 1, X = -2000, Z = -120, Radius = 310, Biome = "Volcanic", Level = 150, Seed = 59, Peak = 150, PeakAngle = 100,
		Town = town(0, 195, 56, 12), Dock = 0,
		Camps = { camp("CinderDwarf", 300, 150, 46, 20, 7), camp("MagmaGolem", 205, 150, 46, 24, 7), camp("ForgeTyrant", 130, 130, 50, 48, 1) },
		Npcs = { "Quest", "Smith", "Fletcher", "Shipwright", "Dealer" },
	},
	Barrowfen = {
		Sea = 1, X = -1150, Z = 1350, Radius = 300, Biome = "Marsh", Level = 250, Seed = 67, Peak = 45, PeakAngle = 160,
		Town = town(320, 185, 54, 9), Dock = 320,
		Camps = { camp("BarrowDraugr", 60, 135, 46, 10, 7), camp("FenWitch", 215, 150, 46, 12, 6), camp("BarrowKing", 140, 125, 50, 26, 1) },
		Npcs = { "Quest", "Shipwright", "Gacha" },
	},
	Skybough = {
		Sea = 1, X = 700, Z = 1600, Radius = 285, Biome = "Sky", Level = 350, Seed = 73, Peak = 70, PeakAngle = 270, Base = 420,
		Town = town(90, 150, 56, 14), Dock = 270,
		Camps = { camp("BoughWarden", 200, 140, 46, 20, 7), camp("Stormwing", 335, 140, 46, 22, 6), camp("ThunderHerald", 268, 130, 48, 44, 1) },
		Npcs = { "Quest", "Seer", "StormMaster", "Dealer" },
	},
	DrownedBastion = {
		Sea = 1, X = 2250, Z = 950, Radius = 330, Biome = "Ruins", Level = 500, Seed = 83, Peak = 55, PeakAngle = 30,
		Town = town(210, 205, 56, 10), Dock = 210,
		Camps = { camp("TideThrall", 120, 150, 48, 10, 7), camp("DrownedKnight", 315, 155, 48, 14, 7), camp("DeepJarl", 30, 150, 54, 30, 1) },
		Npcs = { "Quest", "Shipwright", "SeaGuide", "Gacha" },
	},
	-- Jotun Sea, levels 700-1500 ----------------------------------------------
	Rimehold = {
		Sea = 2, X = 14000, Z = 0, Radius = 330, Biome = "Snow", Level = 700, Seed = 97, Peak = 130, PeakAngle = 180,
		Town = town(20, 160, 78, 14), Dock = 20,
		Camps = { camp("RimeMarauder", 110, 165, 48, 18, 7), camp("JotunWhelp", 270, 165, 50, 26, 6), camp("Rimelord", 200, 150, 54, 50, 1) },
		Npcs = { "Quest", "Dealer", "Gacha", "Smith", "Shipwright", "SeaGuide", "RaidSage", "RaceElder", "EinherjarMaster", "Ability" },
	},
	Ironwood = {
		Sea = 2, X = 15600, Z = -950, Radius = 330, Biome = "DarkForest", Level = 850, Seed = 101, Peak = 90, PeakAngle = 60,
		Town = town(160, 210, 56, 12), Dock = 160,
		Camps = { camp("WolfKin", 260, 160, 50, 18, 7), camp("IronHuntress", 340, 160, 50, 20, 6), camp("IronMatriarch", 70, 145, 54, 42, 1) },
		Npcs = { "Quest", "Shipwright", "WolfMaster", "Gacha" },
	},
	ShatteredBifrost = {
		Sea = 2, X = 14300, Z = -2200, Radius = 320, Biome = "Crystal", Level = 1050, Seed = 109, Peak = 110, PeakAngle = 270,
		Town = town(90, 205, 56, 12), Dock = 90,
		Camps = { camp("PrismSentinel", 185, 155, 50, 22, 7), camp("BifrostShade", 0, 160, 50, 24, 6), camp("FallenWatchman", 285, 145, 54, 52, 1) },
		Npcs = { "Quest", "Shipwright", "Dealer" },
	},
	Niflhaven = {
		Sea = 2, X = 12250, Z = -800, Radius = 330, Biome = "Mist", Level = 1250, Seed = 113, Peak = 80, PeakAngle = 120,
		Town = town(0, 215, 56, 11), Dock = 0,
		Camps = { camp("MistWraith", 260, 160, 50, 14, 6), camp("HelHound", 180, 170, 50, 16, 7), camp("MistGatekeeper", 100, 145, 54, 36, 1) },
		Npcs = { "Quest", "Shipwright", "SeaGuide", "Gacha" },
	},
	-- Ragnarok Sea, levels 1500-2500 --------------------------------------------
	Emberwake = {
		Sea = 3, X = -14000, Z = 0, Radius = 340, Biome = "Volcanic", Level = 1500, Seed = 127, Peak = 150, PeakAngle = 180,
		Town = town(20, 170, 76, 14), Dock = 20,
		Camps = { camp("AshBerserker", 110, 170, 50, 20, 7), camp("SootGiant", 270, 170, 52, 24, 6), camp("AshenWarlord", 195, 155, 56, 54, 1) },
		Npcs = { "Quest", "Dealer", "Gacha", "Smith", "Fletcher", "Shipwright", "SeaGuide", "NornAltar", "RaidSage" },
	},
	SerpentReef = {
		Sea = 3, X = -12500, Z = 1200, Radius = 330, Biome = "Reef", Level = 1750, Seed = 131, Peak = 60, PeakAngle = 220,
		Town = town(330, 210, 56, 9), Dock = 330,
		Camps = { camp("ScaleCultist", 60, 160, 50, 11, 6), camp("ReefSerpentkin", 160, 165, 50, 13, 7), camp("VenomOracle", 240, 150, 56, 32, 1) },
		Npcs = { "Quest", "Shipwright", "Gacha" },
	},
	Vigrid = {
		Sea = 3, X = -15800, Z = -1100, Radius = 360, Biome = "Battlefield", Level = 2000, Seed = 139, Peak = 100, PeakAngle = 140,
		Town = town(40, 230, 58, 12), Dock = 40,
		Camps = { camp("FallenEinherjar", 320, 180, 54, 18, 7), camp("MuspelVanguard", 230, 180, 54, 22, 7), camp("MuspelFlamebearer", 135, 165, 60, 46, 1) },
		Npcs = { "Quest", "Shipwright", "Dealer" },
	},
}

for id, island in ISLANDS do
	island.Id = id
end

return table.freeze({
	Islands = ISLANDS,
	Order = {
		"Hearthhaven", "Thornwood", "Saltgrave", "Frostmere", "Emberdeep", "Barrowfen", "Skybough", "DrownedBastion",
		"Rimehold", "Ironwood", "ShatteredBifrost", "Niflhaven",
		"Emberwake", "SerpentReef", "Vigrid",
	},
	Seas = {
		{ Id = "Midgard", X = 100, Z = 0, Level = 1, Home = "Hearthhaven" },
		{ Id = "Jotun", X = 14000, Z = -800, Level = 700, Home = "Rimehold", Boss = "DeepJarl" },
		{ Id = "Ragnarok", X = -14100, Z = 0, Level = 1500, Home = "Emberwake", Boss = "MistGatekeeper" },
	},
	-- The islet under a floating island, and the wind lift between them.
	Islet = { Radius = 85, Height = 9 },
})
