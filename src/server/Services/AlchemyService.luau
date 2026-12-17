--!strict
-- AlchemyService: ปรุงยาที่เตาหลอมโอสถ (Part tag Alchemy_Furnace) + ผลของยาพิเศษ + เรียนสูตรจากตำรา
--
-- ขั้นตอน (ดูกติกาเต็มใน AlchemyConfig):
--   1. กด "ปรุงยา" ที่เตา = เริ่มสูตรแรกที่รู้และมีวัตถุดิบ (หรือ Remote AlchemyStart(recipeId) เลือกสูตรเอง)
--      วัตถุดิบถูกล็อก (เอาออกจากกระเป๋า) ทันที — 1 คนปรุงได้ 1 เตา, 1 เตาใช้ได้ทีละคน
--   2. ระหว่างปรุง: กด prompt ที่เตา = เติมไฟ / Remote AlchemyAdjust("Stoke" | "Cool")
--   3. หมดเวลา: คุมไฟในช่วงได้ถึงเวลาที่ต้องการ = ได้ยา / ไม่ถึง = Unstable / ไฟถึงจุดไหม้ = Burnt
--   ยกเลิก (AlchemyCancel) / เดินออก / ตาย / ออกจากเกม = ล้มเหลว วัตถุดิบหาย
--   สำเร็จแต่กระเป๋าเต็ม = ยาค้างที่เตา กด prompt หรือ AlchemyClaim เพื่อรับ (หายถ้าออกจากเกม)
-- ยา: ใช้ผ่าน LifeConsume เดิม — service นี้ลงทะเบียนผลพิเศษ (EXP ปราณ/กาย, โบนัสทะลวง, หายล้า/บาดเจ็บ)
-- ตำรา/แปลน (ไอเทมที่มี Teaches): Remote RecipeLearn(itemId) ใช้แล้วเรียนสูตร
--
-- UI อ่าน attribute บน Player: AlchemyRecipe, AlchemyHeat, AlchemyHeatMin, AlchemyHeatMax,
--   AlchemyProgress, AlchemyRequired, AlchemyTimeLeft, AlchemyResult, AlchemyUnclaimed

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local AlchemyConfig = require(Shared.Config.AlchemyConfig)
local AlchemyMath = require(Shared.Util.AlchemyMath)
local CultivationMath = require(Shared.Util.CultivationMath)
local InventoryMath = require(Shared.Util.InventoryMath)
local ItemConfig = require(Shared.Config.ItemConfig)
local MasteryConfig = require(Shared.Config.MasteryConfig)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)
local TableUtil = require(Shared.Util.TableUtil)

local BodyService = require(script.Parent.BodyService)
local CultivationService = require(script.Parent.CultivationService)
local DataService = require(script.Parent.DataService)
local LifeService = require(script.Parent.LifeService)
local MasteryService = require(script.Parent.MasteryService)
local RestService = require(script.Parent.RestService)
local SectService = require(script.Parent.SectService)

type Session = {
	RecipeId: string,
	Furnace: BasePart,
	Heat: number,
	InRange: number,
	Required: number,
	Elapsed: number,
	LastAdjust: number,
}

local AlchemyService = {
	Priority = 61, -- หลัง MasteryService
	-- (player, recipeId, success, reason, quantity)
	Brewed = Signal.new(),
	-- (player, recipeKey) เรียนสูตร/แปลนจากตำรา
	RecipeLearned = Signal.new(),
}

local sessions: { [Player]: Session } = {}
local furnaceOwner: { [BasePart]: Player } = {}
local unclaimed: { [Player]: { ItemId: string, Quantity: number } } = {}
local rng = Random.new()
local PASSIVE = AlchemyConfig.FactionPassive

-- ---------------------------------------------------------------- helpers

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function isMedicineMember(player: Player): boolean
	local sect = SectService:GetSect(player)
	return sect ~= nil and sect.Id == PASSIVE.FactionId
end

local function recipeOf(recipeId: string): AlchemyConfig.Recipe?
	return (AlchemyConfig.Recipes :: any)[recipeId]
end

function AlchemyService.IsKnown(_self: any, player: Player, recipeId: string): boolean
	local recipe = recipeOf(recipeId)
	if recipe == nil then
		return false
	end
	if recipe.Starter then
		return true
	end
	local learned = DataService:Get(player, "LearnedRecipes")
	return learned ~= nil and learned["Alchemy:" .. recipeId] == true
end

