--!strict
-- TreasureService: หีบสมบัติ 3 ระดับ (Part tag Treasure_Common / Treasure_Rare / Treasure_Ancient)
--
--   * กดค้าง "เปิดหีบ" (ProximityPrompt ที่ server สร้าง) — ต้องยืนใกล้หีบ, หีบโบราณต้องอยู่ในเขต ForbiddenLand
--   * สุ่มของฝั่ง server ตาม TreasureConfig แล้ว "ตรวจคูลดาวน์ + ให้ของ/เงิน + บันทึกเวลาเปิด" ใน Update เดียว
--     → เปิดซ้อนพร้อมกันได้ของครั้งเดียว, กระเป๋าไม่พอ = ไม่เปิด ไม่เสียคูลดาวน์
--   * คูลดาวน์ต่อคนต่อหีบ เก็บใน Counters["Chest_<ChestId>"] (ไม่หายเมื่อออกจากเกม)
-- ระบบอื่นฟัง TreasureService.Opened(player, tierId, rewards)
-- UI อ่าน attribute บน Player: ChestResult เช่น "Ok:SpiritGrass:3,GoldTael:40" / "Fail:Cooldown:245"

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local CurrencyMath = require(Shared.Util.CurrencyMath)
local InventoryMath = require(Shared.Util.InventoryMath)
local Signal = require(Shared.Util.Signal)
local TreasureConfig = require(Shared.Config.TreasureConfig)
local TreasureMath = require(Shared.Util.TreasureMath)

local DataService = require(script.Parent.DataService)
local Zone = require(script.Parent.Parent.Util.Zone)

local TreasureService = {
	Priority = 63,
	-- (player, tierId, rewards: { { Kind, Id, Amount } })
	Opened = Signal.new(),
}

local chests: { [BasePart]: string } = {} -- part -> tierId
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

local function tierOf(tierId: string): TreasureConfig.Tier
	return (TreasureConfig.Tiers :: any)[tierId]
end

-- คีย์คูลดาวน์ของหีบ (ChestId ที่คนที่ 4 ตั้ง หรือชื่อ Part)
function TreasureService.ChestKey(_self: any, part: BasePart): string
	local attr = part:GetAttribute("ChestId")
	local id: string
	if type(attr) == "string" and string.match(attr, "^[%w_]+$") ~= nil and #attr <= 48 then
		id = attr
	else
		id = (string.gsub(part.Name, "[^%w_]", "_"))
	end
	return TreasureConfig.CounterPrefix .. id
end

-- เหลือคูลดาวน์กี่วินาทีสำหรับผู้เล่นคนนี้ (0 = เปิดได้)
function TreasureService.GetCooldownLeft(self: any, player: Player, part: BasePart): number
	local tierId = chests[part]
	local counters = DataService:Get(player, "Counters")
	if tierId == nil or counters == nil then
		return 0
	end
	return TreasureMath.cooldownLeft(counters[TreasureService.ChestKey(self, part)], tierOf(tierId).CooldownSeconds, os.time())
end

-- เปิดหีบ คืน (สำเร็จ, เหตุผล, ของที่ได้?)
-- เหตุผลตอนติดคูลดาวน์ = "Cooldown:<วินาทีที่เหลือ>"
function TreasureService.Open(self: any, player: Player, part: BasePart): (boolean, string, { TreasureMath.Reward }?)
	local tierId = chests[part]
	if tierId == nil then
		return false, "UnknownChest", nil
	end
	local tier = tierOf(tierId)
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter", nil
	end
	if not part:IsDescendantOf(workspace) or (part.Position - root.Position).Magnitude > TreasureConfig.MaxDistance then
		return false, "TooFar", nil
	end
	if tier.RequiredZoneTag and Zone.find(tier.RequiredZoneTag, part.Position) == nil then
		return false, "NotInRiskZone", nil
	end

	local key = TreasureService.ChestKey(self, part)
	local rewards = TreasureMath.rollLoot(tier, rng)
	local failReason = "Ok"
	local updated, updateReason = DataService:Update(player, { "Inventory", "Currency", "Counters" }, function(d)
		local now = os.time()
		local left = TreasureMath.cooldownLeft(d.Counters[key], tier.CooldownSeconds, now)
		if left > 0 then
			failReason = "Cooldown:" .. left
			return false
		end
		for _, reward in rewards do
			local ok, reason
			if reward.Kind == "Item" then
				ok, reason = InventoryMath.applyAdd(d.Inventory, reward.Id, reward.Amount)
			else
				ok, reason = CurrencyMath.applyAdd(d.Currency, reward.Id, reward.Amount)
			end
			if not ok then
				failReason = reason
				return false -- ยกเลิกทั้งหมด: ไม่ได้ของ ไม่เสียคูลดาวน์
			end
		end
		d.Counters[key] = now
		d.Counters.ChestsOpened = (d.Counters.ChestsOpened or 0) + 1
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason, nil
	end
	TreasureService.Opened:Fire(player, tierId, rewards)
	return true, "Ok", rewards
end

local function describe(rewards: { TreasureMath.Reward }): string
	local parts = {}
	for _, reward in rewards do
		table.insert(parts, ("%s:%d"):format(reward.Id, reward.Amount))
	end
	return table.concat(parts, ",")
end

local function setupChest(tierId: string, instance: Instance)
	if not instance:IsA("BasePart") or chests[instance] then
		return
	end
	local part = instance
	local tier = tierOf(tierId)
	chests[part] = tierId
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TreasurePrompt"
	prompt.ActionText = "เปิดหีบ"
	prompt.ObjectText = tier.Name
	prompt.HoldDuration = tier.HoldSeconds
	prompt.MaxActivationDistance = TreasureConfig.MaxDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(function(player: Player)
		local ok, reason, rewards = TreasureService.Open(TreasureService, player, part)
		player:SetAttribute("ChestResult", if ok and rewards then "Ok:" .. describe(rewards) else "Fail:" .. reason)
	end)
	part.AncestryChanged:Connect(function()
		if not part:IsDescendantOf(game) then
			chests[part] = nil
		end
	end)
end

function TreasureService.Start(_self: any)
	for _, tierId in TreasureConfig.TierOrder do
		local tag = tierOf(tierId).Tag
		for _, instance in CollectionService:GetTagged(tag) do
			setupChest(tierId, instance)
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(instance)
			setupChest(tierId, instance)
		end)
	end
end

return TreasureService
