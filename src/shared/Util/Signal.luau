--!strict
-- Signal แบบเบา ไม่มี dependency ใช้แทน BindableEvent ภายในฝั่งเดียวกัน
-- handler แต่ละตัวรันใน thread ของตัวเอง (task.spawn) error ของ handler หนึ่งไม่ทำให้ตัวอื่นพัง

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal = {
	Connect: (self: Signal, handler: (...any) -> ()) -> Connection,
	Once: (self: Signal, handler: (...any) -> ()) -> Connection,
	Fire: (self: Signal, ...any) -> (),
	Wait: (self: Signal) -> ...any,
	DisconnectAll: (self: Signal) -> (),
}

local Signal = {}

function Signal.new(): Signal
	local handlers: { [any]: (...any) -> () } = {}
	local signal = {}

	function signal.Connect(_self: any, handler: (...any) -> ()): Connection
		local connection: any = { Connected = true }
		function connection.Disconnect(conn: any)
			conn.Connected = false
			handlers[conn] = nil
		end
		handlers[connection] = handler
		return connection
	end

	function signal.Once(self: any, handler: (...any) -> ()): Connection
		local connection: Connection
		connection = signal.Connect(self, function(...)
			connection:Disconnect()
			handler(...)
		end)
		return connection
	end

	function signal.Fire(_self: any, ...: any)
		-- คัดลอกก่อน เผื่อ handler disconnect ระหว่างวนลูป
		local snapshot = {}
		for connection, handler in handlers do
			snapshot[connection] = handler
		end
		for connection, handler in snapshot do
			if connection.Connected then
				task.spawn(handler, ...)
			end
		end
	end

	function signal.Wait(self: any): ...any
		local thread = coroutine.running()
		signal.Once(self, function(...)
			task.spawn(thread, ...)
		end)
		return coroutine.yield()
	end

	function signal.DisconnectAll(_self: any)
		for connection in handlers do
			connection.Connected = false
		end
		table.clear(handlers)
	end

	return (signal :: any) :: Signal
end

return table.freeze(Signal)
