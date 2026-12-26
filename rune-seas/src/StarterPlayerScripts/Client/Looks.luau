--!strict
-- How players look while powers are on: Beast forms, aura, awakening, wings, stealth.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Bodies = require(script.Parent.Bodies)
local Elements = require(script.Parent.Elements)
local Races = require(ReplicatedStorage.Configs.RaceConfig)
local RuneConfig = require(ReplicatedStorage.Configs.RuneConfig)
local Spark = require(script.Parent.Spark)

local Looks = {}

local FORMS: { [string]: { Body: string, Scale: number, Drop: number } } = {
	-- Drop: how far the figure's feet are below the character's middle.
	Raven = { Body = "Flyer", Scale = 1.5, Drop = 3.4 },
	Serpent = { Body = "Serpent", Scale = 1.7, Drop = 3 },
	Wolf = { Body = "Beast", Scale = 1.9, Drop = 3 },
}

local shown: { [Player]: string } = {}
local hidden: { [Player]: boolean } = {}
local nextPuff = 0

local function veil(character: Model, amount: number)
	for _, item in character:GetDescendants() do
		if (item:IsA("BasePart") or item:IsA("Decal")) and item.Name ~= "HumanoidRootPart" then
			(item :: any).LocalTransparencyModifier = amount
		end
	end
end

local function step()
	local now = os.clock()
	local puff = now > nextPuff
	if puff then
		nextPuff = now + 0.12
	end
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local form = player:GetAttribute("Form") :: string?
		if not character or not root then
			form = nil
		end
		if shown[player] ~= form then
			if shown[player] then
				Bodies.undress(player)
				if character then
					veil(character, 0)
				end
			end
			shown[player] = form :: any
			local info = form and FORMS[form]
			local rune = RuneConfig.Runes[(player:GetAttribute("Rune") :: string?) or ""]
			if info and rune and root then
				Bodies.dress(player, info.Body, rune.Accent:Lerp(rune.Color, 0.35), rune.Color, info.Scale, root.Position)
			end
		end
		if character and root then
			if form and FORMS[form] then
				local mob = Bodies.Puppets[player]
				if mob then
					mob.Goal = root.Position - Vector3.new(0, FORMS[form].Drop, 0)
					local look = root.CFrame.LookVector
					mob.GoalYaw = math.atan2(-look.X, -look.Z)
				end
				-- The camera resets this value every frame for the local player.
				veil(character, 1)
			elseif player:GetAttribute("Stealth") then
				veil(character, if player == Players.LocalPlayer then 0.6 else 1)
				hidden[player] = true
			elseif hidden[player] then
				hidden[player] = nil
				veil(character, 0)
			end
			if puff and Spark.visible(root.Position) and not player:GetAttribute("Stealth") then
				if player:GetAttribute("Aura") then
					for _, name in { "RightHand", "LeftHand", "Right Arm", "Left Arm" } do
						local hand = character:FindFirstChild(name)
						if hand and hand:IsA("BasePart") then
							Spark.paint({ Shape = "Ball", Color = Color3.fromRGB(236, 178, 76), From = hand.CFrame, Size = hand.Size * 1.7, Grow = hand.Size * 0.6, Life = 0.24, Clear = 0.45 })
						end
					end
				end
				if player:GetAttribute("Awakened") then
					local race = Races.Races[(player:GetAttribute("Race") :: string?) or ""]
					local color = if race then race.Color else Color3.new(1, 1, 1)
					Spark.paint({ Shape = "Ball", Color = color, From = root.CFrame, To = root.CFrame * CFrame.new(0, 3, 0), Size = Vector3.new(4.4, 7, 3.4), Grow = Vector3.new(1, 8, 1), Life = 0.35, Clear = 0.72 })
				end
				local travel = player:GetAttribute("Travel")
				local rune = RuneConfig.Runes[(player:GetAttribute("Rune") :: string?) or ""]
				if travel and rune then
					local element = Elements.of(rune.Element)
					local back = root.CFrame * CFrame.new(0, -1, 0)
					Spark.paint({ Shape = "Ball", Color = element.Color, From = back, Size = Vector3.new(2.6, 2.6, 2.6), Grow = Vector3.new(0.3, 0.3, 0.3), Life = 0.6, Clear = 0.35 })
				end
				if (player:GetAttribute("Shield") :: number?) and (player:GetAttribute("Shield") :: number) > 0 then
					Spark.paint({ Shape = "Ball", Color = Color3.fromRGB(120, 180, 255), Material = Enum.Material.ForceField, From = CFrame.identity, Size = Vector3.new(7, 8, 7), Life = 0.2, Clear = 0.5, Fade = 0.8, Follow = function()
						return if root.Parent then root.Position else nil
					end })
				end
				if player:GetAttribute("Stunned") then
					local spin = now * 5
					local spot = root.Position + Vector3.new(math.cos(spin) * 1.8, 3.4, math.sin(spin) * 1.8)
					Spark.paint({ Shape = "Block", Color = Color3.fromRGB(255, 225, 120), From = CFrame.new(spot) * CFrame.Angles(0.8, spin, 0.6), Size = Vector3.new(0.5, 0.5, 0.5), Life = 0.5 })
				end
			end
		end
	end
end

function Looks.start()
	RunService.RenderStepped:Connect(step)
	Players.PlayerRemoving:Connect(function(player: Player)
		Bodies.undress(player)
		shown[player] = nil
		hidden[player] = nil
	end)
end

return Looks
