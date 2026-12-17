--!strict
-- ล่าสัตว์ — FULL_PROTOTYPE_PROMPT หัวข้อ 12–13 (ค่าที่ Prompt ไม่ได้ระบุ = [เสนอ])
--
-- คนที่ 4 วาง Part เป็น "เขตเกิด" แล้วติด tag ตามชนิด (Hunt_Chicken / Hunt_Rabbit)
--   เขต = กล่องตามขนาด Part (ทำให้โปร่งใส/ไม่ชนได้) ควรสูงพอครอบพื้น (เช่น สูง 20 stud)
--   ใส่ attribute "MaxCount" (number) เพื่อกำหนดจำนวนสูงสุดในเขตนั้นเองได้
-- ได้เนื้อดิบ 2 ทาง:
--   1. จับ: กดค้างที่ตัวสัตว์ (สัตว์หนี ต้องไล่ให้ทัน) — ใช้ได้ตอนนี้ ปิดได้ด้วย AllowCatch
--   2. ฆ่า: ระบบต่อสู้ (คนที่ 3) เรียก HuntingService:DamageCreature → ตายเป็นซาก → กด "เก็บเนื้อ"

export type Species = {
	Tag: string,
	DisplayName: string,
	MaxHealth: number,
	WalkSpeed: number,
	FleeSpeed: number,
	FleeRadius: number, -- ผู้เล่นเข้าใกล้เท่านี้ = หนี
	AllowCatch: boolean,
	CatchHoldSeconds: number,
	MeatMin: number,
	MeatMax: number,
	DefaultMaxCount: number,
	RespawnSeconds: number,
	-- รูปร่างจาก Part พื้นฐาน
	BodySize: Vector3,
	HeadSize: Vector3,
	BodyColor: Color3,
	HeadColor: Color3,
}

local HuntingConfig = {}

HuntingConfig.Species = table.freeze({
	Chicken = table.freeze({
		Tag = "Hunt_Chicken",
		DisplayName = "ไก่ป่า",
		MaxHealth = 20,
		WalkSpeed = 6,
		FleeSpeed = 12, -- ช้ากว่าคนเดิน (16) ไล่ทันได้
		FleeRadius = 14,
		AllowCatch = true,
		CatchHoldSeconds = 1,
		MeatMin = 1,
		MeatMax = 1,
		DefaultMaxCount = 4,
		RespawnSeconds = 30,
		BodySize = Vector3.new(1.4, 1.2, 1.8),
		HeadSize = Vector3.new(0.7, 0.7, 0.7),
		BodyColor = Color3.fromRGB(235, 225, 205),
		HeadColor = Color3.fromRGB(200, 60, 50),
	}),
	Rabbit = table.freeze({
		Tag = "Hunt_Rabbit",
		DisplayName = "กระต่ายป่า",
		MaxHealth = 30,
		WalkSpeed = 7,
		FleeSpeed = 18, -- เร็วกว่าคนเดิน ต้องวิ่งเร็ว (24) หรือไล่ต้อนจนมุม
		FleeRadius = 18,
		AllowCatch = true,
		CatchHoldSeconds = 1.5,
		MeatMin = 1,
		MeatMax = 2,
		DefaultMaxCount = 3,
		RespawnSeconds = 45,
		BodySize = Vector3.new(1.2, 1.1, 1.7),
		HeadSize = Vector3.new(0.8, 1.2, 0.7),
		BodyColor = Color3.fromRGB(150, 120, 90),
		HeadColor = Color3.fromRGB(170, 140, 110),
	}),
})
HuntingConfig.SpeciesOrder = table.freeze({ "Chicken", "Rabbit" })

HuntingConfig.MeatItemId = "RawMeat"
HuntingConfig.MasteryExp = 12 -- Hunting EXP ต่อตัว [เสนอ]
HuntingConfig.MaxTotalCreatures = 40 -- เพดานรวมทั้งเซิร์ฟเวอร์
HuntingConfig.CatchDistance = 7
HuntingConfig.MaxHitDistance = 25 -- ระยะสูงสุดที่ระบบต่อสู้แจ้งดาเมจได้ (กันยิงข้ามแผนที่)
HuntingConfig.MaxDamagePerHit = 500
HuntingConfig.AiTickSeconds = 0.3
HuntingConfig.SpawnCheckSeconds = 2
HuntingConfig.IdleSecondsMin = 2
HuntingConfig.IdleSecondsMax = 5
HuntingConfig.WanderTimeoutSeconds = 6
HuntingConfig.FleeDistance = 12 -- หนีไปไกลเท่านี้ต่อครั้ง
-- ซากหลังถูกฆ่า
HuntingConfig.CarcassSeconds = 60 -- ซากหายหลังเวลานี้
HuntingConfig.CarcassOwnerSeconds = 20 -- ช่วงแรกเก็บได้เฉพาะคนที่ทำดาเมจมากสุด
HuntingConfig.CollectDistance = 8

return table.freeze(HuntingConfig)
