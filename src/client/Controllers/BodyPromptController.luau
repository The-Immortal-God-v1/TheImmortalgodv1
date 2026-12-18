--!strict
-- BodyPromptController: ระหว่างแบกหิน ปุ่มที่จุดยกหินเปลี่ยนเป็น "วางหินคืน" (Issue #51)
-- server (BodyService) ทำให้การกดที่จุดยกหินซ้ำ = วางหินคืน อยู่แล้ว ไฟล์นี้แค่เปลี่ยนข้อความปุ่มฝั่ง client
-- (ผู้เล่นคนอื่นยังเห็น "แบกหิน" ตามเดิม เพราะเปลี่ยนเฉพาะในเครื่องคนที่แบก)

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BodyConfig = require(Shared:WaitForChild("Config"):WaitForChild("BodyConfig"))

local BodyPromptController = {
	Priority = 85,
}

local localPlayer = Players.LocalPlayer
local PROMPT_NAME = "BodyTrainingPrompt"
local PICKUP_TAG = (BodyConfig.Stations :: any).RockPickup.Tag :: string
local PICKUP_TEXT = (BodyConfig.Stations :: any).RockPickup.ActionText :: string
local PUT_BACK_TEXT = "วางหินคืน"

local function currentText(): string
	return if localPlayer:GetAttribute("CarryingRock") == true then PUT_BACK_TEXT else PICKUP_TEXT
end

local function applyTo(prompt: Instance)
	if prompt:IsA("ProximityPrompt") and prompt.Name == PROMPT_NAME then
		prompt.ActionText = currentText()
	end
end

local function refreshAll()
	for _, part in CollectionService:GetTagged(PICKUP_TAG) do
		local prompt = part:FindFirstChild(PROMPT_NAME)
		if prompt then
			applyTo(prompt)
		end
	end
end

local function watchPart(part: Instance)
	local prompt = part:FindFirstChild(PROMPT_NAME)
	if prompt then
		applyTo(prompt)
	end
	-- server สร้างปุ่มทีหลัง / StreamingEnabled ส่งมาทีหลัง
	part.ChildAdded:Connect(applyTo)
end

function BodyPromptController.Start(_self: any)
	for _, part in CollectionService:GetTagged(PICKUP_TAG) do
		watchPart(part)
	end
	CollectionService:GetInstanceAddedSignal(PICKUP_TAG):Connect(watchPart)
	localPlayer:GetAttributeChangedSignal("CarryingRock"):Connect(refreshAll)
	refreshAll()
end

return BodyPromptController
