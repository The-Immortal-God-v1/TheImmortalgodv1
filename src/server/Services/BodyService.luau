--!strict
-- BodyService: ฝึกร่างกาย (จุดฝึก 4 แบบ), กล้ามเนื้อล้า, ทะลวงขั้นกายา และโบนัส Max HP
--
-- จุดฝึกในฉาก (คนที่ 4 วาง Part แล้วติด tag) server สร้าง ProximityPrompt ให้เอง:
--   Body_PunchPost ชกเสาไม้ / Body_LiftWeights ยกน้ำหนัก / Body_RockPickup → Body_RockDrop แบกหินวิ่ง
--     (กดที่ Body_RockPickup ซ้ำระหว่างแบก = วางหินคืน ไม่ได้ EXP, ผล "PutBack")
--   Body_Waterfall (Part ครอบพื้นที่ใต้น้ำตก) ฝึกต่อเนื่อง
-- ระบบอื่นใช้:
--   BodyService:GrantBodyExp(player, 5, "job:delivery")  -- แบกของส่ง/ขุดแร่ (มีเพดานต่อนาที)
--   BodyService:IsOvertrained(player)
-- HUD อ่าน attribute บน Player: BodyRealm, BodyStage, BodyExp, BodyExpRequired, OvertrainedUntil,
--   CarryingRock, WaterfallTraining, BodyTrainResult (ผลล่าสุด เช่น "Ok:+3" / "Overtrained")

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BodyConfig = require(Shared.Config.BodyConfig)
local CultivationMath = require(Shared.Util.CultivationMath)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)

local CultivationService = require(script.Parent.CultivationService)
local DataService = require(script.Parent.DataService)
local LifeService = require(script.Parent.LifeService)
local Zone = require(script.Parent.Parent.Util.Zone)

type StationKind = BodyConfig.StationKind

type State = {
	LastAction: { [string]: number }, -- os.clock() ต่อประเภทจุดฝึก
	ActivityUntil: number, -- os.clock() ที่สถานะ BodyTraining หมด
	Carrying: { Since: number, From: Vector3 }?,
	Waterfall: BasePart?,
	NextWaterfallAt: number,
	ExternalWindowStart: number,
	ExternalGranted: number,
	Overtrained: boolean,
}

local BodyService = {
	Priority = 40, -- หลัง LifeService และ CultivationService
	-- (player, realm, stage) ขึ้นขั้นกายา
	Advanced = Signal.new(),
	-- (player, kind, ok, reason, exp) ผลการฝึกแต่ละครั้ง
	Trained = Signal.new(),
	-- (player, success, chance, lostExp)
	BreakthroughAttempted = Signal.new(),
}

local states: { [Player]: State } = {}

-- วางหินคืนได้หลังยกแล้วอย่างน้อยกี่วินาที (กันกดเบิ้ล) (#51)
local PUT_BACK_MIN_SECONDS = 0.75
local rng = Random.new()

-- ---------------------------------------------------------------- helpers

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.Health > 0 then humanoid else nil
end

local function rootOf(player: Player): BasePart?
	if humanoidOf(player) == nil then
		return nil
	end
	local root = (player.Character :: Model):FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- ตัวคูณคุณสมบัติ = ค่าเฉลี่ยของกระดูกและร่างกาย (Prompt หัวข้อ 9)
local function talentMultiplier(player: Player): number
	local talent = DataService:Get(player, "Talent")
	if talent == nil then
		return CultivationMath.talentMultiplier(0)
	end
	return (CultivationMath.talentMultiplier(talent.Bone) + CultivationMath.talentMultiplier(talent.Physique)) / 2
end

local function breakthroughTalentTier(player: Player): number
	local talent = DataService:Get(player, "Talent")
	return if talent then math.max(talent.Bone, talent.Physique) else 0
end

local function locationMultiplierAt(position: Vector3): number
	local best = 1
	if Zone.find(BodyConfig.ForbiddenLandTag, position) then
		best = BodyConfig.ForbiddenLandMultiplier
	end
	for _, part in CollectionService:GetTagged(BodyConfig.TrainingSpotTag) do
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) and Zone.contains(part, position) then
			local value = part:GetAttribute("Multiplier")
			if type(value) == "number" and value == value then
				best = math.max(best, math.clamp(value, BodyConfig.SpotMultiplierMin, BodyConfig.SpotMultiplierMax))
			end
		end
	end
	return best
