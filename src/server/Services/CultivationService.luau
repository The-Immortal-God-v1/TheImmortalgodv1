--!strict
-- CultivationService: นั่งสมาธิฝึกปราณ, Qi สำหรับต่อสู้, ดูดซับหินวิญญาณ และทะลวงขั้น
--
-- ระบบอื่นใช้:
--   CultivationService:TrySpendQi(player, 20)       -- ระบบต่อสู้ (คนที่ 3) ใช้ Qi ร่ายสกิล
--   CultivationService:GetQi(player)                -- (ปัจจุบัน, สูงสุด)
--   CultivationService:StopMeditating(player)       -- หยุดสมาธิจากระบบอื่น
--   CultivationService:GetLocationMultiplier(player)
--   CultivationService:GrantPillExp(player, 150)          -- ยาเพิ่ม EXP ปราณ (Issue #28)
--   CultivationService:AddBreakthroughBonus(player, 15, 600) -- ยาทะลวงขั้น: +% โอกาสครั้งถัดไป
-- HUD อ่าน attribute บน Player: QiRealm, QiStage, QiExp, QiExpRequired, Qi, MaxQi, Meditating, QiExpPerTick, InjuredUntil

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local CultivationConfig = require(Shared.Config.CultivationConfig)
local CultivationMath = require(Shared.Util.CultivationMath)
local CurrencyMath = require(Shared.Util.CurrencyMath)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)
local LifeService = require(script.Parent.LifeService)
local Zone = require(script.Parent.Parent.Util.Zone)

type State = {
	Meditating: boolean,
	NextExpAt: number, -- os.clock()
	Qi: number,
	MaxQi: number,
	LastAbsorb: number,
	LastHealth: number,
	HealthConnection: RBXScriptConnection?,
	BreakthroughBonus: number, -- % ที่บวกเพิ่มในการทะลวงครั้งถัดไป (จากยา)
	BreakthroughBonusUntil: number, -- os.clock()
}

export type BreakthroughInfo = {
	CanAttempt: boolean,
	Reason: string,
	Chance: number,
	Realm: number,
}

local CultivationService = {
	Priority = 35, -- หลัง LifeService
	-- (player, realm, stage) ขึ้นขั้นย่อย/เข้าขอบเขตแรก/ทะลวงสำเร็จ
	Advanced = Signal.new(),
	-- (player, success, chance, lostExp)
	BreakthroughAttempted = Signal.new(),
}

local states: { [Player]: State } = {}
local rng = Random.new()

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

local function isMoving(root: BasePart): boolean
	local v = root.AssemblyLinearVelocity
	return Vector3.new(v.X, 0, v.Z).Magnitude > CultivationConfig.MoveCancelSpeed
end

local function isInjured(player: Player): boolean
	local life = DataService:Get(player, "Life")
	return life ~= nil and life.InjuryUntil > os.time()
end

local function talentTier(player: Player): number
	local talent = DataService:Get(player, "Talent")
	return if talent then talent.SpiritualRoot else 0
end

-- ตัวคูณสถานที่สูงสุดจากเขตที่ยืนอยู่ (1 = ที่ธรรมดา)
local function locationMultiplierAt(position: Vector3): number
	local best = 1
	if Zone.find(CultivationConfig.ForbiddenLandTag, position) then
		best = CultivationConfig.ForbiddenLandMultiplier
	end
	for _, part in CollectionService:GetTagged(CultivationConfig.CultivationSpotTag) do
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) and Zone.contains(part, position) then
			local value = part:GetAttribute("Multiplier")
			if type(value) == "number" and value == value then
				best = math.max(best, math.clamp(value, CultivationConfig.SpotMultiplierMin, CultivationConfig.SpotMultiplierMax))
			end
		end
	end
	return best
end

local function publish(player: Player, state: State)
	local qi = DataService:Get(player, "QiCultivation")
	if qi then
		player:SetAttribute("QiRealm", qi.Realm)
		player:SetAttribute("QiStage", qi.Stage)
		player:SetAttribute("QiExp", math.floor(qi.EXP))
		player:SetAttribute("QiExpRequired", CultivationMath.requiredExp(qi.Realm, math.max(qi.Stage, 1)))
	end
	player:SetAttribute("Qi", math.floor(state.Qi))
	player:SetAttribute("MaxQi", state.MaxQi)
	player:SetAttribute("Meditating", state.Meditating)
	player:SetAttribute("BreakthroughBonus", if os.clock() < state.BreakthroughBonusUntil then state.BreakthroughBonus else 0)
	local life = DataService:Get(player, "Life")
	player:SetAttribute("InjuredUntil", if life then life.InjuryUntil else 0)
end

