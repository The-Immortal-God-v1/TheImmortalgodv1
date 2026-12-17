--!strict
-- รหัสคงที่ (stable IDs) ที่ทั้งทีมใช้ร่วมกัน + ชื่อภาษาไทยสำหรับแสดงผล
-- ห้ามเปลี่ยนค่า Id หลังมีข้อมูลผู้เล่นแล้ว เพราะ Id ถูกเซฟลง DataStore
-- ที่มา: เอกสาร "Setting โลก" หัวข้อ 2–4

local GameIds = {}

-- เงิน 3 ระดับ (อัตราแลก: 1 SpiritStone = 1,000 GoldTael, 1 HighSpiritStone = 100 SpiritStone)
GameIds.Currency = table.freeze({
	GoldTael = "GoldTael",
	SpiritStone = "SpiritStone",
	HighSpiritStone = "HighSpiritStone",
})

GameIds.CurrencyNames = table.freeze({
	GoldTael = "ตำลึงทอง",
	SpiritStone = "หินวิญญาณ",
	HighSpiritStone = "หินวิญญาณระดับสูง",
})

-- คุณสมบัติ 4 สาย เก็บเป็นระดับ 0–4 (0 = ไม่มี)
GameIds.Talent = table.freeze({
	SpiritualRoot = "SpiritualRoot",
	Bone = "Bone",
	Physique = "Physique",
	Bloodline = "Bloodline",
})

GameIds.TalentOrder = table.freeze({ "SpiritualRoot", "Bone", "Physique", "Bloodline" })

GameIds.TalentNames = table.freeze({
	SpiritualRoot = "รากวิญญาณ",
	Bone = "กระดูก",
	Physique = "ร่างกาย",
	Bloodline = "สายเลือด",
})

-- ชื่อระดับคุณสมบัติ [ระดับ 1..4]
GameIds.TalentTierNames = table.freeze({
	SpiritualRoot = table.freeze({ "ดิน", "นภา", "สวรรค์", "อมตะ" }),
	Bone = table.freeze({ "นักรบ", "มหานักรบ", "เซียน", "อมตะ" }),
	Physique = table.freeze({ "เหนือมนุษย์", "จักรพรรดิ", "เซียน", "อมตะ" }),
	Bloodline = table.freeze({ "เหนือมนุษย์", "จักรพรรดิ", "เซียน", "อมตะ" }),
})

GameIds.MaxTalentTier = 4

-- 5 ขั้วอำนาจ (สำนัก) ค่า "" = ยังไม่มีสำนัก
GameIds.Faction = table.freeze({
	None = "",
	ImmortalSword = "ImmortalSword", -- ทิศเหนือ
	DivineMedicine = "DivineMedicine", -- ทิศใต้
	HeavenlyDemon = "HeavenlyDemon", -- ทิศตะวันตก
	MingDynasty = "MingDynasty", -- ทิศตะวันออก
	Buddhist = "Buddhist", -- ทิศตะวันออกเฉียงเหนือ
})

GameIds.FactionNames = table.freeze({
	ImmortalSword = "สำนักกระบี่อมตะ",
	DivineMedicine = "สำนักเทพโอสถ",
	HeavenlyDemon = "สำนักมารสวรรค์",
	MingDynasty = "ราชวงศ์หมิง",
	Buddhist = "สำนักพุทธ",
})

-- ยศศิษย์ [1..4] (0 = ไม่มีสำนัก)
GameIds.SectRankNames = table.freeze({ "ศิษย์สายนอก", "ศิษย์สายใน", "ศิษย์หลัก", "ศิษย์สืบทอด" })
GameIds.MaxSectRank = 4

-- จำนวนช่องสกิลที่ติดตั้งได้
GameIds.SkillSlotCount = 4

-- ขอบเขตการฝึกตน (ทีมตกลงแล้ว Issue #16)
-- Realm 0 = มนุษย์ธรรมดา, Realm 1–9 มีขั้นย่อย (Stage) 1–9 ทะลวงขั้นใหญ่ที่ขั้น 9
-- สายกายาเรียงตาม Setting โลก แทรก 4 ขั้นตาม Prompt / สายปราณขั้นสุดท้าย = เทพอมตะ (ตามชื่อเกม)
GameIds.MaxRealm = 9
GameIds.StagesPerRealm = 9
GameIds.MortalRealmName = "มนุษย์ธรรมดา"

-- ชื่อขอบเขตสายปราณ [Realm 1..9]
GameIds.QiRealmNames = table.freeze({
	"ก่อปราณ",
	"รวมปราณ",
	"สร้างรากฐาน",
	"แก่นทองคำ",
	"วิญญาณแรกกำเนิด",
	"แปรเทพ",
	"หลอมสุญญตา",
	"มหายาน",
	"เทพอมตะ",
})

-- ชื่อขอบเขตสายกายา [Realm 1..9]
GameIds.BodyRealmNames = table.freeze({
	"หลอมเนื้อ",
	"หลอมกระดูก",
	"หลอมโลหิต",
	"กายาเหล็ก",
	"กายาหยก",
	"กายาทองคำ",
	"กายาจักรพรรดิ",
	"กายาเทวะ",
	"กายาอมตะ",
})

-- ชื่อขอบเขต: track = "Qi" หรือ "Body", realm 0..9 (นอกช่วงคืน "?")
function GameIds.realmName(track: "Qi" | "Body", realm: number): string
	if realm == 0 then
		return GameIds.MortalRealmName
	end
	local names: { string } = if track == "Qi" then GameIds.QiRealmNames else GameIds.BodyRealmNames
	return names[realm] or "?"
end

-- ข้อความแสดงขั้น เช่น "รวมปราณ ขั้น 3" หรือ "มนุษย์ธรรมดา"
function GameIds.realmLabel(track: "Qi" | "Body", realm: number, stage: number): string
	if realm == 0 then
		return GameIds.MortalRealmName
	end
	return ("%s ขั้น %d"):format(GameIds.realmName(track, realm), stage)
end

return table.freeze(GameIds)