end

local function overtrainedUntil(player: Player): number
	local counters = DataService:Get(player, "Counters")
	return if counters then counters[BodyConfig.OvertrainedCounterKey] or 0 else 0
end

local function isInjured(player: Player): boolean
	local life = DataService:Get(player, "Life")
	return life ~= nil and life.InjuryUntil > os.time()
end

local function applyMaxHealth(player: Player)
	local humanoid = humanoidOf(player)
	local body = DataService:Get(player, "BodyCultivation")
	if humanoid == nil or body == nil then
		return
	end
	local maxHealth = BodyConfig.MaxHealthBase + BodyConfig.MaxHealthPerBodyIndex * CultivationMath.index(body.Realm, body.Stage)
	if humanoid.MaxHealth ~= maxHealth then
		local ratio = if humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 1
		humanoid.MaxHealth = maxHealth
		humanoid.Health = math.min(maxHealth, maxHealth * ratio)
	end
end

local function publish(player: Player, state: State)
	local body = DataService:Get(player, "BodyCultivation")
	if body then
		player:SetAttribute("BodyRealm", body.Realm)
		player:SetAttribute("BodyStage", body.Stage)
		player:SetAttribute("BodyExp", math.floor(body.EXP))
		player:SetAttribute("BodyExpRequired", CultivationMath.requiredExp(body.Realm, math.max(body.Stage, 1)))
	end
	player:SetAttribute("OvertrainedUntil", overtrainedUntil(player))
	player:SetAttribute("CarryingRock", state.Carrying ~= nil)
	player:SetAttribute("WaterfallTraining", state.Waterfall ~= nil)
end

local function report(player: Player, kind: string, ok: boolean, reason: string, exp: number)
	player:SetAttribute("BodyTrainResult", if ok then ("Ok:+%g"):format(exp) else reason)
	BodyService.Trained:Fire(player, kind, ok, reason, exp)
end

-- เพิ่ม Body EXP (ไม่ yield)
local function grantExp(player: Player, state: State, amount: number)
	local advanced = false
	DataService:UpdateSection(player, "BodyCultivation", function(track)
		local result = CultivationMath.applyExp(track, amount)
		advanced = result.StagesGained > 0 or result.EnteredFirstRealm
		return true
	end)
	if advanced then
		applyMaxHealth(player)
		local body = DataService:Get(player, "BodyCultivation")
		if body then
			BodyService.Advanced:Fire(player, body.Realm, body.Stage)
		end
	end
	publish(player, state)
end

local function setOvertrained(player: Player, state: State, untilTime: number)
	DataService:UpdateSection(player, "Counters", function(counters)
		counters[BodyConfig.OvertrainedCounterKey] = untilTime
		return true
	end)
	state.Overtrained = untilTime > os.time()
	LifeService:SetSpeedModifier(player, "Overtraining", if state.Overtrained then BodyConfig.OvertrainingSpeedMultiplier else nil)
	publish(player, state)
end

local function holdTrainingActivity(player: Player, state: State)
	state.ActivityUntil = os.clock() + BodyConfig.TrainingActivityHoldSeconds
	if LifeService:GetActivity(player) ~= "BodyTraining" then
		LifeService:SetActivity(player, "BodyTraining")
	end
end

local function stopWaterfall(player: Player, state: State)
	if state.Waterfall then
		state.Waterfall = nil
		publish(player, state)
	end
end

