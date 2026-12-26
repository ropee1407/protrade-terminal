--!strict
-- Moves the local character: dashes, leaps, shoves, air jumps, flight, gliding
-- and walking on water. The server checks speed, distance, energy and cooldowns.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Game = require(ReplicatedStorage.Configs.GameConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Link = require(script.Parent.Link)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Signal = require(ReplicatedStorage.Shared.Signal)

local player = Players.LocalPlayer

local Motion = {
	-- (kind, from, direction) for trails and sounds
	Moved = Signal.new(),
	DashReady = 0,
	-- Held on phones to rise while flying.
	Rise = false,
}

type Drive = { Velocity: (t: number) -> Vector3, Until: number, From: number }
local drive: Drive? = nil
local thrust: LinearVelocity? = nil
local steer: AlignOrientation? = nil
local jumps = 0
local faceUntil = 0
local plank: BasePart? = nil

function Motion.root(): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

function Motion.humanoid(): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

function Motion.alive(): boolean
	local humanoid = Motion.humanoid()
	return humanoid ~= nil and humanoid.Health > 0 and Motion.root() ~= nil
end

local function flat(vector: Vector3): Vector3
	local result = Vector3.new(vector.X, 0, vector.Z)
	return if result.Magnitude > 0.01 then result.Unit else Vector3.new(0, 0, -1)
end

-- Constraints that push the character; made once per body, off until needed.
local function gear(root: BasePart): (LinearVelocity, AlignOrientation)
	if thrust and steer and thrust.Parent == root then
		return thrust, steer
	end
	local grip = Instance.new("Attachment")
	grip.Name = "MotionGrip"
	grip.Parent = root
	local push = Instance.new("LinearVelocity")
	push.Attachment0 = grip
	push.ForceLimitsEnabled = false
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.Enabled = false
	push.Parent = root
	local turn = Instance.new("AlignOrientation")
	turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
	turn.Attachment0 = grip
	turn.RigidityEnabled = false
	turn.Responsiveness = 40
	turn.MaxTorque = 1e7
	turn.Enabled = false
	turn.Parent = root
	thrust, steer = push, turn
	return push, turn
end

local function run(seconds: number, velocity: (t: number) -> Vector3)
	local now = os.clock()
	drive = { Velocity = velocity, From = now, Until = now + seconds }
end

function Motion.dash(direction: Vector3, distance: number, seconds: number)
	local way = flat(direction)
	run(seconds, function(t)
		-- Fast out of the gate, softer at the end; the average is distance / seconds.
		return way * distance / seconds * (1.35 - 0.7 * t)
	end)
end

function Motion.leap(direction: Vector3, distance: number, seconds: number, height: number)
	local way = flat(direction)
	run(seconds, function(t)
		return way * distance / seconds + Vector3.new(0, 4 * height / seconds * (1 - 2 * t), 0)
	end)
end

-- Turns the body towards a point for a moment, so attacks look aimed.
function Motion.face(point: Vector3)
	local root, humanoid = Motion.root(), Motion.humanoid()
	if not root or not humanoid or humanoid.SeatPart or player:GetAttribute("Travel") then
		return
	end
	local offset = Vector3.new(point.X - root.Position.X, 0, point.Z - root.Position.Z)
	if offset.Magnitude < 1 then
		return
	end
	humanoid.AutoRotate = false
	faceUntil = os.clock() + 0.3
	root.CFrame = CFrame.lookAt(root.Position, root.Position + offset)
end

-- Q: the short dodge everyone has.
function Motion.quickDash(): boolean
	local root, humanoid = Motion.root(), Motion.humanoid()
	local now = os.clock()
	if not root or not humanoid or humanoid.Health <= 0 or humanoid.SeatPart or now < Motion.DashReady or player:GetAttribute("Stunned") then
		return false
	end
	if ((player:GetAttribute("Energy") :: number?) or 0) < Shop.Dash.Energy then
		Link.Toast:Fire("NoEnergy", nil, "Bad")
		return false
	end
	Motion.DashReady = now + Shop.Dash.Cooldown
	local way = if humanoid.MoveDirection.Magnitude > 0.1 then humanoid.MoveDirection else root.CFrame.LookVector
	Motion.dash(way, Shop.Dash.Distance, 0.2)
	Motion.Moved:Fire("Dash", root.Position, way)
	Link.act(0, "Dash", root.Position)
	return true
end

-- Space in the air.
function Motion.airJump()
	local root, humanoid = Motion.root(), Motion.humanoid()
	if not root or not humanoid or humanoid.SeatPart or player:GetAttribute("Travel") or player:GetAttribute("Stunned") then
		return
	end
	local state = humanoid:GetState()
	if state ~= Enum.HumanoidStateType.Freefall and state ~= Enum.HumanoidStateType.Jumping then
		return
	end
	if root.AssemblyLinearVelocity.Y > Game.JumpPower * 0.45 then
		return
	end
	local most = (player:GetAttribute("Jumps") :: number?) or 0
	if jumps >= most or ((player:GetAttribute("Energy") :: number?) or 0) < Shop.Leap.Energy then
		return
	end
	jumps += 1
	local velocity = root.AssemblyLinearVelocity
	root.AssemblyLinearVelocity = Vector3.new(velocity.X, Game.JumpPower * 1.05, velocity.Z)
	Motion.Moved:Fire("Leap", root.Position - Vector3.new(0, 3, 0), Vector3.yAxis)
	Link.act(0, "Leap", root.Position)
end

-- Height of whatever is under a point: ground or sea.
local function surface(position: Vector3): number
	local island, away = Land.nearest(position)
	local ground = if away < 40 then Land.height(island, position.X, position.Z) else nil
	return math.max(ground or Game.SeaLevel, Game.SeaLevel)
end

-- Where the player wants to fly, from the stick or keys and the camera.
local function flight(root: BasePart, humanoid: Humanoid, speed: number, glide: boolean): Vector3
	local camera = workspace.CurrentCamera
	local wish = humanoid.MoveDirection
	if not camera then
		return Vector3.zero
	end
	if glide then
		local target = surface(root.Position + wish * speed * 0.12) + 3.4
		local up = math.clamp((target - root.Position.Y) * 7, -70, 110)
		return wish * speed + Vector3.new(0, up, 0)
	end
	local ahead = flat(camera.CFrame.LookVector)
	local side = camera.CFrame.RightVector
	local forward = wish:Dot(ahead)
	local velocity = (camera.CFrame.LookVector * forward + side * wish:Dot(side)) * speed
	if Motion.Rise or UserInputService:IsKeyDown(Enum.KeyCode.Space) then
		velocity += Vector3.new(0, speed * 0.6, 0)
	elseif UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
		velocity -= Vector3.new(0, speed * 0.6, 0)
	end
	-- Never under the sea.
	if root.Position.Y < Game.SeaLevel + 6 and velocity.Y < 0 then
		velocity = Vector3.new(velocity.X, 0, velocity.Z)
	end
	return velocity
end

local flying = false

local function endFlight(humanoid: Humanoid)
	flying = false
	humanoid.PlatformStand = false
	if steer then
		steer.Enabled = false
	end
end

local function step(_: number, _delta: number)
	local root, humanoid = Motion.root(), Motion.humanoid()
	if not root or not humanoid or humanoid.Health <= 0 then
		drive = nil
		flying = false
		return
	end
	local push, turn = gear(root)
	local now = os.clock()
	if faceUntil > 0 and now > faceUntil then
		faceUntil = 0
		humanoid.AutoRotate = true
	end
	if humanoid.FloorMaterial ~= Enum.Material.Air then
		jumps = 0
	end

	local travel = player:GetAttribute("Travel")
	if travel and not humanoid.SeatPart then
		if not flying then
			flying = true
			humanoid.PlatformStand = true
		end
		local velocity = flight(root, humanoid, (player:GetAttribute("TravelSpeed") :: number?) or 60, travel == "Glide")
		push.VectorVelocity = velocity
		push.Enabled = true
		local heading = if Vector3.new(velocity.X, 0, velocity.Z).Magnitude > 4 then flat(velocity) else flat(root.CFrame.LookVector)
		local lean = if travel == "Glide" then -8 elseif velocity.Magnitude > 10 then -38 else 0
		turn.CFrame = CFrame.lookAt(Vector3.zero, heading) * CFrame.Angles(math.rad(lean), 0, 0)
		turn.Enabled = true
	elseif flying then
		endFlight(humanoid)
	end

	local current = drive
	if current then
		local t = (now - current.From) / (current.Until - current.From)
		if t >= 1 or humanoid.SeatPart then
			drive = nil
			-- Keep a little momentum instead of stopping dead.
			root.AssemblyLinearVelocity *= 0.35
		else
			push.VectorVelocity = current.Velocity(t)
			push.Enabled = true
		end
	end
	if not drive and not flying then
		push.Enabled = false
	end

	-- Skadi and others: an invisible floor that follows on the waves.
	local walks = player:GetAttribute("WaterWalk") == true and humanoid.SeatPart == nil
	if walks and root.Position.Y > Game.SeaLevel - 1 and root.Position.Y < Game.SeaLevel + 14 then
		local floor = plank
		if not floor then
			floor = Instance.new("Part")
			floor.Name = "IcePath"
			floor.Size = Vector3.new(14, 1, 14)
			floor.Anchored = true
			floor.Transparency = 1
			floor.CanQuery = false
			floor.CanTouch = false
			floor.Parent = workspace
			plank = floor
		end
		(floor :: BasePart).CanCollide = true
		;(floor :: BasePart).CFrame = CFrame.new(root.Position.X, Game.SeaLevel - 0.35, root.Position.Z)
	elseif plank then
		plank.CanCollide = false
	end
end

function Motion.start()
	Link.on("Motion", function(kind: string, a: any, b: any, c: any, d: any)
		local root = Motion.root()
		if not root then
			return
		end
		if kind == "Push" then
			local shove: Vector3 = a
			run(0.22, function(t)
				return shove * (1 - t * 0.6)
			end)
		elseif kind == "Dash" then
			Motion.dash(a, b, c)
			Motion.Moved:Fire("Skill", root.Position, a)
		elseif kind == "Leap" then
			Motion.leap(a, b, c, d)
		elseif kind == "Teleport" then
			drive = nil
			root.CFrame = CFrame.new(a) * root.CFrame.Rotation
			root.AssemblyLinearVelocity = Vector3.zero
		end
	end)
	UserInputService.JumpRequest:Connect(Motion.airJump)
	RunService.Stepped:Connect(step)
	player.CharacterAdded:Connect(function()
		thrust, steer, drive = nil, nil, nil
		flying = false
	end)
end

return Motion
