--!strict
-- สุ่มของในหีบ (pure — ส่ง Random เข้ามาเพื่อทดสอบซ้ำได้)

local TreasureConfig = require(script.Parent.Parent.Config.TreasureConfig)

export type Reward = { Kind: "Item" | "Currency", Id: string, Amount: number }

local TreasureMath = {}

-- สุ่มของ tier นี้ (ไม่ซ้ำรายการ) คืนรายการของที่ได้
function TreasureMath.rollLoot(tier: TreasureConfig.Tier, rng: Random): { Reward }
	local pool = table.clone(tier.Loot)
	local rewards: { Reward } = {}
	for _ = 1, math.min(tier.Rolls, #pool) do
		local total = 0
		for _, e in pool do
			total += e.Weight
		end
		local roll = rng:NextNumber() * total
		local pickIndex = #pool
		for i, e in pool do
			if roll < e.Weight then
				pickIndex = i
				break
			end
			roll -= e.Weight
		end
		local picked = table.remove(pool, pickIndex) :: TreasureConfig.LootEntry
		table.insert(rewards, { Kind = picked.Kind, Id = picked.Id, Amount = rng:NextInteger(picked.Min, picked.Max) })
	end
	return rewards
end

-- เหลือเวลาคูลดาวน์กี่วินาที (0 = เปิดได้)
function TreasureMath.cooldownLeft(lastOpened: number?, cooldownSeconds: number, now: number): number
	if lastOpened == nil or lastOpened <= 0 then
		return 0
	end
	return math.max(0, lastOpened + cooldownSeconds - now)
end

return table.freeze(TreasureMath)
