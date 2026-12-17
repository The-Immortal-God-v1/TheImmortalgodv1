--!strict
-- HuntingService: สัตว์ทั่วไป (ไก่ป่า, กระต่ายป่า) — เกิด/เดินเล่น/หนี และให้เนื้อดิบ
--
-- เกิด: Part เขตเกิด tag Hunt_Chicken / Hunt_Rabbit (กติกาใน HuntingConfig) server สร้างและควบคุมเองทั้งหมด
-- AI (ทุก 0.3 วิ): ยืนนิ่ง → เดินเล่นในเขต → หนีเมื่อผู้เล่นเข้าใกล้ (อยู่ในเขตเสมอ)
-- ได้เนื้อ:
--   1. จับ: กดค้าง "จับ" ที่ตัวสัตว์ (ต้องไล่ให้ทัน) → เนื้อเข้ากระเป๋าทันที, กระเป๋าเต็ม = จับไม่ได้ สัตว์ไม่หาย
--   2. ฆ่า (ระบบต่อสู้ของคนที่ 3):
--        HuntingService:DamageCreature(player, creatureModel, amount) -- HP ฝั่ง server, ตรวจระยะ
--        HuntingService:IsCreature(model) / GetCreatureInfo(model)
--      ตาย → เป็นซาก กด "เก็บเนื้อ" (ช่วงแรกเฉพาะคนที่ทำดาเมจมากสุด) ซากหายตามเวลา
-- ได้ Mastery Hunting + Counters.CreaturesHunted
-- ทดสอบ: SetSpawningEnabled(false) / SpawnCreature(speciesId, position, area?) / DespawnAll()

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local HuntingConfig = require(Shared.Config.HuntingConfig)
local InventoryMath = require(Shared.Util.InventoryMath)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)
local MasteryService = require(script.Parent.MasteryService)
local Zone = require(script.Parent.Parent.Util.Zone)

type State = "Idle" | "Wander" | "Flee" | "Dead"

type Creature = {
	Id: string,
	SpeciesId: string,
	Def: HuntingConfig.Species,
	Model: Model,
	Root: BasePart,
	Humanoid: Humanoid,
	Area: BasePart?,
	Home: Vector3,
	HP: number,
	State: State,
	NextActionAt: number,
	Target: Vector3?,
	Damage: { [Player]: number },
	-- ซาก
	DiedAt: number,
	Owner: Player?,
	Meat: number,
	Claimed: boolean,
}

local HuntingService = {
	Priority = 64, -- หลัง MasteryService
	-- (player, speciesId, method: "Catch" | "Kill", meat)
	Hunted = Signal.new(),
	-- (speciesId, ownerPlayer?) สัตว์ตาย (กลายเป็นซาก)
	Killed = Signal.new(),
}

local creatures: { [Model]: Creature } = {}
local areaNextSpawn: { [BasePart]: number } = {}
local spawningEnabled = true
local folder: Folder? = nil
local rng = Random.new()

-- ---------------------------------------------------------------- helpers

local function speciesOf(id: string): HuntingConfig.Species
	return (HuntingConfig.Species :: any)[id]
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

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function getFolder(): Folder
	if folder == nil or folder.Parent == nil then
		local f = workspace:FindFirstChild("Creatures")
		if f == nil or not f:IsA("Folder") then
			f = Instance.new("Folder")
			f.Name = "Creatures"
			f.Parent = workspace
		end
		folder = f :: Folder
	end
	return folder :: Folder
end

-- จุดสุ่มในเขต (บนพื้น) หรือรอบจุดเกิดถ้าไม่มีเขต
local function groundAt(position: Vector3, ignore: { Instance }): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local result = workspace:Raycast(position + Vector3.new(0, 30, 0), Vector3.new(0, -80, 0), params)
	return if result then result.Position else position
end

local function randomPointIn(area: BasePart?, home: Vector3): Vector3
	if area then
		local half = area.Size / 2
		local localPoint = Vector3.new(rng:NextNumber(-half.X + 1, half.X - 1), 0, rng:NextNumber(-half.Z + 1, half.Z - 1))
		local world = area.CFrame:PointToWorldSpace(localPoint)
		return groundAt(world, { getFolder(), area })
	end
	local angle = rng:NextNumber(0, math.pi * 2)
	return home + Vector3.new(math.cos(angle), 0, math.sin(angle)) * rng:NextNumber(4, 12)
