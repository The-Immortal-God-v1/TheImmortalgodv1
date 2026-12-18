--!strict
-- HudMenuController: ซ่อนปุ่มเมนู ร้านค้า / ตลาดมืด / หลอมยา-คราฟต์ ของ ImmortalHUD (Issue #36)
--
-- ทีมตกลงแล้ว: หน้าต่างพวกนี้เปิดด้วยการเดินไปกด E ที่ NPC / เตา เท่านั้น
--   (NpcInteractionController สำหรับร้าน/แลกเงิน/ตลาดมืด/สำนัก, prompt ของเตาปรุงยา/ตีเหล็ก)
-- ImmortalHUD เป็น HUD ทดสอบที่ทำใน Studio (คนที่ 5) — ไฟล์นี้ไม่แก้สคริปต์ของ HUD
--   แค่ซ่อนปุ่มตอนเข้าเกม แล้วเลื่อนปุ่มที่เหลือให้ชิดกัน (ปุ่มในเมนูใช้ตำแหน่งตายตัว)
-- ถ้าไม่มี ImmortalHUD (หรือชื่อเปลี่ยน) ไฟล์นี้ไม่ทำอะไร

local Players = game:GetService("Players")

local HudMenuController = {
	Priority = 60,
}

local HUD_NAME = "ImmortalHUD"
-- ชื่อปุ่มใน ImmortalHUD.HUD.Menu ที่ต้องซ่อน
local HIDDEN_BUTTONS: { [string]: boolean } = {
	Shop = true,
	Black = true,
	Craft = true,
}

local applied: { [Instance]: boolean } = {}

-- ซ่อนปุ่ม แล้วจัดปุ่มที่เหลือเรียงต่อกันตามระยะห่างเดิม
local function applyToMenu(menu: Instance)
	if applied[menu] then
		return
	end
	applied[menu] = true

	local buttons: { GuiObject } = {}
	local hasHidden = false
	for _, child in menu:GetChildren() do
		if child:IsA("GuiButton") then
			table.insert(buttons, child)
			if HIDDEN_BUTTONS[child.Name] then
				hasHidden = true
			end
		end
	end
	-- HUD ที่ไม่มีปุ่มพวกนี้อยู่แล้ว (เวอร์ชันใหม่ของคนที่ 5) = ไม่ต้องทำอะไร ห้ามขยับปุ่มอื่น
	if not hasHidden then
		return
	end
	-- เรียงตามตำแหน่งบนจอจริง (LayoutOrder ของ HUD ซ้ำกันได้)
	table.sort(buttons, function(a: GuiObject, b: GuiObject): boolean
		local yA: number, yB: number = a.Position.Y.Offset, b.Position.Y.Offset
		return yA < yB
	end)

	-- ระยะห่างเดิม = ช่องว่างที่แคบที่สุดระหว่างปุ่มที่อยู่ติดกัน
	local firstY = buttons[1].Position.Y.Offset
	local step = math.huge
	for i = 2, #buttons do
		local gap = buttons[i].Position.Y.Offset - buttons[i - 1].Position.Y.Offset
		if gap > 0 then
			step = math.min(step, gap)
		end
	end
	if step == math.huge then
		step = buttons[1].Size.Y.Offset + 6
	end

	local index = 0
	for _, button in buttons do
		if HIDDEN_BUTTONS[button.Name] then
			button.Visible = false
		else
			local pos = button.Position
			button.Position = UDim2.new(pos.X.Scale, pos.X.Offset, pos.Y.Scale, firstY + index * step)
			index += 1
		end
	end
end

local function watchHud(gui: Instance)
	if gui.Name ~= HUD_NAME or not gui:IsA("ScreenGui") then
		return
	end
	task.spawn(function()
		local hud = gui:WaitForChild("HUD", 10)
		local menu = hud and hud:WaitForChild("Menu", 10)
		if menu then
			applyToMenu(menu)
		end
	end)
end

function HudMenuController.Start(_self: any)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, gui in playerGui:GetChildren() do
		watchHud(gui)
	end
	-- ImmortalHUD ถูกคัดลอกจาก StarterGui ทีหลังได้ (และตอนเกิดใหม่ถ้า ResetOnSpawn = true)
	playerGui.ChildAdded:Connect(watchHud)
end

return HudMenuController
