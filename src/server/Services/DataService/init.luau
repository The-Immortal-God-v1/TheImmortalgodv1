--!strict
-- DataService: โหลด / เซฟ / แก้ข้อมูลผู้เล่น และส่งข้อมูลให้ client เจ้าของ
--
-- กติกาสำหรับทีม:
--   * ห้ามเรียก DataStoreService ตรงจากที่อื่น ให้ใช้ DataService เท่านั้น
--   * แก้ข้อมูลผ่าน DataService:Update / UpdateSection เท่านั้น (ห้ามแก้ตารางที่ Get คืนมา: เป็นแค่สำเนา)
--   * ฟังก์ชัน mutator ห้าม yield (ห้าม task.wait, InvokeClient, เรียก DataStore ฯลฯ)
--   * งานให้รางวัลครั้งเดียว ให้ส่ง transactionId เพื่อกันการให้ซ้ำ
--
-- ดูตัวอย่างการใช้งานและนโยบายข้อมูลใน docs/DATA_SCHEMA.md

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local DataConfig = require(Shared.Config.DataConfig)
local DefaultProfile = require(Shared.Config.DefaultProfile)
local PlayerData = require(Shared.Types.PlayerData)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)
local TableUtil = require(Shared.Util.TableUtil)

local AdapterTypes = require(script.AdapterTypes)
local DataStoreAdapter = require(script.DataStoreAdapter)
local MockAdapter = require(script.MockAdapter)
local Migrations = require(script.Migrations)

type Profile = PlayerData.Profile
type SectionKey = PlayerData.SectionKey
type Adapter = AdapterTypes.Adapter

type Session = {
	Player: Player,
	UserId: number,
	Profile: Profile,
	Versions: { [string]: number },
	Dirty: boolean,
	Saving: boolean,
	Releasing: boolean, -- ผู้เล่นกำลังออก
	Closed: boolean, -- เริ่มเซฟครั้งสุดท้ายแล้ว ห้ามแก้ข้อมูลอีก
	LostLock: boolean, -- เซิร์ฟเวอร์อื่นยึดข้อมูลไปแล้ว ห้ามเซฟอีก
	LastSavedAt: number, -- os.clock()
}

-- ข้อมูลที่ส่งให้ client ตอนเริ่ม
export type Snapshot = {
	Sections: { [string]: any },
	Versions: { [string]: number },
}

export type UpdateResult = "Ok" | "NotLoaded" | "Closed" | "Duplicate" | "UnknownSection" | "Yielded" | "Error" | "Aborted" | "TypeMismatch"

local KICK_LOAD_FAILED = "โหลดข้อมูลตัวละครไม่สำเร็จ กรุณาเข้าเกมใหม่อีกครั้ง (ข้อมูลของคุณยังปลอดภัย)"
local KICK_LOCKED = "ข้อมูลตัวละครของคุณยังเปิดอยู่ในเซิร์ฟเวอร์อื่น กรุณารอสักครู่แล้วเข้าใหม่"
local KICK_VERSION = "เซิร์ฟเวอร์นี้เป็นเวอร์ชันเก่า กรุณาเข้าเกมใหม่เพื่อไปเซิร์ฟเวอร์ล่าสุด"
local KICK_LOST_LOCK = "ข้อมูลตัวละครของคุณถูกเปิดจากเซิร์ฟเวอร์อื่น จึงตัดการเชื่อมต่อเพื่อป้องกันข้อมูลเสียหาย"

-- รหัสของเซิร์ฟเวอร์นี้ ใช้เป็นเจ้าของ session lock
local SESSION_ID = if game.JobId ~= "" then game.JobId else "studio-" .. HttpService:GenerateGUID(false)

