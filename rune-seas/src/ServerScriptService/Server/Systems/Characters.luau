--!strict
-- Player bodies: spawning, health, energy, speed, and everything that ticks on them.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = script.Parent.Parent
local Check = require(Server.Check)
local Damage = require(Server.Combat.Damage)
local Fighters = require(Server.Combat.Fighters)
local Formula = require(ReplicatedStorage.Shared.Formula)
local Game = require(ReplicatedStorage.Configs.GameConfig)
local Islands = require(ReplicatedStorage.Configs.IslandConfig)
local Kinds = require(Server.Combat.Kinds)
local Land = require(ReplicatedStorage.Shared.Land)
local Mobs = require(script.Parent.Mobs)
local Net = require(Server.Net)
local Profiles = require(Server.Profiles)
local Progress = require(script.Parent.Progress)
local Races = require(ReplicatedStorage.Configs.RaceConfig)
local Shop = require(ReplicatedStorage.Configs.ShopConfig)
local Skills = require(Server.Combat.Skills)
local Types = require(ReplicatedStorage.Shared.Types)
local WeaponLook = require(Server.WeaponLook)
local World = require(script.Parent.World)

type Profile = Types.Profile
type Fighter = Fighters.Fighter

local Characters = {}

-- Recomputes everything derived from the save. Call after any change to stats or gear.
function Characters.refresh(player: Player)
	local profile = Profiles.get(player)
	local fighter = Fighters.of(player)
	if not profile or not fighter then
		return
	end
	fighter.Level = profile.Level
	fighter.Bonus = Formula.bonus(profile)
	fighter.RuneId = profile.Rune
	fighter.Side = profile.Side
	fighter.Crew = profile.Crew
	fighter.PvP = profile.Settings.PvP == true
	fighter.AuraStage = Formula.stage(Shop.Aura.Stages, profile.AuraXP)
	fighter.InstinctStage = Formula.stage(Shop.Instinct.Stages, profile.InstinctXP)

	local share = if fighter.MaxHealth > 0 then fighter.Health / fighter.MaxHealth else 1
	fighter.MaxHealth = Formula.maxHealth(profile, fighter.Bonus)
	fighter.Health = math.max(1, fighter.MaxHealth * share)
	fighter.MaxEnergy = Formula.maxEnergy(profile, fighter.Bonus)
	fighter.Energy = math.min(fighter.Energy, fighter.MaxEnergy)
	local humanoid = fighter.Humanoid
	if humanoid and humanoid.Health > 0 then
		humanoid.MaxHealth = fighter.MaxHealth
		humanoid.Health = fighter.Health
	end
	player:SetAttribute("Level", profile.Level)
	player:SetAttribute("Side", profile.Side)
	player:SetAttribute("Bounty", profile.Bounty[profile.Side])
	player:SetAttribute("Rune", profile.Rune)
	player:SetAttribute("Race", profile.Race)
	player:SetAttribute("Title", profile.Title)
	player:SetAttribute("Crew", profile.Crew)
	player:SetAttribute("PvP", profile.Settings.PvP == true)
	player:SetAttribute("MaxEnergy", fighter.MaxEnergy)
	player:SetAttribute("AuraStage", fighter.AuraStage)
	player:SetAttribute("Jumps", (if profile.Abilities.Leap then Shop.Leap.Jumps else 0) + (fighter.Bonus.Jumps or 0))
	player:SetAttribute("WaterWalk", fighter.Bonus.WaterWalk == true)
end

-- Which weapon the character holds; everyone sees it.
function Characters.hold(player: Player, slot: number)
	local profile = Profiles.get(player)
	if not profile then
		return
	end
	local class, id = Skills.weapon(profile, slot)
	player:SetAttribute("Held", slot)
	player:SetAttribute("HeldId", id)
	if player.Character then
		WeaponLook.wear(player.Character, class, id)
	end
end

function Characters.spawnPoint(profile: Profile): Vector3
	local island = Islands.Islands[profile.Home] or Islands.Islands.Hearthhaven
	local angle = math.random() * math.pi * 2
	return Land.town(island) + Vector3.new(math.cos(angle) * 9, 5, math.sin(angle) * 9)
end

function Characters.teleport(player: Player, position: Vector3)
	local fighter = Fighters.of(player)
	local character = player.Character
	if not fighter or not character then
		return
	end
	local humanoid = fighter.Humanoid
	if humanoid and humanoid.SeatPart then
		humanoid.Sit = false
	end
	fighter.MotionUntil = os.clock() + 3
	-- Streaming: ask for the destination first so nobody lands in an empty world.
	pcall(function()
		player:RequestStreamAroundAsync(position, 4)
	end)
	if character.Parent then
		character:PivotTo(CFrame.new(position))
	end
end

