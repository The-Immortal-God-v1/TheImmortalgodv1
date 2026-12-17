--!strict
-- ฐานข้อมูลไอเทม (ชุดแรก: ของที่ร้านค้าในเมืองขาย)
-- ทุกค่าเป็น [PROTOTYPE DEFAULT] จาก FULL_PROTOTYPE_PROMPT หัวข้อ 8 ยกเว้นที่ระบุว่ามาจาก Setting โลก
--
-- เพิ่มไอเทมใหม่: เพิ่มแถวใน Items ด้วย Id ที่ไม่ซ้ำ (รูปแบบ [%w_]+ ห้ามเปลี่ยนหลังมีข้อมูลผู้เล่น)
-- Effect เป็นข้อมูลให้ระบบที่ "ใช้" ไอเทมอ่าน (การกิน/ดื่ม/กินยา = งานของคนที่ 2)

export type ItemType = "Food" | "Drink" | "Pill" | "Weapon" | "Armor" | "Material" | "Manual" | "Blueprint"

export type ItemEffect = {
	Hunger: number?, -- เพิ่มค่าความหิว
	Thirst: number?, -- เพิ่มค่าความหิวน้ำ
	HP: number?, -- ฟื้นพลังชีวิต
	-- ผลพิเศษของยา (Issue #28) — ใช้ผ่าน LifeConsume เหมือนเดิม
	QiExp: number?, -- เพิ่ม EXP ปราณ
	BodyExp: number?, -- เพิ่ม Body EXP
	BreakthroughBonus: number?, -- เพิ่มโอกาสทะลวงขั้นปราณ (หน่วย %) ครั้งถัดไป
	BreakthroughBonusSeconds: number?, -- โบนัสทะลวงมีผลกี่วินาที
	ClearOvertraining: boolean?, -- หายกล้ามเนื้อล้า
	ClearInjury: boolean?, -- หายบาดเจ็บ
}

export type ItemDef = {
	Id: string,
	DisplayName: string, -- ชื่อภาษาไทย
	Type: ItemType,
	StackLimit: number, -- จำนวนสูงสุดต่อ 1 ช่อง (1 = ไม่ซ้อน)
	Unique: boolean, -- true = ของชิ้นเดียว มี Uid ของตัวเอง (อาวุธ/ชุดเกราะ)
	SellPrice: number, -- ราคาที่ร้านรับซื้อ (ตำลึงทอง) ยังไม่เปิดขายคืน
	Rarity: number, -- 1 = ธรรมดา
	Effect: ItemEffect?,
	Equip: { Slot: "Weapon" | "Armor", PhysicalAtk: number? }?,
	-- ไอเทมสูตร/แปลน: ใช้แล้วเรียนสูตรนี้ (คีย์ใน LearnedRecipes เช่น "Alchemy:BreakthroughPill")
	Teaches: string?,
}

local function item(def: ItemDef): ItemDef
	return table.freeze(def) :: any
end

local ItemConfig = {}

-- จำนวนช่องในกระเป๋า [PROTOTYPE DEFAULT]
ItemConfig.InventoryCapacity = 30

ItemConfig.Items = table.freeze({
	Water = item({
		Id = "Water",
		DisplayName = "น้ำดื่ม",
		Type = "Drink",
		StackLimit = 20,
		Unique = false,
		SellPrice = 3,
		Rarity = 1,
		Effect = { Thirst = 35 },
	}),
	Mantou = item({
		Id = "Mantou",
		DisplayName = "หมั่นโถว",
		Type = "Food",
		StackLimit = 20,
		Unique = false,
		SellPrice = 5,
		Rarity = 1,
		Effect = { Hunger = 25 },
	}),
	Rice = item({
		Id = "Rice",
		DisplayName = "ข้าวสวย",
		Type = "Food",
		StackLimit = 20,
		Unique = false,
		SellPrice = 8,
		Rarity = 1,
		Effect = { Hunger = 40 },
	}),
	GrilledFish = item({
		Id = "GrilledFish",
		DisplayName = "ปลาย่าง",
		Type = "Food",
		StackLimit = 20,
		Unique = false,
		SellPrice = 15,
		Rarity = 1,
		Effect = { Hunger = 50 },
	}),
	GrilledMeat = item({
		Id = "GrilledMeat",
		DisplayName = "เนื้อย่าง",
		Type = "Food",
		StackLimit = 20,
		Unique = false,
		SellPrice = 18,
		Rarity = 1,
		Effect = { Hunger = 60 },
	}),
	BasicHealingPill = item({
		Id = "BasicHealingPill",
		DisplayName = "โอสถรักษาขั้นต้น",
		Type = "Pill",
		StackLimit = 10,
		Unique = false,
		SellPrice = 30,
		Rarity = 1,
		Effect = { HP = 50 },
	}),
	IronSword = item({
		Id = "IronSword",
		DisplayName = "กระบี่เหล็ก",
		Type = "Weapon",
		StackLimit = 1,
		Unique = true,
		SellPrice = 100,
		Rarity = 1,
		Equip = { Slot = "Weapon", PhysicalAtk = 5 },
	}),

	-- ---------------------------------------------------------------- วัตถุดิบ (Issue #26)
	-- สมุนไพร 5 ชนิด (Rarity 1 = ธรรมดา เก็บได้ในเขตปลอดภัย, 2–3 = หายาก อยู่ในพื้นที่เสี่ยง)
	SpiritGrass = item({
		Id = "SpiritGrass",
		DisplayName = "หญ้าวิญญาณ",
		Type = "Material",
		StackLimit = 50,
		Unique = false,
		SellPrice = 4,
		Rarity = 1,
	}),
	RedGinseng = item({
		Id = "RedGinseng",
		DisplayName = "โสมแดง",
		Type = "Material",
		StackLimit = 50,
		Unique = false,
		SellPrice = 6,
		Rarity = 1,
	}),
	JadeLotus = item({
		Id = "JadeLotus",
		DisplayName = "บัวหยก",
		Type = "Material",
		StackLimit = 30,
		Unique = false,
		SellPrice = 15,
		Rarity = 2,
	}),
	MoonOrchid = item({
		Id = "MoonOrchid",
		DisplayName = "กล้วยไม้จันทรา",
		Type = "Material",
		StackLimit = 20,
		Unique = false,
		SellPrice = 40,
		Rarity = 3,
	}),
	BloodLingzhi = item({
		Id = "BloodLingzhi",
		DisplayName = "เห็ดหลินจือโลหิต",
		Type = "Material",
		StackLimit = 20,
		Unique = false,
		SellPrice = 45,
		Rarity = 3,
	}),
	-- แร่ 3 ชนิด
	IronOre = item({
		Id = "IronOre",
		DisplayName = "แร่เหล็ก",
		Type = "Material",
		StackLimit = 50,
		Unique = false,
		SellPrice = 5,
		Rarity = 1,
	}),
	SpiritJade = item({
		Id = "SpiritJade",
		DisplayName = "หยกวิญญาณ",
		Type = "Material",
		StackLimit = 30,
		Unique = false,
		SellPrice = 20,
		Rarity = 2,
	}),
	StarIron = item({
		Id = "StarIron",
		DisplayName = "เหล็กดารา",
		Type = "Material",
		StackLimit = 20,
		Unique = false,
		SellPrice = 50,
		Rarity = 3,
	}),
	-- อาหารดิบ (ปรุงที่เตาได้ — ดู GatheringConfig.CookingRecipes)
	RawFish = item({
		Id = "RawFish",
		DisplayName = "ปลาดิบ",
		Type = "Material",
		StackLimit = 20,
		Unique = false,
		SellPrice = 20, -- ตาม Prompt (ยังไม่เปิดขายคืนร้าน)
		Rarity = 1,
	}),
	SpiritCarp = item({
		Id = "SpiritCarp",
		DisplayName = "ปลาคาร์ปวิญญาณ",
		Type = "Material",
		StackLimit = 10,
		Unique = false,
		SellPrice = 80,
		Rarity = 2,
	}),
	-- ---------------------------------------------------------------- ยา อาวุธ สูตร (Issue #28) ค่าผลยา = [เสนอ]
	QiGatheringPill = item({
		Id = "QiGatheringPill",
		DisplayName = "โอสถรวมปราณ",
		Type = "Pill",
		StackLimit = 10,
		Unique = false,
		SellPrice = 40,
		Rarity = 1,
		Effect = { QiExp = 150 },
	}),
	BodyRefiningPill = item({
		Id = "BodyRefiningPill",
		DisplayName = "โอสถหลอมกายา",
		Type = "Pill",
		StackLimit = 10,
		Unique = false,
		SellPrice = 40,
		Rarity = 1,
		Effect = { BodyExp = 120 },
	}),
	BreakthroughPill = item({
		Id = "BreakthroughPill",
		DisplayName = "โอสถทะลวงขั้น",
		Type = "Pill",
		StackLimit = 5,
		Unique = false,
		SellPrice = 150,
		Rarity = 2,
		Effect = { BreakthroughBonus = 15, BreakthroughBonusSeconds = 600 },
	}),
	RecoveryPill = item({
		Id = "RecoveryPill",
		DisplayName = "โอสถฟื้นฟู",
		Type = "Pill",
		StackLimit = 10,
		Unique = false,
		SellPrice = 50,
		Rarity = 1,
		Effect = { ClearOvertraining = true, ClearInjury = true },
	}),
	IronSpear = item({
		Id = "IronSpear",
		DisplayName = "ทวนเหล็ก",
		Type = "Weapon",
		StackLimit = 1,
		Unique = true,
		SellPrice = 120,
		Rarity = 1,
		Equip = { Slot = "Weapon", PhysicalAtk = 7 },
	}),
	Firewood = item({
		Id = "Firewood",
		DisplayName = "ฟืน",
		Type = "Material",
		StackLimit = 50,
		Unique = false,
		SellPrice = 2,
		Rarity = 1,
	}),
	Recipe_BreakthroughPill = item({
		Id = "Recipe_BreakthroughPill",
		DisplayName = "ตำราปรุงโอสถทะลวงขั้น",
		Type = "Blueprint",
		StackLimit = 1,
		Unique = false,
		SellPrice = 100,
		Rarity = 2,
		Teaches = "Alchemy:BreakthroughPill",
	}),
	Blueprint_IronSpear = item({
		Id = "Blueprint_IronSpear",
		DisplayName = "แปลนทวนเหล็ก",
		Type = "Blueprint",
		StackLimit = 1,
		Unique = false,
		SellPrice = 100,
		Rarity = 2,
		Teaches = "Forge:IronSpear",
	}),
	RawMeat = item({
		Id = "RawMeat",
		DisplayName = "เนื้อดิบ",
		Type = "Material",
		StackLimit = 20,
		Unique = false,
		SellPrice = 15,
		Rarity = 1,
	}),
})

-- คืนข้อมูลไอเทม หรือ nil ถ้าไม่มี
function ItemConfig.get(itemId: string): ItemDef?
	return (ItemConfig.Items :: any)[itemId]
end

return table.freeze(ItemConfig)
