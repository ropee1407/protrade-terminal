--!strict
-- Guards for values that come from a client.
local Check = {}

function Check.number(value: any, low: number, high: number): number?
	if type(value) ~= "number" or value ~= value or value < low or value > high then
		return nil
	end
	return value
end

function Check.integer(value: any, low: number, high: number): number?
	local number = Check.number(value, low, high)
	return if number and number == math.floor(number) then number else nil
end

function Check.text(value: any, longest: number): string?
	if type(value) ~= "string" or #value == 0 or #value > longest then
		return nil
	end
	return value
end

function Check.vector(value: any): Vector3?
	if typeof(value) ~= "Vector3" then
		return nil
	end
	local vector = value :: Vector3
	local size = vector.X + vector.Y + vector.Z
	if size ~= size or math.abs(vector.X) > 1e6 or math.abs(vector.Y) > 1e6 or math.abs(vector.Z) > 1e6 then
		return nil
	end
	return vector
end

function Check.player(value: any): Player?
	if typeof(value) == "Instance" and (value :: Instance):IsA("Player") and (value :: Instance).Parent then
		return value :: Player
	end
	return nil
end

return Check
