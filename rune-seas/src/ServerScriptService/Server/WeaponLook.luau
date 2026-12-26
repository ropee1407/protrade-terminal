--!strict
-- Puts the held weapon into a character's hands.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Figures = require(ReplicatedStorage.Shared.Figures)
local Weapons = require(ReplicatedStorage.Configs.WeaponConfig)

local WeaponLook = {}

local NAME = "HeldWeapon"

local function attach(model: Model, hand: BasePart, look: string, color: Color3)
	-- Grip: the blade points forward out of the fist.
	local grip = CFrame.new(0, -hand.Size.Y * (if hand.Name == "RightHand" or hand.Name == "LeftHand" then 0.1 else 0.42), 0) * CFrame.Angles(math.rad(-90), 0, 0)
	for _, spec in Figures.weapon(look, color) do
		local part = Figures.part(spec, 1)
		part.Name = "Piece"
		part.Massless = true
		part.CFrame = hand.CFrame * grip * spec.Offset
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = hand
		weld.Part1 = part
		weld.Parent = part
		part.Parent = model
	end
end

function WeaponLook.wear(character: Model, class: string, id: string)
	local old = character:FindFirstChild(NAME)
	if old then
		old:Destroy()
	end
	if class == "Rune" or id == "" then
		return
	end
	local weapon = ((Weapons :: any)[class])[id]
	if not weapon or weapon.Look == "Fist" then
		return
	end
	local right = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	local left = character:FindFirstChild("LeftHand") or character:FindFirstChild("Left Arm")
	if not right or not right:IsA("BasePart") then
		return
	end
	local model = Instance.new("Model")
	model.Name = NAME
	attach(model, right, weapon.Look, weapon.Color)
	if (weapon.Look == "Hatchets" or weapon.Look == "Claw") and left and left:IsA("BasePart") then
		attach(model, left, weapon.Look, weapon.Color)
	end
	model.Parent = character
end

return WeaponLook
