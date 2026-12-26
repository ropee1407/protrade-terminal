-- Helpers shared by every test: start the server, add players, press keys, wait.
local Harness = { Log = {}, Passed = 0, Failed = {} }

local groundReady = false
function Harness.module(path) return Roblox.module("Server", path) end

local function land()
	local Land = Harness.module("ReplicatedStorage/Shared/Land")
	Roblox.groundAt = function(x, z)
		local island, away = Land.nearest(Vector3.new(x, 0, z))
		if away > 60 then return -12 end
		return Land.height(island, x, z) or -12
	end
	groundReady = true
end

-- Boots the real Main script. Everything under src/ServerScriptService runs unchanged.
function Harness.server()
	land()
	Roblox.OnClient = function(player, name, args)
		local log = Harness.Log[player]
		if not log then
			log = {}
			Harness.Log[player] = log
		end
		if name ~= "MobSync" then
			table.insert(log, { Name = name, Args = args, At = Roblox.now() })
			if #log > 4000 then table.remove(log, 1) end
		end
	end
	Roblox.run("Server", Roblox.game.ServerScriptService.Main)
	Roblox.advance(20)
	assert(workspace:GetAttribute("WorldReady"), "The world never finished building")
end

local ids = 1000
function Harness.player(name, setup)
	ids += 1
	local player = Roblox.join(name or ("Bot" .. ids), ids)
	Roblox.advance(2)
	local Profiles = Harness.module("ServerScriptService/Server/Profiles")
	local profile = Profiles.get(player)
	if profile and setup then
		setup(profile)
		Harness.module("ServerScriptService/Server/Systems/Characters").refresh(player)
	end
	Roblox.advance(4)
	return player, profile
end

-- A player whose screen runs too: Main.client.luau on top of the live server.
-- Words the client asks for but the text files lack end up in Harness.Missing.
Harness.Missing = {}
function Harness.client(name, setup, options)
	local o = options or {}
	Roblox.set(workspace.CurrentCamera, "ViewportSize", o.View or Vector2.new(1280, 720))
	local Input = Roblox.service("UserInputService")
	Roblox.set(Input, "TouchEnabled", o.Touch == true)
	Roblox.set(Input, "KeyboardEnabled", o.Touch ~= true)
	ids += 1
	local player = Roblox.join(name, ids, true)
	Roblox.set(player, "LocaleId", o.Locale or "en-us")
	local Text = Roblox.module("Client", "ReplicatedStorage/Shared/Text")
	local lines = { ui = Harness.module("ReplicatedStorage/Configs/Text/Ui"), name = Harness.module("ReplicatedStorage/Configs/Text/Names"), move = Harness.module("ReplicatedStorage/Configs/Text/Moves") }
	for key, list in lines do
		local real = Text[key]
		Text[key] = function(a, b, ...)
			local found = if key == "ui" then list[a] else list[a] and list[a][b]
			if not found and b ~= "" then Harness.Missing[key .. " " .. tostring(a) .. (if key == "ui" then "" else " " .. tostring(b))] = true end
			local result = real(a, b, ...)
			if string.find(result, "{", 1, true) then Harness.Missing["unfilled " .. result] = true end
			return result
		end
	end
	Roblox.advance(2)
	local profile = Harness.module("ServerScriptService/Server/Profiles").get(player)
	if setup then
		setup(profile)
		Harness.module("ServerScriptService/Server/Systems/Characters").refresh(player)
		local keys = {}
		for key in profile do table.insert(keys, key) end
		Harness.module("ServerScriptService/Server/Profiles").touch(player, table.unpack(keys))
	end
	Roblox.Frame = 1 / 20
	Roblox.run("Client", Roblox.game.StarterPlayer.StarterPlayerScripts.Main)
	Harness.look(player)
	Roblox.advance(4)
	return player, profile
end

function Harness.view(name) return Roblox.module("Client", "StarterPlayer/StarterPlayerScripts/Client/" .. name) end

-- Puts the camera behind the player.
function Harness.look(player, offset)
	local root = player.Character.HumanoidRootPart
	workspace.CurrentCamera.CFrame = CFrame.lookAt(root.Position + (offset or Vector3.new(0, 8, 18)), root.Position)
end

function Harness.fighter(player)
	return Harness.module("ServerScriptService/Server/Combat/Fighters").of(player)
end

function Harness.move(player, position)
	player.Character:PivotTo(CFrame.new(position))
	Harness.fighter(player).MotionUntil = Roblox.now() + 1
end

function Harness.act(player, slot, key, aim)
	Roblox.fromClient(Roblox.game.ReplicatedStorage.Remotes.Act, player, slot, key, aim)
end

-- Waits for a request the way a client would. Returns what the server answered.
function Harness.call(player, ...)
	local results
	local args = table.pack(...)
	Roblox.task.spawn(function()
		results = Roblox.invoke(Roblox.game.ReplicatedStorage.Remotes.Call, player, table.unpack(args, 1, args.n))
	end)
	for _ = 1, 400 do
		if results then return table.unpack(results, 1, results.n) end
		Roblox.advance(0.05)
	end
	error("The server never answered " .. tostring(args[1]))
end

function Harness.got(player, name, first, since)
	for index = #(Harness.Log[player] or {}), 1, -1 do
		local entry = Harness.Log[player][index]
		if entry.Name == name and (first == nil or entry.Args[1] == first) and entry.At >= (since or 0) then return entry end
	end
	return nil
end

-- Walks a player to an NPC of this kind on an island.
function Harness.visit(player, kind, island)
	for _, npc in Harness.module("ServerScriptService/Server/Systems/World").Npcs do
		if npc.Kind == kind and (island == nil or npc.Island == island) then
			Harness.move(player, npc.Position + Vector3.new(0, 3, 4))
			return npc
		end
	end
	error("No NPC " .. kind .. " on " .. tostring(island))
end

function Harness.test(name, run)
	local before = #Roblox.Errors
	local ok, problem = xpcall(run, function(message) return tostring(message) .. "\n" .. debug.traceback() end)
	if ok and #Roblox.Errors > before then
		ok, problem = false, "a script failed while this ran:\n" .. Roblox.Errors[before + 1]
	end
	if ok then
		Harness.Passed += 1
		print("  + " .. name)
	else
		table.insert(Harness.Failed, name)
		print("  - " .. name .. "\n      " .. string.gsub(tostring(problem), "\n", "\n      "))
	end
end

function Harness.equal(got, want, what)
	if got ~= want then error((what or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got), 2) end
end

function Harness.finish()
	if #Roblox.Errors > 0 and #Harness.Failed == 0 then
		print("  - scripts failed outside a test: " .. Roblox.Errors[1])
		table.insert(Harness.Failed, "errors")
	end
	if #Harness.Failed == 0 then
		print("ALL PASSED (" .. Harness.Passed .. ")")
	else
		print(#Harness.Failed .. " failed, " .. Harness.Passed .. " passed")
	end
end

return Harness
