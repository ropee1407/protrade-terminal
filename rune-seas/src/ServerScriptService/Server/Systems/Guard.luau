--!strict
-- A calm check on movement. Clients own their bodies, so speed cannot be blocked,
-- only noticed: someone who keeps outrunning every legal speed is put back.
local Server = script.Parent.Parent
local Fighters = require(Server.Combat.Fighters)

local Guard = {}

local STEP = 0.5
local STRIKES = 3

type Track = { Position: Vector3, Strikes: number, Safe: Vector3 }
local tracks: { [Player]: Track } = {}

-- The fastest a player may legally go right now, in studs per second.
local function limit(fighter: Fighters.Fighter): number
	local humanoid = fighter.Humanoid
	local walk = if humanoid then humanoid.WalkSpeed else 26
	local travel = if fighter.Travel then (fighter.Travel :: any).Speed else 0
	return math.max(walk, travel, 30) * 1.6 + 45
end

function Guard.start()
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		tracks[player] = nil
	end)
	while true do
		task.wait(STEP)
		local now = os.clock()
		for player, fighter in Fighters.Players do
			local root = fighter.Root
			local humanoid = fighter.Humanoid
			if root and humanoid and Fighters.alive(fighter) then
				local position = root.Position
				local track = tracks[player]
				local excused = (fighter.MotionUntil or 0) + 0.5 > now or humanoid.SeatPart ~= nil
				if not track or excused then
					tracks[player] = { Position = position, Strikes = 0, Safe = position }
				else
					-- Falling is always fine; only sideways distance is judged.
					local moved = Vector3.new(position.X - track.Position.X, 0, position.Z - track.Position.Z).Magnitude / STEP
					if moved > limit(fighter) then
						track.Strikes += 1
						if track.Strikes >= STRIKES then
							root.CFrame = CFrame.new(track.Safe)
							position = track.Safe
							track.Strikes = 0
						end
					else
						track.Strikes = math.max(0, track.Strikes - 0.25)
						if track.Strikes == 0 then
							track.Safe = position
						end
					end
					track.Position = position
				end
			else
				tracks[player] = nil
			end
		end
	end
end

return Guard
