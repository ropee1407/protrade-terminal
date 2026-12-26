-- The land the players walk on: nothing solid stands where monsters, villagers or arrivals do.
Harness.server()
local Islands = Harness.module("ReplicatedStorage/Configs/IslandConfig")
local Mobs = Harness.module("ReplicatedStorage/Configs/MobConfig").Mobs
local Land = Harness.module("ReplicatedStorage/Shared/Land")
local World = Harness.module("ServerScriptService/Server/Systems/World")

local solid = {}
for _, item in workspace:GetDescendants() do
	if item:IsA("BasePart") and item._class ~= "Terrain" and item.CanCollide and not item:FindFirstAncestorOfClass("Player") then
		table.insert(solid, item)
	end
end

-- Solid parts whose box touches a standing body at this spot.
local function blockers(spot: Vector3, reach: number, low: number, high: number): { string }
	local found = {}
	for _, part in solid do
		local far = part.Size.Magnitude / 2 + reach + high
		if (part.Position - spot).Magnitude < far then
			local hit = false
			for height = low, high, 1.5 do
				for turn = 0, 15 do
					for _, out in { 0, reach / 3, reach / 1.5, reach } do
						local at = spot + Vector3.new(math.cos(turn * math.pi / 8) * out, height, math.sin(turn * math.pi / 8) * out)
						local inside = part.CFrame:PointToObjectSpace(at)
						hit = hit or (math.abs(inside.X) < part.Size.X / 2 and math.abs(inside.Y) < part.Size.Y / 2 and math.abs(inside.Z) < part.Size.Z / 2)
					end
				end
			end
			if hit then
				table.insert(found, part:GetFullName() .. " " .. tostring(part.Size))
			end
		end
	end
	return found
end

Harness.test("no camp has a wall through it", function()
	local bad = {}
	for id, island in Islands.Islands do
		for _, camp in island.Camps do
			local list = blockers(Land.camp(island, camp), if Mobs[camp.Mob].Boss then camp.Radius * 0.82 else 7, 2, 8)
			if #list > 0 then
				table.insert(bad, id .. " " .. camp.Mob .. ": " .. table.concat(list, ", "))
			end
		end
	end
	Harness.equal(table.concat(bad, "\n"), "")
end)

Harness.test("each landmark stands on land near the peak", function()
	for _, id in { "Emberdeep", "Emberwake", "Rimehold", "Vigrid", "Hearthhaven" } do
		local island = Islands.Islands[id]
		local x, z = Land.offset(island.PeakAngle, island.Radius * 0.4)
		local nearest = math.huge
		for _, part in solid do
			if part.Size.Y > 15 and (part.Position - Vector3.new(island.X, part.Position.Y, island.Z)).Magnitude < island.Radius then
				nearest = math.min(nearest, (part.Position - Vector3.new(island.X + x, part.Position.Y, island.Z + z)).Magnitude)
			end
		end
		print(id, math.floor(nearest))
		assert(nearest < 130, id .. " landmark is far off: " .. nearest)
	end
end)

Harness.test("every town square is open", function()
	local bad = {}
	for id, island in Islands.Islands do
		local list = blockers(Land.town(island) + Vector3.new(0, 0, 9), 2.5, 2, 6)
		if #list > 0 then
			table.insert(bad, id .. ": " .. table.concat(list, ", "))
		end
	end
	Harness.equal(table.concat(bad, "\n"), "")
end)

Harness.test("every villager can be reached on foot", function()
	local bad = {}
	for _, npc in World.Npcs do
		local open = 0
		for turn = 0, 11 do
			local spot = npc.Position + Vector3.new(math.cos(turn * math.pi / 6) * 8, 0, math.sin(turn * math.pi / 6) * 8)
			if #blockers(spot, 1, 1, 5) == 0 then
				open += 1
			end
		end
		if open < 4 then
			table.insert(bad, npc.Island .. " " .. npc.Kind .. " " .. open .. "/12")
		end
	end
	Harness.equal(table.concat(bad, "\n"), "")
end)
