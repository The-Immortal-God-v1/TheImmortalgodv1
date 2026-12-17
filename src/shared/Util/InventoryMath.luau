--!strict
-- จัดการกระเป๋าแบบ pure (ไม่ yield ไม่แตะ DataStore) ใช้ใน mutator ของ DataService:Update
-- ฟังก์ชัน apply* แก้ตาราง inventory เฉพาะตอนสำเร็จ ถ้าไม่สำเร็จจะไม่แตะเลย
--
--   DataService:Update(player, { "Currency", "Inventory" }, function(d)
--       if not InventoryMath.canAdd(d.Inventory, "Mantou", 2) then return false end
--       if not CurrencyMath.applySpend(d.Currency, { GoldTael = 30 }) then return false end
--       InventoryMath.applyAdd(d.Inventory, "Mantou", 2)
--       return true
--   end)

local ItemConfig = require(script.Parent.Parent.Config.ItemConfig)

export type Reason =
	"Ok"
	| "UnknownItem" -- ไม่มีไอเทมนี้ใน ItemConfig
	| "InvalidQuantity" -- จำนวนไม่ใช่จำนวนเต็มบวก
	| "InventoryFull" -- ช่องไม่พอ
	| "NotEnoughItems" -- มีไอเทมไม่พอให้ลบ

export type Slot = {
	ItemId: string,
	Quantity: number,
	Uid: string?,
	Quality: number?,
	Durability: number?,
}

export type Inventory = {
	Slots: { Slot },
	NextUid: number,
}

local InventoryMath = {}

local function isPositiveInteger(n: any): boolean
	return type(n) == "number" and n == n and n >= 1 and n < math.huge and math.floor(n) == n
end

-- จำนวนช่องว่าง
function InventoryMath.freeSlots(inventory: Inventory, capacity: number?): number
	return math.max(0, (capacity or ItemConfig.InventoryCapacity) - #inventory.Slots)
end

-- นับจำนวนไอเทมนี้ทั้งกระเป๋า
function InventoryMath.count(inventory: Inventory, itemId: string): number
	local total = 0
	for _, slot in inventory.Slots do
		if slot.ItemId == itemId then
			total += slot.Quantity
		end
	end
	return total
end

-- ต้องใช้ช่องใหม่กี่ช่องถ้าเพิ่ม quantity ชิ้น (nil ถ้าไอเทม/จำนวนผิด)
local function newSlotsNeeded(inventory: Inventory, itemId: string, quantity: number): (number?, Reason)
	local def = ItemConfig.get(itemId)
	if def == nil then
		return nil, "UnknownItem"
	end
	if not isPositiveInteger(quantity) then
		return nil, "InvalidQuantity"
	end

	if def.Unique or def.StackLimit <= 1 then
		return quantity, "Ok"
	end

	-- เติม stack ที่มีอยู่ก่อน
	local remaining = quantity
	for _, slot in inventory.Slots do
		if slot.ItemId == itemId and slot.Uid == nil and slot.Quantity < def.StackLimit then
			remaining -= math.min(remaining, def.StackLimit - slot.Quantity)
			if remaining == 0 then
				return 0, "Ok"
			end
		end
	end
	return math.ceil(remaining / def.StackLimit), "Ok"
end

-- เพิ่มได้ไหม (ไม่แก้ตาราง)
function InventoryMath.canAdd(inventory: Inventory, itemId: string, quantity: number, capacity: number?): (boolean, Reason)
	local needed, reason = newSlotsNeeded(inventory, itemId, quantity)
	if needed == nil then
		return false, reason
	end
	if needed > InventoryMath.freeSlots(inventory, capacity) then
		return false, "InventoryFull"
	end
	return true, "Ok"
end

-- เพิ่มไอเทม: รวมเข้า stack เดิมก่อน แล้วเปิดช่องใหม่ ของชิ้นเดียวได้ Uid ใหม่ทุกชิ้น
-- คืน (สำเร็จ, เหตุผล, รายการ Uid ที่สร้าง)
function InventoryMath.applyAdd(inventory: Inventory, itemId: string, quantity: number, capacity: number?): (boolean, Reason, { string })
	local ok, reason = InventoryMath.canAdd(inventory, itemId, quantity, capacity)
	if not ok then
		return false, reason, {}
	end

	local def = ItemConfig.get(itemId) :: ItemConfig.ItemDef
	local createdUids: { string } = {}

	if def.Unique or def.StackLimit <= 1 then
		for _ = 1, quantity do
			local uid: string? = nil
			if def.Unique then
				uid = tostring(inventory.NextUid)
				inventory.NextUid += 1
				table.insert(createdUids, uid :: string)
			end
			table.insert(inventory.Slots, { ItemId = itemId, Quantity = 1, Uid = uid })
		end
		return true, "Ok", createdUids
	end

	local remaining = quantity
	for _, slot in inventory.Slots do
		if remaining == 0 then
			break
		end
		if slot.ItemId == itemId and slot.Uid == nil and slot.Quantity < def.StackLimit then
			local add = math.min(remaining, def.StackLimit - slot.Quantity)
			slot.Quantity += add
			remaining -= add
		end
	end
	while remaining > 0 do
		local add = math.min(remaining, def.StackLimit)
		table.insert(inventory.Slots, { ItemId = itemId, Quantity = add })
		remaining -= add
	end
	return true, "Ok", createdUids
end

-- ลบไอเทมแบบซ้อนได้ (ไม่ใช่ของชิ้นเดียว) all-or-nothing ลบจาก stack ท้ายสุดก่อน
function InventoryMath.applyRemove(inventory: Inventory, itemId: string, quantity: number): (boolean, Reason)
	if ItemConfig.get(itemId) == nil then
		return false, "UnknownItem"
	end
	if not isPositiveInteger(quantity) then
		return false, "InvalidQuantity"
	end
	if InventoryMath.count(inventory, itemId) < quantity then
		return false, "NotEnoughItems"
	end

	local remaining = quantity
	for index = #inventory.Slots, 1, -1 do
		local slot = inventory.Slots[index]
		if slot.ItemId == itemId then
			local take = math.min(remaining, slot.Quantity)
			slot.Quantity -= take
			remaining -= take
			if slot.Quantity == 0 then
				table.remove(inventory.Slots, index)
			end
			if remaining == 0 then
				break
			end
		end
	end
	return true, "Ok"
end

-- ลบของชิ้นเดียวตาม Uid
function InventoryMath.applyRemoveUid(inventory: Inventory, uid: string): (boolean, Reason)
	for index, slot in inventory.Slots do
		if slot.Uid == uid then
			table.remove(inventory.Slots, index)
			return true, "Ok"
		end
	end
	return false, "NotEnoughItems"
end

return table.freeze(InventoryMath)
