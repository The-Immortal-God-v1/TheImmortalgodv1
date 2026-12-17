--!strict
-- DataController: สำเนาข้อมูลของผู้เล่นคนนี้ฝั่ง client (อ่านอย่างเดียว)
-- server เป็นเจ้าของข้อมูลจริง client แก้ตรงนี้ไม่มีผลกับเซฟ
--
-- ตัวอย่าง (UI):
--   local DataController = require(script.Parent.DataController)
--   DataController:WaitUntilReady()
--   local currency = DataController:Get("Currency")
--   DataController.Changed:Connect(function(section, value)
--       if section == "Currency" then updateMoneyLabel(value) end
--   end)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local PlayerData = require(Shared:WaitForChild("Types"):WaitForChild("PlayerData"))
local Signal = require(Shared:WaitForChild("Util"):WaitForChild("Signal"))
local TableUtil = require(Shared:WaitForChild("Util"):WaitForChild("TableUtil"))

type SectionKey = PlayerData.SectionKey

local FETCH_RETRY_COUNT = 5
local FETCH_RETRY_DELAY_SECONDS = 3

local DataController = {
	Priority = 0,
	-- (section: SectionKey, value: any) ยิงทุกครั้งที่ section เปลี่ยน (รวมตอนได้ข้อมูลครั้งแรก)
	Changed = Signal.new(),
	-- () ยิงครั้งเดียวเมื่อได้ข้อมูลครั้งแรก
	Ready = Signal.new(),
}

local sections: { [string]: any } = {}
local versions: { [string]: number } = {}
local ready = false

local function apply(section: string, value: any, version: number)
	-- รับเฉพาะเวอร์ชันที่ใหม่กว่า (event กับคำตอบ GetMyData มาถึงสลับลำดับกันได้)
	if version <= (versions[section] or 0) then
		return
	end
	sections[section] = value
	versions[section] = version
	DataController.Changed:Fire(section, TableUtil.deepCopy(value))
end

-- อ่าน 1 section (ได้สำเนา) คืน nil ถ้ายังไม่พร้อม
function DataController.Get(_self: any, section: SectionKey): any
	return TableUtil.deepCopy(sections[section])
end

function DataController.IsReady(_self: any): boolean
	return ready
end

function DataController.WaitUntilReady(_self: any)
	if not ready then
		DataController.Ready:Wait()
	end
end

function DataController.Init(_self: any)
	Net.onClientEvent("DataChanged", function(section: any, value: any, version: any)
		if type(section) == "string" and PlayerData.SectionSet[section] and type(version) == "number" then
			apply(section, value, version)
		end
	end)
end

function DataController.Start(_self: any)
	for attempt = 1, FETCH_RETRY_COUNT do
		local ok, snapshot = pcall(Net.invokeServer, "GetMyData")
		if ok and type(snapshot) == "table" then
			for section, value in snapshot.Sections do
				apply(section, value, snapshot.Versions[section] or 1)
			end
			ready = true
			DataController.Ready:Fire()
			return
		end
		warn(("[DataController] ยังไม่ได้ข้อมูลผู้เล่น (ครั้งที่ %d)"):format(attempt))
		task.wait(FETCH_RETRY_DELAY_SECONDS)
	end
	warn("[DataController] ขอข้อมูลผู้เล่นไม่สำเร็จ")
end

return DataController
