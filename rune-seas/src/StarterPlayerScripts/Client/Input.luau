--!strict
-- Keys, mouse, gamepad and touch, turned into "use this move, aimed there".
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Bodies = require(script.Parent.Bodies)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Link = require(script.Parent.Link)
local Motion = require(script.Parent.Motion)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)

local player = Players.LocalPlayer

local Input = {
	Slot = 1,
	-- Slot changed
	Picked = Signal.new(),
	-- A key with a screen behind it: "Menu", "Map"
	Opened = Signal.new(),
	Touch = false,
	-- "Class:Id:Key" -> clock time when it is ready, and how long it takes
	Ready = {} :: { [string]: { At: number, Length: number } },
	-- True while a menu covers the game.
	Busy = false,
}

local KEYS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.Z] = "Z", [Enum.KeyCode.X] = "X", [Enum.KeyCode.C] = "C", [Enum.KeyCode.V] = "V", [Enum.KeyCode.F] = "F",
	[Enum.KeyCode.ButtonX] = "Z", [Enum.KeyCode.ButtonY] = "X", [Enum.KeyCode.ButtonB] = "C", [Enum.KeyCode.ButtonL1] = "V", [Enum.KeyCode.ButtonR1] = "F",
}
local SLOTS: { [Enum.KeyCode]: number } = {
	[Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4,
}
local POWERS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.Q] = "Dash", [Enum.KeyCode.R] = "Step", [Enum.KeyCode.J] = "Aura", [Enum.KeyCode.E] = "Instinct", [Enum.KeyCode.T] = "Race", [Enum.KeyCode.Y] = "Awaken",
	[Enum.KeyCode.ButtonL2] = "Dash", [Enum.KeyCode.DPadUp] = "Step", [Enum.KeyCode.DPadDown] = "Aura",
}

local prompts = 0
local firing = false
local nextShot = 0

-- What the chosen slot holds.
function Input.weapon(slot: number?): (string, string)
	local class = Weapons.Slots[slot or Input.Slot]
	local data = Link.Data
	if not data then
		return class, ""
	end
	return class, if class == "Rune" then data.Rune else data.Equip[class] or ""
end

-- The move under a key, awakened if the player paid for it.
function Input.move(class: string, id: string, key: string): Types.Move?
	local moves = Formula.moves(class, id)
	local move = moves and moves[key]
	local data = Link.Data
	if move and data and class == "Rune" and data.Awakened[id] and data.Awakened[id][key] then
		return Formula.awaken(move)
	end
	return move
end

-- Aim ----------------------------------------------------------------------------------

type Target = { Position: Vector3, Radius: number }

local function targets(): { Target }
	local list: { Target } = {}
	for _, mob in Bodies.All do
		table.insert(list, { Position = Bodies.center(mob), Radius = mob.Radius })
	end
	for _, other in Players:GetPlayers() do
		local root = other ~= player and other.Character and other.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			table.insert(list, { Position = root.Position, Radius = 2 })
		end
	end
	return list
end

-- The nearest enemy roughly ahead of the camera.
local function nearestAhead(from: Vector3, reach: number): Vector3?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local look = camera.CFrame.LookVector
	local best: Vector3? = nil
	local bestScore = math.huge
	for _, target in targets() do
		local offset = target.Position - from
		local distance = offset.Magnitude - target.Radius
		if distance < reach then
			local ahead = Vector3.new(offset.X, 0, offset.Z).Unit:Dot(Vector3.new(look.X, 0, look.Z).Unit)
			local score = distance * (1.9 - ahead)
			if (ahead > -0.2 or distance < 14) and score < bestScore then
				best, bestScore = target.Position, score
			end
		end
	end
	return best
end

local filter = RaycastParams.new()
filter.FilterType = Enum.RaycastFilterType.Exclude

function Input.aim(): Vector3
	local root = Motion.root()
	local camera = workspace.CurrentCamera
	if not root or not camera then
		return Vector3.zero
	end
	if Input.Touch or UserInputService:GetLastInputType() == Enum.UserInputType.Gamepad1 then
		return nearestAhead(root.Position, 110) or root.Position + camera.CFrame.LookVector * Vector3.new(60, 25, 60)
	end
	local mouse = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
	-- Monsters are drawn without collision, so test their size against the ray.
	local best: Vector3? = nil
	local bestAlong = Game.MaxAim
	for _, target in targets() do
		local along = (target.Position - ray.Origin):Dot(ray.Direction)
		if along > 0 and along < bestAlong then
			local gap = (ray.Origin + ray.Direction * along - target.Position).Magnitude
			if gap < target.Radius * 1.35 + along * 0.018 then
				best, bestAlong = target.Position, along
			end
		end
	end
	filter.FilterDescendantsInstances = { player.Character :: any }
	local hit = workspace:Raycast(ray.Origin, ray.Direction * Game.MaxAim, filter)
	if hit and (not best or (hit.Position - ray.Origin).Magnitude < bestAlong - 6) then
		return hit.Position
	end
	return best or ray.Origin + ray.Direction * Game.MaxAim
end

-- Doing things --------------------------------------------------------------------------

