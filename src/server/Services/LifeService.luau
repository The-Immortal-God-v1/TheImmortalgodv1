--!strict
-- LifeService: ความหิว หิวน้ำ Stamina วิ่งเร็ว และการกิน/ดื่ม/กินยา
--
-- ระบบอื่นใช้:
--   LifeService:SetActivity(player, "Meditation")   -- บอกสถานะ (nil = กลับไปตรวจเอง: Idle/Walking/Running)
--   LifeService:TrySpendStamina(player, 15)          -- dash/parry/ฝึกกาย คืน false ถ้าไม่พอ (ไม่หัก)
--   LifeService:CanTrain(player) / TrainingEfficiency(player) -- ระบบฝึกตนใช้คูณ EXP
--   LifeService.NeedsDepleted:Connect(function(player) ... end) -- หิวหรือหิวน้ำหมด → ยกเลิกสมาธิ/ฝึก
-- HUD อ่าน attribute บน Player: Hunger, Thirst, Stamina, MaxStamina, Activity
--
-- Hunger/Thirst เก็บใน runtime แล้วเซฟลงข้อมูลผู้เล่นทุก CommitEverySeconds และตอนออกเกม
-- Stamina เป็นค่า runtime (เข้าเกมใหม่ได้เต็ม) ไม่มีการอดตาย

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local InventoryMath = require(Shared.Util.InventoryMath)
local ItemConfig = require(Shared.Config.ItemConfig)
local LifeConfig = require(Shared.Config.LifeConfig)
local LifeMath = require(Shared.Util.LifeMath)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)

type Activity = LifeConfig.Activity

type State = {
	Hunger: number,
	Thirst: number,
	Stamina: number,
	MaxStamina: number,
	ExplicitActivity: Activity?,
	Activity: Activity,
	WantsSprint: boolean,
	Sprinting: boolean,
	LastStaminaSpend: number, -- os.clock()
	LastConsume: number, -- os.clock()
	LastCommit: number, -- os.clock()
	Depleted: boolean,
	QiRealm: number,
	SpeedModifiers: { [string]: number }, -- ตัวคูณความเร็วจากระบบอื่น (เช่น Overtraining)
}

local VALID_ACTIVITIES: { [string]: boolean } = {
	Idle = true,
	Walking = true,
	Running = true,
	Combat = true,
	Meditation = true,
	BodyTraining = true,
	Work = true,
	Rest = true,
}

local LifeService = {
	Priority = 25,
	-- (player) หิวหรือหิวน้ำเพิ่งหมด (ยิงครั้งเดียวต่อการหมด)
	NeedsDepleted = Signal.new(),
}

local states: { [Player]: State } = {}

-- ---------------------------------------------------------------- helpers

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

