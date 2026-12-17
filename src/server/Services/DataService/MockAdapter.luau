--!strict
-- Adapter จำลองในหน่วยความจำ สำหรับทดสอบใน Studio โดยไม่แตะ DataStore จริง
-- ⚠ ข้อมูลอยู่แค่ใน server session นี้: ไม่ได้พิสูจน์การเซฟข้ามเซิร์ฟเวอร์หรือข้าม session
-- พฤติกรรม lock เหมือน DataStoreAdapter เพื่อให้ทดสอบ flow เดียวกันได้

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AdapterTypes = require(script.Parent.AdapterTypes)
local TableUtil = require(ReplicatedStorage.Shared.Util.TableUtil)

type Adapter = AdapterTypes.Adapter
type LoadStatus = AdapterTypes.LoadStatus
type SaveStatus = AdapterTypes.SaveStatus
type Record = AdapterTypes.Record

export type MockOptions = {
	-- จำลอง error: โหลดพัง n ครั้งแรก / เซฟพัง n ครั้งแรก (สำหรับทดสอบ retry)
	FailLoads: number?,
	FailSaves: number?,
	LockTimeoutSeconds: number?,
}

export type MockAdapter = Adapter & {
	-- ใส่ข้อมูลตั้งต้นหรือ lock ปลอม เพื่อทดสอบกรณี session ชนกัน / migration
	SetRecord: (self: MockAdapter, userId: number, record: Record?) -> (),
	GetRecord: (self: MockAdapter, userId: number) -> Record?,
}

local MockAdapter = {}

function MockAdapter.new(options: MockOptions?): MockAdapter
	local records: { [number]: Record } = {}
	local failLoads = (options and options.FailLoads) or 0
	local failSaves = (options and options.FailSaves) or 0
	local lockTimeout = (options and options.LockTimeoutSeconds) or 1800

	local adapter = {
		Name = "Mock (ไม่เซฟจริง)",
		IsPersistent = false,
	}

	function adapter.Load(_self: any, userId: number, sessionId: string): (LoadStatus, any?, string?)
		if failLoads > 0 then
			failLoads -= 1
			return "Error", nil, "Mock: จำลองโหลดล้มเหลว"
		end

		local now = os.time()
		local record: Record = records[userId] or ({} :: Record)
		local lock = record.Lock
		if lock and lock.SessionId ~= sessionId and now - lock.Time < lockTimeout then
			return "Locked"
		end

		record.Lock = { SessionId = sessionId, Time = now }
		records[userId] = record
		if record.Profile == nil then
			return "New"
		end
		return "Ok", TableUtil.deepCopy(record.Profile)
	end

	function adapter.Save(_self: any, userId: number, sessionId: string, profile: any, release: boolean): (SaveStatus, string?)
		if failSaves > 0 then
			failSaves -= 1
			return "Error", "Mock: จำลองเซฟล้มเหลว"
		end

		local record = records[userId]
		if record == nil or record.Lock == nil or record.Lock.SessionId ~= sessionId then
			return "LostLock", nil
		end

		record.Profile = TableUtil.deepCopy(profile)
		record.SavedAt = os.time()
		record.Lock = if release then nil else { SessionId = sessionId, Time = os.time() }
		return "Ok", nil
	end

	function adapter.SetRecord(_self: any, userId: number, record: Record?)
		records[userId] = if record then TableUtil.deepCopy(record) else nil
	end

	function adapter.GetRecord(_self: any, userId: number): Record?
		local record = records[userId]
		return if record then TableUtil.deepCopy(record) else nil
	end

	return (adapter :: any) :: MockAdapter
end

return table.freeze(MockAdapter)
