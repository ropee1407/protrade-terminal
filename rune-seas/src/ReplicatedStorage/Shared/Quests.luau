--!strict
-- Quests are derived from the camps on each island: one per monster, one per boss.
local Configs = script.Parent.Parent.Configs
local Game = require(Configs.GameConfig)
local Islands = require(Configs.IslandConfig)
local Mobs = require(Configs.MobConfig)

export type Quest = { Id: string, Island: string, Mob: string, Level: number, Need: number, Boss: boolean }

local Quests = { All = {} :: { [string]: Quest }, ByIsland = {} :: { [string]: { Quest } } }

for _, islandId in Islands.Order do
	local list: { Quest } = {}
	for _, camp in Islands.Islands[islandId].Camps do
		local mob = Mobs.Mobs[camp.Mob]
		local quest: Quest = {
			Id = camp.Mob,
			Island = islandId,
			Mob = camp.Mob,
			Level = mob.Level,
			Need = if mob.Boss then 1 else Game.QuestKills,
			Boss = mob.Boss == true,
		}
		table.insert(list, quest)
		Quests.All[quest.Id] = quest
	end
	table.sort(list, function(a: Quest, b: Quest)
		return a.Level < b.Level
	end)
	Quests.ByIsland[islandId] = list
end

-- The best normal quest for a level inside one sea; used by the HUD hint and the bots.
function Quests.best(level: number, sea: number): Quest?
	local best: Quest? = nil
	for _, quest in Quests.All do
		if not quest.Boss and quest.Level <= level and Islands.Islands[quest.Island].Sea == sea then
			if not best or quest.Level > best.Level then
				best = quest
			end
		end
	end
	return best
end

return Quests