-- วัตถุดิบที่ขาด (คืน nil ถ้าครบ)
local function missingInput(inventory: any, recipe: AlchemyConfig.Recipe): string?
	for itemId, quantity in recipe.Inputs do
		local have = InventoryMath.count(inventory, itemId)
		if have < quantity then
			return ("Missing:%s:%d"):format(itemId, quantity - have)
		end
	end
	return nil
end

local function nearestFurnace(player: Player): BasePart?
	local root = rootOf(player)
	if root == nil then
		return nil
	end
	local best, bestDistance = nil, AlchemyConfig.MaxDistance
	for _, part in CollectionService:GetTagged(AlchemyConfig.FurnaceTag) do
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) then
			local distance = (part.Position - root.Position).Magnitude
			if distance <= bestDistance then
				best, bestDistance = part, distance
			end
		end
	end
	return best
end

local function publish(player: Player)
	local session = sessions[player]
	if session then
		local recipe = recipeOf(session.RecipeId) :: AlchemyConfig.Recipe
		player:SetAttribute("AlchemyRecipe", session.RecipeId)
		player:SetAttribute("AlchemyHeat", math.floor(session.Heat + 0.5))
		player:SetAttribute("AlchemyHeatMin", recipe.HeatMin)
		player:SetAttribute("AlchemyHeatMax", recipe.HeatMax)
		player:SetAttribute("AlchemyProgress", math.floor(session.InRange * 10) / 10)
		player:SetAttribute("AlchemyRequired", math.floor(session.Required * 10) / 10)
		player:SetAttribute("AlchemyTimeLeft", math.max(0, math.ceil(AlchemyConfig.DurationSeconds - session.Elapsed)))
	else
		for _, name in { "AlchemyRecipe", "AlchemyHeat", "AlchemyHeatMin", "AlchemyHeatMax", "AlchemyProgress", "AlchemyRequired", "AlchemyTimeLeft" } do
			player:SetAttribute(name, nil)
		end
	end
	local pending = unclaimed[player]
	player:SetAttribute("AlchemyUnclaimed", if pending then ("%s:%d"):format(pending.ItemId, pending.Quantity) else nil)
end

-- ให้ยาเข้ากระเป๋า (ไม่ yield) คืน true ถ้าเข้าแล้ว
local function deliver(player: Player, itemId: string, quantity: number): boolean
	local updated = DataService:UpdateSection(player, "Inventory", function(inventory)
		local ok = InventoryMath.applyAdd(inventory, itemId, quantity)
		return ok
	end)
	return updated
end

-- จบ session (ผลถูกตัดสินแล้ว) วัตถุดิบถูกใช้ไปตั้งแต่ตอนล็อก
local function resolve(player: Player, success: boolean, reason: string)
	local session = sessions[player]
	if session == nil then
		return
	end
	sessions[player] = nil
	if furnaceOwner[session.Furnace] == player then
		furnaceOwner[session.Furnace] = nil
	end
	local recipe = recipeOf(session.RecipeId) :: AlchemyConfig.Recipe
	local quantity = 0
	local result: string
	if success then
		quantity = recipe.Quantity
		local medicine = isMedicineMember(player)
		if medicine and rng:NextNumber() < PASSIVE.ExtraYieldChance then
			quantity += 1
		end
		if deliver(player, recipe.Output, quantity) then
			result = ("Ok:%s:%d"):format(recipe.Output, quantity)
		else
			unclaimed[player] = { ItemId = recipe.Output, Quantity = quantity }
			result = ("Ok:Unclaimed:%s:%d"):format(recipe.Output, quantity)
		end
		DataService:UpdateSection(player, "Counters", function(counters)
			counters.PillsBrewed = (counters.PillsBrewed or 0) + quantity
			return true
		end)
		MasteryService:AddExp(player, "Alchemy", MasteryConfig.Rewards.AlchemySuccess)
		if medicine then
			SectService:AddContribution(player, PASSIVE.ContributionPerSuccess, "alchemy:" .. HttpService:GenerateGUID(false))
		end
	else
		DataService:UpdateSection(player, "Counters", function(counters)
			counters.AlchemyFailed = (counters.AlchemyFailed or 0) + 1
			return true
		end)
		result = "Fail:" .. reason
	end
	player:SetAttribute("AlchemyResult", result)
	publish(player)
	AlchemyService.Brewed:Fire(player, session.RecipeId, success, reason, quantity)
end

-- ---------------------------------------------------------------- public API

