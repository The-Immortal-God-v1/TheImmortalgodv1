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
})

-- คืนข้อมูลไอเทม หรือ nil ถ้าไม่มี
function ItemConfig.get(itemId: string): ItemDef?
	return (ItemConfig.Items :: any)[itemId]
end

return table.freeze(ItemConfig)
