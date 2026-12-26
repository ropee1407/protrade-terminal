--!strict
-- Redeem codes live on the server so nobody can read them from the client.
--   Until  UTC timestamp after which the code stops working (0 = never)
export type Code = { Until: number, Boost: string?, Seconds: number?, Gold: number?, StatReset: boolean? }

local CODES: { [string]: Code } = {
	SETSAIL = { Until = 0, Boost = "XP2", Seconds = 1200 },
	NINEREALMS = { Until = 0, Boost = "XP2", Seconds = 1200 },
	FRESHRUNES = { Until = 0, StatReset = true },
	HEARTHGOLD = { Until = 0, Gold = 5000 },
}
return table.freeze(CODES)
