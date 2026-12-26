--!strict
-- Draws monsters. The server only sends ids and positions; the bodies, their
-- walking and their blows exist on this machine alone.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Elements = require(script.Parent.Elements)
local Figures = require(ReplicatedStorage.Shared.Figures)
local Link = require(script.Parent.Link)
local MobConfig = require(ReplicatedStorage.Configs.MobConfig)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

export type Mob = {
	Id: number,
	DefId: string,
	Def: Types.Mob,
	Level: number,
	Boss: boolean,
	Element: string,
	Figure: Figures.Figure,
	-- Feet, now and where the server last saw them.
	Pos: Vector3,
	Goal: Vector3,
	Yaw: number,
	GoalYaw: number,
	State: number,
	StateAt: number,
	Share: number,
	MaxHealth: number,
	Radius: number,
	Height: number,
	Walk: number,
	Phase: number,
	Dying: number?,
	Hurt: number,
	Angles: { [string]: CFrame },
}

local Bodies = {
	All = {} :: { [number]: Mob },
	-- Bodies worn by players in a Beast form; whoever makes one moves its Goal.
	Puppets = {} :: { [any]: Mob },
	Added = Signal.new(),
	Removed = Signal.new(),
}

local folder = Instance.new("Folder")
folder.Name = "Monsters"

local dying: { Mob } = {}
local specs: { [string]: Figures.Spec } = {}

local function specOf(defId: string, element: string): Figures.Spec
	local key = defId .. ":" .. element
	local spec = specs[key]
	if not spec then
		local def = MobConfig.Mobs[defId]
		local accent = def.Accent
		-- Raid guests borrow the colour of the rune they guard.
		if def.Element == nil and element ~= "" then
			accent = Elements.of(element).Color
		end
		spec = Figures.spec(def.Body, { Color = def.Color, Accent = accent, Weapon = def.Weapon, Undead = def.Undead })
		specs[key] = spec
	end
	return spec
end

local function add(entry: { any })
	local id: number, defId: string = entry[1], entry[2]
	local def = MobConfig.Mobs[defId]
	if not def or Bodies.All[id] then
		return
	end
	local scale: number = entry[11]
	local spec = specOf(defId, entry[7])
	local figure = Figures.build(spec, scale, defId)
	local mob: Mob = {
		Id = id, DefId = defId, Def = def, Level = entry[3], Boss = entry[10] == true, Element = entry[7], Figure = figure,
		Pos = entry[4], Goal = entry[4], Yaw = entry[5], GoalYaw = entry[5], State = 0, StateAt = 0,
		Share = entry[6], MaxHealth = entry[8],
		Radius = 1.6 * scale * (if def.Body == "Ship" then 6 elseif def.Body == "Kraken" then 2 else 1),
		Height = spec.Height * scale, Walk = 0, Phase = math.random() * 6, Hurt = 0, Angles = {},
	}
	Figures.place(figure, CFrame.new(mob.Pos) * CFrame.Angles(0, mob.Yaw, 0))
	figure.Model.Parent = folder
	Bodies.All[id] = mob
	Bodies.Added:Fire(mob)
end

function Bodies.dress(owner: any, body: string, color: Color3, accent: Color3, scale: number, position: Vector3): Mob
	local spec = Figures.spec(body, { Color = color, Accent = accent })
	local figure = Figures.build(spec, scale, "Form")
	local def: any = { Body = body, Scale = scale }
	local mob: Mob = {
		Id = 0, DefId = "", Def = def, Level = 0, Boss = false, Element = "", Figure = figure, Pos = position, Goal = position, Yaw = 0, GoalYaw = 0,
		State = 0, StateAt = 0, Share = 1, MaxHealth = 1, Radius = 1.6 * scale, Height = spec.Height * scale, Walk = 0, Phase = 0, Hurt = 0, Angles = {},
	}
	figure.Model.Parent = folder
	Bodies.Puppets[owner] = mob
	return mob
end

function Bodies.undress(owner: any)
	local mob = Bodies.Puppets[owner]
	if mob then
		Bodies.Puppets[owner] = nil
		mob.Figure.Model:Destroy()
	end
end

local function remove(id: number, died: boolean)
	local mob = Bodies.All[id]
	if not mob then
		return
	end
	Bodies.All[id] = nil
	Bodies.Removed:Fire(mob, died)
	if died then
		mob.Dying = os.clock()
		table.insert(dying, mob)
	else
		mob.Figure.Model:Destroy()
	end
end

