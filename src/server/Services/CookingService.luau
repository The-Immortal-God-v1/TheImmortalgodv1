--!strict
-- CookingService: ทำอาหารที่เตา (Part ที่ติด tag Cook_Stove)
--   * กด "ย่างอาหาร" ที่เตา (กดค้าง) = ทำสูตรแรกที่มีวัตถุดิบ (ปลาย่าง → เนื้อย่าง)
--   * Remote CookingCook(recipeId) = เลือกสูตรเอง (ต้องยืนใกล้เตา)
--   * ใช้วัตถุดิบจริง: ลบวัตถุดิบ + เพิ่มอาหารใน Update ครั้งเดียว (ขาดอะไรบอกจำนวน, กระเป๋าเต็มไม่เสียของ)
-- ผลล่าสุดสำหรับ UI: attribute CookResult บน Player เช่น "Ok:GrilledFish" / "Fail:Missing:RawFish:1"

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local GatheringConfig = require(Shared.Config.GatheringConfig)
local InventoryMath = require(Shared.Util.InventoryMath)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)

local CookingService = {
	Priority = 57,
	-- (player, recipeId, outputItemId)
	Cooked = Signal.new(),
}

local lastCook: { [Player]: number } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function nearStove(player: Player): (boolean, string)
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter"
	end
	for _, stove in CollectionService:GetTagged(GatheringConfig.CookingStoveTag) do
		if stove:IsA("BasePart") and stove:IsDescendantOf(workspace) and (stove.Position - root.Position).Magnitude <= GatheringConfig.MaxDistance then
			return true, "Ok"
		end
	end
	return false, "TooFar"
end

-- ทำอาหาร 1 จาน คืน (สำเร็จ, เหตุผล) เหตุผลตอนขาดวัตถุดิบ = "Missing:<itemId>:<จำนวนที่ขาด>"
function CookingService.Cook(_self: any, player: Player, recipeId: string): (boolean, string)
	local recipe = (GatheringConfig.CookingRecipes :: any)[recipeId]
	if recipe == nil then
		return false, "UnknownRecipe"
	end
	local near, reason = nearStove(player)
	if not near then
		return false, reason
	end
	if os.clock() - (lastCook[player] or 0) < GatheringConfig.CookHoldSeconds then
		return false, "Cooldown"
	end

	local failReason = "Ok"
	local updated, updateReason = DataService:UpdateSection(player, "Inventory", function(inventory)
		for itemId, quantity in recipe.Inputs do
			local have = InventoryMath.count(inventory, itemId)
			if have < quantity then
				failReason = ("Missing:%s:%d"):format(itemId, quantity - have)
				return false
			end
		end
		for itemId, quantity in recipe.Inputs do
			InventoryMath.applyRemove(inventory, itemId, quantity)
		end
		local added, addReason = InventoryMath.applyAdd(inventory, recipe.Output, recipe.Quantity)
		if not added then
			failReason = addReason
			return false -- ยกเลิกทั้งหมด วัตถุดิบไม่หาย
		end
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason
	end
	lastCook[player] = os.clock()
	DataService:UpdateSection(player, "Counters", function(counters)
		counters.MealsCooked = (counters.MealsCooked or 0) + 1
		return true
	end)
	CookingService.Cooked:Fire(player, recipeId, recipe.Output)
	return true, "Ok"
end

-- สูตรแรกที่มีวัตถุดิบครบ (ใช้ตอนกด prompt ที่เตา)
function CookingService.FirstAvailableRecipe(_self: any, player: Player): string?
	local inventory = DataService:Get(player, "Inventory")
	if inventory == nil then
		return nil
	end
	for _, recipeId in GatheringConfig.CookingOrder do
		local recipe = (GatheringConfig.CookingRecipes :: any)[recipeId]
		local ok = true
		for itemId, quantity in recipe.Inputs do
			if InventoryMath.count(inventory, itemId) < quantity then
				ok = false
				break
			end
		end
		if ok then
			return recipeId
		end
	end
	return nil
end

local function setupStove(instance: Instance)
	if not instance:IsA("BasePart") or instance:FindFirstChild("CookPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "CookPrompt"
	prompt.ActionText = "ย่างอาหาร"
	prompt.ObjectText = "เตาไฟ"
	prompt.HoldDuration = GatheringConfig.CookHoldSeconds
	prompt.MaxActivationDistance = GatheringConfig.MaxDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = instance
	prompt.Triggered:Connect(function(player: Player)
		local recipeId = CookingService.FirstAvailableRecipe(CookingService, player)
		if recipeId == nil then
			-- บอกว่าขาดอะไรจากสูตรแรก
			local _, reason = CookingService.Cook(CookingService, player, GatheringConfig.CookingOrder[1])
			player:SetAttribute("CookResult", "Fail:" .. reason)
			return
		end
		local ok, reason = CookingService.Cook(CookingService, player, recipeId)
		player:SetAttribute("CookResult", if ok then "Ok:" .. recipeId else "Fail:" .. reason)
	end)
end

function CookingService.Start(self: any)
	for _, instance in CollectionService:GetTagged(GatheringConfig.CookingStoveTag) do
		setupStove(instance)
	end
	CollectionService:GetInstanceAddedSignal(GatheringConfig.CookingStoveTag):Connect(setupStove)

	-- C→S: (recipeId) -> (ok, reason)
	Net.onInvoke("CookingCook", function(player: Player, recipeId: any): (boolean, string)
		if not Net.Validate.oneOf(recipeId, GatheringConfig.CookingRecipes :: any) then
			return false, "InvalidRequest"
		end
		local ok, reason = CookingService.Cook(self, player, recipeId)
		player:SetAttribute("CookResult", if ok then "Ok:" .. recipeId else "Fail:" .. reason)
		return ok, reason
	end, { RateLimit = 3, RatePer = 1 })
end

return CookingService