local function refreshMaxQi(player: Player, state: State)
	local qi = DataService:Get(player, "QiCultivation")
	if qi then
		state.MaxQi = CultivationMath.maxQi(qi.Realm, qi.Stage)
		state.Qi = math.min(state.Qi, state.MaxQi)
	end
end

local function stop(player: Player, state: State, resetActivity: boolean)
	if not state.Meditating then
		return
	end
	state.Meditating = false
	if state.HealthConnection then
		state.HealthConnection:Disconnect()
		state.HealthConnection = nil
	end
	if resetActivity and LifeService:GetActivity(player) == "Meditation" then
		LifeService:SetActivity(player, nil)
	end
	player:SetAttribute("QiExpPerTick", 0)
	publish(player, state)
end

-- เพิ่ม EXP ปราณ (ไม่ yield) คืนผลการขึ้นขั้น
local function grantExp(player: Player, state: State, amount: number): CultivationMath.ExpResult?
	local result: CultivationMath.ExpResult? = nil
	DataService:UpdateSection(player, "QiCultivation", function(track)
		result = CultivationMath.applyExp(track, amount)
		return true
	end)
	if result and (result.StagesGained > 0 or result.EnteredFirstRealm) then
		refreshMaxQi(player, state)
		local qi = DataService:Get(player, "QiCultivation")
		if qi then
			CultivationService.Advanced:Fire(player, qi.Realm, qi.Stage)
		end
	end
	return result
end

-- ---------------------------------------------------------------- public API

function CultivationService.GetLocationMultiplier(_self: any, player: Player): number
	local root = rootOf(player)
	return if root then locationMultiplierAt(root.Position) else 1
end

function CultivationService.GetQi(_self: any, player: Player): (number, number)
	local state = states[player]
	if state == nil then
		return 0, 0
	end
	return state.Qi, state.MaxQi
end

-- ใช้ Qi (ระบบต่อสู้) คืน false ถ้าไม่พอ (ไม่หัก)
function CultivationService.TrySpendQi(_self: any, player: Player, amount: number): boolean
	local state = states[player]
	if state == nil or type(amount) ~= "number" or amount ~= amount or amount < 0 or state.Qi < amount then
		return false
	end
	state.Qi -= amount
	publish(player, state)
	return true
end

function CultivationService.IsMeditating(_self: any, player: Player): boolean
	local state = states[player]
	return state ~= nil and state.Meditating
end

function CultivationService.StopMeditating(_self: any, player: Player)
	local state = states[player]
	if state then
		stop(player, state, true)
	end
end

-- เริ่มนั่งสมาธิ คืน (สำเร็จ, เหตุผล)
function CultivationService.StartMeditating(_self: any, player: Player): (boolean, string)
	local state = states[player]
	if state == nil then
		return false, "NotLoaded"
	end
	if state.Meditating then
		return true, "Ok"
	end
	local root = rootOf(player)
	if root == nil then
		return false, "NoCharacter"
	end
	if isMoving(root) then
		return false, "Moving"
	end
	if LifeService:GetActivity(player) == "Combat" then
		return false, "InCombat"
	end
	if isInjured(player) then
		return false, "Injured"
	end
	if not LifeService:CanTrain(player) then
		return false, "TooHungry"
	end

	LifeService:SetActivity(player, "Meditation")
	state.Meditating = true
	state.NextExpAt = os.clock() + CultivationConfig.ExpTickSeconds
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	state.LastHealth = humanoid.Health
	state.HealthConnection = humanoid.HealthChanged:Connect(function(health: number)
		-- โดนดาเมจ = หลุดสมาธิ
		if health < state.LastHealth then
			stop(player, state, true)
		end
		state.LastHealth = health
	end)
	publish(player, state)
	return true, "Ok"
end

