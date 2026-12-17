--!strict
-- KarmaService: Karma, ค่าหัว, ชื่อแดง, กติกาโจมตีผู้เล่น และเป้าหมายของทหารยามเมือง
--
-- ระบบต่อสู้ (คนที่ 3) ต้องเรียก:
--   KarmaService:CanAttack(attacker, victim)   -- ก่อนทำดาเมจผู้เล่นต่อผู้เล่น (false = ห้าม)
--   KarmaService:ReportDamage(attacker, victim) -- หลังทำดาเมจสำเร็จ (ใช้หาว่าใครลงมือก่อน/ใครฆ่า)
-- ระบบดวล:      KarmaService:SetConsensualDuel(a, b, true/false)
-- งานฝ่ายธรรมะ: KarmaService:AddKarma(player, 2, "quest:help_villager:<id>")
-- AI ทหารยาม:   KarmaService:GetGuardTargets() / RedNameEnteredTown / RedNameLeftTown
--
-- สถานะที่ client เห็น (attribute บน Player): Karma (number), Bounty (number), RedName (boolean)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local KarmaConfig = require(Shared.Config.KarmaConfig)
local KarmaMath = require(Shared.Util.KarmaMath)
local Signal = require(Shared.Util.Signal)

local DataService = require(script.Parent.DataService)
local Proximity = require(script.Parent.Parent.Util.Proximity)
local Zone = require(script.Parent.Parent.Util.Zone)

export type DeathContext = {
	Killer: Player?, -- ผู้เล่นที่ทำดาเมจล่าสุดภายใน KillCreditSeconds (nil = ตายจาก PvE/อื่น ๆ)
	IsDuel: boolean,
}

local KarmaService = {
	Priority = 15, -- หลัง DataService ก่อน DeathService

	-- (player, karmaValue, bounty, isRedName) ยิงเมื่อ Karma/ค่าหัวเปลี่ยน
	KarmaChanged = Signal.new(),
	-- (player, townPart) คนชื่อแดงเข้าเขตเมืองฝ่ายธรรมะ → ให้ AI ยามไล่ล่า
	RedNameEnteredTown = Signal.new(),
	-- (player) คนชื่อแดงออกจากเขตเมือง หรือไม่ใช่ชื่อแดงแล้ว หรือออกจากเกม
	RedNameLeftTown = Signal.new(),
}

-- ---------------------------------------------------------------- runtime state (ไม่เซฟ)

local function pairKey(a: Player, b: Player): string
	local x, y = a.UserId, b.UserId
	if x > y then
		x, y = y, x
	end
	return tostring(x) .. ":" .. tostring(y)
end

local duels: { [string]: boolean } = {}
-- เรื่องการต่อสู้ระหว่างคู่ผู้เล่น: ใครลงมือก่อน และครั้งล่าสุดเมื่อไร
local engagements: { [string]: { FirstStriker: Player, LastAt: number } } = {}
-- ใครตีผู้เล่นคนนี้ล่าสุด
local lastDamager: { [Player]: { Attacker: Player, At: number } } = {}
-- คนฆ่าเคยได้ Karma จากการฆ่าคนชื่อแดงคนนี้เมื่อไร
local justiceKills: { [Player]: { [number]: number } } = {}
-- คนชื่อแดงที่อยู่ในเขตเมืองตอนนี้
local inTown: { [Player]: BasePart } = {}

-- ---------------------------------------------------------------- helpers

local function publish(player: Player)
	local karma = DataService:Get(player, "Karma")
	if karma == nil then
		return
	end
	local red = KarmaMath.isRedName(karma.Value)
	player:SetAttribute("Karma", karma.Value)
	player:SetAttribute("Bounty", karma.Bounty)
	player:SetAttribute("RedName", red)
	KarmaService.KarmaChanged:Fire(player, karma.Value, karma.Bounty, red)
end

local function positionOf(player: Player): Vector3?
	return Proximity.rootPosition(player)
end

-- ---------------------------------------------------------------- public API

