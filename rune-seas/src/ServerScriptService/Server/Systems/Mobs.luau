--!strict
-- Monsters. They exist only as numbers on the server; each client builds and moves
-- the bodies it can see from the snapshots sent here.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Damage = require(Server.Combat.Damage)
local Fighters = require(Server.Combat.Fighters)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Ground = require(Server.Combat.Ground)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Land = require(ReplicatedStorage.Shared.Land)
local MobConfig = require(ReplicatedStorage.Configs.MobConfig)
local Net = require(Server.Net)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Skills = require(Server.Combat.Skills)
local Types = require(ReplicatedStorage.Shared.Types)

type Fighter = Fighters.Fighter

local Mobs = {
	-- (mob, killer Fighter?)
	Died = Signal.new(),
}

type CampState = { Island: Types.Island, Camp: Types.Camp, Center: Vector3, Alive: { Fighter }, Next: { number } }
local camps: { CampState } = {}
local nextId = 0

export type Spawn = {
	Def: string,
	Level: number,
	Position: Vector3,
	Home: Vector3?,
	Leash: number?,
	Boss: boolean?,
	Element: string?,
	HealthScale: number?,
	GroundY: number?,
	[string]: any,
}

function Mobs.spawn(spawn: Spawn): Fighter
	local def = MobConfig.Mobs[spawn.Def]
	local boss = if spawn.Boss ~= nil then spawn.Boss else def.Boss == true
	nextId -= 1
	local mob = Fighters.blank("Mob", nextId)
	mob.DefId = spawn.Def
	mob.Def = def
	mob.Level = spawn.Level
	mob.Boss = boss
	mob.Sea = def.Sea == true
	mob.Element = spawn.Element or def.Element
	mob.Body = def.Body
	mob.Scale = def.Scale * (spawn.Scale or 1)
	mob.Size = 1.6 * mob.Scale * (if def.Body == "Ship" then 6 else if def.Body == "Kraken" then 2 else 1)
	mob.MaxHealth = Formula.mobHealth(spawn.Level, boss) * (def.HealthScale or 1) * (spawn.HealthScale or 1)
	mob.Health = mob.MaxHealth
	mob.Power = Formula.mobDamage(spawn.Level, boss)
	mob.Pos = spawn.Position
	mob.Home = spawn.Home or spawn.Position
	mob.Leash = spawn.Leash or 70
	mob.GroundY = spawn.GroundY
	mob.Yaw = math.random() * math.pi * 2
	mob.Speed = def.Speed or MobConfig.Speed
	mob.State = 0
	mob.NextAttack = 0
	mob.Dealt = {}
	mob.Used = {}
	mob.Fixed = def.Body == "Kraken"
	mob.Group = spawn.Group
	mob.Event = spawn.Event
	Fighters.Mobs[mob.Id] = mob
	return mob
end

function Mobs.remove(mob: Fighter)
	Fighters.Mobs[mob.Id] = nil
end

local function groundUnder(mob: Fighter, x: number, z: number): number
	if mob.GroundY then
		return mob.GroundY
	elseif mob.Sea then
		return 0
	end
	return Ground.at(x, z, mob.Home.Y)
end

local function pickTarget(mob: Fighter): Fighter?
	local range: number = if mob.Boss then MobConfig.BossAggro else MobConfig.Aggro
	if mob.Sea then
		range = 260
	end
	local best: Fighter? = nil
	for _, fighter in Fighters.Players do
		if Fighters.alive(fighter) and not fighter.Stealthed then
			local position = Fighters.position(fighter)
			local distance = (position - mob.Pos).Magnitude
			if distance < range and not Land.inTown(position) then
				best, range = fighter, distance
			end
		end
	end
	return best
end