end

-- จำกัดจุดให้อยู่ในเขต (แกน X/Z ของ Part)
local function clampToArea(area: BasePart?, point: Vector3): Vector3
	if area == nil then
		return point
	end
	local half = area.Size / 2
	local rel = area.CFrame:PointToObjectSpace(point)
	local clamped = Vector3.new(math.clamp(rel.X, -half.X + 1, half.X - 1), rel.Y, math.clamp(rel.Z, -half.Z + 1, half.Z - 1))
	return (area.CFrame:PointToWorldSpace(clamped))
end

local function aliveCountIn(area: BasePart): number
	local n = 0
	for _, c in creatures do
		if c.Area == area and c.State ~= "Dead" then
			n += 1
		end
	end
	return n
end

local function totalCount(): number
	local n = 0
	for _ in creatures do
		n += 1
	end
	return n
end

local function scheduleRespawn(c: Creature)
	if c.Area then
		areaNextSpawn[c.Area] = math.max(areaNextSpawn[c.Area] or 0, os.clock() + c.Def.RespawnSeconds)
	end
end

local function despawn(c: Creature)
	creatures[c.Model] = nil
	c.Model:Destroy()
end

local function rollMeat(player: Player?, def: HuntingConfig.Species): number
	local meat = rng:NextInteger(def.MeatMin, def.MeatMax)
	if player then
		-- โบนัส Mastery: โอกาส (ตัวคูณ-1) ได้เนื้อเพิ่ม 1
		local bonus = MasteryService:GetMultiplier(player, "Hunting") - 1
		if rng:NextNumber() < bonus then
			meat += 1
		end
	end
	return meat
end