function KarmaService.GetKarma(_self: any, player: Player): KarmaMath.Karma?
	return DataService:Get(player, "Karma")
end

function KarmaService.IsRedName(_self: any, player: Player): boolean
	local karma = DataService:Get(player, "Karma")
	return karma ~= nil and KarmaMath.isRedName(karma.Value)
end

-- ผู้เล่นยืนอยู่ในเขตปลอดภัยไหม
function KarmaService.IsInSafeZone(_self: any, player: Player): boolean
	local position = positionOf(player)
	return position ~= nil and Zone.find(KarmaConfig.SafeZoneTag, position) ~= nil
end

function KarmaService.SetConsensualDuel(_self: any, a: Player, b: Player, active: boolean)
	if a == b then
		return
	end
	duels[pairKey(a, b)] = if active then true else nil
end

function KarmaService.IsInDuel(_self: any, a: Player, b: Player): boolean
	return a ~= b and duels[pairKey(a, b)] == true
end

-- ผู้เล่นตีผู้เล่นได้ไหม: ดวลที่ยินยอมตีได้เสมอ, ฝ่ายใดอยู่ในเขตปลอดภัยตีไม่ได้, นอกนั้นตีได้
function KarmaService.CanAttack(self: any, attacker: Player, victim: Player): (boolean, string)
	if attacker == victim then
		return false, "Self"
	end
	if KarmaService.IsInDuel(self, attacker, victim) then
		return true, "Duel"
	end
	if KarmaService.IsInSafeZone(self, attacker) or KarmaService.IsInSafeZone(self, victim) then
		return false, "SafeZone"
	end
	return true, "Ok"
end

-- บันทึกว่าผู้เล่น attacker ทำดาเมจ victim (เรียกหลังทำดาเมจสำเร็จ)
function KarmaService.ReportDamage(_self: any, attacker: Player, victim: Player)
	if attacker == victim then
		return
	end
	local now = os.clock()
	local key = pairKey(attacker, victim)
	local engagement = engagements[key]
	if engagement == nil or now - engagement.LastAt > KarmaConfig.AggressionWindowSeconds then
		engagements[key] = { FirstStriker = attacker, LastAt = now }
	else
		engagement.LastAt = now
	end
	lastDamager[victim] = { Attacker = attacker, At = now }
end

-- ใครฆ่าผู้เล่นคนนี้ (ใช้ตอนตาย) ไม่เปลี่ยนสถานะ
function KarmaService.GetDeathContext(self: any, victim: Player): DeathContext
	local record = lastDamager[victim]
	if record == nil or os.clock() - record.At > KarmaConfig.KillCreditSeconds or record.Attacker.Parent == nil then
		return { Killer = nil, IsDuel = false }
	end
	return { Killer = record.Attacker, IsDuel = KarmaService.IsInDuel(self, record.Attacker, victim) }
end

-- ใช้ผลการตายกับ Karma ของทั้งสองฝ่าย แล้วล้างสถานะการต่อสู้ของผู้ตาย
-- คืนประเภทการฆ่า (nil ถ้าไม่มีคนฆ่าที่เป็นผู้เล่น)
function KarmaService.ApplyDeathOutcome(self: any, victim: Player, context: DeathContext): KarmaMath.KillKind?
	lastDamager[victim] = nil
	local killer = context.Killer
	if killer == nil then
		return nil
	end

	local key = pairKey(killer, victim)
	local engagement = engagements[key]
	local victimWasAggressor = engagement ~= nil
		and engagement.FirstStriker == victim
		and os.clock() - engagement.LastAt <= KarmaConfig.AggressionWindowSeconds
	engagements[key] = nil

	local killerJustice = justiceKills[killer]
	local lastJustice = killerJustice and killerJustice[victim.UserId]
	local recentlyRewarded = lastJustice ~= nil and os.clock() - lastJustice < KarmaConfig.JusticeRepeatCooldownSeconds

	local outcome = KarmaMath.killOutcome({
		IsDuel = context.IsDuel,
		VictimRedName = KarmaService.IsRedName(self, victim),
		VictimWasAggressor = victimWasAggressor,
		RecentlyRewarded = recentlyRewarded,
	})

	if outcome.Kind == "Justice" and not recentlyRewarded then
		justiceKills[killer] = justiceKills[killer] or {}
		justiceKills[killer][victim.UserId] = os.clock()
	end
	if outcome.KillerKarma ~= 0 or outcome.KillerBounty ~= 0 then
		DataService:UpdateSection(killer, "Karma", function(karma)
			KarmaMath.applyKillerOutcome(karma, outcome)
			return true
		end)
		publish(killer)
	end
	if outcome.ClearVictimBounty then
		DataService:UpdateSection(victim, "Karma", function(karma)
			karma.Bounty = 0
			return true
		end)
		publish(victim)
	end
	return outcome.Kind
