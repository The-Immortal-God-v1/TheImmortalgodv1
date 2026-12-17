--!strict
-- กติกา Karma และการเสียของเมื่อตายแบบ pure (ไม่ yield ไม่แตะ DataStore)

local ItemConfig = require(script.Parent.Parent.Config.ItemConfig)
local KarmaConfig = require(script.Parent.Parent.Config.KarmaConfig)

export type Karma = { Value: number, Bounty: number }

-- ประเภทการฆ่า
--   Duel = ดวลที่ยินยอม (ไม่มีผล)
--   Justice = ฆ่าคนชื่อแดง (คนฆ่าได้ Karma, ค่าหัวผู้ตายถูกล้าง)
--   SelfDefense = ผู้ตายลงมือก่อน (ไม่มีผล)
--   Murder = ฆ่าคนบริสุทธิ์ (คนฆ่าเสีย Karma + ได้ค่าหัว)
export type KillKind = "Duel" | "Justice" | "SelfDefense" | "Murder"

export type KillContext = {
	IsDuel: boolean,
	VictimRedName: boolean,
	VictimWasAggressor: boolean, -- ผู้ตายเป็นฝ่ายลงมือก่อน
	RecentlyRewarded: boolean, -- คนฆ่าเพิ่งได้ Karma จากการฆ่าคนนี้ไป (กันฟาร์ม)
}

export type KillOutcome = {
	Kind: KillKind,
	KillerKarma: number, -- Karma ที่คนฆ่าได้/เสีย
	KillerBounty: number, -- ค่าหัวที่คนฆ่าได้เพิ่ม
	ClearVictimBounty: boolean,
}

export type LossEntry = { ItemId: string, Quantity: number }

local KarmaMath = {}

function KarmaMath.isRedName(karmaValue: number): boolean
	return karmaValue < KarmaConfig.RedNameThreshold
end

function KarmaMath.clampKarma(value: number): number
	return math.clamp(value, KarmaConfig.MinKarma, KarmaConfig.MaxKarma)
end

-- ผลของการฆ่าผู้เล่น (ไม่ yield)
function KarmaMath.killOutcome(context: KillContext): KillOutcome
	if context.IsDuel then
		return { Kind = "Duel", KillerKarma = 0, KillerBounty = 0, ClearVictimBounty = false }
	end
	if context.VictimRedName then
		return {
			Kind = "Justice",
			KillerKarma = if context.RecentlyRewarded then 0 else KarmaConfig.JusticeKarma,
			KillerBounty = 0,
			ClearVictimBounty = true,
		}
	end
	if context.VictimWasAggressor then
		return { Kind = "SelfDefense", KillerKarma = 0, KillerBounty = 0, ClearVictimBounty = false }
	end
	return { Kind = "Murder", KillerKarma = KarmaConfig.MurderKarma, KillerBounty = KarmaConfig.MurderBounty, ClearVictimBounty = false }
end

-- ใช้ผลการฆ่ากับ Karma ของคนฆ่า (แก้ตารางที่ส่งเข้ามา)
function KarmaMath.applyKillerOutcome(killerKarma: Karma, outcome: KillOutcome)
	killerKarma.Value = KarmaMath.clampKarma(killerKarma.Value + outcome.KillerKarma)
	killerKarma.Bounty = math.max(0, killerKarma.Bounty + outcome.KillerBounty)
end

-- สัดส่วนของที่จะเสียเมื่อตาย
function KarmaMath.deathLossFraction(karma: Karma): number
	if karma.Bounty >= KarmaConfig.HighBountyThreshold then
		return KarmaConfig.DeathLoss.HighBounty
	end
	if KarmaMath.isRedName(karma.Value) then
		return KarmaConfig.DeathLoss.RedName
	end
	return KarmaConfig.DeathLoss.Normal
end

-- คำนวณของที่เสีย: เฉพาะไอเทมที่ซ้อนได้ (ไม่มี Uid = ไม่ใช่ของชิ้นเดียวหรือของที่ใส่อยู่)
-- เสีย floor(จำนวนรวมของไอเทมนั้น × fraction) ชิ้น เรียงตาม ItemId เพื่อให้ผลแน่นอน
function KarmaMath.computeDeathLoss(slots: { { ItemId: string, Quantity: number, Uid: string? } }, fraction: number): { LossEntry }
	local totals: { [string]: number } = {}
	for _, slot in slots do
		local def = ItemConfig.get(slot.ItemId)
		if slot.Uid == nil and def ~= nil and not def.Unique then
			totals[slot.ItemId] = (totals[slot.ItemId] or 0) + slot.Quantity
		end
	end

	local losses: { LossEntry } = {}
	for itemId, total in totals do
		local lost = math.floor(total * fraction)
		if lost > 0 then
			table.insert(losses, { ItemId = itemId, Quantity = lost })
		end
	end
	table.sort(losses, function(a: LossEntry, b: LossEntry): boolean
		return a.ItemId < b.ItemId
	end)
	return losses
end

return table.freeze(KarmaMath)
