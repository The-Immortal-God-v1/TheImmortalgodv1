--!strict
-- ระบบ Karma ชื่อแดง (PK) และการเสียของเมื่อตาย
-- ที่มา: Setting โลก หัวข้อ 7 (Karma กำหนดค่าหัว ชื่อแดง ผลต่อการเข้าเมืองฝ่ายธรรมะ และของตกเมื่อตาย)
-- ตัวเลขทั้งหมด = [PROTOTYPE DEFAULT] ตาม FULL_PROTOTYPE_PROMPT หัวข้อ 13 (ทีมตกลงแล้ว)

local KarmaConfig = {}

-- Karma ต่ำกว่าค่านี้ = ชื่อแดง
KarmaConfig.RedNameThreshold = -30

-- ขอบเขต Karma
KarmaConfig.MinKarma = -1000
KarmaConfig.MaxKarma = 1000

-- ฆ่าผู้เล่นบริสุทธิ์ (ไม่ใช่ดวล ไม่ใช่ป้องกันตัว ไม่ใช่ชื่อแดง)
KarmaConfig.MurderKarma = -10
KarmaConfig.MurderBounty = 100 -- ค่าหัวเพิ่ม (หน่วยเทียบตำลึงทอง ใช้ประเมินความอันตราย)

-- ฆ่าคนชื่อแดง (ผดุงคุณธรรม) ได้ Karma เพิ่ม และค่าหัวของคนชื่อแดงถูกล้าง
KarmaConfig.JusticeKarma = 5
-- ฆ่าคนชื่อแดงคนเดิมซ้ำภายในกี่วินาทีจะไม่ได้ Karma อีก (กันฟาร์ม)
KarmaConfig.JusticeRepeatCooldownSeconds = 600

-- การโจมตีที่ถือว่าเป็น "เรื่องเดียวกัน" (ใช้หาว่าใครลงมือก่อน = ป้องกันตัว)
KarmaConfig.AggressionWindowSeconds = 60
-- ตายภายในกี่วินาทีหลังโดนผู้เล่นตี จึงนับว่าผู้เล่นคนนั้นเป็นคนฆ่า
KarmaConfig.KillCreditSeconds = 15

-- ค่าหัวตั้งแต่เท่านี้ขึ้นไป = ค่าหัวสูง (เสียของมากที่สุด)
KarmaConfig.HighBountyThreshold = 500

-- สัดส่วนของที่เสียเมื่อตาย (เฉพาะของที่ซ้อนได้และไม่ได้ใส่) ปัดลง
KarmaConfig.DeathLoss = table.freeze({
	Normal = 0.05,
	RedName = 0.15,
	HighBounty = 0.25,
})

-- เขตในฉาก (คนที่ 4 วาง Part ครอบพื้นที่แล้วติด tag)
KarmaConfig.SafeZoneTag = "SafeZone" -- ผู้เล่นตีผู้เล่นไม่ได้
KarmaConfig.RighteousTownTag = "RighteousTown" -- เมืองฝ่ายธรรมะ: ทหารยามไล่ล่าคนชื่อแดง

-- ตรวจว่าคนชื่อแดงเข้า/ออกเมืองฝ่ายธรรมะทุกกี่วินาที
KarmaConfig.TownCheckIntervalSeconds = 1

-- ถุงของตกเมื่อตาย
KarmaConfig.LootBag = table.freeze({
	LifetimeSeconds = 120, -- หายไปเมื่อครบเวลา
	KillerPrioritySeconds = 30, -- ช่วงแรกคนฆ่าเก็บได้คนเดียว (ตายจาก PvP)
	MaxDistance = 10, -- ต้องยืนห่างถุงไม่เกินกี่ stud
	FolderName = "LootBags",
})

return table.freeze(KarmaConfig)
