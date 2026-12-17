--!strict
-- งานในเมือง 3 อาชีพ (Setting โลก หัวข้อ 3: เด็กเสิร์ฟ, เลี้ยงม้า, แบกหามส่งของ)
-- ค่าจ้าง = [PROTOTYPE DEFAULT] ตาม FULL_PROTOTYPE_PROMPT หัวข้อ 7 (ค่าอื่นที่ Prompt ไม่ได้ระบุ มีป้าย [เสนอ])
--
-- แต่ละงานคือขั้นตอนเรียงกัน แต่ละขั้นคือ "จุด" ในฉากที่ติด tag (คนที่ 4 วาง) server สร้าง ProximityPrompt ให้เอง
--   Start = ขั้นแรก (รับงาน)
--   Assigned = ระบบสุ่มจุดเป้าหมาย 1 จุดตอนรับงาน ต้องไปจุดนั้นเท่านั้น (เช่น โต๊ะ/ม้า/ปลายทาง)

export type JobKind = "Serve" | "Stable" | "Delivery"

export type JobStep = {
	Tag: string,
	ActionText: string,
	Hint: string, -- ข้อความบอกผู้เล่นว่าต้องทำอะไรต่อ
	Assigned: boolean?,
	HoldSeconds: number?,
}

export type JobDef = {
	Kind: JobKind,
	DisplayName: string,
	Pay: number, -- ตำลึงทองเมื่อทำครบ
	BodyExp: number, -- Body EXP เมื่อทำครบ (ผ่าน BodyService:GrantBodyExp)
	CarryProp: boolean, -- แบกของติดตัวระหว่างทำ
	SpeedMultiplier: number, -- ความเร็วเดินระหว่างทำ
	Steps: { JobStep },
}

local function job(def: JobDef): JobDef
	return table.freeze(def) :: any
end

local JobsConfig = {}

JobsConfig.Jobs = table.freeze({
	Serve = job({
		Kind = "Serve",
		DisplayName = "เด็กเสิร์ฟ",
		Pay = 30,
		BodyExp = 0,
		CarryProp = false,
		SpeedMultiplier = 1,
		Steps = {
			{ Tag = "Job_ServeOrder", ActionText = "รับออเดอร์", Hint = "ไปรับออเดอร์ที่เจ้าของร้าน" },
			{ Tag = "Job_ServeKitchen", ActionText = "รับจาน", Hint = "ไปรับจานอาหารที่ครัว" },
			{ Tag = "Job_ServeTable", ActionText = "เสิร์ฟอาหาร", Hint = "นำอาหารไปเสิร์ฟที่โต๊ะที่ได้รับมอบหมาย", Assigned = true },
		},
	}),
	Stable = job({
		Kind = "Stable",
		DisplayName = "เลี้ยงม้า",
		Pay = 40,
		BodyExp = 0,
		CarryProp = false,
		SpeedMultiplier = 1,
		Steps = {
			{ Tag = "Job_StableFeed", ActionText = "หยิบอาหารม้า", Hint = "ไปหยิบอาหารม้าที่กองฟาง" },
			{ Tag = "Job_StableHorse", ActionText = "ดูแลม้า", Hint = "นำอาหารไปให้ม้าตัวที่ได้รับมอบหมาย", Assigned = true, HoldSeconds = 3 },
		},
	}),
	Delivery = job({
		Kind = "Delivery",
		DisplayName = "แบกหามส่งของ",
		Pay = 75,
		BodyExp = 5,
		CarryProp = true,
		SpeedMultiplier = 0.9, -- [เสนอ]
		Steps = {
			{ Tag = "Job_DeliveryPickup", ActionText = "แบกลังสินค้า", Hint = "ไปแบกลังสินค้าที่โกดัง" },
			{ Tag = "Job_DeliveryDrop", ActionText = "ส่งลังสินค้า", Hint = "แบกลังไปส่งที่ปลายทางที่ได้รับมอบหมาย", Assigned = true },
		},
	}),
})

-- ต้องยืนห่างจุดงานไม่เกินกี่ stud
JobsConfig.StationMaxDistance = 10
-- กันวาร์ป: ระหว่างขั้นต้องใช้เวลาอย่างน้อย ระยะทาง ÷ ความเร็วนี้ (stud/วินาที) [เสนอ]
JobsConfig.MaxTravelSpeed = 32
-- ทำงานไม่เสร็จภายในกี่วินาที = ยกเลิกเอง (ไม่ได้เงิน) [เสนอ]
JobsConfig.TimeoutSeconds = 180

return table.freeze(JobsConfig)
