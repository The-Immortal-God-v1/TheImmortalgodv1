--!strict
-- RestService: เตียงพักโรงเตี๊ยม, จุดเกิดใหม่ที่หมู่บ้าน และบาดเจ็บหลังตาย
--
-- เตียงพัก (Part tag Inn_Bed): จ่าย 30 ตำลึงทอง นอน 15 วิ (สถานะ Rest)
--   ระหว่างนอน: Stamina ฟื้นเร็ว (LifeService), Overtraining หายเร็ว (BodyService)
--   นอนครบ: HP เต็ม และหายบาดเจ็บ / ขยับออกหรือโดนดาเมจ: เลิกพัก (ไม่คืนเงิน)
-- หลังตาย: เกิดที่ SpawnLocation tag VillageSpawn และบาดเจ็บ 90 วิ (ดวลที่ยินยอมไม่บาดเจ็บ)
-- บาดเจ็บ (Life.InjuryUntil): เดินช้า 0.8 เท่า นั่งสมาธิ/ฝึกกาย/ทะลวงไม่ได้
-- UI อ่าน attribute บน Player: Resting (boolean), RestEndsAt (os.time), InjuredUntil

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local RestConfig = require(Shared.Config.RestConfig)
local Signal = require(Shared.Util.Signal)

local CultivationService = require(script.Parent.CultivationService)
local CurrencyService = require(script.Parent.CurrencyService)
local DataService = require(script.Parent.DataService)
local DeathService = require(script.Parent.DeathService)
local JobsService = require(script.Parent.JobsService)
local LifeService = require(script.Parent.LifeService)

type RestState = {
	EndsAt: number, -- os.clock()
	Position: Vector3,
	LastHealth: number,
}

local RestService = {
	Priority = 50,
	-- (player) นอนพักครบ
	RestCompleted = Signal.new(),
}

local resting: { [Player]: RestState } = {}
local purchaseCounter = 0

local function humanoidAndRoot(player: Player): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil, nil
	end
	return humanoid, root
end

local function injuryUntil(player: Player): number
	local life = DataService:Get(player, "Life")
	return if life then life.InjuryUntil else 0
end

local function setInjury(player: Player, untilTime: number)
	DataService:UpdateSection(player, "Life", function(life)
		life.InjuryUntil = untilTime
		return true
	end)
	player:SetAttribute("InjuredUntil", untilTime)
end

local function stopResting(player: Player)
	if resting[player] == nil then
		return
	end
	resting[player] = nil
	if LifeService:GetActivity(player) == "Rest" then
		LifeService:SetActivity(player, nil)
	end
	player:SetAttribute("Resting", false)
	player:SetAttribute("RestEndsAt", nil)
end

-- ---------------------------------------------------------------- public API

function RestService.IsResting(_self: any, player: Player): boolean
	return resting[player] ~= nil
end

-- หายบาดเจ็บทันที (ยาฟื้นฟู) คืน true ถ้าบาดเจ็บอยู่และหายแล้ว
function RestService.ClearInjury(_self: any, player: Player): boolean
	if injuryUntil(player) <= os.time() then
		return false
	end
	setInjury(player, 0)
	LifeService:SetSpeedModifier(player, "Injury", nil)
	return true
end

-- เริ่มนอนพักที่เตียง คืน (สำเร็จ, เหตุผล)
function RestService.StartInnRest(_self: any, player: Player, bed: BasePart): (boolean, string)
	if not DataService:IsLoaded(player) then
		return false, "NotLoaded"
	end
	if resting[player] then
		return false, "AlreadyResting"
	end
	local humanoid, root = humanoidAndRoot(player)
	if humanoid == nil or root == nil then
		return false, "NoCharacter"
	end
	if (bed.Position - root.Position).Magnitude > RestConfig.InnMaxDistance then
		return false, "TooFar"
	end
	if LifeService:GetActivity(player) == "Combat" then
		return false, "InCombat"
	end
	if JobsService:GetActiveJob(player) then
		return false, "Working"
	end

	purchaseCounter += 1
	local paid, reason = CurrencyService:Spend(player, RestConfig.InnPrice :: any, ("inn:%d:%d:%d"):format(player.UserId, os.time(), purchaseCounter))
	if not paid then
		return false, reason
	end
	CultivationService:StopMeditating(player)
	LifeService:SetActivity(player, "Rest")
	resting[player] = {
		EndsAt = os.clock() + RestConfig.InnRestSeconds,
		Position = root.Position,
		LastHealth = humanoid.Health,
	}
	player:SetAttribute("Resting", true)
	player:SetAttribute("RestEndsAt", os.time() + RestConfig.InnRestSeconds)
	return true, "Ok"