function Bodies.center(mob: Mob): Vector3
	return mob.Pos + Vector3.new(0, mob.Radius * 1.2, 0)
end

-- Poses ----------------------------------------------------------------------------

local sin, cos, rad = math.sin, math.cos, math.rad

local function swing(mob: Mob, now: number): number
	-- 0 at rest, 1 fully raised, -0.6 after the blow.
	if mob.State ~= 2 and mob.State ~= 3 then
		return 0
	end
	local t = now - mob.StateAt
	local windup = if mob.State == 3 then 0.8 else MobConfig.Windup
	if t < windup then
		return (t / windup) ^ 0.6
	end
	return math.max(-0.6, 1 - (t - windup) * 12)
end

local function pose(mob: Mob, now: number): { [string]: CFrame }
	local angles = mob.Angles
	local stance = mob.Figure.Spec.Stance
	local walk = mob.Walk
	local step = sin(mob.Phase * 2)
	local breath = sin(now * 1.8 + mob.Id)
	local blow = swing(mob, now)
	local big = mob.State == 3
	if stance == "Raider" or stance == "Giant" or stance == "Golem" then
		angles.LeftLeg = CFrame.Angles(step * 0.65 * walk, 0, 0)
		angles.RightLeg = CFrame.Angles(-step * 0.65 * walk, 0, 0)
		angles.LeftArm = CFrame.Angles(-step * 0.45 * walk + (if big then blow * 2.4 else 0), 0, rad(-4 - breath * 2))
		angles.RightArm = CFrame.Angles(step * 0.35 * walk + blow * 2.3, 0, rad(4 + breath * 2))
		angles.Body = CFrame.Angles(-blow * 0.16 - walk * 0.07, sin(mob.Phase) * 0.05 * walk + blow * 0.3, 0)
		angles.Head = CFrame.Angles(breath * 0.03 + blow * 0.12, 0, 0)
	elseif stance == "Beast" then
		angles.FrontLeft = CFrame.Angles(step * 0.75 * walk - blow * 0.5, 0, 0)
		angles.BackRight = CFrame.Angles(step * 0.75 * walk, 0, 0)
		angles.FrontRight = CFrame.Angles(-step * 0.75 * walk - blow * 0.5, 0, 0)
		angles.BackLeft = CFrame.Angles(-step * 0.75 * walk, 0, 0)
		angles.Body = CFrame.Angles(blow * 0.28 + cos(mob.Phase * 2) * 0.05 * walk, 0, 0)
		angles.Head = CFrame.Angles(-blow * 0.5 + breath * 0.05, 0, 0)
		angles.Tail = CFrame.Angles(0, sin(now * 5 + mob.Id) * 0.4, 0)
	elseif stance == "Wraith" then
		angles.Body = CFrame.new(0, breath * 0.35 + 0.35, 0) * CFrame.Angles(-walk * 0.2, 0, breath * 0.04)
		angles.LeftArm = CFrame.Angles(blow * 1.7 + breath * 0.1, 0, rad(-8))
		angles.RightArm = CFrame.Angles(blow * 1.7 - breath * 0.1, 0, rad(8))
	elseif stance == "Flyer" then
		local flap = sin(now * 7 + mob.Id)
		angles.LeftWing = CFrame.Angles(0, 0, flap * 0.6 - blow * 0.5)
		angles.RightWing = CFrame.Angles(0, 0, -flap * 0.6 + blow * 0.5)
		angles.Body = CFrame.new(0, 1.6 - flap * 0.35, 0) * CFrame.Angles(-walk * 0.25 + blow * 0.4, 0, 0)
		angles.LeftLeg = CFrame.new(0, 1.6 - flap * 0.35, 0) * CFrame.Angles(-0.5, 0, 0)
		angles.RightLeg = angles.LeftLeg
	elseif stance == "Serpent" then
		angles.Head = CFrame.Angles(blow * 0.5, sin(now * 1.6 + mob.Id) * 0.16, sin(now * 1.3 + mob.Id) * 0.1)
		angles.Body = CFrame.Angles(0, sin(mob.Phase) * 0.12 * walk, 0)
		angles.Tail = CFrame.Angles(0, sin(now * 3 + mob.Id) * 0.4, 0)
	elseif stance == "Kraken" then
		for arm = 1, 6 do
			local lift = sin(now * 1.4 + arm * 1.1) * 0.12 + blow * 0.35
			local angle = rad(arm * 60 + 30)
			angles["Arm" .. arm] = CFrame.fromAxisAngle(Vector3.new(-sin(angle), 0, cos(angle)), -lift)
		end
		angles.Body = CFrame.new(0, breath * 0.3, 0)
	elseif stance == "Ship" then
		angles.Body = CFrame.new(0, breath * 0.4, 0) * CFrame.Angles(breath * 0.02, 0, sin(now * 0.9) * 0.05)
	end
	return angles
