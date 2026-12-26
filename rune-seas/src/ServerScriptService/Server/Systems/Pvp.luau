--!strict
-- Sides, bounty and honor.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Characters = require(script.Parent.Characters)
local Fighters = require(Server.Combat.Fighters)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local World = require(script.Parent.World)

type Fighter = Fighters.Fighter

local Pvp = {}

-- [killer UserId][victim UserId] = time of the last paid kill
local paid: { [number]: { [number]: number } } = {}

-- What a kill moves from the loser to the winner.
function Pvp.stake(killerLevel: number, victimLevel: number, victimBounty: number): number
	-- Beating someone far weaker is worth nothing.
	if killerLevel > victimLevel * 1.6 + 50 then
		return 0
	end
	local fairness = math.clamp(victimLevel / math.max(1, killerLevel), 0.4, 1.5)
	return math.floor((Game.BountyBase + victimBounty * 0.02) * fairness)
end

local function settle(victim: Fighter, killer: Fighter)
	local loser, winner = victim.Player, killer.Player
	if not loser or not winner then
		return
	end
	local loserProfile, winnerProfile = Profiles.get(loser), Profiles.get(winner)
	if not loserProfile or not winnerProfile then
		return
	end
	Progress.count(winner, "PlayerKills", 1)
	local book = paid[winner.UserId] or {}
	paid[winner.UserId] = book
	if os.clock() - (book[loser.UserId] or -math.huge) < Game.PvpRepeatSeconds then
		return
	end
	book[loser.UserId] = os.clock()
	local stake = Pvp.stake(winnerProfile.Level, loserProfile.Level, loserProfile.Bounty[loserProfile.Side])
	if stake <= 0 then
		return
	end
	winnerProfile.Bounty[winnerProfile.Side] = math.min(Game.BountyCap, winnerProfile.Bounty[winnerProfile.Side] + stake)
	loserProfile.Bounty[loserProfile.Side] = math.max(0, loserProfile.Bounty[loserProfile.Side] - math.floor(stake * 0.6))
	for player, profile in { [winner] = winnerProfile, [loser] = loserProfile } do
		Profiles.touch(player, "Bounty")
		player:SetAttribute("Bounty", profile.Bounty[profile.Side])
	end
	Net.notice(winner, if winnerProfile.Side == "Raider" then "BountyUp" else "HonorUp", { amount = stake, name = loser.DisplayName }, "Good")
	Net.notice(loser, "BountyDown", { amount = math.floor(stake * 0.6), name = winner.DisplayName }, "Bad")
end

function Pvp.init()
	Fighters.Died:Connect(function(victim: Fighter, killer: Fighter?)
		if victim.Kind == "Player" and killer and killer.Kind == "Player" then
			settle(victim, killer)
		end
	end)
	-- Leaving in the middle of a fight counts as losing it.
	Profiles.Leaving:Connect(function(player: Player)
		local fighter = Fighters.of(player)
		if fighter and fighter.TaggedBy and (fighter.TagUntil or 0) > os.clock() and not fighter.Dead then
			settle(fighter, fighter.TaggedBy :: Fighter)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		paid[player.UserId] = nil
	end)

	Net.handle("SwearSide", function(player: Player, side: any)
		local profile = Profiles.get(player)
		if not profile or (side ~= "Raider" and side ~= "Einherjar") then
			return false, "Error"
		elseif not World.near(player, "Side") then
			return false, "TooFar"
		elseif profile.Side == side then
			return false, "AlreadyOwned"
		end
		profile.Side = side
		Profiles.touch(player, "Side")
		Characters.refresh(player)
		return true, "SideSworn", { side = { "Side", side } }
	end)
end

return Pvp
