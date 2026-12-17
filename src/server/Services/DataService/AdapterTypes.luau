--!strict
-- สัญญาของ storage adapter (DataStore จริง / Mock) ที่ DataService ใช้

-- Ok = โหลดข้อมูลเดิมได้ + ได้ lock
-- New = ยังไม่เคยมีข้อมูล + ได้ lock
-- Locked = เซิร์ฟเวอร์อื่นถือ lock อยู่ (ยังไม่หมดอายุ)
-- Error = DataStore error (ลองใหม่ได้)
export type LoadStatus = "Ok" | "New" | "Locked" | "Error"

-- Ok = เซฟสำเร็จ
-- LostLock = lock ไม่ใช่ของเราแล้ว (เซิร์ฟเวอร์อื่นยึดไป) ห้ามเซฟต่อ
-- Error = DataStore error (ลองใหม่ได้)
export type SaveStatus = "Ok" | "LostLock" | "Error"

export type Adapter = {
	Name: string,
	-- false = ข้อมูลหายเมื่อปิดเซิร์ฟเวอร์ (Mock) ไม่ได้พิสูจน์การเซฟข้ามเซิร์ฟเวอร์
	IsPersistent: boolean,
	Load: (self: Adapter, userId: number, sessionId: string) -> (LoadStatus, any?, string?),
	Save: (self: Adapter, userId: number, sessionId: string, profile: any, release: boolean) -> (SaveStatus, string?),
}

-- ข้อมูลที่เก็บจริงใน DataStore ต่อผู้เล่น 1 คน
export type Record = {
	Profile: any?,
	Lock: { SessionId: string, Time: number }?,
	SavedAt: number?,
}

return {}
