--!strict
-- ForgingService: ตีอาวุธที่เตาตีเหล็ก (Part tag Forge_Anvil)
--
--   * เลือกแปลน: Remote ForgingSelect(blueprintId) (ไม่เลือก = แปลนแรกที่รู้และมีวัตถุดิบ)
--   * กดค้าง "ตีอาวุธ" ครบ ForgeSeconds — server จับเวลาเองจากตอนเริ่มกดค้าง (กันยิง prompt ข้ามเวลา)
--   * ลบแร่/ฟืน + เพิ่มอาวุธ ใน Update เดียว (ขาดอะไรบอกจำนวน, กระเป๋าเต็มไม่เสียวัตถุดิบ)
--   * คุณภาพ (Slot.Quality 1–3) สุ่มตาม Blacksmithing mastery และได้ Mastery EXP
-- UI อ่าน attribute บน Player: ForgeSelected, ForgeResult เช่น "Ok:IronSword:2" / "Fail:Missing:IronOre:3"

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local ForgingConfig = require(Shared.Config.ForgingConfig)
local InventoryMath = require(Shared.Util.InventoryMath)
local MasteryConfig = require(Shared.Config.MasteryConfig)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)
local MasteryService = require(script.Parent.MasteryService)

type Hold = { Anvil: BasePart, StartedAt: number, EndedAt: number? }

local ForgingService = {
	Priority = 62, -- หลัง MasteryService
	-- (player, blueprintId, uid, quality)
	Forged = Signal.new(),
}

local holds: { [Player]: Hold } = {}
local selected: { [Player]: string } = {}
local rng = Random.new()

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function blueprintOf(id: string): ForgingConfig.Blueprint?
	return (ForgingConfig.Blueprints :: any)[id]
end

function ForgingService.IsKnown(_self: any, player: Player, blueprintId: string): boolean
	local bp = blueprintOf(blueprintId)
	if bp == nil then
		return false
	end
	if bp.Starter then
		return true
	end
	local learned = DataService:Get(player, "LearnedRecipes")
	return learned ~= nil and learned["Forge:" .. blueprintId] == true
end

local function lerp(range: any, t: number): number
	return range.Min + (range.Max - range.Min) * t
end

-- คุณภาพจากเลเวล Blacksmithing และค่าสุ่ม roll (0–1) — pure ทดสอบได้
function ForgingService.RollQuality(_self: any, masteryLevel: number, roll: number): number
	local t = math.clamp((masteryLevel - 1) / (MasteryConfig.MaxLevel - 1), 0, 1)
	local superior = lerp(ForgingConfig.SuperiorChance, t)
	local fine = lerp(ForgingConfig.FineChance, t)
	if roll < superior then
		return 3
	elseif roll < superior + fine then
		return 2
	end
	return 1
end

local function missingInput(inventory: any, bp: ForgingConfig.Blueprint): string?
	for itemId, quantity in bp.Inputs do
		local have = InventoryMath.count(inventory, itemId)
		if have < quantity then
			return ("Missing:%s:%d"):format(itemId, quantity - have)
		end
	end
	return nil
end

-- แปลนที่จะตี: ที่เลือกไว้ หรือแปลนแรกที่รู้และมีวัตถุดิบ คืน (blueprintId?, เหตุผลถ้าไม่มี)
function ForgingService.ChooseBlueprint(self: any, player: Player): (string?, string)
	local choice = selected[player]
	if choice and ForgingService.IsKnown(self, player, choice) then
		return choice, "Ok"
	end
	local inventory = DataService:Get(player, "Inventory")
	if inventory == nil then
		return nil, "NotLoaded"
	end
	local firstMissing: string? = nil
	for _, id in ForgingConfig.Order do
		if ForgingService.IsKnown(self, player, id) then
			local missing = missingInput(inventory, blueprintOf(id) :: ForgingConfig.Blueprint)
			if missing == nil then
				return id, "Ok"
			end
			firstMissing = firstMissing or missing
		end
	end
	return nil, firstMissing or "NotLearned"
end

