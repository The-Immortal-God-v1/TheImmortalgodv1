--!strict
-- SectService: เข้า/ออกสำนัก, เลื่อนยศ, Contribution, เบี้ยเลี้ยง, พันธมิตรพุทธ–หมิง
--
-- service อื่นใช้:
--   SectService:AddContribution(player, 20, "hunt:spiritwolf:<id>")  -- ให้ Contribution (เฉพาะคนที่มีสำนัก)
--   SectService:GetSect(player)                                     -- ข้อมูลสำนัก (สำเนา)
--   SectService:AreDefensiveAllies("Buddhist", "MingDynasty")       -- ให้ระบบต่อสู้/AI ใช้

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local CurrencyMath = require(Shared.Util.CurrencyMath)
local InventoryMath = require(Shared.Util.InventoryMath)
local ItemConfig = require(Shared.Config.ItemConfig)
local Net = require(Shared.Net)
local SectConfig = require(Shared.Config.SectConfig)
local SectMath = require(Shared.Util.SectMath)

local DataService = require(script.Parent.DataService)
local Proximity = require(script.Parent.Parent.Util.Proximity)

-- เหตุผลที่อาจได้กลับ ดู docs/DATA_SCHEMA.md หัวข้อ 11
export type Result = string

local SectService = {
	Priority = 30, -- หลัง DataService, CurrencyService, ShopService
}

-- รวมผลจาก DataService:Update กับเหตุผลจากกติกา
local function finish(updated: boolean, updateReason: string, ruleReason: string): (boolean, Result)
	if updated then
		return true, "Ok"
	end
	return false, if updateReason == "Aborted" then ruleReason else updateReason
end

function SectService.GetSect(_self: any, player: Player): SectMath.Sect?
	return DataService:Get(player, "Sect")
end

function SectService.AreDefensiveAllies(_self: any, factionA: string, factionB: string): boolean
	return SectMath.areDefensiveAllies(factionA, factionB)
end

-- เข้าสำนัก: ตรวจเกณฑ์ก่อน แล้วจึงหักค่าสมัคร 1 หินวิญญาณ (ไม่ผ่านเกณฑ์ = ไม่เสียเงิน)
-- คืน (สำเร็จ, เหตุผล, ข้อความเกณฑ์ของสำนักเมื่อไม่ผ่าน)
function SectService.Join(_self: any, player: Player, factionId: string): (boolean, Result, string?)
	local def = SectConfig.getFaction(factionId)
	if def == nil then
		return false, "UnknownFaction", nil
	end
	-- อ่าน Talent ก่อน Update โดยไม่มี yield คั่น จึงเป็นค่าเดียวกับตอน commit
	local talent = DataService:Get(player, "Talent")
	if talent == nil then
		return false, "NotLoaded", nil
	end

	local ruleReason: Result = "Ok"
	local now = os.time()
	local updated, updateReason = DataService:Update(player, { "Sect", "Currency" }, function(d)
		local canJoin, reason = SectMath.canJoin(d.Sect, talent, factionId, now)
		if not canJoin then
			ruleReason = reason
			return false
		end
		local paid, payReason = CurrencyMath.applySpend(d.Currency, SectConfig.JoinFee :: any)
		if not paid then
			ruleReason = payReason
			return false
		end
		SectMath.applyJoin(d.Sect, talent, factionId, now)
		return true
	end)

	local ok, reason = finish(updated, updateReason, ruleReason)
	return ok, reason, if reason == "NotEligible" then def.RequirementText else nil
end

-- ออกจากสำนัก: ต้องส่ง confirm = true (UI ต้องเตือนก่อนว่ายศและ Contribution จะหาย)
function SectService.Leave(_self: any, player: Player, confirm: boolean): (boolean, Result)
	if confirm ~= true then
		return false, "NeedConfirm"
	end
	local ruleReason: Result = "Ok"
	local now = os.time()
	local updated, updateReason = DataService:UpdateSection(player, "Sect", function(sect)
		local ok, reason = SectMath.applyLeave(sect, now)
		ruleReason = reason
		return ok
	end)
	return finish(updated, updateReason, ruleReason)
end

-- ขอเลื่อนยศ 1 ขั้น คืน (สำเร็จ, เหตุผล, ยศใหม่หรือยศเป้าหมาย)
function SectService.RequestPromotion(_self: any, player: Player): (boolean, Result, number)
	local talent = DataService:Get(player, "Talent")
	if talent == nil then
		return false, "NotLoaded", 0
	end
	local ruleReason: Result = "Ok"
	local rank = 0
	local updated, updateReason = DataService:UpdateSection(player, "Sect", function(sect)
		local ok, reason, target = SectMath.applyPromote(sect, talent)
		ruleReason = reason
		rank = target
		return ok
	end)
	local ok, reason = finish(updated, updateReason, ruleReason)
	return ok, reason, rank
end

-- ให้ Contribution จากระบบอื่น (ล่ามอนสเตอร์ ปรุงยา ช่วยป้องกัน ฯลฯ)
function SectService.AddContribution(_self: any, player: Player, amount: number, transactionId: string?): (boolean, Result)
	local ruleReason: Result = "Ok"
	local updated, updateReason = DataService:UpdateSection(player, "Sect", function(sect)
		local ok, reason = SectMath.applyContribution(sect, amount)
		ruleReason = reason
		return ok
	end, transactionId)
	return finish(updated, updateReason, ruleReason)
end