local function dropRock(player: Player, state: State)
	if state.Carrying then
		state.Carrying = nil
		LifeService:SetSpeedModifier(player, "CarryingRock", nil)
		publish(player, state)
	end
end

-- เงื่อนไขพื้นฐานก่อนฝึก
local function canTrain(player: Player, state: State): (boolean, string)
	if humanoidOf(player) == nil then
		return false, "NoCharacter"
	end
	if state.Overtrained then
		return false, "Overtrained"
	end
	if isInjured(player) then
		return false, "Injured"
	end
	if LifeService:GetActivity(player) == "Combat" then
		return false, "InCombat"
	end
	if CultivationService:IsMeditating(player) then
		return false, "Meditating"
	end
	if not LifeService:CanTrain(player) then
		return false, "TooHungry"
	end
	return true, "Ok"
end

-- จ่าย Stamina ถ้าไม่พอ = ฝืนฝึก → กล้ามเนื้อล้า
local function payStamina(player: Player, state: State, cost: number): boolean
	if cost <= 0 or LifeService:TrySpendStamina(player, cost) then
		return true
	end
	setOvertrained(player, state, os.time() + BodyConfig.OvertrainingSeconds)
	return false
end

local function expFor(player: Player, base: number): number
	local root = rootOf(player)
	local location = if root then locationMultiplierAt(root.Position) else 1
	return base * talentMultiplier(player) * location * LifeService:TrainingEfficiency(player)
end

-- ---------------------------------------------------------------- stations