-- ตีอาวุธ 1 ชิ้น (เรียกหลังตรวจเวลาแล้ว) คืน (สำเร็จ, เหตุผล, uid?, quality?)
function ForgingService.Forge(self: any, player: Player, anvil: BasePart, blueprintId: string): (boolean, string, string?, number?)
	local bp = blueprintOf(blueprintId)
	if bp == nil then
		return false, "UnknownBlueprint", nil, nil
	end
	if not ForgingService.IsKnown(self, player, blueprintId) then
		return false, "NotLearned", nil, nil
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter", nil, nil
	end
	if not anvil:IsDescendantOf(workspace) or (anvil.Position - root.Position).Magnitude > ForgingConfig.MaxDistance then
		return false, "TooFar", nil, nil
	end

	local quality = ForgingService.RollQuality(self, MasteryService:GetLevel(player, "Blacksmithing"), rng:NextNumber())
	local failReason = "Ok"
	local createdUid: string? = nil
	local updated, updateReason = DataService:Update(player, { "Inventory", "Counters" }, function(d)
		local missing = missingInput(d.Inventory, bp)
		if missing then
			failReason = missing
			return false
		end
		for itemId, quantity in bp.Inputs do
			InventoryMath.applyRemove(d.Inventory, itemId, quantity)
		end
		local added, addReason, uids = InventoryMath.applyAdd(d.Inventory, bp.Output, 1)
		if not added then
			failReason = addReason
			return false -- ยกเลิกทั้งหมด วัตถุดิบไม่หาย
		end
		createdUid = uids[1]
		for _, slot in d.Inventory.Slots do
			if slot.Uid == createdUid then
				slot.Quality = quality
			end
		end
		d.Counters.ItemsForged = (d.Counters.ItemsForged or 0) + 1
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason, nil, nil
	end
	MasteryService:AddExp(player, "Blacksmithing", MasteryConfig.Rewards.ForgeItem)
	ForgingService.Forged:Fire(player, blueprintId, createdUid, quality)
	return true, "Ok", createdUid, quality
end

local function setupAnvil(instance: Instance)
	if not instance:IsA("BasePart") or instance:FindFirstChild("ForgePrompt") then
		return
	end
	local anvil = instance
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ForgePrompt"
	prompt.ActionText = "ตีอาวุธ"
	prompt.ObjectText = "เตาตีเหล็ก"
	prompt.HoldDuration = ForgingConfig.ForgeSeconds
	prompt.MaxActivationDistance = ForgingConfig.MaxDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = anvil
	prompt.PromptButtonHoldBegan:Connect(function(player: Player)
		holds[player] = { Anvil = anvil, StartedAt = os.clock(), EndedAt = nil }
	end)
	prompt.PromptButtonHoldEnded:Connect(function(player: Player)
		local hold = holds[player]
		if hold and hold.Anvil == anvil and hold.EndedAt == nil then
			hold.EndedAt = os.clock()
		end
	end)
	prompt.Triggered:Connect(function(player: Player)
		local hold = holds[player]
		holds[player] = nil
		local need = ForgingConfig.ForgeSeconds - ForgingConfig.TimingToleranceSeconds
		local heldFor = if hold then (hold.EndedAt or os.clock()) - hold.StartedAt else 0
		if hold == nil or hold.Anvil ~= anvil or heldFor < need then
			player:SetAttribute("ForgeResult", "Fail:TooFast")
			return
		end
		local blueprintId, reason = ForgingService.ChooseBlueprint(ForgingService, player)
		if blueprintId == nil then
			player:SetAttribute("ForgeResult", "Fail:" .. reason)
			return
		end
		local ok, forgeReason, _, quality = ForgingService.Forge(ForgingService, player, anvil, blueprintId)
		player:SetAttribute("ForgeResult", if ok then ("Ok:%s:%d"):format(blueprintId, quality :: number) else "Fail:" .. forgeReason)
	end)
end

function ForgingService.Start(self: any)
	for _, instance in CollectionService:GetTagged(ForgingConfig.AnvilTag) do
		setupAnvil(instance)
	end
	CollectionService:GetInstanceAddedSignal(ForgingConfig.AnvilTag):Connect(setupAnvil)
	Players.PlayerRemoving:Connect(function(player)
		holds[player] = nil
		selected[player] = nil
	end)

	-- C→S: (blueprintId) -> (ok, reason) เลือกแปลนที่จะตี
	Net.onInvoke("ForgingSelect", function(player: Player, blueprintId: any): (boolean, string)
		if not Net.Validate.oneOf(blueprintId, ForgingConfig.Blueprints :: any) then
			return false, "InvalidRequest"
		end
		if not ForgingService.IsKnown(self, player, blueprintId) then
			return false, "NotLearned"
		end
		selected[player] = blueprintId
		player:SetAttribute("ForgeSelected", blueprintId)
		return true, "Ok"
	end, { RateLimit = 3, RatePer = 1 })
end

return ForgingService
