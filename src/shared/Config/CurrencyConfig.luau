--!strict
-- ค่าตั้งระบบเงิน 3 ระดับ
-- อัตราแลกมาจากเอกสาร Setting โลก หัวข้อ 3 ห้ามแก้:
--   1 หินวิญญาณ (SpiritStone) = 1,000 ตำลึงทอง (GoldTael)
--   1 หินวิญญาณระดับสูง (HighSpiritStone) = 100 หินวิญญาณ = 100,000 ตำลึงทอง

local CurrencyConfig = {
	-- มูลค่าของเงิน 1 หน่วย คิดเป็นตำลึงทอง
	ValueInGoldTael = table.freeze({
		GoldTael = 1,
		SpiritStone = 1000,
		HighSpiritStone = 100000,
	}),

	-- เรียงจากน้อยไปมาก (ใช้แสดงผล)
	Order = table.freeze({ "GoldTael", "SpiritStone", "HighSpiritStone" }),

	-- [PROTOTYPE DEFAULT] ยอดสูงสุดต่อชนิด กันตัวเลขล้น (ต่ำกว่า 2^53 มาก)
	MaxBalance = 1e12,

	-- [PROTOTYPE DEFAULT] แลกได้สูงสุดกี่หน่วยของเงินต้นทางต่อครั้ง
	MaxExchangeAmount = 1000000,

	-- จุดแลกเงิน: ติด tag นี้ที่ BasePart หรือ Model ใน Workspace (คนที่ 4 วางในฉาก)
	ExchangePointTag = "CurrencyExchangePoint",

	-- [PROTOTYPE DEFAULT] ต้องยืนห่างจากจุดแลกเงินไม่เกินกี่ stud
	ExchangeMaxDistance = 12,

	-- [PROTOTYPE DEFAULT] rate limit ของ Remote CurrencyExchange
	ExchangeRateLimit = 5,
	ExchangeRatePer = 1,
}

return table.freeze(CurrencyConfig)
