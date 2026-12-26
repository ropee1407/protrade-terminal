--!strict
-- The client's end of every remote, and the newest copy of the save.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)
local Text = require(ReplicatedStorage.Shared.Text)
local Types = require(ReplicatedStorage.Shared.Types)

local Link = {
	Data = nil :: Types.Profile?,
	-- (set of changed keys)
	Changed = Signal.new(),
	-- (key, args, tone): one line for the player
	Toast = Signal.new(),
	-- The player picked another language; every screen is rebuilt.
	Relabel = Signal.new(),
}

local folder = ReplicatedStorage:WaitForChild("Remotes")
local callRemote = folder:WaitForChild("Call") :: RemoteFunction
local actRemote = folder:WaitForChild("Act") :: RemoteEvent

local handlers: { [string]: { (...any) -> () } } = {}

-- Several modules may listen to one remote. Roblox hands queued messages to the first
-- connection only, so there is a single connection, made once everyone has signed up.
function Link.on(name: string, handler: (...any) -> ())
	handlers[name] = handlers[name] or {}
	table.insert(handlers[name], handler)
end

function Link.open()
	for name, list in handlers do
		(folder:WaitForChild(name) :: RemoteEvent).OnClientEvent:Connect(function(...: any)
			for _, handler in list do
				task.spawn(handler, ...)
			end
		end)
	end
end

function Link.act(slot: number, key: string, aim: Vector3)
	actRemote:FireServer(slot, key, aim)
end

-- Asks the server and shows what it says. Returns ok and any extra answer.
function Link.call(action: string, ...: any): (boolean, any)
	local answer = table.pack(pcall(callRemote.InvokeServer, callRemote, action, ...))
	if not answer[1] then
		warn("Request failed: " .. action .. " " .. tostring(answer[2]))
		Link.Toast:Fire("Error", nil, "Bad")
		return false, nil
	end
	local ok, key, args, extra = answer[2], answer[3], answer[4], answer[5]
	if key then
		Link.Toast:Fire(key, args, if ok then "Good" else "Bad")
	end
	return ok == true, extra
end

-- The same without waiting for the answer.
function Link.ask(action: string, ...: any)
	task.spawn(Link.call, action, ...)
end

-- UTC seconds, the same on every machine.
function Link.time(): number
	return workspace:GetServerTimeNow()
end

function Link.setLanguage(lang: string)
	local wanted: Text.Lang = if lang == "th" then "th" else "en"
	if Text.Lang ~= wanted then
		Text.Lang = wanted
		Link.Relabel:Fire()
	end
end

function Link.start()
	Link.on("State", function(data: any, full: boolean, gone: { string }?)
		local changed: { [string]: boolean } = {}
		if full or not Link.Data then
			Link.Data = data
		end
		local save = Link.Data :: any
		for key, value in data do
			save[key] = value
			changed[key] = true
		end
		for _, key in gone or {} do
			save[key] = nil
			changed[key] = true
		end
		if changed.Settings and save.Settings.Lang ~= "" then
			Link.setLanguage(save.Settings.Lang)
		end
		Link.Changed:Fire(changed)
	end)
	Link.on("Notice", function(key: string, args: any, tone: string?)
		Link.Toast:Fire(key, args, tone)
	end)
end

return Link