-- ผู้เล่นกำลังเคลื่อนที่ไหม (ใช้ความเร็วแนวราบของ HumanoidRootPart ซึ่ง server เห็น)
local function isMoving(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return false
	end
	local velocity = root.AssemblyLinearVelocity
	return Vector3.new(velocity.X, 0, velocity.Z).Magnitude > LifeConfig.MovingSpeedThreshold
end

local function publish(player: Player, state: State)
	player:SetAttribute("Hunger", math.floor(state.Hunger * 10 + 0.5) / 10)
	player:SetAttribute("Thirst", math.floor(state.Thirst * 10 + 0.5) / 10)
	player:SetAttribute("Stamina", math.floor(state.Stamina))
	player:SetAttribute("MaxStamina", state.MaxStamina)
	player:SetAttribute("Activity", state.Activity)
end

-- ความเร็วเดิน = (วิ่งเร็ว/เดิน) × ตัวคูณทุกตัวจากระบบอื่น
local function applySpeed(player: Player, state: State)
	local humanoid = humanoidOf(player)
	if humanoid == nil then
		return
	end
	local speed = if state.Sprinting then LifeConfig.SprintSpeed else LifeConfig.WalkSpeed
	for _, multiplier in state.SpeedModifiers do
		speed *= multiplier
	end
	humanoid.WalkSpeed = speed
end

local function setSprinting(player: Player, state: State, sprinting: boolean)
	if state.Sprinting == sprinting then
		return
	end
	state.Sprinting = sprinting
	applySpeed(player, state)
end

-- เซฟ Hunger/Thirst ปัจจุบันลงข้อมูลผู้เล่น (ไม่ yield)
local function commit(player: Player, state: State)
	DataService:UpdateSection(player, "Life", function(life)
		life.Hunger = LifeMath.clampNeed(state.Hunger)
		life.Thirst = LifeMath.clampNeed(state.Thirst)
		return true
	end)
	state.LastCommit = os.clock()
end

local function refreshFromProfile(player: Player, state: State)
	local qi = DataService:Get(player, "QiCultivation")
	local body = DataService:Get(player, "BodyCultivation")
	if qi then
		state.QiRealm = qi.Realm
	end
	if body then
		state.MaxStamina = LifeMath.maxStamina(body.Realm, body.Stage)
		state.Stamina = math.min(state.Stamina, state.MaxStamina)
	end
end

local function onProfileLoaded(player: Player)
	local life = DataService:Get(player, "Life")
	if life == nil then
		return
	end
	local state: State = {
		Hunger = life.Hunger,
		Thirst = life.Thirst,
		Stamina = LifeConfig.StaminaBase,
		MaxStamina = LifeConfig.StaminaBase,
		ExplicitActivity = nil,
		Activity = "Idle",
		WantsSprint = false,
		Sprinting = false,
		LastStaminaSpend = 0,
		LastConsume = 0,
		LastCommit = os.clock(),
		Depleted = life.Hunger <= 0 or life.Thirst <= 0,
		QiRealm = 0,
		SpeedModifiers = {},
	}
	refreshFromProfile(player, state)
	state.Stamina = state.MaxStamina
	states[player] = state
	publish(player, state)
end

-- ---------------------------------------------------------------- tick

local function detectActivity(player: Player, state: State): Activity
	if state.ExplicitActivity then
		return state.ExplicitActivity
	end
	if humanoidOf(player) and isMoving(player) then
		return if state.Sprinting then "Running" else "Walking"
	end
	return "Idle"
end

local function tickPlayer(player: Player, state: State, dt: number, refresh: boolean)
	if refresh then
		refreshFromProfile(player, state)
	end

	-- วิ่งเร็ว: เริ่มได้ถ้ามี Stamina พอ หยุดเมื่อหมดหรือมีสถานะอื่นกำหนดไว้
	local humanoid = humanoidOf(player)
	local moving = humanoid ~= nil and isMoving(player)
	if state.WantsSprint and state.ExplicitActivity == nil and humanoid ~= nil then
		if not state.Sprinting and state.Stamina >= LifeConfig.SprintMinStaminaToStart then
			setSprinting(player, state, true)
		end
	elseif state.Sprinting then
		setSprinting(player, state, false)
	end
	if state.Sprinting and moving then
		state.Stamina -= LifeConfig.SprintCostPerSecond * dt
		state.LastStaminaSpend = os.clock()
		if state.Stamina <= 0 then
			state.Stamina = 0
			state.WantsSprint = false
			setSprinting(player, state, false)
		end
	end

	state.Activity = detectActivity(player, state)

	-- หิว/หิวน้ำลดตามสถานะ
	local hungerLoss, thirstLoss = LifeMath.drain(state.Activity, dt, state.QiRealm)
	state.Hunger = LifeMath.clampNeed(state.Hunger - hungerLoss)
	state.Thirst = LifeMath.clampNeed(state.Thirst - thirstLoss)

	local depleted = state.Hunger <= 0 or state.Thirst <= 0
	if depleted and not state.Depleted then
		LifeService.NeedsDepleted:Fire(player)
	end
	state.Depleted = depleted

	-- Stamina ฟื้น (ไม่ฟื้นระหว่างวิ่งเร็ว และหลังใช้ไม่นาน)
	if not (state.Sprinting and moving) and os.clock() - state.LastStaminaSpend >= LifeConfig.StaminaRegenDelaySeconds then
		local regen = LifeMath.staminaRegenPerSecond(state.Activity, state.Hunger, state.Thirst)
		state.Stamina = math.min(state.MaxStamina, state.Stamina + regen * dt)
	end

	if os.clock() - state.LastCommit >= LifeConfig.CommitEverySeconds then
		commit(player, state)
	end
	publish(player, state)
end

-- ---------------------------------------------------------------- public API

-- ตั้งสถานะจากระบบอื่น (nil = ให้ LifeService ตรวจเองจากการเคลื่อนที่)
function LifeService.SetActivity(_self: any, player: Player, activity: Activity?)
	local state = states[player]
	if state == nil then
		return
	end
	if activity ~= nil and not VALID_ACTIVITIES[activity] then
		warn("[LifeService] SetActivity: ไม่รู้จักสถานะ " .. tostring(activity))
		return
	end
	state.ExplicitActivity = activity
	if activity ~= nil then
		state.WantsSprint = false
		setSprinting(player, state, false)
	end
	state.Activity = detectActivity(player, state)
	publish(player, state)
end

function LifeService.GetActivity(_self: any, player: Player): Activity?
	local state = states[player]
	return if state then state.Activity else nil
end

-- ตั้งตัวคูณความเร็วเดินจากระบบอื่น (multiplier = nil เพื่อลบ) เช่น
--   LifeService:SetSpeedModifier(player, "Overtraining", 0.6)
-- ตัวคูณทุกตัวคูณกัน และใช้ทั้งตอนเดินและวิ่งเร็ว
function LifeService.SetSpeedModifier(_self: any, player: Player, source: string, multiplier: number?)
	local state = states[player]
	if state == nil then
		return
	end
	if multiplier ~= nil and (type(multiplier) ~= "number" or multiplier ~= multiplier or multiplier < 0) then
		warn("[LifeService] SetSpeedModifier: ตัวคูณไม่ถูกต้อง " .. tostring(multiplier))
		return
	end
	state.SpeedModifiers[source] = multiplier
	applySpeed(player, state)
end

-- ใช้ Stamina ทันที คืน false (ไม่หัก) ถ้าไม่พอ
function LifeService.TrySpendStamina(_self: any, player: Player, amount: number): boolean
	local state = states[player]
	if state == nil or type(amount) ~= "number" or amount ~= amount or amount < 0 then
		return false
	end
	if state.Stamina < amount then
		return false
	end
	state.Stamina -= amount
	state.LastStaminaSpend = os.clock()
	publish(player, state)
	return true
end

function LifeService.GetStamina(_self: any, player: Player): (number, number)
	local state = states[player]
	if state == nil then
		return 0, 0
	end
	return state.Stamina, state.MaxStamina
end

function LifeService.GetNeeds(_self: any, player: Player): (number, number)
	local state = states[player]
	if state == nil then
		return 0, 0
	end
	return state.Hunger, state.Thirst
end

-- ประสิทธิภาพการฝึก 0..1 (0 = ฝึกไม่ได้เพราะหิว/หิวน้ำหมด)
function LifeService.TrainingEfficiency(_self: any, player: Player): number
	local state = states[player]
	if state == nil then
		return 0
	end
	return LifeMath.trainingEfficiency(state.Hunger, state.Thirst)
end

function LifeService.CanTrain(self: any, player: Player): boolean
	return LifeService.TrainingEfficiency(self, player) > 0
end

-- ผลพิเศษของยา (EXP ปราณ/กาย, โบนัสทะลวง, หายล้า/บาดเจ็บ) — AlchemyService ลงทะเบียนตอน Init
-- Check: ยานี้มีผลกับผู้เล่นตอนนี้ไหม (ไม่มีผล = ไม่เสียยา) / Apply: ใช้ผลหลังลบยาออกจากกระเป๋าแล้ว
export type SpecialEffectHandler = {
	Check: (player: Player, effect: any) -> (boolean, string?),
	Apply: (player: Player, effect: any) -> (),
}
local specialHandler: SpecialEffectHandler? = nil

function LifeService.SetSpecialEffectHandler(_self: any, handler: SpecialEffectHandler)
	specialHandler = handler
end

-- กิน/ดื่ม/กินยา 1 ชิ้นจากกระเป๋า คืน (สำเร็จ, เหตุผล)
function LifeService.Consume(_self: any, player: Player, itemId: string): (boolean, string)
	local state = states[player]
	if state == nil then
		return false, "NotLoaded"
	end
	local def = ItemConfig.get(itemId)
	if def == nil then
		return false, "UnknownItem"
	end
	local effect = def.Effect
	if effect == nil then
		return false, "NotConsumable"
	end
	if os.clock() - state.LastConsume < LifeConfig.ConsumeCooldownSeconds then
		return false, "Cooldown"
	end
	local humanoid = humanoidOf(player)
	if humanoid == nil then
		return false, "NoCharacter"
	end

	local newHunger, newThirst, heal, useful = LifeMath.consumeResult(effect, state.Hunger, state.Thirst, humanoid.MaxHealth - humanoid.Health)
	local special: boolean, specialReason: string? = false, nil
	if specialHandler then
		special, specialReason = specialHandler.Check(player, effect)
	end
	if not useful and not special then
		return false, specialReason or "NoEffect"
	end

	local failReason = "Ok"
	local updated, updateReason = DataService:Update(player, { "Inventory", "Life" }, function(d)
		local removed, removeReason = InventoryMath.applyRemove(d.Inventory, itemId, 1)
		if not removed then
			failReason = removeReason
			return false
		end
		d.Life.Hunger = newHunger
		d.Life.Thirst = newThirst
		return true
	end)
	if not updated then
		return false, if updateReason == "Aborted" then failReason else updateReason
	end

	state.Hunger = newHunger
	state.Thirst = newThirst
	state.LastConsume = os.clock()
	state.LastCommit = os.clock()
	state.Depleted = newHunger <= 0 or newThirst <= 0
	if heal > 0 then
		humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + heal)
	end
	publish(player, state)
	if special and specialHandler then
		specialHandler.Apply(player, effect)
	end
	return true, "Ok"
