--!strict
-- JobsService: งานในเมือง (เด็กเสิร์ฟ, เลี้ยงม้า, แบกหามส่งของ)
--
-- จุดงานในฉาก = Part ที่ติด tag ตาม JobsConfig (server สร้าง ProximityPrompt ให้เอง)
-- กติกา:
--   * ทำได้ทีละงาน ขั้นตอนต้องเรียงตามลำดับ จุดที่ "ได้รับมอบหมาย" ต้องเป็นจุดนั้นเท่านั้น
--   * ตรวจระยะทุกขั้น และกันวาร์ป: เวลาระหว่างขั้นต้อง ≥ ระยะทาง ÷ MaxTravelSpeed
--   * ทำครบ = ได้เงิน (CurrencyService + transactionId ต่องาน กันได้ซ้ำ) และ Body EXP ถ้ามี
--   * ยกเลิก / ตาย / ออกเกม / หมดเวลา = ไม่ได้อะไร
--   * ระหว่างทำงานนับเป็นสถานะ Work (หิว 2 / หิวน้ำ 3 ต่อนาที)
-- UI อ่าน attribute บน Player: JobKind, JobStepText, JobTarget (Vector3), JobPay

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local JobsConfig = require(Shared.Config.JobsConfig)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)

local BodyService = require(script.Parent.BodyService)
local CultivationService = require(script.Parent.CultivationService)
local CurrencyService = require(script.Parent.CurrencyService)
local DataService = require(script.Parent.DataService)
local LifeService = require(script.Parent.LifeService)

type JobKind = JobsConfig.JobKind

type ActiveJob = {
	Id: string,
	Kind: JobKind,
	Def: JobsConfig.JobDef,
	StepIndex: number, -- ขั้นที่ทำเสร็จล่าสุด
	Assigned: { [number]: BasePart }, -- จุดที่ได้รับมอบหมายต่อขั้น
	StartedAt: number,
	LastStepAt: number,
	LastStepPosition: Vector3,
	Prop: BasePart?,
}

local JobsService = {
	Priority = 45,
	-- (player, kind, pay)
	JobCompleted = Signal.new(),
	-- (player, kind, reason)
	JobCancelled = Signal.new(),
}

local active: { [Player]: ActiveJob } = {}
local rng = Random.new()

-- tag -> { kind, stepIndex } ใช้หาว่าจุดนี้เป็นขั้นไหนของงานไหน
local stepByTag: { [string]: { Kind: JobKind, Index: number } } = {}
for kind, def in JobsConfig.Jobs :: any do
	for index, step in def.Steps do
		stepByTag[step.Tag] = { Kind = kind, Index = index }
	end
end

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

local function taggedParts(tag: string): { BasePart }
	local parts = {}
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsA("BasePart") and instance:IsDescendantOf(workspace) then
			table.insert(parts, instance)
		end
	end
	return parts
end

local function publish(player: Player)
	local job = active[player]
	if job == nil then
		player:SetAttribute("JobKind", nil)
		player:SetAttribute("JobStepText", nil)
		player:SetAttribute("JobTarget", nil)
		player:SetAttribute("JobPay", nil)
		return
	end
	local nextIndex = job.StepIndex + 1
	local nextStep = job.Def.Steps[nextIndex]
	player:SetAttribute("JobKind", job.Kind)
	player:SetAttribute("JobPay", job.Def.Pay)
	player:SetAttribute("JobStepText", if nextStep then nextStep.Hint else nil)
	local target = job.Assigned[nextIndex]
	if target == nil and nextStep then
		local parts = taggedParts(nextStep.Tag)
		target = parts[1]
	end
	player:SetAttribute("JobTarget", if target then target.Position else nil)
end

