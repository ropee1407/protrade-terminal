--!strict
-- Boats and what the open sea throws at them.
export type Boat = { Id: string?, Price: number, Level: number, Speed: number, Health: number, Seats: number, Size: Vector3, Color: Color3, Sail: Color3, Order: number }

local BOATS: { [string]: Boat } = {
	Faering = { Price = 300, Level = 1, Speed = 62, Health = 500, Seats = 2, Size = Vector3.new(8, 3, 20), Color = Color3.fromRGB(135, 95, 60), Sail = Color3.fromRGB(225, 215, 190), Order = 1 },
	Karve = { Price = 6000, Level = 30, Speed = 82, Health = 1600, Seats = 4, Size = Vector3.new(11, 4, 32), Color = Color3.fromRGB(110, 75, 48), Sail = Color3.fromRGB(180, 65, 55), Order = 2 },
	Snekkja = { Price = 60000, Level = 150, Speed = 104, Health = 5200, Seats = 5, Size = Vector3.new(12, 4, 42), Color = Color3.fromRGB(85, 60, 45), Sail = Color3.fromRGB(70, 100, 140), Order = 3 },
	Drakkar = { Price = 900000, Level = 700, Speed = 128, Health = 21000, Seats = 6, Size = Vector3.new(15, 5, 54), Color = Color3.fromRGB(55, 48, 52), Sail = Color3.fromRGB(215, 170, 70), Order = 4 },
}
for id, boat in BOATS do
	boat.Id = id
end

return table.freeze({
	Boats = BOATS,
	BoatOrder = { "Faering", "Karve", "Snekkja", "Drakkar" },
	Turn = 1.1,
	SummonReach = 60,
	-- Sea events are rolled for boats that are this far from any shore.
	OpenWater = 160,
	RollSeconds = 75,
	Danger = { 1200, 1900, 2600 }, -- distance from the sea centre for danger 1, 2, 3
	Events = {
		{ Id = "Nykr", Mob = "Nykr", Count = 3, Weight = { 50, 45, 35, 30 }, Shards = 15, Seconds = 180 },
		{ Id = "Longship", Mob = "RaiderLongship", Count = 1, Weight = { 35, 40, 40, 35 }, Shards = 60, Seconds = 240 },
		{ Id = "Hafgufa", Mob = "Hafgufa", Count = 1, Weight = { 0, 10, 25, 35 }, Shards = 250, Seconds = 420, Level = 100 },
	},
	-- Nothing happens this often even when a roll comes up.
	Calm = 0.35,
	DangerLevels = 40, -- monster levels added per danger step
	-- Wandering champion
	Wanted = { EverySeconds = 900, FirstSeconds = 240, StaySeconds = 600, Shards = 120, Gold = 4 },
})
