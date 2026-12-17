--!strict
-- กติกาสำนักแบบ pure (ไม่ yield ไม่แตะ DataStore) ใช้ได้ทั้ง server และ UI ฝั่ง client
-- ฟังก์ชัน apply* แก้ตาราง sect ที่ส่งเข้ามาเฉพาะตอนสำเร็จ

local SectConfig = require(script.Parent.Parent.Config.SectConfig)

export type Reason =
	"Ok"
	| "UnknownFaction"
	| "AlreadyMember" -- อยู่สำนักแล้ว (ต้องออกก่อน)
	| "NotEligible" -- คุณสมบัติไม่ผ่าน (ดู RequirementText)
	| "RejoinCooldown" -- เพิ่งออกจากสำนัก ยังเข้าใหม่ไม่ได้
	| "NotMember" -- ยังไม่มีสำนัก
	| "MaxRank" -- ยศสูงสุดแล้ว
	| "NeedTalent" -- ระดับคุณสมบัติยังไม่ถึงยศถัดไป
	| "NeedContribution" -- Contribution ยังไม่ถึงยศถัดไป
	| "StipendNotReady" -- ยังไม่ครบเวลารับเบี้ยเลี้ยง
	| "NeedActivity" -- ยังไม่มี Contribution ใหม่ตั้งแต่รอบก่อน
	| "InvalidAmount"

export type Talent = { [string]: number }

export type Sect = {
	Id: string,
	Rank: number,
	Contribution: number,
	JoinedAt: number,
	LeftAt: number,
	LastStipendAt: number,
	ContributionSinceStipend: number,
}

local SectMath = {}

function SectMath.isMember(sect: Sect): boolean
	return sect.Id ~= "" and sect.Rank >= 1
end

-- ผ่านเกณฑ์เข้าสำนักไหม (ต้องผ่านอย่างน้อย 1 ทางเลือก แต่ละทางเลือกต้องครบทุกเงื่อนไข)
function SectMath.meetsRequirement(factionId: string, talent: Talent): (boolean, Reason)
	local def = SectConfig.getFaction(factionId)
	if def == nil then
		return false, "UnknownFaction"
	end
	for _, option in def.Requirements do
		local passed = true
		for talentId, minTier in option do
			if (talent[talentId] or 0) < minTier then
				passed = false
				break
			end
		end
		if passed then
			return true, "Ok"
		end
	end
	return false, "NotEligible"
end

-- เหลือเวลาอีกกี่วินาทีจึงเข้าสำนักใหม่ได้ (0 = เข้าได้)
function SectMath.rejoinWaitSeconds(sect: Sect, now: number): number
	if sect.LeftAt <= 0 then
		return 0
	end
	return math.max(0, sect.LeftAt + SectConfig.RejoinCooldownSeconds - now)
end

-- เช็กทุกเงื่อนไขการเข้าสำนัก (ยกเว้นเงินค่าสมัคร)
function SectMath.canJoin(sect: Sect, talent: Talent, factionId: string, now: number): (boolean, Reason)
	if SectConfig.getFaction(factionId) == nil then
		return false, "UnknownFaction"
	end
	if SectMath.isMember(sect) then
		return false, "AlreadyMember"
	end
	if SectMath.rejoinWaitSeconds(sect, now) > 0 then
		return false, "RejoinCooldown"
	end
	return SectMath.meetsRequirement(factionId, talent)
end

-- เข้าสำนัก: ยศ 1 (ศิษย์สายนอก) Contribution เริ่มใหม่
function SectMath.applyJoin(sect: Sect, talent: Talent, factionId: string, now: number): (boolean, Reason)
	local ok, reason = SectMath.canJoin(sect, talent, factionId, now)
	if not ok then
		return false, reason
	end
	sect.Id = factionId
	sect.Rank = 1
	sect.Contribution = 0
	sect.JoinedAt = now
	sect.LastStipendAt = 0
	sect.ContributionSinceStipend = 0
	return true, "Ok"
end

-- ออกจากสำนัก: รีเซ็ตยศและ Contribution (วิชาที่เรียนแล้วอยู่ใน KnownTechniques ไม่ถูกแตะ)
function SectMath.applyLeave(sect: Sect, now: number): (boolean, Reason)
	if not SectMath.isMember(sect) then
		return false, "NotMember"
	end
	sect.Id = ""
	sect.Rank = 0
	sect.Contribution = 0
	sect.LeftAt = now
	sect.LastStipendAt = 0
	sect.ContributionSinceStipend = 0
	return true, "Ok"
