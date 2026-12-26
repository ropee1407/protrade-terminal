--!strict
-- Boats: buying, calling them to a pier, driving rights, damage, and sailing
-- from one sea to the next. The driver's client moves the boat (Client/Sailing).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Characters = require(script.Parent.Characters)
local Fighters = require(Server.Combat.Fighters)
local Figures = require(ReplicatedStorage.Shared.Figures)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Money = require(ReplicatedStorage.Configs.MonetizationConfig)
local Net = require(Server.Net)
local Passes = require(Server.Passes)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local Sea = require(ReplicatedStorage.Configs.SeaConfig)
local World = require(script.Parent.World)

export type Boat = { Owner: Player, Id: string, Model: Model, Root: BasePart, Health: number, MaxHealth: number, Last: Vector3, Driver: Player? }

local Boats = {
	Active = {} :: { [Player]: Boat },
}

local function weld(root: BasePart, part: BasePart)
	local joint = Instance.new("WeldConstraint")
	joint.Part0 = root
	joint.Part1 = part
	joint.Parent = part
end

local function build(player: Player, id: string, place: CFrame): Boat
	local info = Sea.Boats[id]
	local model = Instance.new("Model")
	model.Name = "Boat"
	local size = info.Size

	-- Everything hangs on one simple deck part, which is also the collision shape.
	local root = Instance.new("Part")
	root.Name = "Deck"
	root.Size = Vector3.new(size.X * 0.8, 1, size.Z * 0.82)
	root.CFrame = place * CFrame.new(0, 0.5, 0)
	root.Color = info.Color
	root.Material = Enum.Material.WoodPlanks
	root.CustomPhysicalProperties = PhysicalProperties.new(0.5, 0.6, 0)
	root.Anchored = true
	root.Parent = model
	model.PrimaryPart = root

	for side = -1, 1, 2 do
		local rail = Instance.new("Part")
		rail.Name = "Rail"
		rail.Size = Vector3.new(0.6, size.Y * 0.8, size.Z * 0.8)
		rail.CFrame = place * CFrame.new(side * size.X * 0.42, size.Y * 0.4 + 0.5, 0)
		rail.Transparency = 1
		rail.Massless = true
		rail.Parent = model
		weld(root, rail)
	end
	for _, spec in Figures.hull(size, info.Color, info.Sail) do
		local part = Figures.part(spec, 1)
		part.Name = "Hull"
		part.Massless = true
		part.CFrame = place * spec.Offset
		part.Parent = model
		weld(root, part)
	end

	local helm = Instance.new("VehicleSeat")
	helm.Name = "Helm"
	helm.Size = Vector3.new(2, 0.8, 2)
	helm.CFrame = place * CFrame.new(0, 1.5, size.Z * 0.33)
	helm.Color = info.Sail
	helm.Material = Enum.Material.Fabric
	helm.HeadsUpDisplay = false
	helm.MaxSpeed = 0
	helm.Torque = 0
	helm.Massless = true
	helm.Parent = model
	weld(root, helm)
	for index = 1, info.Seats - 1 do
		local seat = Instance.new("Seat")
		seat.Name = "Bench"
		seat.Size = Vector3.new(1.8, 0.7, 1.8)
		seat.CFrame = place * CFrame.new(if index % 2 == 0 then -size.X * 0.2 else size.X * 0.2, 1.4, size.Z * (0.16 - math.floor((index - 1) / 2) * 0.17))
		seat.Color = info.Color:Lerp(Color3.new(0, 0, 0), 0.3)
		seat.Material = Enum.Material.Wood
		seat.Massless = true
		seat.Parent = model
		weld(root, seat)
	end

	local boat: Boat = { Owner = player, Id = id, Model = model, Root = root, Health = info.Health, MaxHealth = info.Health, Last = root.Position }
	local speed = info.Speed * (if Passes.has(player, "SwiftBoats") then Money.SwiftBoatSpeed else 1)
	model:SetAttribute("Speed", speed)
	model:SetAttribute("Owner", player.Name)
	model:SetAttribute("Health", 1)
	helm:GetPropertyChangedSignal("Occupant"):Connect(function()
		local occupant = helm.Occupant
		local driver = occupant and Players:GetPlayerFromCharacter(occupant.Parent :: Model)
		boat.Driver = driver
		if driver then
			root.Anchored = false
			root:SetNetworkOwner(driver)
		elseif root.Parent then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			root.Anchored = true
		end
	end)
	model.Parent = workspace
	return boat
end

function Boats.sink(player: Player)
	local boat = Boats.Active[player]
	if boat then
		Boats.Active[player] = nil
		boat.Model:Destroy()
	end
end

