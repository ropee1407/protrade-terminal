-- The server starts, builds the world and lets a player in.
Roblox.Quiet = false
Harness.server()
Harness.test("world is built", function()
	print("npcs", #Harness.module("ServerScriptService/Server/Systems/World").Npcs, "water blocks", #Roblox.Voxels.Blocks, "parts", #workspace:GetDescendants())
end)
Harness.test("a player joins and spawns", function()
	local player, profile = Harness.player("Astrid")
	assert(profile, "no profile")
	assert(player.Character, "no character")
	print(player.Character.HumanoidRootPart.Position, profile.Race, player:GetAttribute("MaxEnergy"))
	assert(Harness.got(player, "State"), "the client never got its data")
end)
