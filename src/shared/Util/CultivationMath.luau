--!strict
-- กติกาฝึกปราณ/ทะลวงขั้นแบบ pure (ไม่ yield) ใช้ได้ทั้ง server และ UI
-- ใช้ได้กับสายกายาด้วย (โครง Realm/Stage/EXP เดียวกัน)

local CultivationConfig = require(script.Parent.Parent.Config.CultivationConfig)
local GameIds = require(script.Parent.Parent.Config.GameIds)

export type Track = { Realm: number, Stage: number, EXP: number }

export type ExpResult = {
	StagesGained: number, -- ขึ้นขั้นย่อยกี่ขั้น
	EnteredFirstRealm: boolean, -- จากมนุษย์เข้าขอบเขต 1
	Capped: boolean, -- EXP ตันที่ขั้น 9 (รอทะลวง)
}

local CultivationMath = {}

function CultivationMath.talentMultiplier(tier: number): number
	return (CultivationConfig.TalentMultiplier :: any)[math.clamp(math.floor(tier), 0, GameIds.MaxTalentTier)] or 1
end

-- ดัชนีขั้น: มนุษย์ = 0, ขอบเขต ≥ 1 = (Realm-1)×9 + Stage
function CultivationMath.index(realm: number, stage: number): number
	if realm <= 0 then
		return 0
	end
	return (realm - 1) * GameIds.StagesPerRealm + stage
end

function CultivationMath.maxQi(realm: number, stage: number): number
	return CultivationConfig.QiPerIndex * CultivationMath.index(realm, stage)
end

-- EXP ที่ต้องใช้ในขั้นนี้ (มนุษย์ = EXP เริ่มฝึก)
function CultivationMath.requiredExp(realm: number, stage: number): number
	if realm <= 0 then
		return CultivationConfig.InitiationExp
	end
	return math.floor(100 * 2 ^ (realm - 1) * (1 + 0.25 * (stage - 1)))
end

-- EXP ต่อรอบสมาธิ
function CultivationMath.expPerTick(rootTier: number, locationMultiplier: number, efficiency: number): number
	return CultivationConfig.BaseQiExpPerTick * CultivationMath.talentMultiplier(rootTier) * locationMultiplier * efficiency
end

-- เพิ่ม EXP (แก้ track): มนุษย์ครบ 50 เข้าขอบเขต 1, ขั้น 1–8 ขึ้นเองพร้อมยก EXP เกิน, ขั้น 9 ตัน
function CultivationMath.applyExp(track: Track, amount: number): ExpResult
	local result: ExpResult = { StagesGained = 0, EnteredFirstRealm = false, Capped = false }
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return result
	end

	if track.Realm <= 0 then
		track.EXP += amount
		if track.EXP >= CultivationConfig.InitiationExp then
			track.Realm = 1
			track.Stage = 1
			track.EXP = 0
			result.EnteredFirstRealm = true
		end
		return result
	end

	track.EXP += amount
	while track.Stage < GameIds.StagesPerRealm do
		local required = CultivationMath.requiredExp(track.Realm, track.Stage)
		if track.EXP < required then
			break
		end
		track.EXP -= required
		track.Stage += 1
		result.StagesGained += 1
	end
	if track.Stage >= GameIds.StagesPerRealm then
		local cap = CultivationMath.requiredExp(track.Realm, GameIds.StagesPerRealm)
		if track.EXP >= cap then
			track.EXP = cap
			result.Capped = true
		end
	end
	return result
end

-- EXP เต็มแล้วไหม (ขั้น 9 ที่ตัน) — ใช้กันเสียของตอนดูดหิน
function CultivationMath.isExpFull(track: Track): boolean
	return track.Realm >= 1
		and track.Stage >= GameIds.StagesPerRealm
		and track.EXP >= CultivationMath.requiredExp(track.Realm, GameIds.StagesPerRealm)
end

-- ทะลวงได้ไหม (ไม่รวมสถานะตัวละคร)
function CultivationMath.canBreakthrough(track: Track): (boolean, string)
	if track.Realm <= 0 then
		return false, "Mortal"
	end
	if track.Realm >= GameIds.MaxRealm then
		return false, "MaxRealm"
	end
	if track.Stage < GameIds.StagesPerRealm then
		return false, "NotStage9"
	end
	if track.EXP < CultivationMath.requiredExp(track.Realm, GameIds.StagesPerRealm) then
		return false, "NeedExp"
	end
	return true, "Ok"
end

-- โอกาสทะลวงสำเร็จ (%) จากขอบเขตปัจจุบัน
function CultivationMath.breakthroughChance(realm: number, rootTier: number, locationMultiplier: number): number
	local base = (CultivationConfig.BreakthroughBaseChance :: any)[realm] or 0
	local talentBonus = math.max(0, rootTier - 1) * CultivationConfig.BreakthroughTalentBonusPerTier
	local locationBonus = 0
	for _, rule in CultivationConfig.BreakthroughLocationBonus do
		if locationMultiplier >= rule.MinMultiplier then
			locationBonus = rule.Bonus
			break
		end
	end
	return math.clamp(base + talentBonus + locationBonus, CultivationConfig.BreakthroughMinChance, CultivationConfig.BreakthroughMaxChance)
end

function CultivationMath.applyBreakthroughSuccess(track: Track)
	track.Realm += 1
	track.Stage = 1
	track.EXP = 0
end

-- ล้มเหลว: เสีย EXP ตามขอบเขต คืนจำนวนที่เสีย
function CultivationMath.applyBreakthroughFailure(track: Track): number
	local fraction = (CultivationConfig.BreakthroughFailLoss :: any)[track.Realm] or 0.3
	local lost = math.floor(track.EXP * fraction)
	track.EXP -= lost
	return lost
end

return table.freeze(CultivationMath)
