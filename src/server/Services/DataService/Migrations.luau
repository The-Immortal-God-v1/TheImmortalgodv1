--!strict
-- อัปเกรดข้อมูลผู้เล่นจาก SchemaVersion เก่าเป็นเวอร์ชันปัจจุบัน
--
-- วิธีเพิ่ม migration เมื่อเปลี่ยนโครงข้อมูล:
--   1. เพิ่ม DataConfig.SchemaVersion ขึ้น 1 (เช่น 1 -> 2)
--   2. เพิ่มฟังก์ชันที่ Steps[เวอร์ชันเดิม] เช่น Steps[1] = แปลง v1 -> v2
--   3. อัปเดต DefaultProfile และ docs/DATA_SCHEMA.md
-- field ใหม่ที่แค่ "เพิ่ม" ไม่ต้องเขียน migration: DataService เติมจาก DefaultProfile ให้อัตโนมัติ
-- ต้องเขียน migration เมื่อ "เปลี่ยนชื่อ / ย้าย / เปลี่ยนชนิด / ลบ" field

local Migrations = {}

-- Steps[v] รับ profile เวอร์ชัน v คืน profile ที่เป็นเวอร์ชัน v + 1
local Steps: { [number]: (profile: any) -> any } = {
	-- [1] = function(profile)
	-- 	profile.NewSection = profile.OldSection
	-- 	profile.OldSection = nil
	-- 	return profile
	-- end,
}

-- คืน (profile, nil) ถ้าสำเร็จ หรือ (nil, เหตุผล) ถ้าห้ามโหลด
function Migrations.run(profile: any, targetVersion: number): (any?, string?)
	local version = profile.SchemaVersion
	if type(version) ~= "number" then
		version = 1
	end

	if version > targetVersion then
		-- ข้อมูลมาจากเซิร์ฟเวอร์เวอร์ชันใหม่กว่า: ห้ามโหลด ไม่งั้นจะเซฟทับเป็นเวอร์ชันเก่า
		return nil, ("ข้อมูลเป็นเวอร์ชัน %d ใหม่กว่าเซิร์ฟเวอร์ (%d)"):format(version, targetVersion)
	end

	while version < targetVersion do
		local step = Steps[version]
		if step == nil then
			return nil, ("ไม่มี migration จากเวอร์ชัน %d"):format(version)
		end
		profile = step(profile)
		version += 1
		profile.SchemaVersion = version
	end

	return profile, nil
end

return table.freeze(Migrations)