local function attachProp(player: Player, job: ActiveJob)
	local root = rootOf(player)
	if root == nil then
		return
	end
	local crate = Instance.new("Part")
	crate.Name = "JobCrate"
	crate.Size = Vector3.new(2.8, 2, 1.6) -- กว้างพอให้มือทั้งสองข้างจับข้างลัง
	crate.Color = Color3.fromRGB(150, 110, 70)
	crate.Material = Enum.Material.WoodPlanks
	crate.CanCollide = false
	crate.Massless = true
	-- ระหว่างมือ ตรงกับท่าแบก (Carry) ที่ถือของระดับเอว (#55: เดิมลอยเหนือหัว)
	crate.CFrame = root.CFrame * CFrame.new(-0.15, -0.2, -1.1)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = crate
	weld.Parent = crate
	crate.Parent = player.Character
	job.Prop = crate
end

local function finish(player: Player, job: ActiveJob)
	active[player] = nil
	if job.Prop and job.Prop.Parent then
		job.Prop:Destroy()
	end
	LifeService:SetSpeedModifier(player, "Job", nil)
	if LifeService:GetActivity(player) == "Work" then
		LifeService:SetActivity(player, nil)
	end
	publish(player)
end

-- ---------------------------------------------------------------- public API

function JobsService.GetActiveJob(_self: any, player: Player): JobKind?
	local job = active[player]
	return if job then job.Kind else nil
end

-- ยกเลิกงาน (ไม่ได้เงิน)
function JobsService.Cancel(_self: any, player: Player, reason: string?): boolean
	local job = active[player]
	if job == nil then
		return false
	end
	finish(player, job)
	JobsService.JobCancelled:Fire(player, job.Kind, reason or "Cancelled")
	return true
end

-- ใช้จุดงาน 1 ครั้ง คืน (สำเร็จ, เหตุผล)
--   เหตุผลที่สำเร็จ: "Started" / "Step" / "Completed"
function JobsService.Interact(self: any, player: Player, station: BasePart, tag: string): (boolean, string)
	if not DataService:IsLoaded(player) then
		return false, "NotLoaded"
	end
	local info = stepByTag[tag]
	if info == nil then
		return false, "UnknownStation"
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter"
	end
	if (station.Position - root.Position).Magnitude > JobsConfig.StationMaxDistance then
		return false, "TooFar"
	end

	local job = active[player]
	if job == nil then
		-- เริ่มงานได้ที่ขั้นแรกเท่านั้น
		if info.Index ~= 1 then
			return false, "NoJob"
		end
		if LifeService:GetActivity(player) == "Combat" then
			return false, "InCombat"
		end
		if CultivationService:IsMeditating(player) then
			return false, "Meditating"
		end
		local def = (JobsConfig.Jobs :: any)[info.Kind] :: JobsConfig.JobDef
		local assigned: { [number]: BasePart } = {}
		for index, step in def.Steps do
			if step.Assigned then
				local candidates = taggedParts(step.Tag)
				if #candidates == 0 then
					return false, "NoStations"
				end
				assigned[index] = candidates[rng:NextInteger(1, #candidates)]
			end
		end
		local newJob: ActiveJob = {
			Id = HttpService:GenerateGUID(false),
			Kind = info.Kind,
			Def = def,
			StepIndex = 1,
			Assigned = assigned,
			StartedAt = os.clock(),
			LastStepAt = os.clock(),
			LastStepPosition = root.Position,
			Prop = nil,
		}
		active[player] = newJob
		LifeService:SetActivity(player, "Work")
		if def.SpeedMultiplier ~= 1 then
			LifeService:SetSpeedModifier(player, "Job", def.SpeedMultiplier)
		end
		if def.CarryProp then
			attachProp(player, newJob)
		end
		publish(player)
		return true, "Started"
	end

	if info.Kind ~= job.Kind then
		return false, "AlreadyWorking"
	end
	local expected = job.StepIndex + 1
	if info.Index ~= expected then
		return false, "WrongStep"
	end
	local assignedPart = job.Assigned[expected]
	if assignedPart and assignedPart ~= station then
		return false, "WrongTarget"
	end
	-- กันวาร์ป: ต้องใช้เวลาเดินทางอย่างน้อยตามระยะทาง
	local travelled = (root.Position - job.LastStepPosition).Magnitude
	if os.clock() - job.LastStepAt < travelled / JobsConfig.MaxTravelSpeed then
		return false, "TooFast"
	end

	job.StepIndex = expected
	job.LastStepAt = os.clock()
	job.LastStepPosition = root.Position

	if expected < #job.Def.Steps then
		publish(player)
		return true, "Step"
	end

	-- ขั้นสุดท้าย: จ่ายเงินครั้งเดียวต่องาน
	local paid, reason = CurrencyService:Add(player, "GoldTael", job.Def.Pay, "job:" .. job.Kind .. ":" .. job.Id)
	if not paid then
		finish(player, job)
		JobsService.JobCancelled:Fire(player, job.Kind, reason)
		return false, reason
	end
	DataService:UpdateSection(player, "Counters", function(counters)
		counters.JobsCompleted = (counters.JobsCompleted or 0) + 1
		local key = "Jobs_" .. job.Kind
		counters[key] = (counters[key] or 0) + 1
		return true
	end)
	if job.Def.BodyExp > 0 then
		BodyService:GrantBodyExp(player, job.Def.BodyExp, "job:" .. job.Kind)
	end
	finish(player, job)
	JobsService.JobCompleted:Fire(player, job.Kind, job.Def.Pay)
	return true, "Completed"
end

-- ---------------------------------------------------------------- lifecycle

local function setupStation(tag: string, part: Instance)
	if not part:IsA("BasePart") or part:FindFirstChild("JobPrompt") then
		return
	end
	local info = stepByTag[tag]
	local def = (JobsConfig.Jobs :: any)[info.Kind] :: JobsConfig.JobDef
	local step = def.Steps[info.Index]
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "JobPrompt"
	prompt.ActionText = step.ActionText
	prompt.ObjectText = def.DisplayName .. if info.Index == 1 then (" (%d ตำลึงทอง)"):format(def.Pay) else ""
	prompt.MaxActivationDistance = JobsConfig.StationMaxDistance
	prompt.HoldDuration = step.HoldSeconds or 0
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(function(player: Player)
		local ok, reason = JobsService.Interact(JobsService, player, part, tag)
		player:SetAttribute("JobResult", if ok then reason else "Fail:" .. reason)
	end)
end

function JobsService.Start(self: any)
	for tag in stepByTag do
		for _, part in CollectionService:GetTagged(tag) do
			setupStation(tag, part)
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(part)
			setupStation(tag, part)
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		JobsService.Cancel(self, player, "Left")
	end)
	local function watchCharacter(player: Player)
		player.CharacterAdded:Connect(function()
			JobsService.Cancel(self, player, "Died")
		end)
	end
	Players.PlayerAdded:Connect(watchCharacter)
	for _, player in Players:GetPlayers() do
		watchCharacter(player)
	end

	-- C→S: () -> (ok, reason)
	Net.onInvoke("JobCancel", function(player: Player): (boolean, string)
		if JobsService.Cancel(self, player, "Cancelled") then
			return true, "Ok"
		end
		return false, "NoJob"
	end, { RateLimit = 2, RatePer = 1 })

	-- หมดเวลา / ตาย / มีสถานะอื่นมาแทน (เช่น ต่อสู้) = ยกเลิก
	task.spawn(function()
		while true do
			task.wait(1)
			for player, job in active do
				local reason: string? = nil
				if os.clock() - job.StartedAt > JobsConfig.TimeoutSeconds then
					reason = "Timeout"
				elseif rootOf(player) == nil then
					reason = "Died"
				elseif LifeService:GetActivity(player) ~= "Work" then
					reason = "Interrupted"
				end
				if reason then
					JobsService.Cancel(self, player, reason)
					player:SetAttribute("JobResult", "Fail:" .. reason)
				end
			end
		end
	end)
end

return JobsService
