--!strict
-- Net: จุดเดียวสำหรับใช้ RemoteEvent/RemoteFunction ของทั้งทีม
--
-- Server:
--   Net.setupServer()                                  -- เรียกครั้งเดียวตอนบูต (init.server.luau ทำให้แล้ว)
--   Net.onEvent("ShopBuy", function(player, itemId, qty) ... end, { RateLimit = 5, RatePer = 1 })
--   Net.onInvoke("GetMyData", function(player) return ... end)
--   Net.fireClient("DataChanged", player, ...)
--   Net.fireAllClients("SomeEvent", ...)
--
-- Client:
--   Net.fireServer("ShopBuy", itemId, qty)
--   local result = Net.invokeServer("GetMyData")
--   Net.onClientEvent("DataChanged", function(...) ... end)
--
-- ชื่อ Remote ต้องลงทะเบียนใน Net/Remotes.luau ก่อน ไม่งั้นจะ error ทันที (กันพิมพ์ผิดและชื่อซ้ำ)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(script.Remotes)
local RateLimiter = require(script.RateLimiter)
local Validate = require(script.Validate)

-- มองทะเบียนเป็น map ชื่อ -> คำอธิบาย เพื่อค้นด้วยชื่อที่เป็น string
local EventRegistry = Remotes.Events :: { [string]: string }
local FunctionRegistry = Remotes.Functions :: { [string]: string }

local FOLDER_NAME = "Remotes"
local DEFAULT_RATE_LIMIT = 20 -- ครั้ง
local DEFAULT_RATE_PER = 1 -- วินาที
local IS_SERVER = RunService:IsServer()

export type HandlerOptions = {
	RateLimit: number?, -- จำนวนครั้งสูงสุด (ค่าเริ่มต้น 20)
	RatePer: number?, -- ต่อกี่วินาที (ค่าเริ่มต้น 1)
}

local Net = {}

-- ให้ใช้ Validate ผ่าน Net ได้เลย: Net.Validate.id(x)
Net.Validate = Validate
Net.RateLimiter = RateLimiter

local remoteFolder: Folder? = nil

local function getFolder(): Folder
	if remoteFolder then
		return remoteFolder
	end

	local folder: Folder
	if IS_SERVER then
		local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		if existing and existing:IsA("Folder") then
			folder = existing
		else
			folder = Instance.new("Folder")
			folder.Name = FOLDER_NAME
			folder.Parent = ReplicatedStorage
		end
	else
		folder = ReplicatedStorage:WaitForChild(FOLDER_NAME) :: Folder
	end

	remoteFolder = folder
	return folder
end

local function getOrCreate(name: string, className: "RemoteEvent" | "RemoteFunction"): Instance
	local folder = getFolder()
	if IS_SERVER then
		local existing = folder:FindFirstChild(name)
		if existing then
			assert(existing.ClassName == className, ("[Net] %s มีอยู่แล้วแต่เป็น %s"):format(name, existing.ClassName))
			return existing
		end
		local remote = Instance.new(className)
		remote.Name = name
		remote.Parent = folder
		return remote
	end
	return folder:WaitForChild(name)
end

-- คืน RemoteEvent ตามชื่อ (ต้องลงทะเบียนใน Remotes.Events)
function Net.event(name: string): RemoteEvent
	assert(EventRegistry[name] ~= nil, "[Net] ยังไม่ได้ลงทะเบียน RemoteEvent: " .. name)
	return getOrCreate(name, "RemoteEvent") :: RemoteEvent
end

-- คืน RemoteFunction ตามชื่อ (ต้องลงทะเบียนใน Remotes.Functions)
function Net.func(name: string): RemoteFunction
	assert(FunctionRegistry[name] ~= nil, "[Net] ยังไม่ได้ลงทะเบียน RemoteFunction: " .. name)
	return getOrCreate(name, "RemoteFunction") :: RemoteFunction
end

-- ---------------------------------------------------------------- server

-- สร้าง Remote ทุกตัวในทะเบียนไว้ล่วงหน้า ให้ client WaitForChild เจอทันที
function Net.setupServer()
	assert(IS_SERVER, "[Net] setupServer ใช้ได้เฉพาะ server")
	for name in EventRegistry do
		Net.event(name)
	end
	for name in FunctionRegistry do
		Net.func(name)
	end
end

-- รับ event จาก client: มี rate limit และกัน error ของ handler ไม่ให้หลุดออกไป
-- handler ต้องตรวจทุก argument เองด้วย Net.Validate ก่อนใช้
function Net.onEvent(name: string, handler: (player: Player, ...any) -> (), options: HandlerOptions?): RBXScriptConnection
	assert(IS_SERVER, "[Net] onEvent ใช้ได้เฉพาะ server")
	local limiter = RateLimiter.new(
		(options and options.RateLimit) or DEFAULT_RATE_LIMIT,
		(options and options.RatePer) or DEFAULT_RATE_PER
	)

	return Net.event(name).OnServerEvent:Connect(function(player: Player, ...: any)
		if not limiter:allow(player) then
			return
		end
		local ok, err = pcall(handler, player, ...)
		if not ok then
			warn(("[Net] %s: handler error จาก %s: %s"):format(name, player.Name, tostring(err)))
		end
	end)
end

-- ตอบคำถามจาก client: ถ้าเกิน rate limit หรือ handler error จะคืน nil
function Net.onInvoke(name: string, handler: (player: Player, ...any) -> ...any, options: HandlerOptions?)
	assert(IS_SERVER, "[Net] onInvoke ใช้ได้เฉพาะ server")
	local limiter = RateLimiter.new(
		(options and options.RateLimit) or DEFAULT_RATE_LIMIT,
		(options and options.RatePer) or DEFAULT_RATE_PER
	)

	Net.func(name).OnServerInvoke = function(player: Player, ...: any): ...any
		if not limiter:allow(player) then
			return nil
		end
		local results = table.pack(pcall(handler, player, ...))
		if not results[1] then
			warn(("[Net] %s: handler error จาก %s: %s"):format(name, player.Name, tostring(results[2])))
			return nil
		end
		return table.unpack(results, 2, results.n)
	end
end

function Net.fireClient(name: string, player: Player, ...: any)
	assert(IS_SERVER, "[Net] fireClient ใช้ได้เฉพาะ server")
	Net.event(name):FireClient(player, ...)
end

function Net.fireAllClients(name: string, ...: any)
	assert(IS_SERVER, "[Net] fireAllClients ใช้ได้เฉพาะ server")
	Net.event(name):FireAllClients(...)
end

-- ---------------------------------------------------------------- client

function Net.fireServer(name: string, ...: any)
	assert(not IS_SERVER, "[Net] fireServer ใช้ได้เฉพาะ client")
	Net.event(name):FireServer(...)
end

function Net.invokeServer(name: string, ...: any): ...any
	assert(not IS_SERVER, "[Net] invokeServer ใช้ได้เฉพาะ client")
	return Net.func(name):InvokeServer(...)
end

function Net.onClientEvent(name: string, handler: (...any) -> ()): RBXScriptConnection
	assert(not IS_SERVER, "[Net] onClientEvent ใช้ได้เฉพาะ client")
	return Net.event(name).OnClientEvent:Connect(handler)
end

return table.freeze(Net)
