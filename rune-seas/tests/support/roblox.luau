-- A small Roblox for the command line: instances, signals, a virtual clock, remotes,
-- DataStores. It checks names and types against Roblox's own API dump, so a wrong
-- property or enum fails here. It is NOT the engine: no physics, rendering or network.
local T = TYPES
local rawType = type

local Roblox = { Errors = {}, Warnings = {}, Remote = {}, Quiet = true }

-- typeof / type ---------------------------------------------------------------------
local function typeName(value)
	if rawType(value) == "table" then
		local meta = getmetatable(value)
		if rawType(meta) == "table" and meta.__type then return meta.__type end
	end
	return rawType(value)
end
Roblox.typeof = typeName
function Roblox.type(value)
	local name = typeName(value)
	if name == "Vector3" then return "vector" end
	return if name ~= rawType(value) then "userdata" else name
end

-- Enums --------------------------------------------------------------------------------
local Enum = {}
local enumItem = { __type = "EnumItem", __tostring = function(item) return "Enum." .. item.EnumType.Name .. "." .. item.Name end }
for name, items in API.Enums do
	local group = {} -- some enums have an item called "Name", so the enum's own name lives apart
	local kind = { Name = name }
	local meta = { __type = "Enum", __index = function(_, key) error(tostring(key) .. " is not a valid member of Enum." .. name, 2) end }
	local list = {}
	for item, value in items do
		local entry = setmetatable({ Name = item, Value = value, EnumType = kind }, enumItem)
		rawset(group, item, entry)
		table.insert(list, entry)
	end
	table.sort(list, function(a, b) return a.Value < b.Value end)
	rawset(group, "GetEnumItems", function() return list end)
	Enum[name] = setmetatable(group, meta)
end
setmetatable(Enum, { __index = function(_, key) error("Enum." .. tostring(key) .. " is unknown", 2) end })
Roblox.Enum = Enum

-- Scheduler ----------------------------------------------------------------------------
local clock = 0
local order = 0
local heap = {}
local START = 1790000000 -- a fixed wall clock, September 2026
Roblox.START = START
local function push(event)
	order += 1
	event.Order = order
	local index = #heap + 1
	heap[index] = event
	while index > 1 do
		local parent = index // 2
		local a, b = heap[parent], heap[index]
		if a.At < b.At or (a.At == b.At and a.Order < b.Order) then break end
		heap[parent], heap[index] = b, a
		index = parent
	end
end
local function pop()
	local top = heap[1]
	local last = table.remove(heap)
	if #heap > 0 then
		heap[1] = last
		local index = 1
		while true do
			local child = index * 2
			if child > #heap then break end
			if child < #heap and (heap[child + 1].At < heap[child].At or (heap[child + 1].At == heap[child].At and heap[child + 1].Order < heap[child].Order)) then
				child += 1
			end
			local a, b = heap[index], heap[child]
			if a.At < b.At or (a.At == b.At and a.Order < b.Order) then break end
			heap[index], heap[child] = b, a
			index = child
		end
	end
	return top
end

local cancelled = setmetatable({}, { __mode = "k" })
local function report(thread, problem)
	local text = tostring(problem) .. "\n" .. debug.traceback(thread)
	table.insert(Roblox.Errors, text)
	if not Roblox.Quiet then print("SCRIPT ERROR: " .. text) end
end
local function resume(thread, ...)
	if cancelled[thread] or coroutine.status(thread) == "dead" then return end
	local ok, problem = coroutine.resume(thread, ...)
	if not ok then report(thread, problem) end
end
local task = {}
local function threadOf(work)
	return if rawType(work) == "thread" then work else coroutine.create(work)
end
function task.spawn(work, ...)
	local thread = threadOf(work)
	resume(thread, ...)
	return thread
end
function task.defer(work, ...)
	local thread = threadOf(work)
	push({ At = clock, Thread = thread, Args = table.pack(...) })
	return thread
end
function task.delay(seconds, work, ...)
	local thread = threadOf(work)
	push({ At = clock + math.max(seconds or 0, 0), Thread = thread, Args = table.pack(...) })
	return thread
end
function task.wait(seconds)
	local from = clock
	push({ At = clock + math.max(seconds or 0, 1 / 60), Thread = coroutine.running(), Args = { n = 0 } })
	coroutine.yield()
	return clock - from
end
function task.cancel(thread)
	cancelled[thread] = true
end
Roblox.task = task

-- Runs everything that is due in the next `seconds`. Frame > 0 also fires frame signals.
Roblox.Frame = 0
Roblox.OnFrame = nil
function Roblox.advance(seconds)
	local stop = clock + seconds
	while true do
		local frameAt = if Roblox.Frame > 0 then (Roblox.NextFrame or clock) else math.huge
		local due = heap[1] and heap[1].At or math.huge
		local at = math.min(frameAt, due)
		if at > stop then break end
		clock = math.max(clock, at)
		if frameAt <= due then
			Roblox.NextFrame = frameAt + Roblox.Frame
			Roblox.OnFrame(Roblox.Frame)
		else
			local event = pop()
			resume(event.Thread, table.unpack(event.Args, 1, event.Args.n))
		end
	end
	clock = stop
end
function Roblox.now() return clock end
Roblox.os = {
	clock = function() return clock end,
	time = function(t) return if t then os.time(t) else START + math.floor(clock) end,
	date = function(format, t) return os.date(format, t or START + math.floor(clock)) end,
}

-- Signals ---------------------------------------------------------------------------------
local signalMeta = { __type = "RBXScriptSignal" }
signalMeta.__index = signalMeta
local connectionMeta = { __type = "RBXScriptConnection" }
connectionMeta.__index = connectionMeta
function connectionMeta.Disconnect(self)
	self.Connected = false
	local index = table.find(self.Signal.List, self)
	if index then table.remove(self.Signal.List, index) end
end
function Roblox.signal()
	return setmetatable({ List = {} }, signalMeta)
end
function signalMeta.Connect(self, handler)
	assert(rawType(handler) == "function", "Connect needs a function")
	local connection = setmetatable({ Connected = true, Signal = self, Handler = handler }, connectionMeta)
	table.insert(self.List, connection)
	return connection
