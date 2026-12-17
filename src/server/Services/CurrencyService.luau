--!strict
-- CurrencyService: เงิน 3 ระดับ (ตำลึงทอง / หินวิญญาณ / หินวิญญาณระดับสูง) และจุดแลกเงิน
--
-- service อื่นใช้:
--   CurrencyService:Get(player)                              -- ยอดเงิน (สำเนา)
--   CurrencyService:CanAfford(player, { GoldTael = 15 })
--   CurrencyService:Add(player, "GoldTael", 30, "job:serve:<id>")   -- transactionId กันให้ซ้ำ
--   CurrencyService:Spend(player, { SpiritStone = 1 }, "sect:join:<id>")
-- ถ้าต้องหักเงินพร้อมเปลี่ยนข้อมูลส่วนอื่นในครั้งเดียว (เช่น ซื้อของ) ให้ใช้
-- CurrencyMath.applySpend ใน DataService:Update แทน (ดู shared/Util/CurrencyMath.luau)

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local CurrencyConfig = require(Shared.Config.CurrencyConfig)
local CurrencyMath = require(Shared.Util.CurrencyMath)
local Net = require(Shared.Net)

local DataService = require(script.Parent.DataService)

-- เหตุผลที่อาจได้กลับ: จาก CurrencyMath หรือจาก DataService (NotLoaded, Closed, Duplicate ...)
-- หรือจากการแลกเงิน (InvalidRequest, TooFar, NoCharacter)
export type Result = string

local CurrencyService = {
	Priority = 10, -- หลัง DataService
}

-- รวมผลจาก DataService:Update กับเหตุผลจาก CurrencyMath
local function finish(updated: boolean, updateReason: string, mathReason: string): (boolean, Result)
	if updated then
		return true, "Ok"
	end
	if updateReason == "Aborted" then
		return false, mathReason
	end
	return false, updateReason
end

-- ยอดเงินปัจจุบัน (สำเนา) คืน nil ถ้ายังโหลดข้อมูลไม่เสร็จ
function CurrencyService.Get(_self: any, player: Player): CurrencyMath.Balance?
	return DataService:Get(player, "Currency")
end

function CurrencyService.CanAfford(_self: any, player: Player, costs: CurrencyMath.Costs): boolean
	local balance = DataService:Get(player, "Currency")
	if balance == nil then
		return false
	end
	return (CurrencyMath.canAfford(balance, costs))
end

-- เพิ่มเงิน 1 ชนิด amount ต้องเป็นจำนวนเต็ม >= 1
function CurrencyService.Add(_self: any, player: Player, currencyId: string, amount: number, transactionId: string?): (boolean, Result)
	local mathReason = "Ok"
	local updated, updateReason = DataService:UpdateSection(player, "Currency", function(currency)
		local ok, reason = CurrencyMath.applyAdd(currency, currencyId, amount)
		mathReason = reason
		return ok
	end, transactionId)
	return finish(updated, updateReason, mathReason)
end

-- หักเงิน (หลายชนิดได้) แบบ all-or-nothing เงินไม่พอจะไม่ถูกหักเลย
function CurrencyService.Spend(_self: any, player: Player, costs: CurrencyMath.Costs, transactionId: string?): (boolean, Result)
	local mathReason = "Ok"
	local updated, updateReason = DataService:UpdateSection(player, "Currency", function(currency)
		local ok, reason = CurrencyMath.applySpend(currency, costs)
		mathReason = reason
		return ok
	end, transactionId)
	return finish(updated, updateReason, mathReason)
end

-- แลกเงินตามอัตราตายตัว (ไม่ตรวจระยะ: ใช้จาก server เท่านั้น ส่วน client ต้องผ่าน Remote ที่ตรวจระยะ)
-- คืน (สำเร็จ, เหตุผล, จำนวนที่ได้)
function CurrencyService.Exchange(_self: any, player: Player, fromId: string, toId: string, fromAmount: number): (boolean, Result, number)
	local mathReason = "Ok"
	local received = 0
	local updated, updateReason = DataService:UpdateSection(player, "Currency", function(currency)
		local ok, reason, amount = CurrencyMath.applyExchange(currency, fromId, toId, fromAmount)
		mathReason = reason
		received = amount
		return ok
	end)
	local ok, reason = finish(updated, updateReason, mathReason)
	return ok, reason, if ok then received else 0
end

-- ผู้เล่นยืนใกล้จุดแลกเงิน (BasePart/Model ที่ติด tag CurrencyExchangePoint ใน Workspace) หรือไม่
function CurrencyService.IsNearExchangePoint(_self: any, player: Player): (boolean, Result)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return false, "NoCharacter"
	end

	local position = root.Position
	for _, point in CollectionService:GetTagged(CurrencyConfig.ExchangePointTag) do
		if point:IsDescendantOf(workspace) then
			local pointPosition: Vector3? = nil
			if point:IsA("BasePart") then
				pointPosition = point.Position
			elseif point:IsA("Model") then
				pointPosition = point:GetPivot().Position
			end
			if pointPosition and (pointPosition - position).Magnitude <= CurrencyConfig.ExchangeMaxDistance then
				return true, "Ok"
			end
		end
	end
	return false, "TooFar"
end

function CurrencyService.Start(self: any)
	-- client ขอแลกเงิน: ส่งแค่ความตั้งใจ (fromId, toId, fromAmount) server คำนวณเองทั้งหมด
	Net.onInvoke("CurrencyExchange", function(player: Player, fromId: any, toId: any, fromAmount: any): (boolean, Result, number)
		if not (CurrencyMath.isCurrencyId(fromId) and CurrencyMath.isCurrencyId(toId)) then
			return false, "InvalidRequest", 0
		end
		if not Net.Validate.integer(fromAmount, 1, CurrencyConfig.MaxExchangeAmount) then
			return false, "InvalidRequest", 0
		end

		local near, reason = CurrencyService.IsNearExchangePoint(self, player)
		if not near then
			return false, reason, 0
		end
		return CurrencyService.Exchange(self, player, fromId, toId, fromAmount)
	end, { RateLimit = CurrencyConfig.ExchangeRateLimit, RatePer = CurrencyConfig.ExchangeRatePer })
end

return CurrencyService
