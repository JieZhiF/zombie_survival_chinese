-- ============================================================================
-- sv_mini_profiler.lua — DEbot Built-in Headless Mini Profiler
-- Inspired by Falco's FProfiler (debug.sethook "cr" + SysTime), redesigned for
-- headless server console / scenario benchmark profiling:
--   1. Low-overhead hook: direct debug.sethook(onEvent, "cr"), lazy metadata
--      capture (debug.getinfo "nS" once per unique function, not every call).
--   2. True Self Time (exclusive) + Inclusive Time + Call Count + Max Spike.
--   3. Stack-unwind safe across LuaJIT tail calls and pcall/error unwinds.
--   4. Automatic subsystem attribution (DEbot / ZS Gamemode / ZS Entities /
--      Other Addons / Engine [C]) and DEbot per-file CPU breakdown.
--   5. Standalone console commands:
--        d3bot_profile_run [durationSec] [tag]
--        d3bot_profile_stop
--        d3bot_profile_status
-- Pure Lua 5.1 / LuaJIT compliant. Zero UI dependency.
-- ============================================================================

D3bot = D3bot or {}
D3bot.MiniProfiler = D3bot.MiniProfiler or {}
local PROF = D3bot.MiniProfiler

local PROFILE_DIR = "d3bot/benchmarks/profiles"
local TIMER_STANDALONE = "D3bot_MiniProfiler_StandaloneStop"

local debug_getinfo = debug and debug.getinfo
local debug_sethook = debug and debug.sethook
local debug_gethook = debug and debug.gethook
local SysTimeFn = SysTime
local table_sort = table.sort
local string_format = string.format
local string_find = string.find
local string_match = string.match
local math_max = math.max

-- Internal session state
local isRunning = false
local startSysTime = 0
local stopSysTime = 0
local sessionTag = "manual"
local sessionCaller = nil

-- Flat O(1) hot-path storage (no per-call table allocations)
local callCounts = {}
local inclusiveTimes = {}
local selfTimes = {}
local maxSingleTimes = {}
local funcMeta = {}       -- [func] = { name = "...", src = "...", line = 0, what = "Lua" }
local recCount = {}

-- Parallel call-stack arrays (pre-allocated slots reused)
local stackFunc = {}
local stackCaller = {}
local stackStart = {}
local stackChild = {}
local stackDepth = 0
local lastEventTime = 0

local MAX_STACK_DEPTH = 512

-- Forward refs so the hook can ignore Start/Stop boundary calls
local stopInternal
local onHookEvent

local function emit(ply, msg)
	print("[D3bot Profiler] " .. tostring(msg))
	if IsValid and IsValid(ply) and ply.PrintMessage then
		ply:PrintMessage(HUD_PRINTTALK, "[D3bot Profiler] " .. tostring(msg))
	end
end

local function isAuthorized(ply)
	if not IsValid or not IsValid(ply) then return true end
	return ply:IsSuperAdmin()
end

local function clearState()
	callCounts = {}
	inclusiveTimes = {}
	selfTimes = {}
	maxSingleTimes = {}
	funcMeta = {}
	recCount = {}
	stackFunc = {}
	stackCaller = {}
	stackStart = {}
	stackChild = {}
	stackDepth = 0
	lastEventTime = 0
end

local function captureMeta(func, infoLevel)
	local info = debug_getinfo(infoLevel, "nS")
	local name = (info and info.name and info.name ~= "") and info.name or nil
	local src = (info and info.short_src) or "[C]"
	local line = (info and info.linedefined) or 0
	local what = (info and info.what) or "Lua"
	if not name then
		if what == "C" then
			name = "[C]"
		else
			name = string_format("anon@L%d", line)
		end
	end
	local meta = {
		name = name,
		src = src,
		line = line,
		what = what,
	}
	funcMeta[func] = meta
	return meta
end

