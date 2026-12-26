--!strict
-- Robux items. An ID of 0 means "not on sale": the shop hides it and nothing breaks.
-- Paste real IDs from the Creator Dashboard; never invent one.
export type Item = { Id: number, Kind: string, Robux: number, Grant: { [string]: any } }

local PASSES: { [string]: Item } = {
	DoubleGold = { Id = 0, Kind = "Pass", Robux = 399, Grant = {} },
	DoubleMastery = { Id = 0, Kind = "Pass", Robux = 399, Grant = {} },
	SwiftBoats = { Id = 0, Kind = "Pass", Robux = 249, Grant = {} },
	RuneCompass = { Id = 0, Kind = "Pass", Robux = 699, Grant = {} },
	DeepPockets = { Id = 0, Kind = "Pass", Robux = 299, Grant = {} },
}

local PRODUCTS: { [string]: Item } = {
	XPBoost30 = { Id = 0, Kind = "Product", Robux = 49, Grant = { Boost = "XP2", Seconds = 1800 } },
	XPBoost120 = { Id = 0, Kind = "Product", Robux = 149, Grant = { Boost = "XP2", Seconds = 7200 } },
	StatReset = { Id = 0, Kind = "Product", Robux = 75, Grant = { StatReset = true } },
	Shards2500 = { Id = 0, Kind = "Product", Robux = 199, Grant = { Shards = 2500 } },
}

-- A permanent rune can always be carved again for free and can never be traded.
local PERMANENT: { [string]: { Id: number, Robux: number } } = {
	Ullr = { Id = 0, Robux = 50 }, Bragi = { Id = 0, Robux = 75 }, Sif = { Id = 0, Robux = 100 }, Eir = { Id = 0, Robux = 150 },
	Njord = { Id = 0, Robux = 300 }, Ran = { Id = 0, Robux = 375 }, Vidar = { Id = 0, Robux = 450 }, Forseti = { Id = 0, Robux = 550 },
	Skadi = { Id = 0, Robux = 750 }, Freyr = { Id = 0, Robux = 850 }, Heimdall = { Id = 0, Robux = 1000 }, Huginn = { Id = 0, Robux = 1100 },
	Tyr = { Id = 0, Robux = 1300 }, Freyja = { Id = 0, Robux = 1450 }, Baldr = { Id = 0, Robux = 1600 }, Surtr = { Id = 0, Robux = 1750 }, Hel = { Id = 0, Robux = 1900 },
	Loki = { Id = 0, Robux = 2100 }, Jormungandr = { Id = 0, Robux = 2300 }, Fenrir = { Id = 0, Robux = 2450 }, Odin = { Id = 0, Robux = 2650 }, Thor = { Id = 0, Robux = 2900 },
}

return table.freeze({
	Passes = PASSES,
	PassOrder = { "DoubleGold", "DoubleMastery", "SwiftBoats", "RuneCompass", "DeepPockets" },
	Products = PRODUCTS,
	ProductOrder = { "XPBoost30", "XPBoost120", "StatReset", "Shards2500" },
	Permanent = PERMANENT,
	SwiftBoatSpeed = 1.3,
})
