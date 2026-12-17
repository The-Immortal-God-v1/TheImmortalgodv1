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

	-- [LifeService] C→S: (wantsSprint: boolean) กด/ปล่อยปุ่มวิ่งเร็ว
	LifeSetSprint = "C→S (wantsSprint) กด/ปล่อยปุ่มวิ่งเร็ว",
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

	-- [SectService] ทุกตัวต้องยืนใกล้ NPC สำนัก (tag Sect_<FactionId>)
	-- C→S: (factionId) -> (ok, reason, requirementText?) สมัครเข้าสำนัก (หัก 1 หินวิญญาณเมื่อสำเร็จ)
	SectJoin = "C→S (factionId) -> (ok, reason, requirementText?) สมัครเข้าสำนัก",
	-- C→S: (confirm: boolean) -> (ok, reason) ออกจากสำนัก (ยศ/Contribution หาย)
	SectLeave = "C→S (confirm) -> (ok, reason) ออกจากสำนัก",
	-- C→S: () -> (ok, reason, rank) ขอเลื่อนยศ 1 ขั้น
	SectRequestPromotion = "C→S () -> (ok, reason, rank) ขอเลื่อนยศ",
	-- C→S: () -> (ok, reason, reward | waitSeconds) รับเบี้ยเลี้ยง
	SectClaimStipend = "C→S () -> (ok, reason, reward|waitSeconds) รับเบี้ยเลี้ยง",
	-- C→S: (itemId, quantity) -> (ok, reason, contributionGained) บริจาคไอเทมให้สำนัก
	SectDonate = "C→S (itemId, quantity) -> (ok, reason, gained) บริจาคไอเทมให้สำนัก",

	-- [LifeService] C→S: (itemId) -> (ok, reason) กิน/ดื่ม/กินยา 1 ชิ้นจากกระเป๋า
	LifeConsume = "C→S (itemId) -> (ok, reason) กิน/ดื่ม/กินยา",

	-- [CultivationService] ฝึกปราณ
	-- C→S: (on: boolean) -> (ok, reason) เริ่ม/หยุดนั่งสมาธิ
	CultivationSetMeditating = "C→S (on) -> (ok, reason) เริ่ม/หยุดนั่งสมาธิ",
	-- C→S: () -> (ok, reason, expGained) ดูดซับหินวิญญาณ 1 ก้อนขณะนั่งสมาธิ
	CultivationAbsorbStone = "C→S () -> (ok, reason, exp) ดูดซับหินวิญญาณ",
	-- C→S: () -> { CanAttempt, Reason, Chance, Realm } ข้อมูลก่อนทะลวง
	CultivationGetBreakthroughInfo = "C→S () -> info ข้อมูลการทะลวงขั้น",
	-- C→S: (confirm: boolean) -> (ok, reason, { Success, Chance, LostExp, Realm }?) ทะลวงขั้น
	CultivationBreakthrough = "C→S (confirm) -> (ok, reason, result) ทะลวงขั้น",

	-- [BodyService] ทะลวงขั้นสายกายา (จุดฝึกใช้ ProximityPrompt ไม่ต้องใช้ Remote)
	-- C→S: () -> { CanAttempt, Reason, Chance, Realm }
	BodyGetBreakthroughInfo = "C→S () -> info ข้อมูลการทะลวงขั้นกายา",
	-- C→S: (confirm: boolean) -> (ok, reason, { Success, Chance, LostExp, Realm }?)
	BodyBreakthrough = "C→S (confirm) -> (ok, reason, result) ทะลวงขั้นกายา",

	-- [JobsService] C→S: () -> (ok, reason) ยกเลิกงานในเมือง (ไม่ได้เงิน) จุดงานใช้ ProximityPrompt
	JobCancel = "C→S () -> (ok, reason) ยกเลิกงาน",

	-- [FishingService] C→S: () -> (caught, reason, itemId?) ดึงเบ็ด (ปุ่มบน UI/มือถือ; กด prompt ซ้ำก็ได้)
	FishingReel = "C→S () -> (caught, reason, itemId?) ดึงเบ็ด",

	-- [CookingService] C→S: (recipeId) -> (ok, reason) ทำอาหารสูตรที่เลือก (ต้องยืนใกล้เตา)
	CookingCook = "C→S (recipeId) -> (ok, reason) ทำอาหาร",

	-- [AlchemyService] ปรุงยาที่เตาหลอมโอสถ (มินิเกมคุมไฟ session ฝั่ง server)
	-- C→S: (recipeId) -> (ok, reason) เริ่มปรุงที่เตาที่ใกล้ที่สุด (ล็อกวัตถุดิบทันที)
	AlchemyStart = "C→S (recipeId) -> (ok, reason) เริ่มปรุงยา",
	-- C→S: ("Stoke" | "Cool") -> (ok, reason) เติมไฟ / ลดไฟ
	AlchemyAdjust = "C→S (direction) -> (ok, reason) เติม/ลดไฟ",
	-- C→S: () -> (ok, reason) ยกเลิก (วัตถุดิบหาย)
	AlchemyCancel = "C→S () -> (ok, reason) ยกเลิกการปรุง",
	-- C→S: () -> (ok, reason) รับยาที่ค้างที่เตา (กระเป๋าเต็มตอนปรุงเสร็จ)
	AlchemyClaim = "C→S () -> (ok, reason) รับยาที่ค้าง",
	-- C→S: (itemId) -> (ok, reason, recipeKey?) ใช้ตำรา/แปลนเพื่อเรียนสูตร
	RecipeLearn = "C→S (itemId) -> (ok, reason, recipeKey?) เรียนสูตรจากตำรา/แปลน",

	-- [ForgingService] C→S: (blueprintId) -> (ok, reason) เลือกแปลนที่จะตี (ตีจริงด้วยการกดค้างที่เตา)
	ForgingSelect = "C→S (blueprintId) -> (ok, reason) เลือกแปลนตีเหล็ก",
})

return table.freeze(Remotes)
