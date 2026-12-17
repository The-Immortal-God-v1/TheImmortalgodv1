--!strict
-- FishingService: ตกปลา (Part ที่ติด tag Fishing_Spot)
--   1. กด "ตกปลา" (ProximityPrompt) → รอปลากินเบ็ด (สุ่มเวลาฝั่ง server)
--   2. ปลากิน: attribute FishingState = "Bite" → ต้องกด "ตกปลา" อีกครั้ง (หรือ Remote FishingReel) ภายใน 1.5 วิ
--   3. ดึงทัน = ได้ปลา 1 ตัว / กดก่อนปลากิน หรือช้าไป = ปลาหลุด
-- เวลาทั้งหมดนับฝั่ง server, ได้ของครั้งเดียวต่อรอบ, ขยับออก/ตาย = เลิกตก
-- UI อ่าน attribute บน Player: FishingState ("Waiting" / "Bite" / nil), FishingResult

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local GatheringConfig = require(Shared.Config.GatheringConfig)
local InventoryMath = require(Shared.Util.InventoryMath)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)
local JobsService = require(script.Parent.JobsService)
local LifeService = require(script.Parent.LifeService)

type Session = {
	State: "Waiting" | "Bite",
	BiteAt: number, -- os.clock()
	Spot: BasePart,
	Position: Vector3,
}

local FishingService = {
	Priority = 56,
	-- (player, itemId)
	Caught = Signal.new(),
}

local FISHING = GatheringConfig.Fishing
local sessions: { [Player]: Session } = {}
local rng = Random.new()

local TOTAL_WEIGHT = 0
for _, entry in FISHING.Catches do
	TOTAL_WEIGHT += entry.Weight
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function endSession(player: Player, result: string)
	sessions[player] = nil
	player:SetAttribute("FishingState", nil)
	player:SetAttribute("FishingResult", result)
end

local function rollCatch(): string
	local roll = rng:NextInteger(1, TOTAL_WEIGHT)
	for _, entry in FISHING.Catches do
		if roll <= entry.Weight then
			return entry.ItemId
		end
		roll -= entry.Weight
	end
	return FISHING.Catches[1].ItemId
end

function FishingService.IsFishing(_self: any, player: Player): boolean
	return sessions[player] ~= nil
end

-- เริ่มตกปลาที่จุดนี้ คืน (สำเร็จ, เหตุผล)
function FishingService.StartFishing(_self: any, player: Player, spot: BasePart): (boolean, string)
	if not DataService:IsLoaded(player) then
		return false, "NotLoaded"
	end
	if sessions[player] then
		return false, "AlreadyFishing"
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter"
	end
	if (spot.Position - root.Position).Magnitude > GatheringConfig.MaxDistance then
		return false, "TooFar"
	end
	if LifeService:GetActivity(player) == "Combat" then
		return false, "InCombat"
	end
	if JobsService:GetActiveJob(player) then
		return false, "Working"
	end
	sessions[player] = {
		State = "Waiting",
		BiteAt = os.clock() + rng:NextNumber(FISHING.BiteDelayMin, FISHING.BiteDelayMax),
		Spot = spot,
		Position = root.Position,
	}
	player:SetAttribute("FishingState", "Waiting")
	player:SetAttribute("FishingResult", "Casting")
	return true, "Casting"
end

-- ดึงเบ็ด คืน (ได้ปลาไหม, เหตุผล, itemId?)
function FishingService.Reel(_self: any, player: Player): (boolean, string, string?)
	local session = sessions[player]
	if session == nil then
		return false, "NotFishing", nil
	end
	if session.State == "Waiting" then
		endSession(player, "Fail:TooEarly")
		return false, "TooEarly", nil
	end
	if os.clock() > session.BiteAt + FISHING.ReelWindowSeconds then
		endSession(player, "Fail:Missed")
		return false, "Missed", nil
	end

	local itemId = rollCatch()
	local failReason = "Ok"
	local updated, updateReason = DataService:UpdateSection(player, "Inventory", function(inventory)
		local ok, reason = InventoryMath.applyAdd(inventory, itemId, 1)
		failReason = reason
		return ok
	end)
	if not updated then
		local reason = if updateReason == "Aborted" then failReason else updateReason
		endSession(player, "Fail:" .. reason)
		return false, reason, nil
	end
	DataService:UpdateSection(player, "Counters", function(counters)
		counters.FishCaught = (counters.FishCaught or 0) + 1
		return true
	end)
	endSession(player, "Ok:" .. itemId)
	FishingService.Caught:Fire(player, itemId)
	return true, "Ok", itemId
end

local function setupSpot(instance: Instance)
	if not instance:IsA("BasePart") or instance:FindFirstChild("FishingPrompt") then
		return
	end
	local spot = instance
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "FishingPrompt"
	prompt.ActionText = "ตกปลา / ดึงเบ็ด"
	prompt.ObjectText = "บ่อปลา"
	prompt.MaxActivationDistance = GatheringConfig.MaxDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = spot
	prompt.Triggered:Connect(function(player: Player)
		-- กดครั้งแรก = เหวี่ยงเบ็ด, กดระหว่างตก = ดึงเบ็ด
		if sessions[player] then
			FishingService.Reel(FishingService, player)
		else
			local ok, reason = FishingService.StartFishing(FishingService, player, spot)
			if not ok then
				player:SetAttribute("FishingResult", "Fail:" .. reason)
			end
		end
	end)
end

function FishingService.Start(self: any)
	for _, instance in CollectionService:GetTagged(FISHING.Tag) do
		setupSpot(instance)
	end
	CollectionService:GetInstanceAddedSignal(FISHING.Tag):Connect(setupSpot)
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)

	-- C→S: () -> (caught, reason, itemId?) ดึงเบ็ด (ปุ่มบน UI/มือถือ)
	Net.onInvoke("FishingReel", function(player: Player): (boolean, string, string?)
		return FishingService.Reel(self, player)
	end, { RateLimit = 4, RatePer = 1 })

	-- ปลากิน / หมดจังหวะ / ขยับออก / ตาย
	task.spawn(function()
		while true do
			task.wait(0.1)
			local now = os.clock()
			for player, session in sessions do
				local root = rootOf(player)
				if root == nil or (root.Position - session.Position).Magnitude > FISHING.MaxMoveDistance or session.Spot.Parent == nil then
					endSession(player, "Fail:Cancelled")
				elseif session.State == "Waiting" and now >= session.BiteAt then
					session.State = "Bite"
					player:SetAttribute("FishingState", "Bite")
				elseif session.State == "Bite" and now > session.BiteAt + FISHING.ReelWindowSeconds then
					endSession(player, "Fail:Missed")
				end
			end
		end
	end)
end

return FishingService
