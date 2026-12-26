--!strict
-- Words and markers that float in the world: names, health, damage numbers, where to go.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Bodies = require(script.Parent.Bodies)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local Link = require(script.Parent.Link)
local MapPage = require(script.Parent.MapPage)
local Motion = require(script.Parent.Motion)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Sounds = require(script.Parent.Sounds)
local Style = require(script.Parent.Style)
local Text = require(ReplicatedStorage.Shared.Text)
local Titles = require(ReplicatedStorage.Configs.TitleConfig)

local player = Players.LocalPlayer
local Color = Style.Color

local Tags = {}

local layer: ScreenGui

local function board(size: UDim2, reach: number, offset: Vector3): BillboardGui
	return Style.make("BillboardGui", { Size = size, MaxDistance = reach, StudsOffsetWorldSpace = offset, LightInfluence = 0, ResetOnSpawn = false, Parent = layer })
end

local function word(parent: Instance, text: string, size: number, color: Color3, y: number): TextLabel
	return Style.text(parent, text, size, { TextColor3 = color, Font = Style.Bold, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, y), TextStrokeTransparency = 0.45 })
end

-- Monsters -----------------------------------------------------------------------------------

type MobTag = { Gui: BillboardGui, Bar: Style.Bar, Name: TextLabel, Share: number }
local mobTags: { [number]: MobTag } = {}

local function mobTag(mob: Bodies.Mob)
	local gui = board(UDim2.fromOffset(170, 34), if mob.Boss then 260 else 95, Vector3.new(0, mob.Height + 1.6, 0))
	gui.Adornee = nil
	-- Bodies move by code, so the tag hangs on the first part and corrects its height.
	local part = mob.Figure.Parts[1]
	gui.Adornee = part
	gui.StudsOffsetWorldSpace = Vector3.new(0, mob.Pos.Y + mob.Height + 1.4 - part.Position.Y, 0)
	local name = word(gui, "", 14, Color.Text, 0)
	local bar = Style.bar(gui, Color.Health, UDim2.fromOffset(96, 6), UDim2.new(0.5, 0, 0, 21), Vector2.new(0.5, 0))
	bar.Set(mob.Share)
	mobTags[mob.Id] = { Gui = gui, Bar = bar, Name = name, Share = mob.Share }
end

local function mobLine(mob: Bodies.Mob): string
	return Text.name("Mob", mob.DefId) .. "  " .. Text.ui("LevelShort", { level = mob.Level })
end

-- Players ---------------------------------------------------------------------------------------

local function dress(other: Player)
	local gui: BillboardGui? = nil
	local function draw()
		if gui then
			gui:Destroy()
			gui = nil
		end
		local character = other.Character
		local head = character and character:FindFirstChild("Head") :: BasePart?
		if not head or other == player or other:GetAttribute("Stealth") then
			return
		end
		local tag = board(UDim2.fromOffset(220, 52), 140, Vector3.new(0, 2.6, 0))
		tag.Adornee = head
		gui = tag
		local title = other:GetAttribute("Title") :: string?
		local info = title and Titles.Titles[title]
		if title and info then
			word(tag, Text.name("Title", title), 12, info.Color, 0)
		end
		local mine = player:GetAttribute("Crew")
		local ally = mine and mine ~= "" and other:GetAttribute("Crew") == mine
		word(tag, other.DisplayName, 15, if ally then Color.Good else Color.Text, 15)
		local side = other:GetAttribute("Side")
		word(tag, Text.ui("LevelShort", { level = other:GetAttribute("Level") or 1 }) .. (if side == "Raider" or side == "Einherjar" then "  " .. Text.name("Side", side) else ""), 12, if side == "Raider" then Color.Bad elseif side == "Einherjar" then Color.Energy else Color.Dim, 34)
	end
	other.CharacterAdded:Connect(function(character: Model)
		character:WaitForChild("Head", 10)
		draw()
	end)
	for _, name in { "Title", "Level", "Side", "Crew", "Stealth" } do
		other:GetAttributeChangedSignal(name):Connect(draw)
	end
	other.AncestryChanged:Connect(function()
		if not other.Parent and gui then
			gui:Destroy()
		end
	end)
	Link.Relabel:Connect(draw)
	draw()
end

