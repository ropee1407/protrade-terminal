--!strict
-- Arm and body movement for attacks, laid over whatever the character is doing.
-- Written for R15; other rigs simply keep their normal animation.
local RunService = game:GetService("RunService")

local Poses = {}

type Play = { Joints: { [string]: any }, Name: string, From: number, Length: number, Character: Model }
type Shape = (t: number) -> { [string]: CFrame }

local rad = math.rad
local function turn(x: number, y: number?, z: number?): CFrame
	return CFrame.Angles(rad(x), rad(y or 0), rad(z or 0))
end
-- Goes up to 1 at `peak`, then down to 0 at the end.
local function bump(t: number, peak: number): number
	return if t < peak then (t / peak) ^ 0.7 else math.max(0, 1 - ((t - peak) / (1 - peak)) ^ 1.6)
end
-- From a to b between two moments, snapping quickly.
local function sweep(t: number, from: number, to: number, a: number, b: number): number
	local share = math.clamp((t - from) / (to - from), 0, 1)
	return a + (b - a) * share * share * (3 - 2 * share)
end

local function punch(side: string, other: string, sign: number): Shape
	return function(t)
		local out = bump(t, 0.35)
		return {
			[side .. "Shoulder"] = turn(92 * out, 0, 0), [side .. "Elbow"] = turn(12 * out), [other .. "Shoulder"] = turn(35 * out), [other .. "Elbow"] = turn(95 * out),
			Waist = turn(-6 * out, 32 * sign * out), Root = turn(0, 6 * sign * out),
		}
	end
end

local SHAPES: { [string]: Shape } = {
	Punch1 = punch("Right", "Left", 1),
	Punch2 = punch("Left", "Right", -1),
	Cut1 = function(t)
		local w = bump(t, 0.4)
		return { RightShoulder = turn(sweep(t, 0.1, 0.5, 165, 35), 0, sweep(t, 0.1, 0.5, 30, -40) * w), RightElbow = turn(30 * w), Waist = turn(-8 * w, sweep(t, 0.1, 0.5, -34, 36) * w) }
	end,
	Cut2 = function(t)
		local w = bump(t, 0.4)
		return { RightShoulder = turn(85, 0, sweep(t, 0.1, 0.5, -70, 62) * w), RightElbow = turn(18 * w), Waist = turn(-5 * w, sweep(t, 0.1, 0.5, 42, -40) * w) }
	end,
	Slam = function(t)
		local w = bump(t, 0.45)
		local lift = sweep(t, 0.2, 0.5, 178, 40)
		return { RightShoulder = turn(lift * w), LeftShoulder = turn(lift * w), RightElbow = turn(25 * w), LeftElbow = turn(25 * w), Waist = turn(sweep(t, 0.2, 0.5, 18, -30) * w) }
	end,
	Throw = function(t)
		local w = bump(t, 0.3)
		return { RightShoulder = turn(sweep(t, 0, 0.3, 150, 90) * w), RightElbow = turn(sweep(t, 0, 0.3, 70, 5)), LeftShoulder = turn(40 * w, 0, -20 * w), Waist = turn(-4 * w, 24 * w) }
	end,
	Draw = function(t)
		local w = bump(t, 0.25)
		return { LeftShoulder = turn(90 * w, 0, 8 * w), RightShoulder = turn(88 * w, 0, 40 * w), RightElbow = turn(110 * w), Waist = turn(0, -34 * w) }
	end,
	Push = function(t)
		local w = bump(t, 0.2)
		return { RightShoulder = turn(90 * w, 0, -8 * w), LeftShoulder = turn(90 * w, 0, 8 * w), RightElbow = turn(8 * w), LeftElbow = turn(8 * w), Waist = turn(-8 * w) }
	end,
	Raise = function(t)
		local w = bump(t, 0.35)
		return { RightShoulder = turn(172 * w, 0, 14 * w), RightElbow = turn(10 * w), LeftShoulder = turn(28 * w, 0, -24 * w), Waist = turn(10 * w), Neck = turn(16 * w) }
	end,
	Open = function(t)
		local w = bump(t, 0.4)
		return { RightShoulder = turn(30 * w, 0, 82 * w), LeftShoulder = turn(30 * w, 0, -82 * w), Waist = turn(12 * w), Neck = turn(14 * w) }
	end,
	Flurry = function(t)
		local w = math.min(1, (1 - t) * 6)
		local beat = math.sin(t * math.pi * 14)
		return {
			RightShoulder = turn((60 + 35 * beat) * w), RightElbow = turn((45 - 45 * beat) * w), LeftShoulder = turn((60 - 35 * beat) * w), LeftElbow = turn((45 + 45 * beat) * w),
			Waist = turn(-8 * w, 20 * beat * w),
		}
	end,
	Rush = function(t)
		local w = bump(t, 0.25)
		return { RightShoulder = turn(-38 * w, 0, 14 * w), LeftShoulder = turn(-38 * w, 0, -14 * w), Waist = turn(-30 * w), Neck = turn(22 * w) }
	end,
}

local KIND: { [string]: { string | number } } = {
	Bolt = { "Throw", 0.45 }, Beam = { "Push", 0.9 }, Nova = { "Slam", 0.6 }, Strike = { "Raise", 0.8 }, Field = { "Raise", 0.7 },
	Chain = { "Throw", 0.4 }, Dash = { "Rush", 0.5 }, Leap = { "Slam", 0.9 }, Blink = { "Rush", 0.3 }, Barrage = { "Flurry", 1.2 },
	Orbit = { "Open", 0.7 }, Buff = { "Open", 0.8 }, Form = { "Open", 0.8 },
}

local playing: { [Model]: Play } = {}

function Poses.play(character: Model?, name: string, seconds: number)
	if not character or not SHAPES[name] then
		return
	end
	local joints: { [string]: any } = {}
	for _, item in character:GetDescendants() do
		if item:IsA("Motor6D") or item:IsA("AnimationConstraint") then
			joints[item.Name] = item
		end
	end
	playing[character] = { Joints = joints, Name = name, From = os.clock(), Length = seconds, Character = character }
end

function Poses.kind(character: Model?, kind: string, seconds: number?)
	local entry = KIND[kind]
	if entry then
		Poses.play(character, entry[1] :: string, seconds or entry[2] :: number)
	end
end

function Poses.swing(character: Model?, class: string, look: string, combo: number)
	if class == "Style" then
		Poses.play(character, if combo == 4 then "Slam" elseif combo % 2 == 1 then "Punch1" else "Punch2", 0.36)
	elseif class == "Blade" then
		Poses.play(character, if combo == 4 then "Slam" elseif combo % 2 == 1 then "Cut1" else "Cut2", 0.42)
	else
		Poses.play(character, if look == "Bow" or look == "Crossbow" then "Draw" else "Throw", 0.4)
	end
end

function Poses.start()
	-- Stepped runs after the Animator has written its pose and before physics uses it.
	RunService.Stepped:Connect(function()
		local now = os.clock()
		for character, play in playing do
			local t = (now - play.From) / play.Length
			if t >= 1 or not character.Parent then
				playing[character] = nil
			else
				for name, frame in SHAPES[play.Name](t) do
					local joint = play.Joints[name]
					if joint then
						joint.Transform = frame
					end
				end
			end
		end
	end)
end

return Poses
