--!strict
-- ท่าของระบบคนที่ 2 (Issue #45) — R15 สร้างด้วย AI ของ Roblox Studio อัปโหลดในกลุ่มเจ้าของเกม
-- ไม่รวมท่ากระบี่ / ต่อสู้ / นั่งสมาธิ (Issue #8)
-- เปลี่ยนท่า: ใส่ Animation ID ใหม่ที่นี่ (ต้องเป็นของกลุ่มเจ้าของเกม) ใส่ "" = ไม่เล่นท่านั้น

export type ClipId =
	"Punch"
	| "LiftWeights"
	| "Carry"
	| "Waterfall"
	| "Rest"
	| "Gather"
	| "Mine"
	| "Chop"
	| "Fishing"
	| "Cook"
	| "Alchemy"
	| "Forge"

export type ClipDef = {
	AnimationId: string,
	Looped: boolean,
	-- ท่าครั้งเดียว (กด E ไม่ต้องค้าง): เล่นนานเท่านี้แล้วหยุด (วินาทีจริง)
	OneShotSeconds: number?,
	Speed: number?,
	-- ท่าครั้งเดียว: เริ่มเล่นที่วินาทีนี้ของคลิป (ข้ามช่วงยืนเฉยต้นคลิป) (#53)
	StartSeconds: number?,
	-- ท่าตอนกด E: ขยับไปยืนห่างจุดเท่านี้ (นับจากกลาง Part) ให้หมัด/เครื่องมือถึงจุดพอดี; nil = แค่หันหน้า (#53)
	StandDistance: number?,
}

local function clip(def: ClipDef): ClipDef
	return table.freeze(def) :: any
end

local ActivityAnimationConfig = {}

ActivityAnimationConfig.Clips = table.freeze({
	-- ชกเสา (#53): ท่าการ์ดหมัด + ชกต่อเนื่องช่วง 0.8–2.4 วิของคลิป -> เริ่ม 0.7 วิ เร็ว 1.2 เท่า เล่น 1.5 วิจริง
	-- หมัดยื่นไปข้างหน้า 2.1–3.6 stud แนวกลางตัว -> ยืนห่างกลางเสา 3 stud หันหน้าเข้าเสา
	Punch = clip({
		AnimationId = "rbxassetid://81246627925747",
		Looped = false,
		OneShotSeconds = 1.5,
		Speed = 1.2,
		StartSeconds = 0.7,
		StandDistance = 3,
	}),
	LiftWeights = clip({ AnimationId = "rbxassetid://140421957449599", Looped = true }), -- ยกน้ำหนัก
	Carry = clip({ AnimationId = "rbxassetid://130766039703598", Looped = true }), -- แบกหิน / แบกลัง แบบยืนกับที่ (#49: ท่าเดิมเดินไปข้างหน้าเอง)
	Waterfall = clip({ AnimationId = "rbxassetid://111491539012570", Looped = true }), -- ยืนใต้น้ำตก
	Rest = clip({ AnimationId = "rbxassetid://102247687929328", Looped = true }), -- นอนพัก
	Gather = clip({ AnimationId = "rbxassetid://115417595081486", Looped = true }), -- เก็บสมุนไพร / จับสัตว์
	Mine = clip({ AnimationId = "rbxassetid://85288965561467", Looped = true }), -- ขุดแร่
	Chop = clip({ AnimationId = "rbxassetid://81933490350943", Looped = true }), -- ตัดฟืน
	Fishing = clip({ AnimationId = "rbxassetid://135918090717570", Looped = true }), -- ตกปลา
	Cook = clip({ AnimationId = "rbxassetid://129161069593261", Looped = true }), -- ทำอาหาร
	Alchemy = clip({ AnimationId = "rbxassetid://75940976597314", Looped = false, OneShotSeconds = 2.5 }), -- ปรุงยา / เติมไฟ
	Forge = clip({ AnimationId = "rbxassetid://130935966666343", Looped = true }), -- ตีเหล็ก
} :: { [ClipId]: ClipDef })

-- ท่าค้างตามสถานะ (attribute บน Player) เรียงตามความสำคัญ อันแรกที่เข้าเงื่อนไขได้เล่น
ActivityAnimationConfig.StateOrder = table.freeze({ "Rest", "Carry", "Waterfall", "Fishing" } :: { ClipId })

-- ProximityPrompt (ชื่อที่ server สร้าง) -> ท่า; nil = ดูจาก tag ของจุด
ActivityAnimationConfig.PromptClips = table.freeze({
	CookPrompt = "Cook",
	ForgePrompt = "Forge",
	AlchemyPrompt = "Alchemy",
	CatchPrompt = "Gather",
} :: { [string]: ClipId })

-- tag ของจุดฝึกกาย -> ท่า (จุดยก/วางหิน และน้ำตกใช้ท่าค้างตามสถานะแทน)
ActivityAnimationConfig.BodyTagClips = table.freeze({
	Body_PunchPost = "Punch",
	Body_LiftWeights = "LiftWeights",
	-- ยกหินใช้ท่าเดียวกับยกน้ำหนัก + ก้อนหินในมือ (LiftPropController) (#59)
	Body_RockPickup = "LiftWeights",
} :: { [string]: ClipId })

-- ชนิดจุดเก็บ (GatheringConfig.Nodes[].Kind) -> ท่า
ActivityAnimationConfig.GatherKindClips = table.freeze({
	Herb = "Gather",
	Ore = "Mine",
	Wood = "Chop",
} :: { [string]: ClipId })

ActivityAnimationConfig.FadeSeconds = 0.2
-- เดินเร็วเกินนี้ (stud/วิ) ระหว่างท่าตอนกด E = หยุดท่า
ActivityAnimationConfig.MoveCancelSpeed = 3

return table.freeze(ActivityAnimationConfig)
