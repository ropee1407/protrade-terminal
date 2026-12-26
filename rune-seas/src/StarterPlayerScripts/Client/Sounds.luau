--!strict
-- Sound effects. Only files that ship inside Roblox itself (rbxasset://), so there
-- is nothing to upload; replace an entry with an owned rbxassetid:// to improve it.
local SoundService = game:GetService("SoundService")

local Link = require(script.Parent.Link)

local FILES: { [string]: { Id: string, Volume: number, Speed: number } } = {
	Swing = { Id = "rbxasset://sounds/swordslash.wav", Volume = 0.35, Speed = 1 },
	Rush = { Id = "rbxasset://sounds/swordlunge.wav", Volume = 0.35, Speed = 0.8 },
	Bow = { Id = "rbxasset://sounds/swordlunge.wav", Volume = 0.3, Speed = 1.6 },
	Blast = { Id = "rbxasset://sounds/impact_explosion_03.mp3", Volume = 0.4, Speed = 1 },
	Beam = { Id = "rbxasset://sounds/impact_explosion_03.mp3", Volume = 0.3, Speed = 1.7 },
	Cast = { Id = "rbxasset://sounds/unsheath.wav", Volume = 0.35, Speed = 0.7 },
	Carve = { Id = "rbxasset://sounds/unsheath.wav", Volume = 0.7, Speed = 0.45 },
	Blink = { Id = "rbxasset://sounds/action_jump.mp3", Volume = 0.5, Speed = 1.8 },
	Hit = { Id = "rbxasset://sounds/snap.mp3", Volume = 0.25, Speed = 1.2 },
	Click = { Id = "rbxasset://sounds/snap.mp3", Volume = 0.2, Speed = 1.8 },
	Good = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.3, Speed = 1 },
	Level = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.45, Speed = 0.7 },
	Bad = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.2, Speed = 0.45 },
}

local Sounds = {}

type Voice = { Grip: Attachment, Sound: Sound }
local voices: { [string]: { Voice } } = {}
local turns: { [string]: number } = {}
local flat: { [string]: Sound } = {}

local function on(): boolean
	local data = Link.Data
	return data == nil or data.Settings.Sound ~= false
end

-- In the world, at a point. Three voices per sound take turns.
function Sounds.at(name: string, position: Vector3, pitch: number)
	local file = FILES[name]
	if not on() then
		return
	end
	local list = voices[name]
	if not list then
		list = {}
		for _ = 1, 3 do
			local grip = Instance.new("Attachment")
			grip.Parent = workspace.Terrain
			local sound = Instance.new("Sound")
			sound.SoundId = file.Id
			sound.Volume = file.Volume
			sound.RollOffMaxDistance = 220
			sound.RollOffMinDistance = 18
			sound.Parent = grip
			table.insert(list, { Grip = grip, Sound = sound })
		end
		voices[name] = list
	end
	local turn = (turns[name] or 0) % #list + 1
	turns[name] = turn
	list[turn].Grip.WorldPosition = position
	list[turn].Sound.PlaybackSpeed = file.Speed * pitch
	list[turn].Sound:Play()
end

-- On the screen: buttons and messages.
function Sounds.ui(name: string)
	if not on() then
		return
	end
	local sound = flat[name]
	if not sound then
		local file = FILES[name]
		local new = Instance.new("Sound")
		new.SoundId = file.Id
		new.Volume = file.Volume
		new.PlaybackSpeed = file.Speed
		new.Parent = SoundService
		flat[name] = new
		sound = new
	end
	(sound :: Sound):Play()
end

return Sounds