end
function signalMeta.Once(self, handler)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		handler(...)
	end)
	return connection
end
function signalMeta.Wait(self)
	local thread = coroutine.running()
	self:Once(function(...) task.spawn(thread, ...) end)
	return coroutine.yield()
end
function signalMeta.Fire(self, ...)
	if #self.List == 0 then return end
	for _, connection in table.clone(self.List) do
		if connection.Connected then task.spawn(connection.Handler, ...) end
	end
end

-- Instances ----------------------------------------------------------------------------------
local memberCache = {}
local function member(class, name)
	local cache = memberCache[class]
	if not cache then
		cache = {}
		memberCache[class] = cache
	end
	local found = cache[name]
	if found == nil then
		found = false
		local at = class
		while at do
			local entry = API.Classes[at]
			if not entry then break end
			if entry.Members[name] then
				found = entry.Members[name]
				break
			end
			at = entry.Super
		end
		cache[name] = found
	end
	return found
end
local function isA(class, name)
	while class do
		if class == name then return true end
		local entry = API.Classes[class]
		class = entry and entry.Super
	end
	return false
end

local function numbers(text)
	local out = {}
	for piece in string.gmatch(text, "%-?[%d%.]+e?%-?%d*") do table.insert(out, tonumber(piece) or 0) end
	return out
end
local PARSE = {
	Vector3 = function(t) local n = numbers(t) return T.Vector3.new(n[1], n[2], n[3]) end,
	Vector2 = function(t) local n = numbers(t) return T.Vector2.new(n[1], n[2]) end,
	Color3 = function(t) local n = numbers(t) return T.Color3.new(n[1], n[2], n[3]) end,
	UDim2 = function(t) local n = numbers(t) return T.UDim2.new(n[1], n[2], n[3], n[4]) end,
	UDim = function(t) local n = numbers(t) return T.UDim.new(n[1], n[2]) end,
	CFrame = function() return T.CFrame.identity end,
	NumberRange = function(t) local n = numbers(t) return T.NumberRange.new(n[1] or 0, n[2]) end,
	NumberSequence = function() return T.NumberSequence.new(1) end,
	ColorSequence = function() return T.ColorSequence.new(T.Color3.new(1, 1, 1)) end,
	BrickColor = function() return "Medium stone grey" end,
	Font = function() return T.FontFace("rbxasset://fonts/families/SourceSansPro.json") end,
}
-- The API dump leaves out defaults that live on abstract classes.
local KNOWN = {
	Enabled = true, Visible = true, Interactable = true, ResetOnSpawn = true, AutoButtonColor = true, ZIndex = 1, BorderSizePixel = 1,
	CanCollide = true, CanQuery = true, CanTouch = true, CastShadow = true, Archivable = true, Gravity = 196.2,
	BackgroundColor3 = T.Color3.fromRGB(163, 162, 165), Color = T.Color3.fromRGB(163, 162, 165), Material = Enum.Material.Plastic,
}
local function defaultOf(entry, key)
	if entry[3] == "__api_dump_class_not_creatable__" and KNOWN[key] ~= nil and not string.find(entry[2], "BrickColor", 1, true) then
		return KNOWN[key]
	end
	local category, name = string.match(entry[2], "^(%w+):(.+)$")
	local text = entry[3]
	if string.find(text, "__api_dump") then text = "" end
	if category == "Primitive" then
		if name == "bool" then return text == "true" end
		if name == "string" then return text end
		if text == "INF" then return math.huge end
		return tonumber(text) or 0
	elseif category == "Enum" then
		return if text ~= "" then Enum[name][text] else Enum[name]:GetEnumItems()[1]
	elseif category == "DataType" then
		return if PARSE[name] then PARSE[name](text) elseif name == "Content" or name == "ContentId" then "" else nil
	end
	return nil
end
local function accepts(entry, value)
	local category, name = string.match(entry[2], "^(%w+):(.+)$")
	local got = typeName(value)
	if category == "Primitive" then
		if name == "bool" then return got == "boolean" end
		if name == "string" then return got == "string" end
		return got == "number" and value == value
	elseif category == "Enum" then
		return got == "EnumItem" and value.EnumType.Name == name
	elseif category == "Class" then
		return value == nil or got == "Instance" and isA(value.ClassName, name)
	elseif name == "ContentId" or name == "Content" or name == "BrickColor" then
		return got == "string"
	elseif string.find(name, "^Optional") then
		return true
	end
	return got == name
end

local instanceMeta = { __type = "Instance" }
local Methods = {}
Roblox.Methods = Methods
local methodCache = {}
local function methodOf(class, name)
	local cache = methodCache[class]
	if not cache then
		cache = {}
		methodCache[class] = cache
	end
	local found = cache[name]
	if found == nil then
		found = false
		local at = class
		while at do
			if Methods[at] and Methods[at][name] then
				found = Methods[at][name]
				break
			end
			local entry = API.Classes[at]
			at = entry and entry.Super
		end
		cache[name] = found
	end
	return found
end

local count = 0
local function create(class)
	assert(API.Classes[class], "Unknown class " .. tostring(class) .. " (run tools/update-api.mjs if it is real)")
	count += 1
	local self = { _class = class, _props = { Name = class, ClassName = class }, _children = {}, _attributes = {}, _signals = {}, _id = count }
	return setmetatable(self, instanceMeta)
end
Roblox.create = create

local function signalOf(self, name)
	local found = self._signals[name]
	if not found then
		found = Roblox.signal()
		self._signals[name] = found
	end
	return found
end
Roblox.signalOf = signalOf

instanceMeta.__tostring = function(self) return self._props.Name end
instanceMeta.__index = function(self, key)
	local props = rawget(self, "_props")
	local value = props[key]
	if value ~= nil then return value end
	if key == "Parent" then return nil end
	local class = rawget(self, "_class")
	local method = methodOf(class, key)
	if method then return method end
	local entry = member(class, key)
	if entry then
		if entry[1] == "E" then return signalOf(self, key) end
		if entry[1] == "P" then
			local default = defaultOf(entry, key)
			props[key] = default
			return default
		end
		if entry[1] == "C" then return nil end
	end
	for _, child in rawget(self, "_children") do
		if child._props.Name == key then return child end
	end
	if entry then error("The test runtime has no " .. class .. ":" .. tostring(key) .. "()", 2) end
	error(tostring(key) .. " is not a valid member of " .. class .. " \"" .. tostring(props.Name) .. "\"", 2)
