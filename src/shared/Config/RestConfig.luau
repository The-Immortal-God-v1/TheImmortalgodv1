--!strict
-- เตียงพักโรงเตี๊ยม และสิ่งที่เกิดขึ้นหลังตาย
-- ราคาเตียง = [PROTOTYPE DEFAULT] ตาม FULL_PROTOTYPE_PROMPT หัวข้อ 8 (InnRest 30) ค่าอื่นมีป้าย [เสนอ]

local RestConfig = {}

-- เตียงพัก: Part ที่ติด tag นี้ (คนที่ 4 วางในโรงเตี๊ยม) server สร้าง ProximityPrompt ให้เอง
RestConfig.InnBedTag = "Inn_Bed"
RestConfig.InnPrice = table.freeze({ GoldTael = 30 })
-- นอนพักกี่วินาที (สถานะ Rest: Stamina ฟื้น 20/วิ, Overtraining หายเร็ว 4 เท่า) [เสนอ]
RestConfig.InnRestSeconds = 15
-- ขยับห่างจุดที่เริ่มนอนเกินนี้ = เลิกพัก (ไม่คืนเงิน) [เสนอ]
RestConfig.InnMaxMoveDistance = 4
RestConfig.InnMaxDistance = 8

-- หลังตาย: เกิดใหม่ที่ SpawnLocation ที่ติด tag นี้ (หมู่บ้าน)
RestConfig.VillageSpawnTag = "VillageSpawn"
-- หลังตาย: บาดเจ็บกี่วินาที (ไม่ใช่ดวลที่ยินยอม) [เสนอ]
RestConfig.DeathInjurySeconds = 90
-- ระหว่างบาดเจ็บ (ทั้งหลังตายและทะลวงขั้นล้มเหลว) เดินช้าลง [เสนอ]
RestConfig.InjurySpeedMultiplier = 0.8

return table.freeze(RestConfig)