local function canChase(mob: Fighter, target: Fighter): boolean
	if not Fighters.alive(target) or target.Stealthed then
		return false
	end
	local position = Fighters.position(target)
	local home = Vector3.new(mob.Home.X - position.X, 0, mob.Home.Z - position.Z).Magnitude
	return home < mob.Leash + (if mob.Def.Ranged then 40 else 0) and math.abs(position.Y - mob.Pos.Y) < 120 and not Land.inTown(position)
end

-- Softer than a blow: a whole camp of these can shoot at once.
local PLAIN_BOLT = { Kind = "Bolt", Cooldown = 0, Energy = 0, Mastery = 0, Damage = 0.7, Speed = 85, Range = 95, Radius = 3.5 }

local function attack(mob: Fighter, target: Fighter, now: number)
	mob.NextAttack = now + MobConfig.AttackEvery * (0.85 + math.random() * 0.3)
	mob.State = 2
	mob.StateUntil = now + MobConfig.Windup + 0.3
	local ranged = mob.Def.Ranged
	task.delay(MobConfig.Windup, function()
		if not Fighters.alive(mob) or mob.StunUntil > os.clock() or not Fighters.alive(target) then
			return
		end
		if ranged then
			Skills.cast(mob, PLAIN_BOLT, 0, Fighters.position(target))
			return
		end
		local gap = (Fighters.position(target) - Fighters.position(mob)).Magnitude
		if gap <= MobConfig.AttackRange + mob.Size * 1.7 + 3 then
			Damage.apply(mob, target, { Amount = mob.Power, Plain = true })
		end
	end)
end

local function special(mob: Fighter, target: Fighter, distance: number, now: number): boolean
	local moves = mob.Def.Moves
	if not moves or now < (mob.NextSpecial or 0) then
		return false
	end
	for index, move in moves do
		local reach = if move.Kind == "Nova" then move.Radius * 0.85 elseif move.Kind == "Dash" then move.Distance else move.Range
		if (mob.Cooldowns[tostring(index)] or 0) <= now and distance <= reach then
			mob.Cooldowns[tostring(index)] = now + move.Cooldown * (0.9 + math.random() * 0.3)
			mob.NextSpecial = now + 2.2
			mob.NextAttack = math.max(mob.NextAttack, now + (move.Delay or 0) + 0.6)
			mob.State = 3
			mob.StateUntil = now + (move.Delay or 0.4) + 0.3
			Skills.cast(mob, move, index, Fighters.position(target))
			return true
		end
	end
	return false
end