end

local function descend(self, visit)
	for _, child in table.clone(self._children) do
		visit(child)
		descend(child, visit)
	end
end
local function inWorld(self)
	while self do
		if self == Roblox.game then return true end
		self = self._props.Parent
	end
	return false
end
local tagged = {} -- tag -> { [instance] = true }
local tagSignals = {}
local function tagSignal(tag, kind)
	tagSignals[tag] = tagSignals[tag] or {}
	tagSignals[tag][kind] = tagSignals[tag][kind] or Roblox.signal()
	return tagSignals[tag][kind]
end
local function tagsChanged(self, present)
	local function visit(item)
		for tag in rawget(item, "_tags") or {} do
			tagSignal(tag, if present then "Added" else "Removed"):Fire(item)
		end
	end
	visit(self)
	descend(self, visit)
end

local function reparent(self, parent)
	local old = self._props.Parent
	if old == parent then return end
	assert(not rawget(self, "_dead") or parent == nil, "The Parent property of " .. self.Name .. " is locked")
	local before = inWorld(self)
	if old then
		local index = table.find(old._children, self)
		if index then table.remove(old._children, index) end
	end
	self._props.Parent = parent
	if parent then
		assert(typeName(parent) == "Instance", "Parent must be an Instance")
		table.insert(parent._children, self)
	end
	local after = inWorld(self)
	if old and old._signals.ChildRemoved then old._signals.ChildRemoved:Fire(self) end
	if parent then
		if parent._signals.ChildAdded then parent._signals.ChildAdded:Fire(self) end
		local at = parent
		while at do
			if at._signals.DescendantAdded then
				at._signals.DescendantAdded:Fire(self)
				descend(self, function(item) at._signals.DescendantAdded:Fire(item) end)
			end
			at = at._props.Parent
		end
	end
	if before ~= after then tagsChanged(self, after) end
	if self._signals.AncestryChanged then self._signals.AncestryChanged:Fire(self, parent) end
end

function Roblox.set(self, key, value) -- past ReadOnly
	self._props[key] = value
	if self._signals["Changed:" .. key] then self._signals["Changed:" .. key]:Fire() end
	if self._signals.Changed then self._signals.Changed:Fire(key) end
end
instanceMeta.__newindex = function(self, key, value)
	if key == "Parent" then
		reparent(self, value)
		return
	end
	local class = self._class
	local entry = member(class, key)
	if not entry then error(tostring(key) .. " is not a valid member of " .. class .. " \"" .. self.Name .. "\"", 2) end
	if entry[1] == "C" then
		rawset(self._props, key, value)
		return
	end
	if entry[1] ~= "P" then error(tostring(key) .. " cannot be assigned to", 2) end
	if entry[4] == 1 then error(key .. " is read-only on " .. class, 2) end
	if not accepts(entry, value) then
		error("invalid value for " .. class .. "." .. key .. " (" .. entry[2] .. " expected, got " .. typeName(value) .. ")", 2)
	end
	if self._props[key] ~= value then
		local hook = Roblox.Hooks[key]
		if hook then value = hook(self, value) end
		Roblox.set(self, key, value)
	end
end
Roblox.Hooks = {}

local Instance = { new = function(class, parent)
	local entry = API.Classes[class]
	assert(entry, "Unable to create an Instance of type \"" .. tostring(class) .. "\"")
	assert(not entry.Locked, class .. " cannot be created")
	assert(parent == nil, "Instance.new(class, parent) is slow; set Parent last")
	return create(class)
end }

Methods.Instance = {
	IsA = function(self, name) return isA(self._class, name) end,
	GetChildren = function(self) return table.clone(self._children) end,
	GetDescendants = function(self)
		local out = {}
		descend(self, function(item) table.insert(out, item) end)
		return out
	end,
	FindFirstChild = function(self, name, deep)
		for _, child in self._children do
			if child._props.Name == name then return child end
		end
		if deep then
			for _, child in self._children do
				local found = child:FindFirstChild(name, true)
				if found then return found end
			end
		end
		return nil
	end,
	FindFirstChildOfClass = function(self, class)
		for _, child in self._children do
			if child._class == class then return child end
		end
		return nil
	end,
	FindFirstChildWhichIsA = function(self, class, deep)
		for _, child in if deep then self:GetDescendants() else self._children do
			if isA(child._class, class) then return child end
		end
		return nil
	end,
	FindFirstAncestorOfClass = function(self, class)
		local at = self._props.Parent
		while at and at._class ~= class do at = at._props.Parent end
		return at
	end,
	WaitForChild = function(self, name, seconds)
		local waited = 0
		while true do
			local found = self:FindFirstChild(name)
			if found then return found end
			if waited >= (seconds or 30) then
				if not seconds then error("Infinite yield possible on " .. self.Name .. ":WaitForChild(" .. name .. ")", 2) end
				return nil
			end
			waited += task.wait(0.05)
		end
	end,
	IsDescendantOf = function(self, other)
		local at = self._props.Parent
		while at do
			if at == other then return true end
			at = at._props.Parent
		end
		return other == nil
	end,
	IsAncestorOf = function(self, other) return other:IsDescendantOf(self) end,
	GetFullName = function(self)
		local at, out = self._props.Parent, self.Name
		while at and at ~= Roblox.game do out = at.Name .. "." .. out at = at._props.Parent end
		return out
	end,
	Destroy = function(self)
		if rawget(self, "_dead") then return end
		if self._signals.Destroying then self._signals.Destroying:Fire() end
		for _, child in table.clone(self._children) do child:Destroy() end
		reparent(self, nil)
		rawset(self, "_dead", true)
		for _, signal in self._signals do table.clear(signal.List) end
	end,
	ClearAllChildren = function(self) for _, child in table.clone(self._children) do child:Destroy() end end,
	Clone = function(self)
		local copy = create(self._class)
		for key, value in self._props do if key ~= "Parent" then copy._props[key] = value end end
		for key, value in self._attributes do copy._attributes[key] = value end
		for _, child in self._children do child:Clone().Parent = copy end
		return copy
	end,
	GetPropertyChangedSignal = function(self, name)
		assert(member(self._class, name), name .. " is not a property of " .. self._class)
		return signalOf(self, "Changed:" .. name)
	end,
	GetAttribute = function(self, name) return self._attributes[name] end,
	GetAttributes = function(self) return table.clone(self._attributes) end,
	SetAttribute = function(self, name, value)
		assert(string.match(name, "^[%w_]+$"), "Bad attribute name " .. tostring(name))
		local kind = typeName(value)
		assert(value == nil or table.find({ "string", "boolean", "number", "Vector3", "Vector2", "Color3", "CFrame", "UDim2", "NumberRange", "EnumItem" }, kind), kind .. " cannot be an attribute")
		if self._attributes[name] ~= value then
			self._attributes[name] = value
			if self._signals["Attribute:" .. name] then self._signals["Attribute:" .. name]:Fire() end
			if self._signals.AttributeChanged then self._signals.AttributeChanged:Fire(name) end
		end
	end,
	GetAttributeChangedSignal = function(self, name) return signalOf(self, "Attribute:" .. name) end,
	AddTag = function(self, tag) Roblox.service("CollectionService"):AddTag(self, tag) end,
	HasTag = function(self, tag) return rawget(self, "_tags") ~= nil and self._tags[tag] == true end,
}

