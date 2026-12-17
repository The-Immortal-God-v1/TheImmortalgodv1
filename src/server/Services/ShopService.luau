--!strict
-- ShopService: ร้านค้าในเมือง (ซื้ออย่างเดียว) และตลาดมืด (อัปเกรดคุณสมบัติทีละขั้น)
--
-- ทุกการซื้อทำใน DataService:Update ครั้งเดียว: หักเงิน + เพิ่มของ/คุณสมบัติ พร้อมกัน
-- ถ้าอย่างใดอย่างหนึ่งไม่ผ่าน (เงินไม่พอ กระเป๋าเต็ม ฯลฯ) จะไม่มีอะไรถูกแก้เลย

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local CurrencyMath = require(Shared.Util.CurrencyMath)
local GameIds = require(Shared.Config.GameIds)
local InventoryMath = require(Shared.Util.InventoryMath)
local ItemConfig = require(Shared.Config.ItemConfig)
local Net = require(Shared.Net)
local ShopConfig = require(Shared.Config.ShopConfig)

local DataService = require(script.Parent.DataService)
local Proximity = require(script.Parent.Parent.Util.Proximity)

-- เหตุผลที่อาจได้กลับ ดู docs/DATA_SCHEMA.md หัวข้อ 10
export type Result = string

local ShopService = {
	Priority = 20, -- หลัง DataService และ CurrencyService
}

local function multiplyPrice(price: ShopConfig.Price, quantity: number): CurrencyMath.Costs
	local total: CurrencyMath.Costs = {}
	for currencyId, amount in price do
		total[currencyId] = amount * quantity
	end
	return total
end

-- ซื้อของจากร้าน (ไม่ตรวจระยะ: client ต้องผ่าน Remote ShopBuy ที่ตรวจระยะ)
function ShopService.Buy(_self: any, player: Player, shopId: string, itemId: string, quantity: number): (boolean, Result)
	local shop = ShopConfig.getShop(shopId)
	if shop == nil then
		return false, "UnknownShop"
	end
	local price = shop.Items[itemId]
	if price == nil or ItemConfig.get(itemId) == nil then
		return false, "NotSoldHere"
	end
	if
		type(quantity) ~= "number"
		or quantity < 1
		or quantity > ShopConfig.MaxQuantityPerPurchase
		or math.floor(quantity) ~= quantity
	then
		return false, "InvalidQuantity"
	end

	local cost = multiplyPrice(price, quantity)
	local failReason: Result = "Ok"
	local updated, updateReason = DataService:Update(player, { "Currency", "Inventory" }, function(d)
		-- เช็กกระเป๋าก่อนหักเงิน: กระเป๋าเต็มต้องไม่เสียเงิน
		local canAdd, addReason = InventoryMath.canAdd(d.Inventory, itemId, quantity)
		if not canAdd then
			failReason = addReason
			return false
		end
		local paid, payReason = CurrencyMath.applySpend(d.Currency, cost)
		if not paid then
			failReason = payReason
			return false
		end
		InventoryMath.applyAdd(d.Inventory, itemId, quantity)
		return true
	end)

	if updated then
		return true, "Ok"
	end
	return false, if updateReason == "Aborted" then failReason else updateReason
end

-- ราคาอัปเกรดคุณสมบัติจากระดับปัจจุบัน (nil ถ้าเต็มแล้ว)
function ShopService.GetTalentUpgradeCost(_self: any, currentTier: number): ShopConfig.Price?
	return (ShopConfig.BlackMarket.TalentUpgradeCost :: any)[currentTier + 1]
end

-- อัปเกรดคุณสมบัติ 1 ขั้นที่ตลาดมืด
--   fromTier: ระดับที่ client เห็นตอนกดซื้อ ถ้าไม่ตรงกับข้อมูลจริงจะปฏิเสธ (กันกดซ้ำแล้วซื้อเกิน)
-- คืน (สำเร็จ, เหตุผล, ระดับใหม่)
function ShopService.UpgradeTalent(_self: any, player: Player, talentId: string, fromTier: number): (boolean, Result, number)
	if (GameIds.TalentNames :: any)[talentId] == nil then
		return false, "UnknownTalent", 0
	end

	local failReason: Result = "Ok"
	local newTier = 0
	local updated, updateReason = DataService:Update(player, { "Currency", "Talent" }, function(d)
		local current = d.Talent[talentId]
		if current ~= fromTier then
			failReason = "StaleTier"
			return false
		end
		if current >= GameIds.MaxTalentTier then
			failReason = "MaxTier"
			return false
		end
		local cost = (ShopConfig.BlackMarket.TalentUpgradeCost :: any)[current + 1]
		local paid, payReason = CurrencyMath.applySpend(d.Currency, cost)
		if not paid then
			failReason = payReason
			return false
		end
		d.Talent[talentId] = current + 1
		newTier = current + 1
		return true
	end)

	if updated then
		return true, "Ok", newTier
	end
	return false, if updateReason == "Aborted" then failReason else updateReason, 0
end

function ShopService.Start(self: any)
	local options: Net.HandlerOptions = { RateLimit = ShopConfig.RateLimit, RatePer = ShopConfig.RatePer }

	-- C→S: (shopId, itemId, quantity) -> (ok, reason)
	Net.onInvoke("ShopBuy", function(player: Player, shopId: any, itemId: any, quantity: any): (boolean, Result)
		if not (Net.Validate.id(shopId) and Net.Validate.id(itemId)) then
			return false, "InvalidRequest"
		end
		if not Net.Validate.integer(quantity, 1, ShopConfig.MaxQuantityPerPurchase) then
			return false, "InvalidRequest"
		end
		local shop = ShopConfig.getShop(shopId)
		if shop == nil then
			return false, "UnknownShop"
		end
		local near, reason = Proximity.isNearTagged(player, shop.Tag, ShopConfig.MaxDistance)
		if not near then
			return false, reason
		end
		return ShopService.Buy(self, player, shopId, itemId, quantity)
	end, options)

	-- C→S: (talentId, fromTier) -> (ok, reason, newTier)
	Net.onInvoke("BlackMarketUpgradeTalent", function(player: Player, talentId: any, fromTier: any): (boolean, Result, number)
		if not Net.Validate.oneOf(talentId, GameIds.TalentNames :: any) then
			return false, "InvalidRequest", 0
		end
		if not Net.Validate.integer(fromTier, 0, GameIds.MaxTalentTier) then
			return false, "InvalidRequest", 0
		end
		local near, reason = Proximity.isNearTagged(player, ShopConfig.BlackMarket.Tag, ShopConfig.MaxDistance)
		if not near then
			return false, reason, 0
		end
		return ShopService.UpgradeTalent(self, player, talentId, fromTier)
	end, options)
end

return ShopService
