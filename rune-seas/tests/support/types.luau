-- Roblox value types for running the game outside Studio. Only what the game uses,
-- with the same results as the engine (float64 instead of float32).
local Types = {}

local function kind(name)
	local meta = { __type = name }
	return meta
end

-- Vector2 -------------------------------------------------------------------------
local V2 = kind("Vector2")
local v2methods = {}
local function vec2(x, y)
	return setmetatable({ X = x or 0, Y = y or 0 }, V2)
end
V2.__index = function(self, key)
	if key == "Magnitude" then
		return math.sqrt(self.X ^ 2 + self.Y ^ 2)
	elseif key == "Unit" then
		local size = math.sqrt(self.X ^ 2 + self.Y ^ 2)
		return vec2(self.X / size, self.Y / size)
	end
	return v2methods[key] or error("no member " .. tostring(key) .. " on Vector2", 2)
end
V2.__newindex = function(_, key) error("Vector2." .. tostring(key) .. " is read-only", 2) end
V2.__add = function(a, b) return vec2(a.X + b.X, a.Y + b.Y) end
V2.__sub = function(a, b) return vec2(a.X - b.X, a.Y - b.Y) end
V2.__unm = function(a) return vec2(-a.X, -a.Y) end
V2.__mul = function(a, b)
	if type(a) == "number" then return vec2(a * b.X, a * b.Y) end
	if type(b) == "number" then return vec2(a.X * b, a.Y * b) end
	return vec2(a.X * b.X, a.Y * b.Y)
end
V2.__div = function(a, b)
	if type(b) == "number" then return vec2(a.X / b, a.Y / b) end
	return vec2(a.X / b.X, a.Y / b.Y)
end
V2.__eq = function(a, b) return a.X == b.X and a.Y == b.Y end
V2.__tostring = function(a) return a.X .. ", " .. a.Y end
function v2methods.Lerp(a, b, t) return a + (b - a) * t end
function v2methods.Dot(a, b) return a.X * b.X + a.Y * b.Y end
Types.Vector2 = { new = vec2, zero = vec2(0, 0), one = vec2(1, 1), xAxis = vec2(1, 0), yAxis = vec2(0, 1) }

-- Vector3 -------------------------------------------------------------------------
local V3 = kind("Vector3")
local v3methods = {}
local function vec(x, y, z)
	return setmetatable({ X = x, Y = y, Z = z }, V3)
end
V3.__index = function(self, key)
	if key == "Magnitude" then
		return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
	elseif key == "Unit" then
		local size = math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
		return vec(self.X / size, self.Y / size, self.Z / size)
	end
	return v3methods[key] or error("no member " .. tostring(key) .. " on Vector3", 2)