local function think(mob: Fighter, delta: number, now: number)
	if #mob.Burns > 0 then
		Damage.burn(mob, delta)
		if mob.Health <= 0 then
			return
		end
	end
	if mob.StunUntil > now then
		mob.State = 4
		return
	end
	if mob.StateUntil and mob.StateUntil > now then
		-- Rooted while swinging or casting.
		local target = mob.Target
		if target and Fighters.alive(target) then
			local offset = Fighters.position(target) - mob.Pos
			mob.Yaw = math.atan2(-offset.X, -offset.Z)
		end
		return
	end
	local target = mob.Target
	if target and not canChase(mob, target) then
		mob.Target = nil
		target = nil
	end
	if not target then
		target = pickTarget(mob)
		if target and canChase(mob, target) then
			mob.Target = target
		else
			target = nil
		end
	end

	local goal = mob.Home
	local stop = 3
	local distance = 0
	if target then
		goal = Fighters.position(target)
		distance = Vector3.new(goal.X - mob.Pos.X, 0, goal.Z - mob.Pos.Z).Magnitude
		local ranged: number? = mob.Def.Ranged
		stop = if ranged then ranged * 0.8 else MobConfig.AttackRange * 0.6 + mob.Size * 1.4
		if special(mob, target, distance, now) then
			return
		end
		local reach: number = ranged or MobConfig.AttackRange + mob.Size * 1.5
		if distance <= reach and now >= mob.NextAttack and math.abs(goal.Y - mob.Pos.Y) < 30 + mob.Size * 2 then
			attack(mob, target, now)
			local offset = goal - mob.Pos
			mob.Yaw = math.atan2(-offset.X, -offset.Z)
			return
		end
	elseif mob.Health < mob.MaxHealth then
		-- Nobody is fighting it: walk home and recover.
		mob.Health = math.min(mob.MaxHealth, mob.Health + mob.MaxHealth * 0.08 * delta)
		if mob.Health == mob.MaxHealth then
			mob.Dealt, mob.Used = {}, {}
		end
	end
	if not target and mob.Wander == nil or (mob.WanderAt or 0) < now and not target then
		local angle = math.random() * math.pi * 2
		local reach = math.random() * math.min(mob.Leash * 0.45, 26)
		mob.Wander = mob.Home + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
		mob.WanderAt = now + 4 + math.random() * 5
	end
	if not target and mob.Wander then
		goal = mob.Wander
	end

	local offset = Vector3.new(goal.X - mob.Pos.X, 0, goal.Z - mob.Pos.Z)
	if offset.Magnitude > stop then
		local speed = mob.Speed * (if target then 1 else 0.45)
		if mob.SlowUntil > now then
			speed *= 1 - mob.SlowAmount
		end
		local step = offset.Unit * math.min(offset.Magnitude - stop, speed * delta)
		-- Keep a little space between friends.
		for _, other in mob.Group or {} do
			if other ~= mob and Fighters.Mobs[other.Id] then
				local gap = mob.Pos - other.Pos
				local need = (mob.Size + other.Size) * 1.15
				if gap.Magnitude < need and gap.Magnitude > 0.01 then
					step += Vector3.new(gap.X, 0, gap.Z).Unit * 5 * delta
				end
			end
		end
		local x, z = mob.Pos.X + step.X, mob.Pos.Z + step.Z
		mob.Pos = Vector3.new(x, groundUnder(mob, x, z), z)
		mob.Yaw = math.atan2(-offset.X, -offset.Z)
		mob.State = 1
	else
		mob.State = 0
		mob.Pos = Vector3.new(mob.Pos.X, groundUnder(mob, mob.Pos.X, mob.Pos.Z), mob.Pos.Z)
	end
end

-- Snapshots -----------------------------------------------------------------------

local ENTRY = 20
local PER_PACKET = 40
local seen: { [Player]: { [number]: boolean } } = {}

local function describe(mob: Fighter): { any }
	return { mob.Id, mob.DefId, mob.Level, mob.Pos, mob.Yaw, mob.Health / mob.MaxHealth, mob.Element or "", mob.MaxHealth, mob.Body, mob.Boss, mob.Scale }
end