local function onCharacter(player: Player, character: Model)
	local profile = Profiles.get(player)
	local fighter = Fighters.of(player)
	if not profile or not fighter then
		return
	end
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not humanoid or not root then
		return
	end
	fighter.Humanoid = humanoid
	fighter.Root = root
	fighter.Buffs, fighter.Burns = {}, {}
	fighter.StunUntil, fighter.SlowUntil, fighter.Shield = 0, 0, 0
	fighter.Form, fighter.Travel, fighter.Stealthed = nil, nil, false
	fighter.Dead = false
	fighter.TaggedBy = nil
	for _, name in { "Form", "Travel", "Stunned", "Stealth", "Swimming" } do
		player:SetAttribute(name, nil)
	end
	humanoid.BreakJointsOnDeath = false
	humanoid.UseJumpPower = true
	humanoid.JumpPower = Game.JumpPower
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	-- Our own regeneration replaces the default script.
	local regen = character:FindFirstChild("Health")
	if regen then
		regen:Destroy()
	end
	fighter.Health, fighter.MaxHealth = 1, 1
	Characters.refresh(player)
	fighter.Energy = fighter.MaxEnergy
	-- Three seconds of peace after spawning.
	fighter.SafeUntil = os.clock() + 3
	Characters.hold(player, (player:GetAttribute("Held") :: number?) or 1)
	humanoid.Died:Connect(function()
		-- Drowning or resetting while someone is chasing you still counts as their kill.
		Fighters.fell(fighter, if (fighter.TagUntil or 0) > os.clock() then fighter.TaggedBy else nil)
		task.wait(3)
		if player.Parent and player.Character == character then
			Characters.respawn(player)
		end
	end)
end

function Characters.respawn(player: Player)
	local profile = Profiles.get(player)
	if not profile then
		return
	end
	while not workspace:GetAttribute("WorldReady") do
		task.wait(0.2)
	end
	local position = Characters.spawnPoint(profile)
	pcall(function()
		player:RequestStreamAroundAsync(position, 4)
	end)
	player:LoadCharacterAsync()
	local character = player.Character
	if character then
		local fighter = Fighters.of(player)
		if fighter then
			fighter.MotionUntil = os.clock() + 3
		end
		character:PivotTo(CFrame.new(position))
	end
end

-- Ticks ---------------------------------------------------------------------------------

local TICK = 0.2

local function swims(position: Vector3): boolean
	if position.Y > Game.SeaLevel + 1.2 then
		return false
	end
	local island, away = Land.nearest(position)
	if away > 0 then
		return true
	end
	local ground = Land.height(island, position.X, position.Z)
	return ground == nil or ground < 0
end

