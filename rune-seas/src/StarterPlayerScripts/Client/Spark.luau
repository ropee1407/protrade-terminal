--!strict
-- The paint box for effects: pooled glowing shapes that move, grow and fade, plus
-- particles, lights and camera shake. Fx decides what to paint.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Glyphs = require(ReplicatedStorage.Shared.Glyphs)
local Link = require(script.Parent.Link)

export type Paint = {
	Shape: string, -- Ball, Block, Pole (cylinder along Y), Wedge
	Color: Color3,
	From: CFrame,
	To: CFrame?,
	Size: Vector3,
	Grow: Vector3?,
	Life: number,
	Delay: number?,
	Clear: number?, -- transparency at birth
	Fade: number?, -- transparency at death, 1 by default
	Hold: number?, -- share of life before it starts to fade
	Spin: CFrame?, -- extra turn over the whole life
	Fall: number?, -- studs of gravity drop by the end
	Material: Enum.Material?,
	Follow: (() -> Vector3?)?, -- moves with this point
	Ease: number?, -- 1 linear, below 1 quick start, above 1 slow start
}

type Piece = { Part: BasePart, Shape: string, Paint: Paint, Born: number, Anchor: Vector3? }

local Spark = {}

local LIMIT = 520
local SIGHT = 420
local HIDDEN = CFrame.new(0, -5000, 0)

local folder = Instance.new("Folder")
folder.Name = "Effects"

local pools: { [string]: { BasePart } } = { Ball = {}, Block = {}, Pole = {}, Wedge = {} }
local live: { Piece } = {}

local function fresh(shape: string): BasePart
	local part = table.remove(pools[shape])
	if part then
		return part
	end
	local new: BasePart
	if shape == "Wedge" then
		new = Instance.new("WedgePart")
	else
		local block = Instance.new("Part")
		if shape == "Ball" then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = block
		elseif shape == "Pole" then
			local mesh = Instance.new("CylinderMesh")
			mesh.Parent = block
		end
		new = block
	end
	new.Anchored = true
	new.CanCollide = false
	new.CanTouch = false
	new.CanQuery = false
	new.CastShadow = false
	new.Parent = folder
	return new
end

local function eye(): Vector3
	local camera = workspace.CurrentCamera
	return if camera then camera.CFrame.Position else Vector3.zero
end

function Spark.visible(position: Vector3): boolean
	return (position - eye()).Magnitude < SIGHT
end

function Spark.paint(paint: Paint)
	if #live >= LIMIT or not Spark.visible(paint.From.Position) then
		return
	end
	local part = fresh(paint.Shape)
	part.Color = paint.Color
	part.Material = paint.Material or Enum.Material.Neon
	part.Size = paint.Size
	part.Transparency = 1
	part.CFrame = paint.From
	table.insert(live, { Part = part, Shape = paint.Shape, Paint = paint, Born = os.clock() + (paint.Delay or 0) })
end

local parts: { BasePart } = {}
local frames: { CFrame } = {}

local function stepPieces()
	local now = os.clock()
	table.clear(parts)
	table.clear(frames)
	for index = #live, 1, -1 do
		local piece = live[index]
		local paint = piece.Paint
		local t = (now - piece.Born) / paint.Life
		if t >= 1 then
			live[index] = live[#live]
			live[#live] = nil
			piece.Part.Transparency = 1
			table.insert(parts, piece.Part)
			table.insert(frames, HIDDEN)
			table.insert(pools[piece.Shape], piece.Part)
		elseif t >= 0 then
			local eased = t ^ (paint.Ease or 0.55)
			local frame = if paint.To then paint.From:Lerp(paint.To, eased) else paint.From
			if paint.Follow then
				local place = paint.Follow()
				if place then
					frame = CFrame.new(place) * frame
				else
					piece.Born = 0
				end
			end
			if paint.Spin then
				frame *= CFrame.identity:Lerp(paint.Spin, eased)
			end
			if paint.Fall then
				frame += Vector3.new(0, -paint.Fall * t * t, 0)
			end
			if paint.Grow then
				piece.Part.Size = paint.Size:Lerp(paint.Grow, eased)
			end
			local clear, gone, hold = paint.Clear or 0, paint.Fade or 1, paint.Hold or 0
			local share = if t <= hold then 0 else (t - hold) / (1 - hold)
			piece.Part.Transparency = clear + (gone - clear) * share
			table.insert(parts, piece.Part)
			table.insert(frames, frame)
		end
	end
	if #parts > 0 then
		workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- Things that move with code of their own, such as projectiles.
type Mover = { Update: (now: number) -> boolean }
local movers: { Mover } = {}

-- `update` runs every frame until it returns false.
function Spark.each(update: (now: number) -> boolean)
	table.insert(movers, { Update = update })
end

-- A part the caller moves itself; give it back with Spark.give.
function Spark.take(shape: string, color: Color3, size: Vector3, transparency: number?, material: Enum.Material?): BasePart
	local part = fresh(shape)
	part.Color = color
	part.Material = material or Enum.Material.Neon
	part.Size = size
	part.Transparency = transparency or 0
	return part
end

function Spark.give(shape: string, part: BasePart)
	part.Transparency = 1
	part.CFrame = HIDDEN
	table.insert(pools[shape], part)
end

-- Particles ----------------------------------------------------------------------------

local TEXTURES: { [string]: string } = {
	Glint = "rbxasset://textures/particles/sparkles_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Fire = "rbxasset://textures/particles/fire_main.dds",
}
local FALLS: { [string]: Vector3 } = { Glint = Vector3.new(0, -14, 0), Smoke = Vector3.new(0, 5, 0), Fire = Vector3.new(0, 12, 0) }

type Jet = { Grip: Attachment, Emitter: ParticleEmitter }
local jets: { [string]: { Jet } } = {}
local turns: { [string]: number } = {}

-- A puff of particles. Six emitters per kind take turns, so bursts may overlap.
function Spark.puff(kind: string, position: Vector3, color: Color3, amount: number, speed: number, size: number)
	if not Spark.visible(position) then
		return
	end
	local list = jets[kind]
	if not list then
		list = {}
		for _ = 1, 6 do
			local grip = Instance.new("Attachment")
			grip.Parent = workspace.Terrain
			local emitter = Instance.new("ParticleEmitter")
			emitter.Texture = TEXTURES[kind]
			emitter.Rate = 0
			emitter.Enabled = true
			emitter.Lifetime = NumberRange.new(0.35, 0.85)
			emitter.SpreadAngle = Vector2.new(180, 180)
			emitter.Rotation = NumberRange.new(0, 360)
			emitter.RotSpeed = NumberRange.new(-90, 90)
			emitter.Drag = 3
			emitter.LightEmission = if kind == "Smoke" then 0.1 else 0.85
			emitter.Acceleration = FALLS[kind]
			emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, if kind == "Smoke" then 0.45 else 0), NumberSequenceKeypoint.new(1, 1) })
			emitter.Parent = grip
			table.insert(list, { Grip = grip, Emitter = emitter })
		end
		jets[kind] = list
	end
	local turn = (turns[kind] or 0) % #list + 1
	turns[kind] = turn
	local jet = list[turn]
	jet.Grip.WorldPosition = position
	jet.Emitter.Color = ColorSequence.new(color)
	jet.Emitter.Speed = NumberRange.new(speed * 0.4, speed)
	jet.Emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, if kind == "Smoke" then size * 2 else 0) })
	jet.Emitter:Emit(amount)