local function popFrame(idx, now)
	local fn = stackFunc[idx]
	local dt = now - (stackStart[idx] or now)
	if dt < 0 then dt = 0 end

	local childDt = stackChild[idx] or 0
	local selfDt = dt - childDt
	if selfDt < 0 then selfDt = 0 end

	selfTimes[fn] = (selfTimes[fn] or 0) + selfDt

	local rc = (recCount[fn] or 1) - 1
	if rc <= 0 then
		recCount[fn] = 0
		inclusiveTimes[fn] = (inclusiveTimes[fn] or 0) + dt
		local prevMax = maxSingleTimes[fn]
		if not prevMax or dt > prevMax then
			maxSingleTimes[fn] = dt
		end
	else
		recCount[fn] = rc
	end

	-- Clear slot references to avoid retaining closures
	stackFunc[idx] = nil
	stackCaller[idx] = nil
	stackStart[idx] = nil
	stackChild[idx] = nil

	-- Roll full elapsed duration into caller's child accumulator
	if idx > 1 then
		stackChild[idx - 1] = (stackChild[idx - 1] or 0) + dt
	end
end

onHookEvent = function(event)
	local info = debug_getinfo(2, "f")
	if not info then return end
	local func = info.func
	if not func or func == stopInternal or func == debug_sethook or func == onHookEvent then
		return
	end

	local now = SysTimeFn()

	if event == "call" then
		-- Resync stack across LuaJIT tail calls (e.g., ulib hook.Call -> return GamemodeFunction),
		-- fresh C++ -> Lua root entries (discarding C++ idle sleep between ticks), and pcall unwinds.
		local callerInfo = debug_getinfo(3, "f")
		local callerFunc = callerInfo and callerInfo.func or nil

		if stackDepth > 0 and callerFunc ~= stackFunc[stackDepth] then
			if callerFunc == nil then
				-- Fresh C++ -> Lua entry OR root tail call replacing stackFunc[1]:
				-- If stackDepth == 1 and stackCaller[1] == nil, could be root tail call OR new tick;
				-- close stale frame(s) at lastEventTime if a gap elapsed, or now if continuous tail call.
				local closeTime = (lastEventTime > 0 and lastEventTime >= (stackStart[stackDepth] or 0) and (now - lastEventTime) > 0.0005)
					and lastEventTime or now
				for i = stackDepth, 1, -1 do
					popFrame(i, closeTime)
				end
				stackDepth = 0
			elseif callerFunc == stackCaller[stackDepth] then
				-- Exact LuaJIT tail call: caller replaced stackFunc[stackDepth] with func
				popFrame(stackDepth, now)
				stackDepth = stackDepth - 1
			else
				-- Check if callerFunc matches an ancestor frame (multi-level tail call or pcall error unwind)
				local matchIdx = nil
				for i = stackDepth - 1, 1, -1 do
					if stackFunc[i] == callerFunc then
						matchIdx = i
						break
					end
				end
				if matchIdx then
					local closeTime = (lastEventTime > 0 and lastEventTime >= (stackStart[stackDepth] or 0))
						and lastEventTime or now
					for i = stackDepth, matchIdx + 1, -1 do
						popFrame(i, closeTime)
					end
					stackDepth = matchIdx
				end
			end
		end

		callCounts[func] = (callCounts[func] or 0) + 1
		if not funcMeta[func] then
			-- Level 3 inside captureMeta corresponds to level 2 inside onHookEvent (the called function)
			captureMeta(func, 3)
		end
		recCount[func] = (recCount[func] or 0) + 1

		if stackDepth < MAX_STACK_DEPTH then
			stackDepth = stackDepth + 1
			stackFunc[stackDepth] = func
			stackCaller[stackDepth] = callerFunc
			stackStart[stackDepth] = now
			stackChild[stackDepth] = 0
		end
		lastEventTime = now
	else
		-- "return" or "tail return"
		lastEventTime = now
		if stackDepth <= 0 then return end

		-- Fast path: top of stack matches (99%+ of returns)
		if stackFunc[stackDepth] == func then
			popFrame(stackDepth, now)
			stackDepth = stackDepth - 1
			return
		end

		-- Unwind path: handles LuaJIT tail calls and pcall/error multi-frame unwinds
		local matchIdx = nil
		for i = stackDepth - 1, 1, -1 do
			if stackFunc[i] == func then
				matchIdx = i
				break
			end
		end
		if matchIdx then
			for i = stackDepth, matchIdx, -1 do
				popFrame(i, now)
			end
			stackDepth = matchIdx - 1
		end
	end
