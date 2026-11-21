local mathFloor = math.floor

return function(globalK, otherLibFilesRelPathEach, includePrefix)
	-- Hot-reload safe: reuse existing global table if present.
	local lib = istable(_G[globalK]) and _G[globalK] or {}
	_G[globalK] = lib
	lib.GlobalK = globalK

	local consoleErrorColor = Color(255, 75, 0)
	function lib.LogError(msg)
		MsgC(consoleErrorColor, "Error: " .. tostring(msg) .. "\n")
	end

	function lib.TryInvoke(func, ...)
		if isfunction(func) then func(...) end
	end

	function lib.TryCatch(func, errHandler)
		local didNotError, errorMsg = xpcall(func, debug.traceback)
		if not didNotError and errHandler then
			errHandler(errorMsg)
		end
	end

	function lib.TwoWay(a, b, func)
		func(a, b)
		func(b, a)
	end

	function lib.WriteOrAdd(tbl, k, v)
		if k == nil then
			tbl[#tbl + 1] = v
		else
			tbl[k] = v
		end
	end

	-- ============================================================================
	-- Indexed Binary Min-Heap (SortedQueue)
	-- Func(a, b) returns true when `a` has WORSE priority (greater cost) than `b`,
	-- i.e. `b` should be closer to the root than `a`.
	-- Tracks each item's 1-based heap index in `PosByItem` (aliased as `Set`
	-- so legacy `queue.Set[item]` checks stay truthy).
	-- ============================================================================
	lib.SortedQueueMeta = { __index = {} }
	local sortedQueueFallback = lib.SortedQueueMeta.__index

	function lib.NewSortedQueue(func)
		local posByItem = {}
		return setmetatable({
			PosByItem = posByItem,
			Set = posByItem,
			Func = func,
		}, lib.SortedQueueMeta)
	end

	local function siftUp(self, idx)
		local func = self.Func
		local posByItem = self.PosByItem
		local item = self[idx]
		while idx > 1 do
			local parentIdx = mathFloor(idx * 0.5)
			local parentItem = self[parentIdx]
			if func(parentItem, item) then
				self[idx] = parentItem
				posByItem[parentItem] = idx
				idx = parentIdx
			else
				break
			end
		end
		self[idx] = item
		posByItem[item] = idx
		return idx
	end

	local function siftDown(self, idx, size)
		local func = self.Func
		local posByItem = self.PosByItem
		local item = self[idx]
		while true do
			local left = idx * 2
			if left > size then break end
			local best = left
			local bestItem = self[left]
			local right = left + 1
			if right <= size then
				local rightItem = self[right]
				if func(bestItem, rightItem) then
					best = right
					bestItem = rightItem
				end
			end
			if func(item, bestItem) then
				self[idx] = bestItem
				posByItem[bestItem] = idx
				idx = best
			else
				break
			end
		end
		self[idx] = item
		posByItem[item] = idx
		return idx
	end

	function sortedQueueFallback:Contains(item)
		return self.PosByItem[item] ~= nil
	end

	function sortedQueueFallback:DecreaseKey(item)
		local idx = self.PosByItem[item]
		if not idx then return false end
		siftUp(self, idx)
		return true
	end

	function sortedQueueFallback:Update(item)
		local idx = self.PosByItem[item]
		if not idx then return false end
		local newIdx = siftUp(self, idx)
		if newIdx == idx then
			siftDown(self, idx, #self)
		end
		return true
	end

	function sortedQueueFallback:Enqueue(item)
		if item == nil then return end
		local existingIdx = self.PosByItem[item]
		if existingIdx then
			local newIdx = siftUp(self, existingIdx)
			if newIdx == existingIdx then
				siftDown(self, existingIdx, #self)
			end
			return
		end

		local size = #self + 1
		self[size] = item
		self.PosByItem[item] = size
		siftUp(self, size)
	end

	function sortedQueueFallback:Dequeue()
		local size = #self
		if size == 0 then return nil end

		local posByItem = self.PosByItem
		local item = self[1]
		posByItem[item] = nil

		local last = self[size]
		self[size] = nil
		if size > 1 then
			self[1] = last
			posByItem[last] = 1
			siftDown(self, 1, size - 1)
		end

		return item
	end

	function sortedQueueFallback:Peek()
		return self[1]
	end

	function sortedQueueFallback:Size()
		return #self
	end

	function sortedQueueFallback:Clear()
		local posByItem = self.PosByItem
		for i = #self, 1, -1 do
			posByItem[self[i]] = nil
			self[i] = nil
		end
	end

	function lib.GetSplitStr(str, separator)
		return str == "" and {} or str:Split(separator)
	end
	function lib.GetWrappedStr(str, wrap) return wrap .. str .. wrap end
	function lib.GetQuotedStr(str) return lib.GetWrappedStr(str, "\"") end

	function lib.Send(...)
		(SERVER and net.Send or net.SendToServer)(...)
	end

	function lib.PairsByKeys(t, f)
		local a = {}
		for n in pairs(t) do
			a[#a + 1] = n
		end
		table.sort(a, f)
		local i = 0
		return function()
			i = i + 1
			local k = a[i]
			if k == nil then
				return nil
			else
				return k, t[k]
			end
		end
	end

	lib.QueryMeta = { __index = {} }
	local queryFallback = lib.QueryMeta.__index
	function lib.From(v) return setmetatable({ R = v }, lib.QueryMeta) end
	local from = lib.From

	function queryFallback:Any(func)
		for k, v in pairs(self.R) do
			if func(k, v) then
				self.R = true
				return self
			end
		end
		self.R = false
		return self
	end
	function queryFallback:ShallowCopy()
		local r = {}
		for k, v in pairs(self.R) do r[k] = v end
		self.R = r
		return self
	end
	function queryFallback:Len()
		local len = 0
		for _, _ in ipairs(self.R) do len = len + 1 end
		self.R = len
		return self
	end
	function queryFallback:Ks()
		local r = {}
		for k, _ in pairs(self.R) do r[#r + 1] = k end
		self.R = r
		return self
	end
	function queryFallback:Sel(func)
		local r = {}
		for k, v in pairs(self.R) do lib.WriteOrAdd(r, func(k, v)) end
		self.R = r
		return self
	end
	function queryFallback:SelSort(func, sortFunc)
		local r = {}
		for k, v in lib.PairsByKeys(self.R, sortFunc) do lib.WriteOrAdd(r, func(k, v)) end
		self.R = r
		return self
	end
	function queryFallback:SelV(func)
		local r = {}
		for k, v in pairs(self.R) do r[k] = func(v) end
		self.R = r
		return self
	end
	function queryFallback:Where(func)
		local r = {}
		for k, v in pairs(self.R) do
			if func(k, v) then r[k] = v end
		end
		self.R = r
		return self
	end
	function queryFallback:W(arr)
		local r = self.R
		for _, v in ipairs(arr) do r[#r + 1] = v end
		return self
	end
	function queryFallback:Wo(v)
		self:ShallowCopy()
		table.RemoveByValue(self.R, v)
		return self
	end
	function queryFallback:Sort(funcOrNil)
		self:ShallowCopy()
		table.sort(self.R, funcOrNil or function(a, b) return a < b end)
		return self
	end
	function queryFallback:Reverse()
		local src = self.R
		local n = #src
		local r = {}
		for i = 1, n do
			r[i] = src[n - i + 1]
		end
		self.R = r
		return self
	end
	function queryFallback:VsSet()
		local r = {}
		for _, v in ipairs(self.R) do r[v] = true end
		self.R = r
		return self
	end
	function queryFallback:Concat()
		local r = {}
		for _, arr in ipairs(self.R) do
			for _, v in ipairs(arr) do
				r[#r + 1] = v
			end
		end
		self.R = r
		return self
	end
	function queryFallback:Join(separator)
		self.R = string.Implode(separator, self.R)
		return self
	end

	function lib.GetIncludePath(luaFilePath)
		-- If already a bare relative filename (e.g. "1_navmesh.lua"), keep it relative to caller directory.
		if not luaFilePath:find("/", 1, true) then
			return luaFilePath
		end
		local gamemodeFolder = "/gamemode/"
		local gmIdx = luaFilePath:find(gamemodeFolder, 1, true)
		if gmIdx then
			return luaFilePath:sub(gmIdx + #gamemodeFolder)
		end
		local luaFolder = "lua/"
		local luaDirIdx = luaFilePath:find(luaFolder, 1, true)
		if not luaDirIdx then return luaFilePath end
		return luaFilePath:sub(luaDirIdx + #luaFolder)
	end

	function lib.GetFileInfo(path, prefix)
		local pathWoExt = path:StripExtension()
		local includePath
		if prefix and prefix ~= "" then
			includePath = prefix .. path
		else
			includePath = lib.GetIncludePath(path)
		end
		local isSvside = pathWoExt:EndsWith("_sv")
		local isClside = pathWoExt:EndsWith("_cl")
		if not isSvside and not isClside then
			isSvside = true
			isClside = true
		end
		return {
			Name = path:GetFileFromFilename(),
			NameWoExt = pathWoExt:GetFileFromFilename(),
			Dir = path:GetPathFromFilename(),
			Path = path,
			PathWoExt = pathWoExt,
			IncludeDir = includePath:GetPathFromFilename(),
			IncludePath = includePath,
			IsSvside = isSvside,
			IsClside = isClside,
		}
	end

	function lib.MakeLibFileAvailable(relInfo)
		if SERVER and relInfo.IsClside then
			AddCSLuaFile(relInfo.IncludePath)
		end
	end

	function lib.ExecuteLibFile(relInfo)
		if (SERVER and relInfo.IsSvside) or (CLIENT and relInfo.IsClside) then
			lib.TryInvoke(include(relInfo.IncludePath), lib)
		end
	end

	lib.Color = {
		Black = Color(0, 0, 0),
		White = Color(255, 255, 255),
		Red = Color(255, 0, 0),
		Orange = Color(255, 128, 0),
		Yellow = Color(255, 255, 0),
		Green = Color(0, 150, 0),
		Blocked = Color(160, 0, 255),
	}
	for _, color in pairs(lib.Color) do
		color.HalfAlpha = ColorAlpha(color, 128)
		color.EightAlpha = ColorAlpha(color, 32)
		color.SixteenthAlpha = ColorAlpha(color, 16)
	end

	function lib.GetEntsOfClss(clss)
		return from(clss):SelV(ents.FindByClass):Concat().R
	end

	for _, relPath in ipairs(otherLibFilesRelPathEach or {}) do
		local relInfo = lib.GetFileInfo(relPath, includePrefix)
		lib.MakeLibFileAvailable(relInfo)
		lib.ExecuteLibFile(relInfo)
	end

	lib.IsInitialized = true
	return lib
end
