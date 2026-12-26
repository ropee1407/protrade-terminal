--!strict
-- The only server Script. Loads every system, runs all init(), then all start().
local ServerScriptService = game:GetService("ServerScriptService")

local Server = ServerScriptService.Server
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)

Net.setup()

local systems: { { Name: string, Module: any } } = {}
for _, child in Server.Systems:GetChildren() do
	if child:IsA("ModuleScript") then
		table.insert(systems, { Name = child.Name, Module = require(child) :: any })
	end
end
table.sort(systems, function(a: { Name: string, Module: any }, b: { Name: string, Module: any })
	return a.Name < b.Name
end)

for _, system in systems do
	local init: (() -> ())? = system.Module.init
	if init then
		init()
	end
end
for _, system in systems do
	local start: (() -> ())? = system.Module.start
	if start then
		task.spawn(start)
	end
end
-- Last, so every system already listens when the first save loads.
Profiles.start()
workspace:SetAttribute("ServerReady", true)
