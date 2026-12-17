--!strict
-- จุดเริ่มฝั่ง server
-- 1. สร้าง Remote กลางทั้งหมด
-- 2. โหลดทุก ModuleScript ใน Services แล้วเรียก Init ตาม Priority ก่อน จากนั้นเรียก Start
--
-- เพิ่ม service ใหม่: สร้างไฟล์ใน src/server/Services/ ที่คืนตาราง { Priority?, Init?, Start? }
-- ไม่ต้องแก้ไฟล์นี้ (ดู shared/Util/Lifecycle.luau)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Lifecycle = require(ReplicatedStorage.Shared.Util.Lifecycle)

Net.setupServer()
Lifecycle.run(script.Services, "Server")
