--!strict
-- LifeController: ปุ่มวิ่งเร็ว (Shift บนคีย์บอร์ด) และตัวช่วยกิน/ดื่มสำหรับ UI
-- มือถือ: UI (คนที่ 5) เรียก LifeController:SetSprint(true/false) จากปุ่มวิ่ง
-- ค่าชีวิตสำหรับ HUD อ่านจาก attribute บน LocalPlayer: Hunger, Thirst, Stamina, MaxStamina, Activity

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))

local SPRINT_KEYS: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.LeftShift] = true,
	[Enum.KeyCode.RightShift] = true,
}

local LifeController = {
	Priority = 10,
}

local sprinting = false

-- เปิด/ปิดวิ่งเร็ว (server ตรวจ Stamina เอง)
function LifeController.SetSprint(_self: any, wants: boolean)
	if sprinting == wants then
		return
	end
	sprinting = wants
	Net.fireServer("LifeSetSprint", wants)
end

-- กิน/ดื่ม/กินยา 1 ชิ้น คืน (สำเร็จ, เหตุผล)
function LifeController.Consume(_self: any, itemId: string): (boolean, string)
	local ok, success, reason = pcall(Net.invokeServer, "LifeConsume", itemId)
	if not ok then
		return false, "Error"
	end
	return success == true, if type(reason) == "string" then reason else "Error"
end

function LifeController.Start(self: any)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		-- processed = กำลังพิมพ์ในช่องข้อความหรือกดบน UI: ไม่ต้องวิ่ง
		if not processed and SPRINT_KEYS[input.KeyCode] then
			LifeController.SetSprint(self, true)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if SPRINT_KEYS[input.KeyCode] then
			LifeController.SetSprint(self, false)
		end
	end)
	-- หน้าต่างเกมหลุดโฟกัส: เลิกวิ่ง (กันค้าง)
	UserInputService.WindowFocusReleased:Connect(function()
		LifeController.SetSprint(self, false)
	end)
end

return LifeController
