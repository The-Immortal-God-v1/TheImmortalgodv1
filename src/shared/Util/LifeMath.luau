--!strict
-- กติการะบบชีวิตแบบ pure (ไม่ yield) ใช้ได้ทั้ง server และ client

local GameIds = require(script.Parent.Parent.Config.GameIds)
local LifeConfig = require(script.Parent.Parent.Config.LifeConfig)

export type Activity = LifeConfig.Activity

local LifeMath = {}

-- ตัวคูณความต้องการอาหารตามขอบเขตปราณ
function LifeMath.foodNeedMultiplier(qiRealm: number): number
	local value = (LifeConfig.FoodNeedByQiRealm :: any)[math.clamp(math.floor(qiRealm), 0, GameIds.MaxRealm)]
	return if type(value) == "number" then value else 1
end

-- Hunger/Thirst ที่ลดลงในช่วงเวลา seconds วินาที
function LifeMath.drain(activity: Activity, seconds: number, qiRealm: number): (number, number)
	local rate = (LifeConfig.DrainPerMinute :: any)[activity] or LifeConfig.DrainPerMinute.Idle
	local factor = (seconds / 60) * LifeMath.foodNeedMultiplier(qiRealm)
	return rate.Hunger * factor, rate.Thirst * factor
end

function LifeMath.clampNeed(value: number): number
	return math.clamp(value, 0, LifeConfig.MaxNeed)
end

-- ดัชนีกายา: มนุษย์ = 0, Realm ≥ 1 = (Realm-1)×9 + Stage
function LifeMath.bodyIndex(realm: number, stage: number): number
	if realm <= 0 then
		return 0
	end
	return (realm - 1) * GameIds.StagesPerRealm + stage
end

function LifeMath.maxStamina(bodyRealm: number, bodyStage: number): number
	return LifeConfig.StaminaBase + LifeConfig.StaminaPerBodyIndex * LifeMath.bodyIndex(bodyRealm, bodyStage)
end

-- Stamina ที่ฟื้นต่อวินาที (หิว/หิวน้ำต่ำ ฟื้นช้าลง)
function LifeMath.staminaRegenPerSecond(activity: Activity, hunger: number, thirst: number): number
	local base = (LifeConfig.StaminaRegenPerSecond :: any)[activity] or 0
	if hunger < LifeConfig.LowNeedThreshold or thirst < LifeConfig.LowNeedThreshold then
		return base * LifeConfig.LowNeedRegenMultiplier
	end
	return base
end

-- ประสิทธิภาพการฝึก: 0 = ฝึกไม่ได้ (หิวหรือหิวน้ำหมด)
function LifeMath.trainingEfficiency(hunger: number, thirst: number): number
	if hunger <= 0 or thirst <= 0 then
		return 0
	end
	if hunger < LifeConfig.TrainingPenaltyThreshold or thirst < LifeConfig.TrainingPenaltyThreshold then
		return LifeConfig.TrainingPenaltyMultiplier
	end
	return 1
end

-- ผลของการกิน: คืน (hunger ใหม่, thirst ใหม่, HP ที่ฟื้น, มีผลไหม)
function LifeMath.consumeResult(
	effect: { Hunger: number?, Thirst: number?, HP: number? },
	hunger: number,
	thirst: number,
	hpMissing: number
): (number, number, number, boolean)
	local newHunger = LifeMath.clampNeed(hunger + (effect.Hunger or 0))
	local newThirst = LifeMath.clampNeed(thirst + (effect.Thirst or 0))
	local heal = math.min(effect.HP or 0, math.max(0, hpMissing))
	local useful = newHunger > hunger or newThirst > thirst or heal > 0
	return newHunger, newThirst, heal, useful
end

return table.freeze(LifeMath)