local function sync(player: Player)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local known = seen[player]
	if not root or not known then
		return
	end
	local center = root.Position
	local near: { Fighter } = {}
	local fresh: { { any } } = {}
	local present: { [number]: boolean } = {}
	for id, mob in Fighters.Mobs do
		local gap = mob.Pos - center
		local radius = Game.InterestRadius * (if mob.Boss or mob.Sea then 1.6 else 1)
		if gap.X * gap.X + gap.Z * gap.Z < radius * radius and math.abs(gap.Y) < 600 then
			table.insert(near, mob)
			present[id] = true
			if not known[id] then
				table.insert(fresh, describe(mob))
			end
		end
	end
	local gone: { number } = {}
	for id in known do
		if not present[id] then
			-- Deaths were already announced by their own message.
			table.insert(gone, id)
		end
	end
	seen[player] = present
	if #fresh > 0 or #gone > 0 then
		Net.send(player, "Mobs", "Sync", fresh, gone)
	end
	for first = 1, #near, PER_PACKET do
		local last = math.min(#near, first + PER_PACKET - 1)
		local packet = buffer.create((last - first + 1) * ENTRY)
		for index = first, last do
			local mob = near[index]
			local at = (index - first) * ENTRY
			buffer.writef32(packet, at, mob.Pos.X)
			buffer.writef32(packet, at + 4, mob.Pos.Y)
			buffer.writef32(packet, at + 8, mob.Pos.Z)
			buffer.writeu32(packet, at + 12, -mob.Id)
			buffer.writeu8(packet, at + 16, math.floor(mob.Yaw / (math.pi * 2) * 255) % 256)
			buffer.writeu8(packet, at + 17, mob.State)
			buffer.writeu16(packet, at + 18, math.floor(math.clamp(mob.Health / mob.MaxHealth, 0, 1) * 65535))
		end
		Net.sendUnreliable(player, "MobSync", packet)
	end
end

-- Camps ----------------------------------------------------------------------------

local function fill(state: CampState, now: number)
	local camp = state.Camp
	local def = MobConfig.Mobs[camp.Mob]
	for index = #state.Alive, 1, -1 do
		if not Fighters.Mobs[state.Alive[index].Id] then
			table.remove(state.Alive, index)
			table.insert(state.Next, now + (if def.Boss then MobConfig.BossRespawn else MobConfig.Respawn))
		end
	end
	for index = #state.Next, 1, -1 do
		if state.Next[index] <= now then
			table.remove(state.Next, index)
			local angle = math.random() * math.pi * 2
			local reach = if def.Boss then 0 else math.sqrt(math.random()) * camp.Radius * 0.8
			local x = state.Center.X + math.cos(angle) * reach
			local z = state.Center.Z + math.sin(angle) * reach
			local position = Vector3.new(x, Ground.at(x, z, state.Center.Y), z)
			local mob = Mobs.spawn({
				Def = camp.Mob, Level = def.Level, Position = position, Home = position,
				Leash = camp.Radius * MobConfig.Leash + (if def.Boss then 30 else 0), Group = state.Alive,
			})
			mob.Camp = state
			table.insert(state.Alive, mob)
		end
	end
end

function Mobs.camp(id: string): CampState?
	for _, state in camps do
		if state.Camp.Mob == id then
			return state
		end
	end
	return nil
end

local function playersNear(position: Vector3, radius: number): boolean
	for _, fighter in Fighters.Players do
		if (Fighters.position(fighter) - position).Magnitude < radius then
			return true
		end
	end
	return false
end

function Mobs.init()
	for _, islandId in Islands.Order do
		local island = Islands.Islands[islandId]
		for _, camp in island.Camps do
			local state: CampState = { Island = island, Camp = camp, Center = Land.camp(island, camp), Alive = {}, Next = {} }
			for _ = 1, camp.Count do
				table.insert(state.Next, 0)
			end
			table.insert(camps, state)
		end
	end
	Fighters.Died:Connect(function(victim: Fighter, killer: Fighter?)
		if victim.Kind == "Mob" and Fighters.Mobs[victim.Id] then
			Mobs.remove(victim)
			for player, known in seen do
				if known[victim.Id] then
					known[victim.Id] = nil
					Net.send(player, "Mobs", "Died", victim.Id)
				end
			end
			Mobs.Died:Fire(victim, killer)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		seen[player] = nil
		for _, mob in Fighters.Mobs do
			mob.Dealt[player] = nil
			mob.Used[player] = nil
		end
	end)
end

-- The client is ready to draw monsters.
function Mobs.watch(player: Player)
	seen[player] = {}
end

function Mobs.start()
	local last = os.clock()
	while true do
		task.wait(Game.MobTick)
		local now = os.clock()
		local delta = math.min(now - last, 0.5)
		last = now
		for _, state in camps do
			if playersNear(state.Center, Game.InterestRadius) then
				fill(state, now)
				for _, mob in state.Alive do
					if Fighters.Mobs[mob.Id] then
						think(mob, delta, now)
					end
				end
			end
		end
		for _, mob in Fighters.Mobs do
			-- Raids, sea events and the wanted champion have no camp.
			if not mob.Camp then
				think(mob, delta, now)
			end
		end
		for player in seen do
			sync(player)
		end
	end
end

return Mobs
