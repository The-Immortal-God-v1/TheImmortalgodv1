--!strict
-- Adapter สำหรับ DataStore จริง พร้อม session lock
-- ใช้ UpdateAsync ทุกครั้ง เพื่อให้การเช็ก lock กับการเขียนเกิดพร้อมกัน (atomic)

local DataStoreService = game:GetService("DataStoreService")

local AdapterTypes = require(script.Parent.AdapterTypes)

type Adapter = AdapterTypes.Adapter
type LoadStatus = AdapterTypes.LoadStatus
type SaveStatus = AdapterTypes.SaveStatus
type Record = AdapterTypes.Record

local DataStoreAdapter = {}

local function keyFor(userId: number): string
	return "Player_" .. tostring(userId)
end

function DataStoreAdapter.new(storeName: string, lockTimeoutSeconds: number): Adapter
	-- GetDataStore error ได้ถ้า Studio ไม่ได้เปิด API Services: ให้ผู้เรียกจัดการ
	local store = DataStoreService:GetDataStore(storeName)

	local adapter = {
		Name = "DataStore:" .. storeName,
		IsPersistent = true,
	}

	function adapter.Load(_self: any, userId: number, sessionId: string): (LoadStatus, any?, string?)
		local status: LoadStatus = "Error"
		local profile: any = nil

		local ok, err = pcall(function()
			store:UpdateAsync(keyFor(userId), function(old: any): any
				-- callback อาจถูกเรียกหลายครั้ง: ตั้งค่าผลลัพธ์ใหม่ทุกครั้ง และห้าม yield
				local now = os.time()
				local record: Record = if type(old) == "table" then old else {}
				local lock = record.Lock

				if lock and lock.SessionId ~= sessionId and now - (lock.Time or 0) < lockTimeoutSeconds then
					status = "Locked"
					profile = nil
					return nil -- ยกเลิกการเขียน
				end

				profile = record.Profile
				status = if profile ~= nil then "Ok" else "New"
				record.Lock = { SessionId = sessionId, Time = now }
				return record
			end)
		end)

		if not ok then
			return "Error", nil, tostring(err)
		end
		return status, profile
	end

	function adapter.Save(_self: any, userId: number, sessionId: string, profile: any, release: boolean): (SaveStatus, string?)
		local status: SaveStatus = "Error"

		local ok, err = pcall(function()
			store:UpdateAsync(keyFor(userId), function(old: any): any
				local now = os.time()
				local record: Record = if type(old) == "table" then old else {}
				local lock = record.Lock

				-- ไม่มี lock หรือ lock เป็นของคนอื่น = เราไม่ได้เป็นเจ้าของข้อมูลนี้แล้ว
				if lock == nil or lock.SessionId ~= sessionId then
					status = "LostLock"
					return nil
				end

				record.Profile = profile
				record.SavedAt = now
				record.Lock = if release then nil else { SessionId = sessionId, Time = now }
				status = "Ok"
				return record
			end)
		end)

		if not ok then
			return "Error", tostring(err)
		end
		return status, nil
	end

	return (adapter :: any) :: Adapter
end

return table.freeze(DataStoreAdapter)
