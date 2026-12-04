--!strict

-- Utilitas ringan standar untuk pembersihan RBXScriptConnection, fungsi cleanup, dan Instance sementara (M5–M7).

export type CleanupCallback = () -> ()
export type CleanupTask = RBXScriptConnection | CleanupCallback | Instance

type InternalTask =
	{ kind: "Connection", value: RBXScriptConnection }
	| { kind: "Callback", value: CleanupCallback }
	| { kind: "Instance", value: Instance }

export type CleanupScope = {
	Add: (self: CleanupScope, taskItem: CleanupTask) -> CleanupTask,
	AddConnection: (self: CleanupScope, connection: RBXScriptConnection) -> RBXScriptConnection,
	AddCallback: (self: CleanupScope, callback: CleanupCallback) -> CleanupCallback,
	AddInstance: (self: CleanupScope, instance: Instance) -> Instance,
	Connect: (self: CleanupScope, signal: RBXScriptSignal, callback: (...any) -> ()) -> RBXScriptConnection,
	Clean: (self: CleanupScope) -> (),
	Destroy: (self: CleanupScope) -> (),
	IsEmpty: (self: CleanupScope) -> boolean,
}

type CleanupScopeInternal = CleanupScope & {
	_tasks: { InternalTask },
}

local function runInternalTask(entry: InternalTask)
	if entry.kind == "Connection" then
		if entry.value.Connected then
			entry.value:Disconnect()
		end
	elseif entry.kind == "Callback" then
		local ok, err = pcall(entry.value)
		if not ok then
			warn(string.format("[CleanupUtil] Error saat menjalankan callback cleanup: %s", tostring(err)))
		end
	elseif entry.kind == "Instance" then
		local ok, err = pcall(function()
			entry.value:Destroy()
		end)
		if not ok then
			warn(string.format("[CleanupUtil] Error saat menghancurkan Instance: %s", tostring(err)))
		end
	end
end

local function cleanTask(taskItem: CleanupTask)
	local kind = typeof(taskItem)
	if kind == "RBXScriptConnection" then
		local conn = taskItem :: RBXScriptConnection
		if conn.Connected then
			conn:Disconnect()
		end
	elseif kind == "Instance" then
		local inst = taskItem :: Instance
		local ok, err = pcall(function()
			inst:Destroy()
		end)
		if not ok then
			warn(string.format("[CleanupUtil] Error saat menghancurkan Instance: %s", tostring(err)))
		end
	elseif type(taskItem) == "function" then
		local cb = taskItem :: CleanupCallback
		local ok, err = pcall(cb)
		if not ok then
			warn(string.format("[CleanupUtil] Error saat menjalankan callback cleanup: %s", tostring(err)))
		end
	end
end

local ScopePrototype = {}
ScopePrototype.__index = ScopePrototype

function ScopePrototype.AddConnection(self: CleanupScopeInternal, connection: RBXScriptConnection): RBXScriptConnection
	table.insert(self._tasks, {
		kind = "Connection",
		value = connection,
	})
	return connection
end

function ScopePrototype.AddCallback(self: CleanupScopeInternal, callback: CleanupCallback): CleanupCallback
	table.insert(self._tasks, {
		kind = "Callback",
		value = callback,
	})
	return callback
end

function ScopePrototype.AddInstance(self: CleanupScopeInternal, instance: Instance): Instance
	table.insert(self._tasks, {
		kind = "Instance",
		value = instance,
	})
	return instance
end

function ScopePrototype.Add(self: CleanupScopeInternal, taskItem: CleanupTask): CleanupTask
	local kind = typeof(taskItem)
	if kind == "RBXScriptConnection" then
		self:AddConnection(taskItem :: RBXScriptConnection)
	elseif kind == "Instance" then
		self:AddInstance(taskItem :: Instance)
	elseif type(taskItem) == "function" then
		self:AddCallback(taskItem :: CleanupCallback)
	else
		error(string.format("[CleanupUtil] Tipe cleanup tidak didukung: %s", kind))
	end
	return taskItem
end

function ScopePrototype.Connect(
	self: CleanupScopeInternal,
	signal: RBXScriptSignal,
	callback: (...any) -> ()
): RBXScriptConnection
	local connection = signal:Connect(callback)
	return self:AddConnection(connection)
end

function ScopePrototype.Clean(self: CleanupScopeInternal)
	local pending = self._tasks
	if #pending == 0 then
		return
	end

	-- Kosongkan daftar sebelum eksekusi agar aman terhadap pemanggilan re-entrant.
	self._tasks = {}

	-- Jalankan secara LIFO (terakhir ditambah dibersihkan lebih dulu).
	for index = #pending, 1, -1 do
		runInternalTask(pending[index])
	end
end

function ScopePrototype.Destroy(self: CleanupScopeInternal)
	self:Clean()
end

function ScopePrototype.IsEmpty(self: CleanupScopeInternal): boolean
	return #self._tasks == 0
end

local function createScope(): CleanupScope
	local scope = setmetatable({
		_tasks = {} :: { InternalTask },
	}, ScopePrototype)
	return (scope :: any) :: CleanupScope
end

local CleanupUtil = table.freeze({
	New = createScope,
	CleanTask = cleanTask,
})

return CleanupUtil
