-- ============================================================================
-- d3bot/sh_boot.lua — ZSC Built-in Bot Single-Mode Loader
-- Called from gamemode/sh_d3bot_bridge.lua when zs_builtin_bot = 1 and no
-- external D3bot/DEbot addon is active.
-- Pure Lua 5.1 / LuaJIT compliant (no GLua-only syntax).
-- ============================================================================

local function BootBuiltinDEbot()
	local gm = GM or GAMEMODE
	local gmFolder = (gm and gm.FolderName) or "zombiesurvival"
	local prefix = "d3bot/"
	local searchRoot = gmFolder .. "/gamemode/d3bot/"

	local netMsg = {
		NAVMESH = (NET_MSG and NET_MSG.D3BOT_NAVMESH) or "D3bot Map NavMesh",
		NAVMESH_DELTA = (NET_MSG and NET_MSG.D3BOT_NAVMESH_DELTA) or "D3bot Map NavMesh Delta",
		DEBUG_PATH = (NET_MSG and NET_MSG.D3BOT_DEBUG_PATH) or "D3bot Debug Path",
		NAVMESH_EDITOR_CMD = (NET_MSG and NET_MSG.D3BOT_NAVMESH_EDITOR_CMD) or "D3bot NavMesh Editor Cmd",
		NAVMESH_EDITOR_STATE = (NET_MSG and NET_MSG.D3BOT_NAVMESH_EDITOR_STATE) or "D3bot NavMesh Editor State",
		NAVMESH_DEBUG_OVERLAY = (NET_MSG and NET_MSG.D3BOT_NAVMESH_DEBUG_OVERLAY) or "D3bot NavMesh Debug Overlay",
		NAVMESH_VALIDATE = (NET_MSG and NET_MSG.D3BOT_NAVMESH_VALIDATE) or "D3bot NavMesh Validate",
		RECAST_OVERLAY = (NET_MSG and NET_MSG.D3BOT_RECAST_OVERLAY) or "D3bot Recast Overlay",
		TRACERT_STATE = (NET_MSG and NET_MSG.D3BOT_TRACERT_STATE) or "D3bot Tracert State",
		TRACERT_CMD = (NET_MSG and NET_MSG.D3BOT_TRACERT_CMD) or "D3bot Tracert Cmd",
		TRACERT_LIST = (NET_MSG and NET_MSG.D3BOT_TRACERT_LIST) or "D3bot Tracert List",
	}

	if SERVER then
		AddCSLuaFile(prefix .. "sh_boot.lua")
		AddCSLuaFile(prefix .. "azlib.lua")
	end

	local initAzlib = include(prefix .. "azlib.lua")
	initAzlib("D3bot", {
		"1_extraprop_sv.lua",
		"1_navmesh.lua",
		"1_navmesh_cl.lua",
		"1_navmesh_sv.lua",
		"2_mapnavmeshui_cl.lua",
		"2_mapnavmeshui_sv.lua",
	}, prefix)

	D3bot._Loaded = true
	D3bot._Booted = true
	D3bot._Source = "zsc_builtin"
	D3bot.LuaSearchRoot = searchRoot
	D3bot.IncludePrefix = prefix
	D3bot.NetMsg = netMsg
	D3bot.MapNavMeshNetworkStr = netMsg.NAVMESH
	D3bot.BotHooksId = "D3bot"

	local function loadShared(relPath)
		local full = prefix .. relPath
		if SERVER then AddCSLuaFile(full) end
		include(full)
	end

	local function loadClient(relPath)
		local full = prefix .. relPath
		if SERVER then
			AddCSLuaFile(full)
		else
			include(full)
		end
	end

	local function loadServer(relPath)
		if SERVER then
			include(prefix .. relPath)
		end
	end

	-- Shared utilities & scheduler
	loadShared("sh_async.lua")
	loadShared("sh_extend_entity.lua")
	loadShared("sh_utilities.lua")

	-- Client UI & ConVars
	loadClient("cl_convars.lua")
	loadClient("cl_ui.lua")
	loadClient("cl_recast_overlay.lua")
	loadClient("cl_tracert.lua")
	loadClient("vgui/meshing_main.lua")

	-- Built-in bot language files (gamemode/d3bot/languages/d3bot_*.lua)
	local langFiles = file.Find(searchRoot .. "languages/d3bot_*.lua", "LUA") or {}
	if #langFiles == 0 then
		langFiles = file.Find("gamemodes/" .. searchRoot .. "languages/d3bot_*.lua", "LUA") or {}
	end
	table.sort(langFiles)
	for _, fname in ipairs(langFiles) do
		local relLang = prefix .. "languages/" .. fname
		if SERVER then AddCSLuaFile(relLang) end
		if translate and translate.AddTranslation then
			LANGUAGE = {}
			include(relLang)
			for k, v in pairs(LANGUAGE) do
				translate.AddTranslation(k, v)
			end
			LANGUAGE = nil
		end
	end

	-- Server core & ZS AI stack
	if SERVER then
		loadServer("sv_config.lua")
		loadServer("sv_utilities.lua")
		loadServer("sv_navmeta.lua")
		loadServer("sv_recast_bridge.lua")
		loadServer("sv_navgraph.lua")
		loadServer("sv_path.lua")
		loadServer("sv_flowfield.lua")
		loadServer("sv_names.lua")
		loadServer("sv_debug.lua")
		loadServer("sv_navmesh_generate.lua")
		loadServer("sv_navmesh_validate.lua")
		loadServer("sv_benchmark.lua")

		loadServer("sv_zs_worldcache.lua")
		loadServer("sv_zs_classtraits.lua")
		loadServer("sv_zs_utilities.lua")
		loadServer("sv_extend_player.lua")
		loadServer("sv_zs_director.lua")
		loadServer("sv_bandit_director.lua")
		loadServer("sv_zs_bot_handler/node_metadata.lua")
		loadServer("sv_context_steering.lua")
		loadServer("sv_utility_brain.lua")
		loadServer("sv_survivor_brain.lua")
		loadServer("sv_zs_bot_handler/supervisor.lua")
		loadServer("sv_zs_bot_handler/basics.lua")
		loadServer("sv_zs_bot_handler/handle.lua")
		loadServer("sv_mini_profiler.lua")
		loadServer("sv_scenario_bench.lua")
		loadServer("sv_tracert.lua")
	end

	return D3bot
end

return BootBuiltinDEbot
