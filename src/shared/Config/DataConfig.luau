--!strict
-- ค่าตั้งของระบบเซฟข้อมูลผู้เล่น (DataService)
-- เปลี่ยน SchemaVersion ทุกครั้งที่โครงข้อมูลเปลี่ยน และต้องเพิ่ม migration ใน server/Services/DataService/Migrations.luau

local DataConfig = {
	-- เวอร์ชันโครงข้อมูลปัจจุบัน
	SchemaVersion = 1,

	-- ชื่อ DataStore ของเซิร์ฟเวอร์จริง
	DataStoreName = "PlayerData_v1",

	-- ชื่อ DataStore แยกสำหรับทดสอบใน Studio (ใช้เมื่อ UseRealDataStoreInStudio = true เท่านั้น)
	StudioDataStoreName = "PlayerData_STUDIO_TEST_v1",

	-- false = ใน Studio ใช้ Mock (ข้อมูลอยู่แค่ใน session นี้ ไม่แตะ DataStore จริง)
	-- true = ใช้ DataStore ทดสอบแยก (ต้องเปิด Studio Access to API Services)
	UseRealDataStoreInStudio = false,

	-- เซฟอัตโนมัติทุกกี่วินาที (เฉพาะผู้เล่นที่ข้อมูลเปลี่ยน)
	AutosaveIntervalSeconds = 120,

	-- ถ้า lock ของเซิร์ฟเวอร์อื่นเก่ากว่านี้ ถือว่าเซิร์ฟเวอร์นั้นตายแล้ว ยึด lock ได้
	SessionLockTimeoutSeconds = 1800,

	-- โหลดข้อมูล: ลองใหม่เมื่อ DataStore error
	LoadRetryCount = 5,
	-- โหลดข้อมูล: รอเซิร์ฟเวอร์อื่นปล่อย lock กี่รอบ
	LockedRetryCount = 6,
	LockedRetryDelaySeconds = 5,

	-- เซฟข้อมูล: ลองใหม่เมื่อ DataStore error
	SaveRetryCount = 3,

	-- ฐานเวลารอระหว่าง retry (วินาที) คูณ 2 ทุกครั้ง
	RetryBaseDelaySeconds = 1,

	-- เก็บรหัสธุรกรรมที่ทำไปแล้วไว้กี่รายการ (กันการให้รางวัลซ้ำ)
	MaxProcessedTransactions = 200,

	-- client ขอข้อมูลตัวเอง: server รอโหลดเสร็จนานสุดกี่วินาที
	WaitForProfileTimeoutSeconds = 30,

	-- ตอนปิดเซิร์ฟเวอร์ รอเซฟทุกคนนานสุดกี่วินาที
	ShutdownSaveTimeoutSeconds = 25,
}

return table.freeze(DataConfig)
