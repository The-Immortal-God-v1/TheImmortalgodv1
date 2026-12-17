--!strict
-- DeathService: ผู้เล่นตาย → เสียของตามกติกา Karma แล้วของที่เสียตกเป็นถุงให้เก็บ
--
-- กติกา (ทีมตกลงแล้ว):
--   * เสียเฉพาะไอเทมที่ซ้อนได้และไม่ได้ใส่ 5% / 15% (ชื่อแดง) / 25% (ค่าหัวสูง) ปัดลง
--   * ไม่เสียสกิล คุณสมบัติ ขั้นพลัง เงิน ของชิ้นเดียว และของที่ใส่อยู่
--   * ตายในดวลที่ยินยอม = ไม่เสียอะไร
--   * ถุง: ตายจาก PvP คนฆ่าเก็บได้คนเดียวช่วงแรก แล้วใครก็เก็บได้ / ตายจาก PvE เจ้าของเก็บคืนได้คนเดียว
--   * ถุงหายเมื่อหมดเวลา ของในถุงเก็บได้ครั้งเดียว ไม่มีของซ้ำ (ถุงอยู่แค่ในเซิร์ฟเวอร์นี้ ไม่ถูกเซฟ)
-- จุดเกิดใหม่และอาการบาดเจ็บหลังตายเป็นงานของระบบชีวิต (คนที่ 2)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local InventoryMath = require(Shared.Util.InventoryMath)
local ItemConfig = require(Shared.Config.ItemConfig)
local KarmaConfig = require(Shared.Config.KarmaConfig)
local KarmaMath = require(Shared.Util.KarmaMath)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)
local KarmaService = require(script.Parent.KarmaService)
local Proximity = require(script.Parent.Parent.Util.Proximity)

type Bag = {
	Part: BasePart,
	Items: { KarmaMath.LossEntry },
	OwnerUserId: number,
	KillerUserId: number?, -- nil = ตายจาก PvE
	CreatedAt: number, -- os.clock()
}

local DeathService = {
	Priority = 40,
	-- (victim, killer: Player?, kind: KillKind?, lostItems) ยิงหลังจัดการการตายเสร็จ
	PlayerDied = Signal.new(),
}

local bags: { [BasePart]: Bag } = {}
local handling: { [Player]: boolean } = {}

local function bagFolder(): Folder
	local existing = workspace:FindFirstChild(KarmaConfig.LootBag.FolderName)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = KarmaConfig.LootBag.FolderName
	folder.Parent = workspace
	return folder
end

local function destroyBag(part: BasePart)
	bags[part] = nil
	if part.Parent then
		part:Destroy()
	end
end

-- ใครเก็บถุงนี้ได้ตอนนี้
local function canClaim(bag: Bag, player: Player): (boolean, string)
	if bag.KillerUserId == nil then
		return player.UserId == bag.OwnerUserId, "OwnerOnly"
	end
	if os.clock() - bag.CreatedAt < KarmaConfig.LootBag.KillerPrioritySeconds then
		return player.UserId == bag.KillerUserId, "KillerPriority"
	end
	return true, "Ok"
end

-- เก็บของจากถุง: ใส่เท่าที่กระเป๋ารับได้ ที่เหลืออยู่ในถุงต่อ
function DeathService.ClaimBag(_self: any, player: Player, part: BasePart): (boolean, string)
	local bag = bags[part]
	if bag == nil then
		return false, "Gone"
	end
	local allowed, reason = canClaim(bag, player)
	if not allowed then
		return false, reason
	end
	local position = Proximity.rootPosition(player)
	if position == nil then
		return false, "NoCharacter"
	end
	if (position - part.Position).Magnitude > KarmaConfig.LootBag.MaxDistance then
		return false, "TooFar"
	end

	-- คำนวณและ commit ใน Update เดียว ไม่มี yield คั่น จึงไม่มีการเก็บซ้อน
	local remaining: { KarmaMath.LossEntry } = {}
	local tookAny = false
	local updated, updateReason = DataService:UpdateSection(player, "Inventory", function(inventory)
		for _, entry in bag.Items do
			local take = entry.Quantity
			while take > 0 and not InventoryMath.canAdd(inventory, entry.ItemId, take) do
				take -= 1
			end
			if take > 0 then
				InventoryMath.applyAdd(inventory, entry.ItemId, take)
				tookAny = true
			end
			if entry.Quantity - take > 0 then
				table.insert(remaining, { ItemId = entry.ItemId, Quantity = entry.Quantity - take })
			end
		end
		return tookAny
	end)

	if not updated then
		return false, if updateReason == "Aborted" then "InventoryFull" else updateReason
	end
	bag.Items = remaining
	if #remaining == 0 then
		destroyBag(part)
	end
	return true, "Ok"
