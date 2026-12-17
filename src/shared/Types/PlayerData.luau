--!strict
-- ชนิดข้อมูลผู้เล่นที่เซฟลง DataStore (สัญญากลางของทีม)
-- รายละเอียดแต่ละ field: docs/DATA_SCHEMA.md

export type CurrencyId = "GoldTael" | "SpiritStone" | "HighSpiritStone"
export type TalentId = "SpiritualRoot" | "Bone" | "Physique" | "Bloodline"

export type Identity = {
	DisplayName: string, -- ชื่อตัวละคร (ต้องผ่าน TextService filter ก่อนแสดงให้คนอื่นเห็น)
	Age: number,
	Origin: string,
	Title: string,
}

-- ระดับคุณสมบัติ 0–4 (0 = ไม่มี)
export type Talent = {
	SpiritualRoot: number,
	Bone: number,
	Physique: number,
	Bloodline: number,
}

-- Realm 0 = มนุษย์ธรรมดา, Realm >= 1 มี Stage 1–9
export type CultivationTrack = {
	Realm: number,
	Stage: number,
	EXP: number,
}

export type Life = {
	Hunger: number, -- 0–100
	Thirst: number, -- 0–100
	InjuryUntil: number, -- os.time() ที่อาการบาดเจ็บหาย (0 = ไม่บาดเจ็บ)
}

export type Currency = {
	GoldTael: number,
	SpiritStone: number,
	HighSpiritStone: number,
}

export type Sect = {
	Id: string, -- GameIds.Faction ("" = ไม่มีสำนัก)
	Rank: number, -- 0 = ไม่มี, 1–4 = ศิษย์สายนอก..ศิษย์สืบทอด
	Contribution: number,
	JoinedAt: number, -- os.time()
	LeftAt: number, -- os.time() ที่ออกจากสำนักล่าสุด
	LastStipendAt: number, -- os.time() ที่รับเบี้ยเลี้ยงล่าสุด (0 = ยังไม่เคย)
	ContributionSinceStipend: number, -- Contribution ที่ได้ตั้งแต่รับเบี้ยเลี้ยงรอบก่อน
}

export type InventorySlot = {
	ItemId: string,
	Quantity: number,
	Uid: string?, -- มีเฉพาะของชิ้นเดียว เช่น อาวุธ
	Quality: number?,
	Durability: number?,
}

export type Inventory = {
	Slots: { InventorySlot },
	NextUid: number, -- ตัวนับสำหรับสร้าง Uid ของชิ้นใหม่
}

export type Equipment = {
	Weapon: string, -- Uid ของไอเทม ("" = ไม่ได้ใส่)
	Armor: string,
}

export type MasteryEntry = {
	Level: number,
	EXP: number,
}

export type Karma = {
	Value: number, -- บวก = ดี, ลบ = ชั่ว
	Bounty: number, -- ค่าหัว
}

export type Profile = {
	SchemaVersion: number,
	CharacterCreated: boolean,
	CreatedAt: number,
	Identity: Identity,
	Talent: Talent,
	QiCultivation: CultivationTrack,
	BodyCultivation: CultivationTrack,
	Life: Life,
	Currency: Currency,
	Sect: Sect,
	Inventory: Inventory,
	Equipment: Equipment,
	KnownTechniques: { [string]: boolean },
	SkillLoadout: { string }, -- ยาว GameIds.SkillSlotCount ช่อง, "" = ช่องว่าง
	Mastery: { [string]: MasteryEntry },
	LearnedRecipes: { [string]: boolean },
	Karma: Karma,
	Titles: { [string]: boolean },
	Counters: { [string]: number },
	ProcessedTransactions: { [string]: number }, -- ภายใน DataService เท่านั้น ห้ามแก้ตรง
}

-- ส่วนของ Profile ที่ service อื่นแก้ผ่าน DataService:Update ได้ และถูกส่งให้ client เจ้าของ
export type SectionKey =
	"CharacterCreated"
	| "Identity"
	| "Talent"
	| "QiCultivation"
	| "BodyCultivation"
	| "Life"
	| "Currency"
	| "Sect"
	| "Inventory"
	| "Equipment"
	| "KnownTechniques"
	| "SkillLoadout"
	| "Mastery"
	| "LearnedRecipes"
	| "Karma"
	| "Titles"
	| "Counters"

local PlayerData = {}

-- รายชื่อ SectionKey ทั้งหมด (ใช้ตรวจชื่อ section ตอน runtime)
PlayerData.Sections = table.freeze({
	"CharacterCreated",
	"Identity",
	"Talent",
	"QiCultivation",
	"BodyCultivation",
	"Life",
	"Currency",
	"Sect",
	"Inventory",
	"Equipment",
	"KnownTechniques",
	"SkillLoadout",
	"Mastery",
	"LearnedRecipes",
	"Karma",
	"Titles",
	"Counters",
})

local sectionSet: { [string]: boolean } = {}
for _, key in PlayerData.Sections do
	sectionSet[key] = true
end
PlayerData.SectionSet = table.freeze(sectionSet)

return table.freeze(PlayerData)