end

-- Light and shake -------------------------------------------------------------------------

type Lamp = { Grip: Attachment, Light: PointLight, Born: number, Life: number, Power: number }
local lamps: { Lamp } = {}
local lampTurn = 0

function Spark.flash(position: Vector3, color: Color3, range: number, seconds: number)
	if not Spark.visible(position) then
		return
	end
	if #lamps < 5 then
		local grip = Instance.new("Attachment")
		grip.Parent = workspace.Terrain
		local light = Instance.new("PointLight")
		light.Shadows = false
		light.Parent = grip
		table.insert(lamps, { Grip = grip, Light = light, Born = 0, Life = 1, Power = 0 })
	end
	lampTurn = lampTurn % #lamps + 1
	local lamp = lamps[lampTurn]
	lamp.Grip.WorldPosition = position
	lamp.Light.Color = color
	lamp.Light.Range = math.min(range, 60)
	lamp.Born, lamp.Life, lamp.Power = os.clock(), seconds, 6
end

local shake = 0

-- Strength 1 is a heavy blow right next to the camera.
function Spark.shake(position: Vector3, strength: number)
	local data = Link.Data
	if data and data.Settings.Shake == false then
		return
	end
	local distance = (position - eye()).Magnitude
	shake = math.min(1.2, math.max(shake, strength * math.clamp(1 - distance / 160, 0, 1)))
end

-- A god's carved rune drawn in light. The frame's XY plane is the page.
function Spark.glyph(id: string, frame: CFrame, size: number, color: Color3, life: number, delay: number?, follow: (() -> Vector3?)?)
	for _, stroke in Glyphs[id] or {} do
		local a = Vector3.new((stroke[1] - 0.5) * size, (0.5 - stroke[2]) * size, 0)
		local b = Vector3.new((stroke[3] - 0.5) * size, (0.5 - stroke[4]) * size, 0)
		local middle = (a + b) / 2
		local along = b - a
		local turn = CFrame.new(middle) * CFrame.Angles(0, 0, math.atan2(along.Y, along.X))
		local thick = size * 0.07
		Spark.paint({
			Shape = "Block", Color = color, From = frame * turn, Size = Vector3.new(0.1, thick, thick * 0.6),
			Grow = Vector3.new(along.Magnitude + thick, thick, thick * 0.6), Life = life, Delay = delay, Hold = 0.6, Ease = 0.3, Follow = follow,
		})
	end
end

local function step()
	stepPieces()
	local now = os.clock()
	for index = #movers, 1, -1 do
		if not movers[index].Update(now) then
			movers[index] = movers[#movers]
			movers[#movers] = nil
		end
	end
	for _, lamp in lamps do
		local t = (now - lamp.Born) / lamp.Life
		lamp.Light.Brightness = if t < 1 then lamp.Power * (1 - t) else 0
	end
	if shake > 0.01 then
		local camera = workspace.CurrentCamera
		if camera then
			local power = shake * shake
			camera.CFrame *= CFrame.new(math.noise(now * 22, 1) * power * 1.4, math.noise(now * 22, 9) * power * 1.4, 0)
				* CFrame.Angles(math.noise(now * 18, 17) * power * 0.05, math.noise(now * 18, 25) * power * 0.05, 0)
		end
		shake *= 0.9
	end
end

function Spark.start()
	folder.Parent = workspace
	-- After the default camera has placed itself.
	RunService:BindToRenderStep("Spark", Enum.RenderPriority.Camera.Value + 1, step)
end

return Spark