function Input.pick(slot: number)
	local _, id = Input.weapon(slot)
	if slot == Input.Slot and Input.Slot ~= 0 then
		return
	end
	if id == "" then
		Link.Toast:Fire(if Weapons.Slots[slot] == "Rune" then "EmptyRune" else "EmptySlot", nil, "Bad")
		return
	end
	Input.Slot = slot
	Input.Picked:Fire(slot)
	Link.ask("Hold", slot)
end

function Input.skill(key: string)
	if not Motion.alive() then
		return
	end
	local class, id = Input.weapon()
	local move = Input.move(class, id, key)
	local data = Link.Data
	if not move or not data then
		return
	end
	local ready = Input.Ready[class .. ":" .. id .. ":" .. key]
	local toggles = (move.Kind == "Form" and player:GetAttribute("Form") ~= nil) or ((move.Kind == "Flight" or move.Kind == "Glide") and player:GetAttribute("Travel") ~= nil)
	if not toggles then
		if Formula.mastery(data, class, id) < move.Mastery then
			Link.Toast:Fire("MasteryAt", { count = move.Mastery }, "Bad")
			return
		elseif ready and ready.At > os.clock() + 0.1 then
			return
		elseif ((player:GetAttribute("Energy") :: number?) or 0) < Formula.energyCost(move, data.Level) then
			Link.Toast:Fire("NoEnergy", nil, "Bad")
			return
		end
	end
	local aim = Input.aim()
	if move.Kind ~= "Flight" and move.Kind ~= "Glide" and move.Kind ~= "Form" and move.Kind ~= "Buff" then
		Motion.face(aim)
	end
	Link.act(Input.Slot, key, aim)
end

function Input.power(name: string)
	if not Motion.alive() then
		return
	end
	if name == "Dash" then
		Motion.quickDash()
		return
	end
	local data = Link.Data
	local root = Motion.root()
	if not data or not root then
		return
	end
	local ability = (Shop.Abilities :: any)[name]
	if ability and not data.Abilities[name] then
		Link.Toast:Fire("NotLearned", { ability = { "Ability", name }, npc = { "Npc", ability.Npc } }, "Bad")
		return
	elseif name == "Race" and data.RaceRank < 3 or name == "Awaken" and data.RaceRank < 4 then
		Link.Toast:Fire("RankLow", { rank = if name == "Race" then 3 else 4 }, "Bad")
		return
	end
	Link.act(0, name, Input.aim())
end

local function shoot()
	local now = os.clock()
	if now < nextShot or not Motion.alive() or player:GetAttribute("Stunned") then
		return
	end
	local humanoid = Motion.humanoid()
	if humanoid and humanoid.SeatPart and humanoid.SeatPart.Name == "Helm" then
		return
	end
	local class, id = Input.weapon()
	if id == "" then
		return
	end
	-- Ask slightly often; the server keeps the real rhythm.
	nextShot = now + (if class == "Ranged" then Weapons.Ranged[id].Rate elseif class == "Rune" then 0.42 else Game.ComboInterval) * 0.5
	local aim = Input.aim()
	Motion.face(aim)
	Link.act(Input.Slot, "M1", aim)
end

function Input.fire(on: boolean)
	firing = on
	if on then
		shoot()
	end
end

function Input.start()
	Input.Touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	ProximityPromptService.PromptShown:Connect(function()
		prompts += 1
	end)
	ProximityPromptService.PromptHidden:Connect(function()
		prompts = math.max(0, prompts - 1)
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, taken: boolean)
		if taken then
			return
		end
		local key = input.KeyCode
		if input.UserInputType == Enum.UserInputType.MouseButton1 or key == Enum.KeyCode.ButtonR2 then
			if not Input.Busy then
				Input.fire(true)
			end
		elseif key == Enum.KeyCode.M then
			Input.Opened:Fire("Hero")
		elseif key == Enum.KeyCode.N then
			Input.Opened:Fire("Map")
		elseif SLOTS[key] then
			Input.pick(SLOTS[key])
		elseif key == Enum.KeyCode.DPadLeft or key == Enum.KeyCode.DPadRight then
			-- Next slot that holds something.
			local way = if key == Enum.KeyCode.DPadRight then 1 else -1
			for hop = 1, 3 do
				local slot = (Input.Slot - 1 + way * hop) % 4 + 1
				local _, id = Input.weapon(slot)
				if id ~= "" then
					Input.pick(slot)
					break
				end
			end
		elseif KEYS[key] then
			Input.skill(KEYS[key])
		elseif POWERS[key] and not (key == Enum.KeyCode.E and prompts > 0) then
			Input.power(POWERS[key])
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
			firing = false
		end
	end)
	RunService.Heartbeat:Connect(function()
		if firing then
			if Input.Busy then
				firing = false
			else
				shoot()
			end
		end
	end)
	Link.on("Fx", function(kind: string, key: any, value: any, why: any)
		if kind == "Cooldown" then
			Input.Ready[key] = { At = os.clock() + value, Length = value }
		elseif kind == "Refused" and why ~= "Cooldown" then
			Link.Toast:Fire(why, nil, "Bad")
		end
	end)
	-- Carving another rune or losing a weapon empties the hand.
	Link.Changed:Connect(function(changed: { [string]: boolean })
		if changed.Rune or changed.Equip then
			local _, id = Input.weapon()
			if id == "" then
				Input.Slot = 1
				Link.ask("Hold", 1)
			end
			Input.Picked:Fire(Input.Slot)
		end
	end)
end

return Input
