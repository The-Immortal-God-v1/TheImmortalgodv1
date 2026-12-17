--!strict
-- จำกัดจำนวนครั้งที่ผู้เล่นแต่ละคนเรียก Remote ได้ (token bucket)
-- ตัวอย่าง: RateLimiter.new(5, 1) = เฉลี่ย 5 ครั้งต่อวินาที กดรัวสะสมได้สูงสุด 5 ครั้ง

local Players = game:GetService("Players")

export type RateLimiter = {
	allow: (self: RateLimiter, player: Player) -> boolean,
}

type Bucket = { tokens: number, last: number }

local RateLimiter = {}

function RateLimiter.new(maxCalls: number, perSeconds: number): RateLimiter
	assert(maxCalls > 0 and perSeconds > 0, "RateLimiter ต้องการ maxCalls และ perSeconds มากกว่า 0")

	local buckets: { [Player]: Bucket } = {}
	local refillPerSecond = maxCalls / perSeconds

	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
	end)

	local limiter = {}

	function limiter.allow(_self: any, player: Player): boolean
		local now = os.clock()
		local bucket = buckets[player]
		if not bucket then
			bucket = { tokens = maxCalls, last = now }
			buckets[player] = bucket
		end

		bucket.tokens = math.min(maxCalls, bucket.tokens + (now - bucket.last) * refillPerSecond)
		bucket.last = now

		if bucket.tokens < 1 then
			return false
		end
		bucket.tokens -= 1
		return true
	end

	return (limiter :: any) :: RateLimiter
end

return table.freeze(RateLimiter)
