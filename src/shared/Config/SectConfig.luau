--!strict
-- ระบบสำนัก 5 ขั้วอำนาจ
-- เกณฑ์เข้าสำนักและค่าสมัคร = ตามเอกสาร Setting โลก หัวข้อ 4 (ห้ามแก้)
-- ยศ/Contribution/เบี้ยเลี้ยง/การออกจากสำนัก = [PROTOTYPE DEFAULT] ตาม FULL_PROTOTYPE_PROMPT หัวข้อ 10 (ทีมตกลงแล้ว)

local RunService = game:GetService("RunService")

export type TalentRequirement = { [string]: number } -- เช่น { SpiritualRoot = 1, Physique = 1 } (ต้องครบทุกตัว)

export type FactionDef = {
	Id: string,
	DisplayName: string,
	-- NPC ที่รับสมัครศิษย์ ไม่ใช่เจ้าสำนัก / ราชา / ผู้นำ (ผู้อาวุโส, ขุนนาง, พระลูกวัด)
	RecruiterName: string,
	Direction: string,
	Tag: string, -- tag ของ NPC สำนักในฉาก (คนที่ 4 ติด)
	-- เข้าได้ถ้าผ่าน "อย่างน้อย 1 ทางเลือก" (แต่ละทางเลือกต้องครบทุกเงื่อนไข)
	Requirements: { TalentRequirement },
	RequirementText: string, -- ข้อความอธิบายเกณฑ์ (แสดงตอนไม่ผ่าน)
	RankTalent: string, -- คุณสมบัติที่ใช้ประเมินยศ
}

local function faction(def: FactionDef): FactionDef
	return table.freeze(def) :: any
end

local SectConfig = {}

-- ค่าสมัครเข้าสำนัก (Setting โลก)
SectConfig.JoinFee = table.freeze({ SpiritStone = 1 })

SectConfig.Factions = table.freeze({
	ImmortalSword = faction({
		Id = "ImmortalSword",
		DisplayName = "สำนักกระบี่อมตะ",
		RecruiterName = "ผู้อาวุโสสำนักกระบี่อมตะ",
		Direction = "เหนือ",
		Tag = "Sect_ImmortalSword",
		Requirements = { { SpiritualRoot = 1 } },
		RequirementText = "ต้องมีรากวิญญาณระดับดินขึ้นไป",
		RankTalent = "SpiritualRoot",
	}),
	DivineMedicine = faction({
		Id = "DivineMedicine",
		DisplayName = "สำนักเทพโอสถ",
		RecruiterName = "ผู้อาวุโสสำนักเทพโอสถ",
		Direction = "ใต้",
		Tag = "Sect_DivineMedicine",
		Requirements = { { SpiritualRoot = 2 }, { SpiritualRoot = 1, Physique = 1 } },
		RequirementText = "ต้องมีรากวิญญาณระดับนภาขึ้นไป หรือรากวิญญาณระดับดิน + ร่างกายระดับเหนือมนุษย์",
		RankTalent = "SpiritualRoot",
	}),
	HeavenlyDemon = faction({
		Id = "HeavenlyDemon",
		DisplayName = "สำนักมารสวรรค์",
		RecruiterName = "ผู้อาวุโสสำนักมารสวรรค์",
		Direction = "ตะวันตก",
		Tag = "Sect_HeavenlyDemon",
		Requirements = { { Bloodline = 1 } },
		RequirementText = "ต้องมีสายเลือดระดับเหนือมนุษย์ขึ้นไป",
		RankTalent = "Bloodline",
	}),
	MingDynasty = faction({
		Id = "MingDynasty",
		DisplayName = "ราชวงศ์หมิง",
		RecruiterName = "ขุนนางราชวงศ์หมิง",
		Direction = "ตะวันออก",
		Tag = "Sect_MingDynasty",
		Requirements = { { Bone = 1 } },
		RequirementText = "ต้องมีกระดูกระดับนักรบขึ้นไป",
		RankTalent = "Bone",
	}),
	Buddhist = faction({
		Id = "Buddhist",
		DisplayName = "สำนักพุทธ",
		RecruiterName = "พระลูกวัดสำนักพุทธ",
		Direction = "ตะวันออกเฉียงเหนือ",
		Tag = "Sect_Buddhist",
		Requirements = { { Physique = 1 } },
		RequirementText = "ต้องมีร่างกายระดับเหนือมนุษย์ขึ้นไป",
		RankTalent = "Physique",
	}),
})

-- Contribution ขั้นต่ำของแต่ละยศ [ยศ 1..4] (ต้องมีระดับคุณสมบัติ RankTalent >= ยศด้วย)
SectConfig.RankContribution = table.freeze({ 0, 100, 500, 2000 })

-- เบี้ยเลี้ยงต่อรอบตามยศ [ยศ 1..4]
SectConfig.Stipend = table.freeze({
	table.freeze({ GoldTael = 500 }),
	table.freeze({ SpiritStone = 1 }),
	table.freeze({ SpiritStone = 3 }),
	table.freeze({ SpiritStone = 5 }),
})
-- รับเบี้ยเลี้ยงได้ทุกกี่วินาที (นับเวลาฝั่ง server)
SectConfig.StipendIntervalSeconds = 3600
-- ต้องได้ Contribution ใหม่อย่างน้อยเท่านี้ตั้งแต่รอบก่อน (กันยืน AFK รับเงิน)
SectConfig.StipendMinContribution = 10

-- เข้าสำนักใหม่ได้หลังออกกี่วินาที (Studio รอสั้นเพื่อทดสอบ)
SectConfig.RejoinCooldownSeconds = if RunService:IsStudio() then 60 else 86400

-- บริจาคไอเทมให้สำนัก: itemId -> Contribution ต่อชิ้น
-- คนที่ 2 เพิ่มสมุนไพร/แร่ที่นี่เมื่อมีไอเทมนั้นใน ItemConfig
SectConfig.DonationValue = table.freeze({
	Rice = 2,
	GrilledFish = 4,
	GrilledMeat = 5,
	BasicHealingPill = 8,
})
SectConfig.MaxDonationQuantity = 99

-- พันธมิตรเชิงตั้งรับ: ช่วยกันป้องกันในเขตของตัวเอง ไม่ช่วยรุกราน (Setting โลก)
SectConfig.DefensiveAlliances = table.freeze({
	table.freeze({ "Buddhist", "MingDynasty" }),
})

-- ต้องยืนห่าง NPC สำนักไม่เกินกี่ stud
SectConfig.MaxDistance = 12
SectConfig.RateLimit = 5
SectConfig.RatePer = 1

function SectConfig.getFaction(factionId: string): FactionDef?
	return (SectConfig.Factions :: any)[factionId]
end

return table.freeze(SectConfig)