local DataService = {
	Priority = 0, -- เริ่มก่อนทุก service

	-- (player: Player, isNew: boolean) ยิงเมื่อโหลดข้อมูลเสร็จ
	ProfileLoaded = Signal.new(),
	-- (player: Player) ยิงตอนผู้เล่นออก ก่อนเซฟครั้งสุดท้าย: handler ที่ไม่ yield ยังเรียก Update ได้
	ProfileReleasing = Signal.new(),
}

local adapter: Adapter? = nil
local started = false
local sessions: { [Player]: Session } = {}
local loading: { [Player]: boolean } = {}

-- ---------------------------------------------------------------- helpers

local function getAdapter(): Adapter
	assert(adapter, "[DataService] ยังไม่ได้ Init")
	return adapter
end

local function backoff(attempt: number): number
	return DataConfig.RetryBaseDelaySeconds * 2 ^ (attempt - 1)
end

local function createAdapter(): Adapter
	local isStudio = RunService:IsStudio()

	if isStudio and not DataConfig.UseRealDataStoreInStudio then
		warn("[DataService] Studio: ใช้ Mock adapter — ข้อมูลอยู่แค่ใน session นี้ ไม่ได้เซฟจริงและไม่ได้พิสูจน์การเซฟข้ามเซิร์ฟเวอร์")
		return MockAdapter.new({ LockTimeoutSeconds = DataConfig.SessionLockTimeoutSeconds })
	end

	local storeName = if isStudio then DataConfig.StudioDataStoreName else DataConfig.DataStoreName
	local ok, result = pcall(DataStoreAdapter.new, storeName, DataConfig.SessionLockTimeoutSeconds)
	if ok then
		return result
	end

	if isStudio then
		warn("[DataService] เปิด DataStore ทดสอบไม่ได้ (เปิด Studio Access to API Services หรือยัง?) ใช้ Mock แทน: " .. tostring(result))
		return MockAdapter.new({ LockTimeoutSeconds = DataConfig.SessionLockTimeoutSeconds })
	end
	error("[DataService] เปิด DataStore ไม่ได้: " .. tostring(result))
end

-- โหลด record พร้อม retry: คืน "Ok" | "New" | "Locked" | "Failed" | "Left"
local function loadRecord(player: Player): (string, any?)
	local errorAttempts = 0
	local lockedAttempts = 0

	while true do
		if player.Parent == nil then
			return "Left", nil
		end

		local status, data, err = getAdapter():Load(player.UserId, SESSION_ID)
		if status == "Ok" or status == "New" then
			return status, data
		elseif status == "Locked" then
			lockedAttempts += 1
			if lockedAttempts > DataConfig.LockedRetryCount then
				return "Locked", nil
			end
			task.wait(DataConfig.LockedRetryDelaySeconds)
		else
			errorAttempts += 1
			warn(("[DataService] โหลดข้อมูล %d ไม่สำเร็จ (ครั้งที่ %d): %s"):format(player.UserId, errorAttempts, tostring(err)))
			if errorAttempts >= DataConfig.LoadRetryCount then
				return "Failed", nil
			end
			task.wait(backoff(errorAttempts))
		end
	end
end

-- ปล่อย lock โดยเขียนข้อมูลเดิมกลับไปตามเดิม (ใช้ตอนโหลดได้แต่ใช้ข้อมูลไม่ได้)
local function releaseUnchanged(userId: number, rawProfile: any)
	local status, err = getAdapter():Save(userId, SESSION_ID, rawProfile, true)
	if status ~= "Ok" then
		warn(("[DataService] ปล่อย lock ของ %d ไม่สำเร็จ (%s): %s"):format(userId, status, tostring(err)))
	end
end

