--!strict
-- ความชำนาญ (Mastery) 12 สาย — FULL_PROTOTYPE_PROMPT หัวข้อ 12
--   เลเวล 1–100, RequiredEXP(level) = floor(50 × level^1.5), โบนัสสูงสุด 1.5 เท่า (เพิ่มเป็นเส้นตรงตามเลเวล)
--   ได้ EXP เฉพาะกิจกรรมที่สำเร็จและ server ตรวจแล้ว ผ่าน MasteryService ตัวเดียว

local MasteryConfig = {}

-- ลำดับ = ลำดับที่ UI แสดง
MasteryConfig.Ids = table.freeze({
	"Sword",
	"Spear",
	"Fist",
	"QiControl",
	"BodyTraining",
	"Alchemy",
	"Blacksmithing",
	"Herbalism",
	"Mining",
	"Fishing",
	"Cooking",
	"Hunting",
})

MasteryConfig.Names = table.freeze({
	Sword = "วิชากระบี่",
	Spear = "วิชาทวน",
	Fist = "วิชาหมัด",
	QiControl = "ควบคุมปราณ",
	BodyTraining = "ฝึกกายา",
	Alchemy = "ปรุงยา",
	Blacksmithing = "ตีเหล็ก",
	Herbalism = "เก็บสมุนไพร",
	Mining = "ขุดแร่",
	Fishing = "ตกปลา",
	Cooking = "ทำอาหาร",
	Hunting = "ล่าสัตว์",
})

MasteryConfig.MaxLevel = 100
MasteryConfig.ExpBase = 50
MasteryConfig.ExpExponent = 1.5
-- ตัวคูณที่เลเวลสูงสุด (เลเวล 1 = 1.0)
MasteryConfig.MaxBonusMultiplier = 1.5
-- ได้ EXP ต่อครั้งเกินนี้ไม่ได้ (กันระบบอื่นส่งค่าผิด)
MasteryConfig.MaxExpPerGrant = 500

-- EXP ต่อกิจกรรมที่สำเร็จ [เสนอ] (Sword/Spear/Fist/Hunting = ระบบต่อสู้ของคนที่ 3 เรียก MasteryService:AddExp เอง)
MasteryConfig.Rewards = table.freeze({
	HerbGather = 6, -- เก็บสมุนไพร 1 ครั้ง (Herbalism)
	OreMine = 6, -- ขุดแร่ 1 ครั้ง (Mining)
	FishCatch = 10, -- ได้ปลา 1 ตัว (Fishing)
	CookMeal = 8, -- ทำอาหาร 1 จาน (Cooking)
	BodyStation = 2, -- ใช้จุดฝึกกายสำเร็จ 1 ครั้ง (BodyTraining)
	QiStageUp = 20, -- ขึ้นขั้นปราณ 1 ครั้ง (QiControl)
	AlchemySuccess = 25, -- ปรุงยาสำเร็จ (Alchemy) — ล้มเหลวไม่ได้ EXP
	ForgeItem = 30, -- ตีอาวุธสำเร็จ (Blacksmithing)
})

return table.freeze(MasteryConfig)
