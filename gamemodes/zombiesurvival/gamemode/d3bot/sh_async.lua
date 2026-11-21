-- ============================================================================
-- sh_async.lua — DEbot v2 Budget-Capped Cooperative Coroutine Scheduler
-- Preserves D3bot.Async.Run compatibility wrapper while introducing
-- D3bot.Scheduler for time-sliced AI tasks (FlowField, ambush search,
-- Flesh Creeper build-position search, etc.).
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

local D3bot = D3bot

D3bot.Async = D3bot.Async or {}
local ASYNC = D3bot.Async

---Runs the given function asynchronously.
---Compatibility wrapper preserved from legacy D3bot.
---@param state table Contains the coroutine and its state.
---@param func function The function to call asynchronously.
---@return boolean running
---@return string|nil err
function ASYNC.Run(state, func)
	local cr = state[1]
	if not cr then
		cr = coroutine.create(func)
		state[1] = cr
	end

	local succ, msg = coroutine.resume(cr)
	if not succ then
		print(string.format("D3bot: %s failed: %s.", tostring(cr), tostring(msg)))
		return false, string.format("%s failed: %s", tostring(cr), tostring(msg))
	end

	if coroutine.status(cr) ~= "suspended" then
		return false, nil
	end

	return true, nil
end

--------------------------------------------------------------------------------
-- D3bot.Scheduler — Budget-capped cooperative coroutine runner
--------------------------------------------------------------------------------

D3bot.Scheduler = D3bot.Scheduler or {}
local SCHED = D3bot.Scheduler

-- Maximum CPU time budget per Think tick in milliseconds.
SCHED.MaxBudgetMs = SCHED.MaxBudgetMs or 1.5

-- Active tasks keyed by unique string key.
SCHED._Tasks = SCHED._Tasks or {}
SCHED._TaskOrder = SCHED._TaskOrder or {}
SCHED._TickDeadline = 0
SCHED._CurrentKey = nil
SCHED._Stats = SCHED._Stats or {
	LastTickMs = 0,
	Resumes = 0,
	Completed = 0,
	Errors = 0,
}

local function nowSec()
	if SysTime then return SysTime() end
	return os.clock()
end