local function saveSession(session: Session, release: boolean): boolean
	while session.Saving do
		task.wait(0.1)
	end
	if session.LostLock then
		return false
	end

	session.Saving = true
	local snapshot = TableUtil.deepCopy(session.Profile)
	session.Dirty = false

	local saved = false
	for attempt = 1, DataConfig.SaveRetryCount do
		local status, err = getAdapter():Save(session.UserId, SESSION_ID, snapshot, release)
		if status == "Ok" then
			saved = true
			break
		elseif status == "LostLock" then
			session.LostLock = true
			warn(("[DataService] %d: lock ถูกเซิร์ฟเวอร์อื่นยึด หยุดเซฟเพื่อไม่ให้ทับข้อมูล"):format(session.UserId))
			break
		end

		warn(("[DataService] เซฟข้อมูล %d ไม่สำเร็จ (ครั้งที่ %d): %s"):format(session.UserId, attempt, tostring(err)))
		if attempt < DataConfig.SaveRetryCount then
			task.wait(backoff(attempt))
		end
	end

	if saved then
		session.LastSavedAt = os.clock()
	else
		session.Dirty = true
	end
	session.Saving = false

	if session.LostLock and not release and session.Player.Parent ~= nil then
		session.Player:Kick(KICK_LOST_LOCK)
	end
	return saved
end

local function pruneTransactions(processed: { [string]: number })
	local count = 0
	for _ in processed do
		count += 1
	end
	while count > DataConfig.MaxProcessedTransactions do
		local oldestId: string? = nil
		local oldestTime = math.huge
		for id, time in processed do
			if time < oldestTime then
				oldestId = id
				oldestTime = time
			end
		end
		if oldestId == nil then
			break
		end
		processed[oldestId] = nil
		count -= 1
	end
end

-- ---------------------------------------------------------------- player lifecycle

local function onPlayerAdded(player: Player)
	if sessions[player] or loading[player] then
		return
	end
	loading[player] = true
	local status, raw = loadRecord(player)
	loading[player] = nil

	if status == "Left" then
		return
	elseif status == "Locked" then
		player:Kick(KICK_LOCKED)
		return
	elseif status == "Failed" then
		player:Kick(KICK_LOAD_FAILED)
		return
	end

	local userId = player.UserId
	local isNew = status == "New"
	local profile: any

	if isNew then
		profile = DefaultProfile.create()
		profile.CreatedAt = os.time()
	else
		if type(raw) ~= "table" then
			warn(("[DataService] ข้อมูลของ %d ไม่ใช่ตาราง ไม่โหลดและไม่เขียนทับ"):format(userId))
			releaseUnchanged(userId, raw)
			player:Kick(KICK_LOAD_FAILED)
			return
		end

		local migrated, reason = Migrations.run(raw, DataConfig.SchemaVersion)
		if migrated == nil then
			warn(("[DataService] ไม่โหลดข้อมูลของ %d: %s"):format(userId, tostring(reason)))
			releaseUnchanged(userId, raw)
			player:Kick(KICK_VERSION)
			return
		end

		profile = migrated
		local fixed = TableUtil.reconcile(profile, DefaultProfile.create() :: any)
		if #fixed > 0 then
			warn(("[DataService] %d: แก้ field ที่ชนิดข้อมูลผิดเป็นค่าเริ่มต้น: %s"):format(userId, table.concat(fixed, ", ")))
		end
	end

	-- ผู้เล่นออกไประหว่างโหลด: ปล่อย lock ทันที
	if player.Parent == nil then
		releaseUnchanged(userId, profile)
		return
	end

	local versions: { [string]: number } = {}
	for _, key in PlayerData.Sections do
		versions[key] = 1
	end

	sessions[player] = {
		Player = player,
		UserId = userId,
		Profile = profile,
		Versions = versions,
		Dirty = isNew,
		Saving = false,
		Releasing = false,
		Closed = false,
		LostLock = false,
		LastSavedAt = os.clock(),
	}

	DataService.ProfileLoaded:Fire(player, isNew)
end

local function releaseSession(player: Player)
	local session = sessions[player]
	if session == nil or session.Releasing then
		return
	end

	session.Releasing = true
	-- handler ที่ไม่ yield ทำงานเสร็จก่อนบรรทัดถัดไป จึงยัง Update ได้
	DataService.ProfileReleasing:Fire(player)
	session.Closed = true

	saveSession(session, true)
	sessions[player] = nil