end

-- ============================================================================
-- Subsystem & Path Classification (runs offline after hook is disabled)
-- ============================================================================
local function normalizeSrc(src)
	if type(src) ~= "string" then return "[C]" end
	local s = src:gsub("\\", "/")
	s = s:gsub("^@", "")
	return s
end

local function classifySource(src, what)
	local s = normalizeSrc(src)
	if what == "C" or s == "[C]" or s == "=[C]" then
		return "Engine / C", nil
	end

	-- Match DEbot / D3bot files (both standalone lua/d3bot/ and ZSC gamemode/d3bot/)
	local d3sub = string_match(s, "d3bot/(.+)$")
	if d3sub or string_find(s, "ulx_d3bot_module", 1, true) or string_find(s, "ulx_zs_builtin_bot", 1, true) or string_find(s, "sh_d3bot_bridge", 1, true) then
		local fileKey = d3sub or string_match(s, "([^/]+%.lua)$") or s
		return "DEbot / D3bot", fileKey
	end

	if string_find(s, "zombiesurvival/gamemode/", 1, true) then
		return "ZS Gamemode", nil
	end
	if string_find(s, "zombiesurvival/entities/", 1, true) then
		return "ZS Weapons/Entities", nil
	end

	local addonName = string_match(s, "addons/([^/]+)/")
	if addonName then
		if addonName == "zombie_survival_modified_edition" or addonName == "zombie_survival_change" then
			return "ZS Gamemode", nil
		end
		return "Addon: " .. addonName, nil
	end

	if string_find(s, "lua/includes/", 1, true) or string_find(s, "^includes/", 1) then
		return "GMod Base / Includes", nil
	end

	return "Other Lua", nil
end

local function shortenPath(src)
	local s = normalizeSrc(src)
	local d3sub = string_match(s, "(d3bot/.+)$")
	if d3sub then return d3sub end
	local gmSub = string_match(s, "(zombiesurvival/.+)$")
	if gmSub then return gmSub end
	local addonSub = string_match(s, "(addons/.+)$")
	if addonSub then return addonSub end
	return s
end

-- ============================================================================
-- Public API: Start / Stop / BuildReport / FormatMarkdown
-- ============================================================================

function PROF.IsRunning()
	return isRunning
end

function PROF.GetElapsedSec()
	if isRunning then
		return math_max(0, SysTimeFn() - startSysTime)
	end
	return math_max(0, stopSysTime - startSysTime)
end

---Start a headless profiling session.
---@param tag string|nil
---@return boolean ok
---@return string|nil errMsg
function PROF.Start(tag)
	if not debug_sethook or not debug_getinfo then
		return false, "debug.sethook/debug.getinfo unavailable in this Lua runtime"
	end
	if isRunning then
		return false, "MiniProfiler is already running"
	end
	if debug_gethook then
		local existing = debug_gethook()
		if existing ~= nil then
			return false, "Another debug hook (e.g., FProfiler) is currently active; stop it first"
		end
	end

	clearState()
	sessionTag = tostring(tag or "manual")
	startSysTime = SysTimeFn()
	stopSysTime = startSysTime
	isRunning = true

	debug_sethook(onHookEvent, "cr")
	return true, nil
end