end

local function spawnBag(victim: Player, killer: Player?, items: { KarmaMath.LossEntry }, position: Vector3)
	local part = Instance.new("Part")
	part.Name = "LootBag_" .. victim.Name
	part.Size = Vector3.new(1.5, 1.5, 1.5)
	part.Shape = Enum.PartType.Ball
	part.Color = Color3.fromRGB(150, 110, 60)
	part.Material = Enum.Material.Fabric
	part.Anchored = true
	part.CanCollide = false
	part.Position = position
	part:SetAttribute("Owner", victim.UserId)
	part:SetAttribute("Killer", if killer then killer.UserId else 0)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "เก็บของ"
	prompt.ObjectText = "ถุงของของ " .. victim.DisplayName
	prompt.MaxActivationDistance = KarmaConfig.LootBag.MaxDistance
	prompt.HoldDuration = 0.5
	prompt.RequiresLineOfSight = false
	prompt.Parent = part

	bags[part] = {
		Part = part,
		Items = items,
		OwnerUserId = victim.UserId,
		KillerUserId = if killer then killer.UserId else nil,
		CreatedAt = os.clock(),
	}

	prompt.Triggered:Connect(function(player: Player)
		DeathService.ClaimBag(DeathService, player, part)
	end)

	part.Parent = bagFolder()
	task.delay(KarmaConfig.LootBag.LifetimeSeconds, function()
		if bags[part] then
			destroyBag(part)
		end
	end)
end

-- จัดการการตายของผู้เล่น 1 ครั้ง (เรียกจาก Humanoid.Died หรือจากระบบทดสอบ)
function DeathService.HandleDeath(_self: any, victim: Player, position: Vector3?): { KarmaMath.LossEntry }
	if handling[victim] then
		return {}
	end
	handling[victim] = true

	local context = KarmaService:GetDeathContext(victim)
	local lost: { KarmaMath.LossEntry } = {}

	if not context.IsDuel then
		local karma = DataService:Get(victim, "Karma")
		local fraction = if karma then KarmaMath.deathLossFraction(karma) else KarmaConfig.DeathLoss.Normal
		DataService:UpdateSection(victim, "Inventory", function(inventory)
			lost = KarmaMath.computeDeathLoss(inventory.Slots, fraction)
			for _, entry in lost do
				InventoryMath.applyRemove(inventory, entry.ItemId, entry.Quantity)
			end
			return #lost > 0
		end)
	end

	local kind = KarmaService:ApplyDeathOutcome(victim, context)
	if #lost > 0 then
		spawnBag(victim, context.Killer, lost, position or Vector3.zero)
	end
	DeathService.PlayerDied:Fire(victim, context.Killer, kind, lost)
	handling[victim] = nil
	return lost
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid == nil or not humanoid:IsA("Humanoid") then
		return
	end
	humanoid.Died:Connect(function()
		local root = character:FindFirstChild("HumanoidRootPart")
		local position = if root and root:IsA("BasePart") then root.Position else nil
		DeathService.HandleDeath(DeathService, player, position)
	end)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

function DeathService.Start(_self: any)
	-- ตรวจว่ามีไอเทมที่ถุงต้องใช้จริง (กัน config ผิด)
	assert(ItemConfig.Items ~= nil, "[DeathService] ไม่มี ItemConfig")
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		handling[player] = nil
	end)
end

return DeathService
