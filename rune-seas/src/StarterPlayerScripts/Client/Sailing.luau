--!strict
-- Drives the boat this player steers. The server hands the helmsman control of the
-- hull and checks its speed.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = require(ReplicatedStorage.Configs.GameConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Motion = require(script.Parent.Motion)
local Sea = require(ReplicatedStorage.Configs.SeaConfig)
local Spark = require(script.Parent.Spark)

local Sailing = {}

local FOAM = Color3.fromRGB(225, 240, 250)
local speed = 0
local spin = 0
local nextFoam = 0

-- Height of the sea floor: positive is land.
local function floorAt(spot: Vector3): number
	local island, away = Land.nearest(spot)
	if away > 60 then
		return -24
	end
	local dx, dz = spot.X - island.X, spot.Z - island.Z
	return if island.Base then Land.isletHeight(dx, dz) else Land.relative(island, dx, dz)
end
Sailing.floorAt = floorAt

function Sailing.boat(): (Model?, VehicleSeat?)
	local humanoid = Motion.humanoid()
	local seat = humanoid and humanoid.SeatPart
	if seat and seat.Name == "Helm" and seat:IsA("VehicleSeat") then
		return seat:FindFirstAncestorOfClass("Model"), seat
	end
	return nil, nil
end

local function step(delta: number)
	local model, helm = Sailing.boat()
	local deck = model and model.PrimaryPart
	if not model or not helm or not deck then
		speed, spin = 0, 0
		return
	end
	local top = (model:GetAttribute("Speed") :: number?) or 60
	local throttle, wheel = helm.ThrottleFloat, helm.SteerFloat
	speed += (throttle * (if throttle < 0 then top * 0.35 else top) - speed) * math.min(1, 1.3 * delta)
	-- A boat turns best with some way on.
	local bite = math.clamp(math.abs(speed) / (top * 0.35), 0.25, 1)
	spin += (-wheel * Sea.Turn * bite - spin) * math.min(1, 4 * delta)

	local look = deck.CFrame.LookVector
	local heading = Vector3.new(look.X, 0, look.Z)
	heading = if heading.Magnitude > 0.01 then heading.Unit else Vector3.new(0, 0, -1)
	local half = deck.Size.Z / 2
	local bow = deck.Position + heading * (half + 6)
	local stern = deck.Position - heading * (half + 6)
	if speed > 0 and floorAt(bow) > -3 or speed < 0 and floorAt(stern) > -3 then
		speed = 0
	end
	local now = os.clock()
	local height = Game.SeaLevel + 0.9 + math.sin(now * 1.3) * 0.22
	local up = math.clamp((height - deck.Position.Y) * 6, -30, 30)
	deck.AssemblyLinearVelocity = heading * speed + Vector3.new(0, up, 0)
	-- Turn, and lean back to upright with a slight roll into the curve.
	local wanted = (Vector3.yAxis + deck.CFrame.RightVector * -spin * 0.09 + heading * math.sin(now * 1.1) * 0.012).Unit
	local tilt = deck.CFrame.UpVector:Cross(wanted)
	deck.AssemblyAngularVelocity = tilt * 7 + Vector3.new(0, spin, 0)

	if now > nextFoam and math.abs(speed) > 12 then
		nextFoam = now + 0.09
		for side = -1, 1, 2 do
			local spot = deck.Position + heading * half * 0.8 + deck.CFrame.RightVector * side * deck.Size.X * 0.5
			local start = CFrame.new(spot.X, Game.SeaLevel + 0.1, spot.Z)
			Spark.paint({ Shape = "Ball", Color = FOAM, Material = Enum.Material.SmoothPlastic, From = start, To = start + deck.CFrame.RightVector * side * 9 - heading * 14, Size = Vector3.new(2, 0.6, 3), Grow = Vector3.new(6, 0.3, 9), Life = 1.1, Clear = 0.35 })
		end
	end
end

function Sailing.start()
	RunService.Heartbeat:Connect(step)
end

return Sailing