local function rebuildOrder()
	local order = {}
	for key, task in pairs(SCHED._Tasks) do
		order[#order + 1] = task
	end
	table.sort(order, function(a, b)
		if a.priority ~= b.priority then
			return a.priority > b.priority
		end
		return a.created < b.created
	end)
	SCHED._TaskOrder = order
end

---Schedule a cooperative coroutine task under a unique key.
---If a task with the same key is already running, returns false without restarting it.
---@param key string Unique task identifier
---@param fn function Function to execute inside the coroutine
---@param priority number|nil Higher priority runs first (default 0)
---@param onDone function|nil Optional callback(ok, ...) invoked on completion or error
---@return boolean started
function SCHED.Run(key, fn, priority, onDone)
	if not key or type(fn) ~= "function" then return false end
	local existing = SCHED._Tasks[key]
	if existing and existing.co and coroutine.status(existing.co) ~= "dead" then
		return false
	end

	local wrapped = function()
		local function errHandler(err)
			if debug and debug.traceback then
				return debug.traceback(tostring(err), 2)
			end
			return tostring(err)
		end
		return xpcall(fn, errHandler)
	end

	local task = {
		key = key,
		co = coroutine.create(wrapped),
		priority = tonumber(priority) or 0,
		onDone = onDone,
		created = nowSec(),
		cancelled = false,
	}

	SCHED._Tasks[key] = task
	rebuildOrder()
	return true
end

---Cancel a scheduled task by key.
---@param key string
---@return boolean cancelled
function SCHED.Cancel(key)
	if not key then return false end
	local task = SCHED._Tasks[key]
	if not task then return false end
	task.cancelled = true
	SCHED._Tasks[key] = nil
	rebuildOrder()
	return true
end

---Returns true if a task with the given key is currently scheduled and alive.
---@param key string
---@return boolean
function SCHED.IsRunning(key)
	if not key then return false end
	local task = SCHED._Tasks[key]
	if not task or task.cancelled or not task.co then return false end
	return coroutine.status(task.co) ~= "dead"
end

---Returns the number of currently active tasks.
---@return integer
function SCHED.GetActiveCount()
	return #SCHED._TaskOrder
end

---Yield the current coroutine if the per-tick CPU budget has been exceeded.
---Safe to call outside a coroutine (acts as a no-op).
---@return boolean yielded
function SCHED.YieldIfOverBudget()
	local running = coroutine.running()
	if not running then return false end
	if SCHED._TickDeadline > 0 and nowSec() >= SCHED._TickDeadline then
		coroutine.yield()
		return true
	end
	return false
end

---Force a cooperative yield if currently running inside a coroutine.
---@return boolean yielded
function SCHED.Yield()
	local running = coroutine.running()
	if not running then return false end
	coroutine.yield()
	return true
end

---Execute one scheduler tick, respecting MaxBudgetMs.
---@param budgetMs number|nil Optional override budget in milliseconds
function SCHED.Step(budgetMs)
	local order = SCHED._TaskOrder
	if not order or #order == 0 then
		SCHED._Stats.LastTickMs = 0
		return
	end

	local startTime = nowSec()
	local budgetSec = (budgetMs or SCHED.MaxBudgetMs or 1.5) * 0.001
	local deadline = startTime + budgetSec
	SCHED._TickDeadline = deadline

	local dirty = false
	local i = 1
	while i <= #order do
		if nowSec() >= deadline then
			break
		end

		local task = order[i]
		if not task or task.cancelled or SCHED._Tasks[task.key] ~= task then
			dirty = true
			i = i + 1
		else
			local status = coroutine.status(task.co)
			if status == "dead" then
				SCHED._Tasks[task.key] = nil
				dirty = true
				i = i + 1
			else
				SCHED._CurrentKey = task.key
				SCHED._Stats.Resumes = SCHED._Stats.Resumes + 1
				local results = { coroutine.resume(task.co) }
				SCHED._CurrentKey = nil

				local resumeOk = results[1]
				if not resumeOk then
					SCHED._Tasks[task.key] = nil
					SCHED._Stats.Errors = SCHED._Stats.Errors + 1
					dirty = true
					local errMsg = tostring(results[2])
					print(string.format("[D3bot Scheduler] Task %q crashed: %s", tostring(task.key), errMsg))
					if task.onDone then
						pcall(task.onDone, false, errMsg)
					end
					i = i + 1
				elseif coroutine.status(task.co) == "dead" then
					-- xpcall returned (xpOk, ret1, ret2, ...)
					SCHED._Tasks[task.key] = nil
					dirty = true
					local xpOk = results[2]
					if xpOk then
						SCHED._Stats.Completed = SCHED._Stats.Completed + 1
						if task.onDone then
							pcall(task.onDone, true, unpack(results, 3))
						end
					else
						SCHED._Stats.Errors = SCHED._Stats.Errors + 1
						local errMsg = tostring(results[3])
						print(string.format("[D3bot Scheduler] Task %q error: %s", tostring(task.key), errMsg))
						if task.onDone then
							pcall(task.onDone, false, errMsg)
						end
					end
					i = i + 1
				else
					-- Task yielded; rotate or advance to next task so lower-priority tasks aren't starved
					i = i + 1
				end
			end
		end
	end

	SCHED._TickDeadline = 0
	SCHED._Stats.LastTickMs = (nowSec() - startTime) * 1000

	if dirty then
		rebuildOrder()
	end
end

if hook and hook.Add then
	hook.Add("Think", "D3bot_Scheduler", function()
		SCHED.Step()
	end)
end
