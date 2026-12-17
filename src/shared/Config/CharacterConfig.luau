--!strict
-- การสร้างตัวละคร: สุ่มคุณสมบัติตั้งต้น (ทีมตกลงแล้ว Issue #20)
--   * สุ่มครั้งเดียวตอนเข้าเกมครั้งแรก สุ่มใหม่ไม่ได้ ไม่มีการเติมเงินเพื่อสุ่ม
--   * ทั้ง 4 สายสุ่มแยกกัน ไม่มีการันตี (~13% ไม่มีคุณสมบัติเลย ต้องซื้อที่ตลาดมืด)
--   * อมตะ (ระดับ 4) อยู่ในเรทแต่ยากมาก

local CharacterConfig = {}

-- น้ำหนักการสุ่มต่อ 1 สาย (รวม 1000 = 100%)
CharacterConfig.StartingTalentWeights = table.freeze({
	table.freeze({ Tier = 0, Weight = 600 }), -- 60%
	table.freeze({ Tier = 1, Weight = 300 }), -- 30%
	table.freeze({ Tier = 2, Weight = 79 }), -- 7.9%
	table.freeze({ Tier = 3, Weight = 20 }), -- 2%
	table.freeze({ Tier = 4, Weight = 1 }), -- 0.1% (อมตะ)
})

return table.freeze(CharacterConfig)
