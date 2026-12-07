-- ============================================================================
-- sv_devreload - 开发者热重载（开发用）
-- 监视 vgui 目录全部 .lua 及字体/选项文件，变化时自动把新内容广播给所有客户端执行
-- （等效于自动执行 lua_openscript_cl，UI 迭代免 restartmap）
-- 开关：zs_devreload 1（默认关闭）
-- ============================================================================
if SERVER then
	local cvDevReload = CreateConVar("zs_devreload", "0", FCVAR_ARCHIVE, "开发用：自动监听 vgui 文件修改并广播热重载")

	local vguiDir = "gamemodes/zombiesurvival/gamemode/vgui"
	local ExtraFiles = {
		"gamemodes/zombiesurvival/gamemode/cl_font.lua",
		"gamemodes/zombiesurvival/gamemode/cl_options.lua",
	}

	local LastTimes = {}

	-- 当前监视列表（vgui 目录全部 .lua + 额外文件）
	local function GetWatchList()
		local list = {}
		for _, f in ipairs(file.Find(vguiDir .. "/*.lua", "GAME")) do
			list[vguiDir .. "/" .. f] = true
		end
		for _, p in ipairs(ExtraFiles) do
			list[p] = true
		end
		return list
	end

	-- 新文件记录基线时间（不立即重载）
	local function InitBaselines()
		for path in pairs(GetWatchList()) do
			if not LastTimes[path] then
				LastTimes[path] = file.Time(path, "GAME")
			end
		end
	end

	local function DevReloadTick()
		if not cvDevReload:GetBool() then
			timer.Remove("ZSDevReload")
			return
		end

		-- 刷新列表：捕获新增文件、清理已删除文件
		local watch = GetWatchList()
		for path in pairs(LastTimes) do
			if not watch[path] then LastTimes[path] = nil end
		end
		InitBaselines()

		for path, last in pairs(LastTimes) do
			local t = file.Time(path, "GAME")
			if t and t ~= last then
				LastTimes[path] = t

				local content = file.Read(path, "GAME")
				if content then
					local compressed = util.Compress(content)
					if compressed and #compressed <= 60000 then
						local humans = player.GetHumans()
						if #humans > 0 then
							net.Start(NET_MSG.DEVRELOAD)
								net.WriteString(path)
								net.WriteUInt(#compressed, 16)
								net.WriteData(compressed, #compressed)
							net.Send(humans)
						end
						print("[ZSDevReload] 已热重载 " .. path .. " (" .. #compressed .. "B)")
					else
						print("[ZSDevReload] 跳过超大文件（压缩后超 60KB）: " .. path)
					end
				end
			end
		end
	end

	local function SyncDevReloadState(enabled)
		if enabled then
			LastTimes = {}
			InitBaselines()
			timer.Create("ZSDevReload", 2, 0, DevReloadTick)
		else
			timer.Remove("ZSDevReload")
			LastTimes = {}
		end
	end

	-- 默认关闭时零扫描、零常驻定时器；仅在开关开启时启停
	if cvDevReload:GetBool() then
		SyncDevReloadState(true)
	end
	cvars.AddChangeCallback("zs_devreload", function(_, _, newval)
		SyncDevReloadState(tonumber(newval) ~= 0 and newval ~= "false")
	end, "ZSDevReload_Toggle")
end