end
V3.__newindex = function(_, key) error("Vector3." .. tostring(key) .. " is read-only", 2) end
V3.__add = function(a, b) return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
V3.__sub = function(a, b) return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
V3.__unm = function(a) return vec(-a.X, -a.Y, -a.Z) end
V3.__mul = function(a, b)
	if type(a) == "number" then return vec(a * b.X, a * b.Y, a * b.Z) end
	if type(b) == "number" then return vec(a.X * b, a.Y * b, a.Z * b) end
	return vec(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
V3.__div = function(a, b)
	if type(b) == "number" then return vec(a.X / b, a.Y / b, a.Z / b) end
	if type(a) == "number" then return vec(a / b.X, a / b.Y, a / b.Z) end
	return vec(a.X / b.X, a.Y / b.Y, a.Z / b.Z)
end
V3.__eq = function(a, b) return a.X == b.X and a.Y == b.Y and a.Z == b.Z end
V3.__tostring = function(a) return string.format("%.3f, %.3f, %.3f", a.X, a.Y, a.Z) end
function v3methods.Dot(a, b) return a.X * b.X + a.Y * b.Y + a.Z * b.Z end
function v3methods.Cross(a, b)
	return vec(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X)
end
function v3methods.Lerp(a, b, t) return vec(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t, a.Z + (b.Z - a.Z) * t) end
function v3methods.FuzzyEq(a, b, e) return (a - b).Magnitude <= (e or 1e-5) end
Types.Vector3 = {
	new = function(x, y, z)
		x, y, z = x or 0, y or 0, z or 0
		assert(type(x) == "number" and type(y) == "number" and type(z) == "number", "Vector3.new needs numbers")
		return vec(x, y, z)
	end,
	zero = vec(0, 0, 0), one = vec(1, 1, 1), xAxis = vec(1, 0, 0), yAxis = vec(0, 1, 0), zAxis = vec(0, 0, 1),
}

-- CFrame ----------------------------------------------------------------------------
-- Stored as position + rows of the rotation matrix, like GetComponents().
local CF = kind("CFrame")
local cfmethods = {}
local function cf(x, y, z, a, b, c, d, e, f, g, h, i)
	return setmetatable({ x = x, y = y, z = z, a = a, b = b, c = c, d = d, e = e, f = f, g = g, h = h, i = i }, CF)
end
local function fromAxes(position, right, up, back)
	return cf(position.X, position.Y, position.Z, right.X, up.X, back.X, right.Y, up.Y, back.Y, right.Z, up.Z, back.Z)
end
CF.__index = function(m, key)
	if key == "Position" or key == "p" then return vec(m.x, m.y, m.z)
	elseif key == "X" then return m.x
	elseif key == "Y" then return m.y
	elseif key == "Z" then return m.z
	elseif key == "Rotation" then return cf(0, 0, 0, m.a, m.b, m.c, m.d, m.e, m.f, m.g, m.h, m.i)
	elseif key == "LookVector" then return vec(-m.c, -m.f, -m.i)
	elseif key == "RightVector" or key == "XVector" then return vec(m.a, m.d, m.g)
	elseif key == "UpVector" or key == "YVector" then return vec(m.b, m.e, m.h)
	elseif key == "ZVector" then return vec(m.c, m.f, m.i)
	end
	return cfmethods[key] or error("no member " .. tostring(key) .. " on CFrame", 2)
end
CF.__newindex = nil
local function rotate(m, v)
	return vec(m.a * v.X + m.b * v.Y + m.c * v.Z, m.d * v.X + m.e * v.Y + m.f * v.Z, m.g * v.X + m.h * v.Y + m.i * v.Z)
end
CF.__mul = function(m, o)
	local mt = getmetatable(o)
	if mt == V3 then
		return vec(
			m.a * o.X + m.b * o.Y + m.c * o.Z + m.x,
			m.d * o.X + m.e * o.Y + m.f * o.Z + m.y,
			m.g * o.X + m.h * o.Y + m.i * o.Z + m.z
		)
	end
	assert(mt == CF, "CFrame can only be multiplied by a CFrame or Vector3")
	return cf(
		m.a * o.x + m.b * o.y + m.c * o.z + m.x,
		m.d * o.x + m.e * o.y + m.f * o.z + m.y,
		m.g * o.x + m.h * o.y + m.i * o.z + m.z,
		m.a * o.a + m.b * o.d + m.c * o.g, m.a * o.b + m.b * o.e + m.c * o.h, m.a * o.c + m.b * o.f + m.c * o.i,
		m.d * o.a + m.e * o.d + m.f * o.g, m.d * o.b + m.e * o.e + m.f * o.h, m.d * o.c + m.e * o.f + m.f * o.i,
		m.g * o.a + m.h * o.d + m.i * o.g, m.g * o.b + m.h * o.e + m.i * o.h, m.g * o.c + m.h * o.f + m.i * o.i
	)
end
CF.__add = function(m, v) return cf(m.x + v.X, m.y + v.Y, m.z + v.Z, m.a, m.b, m.c, m.d, m.e, m.f, m.g, m.h, m.i) end
CF.__sub = function(m, v) return cf(m.x - v.X, m.y - v.Y, m.z - v.Z, m.a, m.b, m.c, m.d, m.e, m.f, m.g, m.h, m.i) end
CF.__eq = function(m, o)
	for _, key in { "x", "y", "z", "a", "b", "c", "d", "e", "f", "g", "h", "i" } do
		if rawget(m, key) ~= rawget(o, key) then return false end
	end
	return true
end
CF.__tostring = function(m) return string.format("CFrame(%.2f, %.2f, %.2f)", m.x, m.y, m.z) end
function cfmethods.Inverse(m)
	local p = vec(m.x, m.y, m.z)
	local r = cf(0, 0, 0, m.a, m.d, m.g, m.b, m.e, m.h, m.c, m.f, m.i)
	local q = rotate(r, p)
	return cf(-q.X, -q.Y, -q.Z, m.a, m.d, m.g, m.b, m.e, m.h, m.c, m.f, m.i)
end
function cfmethods.PointToWorldSpace(m, v) return m * v end
function cfmethods.PointToObjectSpace(m, v) return m:Inverse() * v end
function cfmethods.VectorToWorldSpace(m, v) return rotate(m, v) end
function cfmethods.VectorToObjectSpace(m, v) return rotate(m:Inverse(), v) end
function cfmethods.ToWorldSpace(m, o) return m * o end
function cfmethods.ToObjectSpace(m, o) return m:Inverse() * o end
function cfmethods.GetComponents(m) return m.x, m.y, m.z, m.a, m.b, m.c, m.d, m.e, m.f, m.g, m.h, m.i end
function cfmethods.ToEulerAnglesYXZ(m)
	local x = math.asin(math.clamp(-m.f, -1, 1))
	if math.abs(m.f) < 0.99999 then
		return x, math.atan2(m.c, m.i), math.atan2(m.d, m.e)
	end
	return x, math.atan2(-m.g, m.a), 0
end
cfmethods.ToOrientation = cfmethods.ToEulerAnglesYXZ
function cfmethods.ToEulerAnglesXYZ(m)
	local y = math.asin(math.clamp(m.c, -1, 1))
	return math.atan2(-m.f, m.i), y, math.atan2(-m.b, m.a)
end
function cfmethods.Lerp(m, o, t)
	-- Slerp through the rotation between the two.
	local delta = m:Inverse() * o
	local trace = delta.a + delta.e + delta.i
	local angle = math.acos(math.clamp((trace - 1) / 2, -1, 1))
	local p = vec(m.x, m.y, m.z):Lerp(vec(o.x, o.y, o.z), t)
	if angle < 1e-6 then
		return m.Rotation + p
	end
	local axis = vec(delta.h - delta.f, delta.c - delta.g, delta.d - delta.b)
	if axis.Magnitude < 1e-6 then
		return (if t < 0.5 then m.Rotation else o.Rotation) + p
	end
	return m.Rotation * Types.CFrame.fromAxisAngle(axis.Unit, angle * t) + p
end
local function axisAngle(axis, angle)
	local u = axis.Unit
	local c, s = math.cos(angle), math.sin(angle)
	local k = 1 - c
	local x, y, z = u.X, u.Y, u.Z
	return cf(0, 0, 0, c + x * x * k, x * y * k - z * s, x * z * k + y * s, y * x * k + z * s, c + y * y * k, y * z * k - x * s, z * x * k - y * s, z * y * k + x * s, c + z * z * k)
end
local function euler(rx, ry, rz) -- X * Y * Z
	local cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
	return cf(0, 0, 0, cy * cz, -cy * sz, sy, cx * sz + sx * sy * cz, cx * cz - sx * sy * sz, -sx * cy, sx * sz - cx * sy * cz, sx * cz + cx * sy * sz, cx * cy)
end
local function lookAt(from, to, up)
	local back = from - to
	if back.Magnitude < 1e-9 then
		return cf(from.X, from.Y, from.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end
	back = back.Unit
	local right = (up or vec(0, 1, 0)):Cross(back)
	if right.Magnitude < 1e-6 then
		right = if math.abs(back.X) < 0.9 then vec(1, 0, 0) else vec(0, 0, 1)
		right = (right - back * right:Dot(back))
	end
	right = right.Unit
	return fromAxes(from, right, back:Cross(right), back)
end
Types.CFrame = {
	new = function(x, y, z, ...)
		if x == nil then return cf(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1) end
		if getmetatable(x) == V3 then
			if y ~= nil then return lookAt(x, y) end
			return cf(x.X, x.Y, x.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
		end
		if select("#", ...) == 9 then return cf(x, y, z, ...) end
		assert(type(x) == "number" and type(y) == "number" and type(z) == "number", "CFrame.new needs numbers")
		return cf(x, y, z, 1, 0, 0, 0, 1, 0, 0, 0, 1)
	end,
	identity = cf(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1),
	Angles = euler, fromEulerAnglesXYZ = euler,
	fromEulerAnglesYXZ = function(rx, ry, rz)
		return axisAngle(vec(0, 1, 0), ry) * axisAngle(vec(1, 0, 0), rx) * axisAngle(vec(0, 0, 1), rz)
	end,
	fromAxisAngle = axisAngle, lookAt = lookAt,
	lookAlong = function(from, direction, up) return lookAt(from, from + direction, up) end,
	fromMatrix = function(position, right, up, back) return fromAxes(position, right, up, back or right:Cross(up)) end,
}
Types.CFrame.fromOrientation = Types.CFrame.fromEulerAnglesYXZ

-- Color3 --------------------------------------------------------------------------------
local C3 = kind("Color3")
local c3methods = {}
local function color(r, g, b) return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, C3) end
C3.__index = function(_, key) return c3methods[key] or error("no member " .. tostring(key) .. " on Color3", 2) end
C3.__eq = function(a, b) return a.R == b.R and a.G == b.G and a.B == b.B end
C3.__tostring = function(a) return a.R .. ", " .. a.G .. ", " .. a.B end
function c3methods.Lerp(a, b, t) return color(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t) end
function c3methods.ToHSV(a)
	local high, low = math.max(a.R, a.G, a.B), math.min(a.R, a.G, a.B)
	local delta = high - low
	local h = 0
	if delta > 0 then
		if high == a.R then h = ((a.G - a.B) / delta) % 6 elseif high == a.G then h = (a.B - a.R) / delta + 2 else h = (a.R - a.G) / delta + 4 end
	end
	return h / 6, if high == 0 then 0 else delta / high, high
end
function c3methods.ToHex(a) return string.format("%02x%02x%02x", a.R * 255 + 0.5, a.G * 255 + 0.5, a.B * 255 + 0.5) end
Types.Color3 = {
	new = color,
	fromRGB = function(r, g, b) return color((r or 0) / 255, (g or 0) / 255, (b or 0) / 255) end,
	fromHSV = function(h, s, v)
		local function f(n)
			local k = (n + h * 6) % 6
			return v - v * s * math.max(0, math.min(k, 4 - k, 1))
		end
		return color(f(5), f(3), f(1))
	end,
	fromHex = function(hex)
		hex = string.gsub(hex, "#", "")
		return color(tonumber(string.sub(hex, 1, 2), 16) / 255, tonumber(string.sub(hex, 3, 4), 16) / 255, tonumber(string.sub(hex, 5, 6), 16) / 255)
	end,
}

-- UDim, UDim2, Rect -------------------------------------------------------------------------
local UD = kind("UDim")
UD.__eq = function(a, b) return a.Scale == b.Scale and a.Offset == b.Offset end
Types.UDim = { new = function(s, o) return setmetatable({ Scale = s or 0, Offset = o or 0 }, UD) end }
local UD2 = kind("UDim2")
local ud2methods = {}
local function udim2(xs, xo, ys, yo)
	if type(xs) == "table" then
		return udim2(xs.Scale, xs.Offset, xo.Scale, xo.Offset)
	end
	return setmetatable({ X = Types.UDim.new(xs, xo), Y = Types.UDim.new(ys, yo) }, UD2)
end
UD2.__index = function(self, key)
	if key == "Width" then return self.X elseif key == "Height" then return self.Y end
	return ud2methods[key] or error("no member " .. tostring(key) .. " on UDim2", 2)
end
UD2.__add = function(a, b) return udim2(a.X.Scale + b.X.Scale, a.X.Offset + b.X.Offset, a.Y.Scale + b.Y.Scale, a.Y.Offset + b.Y.Offset) end
UD2.__sub = function(a, b) return udim2(a.X.Scale - b.X.Scale, a.X.Offset - b.X.Offset, a.Y.Scale - b.Y.Scale, a.Y.Offset - b.Y.Offset) end
UD2.__eq = function(a, b) return a.X == b.X and a.Y == b.Y end
function ud2methods.Lerp(a, b, t)
	local function mix(p, q) return p + (q - p) * t end
	return udim2(mix(a.X.Scale, b.X.Scale), mix(a.X.Offset, b.X.Offset), mix(a.Y.Scale, b.Y.Scale), mix(a.Y.Offset, b.Y.Offset))
end
Types.UDim2 = { new = udim2, fromScale = function(x, y) return udim2(x, 0, y, 0) end, fromOffset = function(x, y) return udim2(0, x, 0, y) end }

-- Plain records --------------------------------------------------------------------------------
local function record(name, fields)
	local meta = kind(name)
	meta.__index = function(_, key) error("no member " .. tostring(key) .. " on " .. name, 2) end
	return function(...)
		local self = {}
		for index, field in fields do
			self[field] = (select(index, ...))
		end
		return setmetatable(self, meta)
	end
end
local range = record("NumberRange", { "Min", "Max" })
Types.NumberRange = { new = function(a, b) return range(a, b or a) end }
Types.TweenInfo = { new = function(t, style, direction, count, reverses, delay)
	return record("TweenInfo", { "Time", "EasingStyle", "EasingDirection", "RepeatCount", "Reverses", "DelayTime" })(t or 1, style, direction, count or 0, reverses or false, delay or 0)
end }
local numberKey = record("NumberSequenceKeypoint", { "Time", "Value", "Envelope" })
Types.NumberSequenceKeypoint = { new = function(t, v, e) return numberKey(t, v, e or 0) end }
local colorKey = record("ColorSequenceKeypoint", { "Time", "Value" })
Types.ColorSequenceKeypoint = { new = colorKey }
local function sequence(name, make)
	local build = record(name, { "Keypoints" })
	return { new = function(a, b)
		if type(a) == "table" and getmetatable(a) == nil then return build(a) end
		return build({ make(0, a, 0), make(1, if b == nil then a else b, 0) })
	end }
end
Types.NumberSequence = sequence("NumberSequence", numberKey)
Types.ColorSequence = sequence("ColorSequence", colorKey)
local region = record("Region3", { "Low", "High" })
Types.Region3 = { new = function(low, high)
	assert(low.X < high.X and low.Y < high.Y and low.Z < high.Z, "Region3 is inside out")
	return region(low, high)
end }
local rayMeta = record("Ray", { "Origin", "Direction" })
Types.Ray = { new = rayMeta }
Types.Rect = { new = record("Rect", { "MinX", "MinY", "MaxX", "MaxY" }) }
Types.FontFace = record("Font", { "Family", "Weight", "Style" })
Types.Font = {
	new = function(family, weight, style) return Types.FontFace(family, weight, style) end,
	fromEnum = function(item) return Types.FontFace("rbxasset://fonts/families/" .. item.Name .. ".json", nil, nil) end,
}
Types.OverlapParams = { new = function() return {} end }
Types.RaycastParams = { new = function()
	local meta = kind("RaycastParams")
	return setmetatable({ FilterDescendantsInstances = {}, IgnoreWater = false, CollisionGroup = "Default" }, meta)
end }
Types.PhysicalProperties = { new = record("PhysicalProperties", { "Density", "Friction", "Elasticity", "FrictionWeight", "ElasticityWeight" }) }
Types.DateTime = { now = function() return { UnixTimestamp = 0, UnixTimestampMillis = 0 } end }
Types.Random = { new = function(seed)
	local state = (seed or 1) % 2147483646 + 1
	local self = {}
	local function step() state = state * 48271 % 2147483647 return state / 2147483647 end
	function self:NextNumber(a, b) return (a or 0) + step() * ((b or 1) - (a or 0)) end
	function self:NextInteger(a, b) return math.min(b, a + math.floor(step() * (b - a + 1))) end
	return self
end }

return Types
