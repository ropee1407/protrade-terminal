--!strict
-- The only place that creates or listens to remotes. Every client message passes a
-- per-player rate limit here before a system sees it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Configs.RemoteConfig)

type Handler = (player: Player, ...any) -> ...any

local Net = {}

local events: { [string]: RemoteEvent } = {}
local unreliable: { [string]: UnreliableRemoteEvent } = {}
local actions: { [string]: { Run: Handler, Rate: number, Burst: number } } = {}
local buckets: { [Player]: { [string]: { Tokens: number, Last: number } } } = {}

local function allow(player: Player, key: string, rate: number, burst: number): boolean
	local own = buckets[player]
	if not own then
		own = {}
		buckets[player] = own
	end
	local now = os.clock()
	local bucket = own[key]
	if not bucket then
		bucket = { Tokens = burst, Last = now }
		own[key] = bucket
	end
	bucket.Tokens = math.min(burst, bucket.Tokens + (now - bucket.Last) * rate)
	bucket.Last = now
	if bucket.Tokens < 1 then
		return false
	end
	bucket.Tokens -= 1
	return true
end

function Net.setup()
	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	for _, name in Remotes.Events do
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		events[name] = remote
	end
	for _, name in Remotes.Unreliable do
		local remote = Instance.new("UnreliableRemoteEvent")
		remote.Name = name
		remote.Parent = folder
		unreliable[name] = remote
	end
	local call = Instance.new("RemoteFunction")
	call.Name = "Call"
	call.OnServerInvoke = function(player: Player, action: any, ...: any): ...any
		if type(action) ~= "string" then
			return false, "Error"
		end
		local entry = actions[action]
		if not entry then
			return false, "Error"
		end
		if not allow(player, "Call:" .. action, entry.Rate, entry.Burst) then
			return false, "TooFast"
		end
		return entry.Run(player, ...)
	end
	call.Parent = folder
	folder.Parent = ReplicatedStorage
	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
	end)
end

-- Listen to a client-to-server event.
function Net.on(name: string, rate: number, burst: number, handler: Handler)
	events[name].OnServerEvent:Connect(function(player: Player, ...: any)
		if allow(player, name, rate, burst) then
			handler(player, ...)
		end
	end)
end

-- Answer a client request. Handlers return ok, then a text key or a result.
function Net.handle(action: string, handler: Handler, rate: number?, burst: number?)
	assert(actions[action] == nil, "Action registered twice: " .. action)
	actions[action] = { Run = handler, Rate = rate or 3, Burst = burst or 6 }
end

function Net.send(player: Player, name: string, ...: any)
	events[name]:FireClient(player, ...)
end

function Net.sendUnreliable(player: Player, name: string, ...: any)
	unreliable[name]:FireClient(player, ...)
end

function Net.all(name: string, ...: any)
	events[name]:FireAllClients(...)
end

function Net.near(position: Vector3, radius: number, name: string, ...: any)
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and (root.Position - position).Magnitude <= radius then
			events[name]:FireClient(player, ...)
		end
	end
end

-- A line of text. Arguments may be numbers, strings or { "Kind", "Id" } names.
function Net.notice(player: Player, key: string, args: { [string]: any }?, tone: string?)
	events.Notice:FireClient(player, key, args, tone)
end

function Net.noticeAll(key: string, args: { [string]: any }?, tone: string?)
	events.Notice:FireAllClients(key, args, tone)
end

return Net
