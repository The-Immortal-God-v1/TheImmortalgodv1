--!strict
-- ระบบชีวิต: ความหิว หิวน้ำ Stamina วิ่งเร็ว และการกิน
-- ที่มา: Setting โลก หัวข้อ 3 (หลอดความหิว ความหิวน้ำ แรง/ความเหนื่อย)
-- ตัวเลข = [PROTOTYPE DEFAULT] ตาม FULL_PROTOTYPE_PROMPT หัวข้อ 7 (ค่าที่ Prompt ไม่ได้ระบุ มีป้าย [เสนอ])

export type Activity = "Idle" | "Walking" | "Running" | "Combat" | "Meditation" | "BodyTraining" | "Work" | "Rest"

local LifeConfig = {}

LifeConfig.MaxNeed = 100 -- Hunger/Thirst สูงสุด

-- ความหิว/หิวน้ำที่ลดต่อนาทีตามสถานะ
LifeConfig.DrainPerMinute = table.freeze({
	Idle = table.freeze({ Hunger = 1, Thirst = 1.5 }),
	Walking = table.freeze({ Hunger = 1.5, Thirst = 2 }),
	Running = table.freeze({ Hunger = 2, Thirst = 3 }),
	Combat = table.freeze({ Hunger = 3, Thirst = 4 }),
	Meditation = table.freeze({ Hunger = 1, Thirst = 1.5 }),
	BodyTraining = table.freeze({ Hunger = 3, Thirst = 4.5 }),
	Work = table.freeze({ Hunger = 2, Thirst = 3 }),
	Rest = table.freeze({ Hunger = 0.5, Thirst = 0.75 }),
})

-- ขอบเขตปราณสูงขึ้น ต้องการอาหารน้อยลง [Realm 0..9] (ตัวคูณของอัตราลด)
LifeConfig.FoodNeedByQiRealm = table.freeze({ [0] = 1, 0.95, 0.9, 0.75, 0.5, 0.35, 0.2, 0.1, 0.05, 0 })

-- หิว/หิวน้ำต่ำกว่านี้: Stamina ฟื้นช้าลง
LifeConfig.LowNeedThreshold = 40
LifeConfig.LowNeedRegenMultiplier = 0.5 -- [เสนอ]
-- หิว/หิวน้ำต่ำกว่านี้: ประสิทธิภาพการฝึกลดลง (= 0 ฝึกไม่ได้)
LifeConfig.TrainingPenaltyThreshold = 20
LifeConfig.TrainingPenaltyMultiplier = 0.5 -- [เสนอ]

-- Stamina: สูงสุด = Base + PerBodyIndex × ดัชนีกายา (ดัชนี = (Realm-1)×9 + Stage, มนุษย์ = 0)
LifeConfig.StaminaBase = 100
LifeConfig.StaminaPerBodyIndex = 3
-- ฟื้นต่อวินาทีตามสถานะ (สถานะที่ไม่อยู่ในตาราง = ไม่ฟื้น)
-- #57: Idle 8 -> 4, Walking 5 -> 2 ให้ฝึก 10–15 ครั้งแล้วต้องพัก (Rest คงเดิม)
LifeConfig.StaminaRegenPerSecond = table.freeze({
	Idle = 4,
	Walking = 2,
	Rest = 20,
	Meditation = 5,
})
-- หลังใช้ Stamina ต้องรอกี่วินาทีจึงเริ่มฟื้น [เสนอ]
LifeConfig.StaminaRegenDelaySeconds = 1

-- วิ่งเร็ว
LifeConfig.WalkSpeed = 16
LifeConfig.SprintSpeed = 24 -- [เสนอ]
LifeConfig.SprintCostPerSecond = 3
LifeConfig.SprintMinStaminaToStart = 5 -- [เสนอ]

-- กิน/ดื่ม: เว้นระยะระหว่างการใช้ไอเทม (วินาที) [เสนอ]
LifeConfig.ConsumeCooldownSeconds = 1

-- ทำงานทุกกี่วินาที / เซฟ Hunger/Thirst ลงข้อมูลผู้เล่นทุกกี่วินาที
LifeConfig.TickSeconds = 1
LifeConfig.CommitEverySeconds = 10

-- ผู้เล่นขยับถือว่าเดิน เมื่อความเร็วแนวราบของตัวละครเกินค่านี้ (stud/วินาที)
-- ใช้ความเร็วจริงแทน Humanoid.MoveDirection เพราะ MoveDirection ไม่ส่งจาก client มาที่ server
LifeConfig.MovingSpeedThreshold = 2

return table.freeze(LifeConfig)