end

-- ---------------------------------------------------------------- lifecycle

local function setupBed(part: Instance)
	if not part:IsA("BasePart") or part:FindFirstChild("InnPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "InnPrompt"
	prompt.ActionText = "นอนพัก"
	prompt.ObjectText = ("เตียงโรงเตี๊ยม (%d ตำลึงทอง)"):format(RestConfig.InnPrice.GoldTael)
	prompt.MaxActivationDistance = RestConfig.InnMaxDistance
	prompt.HoldDuration = 0.5
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(function(player: Player)
		local ok, reason = RestService.StartInnRest(RestService, player, part)
		player:SetAttribute("RestResult", if ok then "Ok" else "Fail:" .. reason)
	end)
end

local function villageSpawn(): SpawnLocation?
	for _, instance in CollectionService:GetTagged(RestConfig.VillageSpawnTag) do
		if instance:IsA("SpawnLocation") and instance:IsDescendantOf(workspace) then
			return instance
		end
	end
	return nil
end

local function assignRespawn(player: Player)
	local spawn = villageSpawn()
	if spawn then
		player.RespawnLocation = spawn
	end
end

local function tickRest(player: Player, state: RestState)
	local humanoid, root = humanoidAndRoot(player)
	if humanoid == nil or root == nil then
		stopResting(player)
		return
	end
	-- ขยับออก / โดนดาเมจ / ระบบอื่นเปลี่ยนสถานะ = เลิกพัก
	if (root.Position - state.Position).Magnitude > RestConfig.InnMaxMoveDistance
		or humanoid.Health < state.LastHealth
		or LifeService:GetActivity(player) ~= "Rest"
	then
		stopResting(player)
		player:SetAttribute("RestResult", "Fail:Interrupted")
		return
	end
	state.LastHealth = humanoid.Health
	if os.clock() >= state.EndsAt then
		humanoid.Health = humanoid.MaxHealth
		if injuryUntil(player) > os.time() then
			setInjury(player, 0)
		end
		stopResting(player)
		player:SetAttribute("RestResult", "Completed")
		RestService.RestCompleted:Fire(player)
	end
end

function RestService.Start(_self: any)
	for _, part in CollectionService:GetTagged(RestConfig.InnBedTag) do
		setupBed(part)
	end
	CollectionService:GetInstanceAddedSignal(RestConfig.InnBedTag):Connect(setupBed)

	-- จุดเกิดใหม่ที่หมู่บ้าน
	Players.PlayerAdded:Connect(assignRespawn)
	for _, player in Players:GetPlayers() do
		assignRespawn(player)
	end
	CollectionService:GetInstanceAddedSignal(RestConfig.VillageSpawnTag):Connect(function()
		for _, player in Players:GetPlayers() do
			assignRespawn(player)
		end
	end)

	-- หลังตาย: บาดเจ็บ (ยกเว้นดวลที่ยินยอม)
	DeathService.PlayerDied:Connect(function(victim: Player, _killer: Player?, kind: string?)
		stopResting(victim)
		if kind ~= "Duel" then
			setInjury(victim, os.time() + RestConfig.DeathInjurySeconds)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		resting[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			for player, state in resting do
				local ok, err = pcall(tickRest, player, state)
				if not ok then
					warn("[RestService] tick ล้มเหลว " .. player.Name .. ": " .. tostring(err))
				end
			end
			-- บาดเจ็บ = เดินช้า (ทั้งหลังตายและทะลวงล้มเหลว)
			for _, player in Players:GetPlayers() do
				if DataService:IsLoaded(player) then
					local injured = injuryUntil(player) > os.time()
					LifeService:SetSpeedModifier(player, "Injury", if injured then RestConfig.InjurySpeedMultiplier else nil)
				end
			end
		end
	end)
end

return RestService