-- Villagers and prompts ------------------------------------------------------------------------------

local npcTags: { [Instance]: BillboardGui } = {}
local NPC_ICON: { [string]: string } = {
	Quest = "Quest", Dealer = "Rune", Gacha = "Rune", Smith = "Blade", Fletcher = "Ranged", Tailor = "Accessory", Shipwright = "Map", Side = "Crew",
	Ability = "Aura", Seer = "Instinct", SeaGuide = "Map", RaidSage = "Awaken", RaceElder = "Race", NornAltar = "Awaken",
}

local function npcTag(model: Instance)
	if npcTags[model] then
		npcTags[model]:Destroy()
		npcTags[model] = nil
	end
	local kind = model:GetAttribute("Kind")
	local post = model:FindFirstChild("Post") or model:WaitForChild("Post", 10)
	if type(kind) ~= "string" or not post or not post:IsA("BasePart") then
		return
	end
	local gui = board(UDim2.fromOffset(190, 46), 120, Vector3.new(0, 5.4, 0))
	gui.Adornee = post
	local tint = if kind == "Quest" then Color.Accent else Color.Text
	Style.glyph(gui, NPC_ICON[kind] or "Style", tint, 22, UDim2.new(0.5, 0, 0, 0), Vector2.new(0.5, 0), 0.1)
	word(gui, Text.name("Npc", kind), 14, tint, 25)
	npcTags[model] = gui
end

local function wordPrompt(prompt: Instance)
	if not prompt:IsA("ProximityPrompt") then
		return
	end
	if prompt.Name == "Talk" then
		local model = prompt:FindFirstAncestorOfClass("Model")
		prompt.ActionText = Text.ui("PromptTalk")
		prompt.ObjectText = Text.name("Npc", tostring(model and model:GetAttribute("Kind") or ""))
	elseif prompt.Name == "Lift" then
		prompt.ActionText = Text.ui("PromptLift")
		prompt.ObjectText = ""
	elseif prompt.Name == "Pick" then
		local model = prompt:FindFirstAncestorOfClass("Model")
		prompt.ActionText = Text.ui("PromptPick")
		prompt.ObjectText = Text.name("Rune", tostring(model and model:GetAttribute("Rune") or ""))
	end
end

-- Damage numbers -----------------------------------------------------------------------------------------

type Number = { Grip: Attachment, Gui: BillboardGui, Label: TextLabel, Born: number, From: Vector3, Drift: Vector3 }
local numbers: { Number } = {}
local numberTurn = 0
local TONE: { [string]: { Color: Color3, Size: number } } = {
	Plain = { Color = Color3.fromRGB(255, 255, 255), Size = 21 }, Skill = { Color = Color3.fromRGB(255, 206, 96), Size = 28 }, Burn = { Color = Color3.fromRGB(255, 140, 80), Size = 17 },
	Block = { Color = Color3.fromRGB(130, 190, 255), Size = 19 }, Reflex = { Color = Color3.fromRGB(180, 230, 255), Size = 18 }, Dodge = { Color = Color3.fromRGB(150, 235, 175), Size = 18 },
}

local function pop(position: Vector3, text: string, tone: string)
	local style = TONE[tone] or TONE.Plain
	if #numbers < 26 then
		local grip = Instance.new("Attachment")
		grip.Parent = workspace.Terrain
		local gui = board(UDim2.fromOffset(150, 40), 240, Vector3.zero)
		gui.Adornee = grip
		gui.AlwaysOnTop = true
		local label = Style.text(gui, "", 20, { Font = Enum.Font.BuilderSansExtraBold, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), TextStrokeTransparency = 0.2 })
		table.insert(numbers, { Grip = grip, Gui = gui, Label = label, Born = 0, From = position, Drift = Vector3.zero })
	end
	numberTurn = numberTurn % #numbers + 1
	local entry = numbers[numberTurn]
	entry.Born = os.clock()
	entry.From = position + Vector3.new(math.random() * 3 - 1.5, 1.5 + math.random() * 1.5, math.random() * 3 - 1.5)
	entry.Drift = Vector3.new(math.random() * 4 - 2, 6, math.random() * 4 - 2)
	entry.Grip.WorldPosition = entry.From
	entry.Label.Text = text
	entry.Label.TextSize = style.Size
	entry.Label.TextColor3 = style.Color
	entry.Gui.Enabled = true