-- Game and services --------------------------------------------------------------------------
Roblox.game = create("DataModel")
Roblox.game._props.Name = "Game"
Roblox.set(Roblox.game, "PlaceId", 0)
Roblox.set(Roblox.game, "JobId", "test-job")
Roblox.set(Roblox.game, "GameId", 1)
local services = {}
function Roblox.service(name)
	if not services[name] then
		services[name] = create(name)
		services[name].Parent = Roblox.game
	end
	return services[name]
end
local closers = {}
Methods.DataModel = {
	GetService = function(_, name) return Roblox.service(name) end,
	IsLoaded = function() return true end,
	BindToClose = function(_, run) table.insert(closers, run) end,
}
function Roblox.close()
	for _, run in closers do task.spawn(run) end
end
local workspace = Roblox.service("Workspace")
Roblox.workspace = workspace
local terrain = create("Terrain")
terrain.Parent = workspace
workspace._props.Terrain = terrain
local camera = create("Camera")
camera.Parent = workspace
workspace._props.CurrentCamera = camera
Roblox.set(camera, "ViewportSize", T.Vector2.new(1280, 720))

Roblox.Voxels = { Chunks = {}, Blocks = {} }
Methods.Terrain = {
	FillBlock = function(_, frame, size, material)
		assert(typeName(frame) == "CFrame" and typeName(size) == "Vector3" and typeName(material) == "EnumItem")
		table.insert(Roblox.Voxels.Blocks, { frame, size, material })
	end,
	WriteVoxels = function(_, region, resolution, materials, occupancy)
		assert(resolution == 4, "resolution must be 4")
		local size = (region.High - region.Low) / 4
		assert(#materials == size.X and #materials[1] == size.Y and #materials[1][1] == size.Z, "voxel array does not match the region")
		assert(#occupancy == size.X and #occupancy[size.X] == size.Y and #occupancy[size.X][size.Y] == size.Z)
		for _, side in { region.Low, region.High } do
			assert(side.X % 4 == 0 and side.Y % 4 == 0 and side.Z % 4 == 0, "region is off the voxel grid")
		end
		if Roblox.KeepVoxels then table.insert(Roblox.Voxels.Chunks, { region.Low, materials, occupancy }) end
	end,
	Clear = function() end,
	SetMaterialColor = function() end,
}
-- The harness gives the ground; parts are ignored.
Roblox.groundAt = function(_x, _z) return -1e9 end
Methods.WorldRoot = {
	Raycast = function(_, origin, direction, _params)
		assert(typeName(origin) == "Vector3" and typeName(direction) == "Vector3")
		local steps = math.max(1, math.ceil(direction.Magnitude))
		for index = 0, steps do
			local point = origin + direction * (index / steps)
			local ground = Roblox.groundAt(point.X, point.Z)
			if point.Y <= ground then
				return { Position = T.Vector3.new(point.X, ground, point.Z), Normal = T.Vector3.yAxis, Instance = terrain, Material = Enum.Material.Grass, Distance = direction.Magnitude * index / steps }
			end
		end
		return nil
	end,
	BulkMoveTo = function(_, parts, frames, _mode)
		assert(#parts == #frames, "BulkMoveTo needs one CFrame per part")
		for index, part in parts do part._props.CFrame, part._props.Position = frames[index], frames[index].Position end
	end,
	GetPartBoundsInBox = function() return {} end,
	GetPartBoundsInRadius = function() return {} end,
}
Methods.Workspace = { GetServerTimeNow = function() return START + clock end }

-- Parts keep CFrame, Position and Orientation in step.
Roblox.Hooks.Position = function(self, value)
	if member(self._class, "CFrame") then self._props.CFrame = self.CFrame.Rotation + value end
	return value
end
Roblox.Hooks.CFrame = function(self, value)
	if isA(self._class, "BasePart") then self._props.Position = value.Position end
	return value
end
Methods.BasePart = {
	SetNetworkOwner = function(self, player)
		assert(not self.Anchored, "Network Ownership API cannot be called on Anchored parts")
		rawset(self, "_owner", player)
	end,
	GetNetworkOwner = function(self) return rawget(self, "_owner") end,
	ApplyImpulse = function() end,
	GetMass = function(self) return self.Size.X * self.Size.Y * self.Size.Z * 0.7 end,
}
Methods.PVInstance = {
	GetPivot = function(self)
		if isA(self._class, "BasePart") then return self.CFrame end
		local primary = self.PrimaryPart or self:FindFirstChildWhichIsA("BasePart", true)
		return if primary then primary.CFrame else T.CFrame.identity
	end,
	PivotTo = function(self, target)
		if isA(self._class, "BasePart") then self.CFrame = target return end
		local from = self:GetPivot():Inverse()
		for _, item in self:GetDescendants() do
			if isA(item._class, "BasePart") then item.CFrame = target * (from * item.CFrame) end
		end
	end,
}
Methods.Model = {
	GetExtentsSize = function() return T.Vector3.new(4, 6, 2) end,
	GetBoundingBox = function(self) return self:GetPivot(), T.Vector3.new(4, 6, 2) end,
	MoveTo = function(self, position) self:PivotTo(T.CFrame.new(position)) end,
	ScaleTo = function() end,
}
Methods.Camera = {
	ViewportPointToRay = function(self, x, y)
		local size = self.ViewportSize
		local half = math.tan(math.rad(self.FieldOfView / 2))
		local direction = T.Vector3.new((x / size.X * 2 - 1) * half * size.X / size.Y, (1 - y / size.Y * 2) * half, -1)
		return T.Ray.new(self.CFrame.Position, self.CFrame:VectorToWorldSpace(direction).Unit)
	end,
	WorldToViewportPoint = function(self, point)
		local at = self.CFrame:PointToObjectSpace(point)
		local size = self.ViewportSize
		local half = math.tan(math.rad(self.FieldOfView / 2))
		local depth = -at.Z
		local x = (at.X / (math.max(depth, 0.01) * half * size.X / size.Y) + 1) / 2 * size.X
		local y = (1 - at.Y / (math.max(depth, 0.01) * half)) / 2 * size.Y
		return T.Vector3.new(x, y, depth), depth > 0 and x >= 0 and x <= size.X and y >= 0 and y <= size.Y
	end,
}
Methods.Camera.ScreenPointToRay = Methods.Camera.ViewportPointToRay
Methods.Camera.WorldToScreenPoint = Methods.Camera.WorldToViewportPoint

-- Humanoids -------------------------------------------------------------------------------------
Roblox.Hooks.Health = function(self, value)
	value = math.clamp(value, 0, self.MaxHealth)
	if self._class == "Humanoid" and value <= 0 and self.Health > 0 then
		task.defer(function() signalOf(self, "Died"):Fire() end)
	end
	if self._signals.HealthChanged then self._signals.HealthChanged:Fire(value) end
	return value
end
Roblox.Hooks.Sit = function(self, value)
	if not value and self._props.SeatPart then
		local seat = self._props.SeatPart
		self._props.SeatPart = nil
		Roblox.set(seat, "Occupant", nil)
	end
	return value
end
Methods.Humanoid = {
	ChangeState = function(self, state) rawset(self, "_state", state) end,
	GetState = function(self) return rawget(self, "_state") or Enum.HumanoidStateType.Running end,
	SetStateEnabled = function() end,
	Move = function(self, direction) Roblox.set(self, "MoveDirection", direction) end,
	EquipTool = function() end, UnequipTools = function() end,
	GetPlayingAnimationTracks = function() return {} end,
}
Methods.Animator = { GetPlayingAnimationTracks = function() return {} end }
local function sit(seat, humanoid)
	humanoid._props.SeatPart = seat
	humanoid._props.Sit = true
	Roblox.set(seat, "Occupant", humanoid)
end
Methods.Seat = { Sit = sit }
Methods.VehicleSeat = { Sit = sit }

local R15 = {
	{ "LowerTorso", "HumanoidRootPart", "Root" }, { "UpperTorso", "LowerTorso", "Waist" }, { "Head", "UpperTorso", "Neck" },
	{ "LeftUpperArm", "UpperTorso", "LeftShoulder" }, { "LeftLowerArm", "LeftUpperArm", "LeftElbow" }, { "LeftHand", "LeftLowerArm", "LeftWrist" },
	{ "RightUpperArm", "UpperTorso", "RightShoulder" }, { "RightLowerArm", "RightUpperArm", "RightElbow" }, { "RightHand", "RightLowerArm", "RightWrist" },
	{ "LeftUpperLeg", "LowerTorso", "LeftHip" }, { "LeftLowerLeg", "LeftUpperLeg", "LeftKnee" }, { "LeftFoot", "LeftLowerLeg", "LeftAnkle" },
	{ "RightUpperLeg", "LowerTorso", "RightHip" }, { "RightLowerLeg", "RightUpperLeg", "RightKnee" }, { "RightFoot", "RightLowerLeg", "RightAnkle" },
}
local function body(name)
	local model = create("Model")
	model.Name = name
	local root = create("Part")
	root.Name = "HumanoidRootPart"
	root.Size = T.Vector3.new(2, 2, 1)
	root.Parent = model
	model.PrimaryPart = root
	for _, joint in R15 do
		local part = create("MeshPart")
		part.Name = joint[1]
		part.Parent = model
		local motor = create("Motor6D")
		motor.Name = joint[3]
		motor.Part0 = model:FindFirstChild(joint[2])
		motor.Part1 = part
		motor.Parent = part
	end
	local humanoid = create("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.Parent = model
	create("Animator").Parent = humanoid
	create("Script").Parent = model
	return model
end

-- Players ------------------------------------------------------------------------------------------
local Players = Roblox.service("Players")
Methods.Players = {
	GetPlayers = function(self)
		local out = {}
		for _, child in self._children do if child._class == "Player" then table.insert(out, child) end end
		return out
	end,
	GetPlayerByUserId = function(self, id)
		for _, player in self:GetPlayers() do if player.UserId == id then return player end end
		return nil
	end,
	GetPlayerFromCharacter = function(self, model)
		for _, player in self:GetPlayers() do if player.Character == model and model ~= nil then return player end end
		return nil
	end,
	GetNameFromUserIdAsync = function(_, id) return "Player" .. id end,
	GetUserThumbnailAsync = function() return "", true end,
}
function Methods.Player_load(self)
	if self._props.Character then self._props.Character:Destroy() end
	local model = body(self.Name)
	self._props.Character = model
	model.Parent = workspace
	signalOf(self, "CharacterAdded"):Fire(model)
end
Methods.Player = {
	LoadCharacterAsync = Methods.Player_load,
	Kick = function(self, reason)
		rawset(self, "_kicked", reason or "kicked")
		task.defer(Roblox.leave, self)
	end,
	RequestStreamAroundAsync = function() end,
	GetMouse = function() return create("Mouse") end,
	IsInGroup = function() return false end,
	GetNetworkPing = function() return 0.05 end,
}
function Roblox.join(name, userId, isLocal)
	local player = create("Player")
	if isLocal then Players._props.LocalPlayer = player end
	player.Name = name
	player._props.DisplayName = name
	Roblox.set(player, "UserId", userId)
	player._props.UserId = userId
	local gui = create("PlayerGui")
	gui.Parent = player
	player.Parent = Players
	signalOf(Players, "PlayerAdded"):Fire(player)
	return player
end
function Roblox.leave(player)
	if player.Parent == nil then return end
	signalOf(Players, "PlayerRemoving"):Fire(player)
	if player._props.Character then player._props.Character:Destroy() end
	player.Parent = nil
end

-- Remotes --------------------------------------------------------------------------------------------
-- Copies arguments the way the network does and refuses what would arrive broken.
local function ship(value, path, depth)
	local kind = typeName(value)
	assert(depth < 20, "Remote argument is too deep or cyclic at " .. path)
	if kind == "table" then
		assert(getmetatable(value) == nil, "Remote table with a metatable at " .. path)
		local size, hasText, hasNumber, top = 0, false, false, 0
		for key in value do
			size += 1
			if rawType(key) == "number" then
				hasNumber = true
				top = math.max(top, key)
				assert(key == math.floor(key) and key >= 1, "Remote table with key " .. tostring(key) .. " at " .. path)
			else
				assert(rawType(key) == "string", "Remote table with a " .. typeName(key) .. " key at " .. path)
				hasText = true
			end
		end
		assert(not (hasText and hasNumber), "Remote table mixes list and named keys at " .. path)
		assert(not hasNumber or top == size, "Remote list has a hole at " .. path)
		local copy = {}
		for key, item in value do copy[key] = ship(item, path .. "." .. tostring(key), depth + 1) end
		return copy
	end
	assert(kind ~= "function" and kind ~= "thread", "Remote cannot send a " .. kind .. " at " .. path)
	assert(kind ~= "number" or value == value, "Remote sends NaN at " .. path)
	if kind == "Instance" and not inWorld(value) then return nil end
	if kind == "buffer" then
		local copy = buffer.create(buffer.len(value))
		buffer.copy(copy, 0, value)
		return copy
	end
	return value
end
Roblox.ship = ship
local function shipAll(name, ...)
	local out = table.pack(...)
	for index = 1, out.n do out[index] = ship(out[index], name .. "#" .. index, 0) end
	return out
end
-- Called for every message to a client: (player, remote name, args)
Roblox.OnClient = function(_player, _name, _args) end
local function toClient(self, player, ...)
	assert(typeName(player) == "Instance" and player._class == "Player", "FireClient needs a Player")
	local args = shipAll(self.Name, ...)
	Roblox.OnClient(player, self.Name, args)
	if Players._props.LocalPlayer == player then
		-- Messages wait for the first connection, which then gets all of them.
		local queue = rawget(self, "_queue") or {}
		rawset(self, "_queue", queue)
		table.insert(queue, args)
		local function flush()
			local signal = signalOf(self, "OnClientEvent")
			while #queue > 0 and #signal.List > 0 do
				local first = table.remove(queue, 1)
				signal:Fire(table.unpack(first, 1, first.n))
			end
			if #queue > 0 then
				task.delay(0.05, flush)
			end
		end
		if #queue == 1 or #signalOf(self, "OnClientEvent").List > 0 then flush() end
	end
end
local remote = {
	FireClient = toClient,
	FireAllClients = function(self, ...)
		for _, player in Players:GetPlayers() do toClient(self, player, ...) end
	end,
	FireServer = function(self, ...) Roblox.fromClient(self, Players._props.LocalPlayer, ...) end,
}
Methods.RemoteEvent = remote
Methods.UnreliableRemoteEvent = remote
Methods.BaseRemoteEvent = remote
function Roblox.fromClient(self, player, ...)
	local args = shipAll(self.Name, ...)
	signalOf(self, "OnServerEvent"):Fire(player, table.unpack(args, 1, args.n))
end
function Roblox.invoke(self, player, ...)
	local args = shipAll(self.Name, ...)
	local results = table.pack(self._props.OnServerInvoke(player, table.unpack(args, 1, args.n)))
	return shipAll(self.Name .. ".return", table.unpack(results, 1, results.n))
end
Methods.RemoteFunction = { InvokeServer = function(self, ...)
	local results = Roblox.invoke(self, Players._props.LocalPlayer, ...)
	task.wait(0.05)
	return table.unpack(results, 1, results.n)
end }
Methods.BindableEvent = { Fire = function(self, ...) signalOf(self, "Event"):Fire(...) end }

-- DataStores ---------------------------------------------------------------------------------------------
Roblox.Stores = {}
Roblox.StoreFails = false
Roblox.StoreDelay = 0.1
local function storeCopy(value, path)
	local kind = typeName(value)
	if kind == "table" then
		local copy, text, number = {}, false, false
		for key, item in value do
			if rawType(key) == "number" then number = true else text = true end
			copy[key] = storeCopy(item, path .. "." .. tostring(key))
		end
		assert(not (text and number), "DataStore table mixes keys at " .. path)
		return copy
	end
	assert(kind == "nil" or kind == "string" or kind == "number" or kind == "boolean", "DataStore cannot save " .. kind .. " at " .. path)
	assert(kind ~= "number" or value == value and math.abs(value) < math.huge, "DataStore cannot save " .. tostring(value) .. " at " .. path)
	return value
end
local function storeCall()
	task.wait(Roblox.StoreDelay)
	if Roblox.StoreFails then error("502: API Services rejected request") end
end
local infoMeta = {}
infoMeta.__index = infoMeta
function infoMeta.GetMetadata(self) return self.Meta or {} end
function infoMeta.GetUserIds(self) return self.Users or {} end
local function infoOf(entry)
	return setmetatable({ Meta = entry.Meta, Users = entry.Users, Version = tostring(entry.Version), CreatedTime = 0, UpdatedTime = 0 }, infoMeta)
end
Methods.DataStoreService = {
	GetDataStore = function(_, name)
		local store = create("DataStore")
		store.Name = name
		Roblox.Stores[name] = Roblox.Stores[name] or {}
		return store
	end,
	GetOrderedDataStore = function(_, name)
		local store = create("OrderedDataStore")
		store.Name = name
		Roblox.Stores[name] = Roblox.Stores[name] or {}
		return store
	end,
	GetRequestBudgetForRequestType = function() return 100 end,
}
local dataStore = {
	GetAsync = function(self, key)
		storeCall()
		local entry = Roblox.Stores[self.Name][key]
		if not entry then return nil end
		return storeCopy(entry.Value, key), infoOf(entry)
	end,
	SetAsync = function(self, key, value, users)
		storeCall()
		local entry = Roblox.Stores[self.Name][key] or { Version = 0 }
		Roblox.Stores[self.Name][key] = { Value = storeCopy(value, key), Users = users, Version = entry.Version + 1 }
	end,
	UpdateAsync = function(self, key, change)
		storeCall()
		local entry = Roblox.Stores[self.Name][key]
		local thread = coroutine.create(change)
		local packed = table.pack(coroutine.resume(thread, if entry then storeCopy(entry.Value, key) else nil, if entry then infoOf(entry) else nil))
		if not packed[1] then error(packed[2], 0) end
		assert(coroutine.status(thread) == "dead", "UpdateAsync callback yielded")
		if packed[2] == nil then return nil end
		entry = { Value = storeCopy(packed[2], key), Users = packed[3], Meta = packed[4], Version = (if entry then entry.Version else 0) + 1 }
		Roblox.Stores[self.Name][key] = entry
		return storeCopy(entry.Value, key), infoOf(entry)
	end,
	RemoveAsync = function(self, key) storeCall() Roblox.Stores[self.Name][key] = nil end,
}
Methods.GlobalDataStore = dataStore
Methods.DataStore = dataStore
Methods.OrderedDataStore = {
	GetSortedAsync = function(self, ascending, size)
		storeCall()
		local list = {}
		for key, entry in Roblox.Stores[self.Name] do table.insert(list, { key = key, value = entry.Value }) end
		table.sort(list, function(a, b) return if ascending then a.value < b.value else a.value > b.value end)
		local page = table.move(list, 1, math.min(size, #list), 1, {})
		return { GetCurrentPage = function() return page end, IsFinished = true }
	end,
}
Methods.DataStoreOptions = { SetExperimentalFeatures = function() end }
Methods.MessagingService = {
	SubscribeAsync = function() task.wait(0.05) return { Disconnect = function() end } end,
	PublishAsync = function() task.wait(0.05) end,
}

-- Other services --------------------------------------------------------------------------------------------
local guid = 0
Methods.HttpService = {
	GenerateGUID = function(_, braces)
		guid += 1
		local id = string.format("00000000-0000-4000-8000-%012d", guid)
		return if braces == false then id else "{" .. id .. "}"
	end,
	JSONEncode = function(_, value) return Roblox.json(value) end,
}
Roblox.Studio = false
Methods.RunService = {
	IsStudio = function() return Roblox.Studio end,
	IsServer = function() return true end,
	IsClient = function() return true end,
	IsRunning = function() return true end,
	BindToRenderStep = function(self, name, priority, run)
		local list = rawget(self, "_bound") or {}
		rawset(self, "_bound", list)
		table.insert(list, { Name = name, Priority = priority, Run = run })
		table.sort(list, function(a, b) return a.Priority < b.Priority end)
	end,
	UnbindFromRenderStep = function(self, name)
		local list = rawget(self, "_bound") or {}
		for index = #list, 1, -1 do if list[index].Name == name then table.remove(list, index) end end
	end,
}
Roblox.OnFrame = function(delta)
	local run = Roblox.service("RunService")
	for _, entry in table.clone(rawget(run, "_bound") or {}) do task.spawn(entry.Run, delta) end
	for _, name in { "PreRender", "RenderStepped", "PreAnimation", "Stepped", "PreSimulation", "PostSimulation", "Heartbeat" } do
		local signal = run._signals[name]
		if signal then
			if name == "Stepped" then signal:Fire(clock, delta) else signal:Fire(delta) end
		end
	end
end
Methods.CollectionService = {
	AddTag = function(_, item, tag)
		if not rawget(item, "_tags") then rawset(item, "_tags", {}) end
		if item._tags[tag] then return end
		item._tags[tag] = true
		tagged[tag] = tagged[tag] or setmetatable({}, { __mode = "k" })
		tagged[tag][item] = true
		if inWorld(item) then tagSignal(tag, "Added"):Fire(item) end
	end,
	HasTag = function(_, item, tag) return rawget(item, "_tags") ~= nil and item._tags[tag] == true end,
	GetTagged = function(_, tag)
		local out = {}
		for item in tagged[tag] or {} do if inWorld(item) then table.insert(out, item) end end
		return out
	end,
	GetInstanceAddedSignal = function(_, tag) return tagSignal(tag, "Added") end,
	GetInstanceRemovedSignal = function(_, tag) return tagSignal(tag, "Removed") end,
}
rawset(instanceMeta, "_", nil)
Methods.TweenService = {
	Create = function(_, target, info, goal)
		assert(typeName(target) == "Instance" and typeName(info) == "TweenInfo", "TweenService:Create(instance, TweenInfo, goal)")
		for key, value in goal do
			local entry = member(target._class, key)
			assert(entry and entry[1] == "P", key .. " is not a property of " .. target._class)
			assert(accepts(entry, value), "Tween goal " .. key .. " has the wrong type")
		end
		local tween = create("Tween")
		tween._props.Instance = target
		rawset(tween, "_goal", goal)
		rawset(tween, "_info", info)
		return tween
	end,
	GetValue = function(_, alpha) return math.clamp(alpha, 0, 1) end,
}
Methods.TweenBase = {
	Play = function(self)
		rawset(self, "_run", (rawget(self, "_run") or 0) + 1)
		local run = self._run
		local info = self._info
		if info.RepeatCount < 0 then return end
		task.delay(info.DelayTime + info.Time, function()
			if self._run == run and not rawget(self._props.Instance, "_dead") then
				if not info.Reverses then for key, value in self._goal do self._props.Instance[key] = value end end
				signalOf(self, "Completed"):Fire(Enum.PlaybackState.Completed)
			end
		end)
	end,
	Cancel = function(self) rawset(self, "_run", -1) end,
	Pause = function(self) rawset(self, "_run", -1) end,
}
Methods.TextService = {
	FilterStringAsync = function(_, text)
		task.wait(0.05)
		local clean = if string.find(string.lower(text), "badword") then "####" else text
		return { GetNonChatStringForBroadcastAsync = function() return clean end }
	end,
	GetTextSize = function(_, text, size) return T.Vector2.new((utf8.len(text) or #text) * size * 0.52, size * 1.2) end,
}
Roblox.OwnedPasses = {}
Methods.MarketplaceService = {
	UserOwnsGamePassAsync = function(_, userId, id) task.wait(0.05) return (Roblox.OwnedPasses[userId] or {})[id] == true end,
	PromptGamePassPurchase = function() end, PromptProductPurchase = function() end,
	GetProductInfoAsync = function() return { PriceInRobux = 1 } end,
}
Roblox.Keys = {}
Methods.UserInputService = {
	IsKeyDown = function(_, key) return Roblox.Keys[key.Name] == true end,
	IsMouseButtonPressed = function() return false end,
	GetMouseLocation = function() return T.Vector2.new(640, 300) end,
	GetFocusedTextBox = function() return nil end,
	GetGamepadConnected = function() return false end,
	GetLastInputType = function() return Enum.UserInputType.MouseMovement end,
	GetStringForKeyCode = function(_, key) return key.Name end,
}
Methods.ContextActionService = { BindAction = function() end, BindActionAtPriority = function() end, UnbindAction = function() end }
Methods.GuiService = { GetGuiInset = function() return T.Vector2.new(0, 58), T.Vector2.new(0, 0) end }
Methods.StarterGui = { SetCoreGuiEnabled = function() end, SetCore = function() end, GetCoreGuiEnabled = function() return true end }
Methods.Sound = { Play = function(self) rawset(self, "_plays", (rawget(self, "_plays") or 0) + 1) end, Stop = function() end, Pause = function() end }
Methods.SoundService = { PlayLocalSound = function() end }
Methods.Debris = { AddItem = function(_, item, seconds) task.delay(seconds or 10, function() item:Destroy() end) end }
Methods.ParticleEmitter = { Emit = function(_, amount) assert(rawType(amount) == "number") end, Clear = function() end }
Methods.GuiObject = { TweenPosition = function() end }
Methods.TextBox = { CaptureFocus = function() end, ReleaseFocus = function(self) signalOf(self, "FocusLost"):Fire(true) end }
Methods.ProximityPrompt = { InputHoldBegin = function() end, InputHoldEnd = function() end }
Methods.LayerCollector = {}
Methods.BasePlayerGui = {}

Roblox.Instance = Instance

-- JSON for saves in pictures and logs.
function Roblox.json(value)
	local kind = typeName(value)
	if kind == "table" then
		local parts = {}
		if #value > 0 then
			for _, item in value do table.insert(parts, Roblox.json(item)) end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		for key, item in value do table.insert(parts, Roblox.json(tostring(key)) .. ":" .. Roblox.json(item)) end
		return "{" .. table.concat(parts, ",") .. "}"
	elseif kind == "string" then
		return '"' .. string.gsub(string.gsub(string.gsub(value, "\\", "\\\\"), '"', '\\"'), "\n", "\\n") .. '"'
	elseif kind == "number" then
		return if value == math.floor(value) and math.abs(value) < 1e15 then string.format("%d", value) elseif value ~= value or math.abs(value) == math.huge then "null" else string.format("%.4f", value)
	elseif kind == "boolean" then
		return tostring(value)
	end
	return "null"
end

-- Scripts ----------------------------------------------------------------------------------------------------
-- Server and client load their own copy of every module, like the engine.
local sources = {}
local loaded = { Server = {}, Client = {} }
function Roblox.addScript(path, class, source)
	local at = Roblox.game
	local names = string.split(path, "/")
	for index, name in names do
		local child = at:FindFirstChild(name)
		if not child then
			if at == Roblox.game then
				child = Roblox.service(name)
			else
				child = create(if index == #names then class elseif name == "StarterPlayerScripts" then "StarterPlayerScripts" else "Folder")
				child.Name = name
				child.Parent = at
			end
		end
		at = child
	end
	sources[at] = { Source = source, Path = path }
	return at
end

local function environment(side, script)
	local env = {
		script = script, game = Roblox.game, workspace = workspace, Enum = Enum, Instance = Instance, task = task,
		typeof = Roblox.typeof, type = Roblox.type, os = Roblox.os, tick = function() return START + clock end,
		warn = function(...)
			local out = {}
			for _, item in { ... } do table.insert(out, tostring(item)) end
			table.insert(Roblox.Warnings, table.concat(out, " "))
		end,
	}
	for name, value in T do env[name] = value end
	env.require = function(module)
		assert(typeName(module) == "Instance" and module._class == "ModuleScript", "require needs a ModuleScript")
		local cache = loaded[side]
		if cache[module] == nil then
			cache[module] = "loading"
			local run = assert(loadstring(sources[module].Source, "=" .. sources[module].Path))
			setfenv(run, environment(side, module))
			local value = run()
			assert(value ~= nil, sources[module].Path .. " must return one value")
			cache[module] = value
		end
		assert(cache[module] ~= "loading", "Cyclic require of " .. sources[module].Path)
		return cache[module]
	end
	env.spawn = nil
	return setmetatable(env, { __index = getfenv(0) })
end
function Roblox.run(side, script)
	local run = assert(loadstring(sources[script].Source, "=" .. sources[script].Path))
	setfenv(run, environment(side, script))
	task.spawn(run)
end
-- For tests: the module as the given side sees it.
function Roblox.module(side, path)
	local at = Roblox.game
	for _, name in string.split(path, "/") do at = at:FindFirstChild(name) end
	return environment(side, at).require(at)
end
function Roblox.forget(side) loaded[side] = {} end

return Roblox
