--!strict
-- A small seeded generator, so server and client get the same answer from the same seed.
export type Rng = { State: number, Next: (self: Rng) -> number, Range: (self: Rng, low: number, high: number) -> number, Int: (self: Rng, low: number, high: number) -> number }

local Rng = {}

local MODULUS = 2147483647
local FACTOR = 48271

function Rng.new(seed: number): Rng
	local self: any = { State = math.floor(math.abs(seed)) % (MODULUS - 1) + 1 }
	function self.Next(this: any): number
		this.State = (this.State * FACTOR) % MODULUS
		return (this.State - 1) / (MODULUS - 1)
	end
	function self.Range(this: any, low: number, high: number): number
		return low + this:Next() * (high - low)
	end
	function self.Int(this: any, low: number, high: number): number
		return math.min(high, low + math.floor(this:Next() * (high - low + 1)))
	end
	-- Nearby seeds start out alike; burn a few.
	for _ = 1, 4 do
		self:Next()
	end
	return self
end

-- Points of a scattered strike. The server hits them and the client draws them.
function Rng.scatter(count: number, spread: number?, center: Vector3, seed: number): { Vector3 }
	local points = {}
	local rng = Rng.new(seed)
	for index = 1, count do
		if index == 1 or not spread then
			table.insert(points, center)
		else
			local angle = rng:Range(0, math.pi * 2)
			local reach = math.sqrt(rng:Next()) * spread
			table.insert(points, center + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach))
		end
	end
	return points
end

return Rng