end

local parts: { BasePart } = {}
local frames: { CFrame } = {}
local scratch: { CFrame } = {}

local function draw(mob: Mob, root: CFrame, now: number)
	Figures.pose(mob.Figure, root, pose(mob, now), scratch)
	for index, part in mob.Figure.Parts do
		table.insert(parts, part)
		table.insert(frames, scratch[index])
	end
end

local function turn(from: number, to: number, share: number): number
	local gap = (to - from + math.pi) % (math.pi * 2) - math.pi
	return from + gap * share
end

local tick = 0

local function step(delta: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	tick += 1
	local now = os.clock()
	local eye = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	table.clear(parts)
	table.clear(frames)
	local ease = 1 - math.exp(-11 * delta)
	local function advance(mob: Mob, follow: number)
		local before = mob.Pos
		mob.Pos = before:Lerp(mob.Goal, follow)
		mob.Yaw = turn(mob.Yaw, mob.GoalYaw, 1 - math.exp(-9 * delta))
		local moved = Vector3.new(mob.Pos.X - before.X, 0, mob.Pos.Z - before.Z).Magnitude
		mob.Walk += (math.clamp(moved / math.max(delta, 0.001) / 14, 0, 1.2) - mob.Walk) * math.min(1, 8 * delta)
		mob.Phase += moved / math.max(mob.Figure.Scale, 0.6) * 0.42
	end
	for _, mob in Bodies.Puppets do
		advance(mob, 1)
		draw(mob, CFrame.new(mob.Pos) * CFrame.Angles(0, mob.Yaw, 0), now)
	end
	for _, mob in Bodies.All do
		advance(mob, ease)
		-- Far away or behind the camera: fewer updates.
		local offset = mob.Pos - eye
		local distance = offset.Magnitude
		local every = if distance > 260 then 6 elseif distance > 130 or offset:Dot(look) < -20 then 3 else 1
		if (tick + mob.Id) % every == 0 then
			draw(mob, CFrame.new(mob.Pos) * CFrame.Angles(0, mob.Yaw, 0), now)
		end
	end
	for index = #dying, 1, -1 do
		local mob = dying[index]
		local t = (now - (mob.Dying :: number)) / 0.75
		if t >= 1 then
			table.remove(dying, index)
			mob.Figure.Model:Destroy()
		else
			local tip = math.min(1, t * 1.7) ^ 2 * math.rad(82)
			draw(mob, CFrame.new(mob.Pos - Vector3.new(0, math.max(0, t - 0.6) * mob.Height, 0)) * CFrame.Angles(0, mob.Yaw, 0) * CFrame.Angles(tip, 0, 0), now)
			for _, part in mob.Figure.Parts do
				part.Transparency = math.max(part.Transparency, (t - 0.35) / 0.65)
			end
		end
	end
	if #parts > 0 then
		workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function Bodies.start()
	folder.Parent = workspace
	Link.on("Mobs", function(kind: string, first: any, gone: any)
		if kind == "Sync" then
			for _, entry in first do
				add(entry)
			end
			for _, id in gone do
				remove(id, false)
			end
		elseif kind == "Died" then
			remove(first, true)
		end
	end)
	Link.on("MobSync", function(packet: buffer)
		local now = os.clock()
		for at = 0, buffer.len(packet) - 20, 20 do
			local mob = Bodies.All[-buffer.readu32(packet, at + 12)]
			if mob then
				mob.Goal = Vector3.new(buffer.readf32(packet, at), buffer.readf32(packet, at + 4), buffer.readf32(packet, at + 8))
				if (mob.Goal - mob.Pos).Magnitude > 60 then
					mob.Pos = mob.Goal
				end
				mob.GoalYaw = buffer.readu8(packet, at + 16) / 255 * math.pi * 2
				local state = buffer.readu8(packet, at + 17)
				if state ~= mob.State then
					mob.State, mob.StateAt = state, now
				end
				local share = buffer.readu16(packet, at + 18) / 65535
				if share < mob.Share then
					mob.Hurt = now
				end
				mob.Share = share
			end
		end
	end)
	RunService.PreRender:Connect(step)
end

return Bodies
