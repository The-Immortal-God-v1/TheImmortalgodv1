--!strict
-- คณิตศาสตร์มินิเกมคุมไฟ (pure ทดสอบได้)

local AlchemyConfig = require(script.Parent.Parent.Config.AlchemyConfig)

local AlchemyMath = {}

-- เวลาคุมไฟที่ต้องได้ (วินาที) หลังโบนัส Mastery (1.0–1.5) และ Passive สำนัก
function AlchemyMath.requiredSeconds(masteryMultiplier: number, factionMultiplier: number?): number
	local m = math.max(1, masteryMultiplier)
	return AlchemyConfig.RequiredInRangeSeconds / m * (factionMultiplier or 1)
end

-- ไฟหลังผ่านไป dt วินาที (noise = ค่าสุ่ม -1..1)
function AlchemyMath.stepHeat(heat: number, dt: number, noise: number): number
	local change = (-AlchemyConfig.CoolingPerSecond + AlchemyConfig.DriftPerSecond * math.clamp(noise, -1, 1)) * dt
	return math.clamp(heat + change, 0, AlchemyConfig.BurnHeat)
end

function AlchemyMath.adjust(heat: number, direction: "Stoke" | "Cool"): number
	local delta = if direction == "Stoke" then AlchemyConfig.StokeAmount else -AlchemyConfig.CoolAmount
	return math.clamp(heat + delta, 0, AlchemyConfig.BurnHeat)
end

function AlchemyMath.inRange(heat: number, minHeat: number, maxHeat: number): boolean
	return heat >= minHeat and heat <= maxHeat
end

-- ผลตอนหมดเวลา/ไฟไหม้: (สำเร็จ, เหตุผล)
--   "Burnt" ไฟถึงจุดไหม้, "Unstable" คุมไฟได้ไม่ถึงเวลาที่ต้องการ
function AlchemyMath.evaluate(inRangeSeconds: number, requiredSeconds: number, burnt: boolean): (boolean, string)
	if burnt then
		return false, "Burnt"
	end
	if inRangeSeconds + 1e-6 >= requiredSeconds then
		return true, "Ok"
	end
	return false, "Unstable"
end

return table.freeze(AlchemyMath)
