--!strict
-- หีบสมบัติ 3 ระดับ — FULL_PROTOTYPE_PROMPT หัวข้อ 12–13 (ค่าที่ Prompt ไม่ได้ระบุ = [เสนอ])
--
-- คนที่ 4 วาง Part ในฉากแล้วติด tag Treasure_Common / Treasure_Rare / Treasure_Ancient
--   ใส่ attribute "ChestId" (ข้อความไม่ซ้ำ [%w_]) ให้ทุกหีบ — ใช้เก็บคูลดาวน์ของผู้เล่น
--   (ไม่ใส่ = ใช้ชื่อ Part แทน ซึ่งชนกันได้ถ้าชื่อซ้ำ)
--   หีบหายากควรวางในพื้นที่เสี่ยง, หีบโบราณต้องอยู่ในเขต ForbiddenLand ไม่งั้นเปิดไม่ได้
--
-- นโยบายการเปิด: แต่ละคนเปิดหีบเดียวกันได้ของตัวเอง แล้วรอคูลดาวน์ต่อคน (เก็บใน Counters ไม่หายเมื่อออกจากเกม)
-- กระเป๋าใส่ของได้ไม่ครบ = ไม่เปิด ไม่เสียคูลดาวน์ (ของไม่หาย)

export type LootEntry = {
	Kind: "Item" | "Currency",
	Id: string, -- itemId หรือ currencyId
	Min: number,
	Max: number,
	Weight: number,
}

export type Tier = {
	Tag: string,
	Name: string,
	HoldSeconds: number,
	CooldownSeconds: number,
	Rolls: number, -- สุ่มของกี่ครั้ง (ไม่ซ้ำรายการในหีบเดียวกัน)
	RequiredZoneTag: string?, -- ต้องอยู่ในเขตนี้ถึงเปิดได้
	Loot: { LootEntry },
}

local function entry(kind: "Item" | "Currency", id: string, min: number, max: number, weight: number): LootEntry
	return table.freeze({ Kind = kind, Id = id, Min = min, Max = max, Weight = weight }) :: any
end

local TreasureConfig = {}

TreasureConfig.MaxDistance = 10
TreasureConfig.CounterPrefix = "Chest_" -- Counters["Chest_<ChestId>"] = os.time() ที่เปิดล่าสุด

-- ลำดับ tier ตามความหายาก
TreasureConfig.TierOrder = table.freeze({ "Common", "Rare", "Ancient" })

TreasureConfig.Tiers = table.freeze({
	Common = table.freeze({
		Tag = "Treasure_Common",
		Name = "หีบธรรมดา",
		HoldSeconds = 1,
		CooldownSeconds = 5 * 60,
		Rolls = 2,
		RequiredZoneTag = nil,
		Loot = table.freeze({
			entry("Item", "SpiritGrass", 2, 4, 30),
			entry("Item", "RedGinseng", 1, 3, 25),
			entry("Item", "IronOre", 1, 3, 25),
			entry("Item", "Firewood", 2, 4, 20),
			entry("Currency", "GoldTael", 20, 60, 30),
			entry("Item", "BasicHealingPill", 1, 1, 10),
		}),
	}),
	Rare = table.freeze({
		Tag = "Treasure_Rare",
		Name = "หีบหายาก",
		HoldSeconds = 2,
		CooldownSeconds = 15 * 60,
		Rolls = 2,
		RequiredZoneTag = nil,
		Loot = table.freeze({
			entry("Item", "JadeLotus", 1, 2, 25),
			entry("Item", "SpiritJade", 1, 2, 20),
			entry("Item", "QiGatheringPill", 1, 1, 15),
			entry("Item", "BodyRefiningPill", 1, 1, 15),
			entry("Currency", "GoldTael", 100, 250, 25),
			entry("Item", "Blueprint_IronSpear", 1, 1, 6), -- แปลนที่ 2 มาจากหีบหายาก (Prompt หัวข้อ 12)
			entry("Item", "Recipe_BreakthroughPill", 1, 1, 4),
		}),
	}),
	Ancient = table.freeze({
		Tag = "Treasure_Ancient",
		Name = "หีบโบราณ",
		HoldSeconds = 4,
		CooldownSeconds = 60 * 60,
		Rolls = 3,
		RequiredZoneTag = "ForbiddenLand", -- เดียวกับ CultivationConfig.ForbiddenLandTag
		Loot = table.freeze({
			entry("Item", "MoonOrchid", 1, 2, 20),
			entry("Item", "BloodLingzhi", 1, 2, 20),
			entry("Item", "StarIron", 1, 2, 20),
			entry("Item", "BreakthroughPill", 1, 1, 10),
			entry("Currency", "SpiritStone", 1, 2, 15),
			entry("Item", "Recipe_BreakthroughPill", 1, 1, 8),
			entry("Item", "Blueprint_IronSpear", 1, 1, 7),
		}),
	}),
})

return table.freeze(TreasureConfig)