-- ให้เนื้อเข้ากระเป๋า + ตัวนับ (ไม่ yield) คืน (สำเร็จ, เหตุผล)
local function giveMeat(player: Player, amount: number): (boolean, string)
	local failReason = "Ok"
	local updated, updateReason = DataService:Update(player, { "Inventory", "Counters" }, function(d)
		local ok, reason = InventoryMath.applyAdd(d.Inventory, HuntingConfig.MeatItemId, amount)
		if not ok then
			failReason = reason
			return false
		end
		d.Counters.CreaturesHunted = (d.Counters.CreaturesHunted or 0) + 1
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason
	end
	MasteryService:AddExp(player, "Hunting", HuntingConfig.MasteryExp)
	return true, "Ok"
end

local function setHumanoidHealth(c: Creature)
	c.Humanoid.Health = math.max(c.HP, 0.01) -- ไม่ให้ Humanoid ตายเอง (ซากจัดการโดย service)
	c.Model:SetAttribute("HP", math.max(0, math.floor(c.HP)))
end

-- ---------------------------------------------------------------- สร้างตัวสัตว์

local function buildModel(def: HuntingConfig.Species, speciesId: string, position: Vector3): (Model, BasePart, Humanoid)
	local model = Instance.new("Model")
	model.Name = "Creature_" .. speciesId

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = def.BodySize
	root.Color = def.BodyColor
	root.Material = Enum.Material.SmoothPlastic
	root.CanCollide = true
	root.CFrame = CFrame.new(position + Vector3.new(0, def.BodySize.Y / 2 + 0.1, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	root.Parent = model

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = def.HeadSize
	head.Color = def.HeadColor
	head.Material = Enum.Material.SmoothPlastic
	head.CanCollide = false
	head.Massless = true
	head.CFrame = root.CFrame * CFrame.new(0, def.BodySize.Y / 2, -def.BodySize.Z / 2)
	head.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = root

	local humanoid = Instance.new("Humanoid")
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.HipHeight = 0.1
	humanoid.MaxHealth = def.MaxHealth
	humanoid.Health = def.MaxHealth
	humanoid.WalkSpeed = def.WalkSpeed
	humanoid.DisplayName = def.DisplayName
	humanoid.NameDisplayDistance = 30
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.DisplayWhenDamaged
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	humanoid.Parent = model

	model.PrimaryPart = root
	model:SetAttribute("CreatureSpecies", speciesId)
	model:SetAttribute("MaxHP", def.MaxHealth)
	model:SetAttribute("HP", def.MaxHealth)
	return model, root, humanoid
end

local function onCatchPrompt(model: Model, player: Player)
	local ok, reason = HuntingService.Catch(HuntingService, player, model)
	player:SetAttribute("HuntResult", if ok then reason else "Fail:" .. reason)
end

-- สร้างสัตว์ 1 ตัว (ใช้ในตัวควบคุมการเกิด และในการทดสอบ)
function HuntingService.SpawnCreature(_self: any, speciesId: string, position: Vector3, area: BasePart?): Model?
	local def = speciesOf(speciesId)
	if def == nil then
		return nil
	end
	local model, root, humanoid = buildModel(def, speciesId, position)
	local c: Creature = {
		Id = HttpService:GenerateGUID(false),
		SpeciesId = speciesId,
		Def = def,
		Model = model,
		Root = root,
		Humanoid = humanoid,
		Area = area,
		Home = position,
		HP = def.MaxHealth,
		State = "Idle",
		NextActionAt = os.clock() + rng:NextNumber(HuntingConfig.IdleSecondsMin, HuntingConfig.IdleSecondsMax),
		Target = nil,
		Damage = {},
		DiedAt = 0,
		Owner = nil,
		Meat = 0,
		Claimed = false,
	}
	creatures[model] = c
	model.Parent = getFolder()
	root:SetNetworkOwner(nil) -- server ควบคุมการเคลื่อนที่ (client ขยับสัตว์เองไม่ได้)

	if def.AllowCatch then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "CatchPrompt"
		prompt.ActionText = "จับ" .. def.DisplayName
		prompt.ObjectText = def.DisplayName
		prompt.HoldDuration = def.CatchHoldSeconds
		prompt.MaxActivationDistance = HuntingConfig.CatchDistance
		prompt.RequiresLineOfSight = false
		prompt.Parent = root
		prompt.Triggered:Connect(function(player: Player)
			onCatchPrompt(model, player)
		end)
	end
	-- ถ้ามีอะไรทำ Humanoid ตายเอง (ไม่ผ่าน DamageCreature) = ตายแบบไม่มีเจ้าของ
	humanoid.Died:Connect(function()
		local current = creatures[model]
		if current and current.State ~= "Dead" then
			current.HP = 0
			HuntingService._die(current)
		end
	end)
	return model
end

function HuntingService.IsCreature(_self: any, model: Instance): boolean
	return model:IsA("Model") and creatures[model :: Model] ~= nil
end

function HuntingService.GetCreatureInfo(_self: any, model: Model): { SpeciesId: string, HP: number, MaxHP: number, Dead: boolean }?
	local c = creatures[model]
	if c == nil then
		return nil
	end
	return { SpeciesId = c.SpeciesId, HP = c.HP, MaxHP = c.Def.MaxHealth, Dead = c.State == "Dead" }
end

-- ---------------------------------------------------------------- จับ / ดาเมจ / ซาก

-- จับสัตว์ที่ยังมีชีวิต คืน (สำเร็จ, เหตุผล) เหตุผลตอนสำเร็จ = "Ok:<จำนวนเนื้อ>"
function HuntingService.Catch(_self: any, player: Player, model: Model): (boolean, string)
	local c = creatures[model]
	if c == nil or c.State == "Dead" then
		return false, "Gone"
	end
	if not c.Def.AllowCatch then
		return false, "CannotCatch"
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter"
	end
	if (root.Position - c.Root.Position).Magnitude > HuntingConfig.CatchDistance + 1.5 then
		return false, "TooFar"
	end
	local meat = rollMeat(player, c.Def)
	local ok, reason = giveMeat(player, meat)
	if not ok then
		return false, reason -- กระเป๋าเต็ม: สัตว์ยังอยู่
	end
	scheduleRespawn(c)
	despawn(c)
	HuntingService.Hunted:Fire(player, c.SpeciesId, "Catch", meat)
	return true, "Ok:" .. meat
end

local function topDamager(c: Creature): Player?
	local best: Player? = nil
	local bestDamage = 0
	for player, damage in c.Damage do
		if player.Parent == Players and damage > bestDamage then
			best, bestDamage = player, damage
		end
	end
	return best
end

local function onCollectPrompt(model: Model, player: Player)
	local ok, reason = HuntingService.Collect(HuntingService, player, model)
	player:SetAttribute("HuntResult", if ok then reason else "Fail:" .. reason)
end

-- กลายเป็นซาก (เรียกภายใน)
function HuntingService._die(c: Creature)
	if c.State == "Dead" then
		return
	end
	c.State = "Dead"
	c.DiedAt = os.clock()
	c.Owner = topDamager(c)
	c.Meat = rollMeat(c.Owner, c.Def)
	c.Humanoid:MoveTo(c.Root.Position)
	c.Root.Anchored = true
	c.Root.CFrame = c.Root.CFrame * CFrame.Angles(0, 0, math.rad(90))
	c.Model:SetAttribute("HP", 0)
	c.Model:SetAttribute("Dead", true)
	c.Model:SetAttribute("OwnerUserId", if c.Owner then c.Owner.UserId else 0)
	local catchPrompt = c.Root:FindFirstChild("CatchPrompt")
	if catchPrompt then
		catchPrompt:Destroy()
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "CollectPrompt"
	prompt.ActionText = "เก็บเนื้อ"
	prompt.ObjectText = "ซาก" .. c.Def.DisplayName
	prompt.MaxActivationDistance = HuntingConfig.CollectDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = c.Root
	local model = c.Model
	prompt.Triggered:Connect(function(player: Player)
		onCollectPrompt(model, player)
	end)
	scheduleRespawn(c)
	HuntingService.Killed:Fire(c.SpeciesId, c.Owner)
	task.delay(HuntingConfig.CarcassSeconds, function()
		local current = creatures[model]
		if current == c and not c.Claimed then
			despawn(c)
		end
	end)
end

-- ระบบต่อสู้แจ้งดาเมจ คืน (สำเร็จ, เหตุผล, ตายแล้วไหม)
function HuntingService.DamageCreature(_self: any, player: Player, model: Model, amount: number): (boolean, string, boolean)
	local c = creatures[model]
	if c == nil or c.State == "Dead" then
		return false, "Gone", false
	end
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
		return false, "InvalidAmount", false
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter", false
	end
	if (root.Position - c.Root.Position).Magnitude > HuntingConfig.MaxHitDistance then
		return false, "TooFar", false
	end
	local dealt = math.min(amount, HuntingConfig.MaxDamagePerHit, c.HP)
	c.Damage[player] = (c.Damage[player] or 0) + dealt
	c.HP -= dealt
	if c.HP <= 0 then
		HuntingService._die(c)
		return true, "Killed", true
	end
	setHumanoidHealth(c)
	-- โดนตี = หนีจากคนตีทันที
	c.State = "Flee"
	c.NextActionAt = 0
	return true, "Ok", false
end

-- เก็บเนื้อจากซาก คืน (สำเร็จ, เหตุผล) เหตุผลตอนสำเร็จ = "Ok:<จำนวนเนื้อ>"
function HuntingService.Collect(_self: any, player: Player, model: Model): (boolean, string)
	local c = creatures[model]
	if c == nil or c.State ~= "Dead" or c.Claimed then
		return false, "Gone"
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter"
	end
	if (root.Position - c.Root.Position).Magnitude > HuntingConfig.CollectDistance + 1.5 then
		return false, "TooFar"
	end
	if c.Owner and c.Owner ~= player and c.Owner.Parent == Players and os.clock() < c.DiedAt + HuntingConfig.CarcassOwnerSeconds then
		return false, "NotOwner"
	end
	local ok, reason = giveMeat(player, c.Meat)
	if not ok then
		return false, reason -- กระเป๋าเต็ม: ซากยังอยู่
	end
	c.Claimed = true
	despawn(c)
	HuntingService.Hunted:Fire(player, c.SpeciesId, "Kill", c.Meat)
	return true, "Ok:" .. c.Meat
end

-- ---------------------------------------------------------------- AI + การเกิด

local function nearestThreat(c: Creature): Vector3?
	local best: Vector3? = nil
	local bestDistance = c.Def.FleeRadius
	local position = c.Root.Position
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root then
			local distance = (root.Position - position).Magnitude
			if distance <= bestDistance then
				best, bestDistance = root.Position, distance
			end
		end
	end
	return best
end

local function tickCreature(c: Creature, now: number)
	if c.State == "Dead" then
		return
	end
	if c.Model.Parent == nil then
		creatures[c.Model] = nil
		return
	end
	local position = c.Root.Position
	local threat = nearestThreat(c)
	if threat then
		local away = flat(position - threat)
		local direction = if away.Magnitude > 0.1 then away.Unit else Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)).Unit
		local target = clampToArea(c.Area, position + direction * HuntingConfig.FleeDistance)
		c.Humanoid.WalkSpeed = c.Def.FleeSpeed
		c.Humanoid:MoveTo(target)
		c.State = "Flee"
		c.Target = target
		c.NextActionAt = now + 1
		return
	end
	if c.State == "Flee" then
		if now >= c.NextActionAt then
			c.State = "Idle"
			c.Humanoid.WalkSpeed = c.Def.WalkSpeed
			c.NextActionAt = now + rng:NextNumber(HuntingConfig.IdleSecondsMin, HuntingConfig.IdleSecondsMax)
		end
		return
	end
	local outside = c.Area ~= nil and not Zone.contains(c.Area :: BasePart, position)
	if c.State == "Idle" and (now >= c.NextActionAt or outside) then
		local target = randomPointIn(c.Area, c.Home)
		c.Humanoid.WalkSpeed = c.Def.WalkSpeed
		c.Humanoid:MoveTo(target)
		c.State = "Wander"
		c.Target = target
		c.NextActionAt = now + HuntingConfig.WanderTimeoutSeconds
	elseif c.State == "Wander" then
		local reached = c.Target ~= nil and flat(position - (c.Target :: Vector3)).Magnitude < 2
		if reached or now >= c.NextActionAt then
			c.State = "Idle"
			c.NextActionAt = now + rng:NextNumber(HuntingConfig.IdleSecondsMin, HuntingConfig.IdleSecondsMax)
		end
	end
end

local function spawnTick()
	if not spawningEnabled then
		return
	end
	local now = os.clock()
	local total = totalCount()
	for _, speciesId in HuntingConfig.SpeciesOrder do
		local def = speciesOf(speciesId)
		for _, instance in CollectionService:GetTagged(def.Tag) do
			if total >= HuntingConfig.MaxTotalCreatures then
				return
			end
			if instance:IsA("BasePart") and instance:IsDescendantOf(workspace) then
				local area = instance :: BasePart
				local maxAttr = area:GetAttribute("MaxCount")
				local maxCount = if type(maxAttr) == "number" and maxAttr == maxAttr then math.clamp(math.floor(maxAttr), 0, 20) else def.DefaultMaxCount
				if aliveCountIn(area) < maxCount and now >= (areaNextSpawn[area] or 0) then
					HuntingService.SpawnCreature(HuntingService, speciesId, randomPointIn(area, area.Position), area)
					total += 1
				end
			end
		end
	end
end

function HuntingService.SetSpawningEnabled(_self: any, enabled: boolean)
	spawningEnabled = enabled
end

function HuntingService.DespawnAll(_self: any)
	for _, c in creatures do
		despawn(c)
	end
end

function HuntingService.Start(_self: any)
	getFolder()
	task.spawn(function()
		while true do
			task.wait(HuntingConfig.AiTickSeconds)
			local now = os.clock()
			for _, c in creatures do
				tickCreature(c, now)
			end
		end
	end)
	task.spawn(function()
		while true do
			spawnTick()
			task.wait(HuntingConfig.SpawnCheckSeconds)
		end
	end)
end

return HuntingService