-- ใช้จุดฝึก 1 ครั้ง คืน (สำเร็จ, เหตุผล, EXP ที่ได้)
function BodyService.UseStation(_self: any, player: Player, kind: StationKind, station: BasePart): (boolean, string, number)
	local state = states[player]
	local def = (BodyConfig.Stations :: any)[kind] :: BodyConfig.StationDef?
	if state == nil or def == nil then
		return false, "NotLoaded", 0
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter", 0
	end
	-- Waterfall ใช้เขตของ Part, ท่าอื่นใช้ระยะจาก Part
	if kind == "Waterfall" then
		if not Zone.contains(station, root.Position) then
			return false, "TooFar", 0
		end
	elseif (station.Position - root.Position).Magnitude > BodyConfig.StationMaxDistance then
		return false, "TooFar", 0
	end

	-- กดที่จุดยกหินระหว่างแบก = วางหินคืน เลิกแบก ไม่ได้ EXP (#51: ไม่ให้ผู้เล่นค้างท่าแบก)
	-- ไม่ติดคูลดาวน์และเงื่อนไขฝึก (หิว/ล้า) เหมือนการวางหิน
	-- แต่ต้องแบกมาแล้วอย่างน้อย PUT_BACK_MIN_SECONDS กันกดเบิ้ลแล้ววางคืนทันทีที่ยก
	if kind == "RockPickup" and state.Carrying then
		if os.clock() - state.Carrying.Since < PUT_BACK_MIN_SECONDS then
			return false, "Cooldown", 0
		end
		dropRock(player, state)
		return true, "PutBack", 0
	end

	if os.clock() - (state.LastAction[kind] or 0) < def.CooldownSeconds then
		return false, "Cooldown", 0
	end

	-- วางหินไม่ต้องผ่านเงื่อนไขฝึก (กันหินค้างตอนหิว/ล้า)
	if kind == "RockDrop" then
		local carrying = state.Carrying
		if carrying == nil then
			return false, "NotCarrying", 0
		end
		state.LastAction[kind] = os.clock()
		if os.clock() - carrying.Since > BodyConfig.RockMaxCarrySeconds then
			dropRock(player, state)
			return false, "TooSlow", 0
		end
		if (root.Position - carrying.From).Magnitude < BodyConfig.RockMinDistance then
			return false, "TooClose", 0
		end
		dropRock(player, state)
		local exp = expFor(player, def.Exp)
		grantExp(player, state, exp)
		holdTrainingActivity(player, state)
		return true, "Ok", exp
	end

	local ok, reason = canTrain(player, state)
	if not ok then
		return false, reason, 0
	end
	state.LastAction[kind] = os.clock()

	if kind == "Waterfall" then
		if state.Waterfall then
			stopWaterfall(player, state)
			return true, "Stopped", 0
		end
		state.Waterfall = station
		state.NextWaterfallAt = os.clock() + BodyConfig.WaterfallTickSeconds
		holdTrainingActivity(player, state)
		publish(player, state)
		return true, "Started", 0
	end

	if kind == "RockPickup" then
		if state.Carrying then
			return false, "AlreadyCarrying", 0
		end
		if not payStamina(player, state, def.Stamina) then
			return false, "Overtrained", 0
		end
		state.Carrying = { Since = os.clock(), From = root.Position }
		LifeService:SetSpeedModifier(player, "CarryingRock", BodyConfig.RockCarrySpeedMultiplier)
		holdTrainingActivity(player, state)
		publish(player, state)
		return true, "PickedUp", 0
	end

	-- ชกเสา / ยกน้ำหนัก
	if not payStamina(player, state, def.Stamina) then
		return false, "Overtrained", 0
	end
	local exp = expFor(player, def.Exp)
	grantExp(player, state, exp)
	holdTrainingActivity(player, state)
	return true, "Ok", exp
end

local function setupStation(kind: StationKind, def: BodyConfig.StationDef, part: Instance)
	if not part:IsA("BasePart") or part:FindFirstChild("BodyTrainingPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "BodyTrainingPrompt"
	prompt.ActionText = def.ActionText
	prompt.ObjectText = "ฝึกร่างกาย"
	prompt.MaxActivationDistance = BodyConfig.StationMaxDistance
	prompt.HoldDuration = if kind == "LiftWeights" then 1 else 0
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(function(player: Player)
		local ok, reason, exp = BodyService.UseStation(BodyService, player, kind, part)
		report(player, kind, ok, reason, exp)
	end)
end

-- ---------------------------------------------------------------- other API

function BodyService.IsOvertrained(_self: any, player: Player): boolean
	local state = states[player]
	return state ~= nil and state.Overtrained
end

-- หายกล้ามเนื้อล้า (ยาฟื้นฟู) คืน true ถ้าล้าอยู่และหายแล้ว
function BodyService.ClearOvertraining(_self: any, player: Player): boolean
	local state = states[player]
	if state == nil or overtrainedUntil(player) <= os.time() then
		return false
	end
	setOvertrained(player, state, 0)
	return true
end

-- Body EXP จากยา (ไม่ติดเพดานต่อนาที) คืน (สำเร็จ, เหตุผล, EXP ที่ได้)
function BodyService.GrantPillExp(_self: any, player: Player, amount: number): (boolean, string, number)
	local state = states[player]
	if state == nil then
		return false, "NotLoaded", 0
	end
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
		return false, "InvalidAmount", 0
	end
	local body = DataService:Get(player, "BodyCultivation")
	if body and CultivationMath.isExpFull(body) then
		return false, "ExpFull", 0
	end
	grantExp(player, state, amount)
	return true, "Ok", amount
end

-- Body EXP จากระบบอื่น (มีเพดานต่อนาที) คืน EXP ที่ได้จริง
function BodyService.GrantBodyExp(_self: any, player: Player, amount: number, _source: string?): number
	local state = states[player]
	if state == nil or type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return 0
	end
	if os.clock() - state.ExternalWindowStart >= 60 then
		state.ExternalWindowStart = os.clock()
		state.ExternalGranted = 0
	end
	local allowed = math.min(amount, BodyConfig.ExternalExpPerMinuteCap - state.ExternalGranted)
	if allowed <= 0 then
		return 0
	end
	state.ExternalGranted += allowed
	local exp = allowed * talentMultiplier(player) * LifeService:TrainingEfficiency(player)
	if exp > 0 then
		grantExp(player, state, exp)
	end
	return exp
end

export type BreakthroughInfo = { CanAttempt: boolean, Reason: string, Chance: number, Realm: number }

function BodyService.GetBreakthroughInfo(_self: any, player: Player): BreakthroughInfo
	local body = DataService:Get(player, "BodyCultivation")
	if body == nil then
		return { CanAttempt = false, Reason = "NotLoaded", Chance = 0, Realm = 0 }
	end
	local ok, reason = CultivationMath.canBreakthrough(body)
	local root = rootOf(player)
	local location = if root then locationMultiplierAt(root.Position) else 1
	local chance = CultivationMath.breakthroughChance(body.Realm, breakthroughTalentTier(player), location)
	if ok and root == nil then
		ok, reason = false, "NoCharacter"
	elseif ok and LifeService:GetActivity(player) == "Combat" then
		ok, reason = false, "InCombat"
	elseif ok and isInjured(player) then
		ok, reason = false, "Injured"
	end
	return { CanAttempt = ok, Reason = reason, Chance = chance, Realm = body.Realm }
end

-- ทะลวงขั้นกายา (ต้อง confirm = true) กติกาเดียวกับสายปราณ
function BodyService.Breakthrough(self: any, player: Player, confirm: boolean): (boolean, string, any)
	if confirm ~= true then
		return false, "NeedConfirm", nil
	end
	local info = BodyService.GetBreakthroughInfo(self, player)
	if not info.CanAttempt then
		return false, info.Reason, nil
	end
	local success = rng:NextInteger(1, 100) <= info.Chance
	local lost = 0
	local updated, updateReason = DataService:Update(player, { "BodyCultivation", "Life" }, function(d)
		if not CultivationMath.canBreakthrough(d.BodyCultivation) then
			return false
		end
		if success then
			CultivationMath.applyBreakthroughSuccess(d.BodyCultivation)
		else
			lost = CultivationMath.applyBreakthroughFailure(d.BodyCultivation)
			d.Life.InjuryUntil = os.time() + 120
		end
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then "NotReady" else updateReason, nil
	end
	applyMaxHealth(player)
	local state = states[player]
	if state then
		publish(player, state)
	end
	local body = DataService:Get(player, "BodyCultivation")
	if success and body then
		BodyService.Advanced:Fire(player, body.Realm, body.Stage)
	end
	BodyService.BreakthroughAttempted:Fire(player, success, info.Chance, lost)
	return true, "Ok", { Success = success, Chance = info.Chance, LostExp = lost, Realm = if body then body.Realm else info.Realm }
end

-- ---------------------------------------------------------------- lifecycle

local function onProfileLoaded(player: Player)
	local state: State = {
		LastAction = {},
		ActivityUntil = 0,
		Carrying = nil,
		Waterfall = nil,
		NextWaterfallAt = 0,
		ExternalWindowStart = os.clock(),
		ExternalGranted = 0,
		Overtrained = false,
	}
	states[player] = state
	state.Overtrained = overtrainedUntil(player) > os.time()
	if state.Overtrained then
		LifeService:SetSpeedModifier(player, "Overtraining", BodyConfig.OvertrainingSpeedMultiplier)
	end
	applyMaxHealth(player)
	publish(player, state)
end

local function tickPlayer(player: Player, state: State, dt: number)
	-- กล้ามเนื้อล้า: หมดเวลาแล้วหาย / พักผ่อนหายเร็วขึ้น
	if state.Overtrained then
		local untilTime = overtrainedUntil(player)
		if LifeService:GetActivity(player) == "Rest" then
			untilTime -= (BodyConfig.OvertrainingRestRecoveryMultiplier - 1) * dt
			setOvertrained(player, state, untilTime)
		elseif untilTime <= os.time() then
			setOvertrained(player, state, 0)
		end
	end

	-- น้ำตก: ต้องยืนอยู่ในเขต ใช้ Stamina ต่อเนื่อง ได้ EXP ทุกรอบ
	local waterfall = state.Waterfall
	if waterfall then
		local root = rootOf(player)
		local ok = root ~= nil and waterfall.Parent ~= nil and Zone.contains(waterfall, root.Position)
		if ok then
			local canGo = canTrain(player, state)
			ok = canGo
		end
		if not ok then
			stopWaterfall(player, state)
		elseif not payStamina(player, state, (BodyConfig.Stations :: any).Waterfall.Stamina * dt) then
			stopWaterfall(player, state)
			report(player, "Waterfall", false, "Overtrained", 0)
		else
			holdTrainingActivity(player, state)
			if os.clock() >= state.NextWaterfallAt then
				state.NextWaterfallAt = os.clock() + BodyConfig.WaterfallTickSeconds
				local exp = expFor(player, (BodyConfig.Stations :: any).Waterfall.Exp)
				grantExp(player, state, exp)
				report(player, "Waterfall", true, "Ok", exp)
			end
		end
	end

	-- แบกหินนานเกิน = หินหล่น
	local carrying = state.Carrying
	if carrying then
		if humanoidOf(player) == nil or os.clock() - carrying.Since > BodyConfig.RockMaxCarrySeconds then
			dropRock(player, state)
		else
			holdTrainingActivity(player, state)
		end
	end

	-- หมดช่วงฝึก: คืนสถานะให้ LifeService ตรวจเอง
	if os.clock() > state.ActivityUntil and LifeService:GetActivity(player) == "BodyTraining" then
		LifeService:SetActivity(player, nil)
	end
end

function BodyService.Start(self: any)
	DataService.ProfileLoaded:Connect(onProfileLoaded)
	for _, player in Players:GetPlayers() do
		if DataService:IsLoaded(player) and states[player] == nil then
			onProfileLoaded(player)
		end
	end
	DataService.ProfileReleasing:Connect(function(player: Player)
		states[player] = nil
	end)

	local function watchCharacter(player: Player)
		player.CharacterAdded:Connect(function(character)
			character:WaitForChild("Humanoid", 10)
			local state = states[player]
			if state then
				dropRock(player, state)
				stopWaterfall(player, state)
			end
			applyMaxHealth(player)
		end)
	end
	Players.PlayerAdded:Connect(watchCharacter)
	for _, player in Players:GetPlayers() do
		watchCharacter(player)
	end

	-- จุดฝึกทั้งหมด (รวมที่เพิ่มทีหลัง)
	for kind, def in BodyConfig.Stations :: any do
		for _, part in CollectionService:GetTagged(def.Tag) do
			setupStation(kind, def, part)
		end
		CollectionService:GetInstanceAddedSignal(def.Tag):Connect(function(part)
			setupStation(kind, def, part)
		end)
	end

	-- C→S: () -> BreakthroughInfo
	Net.onInvoke("BodyGetBreakthroughInfo", function(player: Player): BreakthroughInfo
		return BodyService.GetBreakthroughInfo(self, player)
	end, { RateLimit = 4, RatePer = 1 })

	-- C→S: (confirm: boolean) -> (ok, reason, result?)
	Net.onInvoke("BodyBreakthrough", function(player: Player, confirm: any): (boolean, string, any)
		if not Net.Validate.boolean(confirm) then
			return false, "InvalidRequest", nil
		end
		return BodyService.Breakthrough(self, player, confirm)
	end, { RateLimit = 1, RatePer = 2 })

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(1)
			local now = os.clock()
			local dt = now - last
			last = now
			for player, state in states do
				local ok, err = pcall(tickPlayer, player, state, dt)
				if not ok then
					warn("[BodyService] tick ล้มเหลว " .. player.Name .. ": " .. tostring(err))
				end
			end
		end
	end)
end

return BodyService