end

local function stepNumbers(now: number)
	for _, entry in numbers do
		if entry.Gui.Enabled then
			local t = (now - entry.Born) / 0.85
			if t >= 1 then
				entry.Gui.Enabled = false
			else
				entry.Grip.WorldPosition = entry.From + entry.Drift * (1 - (1 - t) ^ 2.4)
				local clear = math.max(0, (t - 0.55) / 0.45)
				entry.Label.TextTransparency = clear
				entry.Label.TextStrokeTransparency = 0.2 + clear * 0.8
			end
		end
	end
end

-- Where to go ------------------------------------------------------------------------------------------------

type Marker = { Grip: Attachment, Gui: BillboardGui, Label: TextLabel, At: Vector3? }

local function marker(color: Color3, glyph: string): Marker
	local grip = Instance.new("Attachment")
	grip.Parent = workspace.Terrain
	local gui = board(UDim2.fromOffset(200, 52), math.huge, Vector3.zero)
	gui.Adornee = grip
	gui.AlwaysOnTop = true
	gui.Enabled = false
	Style.glyph(gui, glyph, color, 24, UDim2.new(0.5, 0, 0, 0), Vector2.new(0.5, 0), 0.12)
	return { Grip = grip, Gui = gui, Label = word(gui, "", 13, color, 27), At = nil }
end

local goal: Marker
local wildMarks: { Marker } = {}
local wantedMark: Marker
local wantedName = ""

-- The quest camp, or the quest giver when there is no quest.
local function goalPoint(): (Vector3?, string)
	local data = Link.Data
	if not data then
		return nil, ""
	end
	local quest = data.Quest and Quests.All[data.Quest.Id]
	if quest then
		local island = Islands.Islands[quest.Island]
		for _, camp in island.Camps do
			if camp.Mob == quest.Mob then
				return Land.camp(island, camp) + Vector3.new(0, 14, 0), Text.name("Mob", quest.Mob)
			end
		end
	end
	local best = Quests.best(data.Level, data.Sea)
	if best then
		for _, model in CollectionService:GetTagged("Npc") do
			if model:GetAttribute("Kind") == "Quest" and model:GetAttribute("Island") == best.Island then
				local post = model:FindFirstChild("Post")
				if post and post:IsA("BasePart") then
					return post.Position + Vector3.new(0, 9, 0), Text.name("Npc", "Quest")
				end
			end
		end
		return Land.town(Islands.Islands[best.Island]) + Vector3.new(0, 20, 0), Text.name("Island", best.Island)
	end
	return nil, ""
end

local function show(mark: Marker, at: Vector3?, name: string, hideWithin: number)
	local root = Motion.root()
	if not at or not root then
		mark.Gui.Enabled = false
		return
	end
	local distance = (root.Position - at).Magnitude
	mark.Gui.Enabled = distance > hideWithin
	-- Billboards past the draw distance disappear, so far goals are pulled closer.
	local shown = if distance > 900 then root.Position + (at - root.Position).Unit * 900 else at
	mark.Grip.WorldPosition = shown
	mark.Label.Text = name .. "  " .. Text.ui("Metres", { count = Text.number(distance / 3) })
end

-- Sight through walls --------------------------------------------------------------------------------------------

local glows: { Highlight } = {}

