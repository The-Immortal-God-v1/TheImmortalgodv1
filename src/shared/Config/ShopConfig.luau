--!strict
-- ร้านค้าและตลาดมืด
-- ราคาร้านค้าในเมือง = [PROTOTYPE DEFAULT] จาก FULL_PROTOTYPE_PROMPT หัวข้อ 8
-- ราคาตลาดมืด = ตามที่ทีมตกลง (ใช้ราคา Prompt แทน "หินวิญญาณระดับสูงทุกขั้น" ของ Setting โลก)

export type Price = { [string]: number } -- เช่น { GoldTael = 15 }

export type ShopDef = {
	Id: string,
	DisplayName: string,
	Tag: string, -- tag ของจุดร้านค้าในฉาก (คนที่ 4 ติดที่ NPC/ร้าน)
	Items: { [string]: Price }, -- itemId -> ราคาต่อ 1 ชิ้น
}

local ShopConfig = {}

-- ซื้อได้สูงสุดกี่ชิ้นต่อครั้ง
ShopConfig.MaxQuantityPerPurchase = 99

-- ต้องยืนห่างจุดร้านค้า/ตลาดมืดไม่เกินกี่ stud
ShopConfig.MaxDistance = 12

-- rate limit ของ Remote ร้านค้า
ShopConfig.RateLimit = 5
ShopConfig.RatePer = 1

ShopConfig.Shops = table.freeze({
	TownGeneral = table.freeze({
		Id = "TownGeneral",
		DisplayName = "ร้านค้าในเมือง",
		Tag = "Shop_TownGeneral",
		Items = table.freeze({
			Water = { GoldTael = 10 },
			Mantou = { GoldTael = 15 },
			Rice = { GoldTael = 25 },
			GrilledFish = { GoldTael = 40 },
			GrilledMeat = { GoldTael = 50 },
			BasicHealingPill = { GoldTael = 80 },
			IronSword = { GoldTael = 300 },
		}),
	}),
})

-- ตลาดมืด: อัปเกรดคุณสมบัติ 4 สายทีละขั้น
ShopConfig.BlackMarket = table.freeze({
	DisplayName = "ตลาดมืด",
	Tag = "BlackMarket",
	-- TalentUpgradeCost[ระดับเป้าหมาย] = ราคา
	TalentUpgradeCost = table.freeze({
		[1] = table.freeze({ SpiritStone = 2 }),
		[2] = table.freeze({ SpiritStone = 10 }),
		[3] = table.freeze({ HighSpiritStone = 1 }),
		[4] = table.freeze({ HighSpiritStone = 10 }),
	}),
})

function ShopConfig.getShop(shopId: string): ShopDef?
	return (ShopConfig.Shops :: any)[shopId]
end

return table.freeze(ShopConfig)
