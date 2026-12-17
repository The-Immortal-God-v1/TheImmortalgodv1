--!strict
-- MasteryService: ความชำนาญ 12 สาย (ที่เดียวที่เพิ่ม EXP ความชำนาญ)
--
-- ได้ EXP อัตโนมัติจากกิจกรรมที่สำเร็จ (ฟัง Signal ของระบบเดิม):
--   เก็บสมุนไพร → Herbalism, ขุดแร่ → Mining, ได้ปลา → Fishing, ทำอาหาร → Cooking,
--   ใช้จุดฝึกกายสำเร็จ → BodyTraining, ขึ้นขั้นปราณ → QiControl
-- ระบบอื่นเรียกเอง:
--   MasteryService:AddExp(player, "Alchemy", 25)          -- ปรุงยา/ตีเหล็ก (ในงานนี้)
--   MasteryService:AddExp(player, "Sword", 5, txId?)      -- ระบบต่อสู้ของคนที่ 3 (Sword/Spear/Fist/Hunting)
--   MasteryService:GetMultiplier(player, "Blacksmithing") -- 1.0–1.5
-- UI: ข้อมูลอยู่ใน section Mastery (DataChanged) และ attribute Mastery_<Id> = เลเวล บน Player

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local GatheringConfig = require(Shared.Config.GatheringConfig)
local MasteryConfig = require(Shared.Config.MasteryConfig)
local MasteryMath = require(Shared.Util.MasteryMath)
local Signal = require(Shared.Util.Signal)

local BodyService = require(script.Parent.BodyService)
local CookingService = require(script.Parent.CookingService)
local CultivationService = require(script.Parent.CultivationService)
local DataService = require(script.Parent.DataService)
local FishingService = require(script.Parent.FishingService)
local GatheringService = require(script.Parent.GatheringService)

local MasteryService = {
	Priority = 60, -- หลังระบบที่ส่ง Signal มา
	-- (player, masteryId, newLevel)
	LeveledUp = Signal.new(),
}

-- itemId -> สายความชำนาญของจุดเก็บ
local GATHER_MASTERY: { [string]: { Id: string, Exp: number } } = {}
for _, def in GatheringConfig.Nodes do
	if def.Kind == "Herb" then
		GATHER_MASTERY[def.ItemId] = { Id = "Herbalism", Exp = MasteryConfig.Rewards.HerbGather }
	elseif def.Kind == "Ore" then
		GATHER_MASTERY[def.ItemId] = { Id = "Mining", Exp = MasteryConfig.Rewards.OreMine }
	end
end

local function publish(player: Player, id: string)
	local mastery = DataService:Get(player, "Mastery")
	local entry = mastery and mastery[id]
	player:SetAttribute("Mastery_" .. id, if entry then entry.Level else 1)
end

-- เลเวลปัจจุบัน (ยังไม่เคยได้ EXP = 1)
function MasteryService.GetLevel(_self: any, player: Player, id: string): number
	local mastery = DataService:Get(player, "Mastery")
	local entry = mastery and mastery[id]
	return if entry then entry.Level else 1
end

function MasteryService.GetMultiplier(self: any, player: Player, id: string): number
	return MasteryMath.multiplier(MasteryService.GetLevel(self, player, id))
end

-- เพิ่ม EXP ความชำนาญ คืน (สำเร็จ, เหตุผล, จำนวนเลเวลที่ขึ้น)
-- transactionId (ถ้ามี) กันให้ซ้ำ เช่น "mastery:kill:<GUID>"
function MasteryService.AddExp(_self: any, player: Player, id: string, amount: number, transactionId: string?): (boolean, string, number)
	if not MasteryMath.isValidId(id) then
		return false, "UnknownMastery", 0
	end
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
		return false, "InvalidAmount", 0
	end
	local gained = 0
	local updated, reason = DataService:UpdateSection(player, "Mastery", function(mastery)
		local entry = mastery[id]
		if entry == nil then
			entry = MasteryMath.newEntry()
			mastery[id] = entry
		end
		gained = MasteryMath.applyExp(entry, amount)
		return true
	end, transactionId)
	if not updated then
		return false, reason, 0
	end
	publish(player, id)
	if gained > 0 then
		MasteryService.LeveledUp:Fire(player, id, MasteryService.GetLevel(MasteryService, player, id))
	end
	return true, "Ok", gained
end

local function publishAll(player: Player)
	for _, id in MasteryConfig.Ids do
		publish(player, id)
	end
end

function MasteryService.Start(self: any)
	local rewards = MasteryConfig.Rewards
	GatheringService.Gathered:Connect(function(player: Player, itemId: string)
		local rule = GATHER_MASTERY[itemId]
		if rule then
			MasteryService.AddExp(self, player, rule.Id, rule.Exp)
		end
	end)
	FishingService.Caught:Connect(function(player: Player)
		MasteryService.AddExp(self, player, "Fishing", rewards.FishCatch)
	end)
	CookingService.Cooked:Connect(function(player: Player)
		MasteryService.AddExp(self, player, "Cooking", rewards.CookMeal)
	end)
	BodyService.Trained:Connect(function(player: Player, _kind: string, ok: boolean, _reason: string, exp: number)
		if ok and exp > 0 then
			MasteryService.AddExp(self, player, "BodyTraining", rewards.BodyStation)
		end
	end)
	CultivationService.Advanced:Connect(function(player: Player)
		MasteryService.AddExp(self, player, "QiControl", rewards.QiStageUp)
	end)

	DataService.ProfileLoaded:Connect(publishAll)
	for _, player in Players:GetPlayers() do
		if DataService:IsLoaded(player) then
			publishAll(player)
		end
	end
end

return MasteryService
