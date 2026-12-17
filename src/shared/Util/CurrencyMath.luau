--!strict
-- คำนวณเงินแบบ pure (ไม่แตะ DataStore ไม่ yield) ใช้ได้ทั้ง server และ client
--
-- ฟังก์ชันที่ชื่อขึ้นต้นด้วย apply* จะ "แก้ตาราง balance ที่ส่งเข้ามา" เมื่อสำเร็จเท่านั้น
-- ถ้าไม่สำเร็จ ตารางไม่ถูกแตะเลย จึงใช้ใน mutator ของ DataService:Update ได้ เช่น
--
--   DataService:Update(player, { "Currency", "Inventory" }, function(d)
--       local ok = CurrencyMath.applySpend(d.Currency, { GoldTael = 15 })
--       if not ok then return false end
--       table.insert(d.Inventory.Slots, { ItemId = "Mantou", Quantity = 1 })
--       return true
--   end)

local CurrencyConfig = require(script.Parent.Parent.Config.CurrencyConfig)

export type Reason =
	"Ok"
	| "InvalidCurrency" -- รหัสเงินไม่ถูกต้อง
	| "InvalidAmount" -- จำนวนไม่ใช่จำนวนเต็มบวก / NaN / inf
	| "Insufficient" -- เงินไม่พอ
	| "Overflow" -- ยอดจะเกิน MaxBalance
	| "SameCurrency" -- แลกเป็นเงินชนิดเดียวกัน
	| "NotDivisible" -- แลกแล้วไม่ลงตัว (จะได้เศษ)
	| "TooLarge" -- เกิน MaxExchangeAmount

-- ตารางยอดเงิน (โครงเดียวกับ Profile.Currency)
export type Balance = { [string]: number }
-- ค่าใช้จ่าย เช่น { GoldTael = 15 } หรือ { SpiritStone = 1 }
export type Costs = { [string]: number }

local VALUES = CurrencyConfig.ValueInGoldTael :: { [string]: number }

local CurrencyMath = {}

function CurrencyMath.isCurrencyId(id: any): boolean
	return type(id) == "string" and VALUES[id] ~= nil
end

-- จำนวนเต็ม >= 0 ไม่เกิน MaxBalance
function CurrencyMath.isValidAmount(amount: any): boolean
	return type(amount) == "number"
		and amount == amount
		and amount >= 0
		and amount <= CurrencyConfig.MaxBalance
		and math.floor(amount) == amount
end

local function balanceOf(balance: Balance, id: string): number
	local value = balance[id]
	return if type(value) == "number" then value else 0
end

-- ตรวจรายการค่าใช้จ่าย: รหัสถูกต้อง และจำนวนเป็นจำนวนเต็ม >= 0
local function validateCosts(costs: Costs): Reason
	if type(costs) ~= "table" then
		return "InvalidAmount"
	end
	for id, amount in costs do
		if not CurrencyMath.isCurrencyId(id) then
			return "InvalidCurrency"
		end
		if not CurrencyMath.isValidAmount(amount) then
			return "InvalidAmount"
		end
	end
	return "Ok"
end

-- จ่ายไหวไหม (ไม่แก้ตาราง)
function CurrencyMath.canAfford(balance: Balance, costs: Costs): (boolean, Reason)
	local valid = validateCosts(costs)
	if valid ~= "Ok" then
		return false, valid
	end
	for id, amount in costs do
		if balanceOf(balance, id) < amount then
			return false, "Insufficient"
		end
	end
	return true, "Ok"
end

-- หักเงินหลายชนิดพร้อมกันแบบ all-or-nothing
function CurrencyMath.applySpend(balance: Balance, costs: Costs): (boolean, Reason)
	local ok, reason = CurrencyMath.canAfford(balance, costs)
	if not ok then
		return false, reason
	end
	for id, amount in costs do
		balance[id] = balanceOf(balance, id) - amount
	end
	return true, "Ok"
end

-- เพิ่มเงิน 1 ชนิด (amount ต้องเป็นจำนวนเต็ม >= 1)
function CurrencyMath.applyAdd(balance: Balance, id: string, amount: number): (boolean, Reason)
	if not CurrencyMath.isCurrencyId(id) then
		return false, "InvalidCurrency"
	end
	if not CurrencyMath.isValidAmount(amount) or amount < 1 then
		return false, "InvalidAmount"
	end
	local newValue = balanceOf(balance, id) + amount
	if newValue > CurrencyConfig.MaxBalance then
		return false, "Overflow"
	end
	balance[id] = newValue
	return true, "Ok"
end

-- คำนวณว่าแลก fromAmount ของ fromId จะได้ toId กี่หน่วย (ต้องลงตัวพอดี ไม่มีปัดเศษ)
-- คืน (จำนวนที่ได้, "Ok") หรือ (0, เหตุผล)
function CurrencyMath.quoteExchange(fromId: string, toId: string, fromAmount: number): (number, Reason)
	if not (CurrencyMath.isCurrencyId(fromId) and CurrencyMath.isCurrencyId(toId)) then
		return 0, "InvalidCurrency"
	end
	if fromId == toId then
		return 0, "SameCurrency"
	end
	if not CurrencyMath.isValidAmount(fromAmount) or fromAmount < 1 then
		return 0, "InvalidAmount"
	end
	if fromAmount > CurrencyConfig.MaxExchangeAmount then
		return 0, "TooLarge"
	end

	local totalGold = fromAmount * VALUES[fromId]
	local toValue = VALUES[toId]
	if totalGold % toValue ~= 0 then
		return 0, "NotDivisible"
	end
	return totalGold // toValue, "Ok"
end

-- แลกเงิน: หัก fromAmount ของ fromId แล้วเพิ่ม toId ตามอัตรา (all-or-nothing)
-- คืน (สำเร็จ, เหตุผล, จำนวนที่ได้)
function CurrencyMath.applyExchange(balance: Balance, fromId: string, toId: string, fromAmount: number): (boolean, Reason, number)
	local received, reason = CurrencyMath.quoteExchange(fromId, toId, fromAmount)
	if reason ~= "Ok" then
		return false, reason, 0
	end
	if balanceOf(balance, fromId) < fromAmount then
		return false, "Insufficient", 0
	end
	if balanceOf(balance, toId) + received > CurrencyConfig.MaxBalance then
		return false, "Overflow", 0
	end

	balance[fromId] = balanceOf(balance, fromId) - fromAmount
	balance[toId] = balanceOf(balance, toId) + received
	return true, "Ok", received
end

-- มูลค่ารวมทั้งหมดคิดเป็นตำลึงทอง (ใช้แสดงผล/จัดอันดับ)
function CurrencyMath.totalValueInGoldTael(balance: Balance): number
	local total = 0
	for id, value in VALUES do
		total += balanceOf(balance, id) * value
	end
	return total
end

return table.freeze(CurrencyMath)
