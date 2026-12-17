--!strict
-- ระบบฝึกปราณ (นั่งสมาธิ) และทะลวงขั้น
-- ตัวเลข = [PROTOTYPE DEFAULT] ตาม FULL_PROTOTYPE_PROMPT หัวข้อ 9 (ค่าที่ Prompt ไม่ได้ระบุ มีป้าย [เสนอ])
-- ชื่อขอบเขตอยู่ใน GameIds.QiRealmNames (Issue #16)

local CultivationConfig = {}

-- ได้ EXP ปราณทุกกี่วินาทีระหว่างนั่งสมาธิ และได้ฐานเท่าไร
CultivationConfig.ExpTickSeconds = 10
CultivationConfig.BaseQiExpPerTick = 10

-- ตัวคูณจากระดับรากวิญญาณ [0..4]
CultivationConfig.TalentMultiplier = table.freeze({ [0] = 0.5, 1, 1.5, 2, 3 })

-- มนุษย์ธรรมดา: EXP ครบเท่านี้เข้า "ก่อปราณ ขั้น 1" (EXP เริ่มใหม่ที่ 0)
CultivationConfig.InitiationExp = 50

-- ตัวคูณสถานที่: Part ที่ติด tag CultivationSpot ใช้ attribute "Multiplier" (เช่น ธรรมชาติ 1.2, ลานสำนัก 1.5, ถ้ำ 2, เส้นชีพจรวิญญาณ 3)
CultivationConfig.CultivationSpotTag = "CultivationSpot"
CultivationConfig.SpotMultiplierMin = 1
CultivationConfig.SpotMultiplierMax = 4
-- ดินแดนต้องห้าม (ตรงกลางแผนที่) ตัวคูณ 4
CultivationConfig.ForbiddenLandTag = "ForbiddenLand"
CultivationConfig.ForbiddenLandMultiplier = 4

-- ขยับเร็วเกินนี้ (stud/วินาที) = เลิกนั่งสมาธิ
CultivationConfig.MoveCancelSpeed = 2

-- ปราณที่ใช้ต่อสู้ (Qi): สูงสุด = QiPerIndex × ดัชนีปราณ (มนุษย์ = 0)
CultivationConfig.QiPerIndex = 15
-- นั่งสมาธิฟื้น Qi กี่ส่วนของค่าสูงสุดต่อรอบ EXP [เสนอ]
CultivationConfig.QiRegenFractionPerTick = 0.2

-- ดูดซับหินวิญญาณ 1 ก้อนขณะนั่งสมาธิ: ได้ EXP = ค่านี้ × ตัวคูณรากวิญญาณ [เสนอ]
CultivationConfig.SpiritStoneAbsorbExp = 200
CultivationConfig.AbsorbCooldownSeconds = 5 -- [เสนอ]

-- ทะลวงขั้น: โอกาสพื้นฐาน (%) จากขอบเขต 1..8 ไปขอบเขตถัดไป
CultivationConfig.BreakthroughBaseChance = table.freeze({ 90, 80, 70, 60, 50, 40, 30, 20 })
-- รากวิญญาณเกินระดับ 1 ได้ +5% ต่อระดับ
CultivationConfig.BreakthroughTalentBonusPerTier = 5
-- สถานที่: ตัวคูณ ≥ 3 ได้ +10%, ≥ 1.5 ได้ +5%
CultivationConfig.BreakthroughLocationBonus = table.freeze({
	table.freeze({ MinMultiplier = 3, Bonus = 10 }),
	table.freeze({ MinMultiplier = 1.5, Bonus = 5 }),
})
CultivationConfig.BreakthroughMinChance = 5
CultivationConfig.BreakthroughMaxChance = 100
-- ล้มเหลว: เสีย EXP ของขั้นปัจจุบัน ตามขอบเขต (1–3 = 10%, 4–6 = 20%, 7–8 = 30%)
CultivationConfig.BreakthroughFailLoss = table.freeze({ 0.1, 0.1, 0.1, 0.2, 0.2, 0.2, 0.3, 0.3 })
-- ล้มเหลว: บาดเจ็บกี่วินาที (นั่งสมาธิและทะลวงไม่ได้จนหาย) [เสนอ]
CultivationConfig.BreakthroughFailInjurySeconds = 120

return table.freeze(CultivationConfig)
