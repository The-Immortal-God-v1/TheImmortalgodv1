--!strict
-- ลำดับการเริ่มระบบ (ใช้ทั้ง Services ฝั่ง server และ Controllers ฝั่ง client)
--
-- โมดูลในโฟลเดอร์ต้องคืนตารางที่มี:
--   Priority: number?          -- เลขน้อยเริ่มก่อน (ค่าเริ่มต้น 100)
--   Init: (self) -> ()?        -- เตรียมของ ห้าม yield นาน ห้ามเรียก service อื่นที่ยังไม่ Init
--   Start: (self) -> ()?       -- เริ่มทำงาน รันใน thread ของตัวเอง yield ได้
--
-- ทุกโมดูลถูก Init ครบก่อน แล้วจึง Start ทั้งหมด

local DEFAULT_PRIORITY = 100

type Module = {
	Priority: number?,
	Init: ((self: any) -> ())?,
	Start: ((self: any) -> ())?,
}

type Entry = { name: string, module: Module, priority: number }

local Lifecycle = {}

function Lifecycle.run(folder: Instance, label: string): { [string]: any }
	local entries: { Entry } = {}
	local byName: { [string]: any } = {}

	for _, child in folder:GetChildren() do
		if child:IsA("ModuleScript") then
			local module = (require :: any)(child)
			if type(module) ~= "table" then
				error(("[%s] %s ต้องคืนค่าเป็นตาราง"):format(label, child.Name))
			end
			local priority = if type(module.Priority) == "number" then module.Priority else DEFAULT_PRIORITY
			table.insert(entries, { name = child.Name, module = module, priority = priority })
			byName[child.Name] = module
		end
	end

	table.sort(entries, function(a: Entry, b: Entry): boolean
		if a.priority ~= b.priority then
			return a.priority < b.priority
		end
		return a.name < b.name
	end)

	-- Init ตามลำดับ ถ้าพังให้หยุดทั้งระบบ เพราะตัวอื่นอาจพึ่งพาอยู่
	for _, entry in entries do
		local init = entry.module.Init
		if init then
			local ok, err = pcall(init, entry.module)
			if not ok then
				error(("[%s] %s:Init ล้มเหลว: %s"):format(label, entry.name, tostring(err)))
			end
		end
	end

	-- Start แยก thread ตัวไหนพังไม่ลากตัวอื่น
	for _, entry in entries do
		local start = entry.module.Start
		if start then
			task.spawn(function()
				local ok, err = pcall(start, entry.module)
				if not ok then
					warn(("[%s] %s:Start ล้มเหลว: %s"):format(label, entry.name, tostring(err)))
				end
			end)
		end
	end

	return byName
end

return table.freeze(Lifecycle)