end

local function onServerClose()
	for player in sessions do
		task.spawn(releaseSession, player)
	end

	local deadline = os.clock() + DataConfig.ShutdownSaveTimeoutSeconds
	while next(sessions) ~= nil and os.clock() < deadline do
		task.wait(0.2)
	end
	if next(sessions) ~= nil then
		warn("[DataService] ปิดเซิร์ฟเวอร์ก่อนเซฟครบทุกคน")
	end
end

local function autosaveLoop()
	-- รีเฟรช lock ก่อนหมดอายุ แม้ข้อมูลไม่เปลี่ยน
	local lockRefreshSeconds = DataConfig.SessionLockTimeoutSeconds / 3

	while true do
		task.wait(DataConfig.AutosaveIntervalSeconds)
		local now = os.clock()
		for _, session in sessions do
			local needsLockRefresh = now - session.LastSavedAt >= lockRefreshSeconds
			if (session.Dirty or needsLockRefresh) and not session.Releasing and not session.Saving then
				task.spawn(saveSession, session, false)
			end
		end
	end
end

-- ---------------------------------------------------------------- public API

-- แก้ข้อมูลหลาย section แบบ all-or-nothing
--   sections: รายชื่อ section ที่จะแก้ เช่น { "Currency", "Inventory" }
--   mutator(drafts): แก้ drafts[section] ได้ตามใจ คืน false เพื่อยกเลิกทั้งหมด (ห้าม yield)
--   transactionId: ถ้าใส่ จะทำได้ครั้งเดียวต่อผู้เล่น (กันให้รางวัลซ้ำ) เช่น "chest:ruins_01:1734400000"
-- คืน (true, "Ok") ถ้าบันทึกแล้ว หรือ (false, เหตุผล)
function DataService.Update(
	_self: any,
	player: Player,
	sections: { SectionKey },
	mutator: (drafts: { [string]: any }) -> boolean?,
	transactionId: string?
): (boolean, UpdateResult)
	local session = sessions[player]
	if session == nil then
		return false, "NotLoaded"
	end
	if session.Closed or session.LostLock then
		return false, "Closed"
	end

	local profile = session.Profile :: any
	if transactionId and profile.ProcessedTransactions[transactionId] ~= nil then
		return false, "Duplicate"
	end

	local drafts: { [string]: any } = {}
	for _, key in sections do
		if not PlayerData.SectionSet[key] then
			warn("[DataService] Update: ไม่รู้จัก section " .. tostring(key))
			return false, "UnknownSection"
		end
		drafts[key] = TableUtil.deepCopy(profile[key])
	end

	-- รันใน coroutine แยก เพื่อจับกรณี mutator yield
	local thread = coroutine.create(mutator)
	local ok, result = coroutine.resume(thread, drafts)
	if coroutine.status(thread) ~= "dead" then
		coroutine.close(thread)
		warn("[DataService] Update: mutator ห้าม yield — ยกเลิกการแก้ไข\n" .. debug.traceback())
		return false, "Yielded"
	end
	if not ok then
		warn("[DataService] Update: mutator error — ยกเลิกการแก้ไข: " .. tostring(result))
		return false, "Error"
	end
	if result == false then
		return false, "Aborted"
	end

	for key, value in drafts do
		if type(value) ~= type(profile[key]) then
			warn(("[DataService] Update: section %s เปลี่ยนชนิดจาก %s เป็น %s — ยกเลิก"):format(key, type(profile[key]), type(value)))
			return false, "TypeMismatch"
		end
	end

	-- commit
	for key, value in drafts do
		profile[key] = value
		session.Versions[key] += 1
	end
	if transactionId then
		profile.ProcessedTransactions[transactionId] = os.time()
		pruneTransactions(profile.ProcessedTransactions)
	end
	session.Dirty = true

	for key, value in drafts do
		Net.fireClient("DataChanged", player, key, value, session.Versions[key])
	end

	return true, "Ok"
