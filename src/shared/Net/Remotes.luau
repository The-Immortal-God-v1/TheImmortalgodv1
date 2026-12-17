--!strict
-- ทะเบียน Remote กลางของทั้งทีม
--
-- กติกา:
--   * เพิ่ม Remote ใหม่ที่ไฟล์นี้ที่เดียว ห้ามสร้าง RemoteEvent/RemoteFunction เองที่อื่น
--   * ตั้งชื่อเป็น PascalCase ขึ้นต้นด้วยระบบของตัวเอง เช่น Shop..., Sect..., Combat...
--   * ฝั่ง client ส่งแค่ "ความตั้งใจ" (เช่น ขอซื้อ itemId) ห้ามส่งราคา ดาเมจ หรือรางวัล
--   * เขียนคำอธิบาย: ทิศทาง + payload ให้คนอื่นอ่านเข้าใจ
--   * ถ้าเพิ่มหรือแก้ ให้อัปเดตตาราง Remote ใน docs/DATA_SCHEMA.md ด้วย
--
-- ทิศทาง: S→C = server ส่งหา client, C→S = client ส่งหา server

local Remotes = {}

-- RemoteEvent (ส่งทางเดียว ไม่รอคำตอบ)
Remotes.Events = table.freeze({
	-- [DataService] S→C: (section: SectionKey, value: any, version: number)
	-- ข้อมูลส่วน section ของผู้เล่นคนนี้เปลี่ยน ส่งค่าใหม่ทั้ง section
	DataChanged = "S→C (section, value, version) ข้อมูลส่วนหนึ่งของผู้เล่นเปลี่ยน",
})

-- RemoteFunction (client ถาม server รอคำตอบ) ห้ามใช้ server ถาม client
Remotes.Functions = table.freeze({
	-- [DataService] C→S: () -> Snapshot?
	-- ขอข้อมูลตัวเองทั้งหมดตอนเริ่มเกม คืน nil ถ้ายังโหลดไม่เสร็จ
	GetMyData = "C→S () -> { Sections, Versions }? ขอข้อมูลตัวเองทั้งหมด",

	-- [CurrencyService] C→S: (fromId: CurrencyId, toId: CurrencyId, fromAmount: integer) -> (ok, reason, received)
	-- แลกเงินที่จุดแลกเงิน ต้องยืนใกล้จุดที่ติด tag CurrencyExchangePoint
	CurrencyExchange = "C→S (fromId, toId, fromAmount) -> (ok, reason, received) แลกเงินที่จุดแลกเงิน",

	-- [ShopService] C→S: (shopId, itemId, quantity: integer) -> (ok, reason)
	-- ซื้อของจากร้าน ต้องยืนใกล้จุดที่ติด tag ของร้านนั้น (ShopConfig.Shops[shopId].Tag)
	ShopBuy = "C→S (shopId, itemId, quantity) -> (ok, reason) ซื้อของจากร้านค้า",

	-- [ShopService] C→S: (talentId, fromTier: integer) -> (ok, reason, newTier)
	-- อัปเกรดคุณสมบัติ 1 ขั้นที่ตลาดมืด ต้องยืนใกล้จุดที่ติด tag BlackMarket
	BlackMarketUpgradeTalent = "C→S (talentId, fromTier) -> (ok, reason, newTier) อัปเกรดคุณสมบัติที่ตลาดมืด",
})

return table.freeze(Remotes)
