--!strict
-- ปรุงยา — FULL_PROTOTYPE_PROMPT หัวข้อ 12 (ค่าที่ Prompt ไม่ได้ระบุ = [เสนอ])
--
-- คนที่ 4 วาง Part ติด tag Alchemy_Furnace (เตาหลอมโอสถ) server สร้าง ProximityPrompt ให้เอง
-- มินิเกมคุมไฟ (session ฝั่ง server):
--   * ไฟเริ่มที่ HeatStart แล้วลดลงเอง (CoolingPerSecond) และแกว่งสุ่ม (DriftPerSecond)
--   * "เติมไฟ" (กด prompt ที่เตา หรือ Remote AlchemyAdjust "Stoke") = +StokeAmount
--   * "ลดไฟ" (Remote AlchemyAdjust "Cool") = -CoolAmount
--   * ต้องคุมไฟให้อยู่ในช่วงของสูตรรวมกันอย่างน้อย RequiredInRangeSeconds ภายใน DurationSeconds
--   * ไฟถึง BurnHeat = ยาไหม้ทันที (ล้มเหลว)
-- วัตถุดิบถูกล็อก (เอาออกจากกระเป๋า) ตอนเริ่ม และใช้ไปตอนจบ ไม่ว่าสำเร็จหรือล้มเหลว
-- ยกเลิกเอง / เดินออกจากเตา / ตาย / ออกจากเกม = ล้มเหลว วัตถุดิบหาย (ไม่คืน)

export type Recipe = {
	Inputs: { [string]: number },
	Output: string,
	Quantity: number,
	Starter: boolean, -- true = รู้ตั้งแต่เริ่ม, false = ต้องเรียนจากตำรา (LearnedRecipes "Alchemy:<id>")
	HeatMin: number,
	HeatMax: number,
}

local function recipe(def: Recipe): Recipe
	return table.freeze(def) :: any
end

local AlchemyConfig = {}

AlchemyConfig.FurnaceTag = "Alchemy_Furnace"
AlchemyConfig.MaxDistance = 10

-- recipeId -> สูตร (ลำดับที่ prompt ที่เตาเลือกให้ = AlchemyConfig.Order)
AlchemyConfig.Recipes = table.freeze({
	BasicHealingPill = recipe({
		Inputs = table.freeze({ SpiritGrass = 2, RedGinseng = 1 }) :: any,
		Output = "BasicHealingPill",
		Quantity = 1,
		Starter = true,
		HeatMin = 40,
		HeatMax = 65,
	}),
	QiGatheringPill = recipe({
		Inputs = table.freeze({ SpiritGrass = 3, JadeLotus = 1 }) :: any,
		Output = "QiGatheringPill",
		Quantity = 1,
		Starter = true,
		HeatMin = 45,
		HeatMax = 65,
	}),
	BodyRefiningPill = recipe({
		Inputs = table.freeze({ RedGinseng = 3, IronOre = 1 }) :: any,
		Output = "BodyRefiningPill",
		Quantity = 1,
		Starter = true,
		HeatMin = 50,
		HeatMax = 70,
	}),
	RecoveryPill = recipe({
		Inputs = table.freeze({ SpiritGrass = 2, RedGinseng = 2 }) :: any,
		Output = "RecoveryPill",
		Quantity = 1,
		Starter = true,
		HeatMin = 40,
		HeatMax = 60,
	}),
	BreakthroughPill = recipe({
		Inputs = table.freeze({ JadeLotus = 2, MoonOrchid = 1, BloodLingzhi = 1 }) :: any,
		Output = "BreakthroughPill",
		Quantity = 1,
		Starter = false, -- ตำรา Recipe_BreakthroughPill (หีบสมบัติ)
		HeatMin = 55,
		HeatMax = 70,
	}),
})
AlchemyConfig.Order = table.freeze({ "BasicHealingPill", "QiGatheringPill", "BodyRefiningPill", "RecoveryPill", "BreakthroughPill" })

-- มินิเกมคุมไฟ [เสนอ]
AlchemyConfig.DurationSeconds = 12
AlchemyConfig.TickSeconds = 0.25
AlchemyConfig.RequiredInRangeSeconds = 6
AlchemyConfig.HeatStart = 30
AlchemyConfig.CoolingPerSecond = 4
AlchemyConfig.DriftPerSecond = 6 -- แกว่งสุ่ม ±ค่านี้ต่อวินาที
AlchemyConfig.StokeAmount = 10
AlchemyConfig.CoolAmount = 10
AlchemyConfig.AdjustCooldownSeconds = 0.2
AlchemyConfig.BurnHeat = 100
-- ยืนห่างเตาเกินนี้ระหว่างปรุง = ล้มเหลว
AlchemyConfig.MaxMoveDistance = 12

-- Passive สำนักเทพโอสถ (ALCHEMIST_SPIRIT) — ต้องเป็นศิษย์สำนัก [เสนอ]
AlchemyConfig.FactionPassive = table.freeze({
	FactionId = "DivineMedicine",
	RequiredSecondsMultiplier = 0.8, -- ใช้เวลาคุมไฟน้อยลง
	ExtraYieldChance = 0.25, -- โอกาสได้ยาเพิ่ม 1 เม็ด
	PillStrengthMultiplier = 1.2, -- ยาเพิ่ม EXP แรงขึ้น
	ContributionPerSuccess = 5, -- Contribution สำนักต่อการปรุงสำเร็จ
})

return table.freeze(AlchemyConfig)