-- The boat a player is aboard, if any.
function Boats.under(player: Player): Boat?
	local fighter = Fighters.of(player)
	local seat = fighter and fighter.Humanoid and fighter.Humanoid.SeatPart
	if not seat then
		return nil
	end
	for _, boat in Boats.Active do
		if seat:IsDescendantOf(boat.Model) then
			return boat
		end
	end
	return nil
end

function Boats.hurt(boat: Boat, amount: number)
	boat.Health -= amount
	boat.Model:SetAttribute("Health", math.clamp(boat.Health / boat.MaxHealth, 0, 1))
	if boat.Health <= 0 then
		Net.near(boat.Root.Position, 400, "Fx", "Wreck", boat.Root.Position)
		Net.notice(boat.Owner, "BoatSunk", nil, "Bad")
		Boats.sink(boat.Owner)
	end
end

-- Beside the pier head, bow to the open sea. Neighbours get their own berth, and
-- one that would lie on a sandbank moves further out.
function Boats.berth(islandId: string, userId: number, width: number): (Vector3, Vector3)
	local island = Islands.Islands[islandId]
	local pier, seaward = Land.pier(island)
	local side = if userId % 2 == 0 then 1 else -1
	local spot = pier + seaward * (62 + userId % 3 * 26) + Vector3.new(-seaward.Z, 0, seaward.X) * side * (26 + width / 2)
	while Boats.depth(islandId, spot) > -5 do
		spot += seaward * 12
	end
	return Vector3.new(spot.X, 0.4, spot.Z), seaward
end

-- Height of the sea floor under a point (negative = deep).
function Boats.depth(islandId: string, spot: Vector3): number
	local island = Islands.Islands[islandId]
	local dx, dz = spot.X - island.X, spot.Z - island.Z
	return if island.Base then Land.isletHeight(dx, dz) else Land.relative(island, dx, dz)
end

function Boats.summon(player: Player, id: string): (boolean, string)
	local profile = Profiles.get(player)
	local islandId = World.near(player, "Shipwright")
	if not profile or not Sea.Boats[id] then
		return false, "Error"
	elseif not islandId then
		return false, "TooFar"
	elseif not profile.Boats[id] then
		return false, "Error"
	end
	Boats.sink(player)
	local spot, seaward = Boats.berth(islandId, player.UserId, Sea.Boats[id].Size.X)
	Boats.Active[player] = build(player, id, CFrame.lookAt(spot, spot + seaward))
	return true, "BoatReady"
end

function Boats.init()
	Net.handle("BuyBoat", function(player: Player, id: any)
		local profile = Profiles.get(player)
		local info = if type(id) == "string" then Sea.Boats[id] else nil
		if not profile or not info then
			return false, "Error"
		elseif not World.near(player, "Shipwright") then
			return false, "TooFar"
		elseif profile.Boats[id] then
			return false, "AlreadyOwned"
		elseif profile.Level < info.Level then
			return false, "NeedLevel", { level = info.Level }
		elseif not Progress.pay(player, info.Price) then
			return false, "NoGold"
		end
		profile.Boats[id] = true
		Profiles.touch(player, "Boats")
		Boats.summon(player, id)
		return true, "Bought", { item = { "Boat", id } }
	end)
	Net.handle("CallBoat", function(player: Player, id: any)
		if type(id) ~= "string" then
			return false, "Error"
		end
		return Boats.summon(player, id)
	end, 1, 2)

	World.travel = function(player: Player, index: any): (boolean, any, any?)
		local profile = Profiles.get(player)
		local sea = if type(index) == "number" then (Islands.Seas :: { any })[index] else nil
		if not profile or not sea then
			return false, "Error"
		elseif not World.near(player, "SeaGuide") then
			return false, "TooFar"
		elseif profile.Level < sea.Level then
			return false, "NeedLevel", { level = sea.Level }
		elseif sea.Boss and (profile.Bosses[sea.Boss] or 0) < 1 then
			return false, "NeedBoss", { boss = { "Mob", sea.Boss } }
		end
		Boats.sink(player)
		profile.Sea = index
		profile.Home = sea.Home
		Profiles.touch(player, "Sea", "Home")
		task.spawn(Characters.teleport, player, Characters.spawnPoint(profile))
		return true, "Arrived", { sea = { "Sea", sea.Id } }
	end

	Players.PlayerRemoving:Connect(Boats.sink)
end

-- Distance sailed feeds a title.
function Boats.start()
	while true do
		task.wait(2)
		for _, boat in Boats.Active do
			local position = boat.Root.Position
			local moved = (position - boat.Last).Magnitude
			boat.Last = position
			if boat.Driver and moved > 5 and moved < 600 then
				Progress.count(boat.Driver, "Sailed", math.floor(moved))
			end
		end
	end
end

return Boats