end

-- แก้ section เดียว (section ที่เป็นตาราง) เช่น
--   DataService:UpdateSection(player, "Currency", function(currency) currency.GoldTael += 30 end)
-- section CharacterCreated เป็น boolean ให้ใช้ Update แทน
function DataService.UpdateSection(
	self: any,
	player: Player,
	section: SectionKey,
	mutator: (draft: any) -> boolean?,
	transactionId: string?
): (boolean, UpdateResult)
	return DataService.Update(self, player, { section }, function(drafts)
		return mutator(drafts[section])
	end, transactionId)
end

-- อ่านข้อมูล 1 section (ได้สำเนา แก้แล้วไม่มีผล) คืน nil ถ้ายังโหลดไม่เสร็จ
function DataService.Get(_self: any, player: Player, section: SectionKey): any
	local session = sessions[player]
	if session == nil or not PlayerData.SectionSet[section] then
		return nil
	end
	return TableUtil.deepCopy((session.Profile :: any)[section])
end

-- สำเนาข้อมูลทุก section + เลขเวอร์ชัน (ใช้ส่งให้ client)
function DataService.GetSnapshot(_self: any, player: Player): Snapshot?
	local session = sessions[player]
	if session == nil then
		return nil
	end
	local sections: { [string]: any } = {}
	for _, key in PlayerData.Sections do
		sections[key] = TableUtil.deepCopy((session.Profile :: any)[key])
	end
	return {
		Sections = sections,
		Versions = table.clone(session.Versions),
	}
end

function DataService.IsLoaded(_self: any, player: Player): boolean
	local session = sessions[player]
	return session ~= nil and not session.Closed
end

-- รอจนข้อมูลโหลดเสร็จ คืน false ถ้าเกินเวลาหรือผู้เล่นออก
function DataService.WaitForProfile(_self: any, player: Player, timeoutSeconds: number?): boolean
	local deadline = os.clock() + (timeoutSeconds or DataConfig.WaitForProfileTimeoutSeconds)
	while sessions[player] == nil do
		if player.Parent == nil or os.clock() >= deadline then
			return false
		end
		task.wait(0.1)
	end
	return true
end

-- เซฟทันที (เช่น หลังแลกเปลี่ยนของมีค่า) yield จนเสร็จ
function DataService.SaveNow(_self: any, player: Player): boolean
	local session = sessions[player]
	if session == nil or session.Closed then
		return false
	end
	return saveSession(session, false)
end

-- true = เซฟลง DataStore จริง, false = Mock
function DataService.IsPersistent(_self: any): boolean
	return getAdapter().IsPersistent
end

-- ใช้ใน Studio เพื่อทดสอบเท่านั้น: เปลี่ยน adapter ก่อน Start (เช่น MockAdapter.new({ FailLoads = 2 }))
function DataService.SetAdapterForTesting(_self: any, testAdapter: Adapter)
	assert(RunService:IsStudio(), "[DataService] SetAdapterForTesting ใช้ได้เฉพาะใน Studio")
	assert(not started, "[DataService] ต้องเปลี่ยน adapter ก่อน Start")
	adapter = testAdapter
end

-- ---------------------------------------------------------------- lifecycle

function DataService.Init(_self: any)
	if adapter == nil then
		adapter = createAdapter()
	end
end

function DataService.Start(self: any)
	started = true
	print(("[DataService] ใช้ storage: %s"):format(getAdapter().Name))

	Net.onInvoke("GetMyData", function(player: Player): Snapshot?
		if not DataService.WaitForProfile(self, player) then
			return nil
		end
		return DataService.GetSnapshot(self, player)
	end, { RateLimit = 3, RatePer = 5 })

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(releaseSession)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	game:BindToClose(onServerClose)
	task.spawn(autosaveLoop)
end

return DataService