-- เริ่มปรุงที่เตานี้ คืน (สำเร็จ, เหตุผล)
function AlchemyService.Brew(self: any, player: Player, furnace: BasePart?, recipeId: string): (boolean, string)
	if not DataService:IsLoaded(player) then
		return false, "NotLoaded"
	end
	local recipe = recipeOf(recipeId)
	if recipe == nil then
		return false, "UnknownRecipe"
	end
	if sessions[player] then
		return false, "AlreadyBrewing"
	end
	if unclaimed[player] then
		return false, "ClaimFirst"
	end
	if not AlchemyService.IsKnown(self, player, recipeId) then
		return false, "NotLearned"
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter"
	end
	if furnace == nil or not furnace:IsDescendantOf(workspace) or (furnace.Position - root.Position).Magnitude > AlchemyConfig.MaxDistance then
		return false, "TooFar"
	end
	if furnaceOwner[furnace] and furnaceOwner[furnace] ~= player then
		return false, "FurnaceBusy"
	end
	if LifeService:GetActivity(player) == "Combat" then
		return false, "InCombat"
	end

	-- ล็อกวัตถุดิบ: ต้องมีครบ และต้องมีที่ว่างพอใส่ยาที่อาจได้ (รวมเม็ดโบนัส)
	local failReason = "Ok"
	local maxYield = recipe.Quantity + (if isMedicineMember(player) then 1 else 0)
	local updated, updateReason = DataService:UpdateSection(player, "Inventory", function(inventory)
		local missing = missingInput(inventory, recipe)
		if missing then
			failReason = missing
			return false
		end
		for itemId, quantity in recipe.Inputs do
			InventoryMath.applyRemove(inventory, itemId, quantity)
		end
		local probe = TableUtil.deepCopy(inventory)
		local canAdd, addReason = InventoryMath.canAdd(probe, recipe.Output, maxYield)
		if not canAdd then
			failReason = addReason
			return false
		end
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason
	end

	local factionMultiplier = if isMedicineMember(player) then PASSIVE.RequiredSecondsMultiplier else 1
	sessions[player] = {
		RecipeId = recipeId,
		Furnace = furnace,
		Heat = AlchemyConfig.HeatStart,
		InRange = 0,
		Required = AlchemyMath.requiredSeconds(MasteryService:GetMultiplier(player, "Alchemy"), factionMultiplier),
		Elapsed = 0,
		LastAdjust = 0,
	}
	furnaceOwner[furnace] = player
	player:SetAttribute("AlchemyResult", "Brewing")
	publish(player)
	return true, "Brewing"
end

-- เติมไฟ / ลดไฟ คืน (สำเร็จ, เหตุผล)
function AlchemyService.Adjust(_self: any, player: Player, direction: "Stoke" | "Cool"): (boolean, string)
	local session = sessions[player]
	if session == nil then
		return false, "NotBrewing"
	end
	if os.clock() - session.LastAdjust < AlchemyConfig.AdjustCooldownSeconds then
		return false, "Cooldown"
	end
	session.LastAdjust = os.clock()
	session.Heat = AlchemyMath.adjust(session.Heat, direction)
	if session.Heat >= AlchemyConfig.BurnHeat then
		resolve(player, false, "Burnt")
		return true, "Burnt"
	end
	publish(player)
	return true, "Ok"
end

function AlchemyService.Cancel(_self: any, player: Player): (boolean, string)
	if sessions[player] == nil then
		return false, "NotBrewing"
	end
	resolve(player, false, "Cancelled")
	return true, "Ok"
end

-- รับยาที่ค้างที่เตา (กระเป๋าเต็มตอนปรุงเสร็จ)
function AlchemyService.Claim(_self: any, player: Player): (boolean, string)
	local pending = unclaimed[player]
	if pending == nil then
		return false, "NothingToClaim"
	end
	if not deliver(player, pending.ItemId, pending.Quantity) then
		return false, "InventoryFull"
	end
	unclaimed[player] = nil
	player:SetAttribute("AlchemyResult", ("Ok:%s:%d"):format(pending.ItemId, pending.Quantity))
	publish(player)
	return true, "Ok"
end

function AlchemyService.IsBrewing(_self: any, player: Player): boolean
	return sessions[player] ~= nil
end

-- สูตรแรกที่รู้และมีวัตถุดิบ (ใช้ตอนกด prompt ที่เตา) คืน (recipeId?, เหตุผลถ้าไม่มี)
function AlchemyService.FirstAvailableRecipe(self: any, player: Player): (string?, string)
	local inventory = DataService:Get(player, "Inventory")
	if inventory == nil then
		return nil, "NotLoaded"
	end
	local firstMissing: string? = nil
	for _, recipeId in AlchemyConfig.Order do
		if AlchemyService.IsKnown(self, player, recipeId) then
			local missing = missingInput(inventory, recipeOf(recipeId) :: AlchemyConfig.Recipe)
			if missing == nil then
				return recipeId, "Ok"
			end
			firstMissing = firstMissing or missing
		end
	end
	return nil, firstMissing or "NotLearned"
end

-- ใช้ตำรา/แปลน (ไอเทมที่มี Teaches) เพื่อเรียนสูตร คืน (สำเร็จ, เหตุผล, คีย์สูตร?)
function AlchemyService.LearnFromItem(_self: any, player: Player, itemId: string): (boolean, string, string?)
	local def = ItemConfig.get(itemId)
	if def == nil or def.Teaches == nil then
		return false, "NotLearnable", nil
	end
	local key = def.Teaches :: string
	local failReason = "Ok"
	local updated, updateReason = DataService:Update(player, { "Inventory", "LearnedRecipes" }, function(d)
		if d.LearnedRecipes[key] then
			failReason = "AlreadyKnown"
			return false
		end
		local removed, removeReason = InventoryMath.applyRemove(d.Inventory, itemId, 1)
		if not removed then
			failReason = removeReason
			return false
		end
		d.LearnedRecipes[key] = true
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason, nil
	end
	AlchemyService.RecipeLearned:Fire(player, key)
	return true, "Ok", key
end

-- ---------------------------------------------------------------- ผลพิเศษของยา (ผ่าน LifeConsume)

local function bodyExpFull(player: Player): boolean
	local body = DataService:Get(player, "BodyCultivation")
	return body ~= nil and CultivationMath.isExpFull(body)
end

local function isInjured(player: Player): boolean
	local life = DataService:Get(player, "Life")
	return life ~= nil and life.InjuryUntil > os.time()
end

local function hasSpecial(effect: any): boolean
	return effect.QiExp ~= nil
		or effect.BodyExp ~= nil
		or effect.BreakthroughBonus ~= nil
		or effect.ClearOvertraining == true
		or effect.ClearInjury == true
end

local specialHandler: LifeService.SpecialEffectHandler = {
	Check = function(player: Player, effect: any): (boolean, string?)
		if not hasSpecial(effect) then
			return false, nil
		end
		local reason: string? = "NoEffect"
		if effect.QiExp then
			if not CultivationService:IsExpFull(player) then
				return true, nil
			end
			reason = "ExpFull"
		end
		if effect.BodyExp then
			if not bodyExpFull(player) then
				return true, nil
			end
			reason = "ExpFull"
		end
		if effect.BreakthroughBonus then
			if CultivationService:GetBreakthroughBonus(player) < effect.BreakthroughBonus then
				return true, nil
			end
			reason = "AlreadyActive"
		end
		if effect.ClearOvertraining and BodyService:IsOvertrained(player) then
			return true, nil
		end
		if effect.ClearInjury and isInjured(player) then
			return true, nil
		end
		return false, reason
	end,
	Apply = function(player: Player, effect: any)
		local strength = if isMedicineMember(player) then PASSIVE.PillStrengthMultiplier else 1
		if effect.QiExp then
			CultivationService:GrantPillExp(player, effect.QiExp * strength)
		end
		if effect.BodyExp then
			BodyService:GrantPillExp(player, effect.BodyExp * strength)
		end
		if effect.BreakthroughBonus then
			CultivationService:AddBreakthroughBonus(player, effect.BreakthroughBonus, effect.BreakthroughBonusSeconds or 600)
		end
		if effect.ClearOvertraining then
			BodyService:ClearOvertraining(player)
		end
		if effect.ClearInjury then
			RestService:ClearInjury(player)
		end
	end,
}

-- ---------------------------------------------------------------- lifecycle

local function setupFurnace(instance: Instance)
	if not instance:IsA("BasePart") or instance:FindFirstChild("AlchemyPrompt") then
		return
	end
	local furnace = instance
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "AlchemyPrompt"
	prompt.ActionText = "ปรุงยา / เติมไฟ"
	prompt.ObjectText = "เตาหลอมโอสถ"
	prompt.MaxActivationDistance = AlchemyConfig.MaxDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = furnace
	prompt.Triggered:Connect(function(player: Player)
		if sessions[player] then
			AlchemyService.Adjust(AlchemyService, player, "Stoke")
			return
		end
		if unclaimed[player] then
			local ok, reason = AlchemyService.Claim(AlchemyService, player)
			if not ok then
				player:SetAttribute("AlchemyResult", "Fail:" .. reason)
			end
			return
		end
		local recipeId, reason = AlchemyService.FirstAvailableRecipe(AlchemyService, player)
		if recipeId == nil then
			player:SetAttribute("AlchemyResult", "Fail:" .. reason)
			return
		end
		local ok, startReason = AlchemyService.Brew(AlchemyService, player, furnace, recipeId)
		if not ok then
			player:SetAttribute("AlchemyResult", "Fail:" .. startReason)
		end
	end)
end

local function tick(dt: number)
	for player, session in sessions do
		local root = rootOf(player)
		if root == nil or not session.Furnace:IsDescendantOf(workspace) or (session.Furnace.Position - root.Position).Magnitude > AlchemyConfig.MaxMoveDistance then
			resolve(player, false, "Cancelled")
			continue
		end
		session.Heat = AlchemyMath.stepHeat(session.Heat, dt, rng:NextNumber(-1, 1))
		session.Elapsed += dt
		if session.Heat >= AlchemyConfig.BurnHeat then
			resolve(player, false, "Burnt")
			continue
		end
		local recipe = recipeOf(session.RecipeId) :: AlchemyConfig.Recipe
		if AlchemyMath.inRange(session.Heat, recipe.HeatMin, recipe.HeatMax) then
			session.InRange += dt
		end
		if session.Elapsed >= AlchemyConfig.DurationSeconds then
			local success, reason = AlchemyMath.evaluate(session.InRange, session.Required, false)
			resolve(player, success, reason)
		else
			publish(player)
		end
	end
end

function AlchemyService.Init(_self: any)
	LifeService:SetSpecialEffectHandler(specialHandler)
end

function AlchemyService.Start(self: any)
	for _, instance in CollectionService:GetTagged(AlchemyConfig.FurnaceTag) do
		setupFurnace(instance)
	end
	CollectionService:GetInstanceAddedSignal(AlchemyConfig.FurnaceTag):Connect(setupFurnace)

	Players.PlayerRemoving:Connect(function(player)
		local session = sessions[player]
		if session and furnaceOwner[session.Furnace] == player then
			furnaceOwner[session.Furnace] = nil
		end
		sessions[player] = nil -- ออกจากเกมระหว่างปรุง = วัตถุดิบหาย (ล็อกไปแล้ว)
		unclaimed[player] = nil
	end)

	-- C→S: (recipeId) -> (ok, reason) ปรุงสูตรที่เลือกที่เตาที่ใกล้ที่สุด
	Net.onInvoke("AlchemyStart", function(player: Player, recipeId: any): (boolean, string)
		if not Net.Validate.oneOf(recipeId, AlchemyConfig.Recipes :: any) then
			return false, "InvalidRequest"
		end
		local ok, reason = AlchemyService.Brew(self, player, nearestFurnace(player), recipeId)
		if not ok then
			player:SetAttribute("AlchemyResult", "Fail:" .. reason)
		end
		return ok, reason
	end, { RateLimit = 2, RatePer = 1 })

	-- C→S: ("Stoke" | "Cool") -> (ok, reason)
	Net.onInvoke("AlchemyAdjust", function(player: Player, direction: any): (boolean, string)
		if direction ~= "Stoke" and direction ~= "Cool" then
			return false, "InvalidRequest"
		end
		return AlchemyService.Adjust(self, player, direction)
	end, { RateLimit = 8, RatePer = 1 })

	Net.onInvoke("AlchemyCancel", function(player: Player): (boolean, string)
		return AlchemyService.Cancel(self, player)
	end, { RateLimit = 2, RatePer = 1 })

	Net.onInvoke("AlchemyClaim", function(player: Player): (boolean, string)
		return AlchemyService.Claim(self, player)
	end, { RateLimit = 2, RatePer = 1 })

	-- C→S: (itemId) -> (ok, reason, recipeKey?) ใช้ตำรา/แปลนเพื่อเรียนสูตร
	Net.onInvoke("RecipeLearn", function(player: Player, itemId: any): (boolean, string, string?)
		if not Net.Validate.id(itemId) then
			return false, "InvalidRequest", nil
		end
		return AlchemyService.LearnFromItem(self, player, itemId)
	end, { RateLimit = 2, RatePer = 1 })

	task.spawn(function()
		while true do
			local dt = task.wait(AlchemyConfig.TickSeconds)
			tick(dt)
		end
	end)
end

return AlchemyService