end

-- เพิ่ม/ลด Karma จากระบบอื่น (amount จำนวนเต็ม ไม่เป็น 0) transactionId กันให้ซ้ำ
function KarmaService.AddKarma(_self: any, player: Player, amount: number, transactionId: string?): (boolean, string)
	if type(amount) ~= "number" or amount ~= amount or amount == 0 or math.floor(amount) ~= amount or math.abs(amount) > 1000 then
		return false, "InvalidAmount"
	end
	local ok, reason = DataService:UpdateSection(player, "Karma", function(karma)
		karma.Value = KarmaMath.clampKarma(karma.Value + amount)
		return true
	end, transactionId)
	if ok then
		publish(player)
	end
	return ok, reason
end

-- คนชื่อแดงทั้งหมดที่อยู่ในเขตเมืองฝ่ายธรรมะตอนนี้ (ให้ AI ยามเลือกเป้า)
function KarmaService.GetGuardTargets(_self: any): { { Player: Player, Town: BasePart } }
	local targets = {}
	for player, town in inTown do
		table.insert(targets, { Player = player, Town = town })
	end
	return targets
end

-- ---------------------------------------------------------------- lifecycle

local function checkTowns()
	for _, player in Players:GetPlayers() do
		local town: BasePart? = nil
		if KarmaService.IsRedName(KarmaService, player) then
			local position = positionOf(player)
			if position then
				town = Zone.find(KarmaConfig.RighteousTownTag, position)
			end
		end

		local previous = inTown[player]
		if town and previous ~= town then
			inTown[player] = town
			KarmaService.RedNameEnteredTown:Fire(player, town)
		elseif town == nil and previous ~= nil then
			inTown[player] = nil
			KarmaService.RedNameLeftTown:Fire(player)
		end
	end
end

local function cleanupPlayer(player: Player)
	if inTown[player] then
		inTown[player] = nil
		KarmaService.RedNameLeftTown:Fire(player)
	end
	lastDamager[player] = nil
	justiceKills[player] = nil
	for victim, record in lastDamager do
		if record.Attacker == player then
			lastDamager[victim] = nil
		end
	end
	local prefix = tostring(player.UserId)
	for key in engagements do
		local a, b = string.match(key, "^(%d+):(%d+)$")
		if a == prefix or b == prefix then
			engagements[key] = nil
		end
	end
	for key in duels do
		local a, b = string.match(key, "^(%d+):(%d+)$")
		if a == prefix or b == prefix then
			duels[key] = nil
		end
	end
end

function KarmaService.Start(_self: any)
	DataService.ProfileLoaded:Connect(function(player: Player)
		publish(player)
	end)
	for _, player in Players:GetPlayers() do
		if DataService:IsLoaded(player) then
			publish(player)
		end
	end
	Players.PlayerRemoving:Connect(cleanupPlayer)

	task.spawn(function()
		while true do
			task.wait(KarmaConfig.TownCheckIntervalSeconds)
			local ok, err = pcall(checkTowns)
			if not ok then
				warn("[KarmaService] ตรวจเขตเมืองล้มเหลว: " .. tostring(err))
			end
		end
	end)
end

return KarmaService