end

-- ---------------------------------------------------------------- lifecycle

function LifeService.Start(self: any)
	DataService.ProfileLoaded:Connect(onProfileLoaded)
	for _, player in Players:GetPlayers() do
		if DataService:IsLoaded(player) and states[player] == nil then
			onProfileLoaded(player)
		end
	end
	-- เซฟครั้งสุดท้ายก่อนออก (handler ไม่ yield จึงยังเซฟทัน)
	DataService.ProfileReleasing:Connect(function(player: Player)
		local state = states[player]
		if state then
			commit(player, state)
		end
		states[player] = nil
	end)

	-- ตัวละครเกิดใหม่: เลิกวิ่งเร็ว และให้ Stamina เต็ม
	local function watchCharacter(player: Player)
		player.CharacterAdded:Connect(function()
			local state = states[player]
			if state then
				state.Sprinting = false
				state.WantsSprint = false
				state.Stamina = state.MaxStamina
				task.defer(applySpeed, player, state) -- ตัวคูณความเร็วยังมีผลหลังเกิดใหม่
			end
		end)
	end
	Players.PlayerAdded:Connect(watchCharacter)
	for _, player in Players:GetPlayers() do
		watchCharacter(player)
	end

	-- C→S: (wantsSprint: boolean) กด/ปล่อย Shift หรือปุ่มวิ่งบนมือถือ
	Net.onEvent("LifeSetSprint", function(player: Player, wants: any)
		if not Net.Validate.boolean(wants) then
			return
		end
		local state = states[player]
		if state then
			state.WantsSprint = wants
		end
	end, { RateLimit = 10, RatePer = 1 })

	-- C→S: (itemId) -> (ok, reason)
	Net.onInvoke("LifeConsume", function(player: Player, itemId: any): (boolean, string)
		if not Net.Validate.id(itemId) then
			return false, "InvalidRequest"
		end
		return LifeService.Consume(self, player, itemId)
	end, { RateLimit = 4, RatePer = 1 })

	task.spawn(function()
		local last = os.clock()
		local refreshCounter = 0
		while true do
			task.wait(LifeConfig.TickSeconds)
			local now = os.clock()
			local dt = now - last
			last = now
			refreshCounter += 1
			local refresh = refreshCounter % 5 == 0
			for player, state in states do
				local ok, err = pcall(tickPlayer, player, state, dt, refresh)
				if not ok then
					warn("[LifeService] tick ล้มเหลว " .. player.Name .. ": " .. tostring(err))
				end
			end
		end
	end)
end

return LifeService
