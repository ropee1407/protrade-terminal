--!strict
-- Everything past the loaded world: the sea to the horizon, far islands as dark
-- shapes, and the mood of each island (fog, light, sky).
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = require(ReplicatedStorage.Configs.GameConfig)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Motion = require(script.Parent.Motion)

local Ocean = {}

type Mood = { Sky: Color3, Haze: Color3, Density: number, Tint: Color3 }
local rgb = Color3.fromRGB
local SEA: Mood = { Sky = rgb(150, 185, 215), Haze = rgb(190, 208, 222), Density = 0.24, Tint = rgb(255, 255, 255) }
local MOODS: { [string]: Mood } = {
	Meadow = { Sky = rgb(150, 190, 220), Haze = rgb(205, 215, 215), Density = 0.22, Tint = rgb(255, 252, 245) },
	Forest = { Sky = rgb(140, 175, 170), Haze = rgb(170, 195, 175), Density = 0.3, Tint = rgb(244, 255, 244) },
	Harbor = SEA,
	Snow = { Sky = rgb(180, 205, 230), Haze = rgb(225, 235, 245), Density = 0.36, Tint = rgb(240, 247, 255) },
	Volcanic = { Sky = rgb(120, 80, 75), Haze = rgb(190, 110, 80), Density = 0.4, Tint = rgb(255, 235, 222) },
	Marsh = { Sky = rgb(110, 125, 105), Haze = rgb(140, 150, 120), Density = 0.42, Tint = rgb(240, 246, 228) },
	Sky = { Sky = rgb(150, 200, 250), Haze = rgb(255, 235, 200), Density = 0.18, Tint = rgb(255, 250, 236) },
	Ruins = { Sky = rgb(110, 160, 175), Haze = rgb(160, 195, 200), Density = 0.34, Tint = rgb(236, 250, 252) },
	DarkForest = { Sky = rgb(85, 100, 110), Haze = rgb(105, 120, 120), Density = 0.42, Tint = rgb(230, 240, 240) },
	Crystal = { Sky = rgb(170, 160, 225), Haze = rgb(215, 200, 240), Density = 0.28, Tint = rgb(250, 244, 255) },
	Mist = { Sky = rgb(130, 140, 155), Haze = rgb(160, 170, 185), Density = 0.5, Tint = rgb(234, 240, 250) },
	Reef = { Sky = rgb(130, 195, 205), Haze = rgb(190, 225, 215), Density = 0.24, Tint = rgb(248, 255, 250) },
	Battlefield = { Sky = rgb(150, 105, 90), Haze = rgb(200, 140, 105), Density = 0.36, Tint = rgb(255, 238, 224) },
}

local FAR: { [string]: Color3 } = {
	Snow = rgb(170, 190, 212), Volcanic = rgb(88, 66, 70), Sky = rgb(166, 156, 122), Crystal = rgb(140, 132, 180), Mist = rgb(104, 116, 134), Battlefield = rgb(112, 88, 78), Reef = rgb(150, 150, 124), Ruins = rgb(118, 126, 124),
}

local plane: BasePart
local shapes: { [string]: Model } = {}

-- A few cones that read as an island from kilometres away.
local function silhouette(island: any): Model
	local model = Instance.new("Model")
	model.Name = "Far" .. island.Id
	local color = FAR[island.Biome] or rgb(92, 116, 106)
	local base = Land.base(island)
	local cells = 7
	local size = island.Radius * 1.9 / cells
	for row = 0, cells - 1 do
		for column = 0, cells - 1 do
			local dx, dz = (column - (cells - 1) / 2) * size, (row - (cells - 1) / 2) * size
			local height = Land.relative(island, dx, dz)
			if height > 1 then
				local under = if island.Base then Land.underside(island, dx, dz) else -6
				local floor = if island.Base then under - base else under
				local part = Instance.new("Part")
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Material = Enum.Material.SmoothPlastic
				part.Color = color:Lerp(rgb(255, 255, 255), math.clamp(height / 400, 0, 0.3))
				part.Size = Vector3.new(size * 1.04, height - floor, size * 1.04)
				part.CFrame = CFrame.new(island.X + dx, base + (height + floor) / 2, island.Z + dz)
				part.Parent = model
			end
		end
	end
	return model
end

local function lens(class: string, name: string): any
	local found = Lighting:FindFirstChild(name)
	if not found then
		found = Instance.new(class :: any)
		found.Name = name
		found.Parent = Lighting
	end
	return found
end

local function step(delta: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	-- The real water ends at the edge of each sea; this sheet carries on to the horizon.
	plane.CFrame = CFrame.new(math.floor(eye.X / 64) * 64, Game.SeaLevel - 2.6, math.floor(eye.Z / 64) * 64)

	local root = Motion.root()
	local island, away = Land.nearest(if root then root.Position else eye)
	local mood = if away < 160 then MOODS[island.Biome] or SEA else SEA
	local air = lens("Atmosphere", "Air") :: Atmosphere
	local tint = lens("ColorCorrectionEffect", "Tint") :: ColorCorrectionEffect
	local ease = math.min(1, 0.8 * delta)
	local clock = Lighting.ClockTime
	local night = if clock < 5 or clock > 19 then 1 elseif clock < 7 then (7 - clock) / 2 elseif clock > 17 then (clock - 17) / 2 else 0
	air.Color = air.Color:Lerp(mood.Haze:Lerp(rgb(40, 52, 82), night * 0.75), ease)
	air.Decay = air.Decay:Lerp(mood.Sky:Lerp(rgb(20, 26, 48), night * 0.8), ease)
	air.Density += (mood.Density - air.Density) * ease
	tint.TintColor = tint.TintColor:Lerp(mood.Tint, ease)
end

local function far()
	local camera = workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	for _, id in Islands.Order do
		local island = Islands.Islands[id]
		local distance = (Vector3.new(island.X, eye.Y, island.Z) - eye).Magnitude - island.Radius
		-- Streaming brings the real island in before the shape is taken away.
		local wanted = distance > 640 and distance < 6500
		local shape = shapes[id]
		if wanted and not shape then
			shape = silhouette(island)
			shapes[id] = shape
		end
		if shape then
			local parent = if wanted then workspace else nil
			if shape.Parent ~= parent then
				shape.Parent = parent
			end
		end
	end
end

function Ocean.start()
	plane = Instance.new("Part")
	plane.Name = "Horizon"
	plane.Anchored = true
	plane.CanCollide = false
	plane.CanQuery = false
	plane.CanTouch = false
	plane.CastShadow = false
	plane.Material = Enum.Material.SmoothPlastic
	plane.Reflectance = 0.06
	plane.Color = rgb(36, 84, 112)
	plane.Size = Vector3.new(2048, 1, 2048)
	-- A part is at most 2048 studs wide; the mesh stretches what is drawn.
	local mesh = Instance.new("BlockMesh")
	mesh.Scale = Vector3.new(9, 1, 9)
	mesh.Parent = plane
	plane.Parent = workspace

	local air = lens("Atmosphere", "Air") :: Atmosphere
	air.Density, air.Offset, air.Glare, air.Haze = 0.25, 0.2, 0.1, 1.4
	local bloom = lens("BloomEffect", "Glow") :: BloomEffect
	bloom.Intensity, bloom.Size, bloom.Threshold = 0.5, 26, 1.6
	local tint = lens("ColorCorrectionEffect", "Tint") :: ColorCorrectionEffect
	tint.Contrast, tint.Saturation = 0.05, 0.12

	RunService.RenderStepped:Connect(step)
	while true do
		far()
		task.wait(1.5)
	end
end

return Ocean