stopInternal = function()
	if not isRunning then
		return nil
	end
	if debug_sethook then
		debug_sethook()
	end
	stopSysTime = SysTimeFn()
	isRunning = false

	-- Flush any still-open stack frames cleanly
	for i = stackDepth, 1, -1 do
		popFrame(i, stopSysTime)
	end
	stackDepth = 0

	return PROF.BuildReport()
end

---Stop the active profiling session and return the structured report table.
---@param opts table|nil
---@return table|nil
function PROF.Stop(opts)
	if not isRunning then return nil end
	if debug_sethook then
		debug_sethook()
	end
	stopSysTime = SysTimeFn()
	isRunning = false

	for i = stackDepth, 1, -1 do
		popFrame(i, stopSysTime)
	end
	stackDepth = 0

	return PROF.BuildReport(opts)
end

---Build structured summary tables from the last profiling session.
---@param opts table|nil  { topSelf=25, topInclusive=25, topCalls=20, topSpikes=15 }
---@return table
function PROF.BuildReport(opts)
	opts = opts or {}
	local topSelfN = opts.topSelf or 25
	local topIncN = opts.topInclusive or 25
	local topCallsN = opts.topCalls or 20
	local topSpikesN = opts.topSpikes or 15

	local durationSec = math_max(0.0001, stopSysTime - startSysTime)
	local rows = {}
	local totalSelfSec = 0
	local totalCalls = 0

	local bySubsystem = {} -- [name] = { name, selfSec, calls, funcs }
	local byDebotFile = {} -- [file] = { file, selfSec, calls, funcs }

	for func, calls in pairs(callCounts) do
		local meta = funcMeta[func]
		if not meta and debug_getinfo then
			local info = debug_getinfo(func, "S")
			meta = {
				name = (info and info.what == "C") and "[C]" or "anon",
				src = (info and info.short_src) or "[C]",
				line = (info and info.linedefined) or 0,
				what = (info and info.what) or "Lua",
			}
		end
		meta = meta or { name = "unknown", src = "[C]", line = 0, what = "Lua" }

		local selfSec = selfTimes[func] or 0
		local incSec = inclusiveTimes[func] or selfSec
		if incSec < selfSec then incSec = selfSec end
		local maxSec = maxSingleTimes[func] or 0

		totalSelfSec = totalSelfSec + selfSec
		totalCalls = totalCalls + calls

		local subsystem, debotFile = classifySource(meta.src, meta.what)
		local subEntry = bySubsystem[subsystem]
		if not subEntry then
			subEntry = { name = subsystem, selfSec = 0, calls = 0, funcs = 0 }
			bySubsystem[subsystem] = subEntry
		end
		subEntry.selfSec = subEntry.selfSec + selfSec
		subEntry.calls = subEntry.calls + calls
		subEntry.funcs = subEntry.funcs + 1

		if debotFile then
			local fileEntry = byDebotFile[debotFile]
			if not fileEntry then
				fileEntry = { file = debotFile, selfSec = 0, calls = 0, funcs = 0 }
				byDebotFile[debotFile] = fileEntry
			end
			fileEntry.selfSec = fileEntry.selfSec + selfSec
			fileEntry.calls = fileEntry.calls + calls
			fileEntry.funcs = fileEntry.funcs + 1
		end

		rows[#rows + 1] = {
			name = meta.name,
			path = shortenPath(meta.src),
			line = meta.line,
			subsystem = subsystem,
			calls = calls,
			selfMs = selfSec * 1000,
			inclusiveMs = incSec * 1000,
			avgMs = (calls > 0) and ((incSec * 1000) / calls) or 0,
			maxSingleMs = maxSec * 1000,
		}
	end

	local totalSelfMs = totalSelfSec * 1000
	local denomMs = (totalSelfMs > 0) and totalSelfMs or 1

	for i = 1, #rows do
		rows[i].selfPct = (rows[i].selfMs / denomMs) * 100
	end

	local function copyTop(sortFn, limit)
		local copy = {}
		for i = 1, #rows do
			copy[i] = rows[i]
		end
		table_sort(copy, sortFn)
		local out = {}
		local n = math.min(#copy, limit)
		for i = 1, n do
			out[i] = copy[i]
		end
		return out
	end

	local subsystemList = {}
	for _, entry in pairs(bySubsystem) do
		subsystemList[#subsystemList + 1] = {
			name = entry.name,
			selfMs = entry.selfSec * 1000,
			selfPct = ((entry.selfSec * 1000) / denomMs) * 100,
			calls = entry.calls,
			funcs = entry.funcs,
		}
	end
	table_sort(subsystemList, function(a, b) return a.selfMs > b.selfMs end)

	local debotFileList = {}
	for _, entry in pairs(byDebotFile) do
		debotFileList[#debotFileList + 1] = {
			file = entry.file,
			selfMs = entry.selfSec * 1000,
			selfPct = ((entry.selfSec * 1000) / denomMs) * 100,
			calls = entry.calls,
			funcs = entry.funcs,
		}
	end
	table_sort(debotFileList, function(a, b) return a.selfMs > b.selfMs end)

	return {
		tag = sessionTag,
		map = (game and game.GetMap and game.GetMap()) or "unknown",
		timestamp = os.date("%Y-%m-%d %H:%M:%S"),
		fileTimestamp = os.date("%Y%m%d_%H%M%S"),
		durationSec = durationSec,
		totalMeasuredCpuMs = totalSelfMs,
		cpuBudgetPct = (totalSelfSec / durationSec) * 100,
		uniqueFunctions = #rows,
		totalCalls = totalCalls,
		subsystems = subsystemList,
		debotFiles = debotFileList,
		topSelf = copyTop(function(a, b) return a.selfMs > b.selfMs end, topSelfN),
		topInclusive = copyTop(function(a, b) return a.inclusiveMs > b.inclusiveMs end, topIncN),
		topCalls = copyTop(function(a, b) return a.calls > b.calls end, topCallsN),
		topSpikes = copyTop(function(a, b) return a.maxSingleMs > b.maxSingleMs end, topSpikesN),
	}
end

---Render a MiniProfiler report as Markdown sections (reusable standalone or embedded in Scenario report).
---@param rep table
---@param headingPrefix string|nil  e.g. "##" (standalone) or "###" (embedded)
---@return string
function PROF.FormatMarkdown(rep, headingPrefix)
	if not rep then return "" end
	local h = headingPrefix or "##"
	local lines = {
		string_format("%s Mini Profiler Hotspot Breakdown (`%.2f s` window)", h, rep.durationSec or 0),
		"",
		string_format("- **Measured Lua/C Self CPU**: `%.2f ms` (`%.1f%%` of wall time, note: hook active disables JIT)",
			rep.totalMeasuredCpuMs or 0, rep.cpuBudgetPct or 0),
		string_format("- **Unique Functions**: `%d` | **Total Calls**: `%d`",
			rep.uniqueFunctions or 0, rep.totalCalls or 0),
		"",
		h .. "# Subsystem CPU Attribution (Self Time)",
		"",
		"| Subsystem | Self Time (ms) | Share | Calls | Functions |",
		"| :--- | ---: | ---: | ---: | ---: |",
	}

	for _, s in ipairs(rep.subsystems or {}) do
		lines[#lines + 1] = string_format("| %s | %.2f ms | %.1f%% | %d | %d |",
			s.name, s.selfMs, s.selfPct, s.calls, s.funcs)
	end

	if rep.debotFiles and #rep.debotFiles > 0 then
		lines[#lines + 1] = ""
		lines[#lines + 1] = h .. "# DEbot Per-File CPU Breakdown (Self Time)"
		lines[#lines + 1] = ""
		lines[#lines + 1] = "| DEbot File | Self Time (ms) | Share of All CPU | Calls | Functions |"
		lines[#lines + 1] = "| :--- | ---: | ---: | ---: | ---: |"
		local maxFiles = math.min(#rep.debotFiles, 20)
		for i = 1, maxFiles do
			local f = rep.debotFiles[i]
			lines[#lines + 1] = string_format("| `%s` | %.2f ms | %.1f%% | %d | %d |",
				f.file, f.selfMs, f.selfPct, f.calls, f.funcs)
		end
	end

	local function appendFuncTable(title, list)
		if not list or #list == 0 then return end
		lines[#lines + 1] = ""
		lines[#lines + 1] = h .. "# " .. title
		lines[#lines + 1] = ""
		lines[#lines + 1] = "| # | Function | Location | Self (ms) | Share | Inclusive (ms) | Calls | Avg (ms) | Max Spike (ms) |"
		lines[#lines + 1] = "| ---: | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |"
		for i, r in ipairs(list) do
			local loc = (r.line and r.line > 0) and string_format("`%s:%d`", r.path, r.line) or string_format("`%s`", r.path)
			lines[#lines + 1] = string_format("| %d | `%s` | %s | %.2f | %.1f%% | %.2f | %d | %.4f | %.3f |",
				i, r.name, loc, r.selfMs, r.selfPct or 0, r.inclusiveMs, r.calls, r.avgMs, r.maxSingleMs)
		end
	end

	appendFuncTable("Top Bottlenecks by Self Time (Exclusive CPU)", rep.topSelf)
	appendFuncTable("Top Bottlenecks by Inclusive Time (Call Roots)", rep.topInclusive)
	appendFuncTable("Top Single-Call Spikes (Lag Spike Culprits)", rep.topSpikes)
	appendFuncTable("Top Most Often Called Functions", rep.topCalls)

	lines[#lines + 1] = ""
	return table.concat(lines, "\n")
end

---Print a compact console summary of subsystem breakdown and top 5 Self-Time hotspots.
function PROF.PrintSummary(rep, ply)
	if not rep then return end
	emit(ply, string_format("Profile window %.2fs | CPU=%.1fms (%.1f%% wall) | funcs=%d calls=%d",
		rep.durationSec or 0, rep.totalMeasuredCpuMs or 0, rep.cpuBudgetPct or 0,
		rep.uniqueFunctions or 0, rep.totalCalls or 0))

	local subParts = {}
	for i = 1, math.min(#(rep.subsystems or {}), 5) do
		local s = rep.subsystems[i]
		subParts[#subParts + 1] = string_format("%s=%.1f%%", s.name, s.selfPct)
	end
	if #subParts > 0 then
		emit(ply, "  Subsystems (Self): " .. table.concat(subParts, " | "))
	end

	if rep.topSelf and #rep.topSelf > 0 then
		emit(ply, "  Top 5 Self-Time Hotspots:")
		for i = 1, math.min(#rep.topSelf, 5) do
			local r = rep.topSelf[i]
			emit(ply, string_format("    #%d %s (%s:%d) self=%.2fms (%.1f%%) inc=%.2fms calls=%d max=%.3fms",
				i, r.name, r.path, r.line or 0, r.selfMs, r.selfPct or 0, r.inclusiveMs, r.calls, r.maxSingleMs))
		end
	end
end

---Save standalone profiler report to data/d3bot/benchmarks/profiles/.
function PROF.SaveStandaloneReport(rep, ply)
	if not rep then return nil, nil end
	file.CreateDir("d3bot")
	file.CreateDir("d3bot/benchmarks")
	file.CreateDir(PROFILE_DIR)

	local safeTag = tostring(rep.tag or "manual"):gsub("[^%w_%-]", "_")
	local baseName = string_format("%s_%s_%s", rep.map or "unknown", safeTag, rep.fileTimestamp or os.date("%Y%m%d_%H%M%S"))
	local jsonPath = PROFILE_DIR .. "/" .. baseName .. ".json"
	-- GMod file.Write blocks .md extension; use .md.txt so it writes reliably and stays Markdown-readable.
	local mdPath = PROFILE_DIR .. "/" .. baseName .. ".md.txt"

	local mdHeader = table.concat({
		"# DEbot Standalone Mini Profiler Report",
		"",
		string_format("- **Map**: `%s`", rep.map or "unknown"),
		string_format("- **Tag**: `%s`", safeTag),
		string_format("- **Timestamp**: `%s`", rep.timestamp or ""),
		"",
	}, "\n")
	local mdStr = mdHeader .. PROF.FormatMarkdown(rep, "##")
	local jsonStr = util.TableToJSON(rep, true)

	file.Write(jsonPath, jsonStr)
	file.Write(mdPath, mdStr)

	PROF.PrintSummary(rep, ply)
	emit(ply, "Saved JSON: data/" .. jsonPath)
	emit(ply, "Saved Markdown: data/" .. mdPath)
	return jsonPath, mdPath
end

-- ============================================================================
-- Standalone Console Commands & Safety Cleanup
-- ============================================================================
local HOOK_STANDALONE_WALLCLOCK = "D3bot_MiniProfiler_WallClockStop"

local function cleanupStandaloneTimers()
	if timer and timer.Remove then timer.Remove(TIMER_STANDALONE) end
	if hook and hook.Remove then hook.Remove("Think", HOOK_STANDALONE_WALLCLOCK) end
end

function PROF.RunTimed(ply, durationSec, tag)
	local dur = math.Clamp(tonumber(durationSec) or 10, 1, 60)
	local ok, err = PROF.Start(tag or "console")
	if not ok then
		emit(ply, "Failed to start profiler: " .. tostring(err))
		return false
	end
	sessionCaller = ply
	local deadlineSys = SysTimeFn() + dur
	emit(ply, string_format("Started standalone profiling for %ds wall time (tag='%s')...", dur, tostring(tag or "console")))

	local function finishStandalone()
		cleanupStandaloneTimers()
		if not PROF.IsRunning() then return end
		local rep = PROF.Stop()
		if rep then
			PROF.SaveStandaloneReport(rep, sessionCaller)
		end
		sessionCaller = nil
	end

	-- Wall-clock guard so hook overhead slowing CurTime does not stretch a 10s capture into 25s
	if hook and hook.Add then
		hook.Add("Think", HOOK_STANDALONE_WALLCLOCK, function()
			if not PROF.IsRunning() then
				cleanupStandaloneTimers()
				return
			end
			if SysTimeFn() >= deadlineSys then
				finishStandalone()
			end
		end)
	end
	if timer and timer.Create then
		timer.Create(TIMER_STANDALONE, dur, 1, finishStandalone)
	end
	return true
end

function PROF.StopStandalone(ply)
	cleanupStandaloneTimers()
	if not PROF.IsRunning() then
		emit(ply, "MiniProfiler is not currently running.")
		return nil
	end
	local rep = PROF.Stop()
	if rep then
		PROF.SaveStandaloneReport(rep, ply or sessionCaller)
	end
	sessionCaller = nil
	return rep
end

if concommand and concommand.Add then
	concommand.Add("d3bot_profile_run", function(ply, _, args)
		if not isAuthorized(ply) then return end
		PROF.RunTimed(ply, args and args[1], args and args[2])
	end)

	concommand.Add("d3bot_profile_stop", function(ply)
		if not isAuthorized(ply) then return end
		PROF.StopStandalone(ply)
	end)

	concommand.Add("d3bot_profile_status", function(ply)
		if not isAuthorized(ply) then return end
		if PROF.IsRunning() then
			emit(ply, string_format("Status: RUNNING (elapsed %.2fs, tag='%s')", PROF.GetElapsedSec(), sessionTag))
		else
			emit(ply, "Status: IDLE")
		end
	end)
end

if hook and hook.Add then
	hook.Add("ShutDown", "D3bot_MiniProfiler_ShutDownCleanup", function()
		if isRunning and debug_sethook then
			debug_sethook()
			isRunning = false
		end
	end)
end