-- ดูดซับหินวิญญาณ 1 ก้อน (ต้องนั่งสมาธิอยู่) คืน (สำเร็จ, เหตุผล, EXP ที่ได้)
function CultivationService.AbsorbSpiritStone(_self: any, player: Player): (boolean, string, number)
	local state = states[player]
	if state == nil then
		return false, "NotLoaded", 0
	end
	if not state.Meditating then
		return false, "NotMeditating", 0
	end
	if os.clock() - state.LastAbsorb < CultivationConfig.AbsorbCooldownSeconds then
		return false, "Cooldown", 0
	end

	local amount = CultivationConfig.SpiritStoneAbsorbExp * CultivationMath.talentMultiplier(talentTier(player))
	local failReason = "Ok"
	local updated, updateReason = DataService:Update(player, { "Currency", "QiCultivation" }, function(d)
		if CultivationMath.isExpFull(d.QiCultivation) then
			failReason = "ExpFull"
			return false
		end
		local paid, payReason = CurrencyMath.applySpend(d.Currency, { SpiritStone = 1 })
		if not paid then
			failReason = payReason
			return false
		end
		CultivationMath.applyExp(d.QiCultivation, amount)
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason, 0
	end
	state.LastAbsorb = os.clock()
	refreshMaxQi(player, state)
	publish(player, state)
	return true, "Ok", amount
end

-- EXP ปราณเต็มขั้น 9 แล้ว (ต้องทะลวงก่อนจึงได้ EXP เพิ่ม)
function CultivationService.IsExpFull(_self: any, player: Player): boolean
	local qi = DataService:Get(player, "QiCultivation")
	return qi ~= nil and CultivationMath.isExpFull(qi)
end

-- EXP ปราณจากยา คืน (สำเร็จ, เหตุผล, EXP ที่ได้)
function CultivationService.GrantPillExp(self: any, player: Player, amount: number): (boolean, string, number)
	local state = states[player]
	if state == nil then
		return false, "NotLoaded", 0
	end
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
		return false, "InvalidAmount", 0
	end
	if CultivationService.IsExpFull(self, player) then
		return false, "ExpFull", 0
	end
	grantExp(player, state, amount)
	publish(player, state)
	return true, "Ok", amount
end

-- โบนัสโอกาสทะลวงขั้นครั้งถัดไป (ไม่ซ้อนกัน ใช้ค่าที่มากกว่า) หมดเมื่อทะลวงหรือครบเวลา
function CultivationService.AddBreakthroughBonus(_self: any, player: Player, bonus: number, seconds: number): (boolean, string)
	local state = states[player]
	if state == nil then
		return false, "NotLoaded"
	end
	if type(bonus) ~= "number" or bonus ~= bonus or bonus <= 0 or type(seconds) ~= "number" or seconds ~= seconds or seconds <= 0 then
		return false, "InvalidAmount"
	end
	local active = os.clock() < state.BreakthroughBonusUntil
	if active and state.BreakthroughBonus >= bonus then
		return false, "AlreadyActive"
	end
	state.BreakthroughBonus = bonus
	state.BreakthroughBonusUntil = os.clock() + seconds
	publish(player, state)
	return true, "Ok"
end

function CultivationService.GetBreakthroughBonus(_self: any, player: Player): number
	local state = states[player]
	if state == nil or os.clock() >= state.BreakthroughBonusUntil then
		return 0
	end
	return state.BreakthroughBonus
end

-- ข้อมูลการทะลวง (ให้ UI แสดงก่อนกดยืนยัน)
function CultivationService.GetBreakthroughInfo(_self: any, player: Player): BreakthroughInfo
	local qi = DataService:Get(player, "QiCultivation")
	if qi == nil then
		return { CanAttempt = false, Reason = "NotLoaded", Chance = 0, Realm = 0 }
	end
	local ok, reason = CultivationMath.canBreakthrough(qi)
	local root = rootOf(player)
	local location = if root then locationMultiplierAt(root.Position) else 1
	local chance = CultivationMath.breakthroughChance(qi.Realm, talentTier(player), location)
	local bonus = CultivationService.GetBreakthroughBonus(_self, player)
	if bonus > 0 then
		chance = math.min(CultivationConfig.BreakthroughMaxChance, chance + bonus)
	end
	if ok and root == nil then
		ok, reason = false, "NoCharacter"
	elseif ok and LifeService:GetActivity(player) == "Combat" then
		ok, reason = false, "InCombat"
	elseif ok and isInjured(player) then
		ok, reason = false, "Injured"
	end
	return { CanAttempt = ok, Reason = reason, Chance = chance, Realm = qi.Realm }
end

-- ทะลวงขั้น (ต้อง confirm = true) คืน (สำเร็จในการลอง, เหตุผล, ผล)
function CultivationService.Breakthrough(self: any, player: Player, confirm: boolean): (boolean, string, any)
	if confirm ~= true then
		return false, "NeedConfirm", nil
	end
	local info = CultivationService.GetBreakthroughInfo(self, player)
	if not info.CanAttempt then
		return false, info.Reason, nil
	end

	local success = rng:NextInteger(1, 100) <= info.Chance
	local lost = 0
	local updated, updateReason = DataService:Update(player, { "QiCultivation", "Life" }, function(d)
		-- ตรวจซ้ำใน Update (กันกดซ้อน)
		if not CultivationMath.canBreakthrough(d.QiCultivation) then
			return false
		end
		if success then
			CultivationMath.applyBreakthroughSuccess(d.QiCultivation)
		else
			lost = CultivationMath.applyBreakthroughFailure(d.QiCultivation)
			d.Life.InjuryUntil = os.time() + CultivationConfig.BreakthroughFailInjurySeconds
		end
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then "NotReady" else updateReason, nil
	end

	local state = states[player]
	if state then
		-- โบนัสจากยาใช้ได้ครั้งเดียว
		state.BreakthroughBonus = 0
		state.BreakthroughBonusUntil = 0
		if not success then
			stop(player, state, true) -- บาดเจ็บ: หลุดสมาธิ
		end
		refreshMaxQi(player, state)
		publish(player, state)
	end
	local qi = DataService:Get(player, "QiCultivation")
	if success and qi then
		CultivationService.Advanced:Fire(player, qi.Realm, qi.Stage)
	end
	CultivationService.BreakthroughAttempted:Fire(player, success, info.Chance, lost)
	return true, "Ok", {
		Success = success,
		Chance = info.Chance,
		LostExp = lost,
		Realm = if qi then qi.Realm else info.Realm,
	}
end

-- ---------------------------------------------------------------- lifecycle

local function onProfileLoaded(player: Player)
	local state: State = {
		Meditating = false,
		NextExpAt = 0,
		Qi = 0,
		MaxQi = 0,
		LastAbsorb = 0,
		LastHealth = 0,
		HealthConnection = nil,
		BreakthroughBonus = 0,
		BreakthroughBonusUntil = 0,
	}
	states[player] = state
	refreshMaxQi(player, state)
	state.Qi = state.MaxQi -- เข้าเกมได้ Qi เต็ม
	publish(player, state)
end

local function tickPlayer(player: Player, state: State)
	if not state.Meditating then
		return
	end
	local root = rootOf(player)
	if root == nil or isMoving(root) or LifeService:GetActivity(player) ~= "Meditation" or not LifeService:CanTrain(player) then
		-- ตาย ขยับ ถูกระบบอื่นเปลี่ยนสถานะ หรือหิวหมด = หลุดสมาธิ
		stop(player, state, LifeService:GetActivity(player) == "Meditation")
		return
	end

	local location = locationMultiplierAt(root.Position)
	local perTick = CultivationMath.expPerTick(talentTier(player), location, LifeService:TrainingEfficiency(player))
	player:SetAttribute("QiExpPerTick", math.floor(perTick * 10 + 0.5) / 10)

	if os.clock() >= state.NextExpAt then
		state.NextExpAt = os.clock() + CultivationConfig.ExpTickSeconds
		grantExp(player, state, perTick)
		state.Qi = math.min(state.MaxQi, state.Qi + state.MaxQi * CultivationConfig.QiRegenFractionPerTick)
		publish(player, state)
	end
end

function CultivationService.Start(self: any)
	DataService.ProfileLoaded:Connect(onProfileLoaded)
	for _, player in Players:GetPlayers() do
		if DataService:IsLoaded(player) and states[player] == nil then
			onProfileLoaded(player)
		end
	end
	DataService.ProfileReleasing:Connect(function(player: Player)
		local state = states[player]
		if state and state.HealthConnection then
			state.HealthConnection:Disconnect()
		end
		states[player] = nil
	end)
	LifeService.NeedsDepleted:Connect(function(player: Player)
		local state = states[player]
		if state then
			stop(player, state, true)
		end
	end)

	local options: Net.HandlerOptions = { RateLimit = 4, RatePer = 1 }

	-- C→S: (on: boolean) -> (ok, reason)
	Net.onInvoke("CultivationSetMeditating", function(player: Player, on: any): (boolean, string)
		if not Net.Validate.boolean(on) then
			return false, "InvalidRequest"
		end
		if on then
			return CultivationService.StartMeditating(self, player)
		end
		CultivationService.StopMeditating(self, player)
		return true, "Ok"
	end, options)

	-- C→S: () -> (ok, reason, expGained)
	Net.onInvoke("CultivationAbsorbStone", function(player: Player): (boolean, string, number)
		return CultivationService.AbsorbSpiritStone(self, player)
	end, options)

	-- C→S: () -> BreakthroughInfo
	Net.onInvoke("CultivationGetBreakthroughInfo", function(player: Player): BreakthroughInfo
		return CultivationService.GetBreakthroughInfo(self, player)
	end, options)

	-- C→S: (confirm: boolean) -> (ok, reason, result?)
	Net.onInvoke("CultivationBreakthrough", function(player: Player, confirm: any): (boolean, string, any)
		if not Net.Validate.boolean(confirm) then
			return false, "InvalidRequest", nil
		end
		return CultivationService.Breakthrough(self, player, confirm)
	end, { RateLimit = 1, RatePer = 2 })

	task.spawn(function()
		while true do
			task.wait(1)
			for player, state in states do
				local ok, err = pcall(tickPlayer, player, state)
				if not ok then
					warn("[CultivationService] tick ล้มเหลว " .. player.Name .. ": " .. tostring(err))
				end
			end
		end
	end)
end

return CultivationService