local function sight()
	local root = Motion.root()
	local targets: { Instance } = {}
	if root and player:GetAttribute("Instinct") then
		local near: { { Item: Instance, Distance: number } } = {}
		for _, mob in Bodies.All do
			table.insert(near, { Item = mob.Figure.Model, Distance = (mob.Pos - root.Position).Magnitude })
		end
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local body = other ~= player and character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if character and body then
				table.insert(near, { Item = character, Distance = (body.Position - root.Position).Magnitude * 0.5 })
			end
		end
		table.sort(near, function(a: { Item: Instance, Distance: number }, b: { Item: Instance, Distance: number })
			return a.Distance < b.Distance
		end)
		local data = Link.Data
		local range = Shop.Instinct.Range * (if data and Formula.bonus(data).Sight then 2 else 1)
		-- Roblox draws 31 highlights at most; leave some for others.
		for index = 1, math.min(18, #near) do
			if near[index].Distance < range then
				table.insert(targets, near[index].Item)
			end
		end
	end
	for index = 1, math.max(#glows, #targets) do
		local glow = glows[index]
		if not glow and targets[index] then
			glow = Style.make("Highlight", { FillTransparency = 0.75, FillColor = Color.Bad, OutlineColor = Color.Bad, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, Parent = layer })
			glows[index] = glow
		end
		glow.Adornee = targets[index]
		glow.Enabled = targets[index] ~= nil
	end
end

-- Loop -------------------------------------------------------------------------------------------------------------

local function slow()
	local at, name = goalPoint()
	local data = Link.Data
	local sea = if data then data.Sea else 1
	show(goal, at, name, 45)
	show(wantedMark, wantedMark.At, wantedName, 60)
	for index, wild in MapPage.Wild do
		wildMarks[index] = wildMarks[index] or marker(Color.Shard, "Rune")
		local mark = wildMarks[index]
		show(mark, if player:GetAttribute("PassRuneCompass") and Land.seaAt(wild[3]) == sea then wild[3] + Vector3.new(0, 12, 0) else nil, Text.name("Rune", wild[1]), 20)
	end
	for index = #MapPage.Wild + 1, #wildMarks do
		wildMarks[index].Gui.Enabled = false
	end
	for id, tag in mobTags do
		local mob = Bodies.All[id]
		if mob then
			local line = mobLine(mob)
			if tag.Name.Text ~= line then
				tag.Name.Text = line
			end
			if tag.Share ~= mob.Share then
				tag.Share = mob.Share
				tag.Bar.Set(mob.Share)
			end
		end
	end
	sight()
end

function Tags.start()
	local _, gui = Style.screen("Tags", 0)
	layer = gui
	goal = marker(Color.Accent, "Quest")
	wantedMark = marker(Color.Bad, "Instinct")

	Bodies.Added:Connect(mobTag)
	for _, mob in Bodies.All do
		if not mobTags[mob.Id] then
			mobTag(mob)
		end
	end
	Bodies.Removed:Connect(function(mob: Bodies.Mob)
		local tag = mobTags[mob.Id]
		if tag then
			tag.Gui:Destroy()
			mobTags[mob.Id] = nil
		end
	end)

	for _, other in Players:GetPlayers() do
		dress(other)
	end
	Players.PlayerAdded:Connect(dress)

	local function npcs()
		for _, model in CollectionService:GetTagged("Npc") do
			task.spawn(npcTag, model)
		end
	end
	npcs()
	CollectionService:GetInstanceAddedSignal("Npc"):Connect(npcTag)
	CollectionService:GetInstanceRemovedSignal("Npc"):Connect(function(model: Instance)
		if npcTags[model] then
			npcTags[model]:Destroy()
			npcTags[model] = nil
		end
	end)
	for _, item in workspace:GetDescendants() do
		wordPrompt(item)
	end
	workspace.DescendantAdded:Connect(function(item: Instance)
		if item:IsA("ProximityPrompt") then
			-- Attributes of the model may arrive a moment later.
			task.defer(wordPrompt, item)
		end
	end)
	Link.Relabel:Connect(function()
		npcs()
		for _, item in workspace:GetDescendants() do
			wordPrompt(item)
		end
	end)

	Link.on("Hits", function(_target: number, amount: number, position: Vector3, tone: string)
		pop(position, if tone == "Reflex" or tone == "Dodge" or (tone == "Block" and amount <= 0) then Text.ui("Hit" .. tone) else Text.short(amount), tone)
		if tone == "Plain" or tone == "Skill" then
			Sounds.at("Hit", position, if tone == "Skill" then 0.7 else 1)
		end
	end)
	Link.on("World", function(kind: string, a: any, b: any, c: any)
		if kind == "Wild" then
			MapPage.Wild = a
		elseif kind == "Wanted" then
			local data = Link.Data
			wantedMark.At = if b and c and data and data.Sea == a then c + Vector3.new(0, 14, 0) else nil
			wantedName = Text.ui("WantedMark")
		end
	end)

	local nextSlow = 0
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		stepNumbers(now)
		if now > nextSlow then
			nextSlow = now + 0.15
			slow()
		end
	end)
end

return Tags
