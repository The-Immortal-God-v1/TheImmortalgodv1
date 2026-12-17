--!strict
-- เก็บสมุนไพร/ขุดแร่, ตกปลา และทำอาหาร (Setting โลก หัวข้อ 3, 7)
-- ตัวเลข = [PROTOTYPE DEFAULT] ตาม FULL_PROTOTYPE_PROMPT หัวข้อ 7, 12 (ค่าที่ Prompt ไม่ได้ระบุ มีป้าย [เสนอ])
--
-- คนที่ 4 วาง Part ในฉากแล้วติด tag ตามตารางนี้ server สร้าง ProximityPrompt ให้เอง
-- จุดหายาก (Rarity ≥ 2) ควรวางในพื้นที่เสี่ยง/ดินแดนต้องห้าม

export type NodeDef = {
	Tag: string,
	ItemId: string,
	Kind: "Herb" | "Ore" | "Wood",
	ActionText: string,
	MinQuantity: number,
	MaxQuantity: number,
	HoldSeconds: number,
	RespawnSeconds: number,
	BodyExp: number, -- Body EXP ต่อครั้ง (ขุดแร่)
}

local function node(def: NodeDef): NodeDef
	return table.freeze(def) :: any
end

local GatheringConfig = {}

-- จุดเก็บ: tag -> ข้อมูล [เสนอ: จำนวน/เวลาเกิดใหม่/เวลากดค้าง]
GatheringConfig.Nodes = table.freeze({
	node({ Tag = "Gather_SpiritGrass", ItemId = "SpiritGrass", Kind = "Herb", ActionText = "เก็บหญ้าวิญญาณ", MinQuantity = 1, MaxQuantity = 3, HoldSeconds = 1.5, RespawnSeconds = 45, BodyExp = 0 }),
	node({ Tag = "Gather_RedGinseng", ItemId = "RedGinseng", Kind = "Herb", ActionText = "ขุดโสมแดง", MinQuantity = 1, MaxQuantity = 2, HoldSeconds = 2, RespawnSeconds = 60, BodyExp = 0 }),
	node({ Tag = "Gather_JadeLotus", ItemId = "JadeLotus", Kind = "Herb", ActionText = "เก็บบัวหยก", MinQuantity = 1, MaxQuantity = 2, HoldSeconds = 2.5, RespawnSeconds = 120, BodyExp = 0 }),
	node({ Tag = "Gather_MoonOrchid", ItemId = "MoonOrchid", Kind = "Herb", ActionText = "เก็บกล้วยไม้จันทรา", MinQuantity = 1, MaxQuantity = 1, HoldSeconds = 3, RespawnSeconds = 300, BodyExp = 0 }),
	node({ Tag = "Gather_BloodLingzhi", ItemId = "BloodLingzhi", Kind = "Herb", ActionText = "เก็บเห็ดหลินจือโลหิต", MinQuantity = 1, MaxQuantity = 1, HoldSeconds = 3, RespawnSeconds = 300, BodyExp = 0 }),
	node({ Tag = "Gather_IronOre", ItemId = "IronOre", Kind = "Ore", ActionText = "ขุดแร่เหล็ก", MinQuantity = 1, MaxQuantity = 3, HoldSeconds = 2.5, RespawnSeconds = 60, BodyExp = 2 }),
	node({ Tag = "Gather_SpiritJade", ItemId = "SpiritJade", Kind = "Ore", ActionText = "ขุดหยกวิญญาณ", MinQuantity = 1, MaxQuantity = 2, HoldSeconds = 3, RespawnSeconds = 150, BodyExp = 2 }),
	node({ Tag = "Gather_StarIron", ItemId = "StarIron", Kind = "Ore", ActionText = "ขุดเหล็กดารา", MinQuantity = 1, MaxQuantity = 1, HoldSeconds = 4, RespawnSeconds = 360, BodyExp = 2 }),
	-- ฟืน = เชื้อเพลิงตีเหล็ก (Issue #28) วางในป่าเขตปลอดภัยได้
	node({ Tag = "Gather_Firewood", ItemId = "Firewood", Kind = "Wood", ActionText = "ตัดฟืน", MinQuantity = 1, MaxQuantity = 3, HoldSeconds = 2, RespawnSeconds = 40, BodyExp = 1 }),
})

-- ต้องยืนห่างจุดเก็บ/บ่อปลา/เตาไม่เกินกี่ stud
GatheringConfig.MaxDistance = 10
-- จุดที่ถูกเก็บแล้วโปร่งใสแค่ไหน (บอกว่ายังไม่เกิดใหม่)
GatheringConfig.DepletedTransparency = 0.7

-- ตกปลา (Part tag Fishing_Spot = บ่อ/ท่าน้ำ)
GatheringConfig.Fishing = table.freeze({
	Tag = "Fishing_Spot",
	-- รอปลากินเบ็ดสุ่มระหว่าง (วินาที) [เสนอ]
	BiteDelayMin = 3,
	BiteDelayMax = 8,
	-- ต้องกดดึงภายในกี่วินาทีหลังปลากิน [เสนอ]
	ReelWindowSeconds = 1.5,
	-- ขยับห่างจุดที่เริ่มตกเกินนี้ = เลิกตก
	MaxMoveDistance = 6,
	-- ผลที่ได้ (สุ่มตามน้ำหนัก)
	Catches = table.freeze({
		table.freeze({ ItemId = "RawFish", Weight = 95 }),
		table.freeze({ ItemId = "SpiritCarp", Weight = 5 }),
	}),
})

-- ทำอาหาร (Part tag Cook_Stove) recipeId -> สูตร
GatheringConfig.CookingStoveTag = "Cook_Stove"
GatheringConfig.CookingRecipes = table.freeze({
	GrilledFish = table.freeze({ Inputs = table.freeze({ RawFish = 1 }), Output = "GrilledFish", Quantity = 1 }),
	GrilledMeat = table.freeze({ Inputs = table.freeze({ RawMeat = 1 }), Output = "GrilledMeat", Quantity = 1 }),
})
-- ลำดับที่ใช้ตอนกด prompt ที่เตา (เลือกสูตรแรกที่มีวัตถุดิบ)
GatheringConfig.CookingOrder = table.freeze({ "GrilledFish", "GrilledMeat" })
GatheringConfig.CookHoldSeconds = 2 -- [เสนอ]

return table.freeze(GatheringConfig)