-- บริจาคไอเทมให้สำนัก: ลบของออกจากกระเป๋า + เพิ่ม Contribution ในครั้งเดียว
-- คืน (สำเร็จ, เหตุผล, Contribution ที่ได้)
function SectService.Donate(_self: any, player: Player, itemId: string, quantity: number): (boolean, Result, number)
	local value = SectMath.donationValue(itemId)
	if value <= 0 or ItemConfig.get(itemId) == nil then
		return false, "NotAccepted", 0
	end
	if type(quantity) ~= "number" or quantity < 1 or quantity > SectConfig.MaxDonationQuantity or math.floor(quantity) ~= quantity then
		return false, "InvalidQuantity", 0
	end

	local gained = value * quantity
	local ruleReason: Result = "Ok"
	local updated, updateReason = DataService:Update(player, { "Sect", "Inventory" }, function(d)
		if not SectMath.isMember(d.Sect) then
			ruleReason = "NotMember"
			return false
		end
		local removed, removeReason = InventoryMath.applyRemove(d.Inventory, itemId, quantity)
		if not removed then
			ruleReason = removeReason
			return false
		end
		SectMath.applyContribution(d.Sect, gained)
		return true
	end)
	local ok, reason = finish(updated, updateReason, ruleReason)
	return ok, reason, if ok then gained else 0
end

-- รับเบี้ยเลี้ยงตามยศ (เวลานับฝั่ง server, ต้องมี Contribution ใหม่ตั้งแต่รอบก่อน)
-- คืน (สำเร็จ, เหตุผล, เงินที่ได้ หรือ วินาทีที่ต้องรอเมื่อยังไม่ครบเวลา)
function SectService.ClaimStipend(_self: any, player: Player): (boolean, Result, any)
	local ruleReason: Result = "Ok"
	local reward: { [string]: number }? = nil
	local waitSeconds = 0
	local now = os.time()
	local updated, updateReason = DataService:Update(player, { "Sect", "Currency" }, function(d)
		local canClaim, reason, wait = SectMath.canClaimStipend(d.Sect, now)
		if not canClaim then
			ruleReason = reason
			waitSeconds = wait
			return false
		end
		local _, _, stipend = SectMath.applyClaimStipend(d.Sect, now)
		if stipend == nil then
			ruleReason = "NotMember"
			return false
		end
		for currencyId, amount in stipend do
			local added, addReason = CurrencyMath.applyAdd(d.Currency, currencyId, amount)
			if not added then
				ruleReason = addReason
				return false
			end
		end
		reward = stipend
		return true
	end)
	local ok, reason = finish(updated, updateReason, ruleReason)
	if ok then
		return true, "Ok", reward
	end
	return false, reason, if reason == "StipendNotReady" then waitSeconds else nil
end

-- ผู้เล่นยืนใกล้ NPC ของสำนักนี้ไหม
local function nearFaction(player: Player, factionId: string): (boolean, string)
	local def = SectConfig.getFaction(factionId)
	if def == nil then
		return false, "UnknownFaction"
	end
	return Proximity.isNearTagged(player, def.Tag, SectConfig.MaxDistance)
end

-- ผู้เล่นยืนใกล้ NPC ของสำนักตัวเองไหม
local function nearOwnSect(player: Player): (boolean, string)
	local sect = DataService:Get(player, "Sect")
	if sect == nil then
		return false, "NotLoaded"
	end
	if not SectMath.isMember(sect) then
		return false, "NotMember"
	end
	return nearFaction(player, sect.Id)
end

function SectService.Start(self: any)
	local options: Net.HandlerOptions = { RateLimit = SectConfig.RateLimit, RatePer = SectConfig.RatePer }

	-- C→S: (factionId) -> (ok, reason, requirementText?)
	Net.onInvoke("SectJoin", function(player: Player, factionId: any): (boolean, Result, string?)
		if not Net.Validate.oneOf(factionId, SectConfig.Factions :: any) then
			return false, "InvalidRequest", nil
		end
		local near, reason = nearFaction(player, factionId)
		if not near then
			return false, reason, nil
		end
		return SectService.Join(self, player, factionId)
	end, options)

	-- C→S: (confirm: boolean) -> (ok, reason)
	Net.onInvoke("SectLeave", function(player: Player, confirm: any): (boolean, Result)
		if not Net.Validate.boolean(confirm) then
			return false, "InvalidRequest"
		end
		local near, reason = nearOwnSect(player)
		if not near then
			return false, reason
		end
		return SectService.Leave(self, player, confirm)
	end, options)

	-- C→S: () -> (ok, reason, rank)
	Net.onInvoke("SectRequestPromotion", function(player: Player): (boolean, Result, number)
		local near, reason = nearOwnSect(player)
		if not near then
			return false, reason, 0
		end
		return SectService.RequestPromotion(self, player)
	end, options)

	-- C→S: () -> (ok, reason, reward | waitSeconds)
	Net.onInvoke("SectClaimStipend", function(player: Player): (boolean, Result, any)
		local near, reason = nearOwnSect(player)
		if not near then
			return false, reason, nil
		end
		return SectService.ClaimStipend(self, player)
	end, options)

	-- C→S: (itemId, quantity) -> (ok, reason, contributionGained)
	Net.onInvoke("SectDonate", function(player: Player, itemId: any, quantity: any): (boolean, Result, number)
		if not (Net.Validate.id(itemId) and Net.Validate.integer(quantity, 1, SectConfig.MaxDonationQuantity)) then
			return false, "InvalidRequest", 0
		end
		local near, reason = nearOwnSect(player)
		if not near then
			return false, reason, 0
		end
		return SectService.Donate(self, player, itemId, quantity)
	end, options)
end

return SectService
