--!strict
-- ระบบฝึกร่างกาย (Body Cultivation)
-- ที่มา: Setting โลก หัวข้อ 5 (จุดฝึก, ตัวคูณกระดูก/ร่างกาย, สถานที่เฉพาะทาง, กล้ามเนื้อล้า, โบนัสกายา)
-- ตัวเลข = [PROTOTYPE DEFAULT] ตาม FULL_PROTOTYPE_PROMPT หัวข้อ 7, 9 (ค่าที่ Prompt ไม่ได้ระบุ มีป้าย [เสนอ])
-- ชื่อขอบเขตกายาอยู่ใน GameIds.BodyRealmNames (หลอมเนื้อ … กายาอมตะ)

export type StationKind = "PunchPost" | "LiftWeights" | "RockPickup" | "RockDrop" | "Waterfall"

export type StationDef = {
	Kind: StationKind,
	Tag: string, -- tag ของ Part จุดฝึกในฉาก (คนที่ 4 วาง) server สร้าง ProximityPrompt ให้เอง
	ActionText: string,
	Exp: number, -- Body EXP ฐานต่อครั้ง (น้ำตก = ต่อรอบ)
	Stamina: number, -- Stamina ที่ใช้ต่อครั้ง (น้ำตก = ต่อวินาที)
	CooldownSeconds: number,
}

local BodyConfig = {}

BodyConfig.Stations = table.freeze({
	PunchPost = table.freeze({
		Kind = "PunchPost",
		Tag = "Body_PunchPost",
		ActionText = "ชกเสาไม้",
		Exp = 1,
		Stamina = 10, -- #57 (เดิม 5)
		CooldownSeconds = 1, -- [เสนอ]
	}),
	LiftWeights = table.freeze({
		Kind = "LiftWeights",
		Tag = "Body_LiftWeights",
		ActionText = "ยกน้ำหนัก",
		Exp = 3,
		Stamina = 20, -- #57 (เดิม 12)
		CooldownSeconds = 2.5, -- [เสนอ]
	}),
	RockPickup = table.freeze({
		Kind = "RockPickup",
		Tag = "Body_RockPickup",
		ActionText = "แบกหิน",
		Exp = 0,
		Stamina = 25, -- #57 (เดิม 15)
		CooldownSeconds = 2,
	}),
	RockDrop = table.freeze({
		Kind = "RockDrop",
		Tag = "Body_RockDrop",
		ActionText = "วางหิน",
		Exp = 5, -- ได้ตอนวางหินถึงจุดหมาย
		Stamina = 0,
		CooldownSeconds = 1,
	}),
	Waterfall = table.freeze({
		Kind = "Waterfall",
		Tag = "Body_Waterfall", -- Part ครอบพื้นที่ใต้น้ำตก
		ActionText = "ฝึกใต้น้ำตก",
		Exp = 12, -- ต่อรอบ
		Stamina = 1, -- ต่อวินาที (ฝึกกายพื้นฐาน) #57 (เดิม 0.3)
		CooldownSeconds = 1,
	}),
})

-- ต้องยืนห่างจุดฝึกไม่เกินกี่ stud
BodyConfig.StationMaxDistance = 10

-- แบกหินวิ่ง: ต้องวางห่างจุดยกอย่างน้อยกี่ stud และภายในกี่วินาที ระหว่างแบกเดินช้าลง [เสนอ]
BodyConfig.RockMinDistance = 20
BodyConfig.RockMaxCarrySeconds = 90
BodyConfig.RockCarrySpeedMultiplier = 0.85

-- น้ำตก: ได้ EXP ทุกกี่วินาที
BodyConfig.WaterfallTickSeconds = 10

-- หลังทำท่าฝึก นับเป็นสถานะ BodyTraining (หิวเร็ว) อีกกี่วินาที [เสนอ]
BodyConfig.TrainingActivityHoldSeconds = 5

-- ตัวคูณสถานที่: Part ที่ติด tag BodyTrainingSpot ใช้ attribute "Multiplier" (เช่น ค่ายทหารหมิง 1.5, ลานวัดพุทธ 1.5)
BodyConfig.TrainingSpotTag = "BodyTrainingSpot"
BodyConfig.SpotMultiplierMin = 1
BodyConfig.SpotMultiplierMax = 4
-- ดินแดนต้องห้าม (แรงกดดันวิญญาณ) ใช้ tag ForbiddenLand เดียวกับฝึกปราณ
BodyConfig.ForbiddenLandTag = "ForbiddenLand"
BodyConfig.ForbiddenLandMultiplier = 4

-- กล้ามเนื้อล้า (Overtraining): ฝืนฝึกตอน Stamina ไม่พอ [เสนอ: ระยะเวลา/ความเร็ว]
BodyConfig.OvertrainingSeconds = 60
BodyConfig.OvertrainingSpeedMultiplier = 0.6
-- ระหว่างพักผ่อน (สถานะ Rest) หายเร็วขึ้นกี่เท่า
BodyConfig.OvertrainingRestRecoveryMultiplier = 4
-- เก็บเวลาหายไว้ใน Counters (เข้าเกมใหม่ไม่หาย)
BodyConfig.OvertrainedCounterKey = "OvertrainedUntil"

-- โบนัสจากขั้นกายา: Max HP = Base + PerBodyIndex × ดัชนีกายา (Max Stamina อยู่ใน LifeConfig)
BodyConfig.MaxHealthBase = 100
BodyConfig.MaxHealthPerBodyIndex = 20

-- Body EXP จากระบบอื่น (แบกของส่ง 5, ขุดแร่ 2 ฯลฯ) ได้สูงสุดกี่ EXP ต่อนาที [เสนอ]
BodyConfig.ExternalExpPerMinuteCap = 60

return table.freeze(BodyConfig)
