--!strict
-- CultivationController: ปุ่ม R เริ่ม/หยุดนั่งสมาธิ และตัวช่วยให้ UI (คนที่ 5) เรียก
-- ข้อมูลสำหรับ HUD อ่านจาก attribute บน LocalPlayer:
--   QiRealm, QiStage, QiExp, QiExpRequired, Qi, MaxQi, Meditating, QiExpPerTick, InjuredUntil
-- ชื่อขอบเขต: GameIds.realmLabel("Qi", realm, stage)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))

local MEDITATE_KEY = Enum.KeyCode.R

local CultivationController = {
	Priority = 20,
}

local busy = false

local function invoke(name: string, ...: any): (boolean, string, any)
	local ok, a, b, c = pcall(Net.invokeServer, name, ...)
	if not ok then
		return false, "Error", nil
	end
	return a == true, if type(b) == "string" then b else "Error", c
end

-- เริ่ม/หยุดนั่งสมาธิ คืน (สำเร็จ, เหตุผล)
function CultivationController.SetMeditating(_self: any, on: boolean): (boolean, string)
	local ok, reason = invoke("CultivationSetMeditating", on)
	return ok, reason
end

function CultivationController.ToggleMeditating(self: any): (boolean, string)
	if busy then
		return false, "Busy"
	end
	busy = true
	local meditating = Players.LocalPlayer:GetAttribute("Meditating") == true
	local ok, reason = CultivationController.SetMeditating(self, not meditating)
	busy = false
	if not ok then
		warn("[Cultivation] " .. (if meditating then "หยุด" else "เริ่ม") .. "นั่งสมาธิไม่ได้: " .. reason)
	end
	return ok, reason
end

-- ดูดซับหินวิญญาณ 1 ก้อน คืน (สำเร็จ, เหตุผล, EXP ที่ได้)
function CultivationController.AbsorbSpiritStone(_self: any): (boolean, string, number)
	local ok, reason, exp = invoke("CultivationAbsorbStone")
	return ok, reason, if type(exp) == "number" then exp else 0
end

-- ข้อมูลก่อนทะลวง { CanAttempt, Reason, Chance, Realm } (nil ถ้าเรียกไม่สำเร็จ)
function CultivationController.GetBreakthroughInfo(_self: any): any
	local ok, info = pcall(Net.invokeServer, "CultivationGetBreakthroughInfo")
	return if ok and type(info) == "table" then info else nil
end

-- ทะลวงขั้น (UI ต้องแสดงโอกาสและคำเตือนให้ผู้เล่นยืนยันก่อนเรียก)
function CultivationController.Breakthrough(_self: any): (boolean, string, any)
	return invoke("CultivationBreakthrough", true)
end

function CultivationController.Start(self: any)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		-- processed = กำลังพิมพ์หรือกดบน UI
		if not processed and input.KeyCode == MEDITATE_KEY then
			task.spawn(CultivationController.ToggleMeditating, self)
		end
	end)
end

return CultivationController
