--!strict
-- ตีเหล็ก — FULL_PROTOTYPE_PROMPT หัวข้อ 12 (ค่าที่ Prompt ไม่ได้ระบุ = [เสนอ])
--
-- คนที่ 4 วาง Part ติด tag Forge_Anvil (เตาตีเหล็ก) server สร้าง ProximityPrompt กดค้าง ForgeSeconds ให้เอง
-- ตีแบบจับเวลา: server จับเวลาเองตั้งแต่เริ่มกดค้าง ต้องกดค้างครบเวลาจึงได้อาวุธ
-- ใช้แร่ + ฟืน + แปลนที่รู้ (ลบวัตถุดิบและเพิ่มอาวุธใน Update เดียว: กระเป๋าเต็ม = ไม่เสียวัตถุดิบ)
-- คุณภาพอาวุธ (Slot.Quality) สุ่มตาม Blacksmithing mastery มีเพดาน
-- ไม่มีระบบความทนทาน (Durability) ใน prototype — ไม่แสดงหลอดความทนทานปลอม

export type Blueprint = {
	Inputs: { [string]: number },
	Output: string,
	Starter: boolean, -- true = รู้ตั้งแต่เริ่ม (สอนในบทเรียน), false = เรียนจากแปลน (LearnedRecipes "Forge:<id>")
}

local function blueprint(def: Blueprint): Blueprint
	return table.freeze(def) :: any
end

local ForgingConfig = {}

ForgingConfig.AnvilTag = "Forge_Anvil"
ForgingConfig.MaxDistance = 10
ForgingConfig.ForgeSeconds = 5
-- ยอมให้เวลากดค้างสั้นกว่ากำหนดได้เท่านี้ (ความหน่วงเครือข่าย)
ForgingConfig.TimingToleranceSeconds = 0.3

ForgingConfig.Blueprints = table.freeze({
	IronSword = blueprint({
		Inputs = table.freeze({ IronOre = 5, Firewood = 2 }) :: any,
		Output = "IronSword",
		Starter = true,
	}),
	IronSpear = blueprint({
		Inputs = table.freeze({ IronOre = 4, SpiritJade = 1, Firewood = 2 }) :: any,
		Output = "IronSpear",
		Starter = false, -- แปลน Blueprint_IronSpear (หีบหายาก)
	}),
})
ForgingConfig.Order = table.freeze({ "IronSword", "IronSpear" })

-- คุณภาพ (Slot.Quality) และตัวคูณค่าพลังที่ระบบต่อสู้ (คนที่ 3) ใช้คูณ Equip.PhysicalAtk
ForgingConfig.Qualities = table.freeze({
	table.freeze({ Tier = 1, Name = "ธรรมดา", StatMultiplier = 1.0 }),
	table.freeze({ Tier = 2, Name = "ดี", StatMultiplier = 1.15 }),
	table.freeze({ Tier = 3, Name = "ยอดเยี่ยม", StatMultiplier = 1.3 }),
})
-- โอกาส (0–1) ที่เลเวล Blacksmithing 1 และที่เลเวลสูงสุด (เพิ่มเป็นเส้นตรง) [เสนอ]
ForgingConfig.FineChance = table.freeze({ Min = 0.10, Max = 0.45 })
ForgingConfig.SuperiorChance = table.freeze({ Min = 0.01, Max = 0.20 })

return table.freeze(ForgingConfig)