end

-- ระดับคุณสมบัติที่ใช้ประเมินยศของสำนักนี้
function SectMath.rankTalentTier(factionId: string, talent: Talent): number
	local def = SectConfig.getFaction(factionId)
	if def == nil then
		return 0
	end
	return talent[def.RankTalent] or 0
end

-- เลื่อนยศถัดไปได้ไหม คืน (ได้ไหม, เหตุผล, ยศเป้าหมาย)
function SectMath.canPromote(sect: Sect, talent: Talent): (boolean, Reason, number)
	if not SectMath.isMember(sect) then
		return false, "NotMember", 0
	end
	local target = sect.Rank + 1
	if target > #SectConfig.RankContribution then
		return false, "MaxRank", sect.Rank
	end
	if SectMath.rankTalentTier(sect.Id, talent) < target then
		return false, "NeedTalent", target
	end
	if sect.Contribution < SectConfig.RankContribution[target] then
		return false, "NeedContribution", target
	end
	return true, "Ok", target
end

function SectMath.applyPromote(sect: Sect, talent: Talent): (boolean, Reason, number)
	local ok, reason, target = SectMath.canPromote(sect, talent)
	if not ok then
		return false, reason, target
	end
	sect.Rank = target
	return true, "Ok", target
end

-- เพิ่ม Contribution (amount จำนวนเต็ม >= 1)
function SectMath.applyContribution(sect: Sect, amount: number): (boolean, Reason)
	if not SectMath.isMember(sect) then
		return false, "NotMember"
	end
	if type(amount) ~= "number" or amount < 1 or amount ~= amount or amount == math.huge or math.floor(amount) ~= amount then
		return false, "InvalidAmount"
	end
	sect.Contribution += amount
	sect.ContributionSinceStipend += amount
	return true, "Ok"
end

-- เบี้ยเลี้ยงของยศนี้ (nil ถ้าไม่มี)
function SectMath.stipendFor(rank: number): { [string]: number }?
	return (SectConfig.Stipend :: any)[rank]
end

-- รับเบี้ยเลี้ยงได้ไหม คืน (ได้ไหม, เหตุผล, ต้องรออีกกี่วินาที)
function SectMath.canClaimStipend(sect: Sect, now: number): (boolean, Reason, number)
	if not SectMath.isMember(sect) then
		return false, "NotMember", 0
	end
	-- นับรอบแรกจากเวลาที่เข้าสำนัก
	local since = if sect.LastStipendAt > 0 then sect.LastStipendAt else sect.JoinedAt
	local wait = since + SectConfig.StipendIntervalSeconds - now
	if wait > 0 then
		return false, "StipendNotReady", wait
	end
	if sect.ContributionSinceStipend < SectConfig.StipendMinContribution then
		return false, "NeedActivity", 0
	end
	return true, "Ok", 0
end

-- ทำเครื่องหมายว่ารับเบี้ยเลี้ยงแล้ว (การเพิ่มเงินทำแยกด้วย CurrencyMath ใน Update เดียวกัน)
function SectMath.applyClaimStipend(sect: Sect, now: number): (boolean, Reason, { [string]: number }?)
	local ok, reason = SectMath.canClaimStipend(sect, now)
	if not ok then
		return false, reason, nil
	end
	sect.LastStipendAt = now
	sect.ContributionSinceStipend = 0
	return true, "Ok", SectMath.stipendFor(sect.Rank)
end

-- Contribution ต่อชิ้นเมื่อบริจาคไอเทมนี้ (0 = สำนักไม่รับ)
function SectMath.donationValue(itemId: string): number
	return (SectConfig.DonationValue :: any)[itemId] or 0
end

-- สองสำนักเป็นพันธมิตรเชิงตั้งรับหรือไม่ (ช่วยป้องกันในเขตตัวเอง ไม่ช่วยรุก)
-- ระบบต่อสู้/AI ใช้ตัดสินว่า NPC ยามของสำนักหนึ่งควรช่วยอีกสำนักตอนถูกโจมตีในเขตตัวเองไหม
function SectMath.areDefensiveAllies(factionA: string, factionB: string): boolean
	if factionA == "" or factionB == "" or factionA == factionB then
		return false
	end
	for _, pair in SectConfig.DefensiveAlliances do
		if (pair[1] == factionA and pair[2] == factionB) or (pair[1] == factionB and pair[2] == factionA) then
			return true
		end
	end
	return false
end

return table.freeze(SectMath)
