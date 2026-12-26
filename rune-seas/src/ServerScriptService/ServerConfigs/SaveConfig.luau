--!strict
-- Never rename a live store: players would lose their saves.
return table.freeze({
	StoreName = "RuneSeasPlayers",
	StudioStoreName = "RuneSeasPlayers_Studio",
	CrewStore = "RuneSeasCrews",
	BoardStores = { Level = "RuneSeasBoardLevel", Bounty = "RuneSeasBoardBounty" },
	ReceiptsKept = 100,
	BoardRefresh = 120,
	BoardSize = 25,
})
