--!strict
-- ตัวช่วยตรวจ input จาก client (ใช้ฝั่ง server ทุกครั้งก่อนเชื่อค่าที่ client ส่งมา)
-- ทุกฟังก์ชันคืน true/false เท่านั้น ไม่ throw

local MAX_ID_LENGTH = 64

local Validate = {}

-- ตัวเลขจริงที่ไม่ใช่ NaN หรือ inf
function Validate.finiteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- ตัวเลขในช่วง [min, max]
function Validate.number(value: any, min: number, max: number): boolean
	return Validate.finiteNumber(value) and value >= min and value <= max
end

-- จำนวนเต็มในช่วง [min, max]
function Validate.integer(value: any, min: number, max: number): boolean
	return Validate.number(value, min, max) and math.floor(value) == value
end

function Validate.boolean(value: any): boolean
	return type(value) == "boolean"
end

-- ข้อความ UTF-8 ที่ถูกต้อง ยาวไม่เกิน maxBytes ไบต์
function Validate.string(value: any, maxBytes: number): boolean
	return type(value) == "string" and #value <= maxBytes and utf8.len(value) ~= nil
end

-- รหัส (ID) เช่น itemId, factionId: a-z A-Z 0-9 _ ยาว 1–64
function Validate.id(value: any): boolean
	return type(value) == "string"
		and #value >= 1
		and #value <= MAX_ID_LENGTH
		and string.match(value, "^[%w_]+$") ~= nil
end

-- ค่าต้องเป็น key ที่มีอยู่ในตาราง allowed เช่น Validate.oneOf(id, GameIds.FactionNames)
function Validate.oneOf(value: any, allowed: { [any]: any }): boolean
	return value ~= nil and allowed[value] ~= nil
end

-- Vector3 ที่ทุกแกนเป็นตัวเลขจริง และยาวไม่เกิน maxMagnitude (ถ้าระบุ)
function Validate.vector3(value: any, maxMagnitude: number?): boolean
	if typeof(value) ~= "Vector3" then
		return false
	end
	local v = value :: Vector3
	if not (Validate.finiteNumber(v.X) and Validate.finiteNumber(v.Y) and Validate.finiteNumber(v.Z)) then
		return false
	end
	return maxMagnitude == nil or v.Magnitude <= maxMagnitude
end

-- Vector3 ทิศทาง (ยาวประมาณ 1) สำหรับรับทิศเล็ง/ทิศโจมตี
function Validate.direction(value: any): boolean
	return Validate.vector3(value, 1.01) and (value :: Vector3).Magnitude >= 0.99
end

return table.freeze(Validate)
