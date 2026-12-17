--!strict
-- คณิตศาสตร์ความชำนาญ (pure ไม่มี side effect ทดสอบได้)

local MasteryConfig = require(script.Parent.Parent.Config.MasteryConfig)

export type Entry = { Level: number, EXP: number }

local MasteryMath = {}

local VALID: { [string]: boolean } = {}
for _, id in MasteryConfig.Ids do
	VALID[id] = true
end

function MasteryMath.isValidId(id: any): boolean
	return type(id) == "string" and VALID[id] == true
end

-- EXP ที่ต้องใช้จากเลเวลนี้ไปเลเวลถัดไป
function MasteryMath.requiredExp(level: number): number
	return math.floor(MasteryConfig.ExpBase * level ^ MasteryConfig.ExpExponent)
end

-- ตัวคูณโบนัส 1.0 (เลเวล 1) ถึง MaxBonusMultiplier (เลเวลสูงสุด)
function MasteryMath.multiplier(level: number): number
	local maxLevel = MasteryConfig.MaxLevel
	local t = math.clamp((level - 1) / (maxLevel - 1), 0, 1)
	return 1 + (MasteryConfig.MaxBonusMultiplier - 1) * t
end

function MasteryMath.newEntry(): Entry
	return { Level = 1, EXP = 0 }
end

-- เพิ่ม EXP ให้ entry (แก้ในที่) คืนจำนวนเลเวลที่ขึ้น
function MasteryMath.applyExp(entry: Entry, amount: number): number
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
		return 0
	end
	local gained = 0
	if entry.Level >= MasteryConfig.MaxLevel then
		entry.Level = MasteryConfig.MaxLevel
		entry.EXP = 0
		return 0
	end
	entry.EXP += math.min(amount, MasteryConfig.MaxExpPerGrant)
	while entry.Level < MasteryConfig.MaxLevel and entry.EXP >= MasteryMath.requiredExp(entry.Level) do
		entry.EXP -= MasteryMath.requiredExp(entry.Level)
		entry.Level += 1
		gained += 1
	end
	if entry.Level >= MasteryConfig.MaxLevel then
		entry.EXP = 0
	end
	return gained
end

return table.freeze(MasteryMath)
