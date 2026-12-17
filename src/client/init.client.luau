--!strict
-- จุดเริ่มฝั่ง client
-- โหลดทุก ModuleScript ใน Controllers แล้วเรียก Init ตาม Priority ก่อน จากนั้นเรียก Start
--
-- เพิ่ม controller ใหม่: สร้างไฟล์ใน src/client/Controllers/ ที่คืนตาราง { Priority?, Init?, Start? }
-- ไม่ต้องแก้ไฟล์นี้ (ดู shared/Util/Lifecycle.luau)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Lifecycle = require(Shared:WaitForChild("Util"):WaitForChild("Lifecycle"))

Lifecycle.run(script:WaitForChild("Controllers"), "Client")