local function tick(player: Player, fighter: Fighter, now: number)
	local humanoid = fighter.Humanoid
	local root = fighter.Root
	if not humanoid or not root or humanoid.Health <= 0 then
		return
	end
	local profile = Profiles.get(player) :: Profile
	if #fighter.Burns > 0 then
		Damage.burn(fighter, TICK)
		if fighter.Health <= 0 then
			return
		end
	end

	-- Buff bookkeeping
	for index = #fighter.Buffs, 1, -1 do
		if fighter.Buffs[index].Until <= now then
			table.remove(fighter.Buffs, index)
		end
	end
	if fighter.Shield > 0 and (fighter.ShieldUntil or 0) <= now then
		fighter.Shield = 0
	end
	local stealthed = Fighters.has(fighter, "Stealth")
	if stealthed ~= (fighter.Stealthed == true) then
		fighter.Stealthed = stealthed
		player:SetAttribute("Stealth", if stealthed then true else nil)
	end

	-- Regeneration
	local calm = now - fighter.LastHurt > Game.CalmSeconds
	local rate = (if calm then Game.HealthRegenCalm else Game.HealthRegen) * (1 + Fighters.sum(fighter, "Regen"))
	if fighter.Health < fighter.MaxHealth then
		Fighters.heal(fighter, fighter.MaxHealth * rate * TICK)
	end
	local energy = fighter.Energy + fighter.MaxEnergy * Game.EnergyRegen * TICK

	-- Travel and forms cost energy
	if fighter.Travel then
		energy -= fighter.MaxEnergy * (fighter.Travel.Drain + Game.EnergyRegen) * TICK
		if energy <= 0 or fighter.StunUntil > now or humanoid.SeatPart then
			Kinds.endTravel(fighter)
		end
	end
	if fighter.Form then
		energy -= fighter.MaxEnergy * (fighter.Form.Drain + Game.EnergyRegen) * TICK
		if energy <= 0 or fighter.Form.Until <= now then
			Kinds.endForm(fighter)
		end
	end
	fighter.Energy = math.clamp(energy, 0, fighter.MaxEnergy)

	-- The sea hates runes, unless the rune or the blood belongs to it.
	local swimming = humanoid.SeatPart == nil and not fighter.Travel and swims(root.Position)
	if swimming ~= (player:GetAttribute("Swimming") == true) then
		player:SetAttribute("Swimming", if swimming then true else nil)
	end
	if swimming and profile.Rune ~= "" and not fighter.Bonus.Swim and not fighter.Bonus.WaterWalk and fighter.SafeUntil < now then
		fighter.Health -= fighter.MaxHealth * Game.DrownShare * TICK
		fighter.LastHurt = now
		humanoid.Health = math.max(0, fighter.Health)
		if now - (fighter.DrownNotice or 0) > 12 then
			fighter.DrownNotice = now
			Net.notice(player, "Drowning", nil, "Bad")
		end
	end

	-- Speed
	local stunned = fighter.StunUntil > now
	if not stunned and player:GetAttribute("Stunned") then
		player:SetAttribute("Stunned", nil)
	end
	local speed = Game.WalkSpeed * (1 + Fighters.sum(fighter, "Speed"))
	if fighter.SlowUntil > now then
		speed *= 1 - fighter.SlowAmount
	end
	if stunned then
		speed = 0
	end
	if math.abs(humanoid.WalkSpeed - speed) > 0.1 then
		humanoid.WalkSpeed = speed
	end

	-- Instinct dodges come back while nobody hits you.
	if fighter.InstinctOn then
		local most = Shop.Instinct.Dodges[fighter.InstinctStage or 1]
		if (fighter.Dodges or 0) < most and now - (fighter.DodgeAt or 0) > Shop.Instinct.RechargeSeconds then
			fighter.Dodges = (fighter.Dodges or 0) + 1
			fighter.DodgeAt = now
		end
		if (fighter.InstinctGain or 0) > 0 then
			profile.InstinctXP = math.min(Shop.Instinct.Stages[#Shop.Instinct.Stages], profile.InstinctXP + fighter.InstinctGain * 10)
			fighter.InstinctGain = 0
			fighter.InstinctStage = Formula.stage(Shop.Instinct.Stages, profile.InstinctXP)
			Profiles.touch(player, "InstinctXP")
		end
	end

	local function show(name: string, value: any)
		if player:GetAttribute(name) ~= value then
			player:SetAttribute(name, value)
		end
	end
	show("Energy", math.floor(fighter.Energy))
	show("Shield", math.floor(fighter.Shield))
	show("Dodges", if fighter.InstinctOn then fighter.Dodges or 0 else nil)
	show("Tagged", (fighter.TagUntil or 0) > now)
end

local function rollRace(): string
	local total = 0
	for _, race in Races.Races do
		total += race.Weight
	end
	local roll = math.random() * total
	for _, id in Races.Order do
		roll -= Races.Races[id].Weight
		if roll < 0 then
			return id
		end
	end
	return Races.Order[1]
end
Characters.rollRace = rollRace

function Characters.init()
	Players.CharacterAutoLoads = false
	World.Teleport = Characters.teleport
	Progress.StatsChanged:Connect(Characters.refresh)

	Profiles.Loaded:Connect(function(player: Player, profile: Profile)
		if profile.Race == "" then
			profile.Race = rollRace()
		end
		if not profile.Titles.Newcomer then
			profile.Titles.Newcomer = true
			profile.Title = "Newcomer"
		end
		local fighter = Fighters.blank("Player", player.UserId)
		fighter.Player = player
		Fighters.Players[player] = fighter
		player.CharacterAdded:Connect(function(character)
			onCharacter(player, character)
		end)
		Characters.refresh(player)
		Mobs.watch(player)
		Characters.respawn(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		Fighters.Players[player] = nil
	end)

	Net.on("Act", 14, 26, function(player: Player, slot: any, key: any, aim: any)
		local point = Check.vector(aim)
		if not point or type(key) ~= "string" or #key > 10 or type(slot) ~= "number" then
			return
		end
		if slot == 0 then
			Characters.ability(player, key, point)
		elseif slot == 1 or slot == 2 or slot == 3 or slot == 4 then
			local ok, why = Skills.use(player, slot, key, point)
			if not ok and why then
				Net.send(player, "Fx", "Refused", slot, key, why)
			end
		end
	end)
	Net.handle("Hold", function(player: Player, slot: any)
		if not Check.integer(slot, 1, 4) then
			return false, "Error"
		end
		Characters.hold(player, slot)
		return true
	end, 6, 10)
end

-- Set by Abilities.
Characters.ability = function(_player: Player, _key: string, _point: Vector3) end

function Characters.start()
	while true do
		task.wait(TICK)
		local now = os.clock()
		for player, fighter in Fighters.Players do
			tick(player, fighter, now)
		end
	end
end

return Characters
