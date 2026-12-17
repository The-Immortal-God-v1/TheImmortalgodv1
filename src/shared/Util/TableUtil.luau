--!strict
-- ตัวช่วยจัดการตาราง

local TableUtil = {}

-- คัดลอกลึก (ไม่รองรับ cycle)
function TableUtil.deepCopy<T>(value: T): T
	if type(value) ~= "table" then
		return value :: any
	end
	local copy = {}
	for key, item in value :: any do
		copy[TableUtil.deepCopy(key)] = TableUtil.deepCopy(item)
	end
	return (copy :: any) :: T
end

-- เติม key ที่ template มีแต่ target ไม่มี (แบบลึก) โดยไม่ทับค่าที่มีอยู่
-- ถ้าชนิดข้อมูลไม่ตรง template จะใช้ค่าจาก template แทน และคืนรายการ path ที่ถูกแก้
function TableUtil.reconcile(target: { [any]: any }, template: { [any]: any }, path: string?): { string }
	local fixed: { string } = {}
	local prefix = if path then path .. "." else ""

	for key, templateValue in template do
		local current = target[key]
		local keyPath = prefix .. tostring(key)
		if current == nil then
			target[key] = TableUtil.deepCopy(templateValue)
		elseif type(current) ~= type(templateValue) then
			target[key] = TableUtil.deepCopy(templateValue)
			table.insert(fixed, keyPath)
		elseif type(templateValue) == "table" then
			for _, nested in TableUtil.reconcile(current, templateValue, keyPath) do
				table.insert(fixed, nested)
			end
		end
	end

	return fixed
end

-- แช่แข็งแบบลึก (ใช้กับตาราง config)
function TableUtil.deepFreeze<T>(value: T): T
	if type(value) == "table" and not table.isfrozen(value :: any) then
		for _, item in value :: any do
			TableUtil.deepFreeze(item)
		end
		table.freeze(value :: any)
	end
	return value
end

return table.freeze(TableUtil)
