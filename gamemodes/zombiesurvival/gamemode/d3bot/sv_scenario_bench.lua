--[[
    DEbot 三档负载 AI 场景基准测试套件（两阶段无污染采样）

    游戏内位置：服务端控制台或超管执行 `d3bot_scenario_run <low|medium|high|all>` 及 `!debugmenu` 快捷按钮
    文件位置：
        本文件    d3bot/sv_scenario_bench.lua   防线加载、人类预热、僵尸渐进释放、帧时采样与报表输出
        关联      d3bot/sv_mini_profiler.lua    Phase 2 热点剖析窗口采样器
                  sh_debugregistry.lua          调试菜单中的无空格快捷命令入口
                  其余见 docs/ai/index.md
    常改：
        僵尸渐进定时    ensureZombieRampTimer   人口与波次控制区，L508
        人口平衡维护    balanceScenarioBots     人口与波次控制区，L522
        压测启动入口    Scenario.Run            生命周期区，L1121
    区域：
        1 ConVar 与档位定义  2 防线保存与加载  3 人口预热与渐进生成
        4 Phase 1 帧时采样   5 Phase 2 热点剖析  6 报表落盘与对比指令
]]
--   d3bot_scenario_status                    -- 查看当前测试阶段、实时帧时、内存与战斗统计
--   d3bot_scenario_stop                      -- 立即中止测试、踢出测试 Bot 并恢复服务器原配置
--   d3bot_scenario_compare <文件A> <文件B>    -- 对比两份 JSON 报告的帧时、内存、事件与 DEbot CPU 占比回归
--   d3bot_scenario_save_cade                 -- 保存当前地图防线到 data/zs_nailplacer/maps/<地图名>.json
--
-- 独立 Mini Profiler 用法（不跑场景测试也能随时抓线上热点）：
--   d3bot_profile_run [时长秒] [标签]        -- 采样服务端函数热点（默认 10 秒），报告输出到 data/d3bot/benchmarks/profiles/
--   d3bot_profile_status                     -- 查看 Mini Profiler 运行状态
--   d3bot_profile_stop                       -- 提前结束采样并立即保存报告
--
-- 报告输出目录：
--   场景基准：garrysmod/data/d3bot/benchmarks/scenarios/<地图>_<档位>_<时间戳>.(json|md.txt)
--   独立剖析：garrysmod/data/d3bot/benchmarks/profiles/<地图>_<标签>_<时间戳>.(json|md.txt)
--
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

D3bot = D3bot or {}
D3bot.ScenarioBench = D3bot.ScenarioBench or {}
local Scenario = D3bot.ScenarioBench

local BENCH_DIR = "d3bot/benchmarks/scenarios"
local NAILPLACER_DIR = "zs_nailplacer/maps"
local HOOK_PREFIX = "D3bot_ScenarioBench_"
local TIMER_FINISH = "D3bot_ScenarioBench_Finish"
local TIMER_PROFILE_FINISH = "D3bot_ScenarioBench_ProfileFinish"
local TIMER_MAINTAIN = "D3bot_ScenarioBench_Maintain"
local TIMER_WARMUP = "D3bot_ScenarioBench_Warmup"
local TIMER_ZOMBIE_RAMP = "D3bot_ScenarioBench_ZombieRamp"
local TIMER_NEXT_TIER = "D3bot_ScenarioBench_NextTier"

-- 可自定义三档负载参数与 Phase 2 剖析窗口 ConVar
local cvProfileSec      = CreateConVar("d3bot_scenario_profile_sec", "10", FCVAR_ARCHIVE, "场景基准 Phase 1 结束后追加的 Mini Profiler 热点采样秒数（0 = 关闭）")
local cvZombieDelay     = CreateConVar("d3bot_scenario_zombie_delay", "12", FCVAR_ARCHIVE, "压力测试先生成人类后，等待多少秒再开始加入僵尸（默认 12 秒，推荐 10-15 秒）")
local cvZombieInterval  = CreateConVar("d3bot_scenario_zombie_interval", "0.3", FCVAR_ARCHIVE, "压力测试僵尸逐只加入的时间间隔（秒，默认 0.3s）")
local cvLowSurvivors    = CreateConVar("d3bot_scenario_low_survivors", "4", FCVAR_ARCHIVE, "低负载档（low）人类 Bot 数量")
local cvLowZombies      = CreateConVar("d3bot_scenario_low_zombies", "8", FCVAR_ARCHIVE, "低负载档（low）僵尸 Bot 数量")
local cvLowWave         = CreateConVar("d3bot_scenario_low_wave", "1", FCVAR_ARCHIVE, "低负载档（low）目标波次")
local cvLowDuration     = CreateConVar("d3bot_scenario_low_duration", "90", FCVAR_ARCHIVE, "低负载档（low）默认测试时长（秒）")
local cvLowBosses       = CreateConVar("d3bot_scenario_low_bosses", "0", FCVAR_ARCHIVE, "低负载档（low）Boss 数量")

local cvMedSurvivors    = CreateConVar("d3bot_scenario_medium_survivors", "8", FCVAR_ARCHIVE, "中负载档（medium）人类 Bot 数量")
local cvMedZombies      = CreateConVar("d3bot_scenario_medium_zombies", "16", FCVAR_ARCHIVE, "中负载档（medium）僵尸 Bot 数量")
local cvMedWave         = CreateConVar("d3bot_scenario_medium_wave", "3", FCVAR_ARCHIVE, "中负载档（medium）目标波次")
local cvMedDuration     = CreateConVar("d3bot_scenario_medium_duration", "120", FCVAR_ARCHIVE, "中负载档（medium）默认测试时长（秒）")
local cvMedBosses       = CreateConVar("d3bot_scenario_medium_bosses", "0", FCVAR_ARCHIVE, "中负载档（medium）Boss 数量")

local cvHighSurvivors   = CreateConVar("d3bot_scenario_high_survivors", "12", FCVAR_ARCHIVE, "高负载档（high）人类 Bot 数量")
local cvHighZombies     = CreateConVar("d3bot_scenario_high_zombies", "24", FCVAR_ARCHIVE, "高负载档（high）僵尸 Bot 数量")
local cvHighWave        = CreateConVar("d3bot_scenario_high_wave", "5", FCVAR_ARCHIVE, "高负载档（high）目标波次")
local cvHighDuration    = CreateConVar("d3bot_scenario_high_duration", "120", FCVAR_ARCHIVE, "高负载档（high）默认测试时长（秒）")
local cvHighBosses      = CreateConVar("d3bot_scenario_high_bosses", "2", FCVAR_ARCHIVE, "高负载档（high）Boss 数量")

local function getTierConfig(tierName)
	local t = string.lower(tostring(tierName or ""))
	if t == "low" then
		return {
			name = "low",
			survivors = math.max(0, cvLowSurvivors:GetInt()),
			zombies = math.max(1, cvLowZombies:GetInt()),
			wave = math.max(1, cvLowWave:GetInt()),
			duration = math.max(5, cvLowDuration:GetInt()),
			bosses = math.max(0, cvLowBosses:GetInt()),
		}
	elseif t == "medium" or t == "med" then
		return {
			name = "medium",
			survivors = math.max(0, cvMedSurvivors:GetInt()),
			zombies = math.max(1, cvMedZombies:GetInt()),
			wave = math.max(1, cvMedWave:GetInt()),
			duration = math.max(5, cvMedDuration:GetInt()),
			bosses = math.max(0, cvMedBosses:GetInt()),
		}
	elseif t == "high" then
		return {
			name = "high",
			survivors = math.max(0, cvHighSurvivors:GetInt()),
			zombies = math.max(1, cvHighZombies:GetInt()),
			wave = math.max(1, cvHighWave:GetInt()),
			duration = math.max(5, cvHighDuration:GetInt()),
			bosses = math.max(0, cvHighBosses:GetInt()),
		}
	end
	return nil
end

local function emit(ply, msg)
	print("[D3bot Scenario] " .. tostring(msg))
	if IsValid(ply) then
		ply:PrintMessage(HUD_PRINTTALK, "[D3bot Scenario] " .. tostring(msg))
	end
end

local function isAuthorized(ply)
	if not IsValid(ply) then return true end
	return ply:IsSuperAdmin()
end

-- ============================================================================
-- Percentile & Summary Statistics
-- ============================================================================
local function computeFrameStats(samplesMs)
	local count = #samplesMs
	if count == 0 then
		return {
			count = 0,
			avgMs = 0,
			minMs = 0,
			p50Ms = 0,
			p95Ms = 0,
			p99Ms = 0,
			maxMs = 0,
			ticksOver15Ms = 0,
			ticksOver33Ms = 0,
		}
	end
	local sorted = {}
	local sum = 0
	local over15, over33 = 0, 0
	for i = 1, count do
		local v = samplesMs[i]
		sorted[i] = v
		sum = sum + v
		if v > 15.0 then over15 = over15 + 1 end
		if v > 33.3 then over33 = over33 + 1 end
	end
	table.sort(sorted)
	local function percentile(p)
		local idx = math.Clamp(math.ceil(count * p), 1, count)
		return sorted[idx]
	end
	return {
		count = count,
		avgMs = sum / count,
		minMs = sorted[1],
		p50Ms = percentile(0.50),
		p95Ms = percentile(0.95),
		p99Ms = percentile(0.99),
		maxMs = sorted[count],
		ticksOver15Ms = over15,
		ticksOver33Ms = over33,
	}
end

-- ============================================================================
-- Saved Barricade Integration (data/zs_nailplacer/maps/<map>.json)
-- ============================================================================
local function getNailPlacerPath(mapName)
	return NAILPLACER_DIR .. "/" .. (mapName or game.GetMap()) .. ".json"
end

local function makeBodyGroupString(ent)
	if not IsValid(ent) or not ent.GetNumBodyGroups then return "" end
	local parts = {}
	for i = 0, ent:GetNumBodyGroups() - 1 do
		parts[#parts + 1] = tostring(ent:GetBodygroup(i))
	end
	return table.concat(parts, "")
end

--- Saves current map barricade to data/zs_nailplacer/maps/<map>.json (compatible with sv_nailsave.lua).
function Scenario.SaveCurrentBarricade(ply)
	file.CreateDir(NAILPLACER_DIR)
	local datapath = getNailPlacerPath()
	local data = { enthash = {}, nails = {} }
	local enthash = data.enthash
	local nails = data.nails

	local function isValidEnt(ent)
		if not ent or ent == NULL then return false end
		if ent:IsWorld() then return true end
		return IsValid(ent)
	end

	local function addEntity(ent)
		local id = tostring(ent:EntIndex())
		local kv = ent.GetKeyValues and ent:GetKeyValues() or {}
		local hammerid = tonumber(kv["hammerid"]) or 0
		if not enthash[id] then
			local col = ent:GetColor() or Color(255, 255, 255, 255)
			enthash[id] = {
				pos = ent:GetPos(),
				ang = ent:GetAngles(),
				skin = ent:GetSkin() or 0,
				bodygroups = makeBodyGroupString(ent),
				model = ent:GetModel() or "",
				scale = ent:GetModelScale() or 1,
				color = { r = col.r, g = col.g, b = col.b, a = col.a },
				level = ent.NailPlacerLevel or 1,
				isworld = ent:IsWorld(),
				ismapentity = hammerid > 0,
				hammerid = hammerid,
				isnew = hammerid <= 0,
			}
		end
		return id
	end

	local count = 0
	for _, nail in ipairs(ents.FindByClass("prop_nail")) do
		if IsValid(nail) and (not nail.MapCreationID or nail:MapCreationID() <= -1) then
			local baseEnt = nail.GetBaseEntity and nail:GetBaseEntity() or nil
			local attachEnt = nail.GetAttachEntity and nail:GetAttachEntity() or nil
			if isValidEnt(baseEnt) and isValidEnt(attachEnt) then
				table.insert(nails, {
					base = addEntity(baseEnt),
					attach = addEntity(attachEnt),
					physbone1 = (nail.GetParentPhysNum and nail:GetParentPhysNum()) or 0,
					physbone2 = 0,
					ownerid64 = (nail.GetOwnerUID and nail:GetOwnerUID()) or "",
					ownername = (nail.GetDTString and nail:GetDTString(0)) or "Benchmark",
					pos = nail:GetPos(),
					ang = nail:GetAngles(),
				})
				count = count + 1
			end
		end
	end

	file.Write(datapath, util.TableToJSON(data, true))
	emit(ply, string.format("Saved %d nails to data/%s", count, datapath))
	return count, datapath
end

--- Rebuilds the saved barricade from data/zs_nailplacer/maps/<map>.json so each tier starts with an identical intact cade.
function Scenario.LoadSavedBarricade(ply)
	local datapath = getNailPlacerPath()
	if not file.Exists(datapath, "DATA") then
		emit(ply, "Warning: No saved barricade found at data/" .. datapath .. " (build one with weapon_zs_nailplacer + zs_savenails or d3bot_scenario_save_cade).")
		return 0, nil
	end

	-- Remove existing non-map nails and previous benchmark-spawned barricade props so each tier gets a clean reset.
	for _, nail in ipairs(ents.FindByClass("prop_nail")) do
		if IsValid(nail) and (not nail.MapCreationID or nail:MapCreationID() <= -1) then
			nail:Remove()
		end
	end
	for _, prop in ipairs(ents.FindByClass("prop_physics*")) do
		if IsValid(prop) and prop.D3bot_ScenarioBarricadeProp then
			prop:Remove()
		end
	end

	local raw = file.Read(datapath, "DATA") or ""
	local data = util.JSONToTable(raw)
	if not (data and type(data.enthash) == "table" and type(data.nails) == "table") then
		emit(ply, "Warning: Malformed barricade JSON in data/" .. datapath)
		return 0, nil
	end

	local function isValidEnt(ent)
		if not ent or ent == NULL then return false end
		if ent:IsWorld() then return true end
		return IsValid(ent)
	end

	local hammeridhash = {}
	for _, ent in ipairs(ents.GetAll()) do
		if IsValid(ent) and ent.GetKeyValues then
			local kv = ent:GetKeyValues()
			local hid = kv and kv["hammerid"]
			if hid then
				hammeridhash[hid] = ent
			end
		end
	end

	local entityMap = {}
	local anchorPos = nil

	for key, info in pairs(data.enthash) do
		local ent = nil
		if info.isworld then
			ent = game.GetWorld()
		elseif info.ismapentity then
			local orig = hammeridhash[info.hammerid]
			if isValidEnt(orig) then
				ent = orig
			end
		else
			local prop = ents.Create("prop_physics")
			if isValidEnt(prop) then
				prop:SetModel(info.model or "models/error.mdl")
				prop:SetMaxHealth(1000)
				prop:SetHealth(1000)
				prop.NoNails = false
				prop.NoVolumeCarryCheck = true
				prop.D3bot_ScenarioBarricadeProp = true
				prop:Spawn()
				prop.ExpertProtection = nil
				prop:Activate()
				ent = prop
			end
		end

		if isValidEnt(ent) then
			entityMap[tostring(key)] = ent
			if not ent:IsWorld() then
				if info.pos then
					ent:SetPos(info.pos)
					if not anchorPos then anchorPos = info.pos end
				end
				if info.ang then ent:SetAngles(info.ang) end
				if info.skin then ent:SetSkin(info.skin) end
				if info.bodygroups and ent.SetBodyGroups then ent:SetBodyGroups(info.bodygroups) end
				if info.scale and info.scale ~= 1 and ent.SetModelScale then ent:SetModelScale(info.scale, 0) end
				local phys = ent:GetPhysicsObject()
				if IsValid(phys) then
					phys:Wake()
				end
			end
		end
	end

	local count = 0
	for _, nailInfo in ipairs(data.nails) do
		local baseEnt = entityMap[tostring(nailInfo.base)]
		local attachEnt = entityMap[tostring(nailInfo.attach)]
		if isValidEnt(baseEnt) and isValidEnt(attachEnt) then
			local nail = ents.Create("prop_nail")
			if IsValid(nail) then
				nail:SetPos(nailInfo.pos or baseEnt:GetPos())
				nail:SetAngles(nailInfo.ang or angle_zero)
				if nailInfo.ownername and nailInfo.ownername ~= "" and nail.SetDeployer then
					nail:SetDeployer(nailInfo.ownername)
				end
				nail:Spawn()
				if nail.AttachTo then
					nail:AttachTo(baseEnt, attachEnt, nailInfo.physbone1 or 0, nailInfo.physbone2 or 0)
				end
				if not anchorPos and nailInfo.pos then
					anchorPos = nailInfo.pos
				end
				count = count + 1
			end
		end
	end

	if D3bot.WorldCache and D3bot.WorldCache.Invalidate then
		D3bot.WorldCache.Invalidate()
	end
	if D3bot.FlowField and D3bot.FlowField.Invalidate then
		D3bot.FlowField.Invalidate()
	end

	emit(ply, string.format("Loaded %d nails from data/%s", count, datapath))
	return count, anchorPos
end

-- ============================================================================
-- Bot Spawning & Loadout Helpers for Scenario Harness
-- ============================================================================
local function giveSurvivorScenarioLoadout(bot, wave)
	if not IsValid(bot) or bot:Team() ~= TEAM_HUMAN then return end
	bot:StripWeapons()
	bot:StripAmmo()
	bot:Give("weapon_zs_fists")
	bot:Give("weapon_zs_peashooter")
	bot:Give("weapon_zs_battleaxe")
	if wave >= 3 then
		bot:Give("weapon_zs_smg")
		bot:Give("weapon_zs_swissarmyknife")
	end
	if wave >= 5 then
		bot:Give("weapon_zs_akbar")
	end
	bot:GiveAmmo(400, "pistol")
	bot:GiveAmmo(600, "smg1")
	bot:GiveAmmo(600, "ar2")
end

local function positionSurvivorNearBarricade(bot, anchorPos)
	if not IsValid(bot) or not anchorPos then return end
	-- Find a nearest navmesh node or safe offset near the barricade anchor.
	local targetPos = nil
	if D3bot.NavGraph and D3bot.NavGraph.GetNearestNode then
		local node = D3bot.NavGraph.GetNearestNode(anchorPos)
		if node and D3bot.NavGraph.GetNodePos then
			targetPos = D3bot.NavGraph.GetNodePos(node)
		end
	elseif D3bot.GetLiveMapNavMesh then
		local node = D3bot.GetLiveMapNavMesh():GetNearestNodeOrNil(anchorPos)
		if node then targetPos = node.Pos end
	end
	if targetPos then
		local jitter = Vector(math.random(-48, 48), math.random(-48, 48), 8)
		bot:SetPos(targetPos + jitter)
	end
end

local function spawnBossOnBot(bot)
	if not IsValid(bot) or not GAMEMODE then return false end
	if GAMEMODE.SpawnBossZombie then
		local ok = pcall(GAMEMODE.SpawnBossZombie, GAMEMODE, bot, true)
		if ok then return true end
	end
	if GAMEMODE.ZombieClasses then
		local bossIndices = {}
		for idx, cls in ipairs(GAMEMODE.ZombieClasses) do
			if type(cls) == "table" and cls.Boss and not cls.Disabled then
				bossIndices[#bossIndices + 1] = cls.Index or idx
			end
		end
		if #bossIndices > 0 then
			local chosen = bossIndices[math.random(#bossIndices)]
			bot.DeathClass = chosen
			if bot.SetZombieClass then bot:SetZombieClass(chosen) end
			bot:UnSpectateAndSpawn()
			return true
		end
	end
	return false
end

local function clearBotPreviouslyDied(bot)
	if GAMEMODE and GAMEMODE.PreviouslyDied then
		if bot.UniqueID then
			GAMEMODE.PreviouslyDied[bot:UniqueID()] = nil
		end
		if bot.SteamID64 and bot:SteamID64() then
			GAMEMODE.PreviouslyDied[bot:SteamID64()] = nil
		end
	end
end

local function computeScenarioTargetCounts(state)
	local desiredSurvivors = state.tier.survivors
	local desiredZombies = state.tier.zombies
	local maxAllowed = math.max(1, game.MaxPlayers() - 2)
	if desiredSurvivors + desiredZombies > maxAllowed then
		local scale = maxAllowed / (desiredSurvivors + desiredZombies)
		desiredSurvivors = math.max(1, math.floor(desiredSurvivors * scale))
		desiredZombies = math.max(1, maxAllowed - desiredSurvivors)
	end
	return desiredSurvivors, desiredZombies, maxAllowed
end

---Spawn a single zombie bot for the active scenario tier (paced at `zombieIntervalSec` = 0.3s).
---@param state table
---@return boolean spawned
---@return boolean reachedTarget
local function spawnOneScenarioZombie(state)
	if not state or not state.active or not state.zombieSpawnStarted then
		return false, false
	end
	local _, desiredZombies, maxAllowed = computeScenarioTargetCounts(state)
	local bots = player.GetBots()
	local zombies = 0
	for _, bot in ipairs(bots) do
		if IsValid(bot) and bot:Team() == TEAM_UNDEAD then
			zombies = zombies + 1
		end
	end
	if zombies >= desiredZombies then
		return false, true
	end
	if player.GetCount() >= maxAllowed then
		return false, true
	end

	local now = CurTime()
	if now < (state.nextZombieSpawnAt or 0) then
		return false, false
	end

	local username = (D3bot.GetUsername and D3bot.GetUsername()) or ("ScenarioBot_" .. math.random(1000, 9999))
	if D3bot.SetNextSpawnTeam then D3bot.SetNextSpawnTeam(TEAM_UNDEAD) end
	local bot = player.CreateNextBot(username)
	if D3bot.SetNextSpawnTeam then D3bot.SetNextSpawnTeam(nil) end
	if IsValid(bot) then
		state.spawnedBots[bot] = true
		bot.D3bot_Protected = true
		bot.D3bot_SpawnTeam = nil
		if bot:Team() ~= TEAM_UNDEAD then
			bot:ChangeTeam(TEAM_UNDEAD)
		end
		bot:UnSpectateAndSpawn()
		if bot.D3bot_InitializeOrReset then
			bot:D3bot_InitializeOrReset()
		end
		zombies = zombies + 1
		state.nextZombieSpawnAt = now + (state.zombieIntervalSec or 0.3)
		return true, (zombies >= desiredZombies)
	end
	return false, false
end

---Ensure the staggered zombie ramp timer is running when zombies have been released.
---@param state table
local function ensureZombieRampTimer(state)
	if not state or timer.Exists(TIMER_ZOMBIE_RAMP) then return end
	timer.Create(TIMER_ZOMBIE_RAMP, state.zombieIntervalSec or 0.3, 0, function()
		if not activeState or not activeState.active or not activeState.zombieSpawnStarted then
			timer.Remove(TIMER_ZOMBIE_RAMP)
			return
		end
		local _, done = spawnOneScenarioZombie(activeState)
		if done then
			timer.Remove(TIMER_ZOMBIE_RAMP)
		end
	end)
end

local function balanceScenarioBots(state)
	if not state or not state.active then return end
	local desiredSurvivors, fullDesiredZombies, maxAllowed = computeScenarioTargetCounts(state)
	local zombiesReleased = state.zombieSpawnStarted == true
	local desiredZombies = zombiesReleased and fullDesiredZombies or 0

	D3bot.ScenarioOverrideCounts = {
		survivors = desiredSurvivors,
		zombies = desiredZombies,
	}

	local bots = player.GetBots()
	local survivors, zombies = {}, {}
	for _, bot in ipairs(bots) do
		if IsValid(bot) then
			if bot:Team() == TEAM_HUMAN then
				survivors[#survivors + 1] = bot
			elseif bot:Team() == TEAM_UNDEAD then
				zombies[#zombies + 1] = bot
			end
		end
	end

	-- 1. Always populate ALL desired survivor bots FIRST (during warmup humans spawn immediately
	--    and get 10-15s to advance to barricades before any zombie joins).
	if #survivors < desiredSurvivors then
		-- Reuse existing zombie bots first if transitioning between tiers
		for i = #zombies, 1, -1 do
			if #survivors >= desiredSurvivors then break end
			local bot = zombies[i]
			if IsValid(bot) then
				bot.D3bot_Protected = true
				bot.D3bot_SpawnTeam = nil
				clearBotPreviouslyDied(bot)
				bot:ChangeTeam(TEAM_HUMAN)
				bot:UnSpectateAndSpawn()
				giveSurvivorScenarioLoadout(bot, state.tier.wave)
				positionSurvivorNearBarricade(bot, state.barricadeAnchor)
				if bot.D3bot_InitializeOrReset then bot:D3bot_InitializeOrReset() end
				table.remove(zombies, i)
				survivors[#survivors + 1] = bot
			end
		end
		while #survivors < desiredSurvivors and player.GetCount() < maxAllowed do
			local username = (D3bot.GetUsername and D3bot.GetUsername()) or ("ScenarioBot_" .. math.random(1000, 9999))
			if D3bot.SetNextSpawnTeam then D3bot.SetNextSpawnTeam(TEAM_HUMAN) end
			local bot = player.CreateNextBot(username)
			if D3bot.SetNextSpawnTeam then D3bot.SetNextSpawnTeam(nil) end
			if not IsValid(bot) then break end
			state.spawnedBots[bot] = true
			bot.D3bot_Protected = true
			bot.D3bot_SpawnTeam = nil
			clearBotPreviouslyDied(bot)
			if bot:Team() ~= TEAM_HUMAN then
				bot:ChangeTeam(TEAM_HUMAN)
			end
			bot:UnSpectateAndSpawn()
			giveSurvivorScenarioLoadout(bot, state.tier.wave)
			positionSurvivorNearBarricade(bot, state.barricadeAnchor)
			if bot.D3bot_InitializeOrReset then
				bot:D3bot_InitializeOrReset()
			end
			survivors[#survivors + 1] = bot
		end
	elseif #survivors > desiredSurvivors then
		for i = #survivors, 1, -1 do
			if #survivors <= desiredSurvivors then break end
			local bot = survivors[i]
			if IsValid(bot) then
				if zombiesReleased and #zombies < desiredZombies then
					bot.D3bot_Protected = true
					bot.D3bot_SpawnTeam = nil
					bot:ChangeTeam(TEAM_UNDEAD)
					bot:UnSpectateAndSpawn()
					if bot.D3bot_InitializeOrReset then bot:D3bot_InitializeOrReset() end
					table.remove(survivors, i)
					zombies[#zombies + 1] = bot
				elseif state.spawnedBots[bot] then
					table.remove(survivors, i)
					state.spawnedBots[bot] = nil
					bot:Kick("Scenario tier rebalance")
				end
			end
		end
	end

	-- 2. During warmup (before zombie release), remove leftover zombie bots from prior tiers
	--    so humans truly get the full prep window before zombies trickle in at 0.3s intervals.
	if not zombiesReleased then
		for i = #zombies, 1, -1 do
			local bot = zombies[i]
			if IsValid(bot) and state.spawnedBots[bot] then
				table.remove(zombies, i)
				state.spawnedBots[bot] = nil
				bot:Kick("Scenario warmup reset")
			end
		end
	elseif #zombies < desiredZombies then
		-- After release, ensure the 0.3s staggered zombie ramp timer is active to top up cleanly
		ensureZombieRampTimer(state)
	end

	-- Keep survivor bots alive/respawned to sustain the target load tier while recording their deaths.
	for _, bot in ipairs(survivors) do
		if IsValid(bot) and bot:Team() == TEAM_HUMAN and not bot:Alive()
			and not (ZSDowned and ZSDowned.IsDowned and ZSDowned.IsDowned(bot)) then
			clearBotPreviouslyDied(bot)
			bot.D3bot_SpawnTeam = nil
			bot:ChangeTeam(TEAM_HUMAN)
			bot:UnSpectateAndSpawn()
			giveSurvivorScenarioLoadout(bot, state.tier.wave)
			positionSurvivorNearBarricade(bot, state.barricadeAnchor)
		end
	end

	-- Spawn target number of bosses once zombie bots have started joining.
	if zombiesReleased and state.bossesSpawned < state.tier.bosses and #zombies > 0 then
		for _, bot in ipairs(zombies) do
			if state.bossesSpawned >= state.tier.bosses then break end
			local cls = bot.GetZombieClassTable and bot:GetZombieClassTable()
			if not (cls and cls.Boss) then
				if spawnBossOnBot(bot) then
					state.bossesSpawned = state.bossesSpawned + 1
					state.events.bossSpawns = state.events.bossSpawns + 1
				end
			end
		end
	end
end

-- ============================================================================
-- Report Generation (JSON + Markdown)
-- ============================================================================
local function formatMarkdownReport(report)
	local f = report.frameStats
	local m = report.memory
	local e = report.events
	local lines = {
		"# DEbot Scenario Benchmark Report",
		"",
		string.format("- **Map**: `%s`", report.map),
		string.format("- **Tier**: `%s` (%d Survivor Bots vs %d Zombie Bots, Wave %d, +%d Bosses)",
			report.tier, report.config.survivors, report.config.zombies, report.config.wave, report.config.bosses),
		string.format("- **Seed**: `%d`", report.seed),
		string.format("- **Duration**: `%.2f s` (target `%d s`)", report.elapsedSec, report.config.duration),
		string.format("- **Timestamp**: `%s`", report.timestamp),
		string.format("- **NavMesh Mode**: `%s` (`%d` nodes)", report.navmeshType, report.navmeshNodes),
		string.format("- **Barricade Nails Loaded**: `%d`", report.barricadeNailsLoaded),
		"",
		"## Frame Time Metrics (Server TickSysTime Delta)",
		"",
		"| Metric | Value |",
		"| :--- | ---: |",
		string.format("| **Sampled Ticks** | %d |", f.count),
		string.format("| **Avg Frame Time** | %.3f ms |", f.avgMs),
		string.format("| **Min Frame Time** | %.3f ms |", f.minMs),
		string.format("| **P50 (Median)** | %.3f ms |", f.p50Ms),
		string.format("| **P95 Frame Time** | %.3f ms |", f.p95Ms),
		string.format("| **P99 Frame Time** | %.3f ms |", f.p99Ms),
		string.format("| **Max Frame Time** | %.3f ms |", f.maxMs),
		string.format("| **Ticks > 15.0 ms** | %d |", f.ticksOver15Ms),
		string.format("| **Ticks > 33.3 ms** | %d |", f.ticksOver33Ms),
		"",
		"## Lua GC Memory",
		"",
		"| Metric | Value |",
		"| :--- | ---: |",
		string.format("| **Start Memory** | %.1f KB |", m.startKb),
		string.format("| **Peak Memory** | %.1f KB |", m.peakKb),
		string.format("| **End Memory** | %.1f KB |", m.endKb),
		string.format("| **Net Delta** | %+.1f KB |", m.deltaKb),
		"",
		"## AI Combat & Barricade Telemetry",
		"",
		"| Event | Count / Value |",
		"| :--- | ---: |",
		string.format("| **Barricade Damage Dealt** | %.1f |", e.barricadeDamage),
		string.format("| **Nails Destroyed** | %d |", e.nailsDestroyed),
		string.format("| **Barricade Props Broken** | %d |", e.propsBroken),
		string.format("| **Survivor Bot Downed Events** | %d |", e.humanDowned),
		string.format("| **Survivor Bot Rescues** | %d |", e.humanRescues),
		string.format("| **Survivor Bot Deaths** | %d |", e.humanDeaths),
		string.format("| **Zombie Bot Deaths** | %d |", e.zombieDeaths),
		string.format("| **Flesh Creeper Nests Built** | %d |", e.nestsBuilt),
		string.format("| **Flesh Creeper Nests Destroyed** | %d |", e.nestsDestroyed),
		string.format("| **Boss Spawns** | %d |", e.bossSpawns),
		"",
	}
	local out = table.concat(lines, "\n")
	if report.profiler and D3bot.MiniProfiler and D3bot.MiniProfiler.FormatMarkdown then
		out = out .. "\n" .. D3bot.MiniProfiler.FormatMarkdown(report.profiler, "##")
	end
	return out
end

local function saveScenarioReport(report, ply)
	file.CreateDir("d3bot")
	file.CreateDir("d3bot/benchmarks")
	file.CreateDir(BENCH_DIR)

	local baseName = string.format("%s_%s_%s", report.map, report.tier, report.fileTimestamp)
	local jsonPath = BENCH_DIR .. "/" .. baseName .. ".json"
	-- GMod file.Write blocks .md extension; use .md.txt so it writes reliably and opens as Markdown/text.
	local mdPath = BENCH_DIR .. "/" .. baseName .. ".md.txt"

	local jsonStr = util.TableToJSON(report, true)
	local mdStr = formatMarkdownReport(report)

	file.Write(jsonPath, jsonStr)
	file.Write(mdPath, mdStr)

	emit(ply, string.format("Finished tier '%s': avg=%.3fms p50=%.3fms p95=%.3fms p99=%.3fms max=%.3fms | GC=%+.1fKB | cadeDmg=%.0f humDeaths=%d zomDeaths=%d",
		report.tier,
		report.frameStats.avgMs,
		report.frameStats.p50Ms,
		report.frameStats.p95Ms,
		report.frameStats.p99Ms,
		report.frameStats.maxMs,
		report.memory.deltaKb,
		report.events.barricadeDamage,
		report.events.humanDeaths,
		report.events.zombieDeaths))
	if report.profiler and D3bot.MiniProfiler and D3bot.MiniProfiler.PrintSummary then
		D3bot.MiniProfiler.PrintSummary(report.profiler, ply)
	end
	emit(ply, "Saved JSON report: data/" .. jsonPath)
	emit(ply, "Saved Markdown summary: data/" .. mdPath)
	return jsonPath, mdPath
end

-- ============================================================================
-- Active Scenario Runner Lifecycle
-- ============================================================================
local activeState = nil

local function removeScenarioHooks()
	hook.Remove("Think", HOOK_PREFIX .. "Think")
	hook.Remove("EntityTakeDamage", HOOK_PREFIX .. "EntityTakeDamage")
	hook.Remove("OnNailDamaged", HOOK_PREFIX .. "OnNailDamaged")
	hook.Remove("OnNailDestroyed", HOOK_PREFIX .. "OnNailDestroyed")
	hook.Remove("OnNailRemoved", HOOK_PREFIX .. "OnNailRemoved")
	hook.Remove("PropBroken", HOOK_PREFIX .. "PropBroken")
	hook.Remove("PlayerDeath", HOOK_PREFIX .. "PlayerDeath")
	hook.Remove("OnEntityCreated", HOOK_PREFIX .. "OnEntityCreated")
	hook.Remove("NestDestroyed", HOOK_PREFIX .. "NestDestroyed")
	timer.Remove(TIMER_FINISH)
	timer.Remove(TIMER_PROFILE_FINISH)
	timer.Remove(TIMER_MAINTAIN)
	timer.Remove(TIMER_WARMUP)
	timer.Remove(TIMER_ZOMBIE_RAMP)
end

local function restoreSnapshot(snapshot, kickSpawnedBots, spawnedBots)
	D3bot.ScenarioOverrideCounts = nil
	if kickSpawnedBots and type(spawnedBots) == "table" then
		for bot in pairs(spawnedBots) do
			if IsValid(bot) and bot:IsBot() then
				bot:Kick("Scenario benchmark complete")
			end
		end
	end
	if not snapshot then return end
	D3bot.SurvivorsEnabled = snapshot.survivorsEnabled
	D3bot.IsEnabledCached = snapshot.isEnabledCached
	D3bot.ZombiesCountAddition = snapshot.zombiesCountAddition
	D3bot.SurvivorCountAddition = snapshot.survivorCountAddition
	if GAMEMODE then
		if GAMEMODE.SetWave and snapshot.wave then
			pcall(GAMEMODE.SetWave, GAMEMODE, snapshot.wave)
		end
		if GAMEMODE.SetWaveEnd and snapshot.waveEnd then
			pcall(GAMEMODE.SetWaveEnd, GAMEMODE, snapshot.waveEnd)
		end
	end
end

local startNextQueuedTier -- forward declaration

local function finishActiveTier(aborted, ply)
	if not activeState then return end
	local state = activeState
	activeState = nil
	removeScenarioHooks()

	if state.profilerOwned and D3bot.MiniProfiler and D3bot.MiniProfiler.IsRunning and D3bot.MiniProfiler.IsRunning() then
		state.profilerReport = state.profilerReport or D3bot.MiniProfiler.Stop()
	end

	if aborted then
		timer.Remove(TIMER_NEXT_TIER)
		restoreSnapshot(state.snapshot, true, state.spawnedBots)
		emit(ply or state.caller, "Scenario benchmark aborted and previous configuration restored.")
		return
	end

	local endMemKb = state.benchEndMemKb
	if not endMemKb then
		collectgarbage("collect")
		endMemKb = collectgarbage("count")
	end
	local frameStats = state.benchFrameStats or computeFrameStats(state.frameSamplesMs)
	local elapsedSec = state.benchElapsedSec or (SysTime() - state.startSysTime)
	local navmeshType = D3bot.UsingSourceNav and "SourceNav" or "D3botNav"
	local navmeshNodes = (D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh() and table.Count(D3bot.GetLiveMapNavMesh().NodeById)) or 0

	local report = {
		map = game.GetMap(),
		tier = state.tier.name,
		seed = state.seed,
		timestamp = os.date("%Y-%m-%d %H:%M:%S"),
		fileTimestamp = os.date("%Y%m%d_%H%M%S"),
		elapsedSec = elapsedSec,
		navmeshType = navmeshType,
		navmeshNodes = navmeshNodes,
		barricadeNailsLoaded = state.barricadeNailsLoaded,
		config = state.tier,
		frameStats = frameStats,
		memory = {
			startKb = state.startMemKb,
			peakKb = math.max(state.peakMemKb, endMemKb),
			endKb = endMemKb,
			deltaKb = endMemKb - state.startMemKb,
		},
		events = state.events,
		subsystems = state.benchSubsystems or {
			flowField = (D3bot.FlowField and D3bot.FlowField.GetStats and D3bot.FlowField.GetStats()) or nil,
			scheduler = (D3bot.Scheduler and D3bot.Scheduler.GetStats and D3bot.Scheduler.GetStats()) or nil,
		},
		profiler = state.profilerReport,
	}

	saveScenarioReport(report, ply or state.caller)

	-- Check if more tiers are queued (e.g., d3bot_scenario_run all).
	if state.queue and #state.queue > 0 then
		local nextTier = table.remove(state.queue, 1)
		emit(ply or state.caller, "Queueing next tier '" .. nextTier.name .. "' in 2 seconds...")
		timer.Create(TIMER_NEXT_TIER, 2, 1, function()
			startNextQueuedTier(nextTier, state.queue, state.seed, state.profileSec, state.snapshot, state.spawnedBots, state.caller)
		end)
	else
		restoreSnapshot(state.snapshot, true, state.spawnedBots)
		emit(ply or state.caller, "All scenario benchmark tiers complete; server config restored.")
	end
end

local function beginPhase2Profiling(caller)
	local st = activeState
	if not st then return end

	-- Snapshot Phase 1 pure-JIT metrics before enabling debug.sethook so frame stats & FlowField stats stay unpolluted.
	collectgarbage("collect")
	st.benchEndMemKb = collectgarbage("count")
	st.benchFrameStats = computeFrameStats(st.frameSamplesMs)
	st.benchElapsedSec = SysTime() - st.startSysTime
	st.benchSubsystems = {
		flowField = (D3bot.FlowField and D3bot.FlowField.GetStats and D3bot.FlowField.GetStats()) or nil,
		scheduler = (D3bot.Scheduler and D3bot.Scheduler.GetStats and D3bot.Scheduler.GetStats()) or nil,
	}

	local profSec = st.profileSec or 0
	if profSec <= 0 or not (D3bot.MiniProfiler and D3bot.MiniProfiler.Start) then
		finishActiveTier(false, caller)
		return
	end

	st.phase = "profiling"
	st.profileStartSysTime = SysTime()
	st.profileDeadlineSysTime = st.profileStartSysTime + profSec
	local ok, err = D3bot.MiniProfiler.Start("scenario_" .. st.tier.name)
	if not ok then
		emit(caller, "Skipping Phase 2 Mini Profiler: " .. tostring(err))
		finishActiveTier(false, caller)
		return
	end

	st.profilerOwned = true
	emit(caller, string.format("Phase 1 frame-time bench done (avg=%.3fms p95=%.3fms p99=%.3fms). Starting Phase 2 Mini Profiler window (%ds wall time)...",
		st.benchFrameStats.avgMs, st.benchFrameStats.p95Ms, st.benchFrameStats.p99Ms, profSec))

	timer.Create(TIMER_PROFILE_FINISH, profSec, 1, function()
		if not activeState or activeState.phase ~= "profiling" then return end
		if D3bot.MiniProfiler and D3bot.MiniProfiler.IsRunning and D3bot.MiniProfiler.IsRunning() then
			activeState.profilerReport = D3bot.MiniProfiler.Stop()
		end
		finishActiveTier(false, caller)
	end)
end

startNextQueuedTier = function(tierCfg, remainingQueue, seed, profileSec, snapshot, spawnedBots, caller)
	removeScenarioHooks()
	math.randomseed(seed)

	local zombieDelaySec = math.Clamp(cvZombieDelay and cvZombieDelay:GetFloat() or 12, 0, 60)
	local zombieIntervalSec = math.Clamp(cvZombieInterval and cvZombieInterval:GetFloat() or 0.3, 0.05, 5.0)

	D3bot.IsEnabledCached = true
	D3bot.SurvivorsEnabled = true
	D3bot.ScenarioOverrideCounts = {
		survivors = tierCfg.survivors,
		zombies = (zombieDelaySec > 0) and 0 or tierCfg.zombies,
	}

	if GAMEMODE then
		if GAMEMODE.SetWave then pcall(GAMEMODE.SetWave, GAMEMODE, tierCfg.wave) end
		if GAMEMODE.SetWaveActive then pcall(GAMEMODE.SetWaveActive, GAMEMODE, true) end
		if GAMEMODE.SetWaveEnd then pcall(GAMEMODE.SetWaveEnd, GAMEMODE, CurTime() + zombieDelaySec + tierCfg.duration + (profileSec or 0) + 120) end
	end

	local nailsLoaded, anchorPos = Scenario.LoadSavedBarricade(caller)

	collectgarbage("collect")
	local startMemKb = collectgarbage("count")
	local nowSys = SysTime()
	local nowCur = CurTime()

	activeState = {
		active = true,
		phase = (zombieDelaySec > 0) and "warmup" or "benchmark",
		tier = tierCfg,
		queue = remainingQueue,
		seed = seed,
		profileSec = profileSec or 0,
		profilerOwned = false,
		profilerReport = nil,
		snapshot = snapshot,
		spawnedBots = spawnedBots or {},
		caller = caller,
		barricadeNailsLoaded = nailsLoaded,
		barricadeAnchor = anchorPos,
		zombieDelaySec = zombieDelaySec,
		zombieIntervalSec = zombieIntervalSec,
		zombieReleaseAt = nowCur + zombieDelaySec,
		zombieSpawnStarted = (zombieDelaySec <= 0),
		nextZombieSpawnAt = nowCur + zombieDelaySec,
		startSysTime = nowSys,
		lastTickSysTime = nowSys,
		startMemKb = startMemKb,
		peakMemKb = startMemKb,
		frameSamplesMs = {},
		downedByPl = {},
		bossesSpawned = 0,
		events = {
			barricadeDamage = 0,
			nailsDestroyed = 0,
			propsBroken = 0,
			humanDeaths = 0,
			humanDowned = 0,
			humanRescues = 0,
			zombieDeaths = 0,
			nestsBuilt = 0,
			nestsDestroyed = 0,
			bossSpawns = 0,
		},
	}

	emit(caller, string.format("Starting scenario tier '%s' | survivors=%d zombies=%d wave=%d bosses=%d warmup=%.1fs zomInterval=%.2fs duration=%ds profileWindow=%ds seed=%d",
		tierCfg.name, tierCfg.survivors, tierCfg.zombies, tierCfg.wave, tierCfg.bosses, zombieDelaySec, zombieIntervalSec, tierCfg.duration, profileSec or 0, seed))

	-- Immediately spawn ALL human bots first so they position during the warmup window
	balanceScenarioBots(activeState)

	timer.Create(TIMER_MAINTAIN, 1.0, 0, function()
		if not activeState then return end
		balanceScenarioBots(activeState)
	end)

	hook.Add("Think", HOOK_PREFIX .. "Think", function()
		local st = activeState
		if not st then return end
		if st.phase == "profiling" then
			if st.profileDeadlineSysTime and SysTime() >= st.profileDeadlineSysTime then
				if D3bot.MiniProfiler and D3bot.MiniProfiler.IsRunning and D3bot.MiniProfiler.IsRunning() then
					st.profilerReport = D3bot.MiniProfiler.Stop()
				end
				finishActiveTier(false, st.caller)
			end
			return
		end
		if st.phase ~= "benchmark" then return end
		local t = SysTime()
		local dtMs = (t - st.lastTickSysTime) * 1000
		st.lastTickSysTime = t
		if dtMs > 0 and dtMs < 5000 then
			st.frameSamplesMs[#st.frameSamplesMs + 1] = dtMs
		end
		if (#st.frameSamplesMs % 33) == 0 then
			local curKb = collectgarbage("count")
			if curKb > st.peakMemKb then st.peakMemKb = curKb end
			-- Track ZSDowned transitions (downed / rescued).
			if ZSDowned and ZSDowned.IsDowned then
				for _, pl in ipairs(player.GetAll()) do
					if IsValid(pl) and pl:Team() == TEAM_HUMAN then
						local isDown = not not ZSDowned.IsDowned(pl)
						local wasDown = st.downedByPl[pl]
						if isDown and not wasDown then
							st.downedByPl[pl] = true
							st.events.humanDowned = st.events.humanDowned + 1
						elseif not isDown and wasDown then
							st.downedByPl[pl] = nil
							if pl:Alive() then
								st.events.humanRescues = st.events.humanRescues + 1
							end
						end
					end
				end
			end
		end
	end)

	hook.Add("EntityTakeDamage", HOOK_PREFIX .. "EntityTakeDamage", function(ent, dmginfo)
		local st = activeState
		if not st or st.phase ~= "benchmark" or not IsValid(ent) or not dmginfo then return end
		local cls = ent:GetClass()
		local isNailed = (ent.IsNailed and ent:IsNailed()) or cls == "prop_nail" or ent.D3bot_ScenarioBarricadeProp
		if isNailed then
			local attacker = dmginfo:GetAttacker()
			if not IsValid(attacker) or not attacker:IsPlayer() or attacker:Team() == TEAM_UNDEAD then
				st.events.barricadeDamage = st.events.barricadeDamage + math.max(0, dmginfo:GetDamage())
			end
		end
	end)

	hook.Add("OnNailDestroyed", HOOK_PREFIX .. "OnNailDestroyed", function()
		if activeState and activeState.phase == "benchmark" then
			activeState.events.nailsDestroyed = activeState.events.nailsDestroyed + 1
		end
	end)

	hook.Add("PropBroken", HOOK_PREFIX .. "PropBroken", function()
		if activeState and activeState.phase == "benchmark" then
			activeState.events.propsBroken = activeState.events.propsBroken + 1
		end
	end)

	hook.Add("PlayerDeath", HOOK_PREFIX .. "PlayerDeath", function(victim)
		local st = activeState
		if not st or not IsValid(victim) then return end
		st.downedByPl[victim] = nil
		if st.phase ~= "benchmark" then return end
		if victim:Team() == TEAM_HUMAN or victim.D3bot_SpawnTeam == TEAM_HUMAN then
			st.events.humanDeaths = st.events.humanDeaths + 1
		elseif victim:Team() == TEAM_UNDEAD then
			st.events.zombieDeaths = st.events.zombieDeaths + 1
		end
	end)

	hook.Add("OnEntityCreated", HOOK_PREFIX .. "OnEntityCreated", function(ent)
		if activeState and activeState.phase == "benchmark" and IsValid(ent) and ent:GetClass() == "prop_creepernest" then
			activeState.events.nestsBuilt = activeState.events.nestsBuilt + 1
		end
	end)

	hook.Add("NestDestroyed", HOOK_PREFIX .. "NestDestroyed", function()
		if activeState and activeState.phase == "benchmark" then
			activeState.events.nestsDestroyed = activeState.events.nestsDestroyed + 1
		end
	end)

	local function beginZombieRelease()
		local st = activeState
		if not st or not st.active then return end
		st.zombieSpawnStarted = true
		st.phase = "benchmark"
		st.nextZombieSpawnAt = CurTime()
		collectgarbage("collect")
		st.startSysTime = SysTime()
		st.lastTickSysTime = st.startSysTime
		st.startMemKb = collectgarbage("count")
		st.peakMemKb = st.startMemKb
		st.frameSamplesMs = {}

		local desiredSurvivors, desiredZombies = computeScenarioTargetCounts(st)
		D3bot.ScenarioOverrideCounts = {
			survivors = desiredSurvivors,
			zombies = desiredZombies,
		}
		emit(caller, string.format("Warmup complete — releasing %d zombies at %.2fs intervals and starting %ds Phase 1 benchmark.",
			desiredZombies, st.zombieIntervalSec or 0.3, st.tier.duration))

		local _, done = spawnOneScenarioZombie(st)
		if not done then
			ensureZombieRampTimer(st)
		end

		timer.Create(TIMER_FINISH, st.tier.duration, 1, function()
			beginPhase2Profiling(caller)
		end)
	end

	if zombieDelaySec > 0 then
		emit(caller, string.format("Warmup phase: %d survivors spawned first; zombies will join in %.1fs at %.2fs intervals.",
			tierCfg.survivors, zombieDelaySec, zombieIntervalSec))
		timer.Create(TIMER_WARMUP, zombieDelaySec, 1, beginZombieRelease)
	else
		beginZombieRelease()
	end
end

function Scenario.Run(ply, tierArg, durationOverride, seedOverride, profileSecOverride)
	if activeState then
		emit(ply, "A scenario benchmark is already running. Use d3bot_scenario_stop first.")
		return
	end

	local tierKey = string.lower(tostring(tierArg or "low"))
	local queue = {}
	if tierKey == "all" then
		queue = { getTierConfig("low"), getTierConfig("medium"), getTierConfig("high") }
	else
		local cfg = getTierConfig(tierKey)
		if not cfg then
			emit(ply, "Usage: d3bot_scenario_run <low|medium|high|all> [durationSec] [seed] [profileSec]")
			return
		end
		queue = { cfg }
	end

	local durationNum = tonumber(durationOverride)
	if durationNum and durationNum > 0 then
		for _, cfg in ipairs(queue) do
			cfg.duration = math.max(5, math.floor(durationNum))
		end
	end
	local seed = tonumber(seedOverride) or 1337
	local profileSec = tonumber(profileSecOverride)
	if profileSec == nil then
		profileSec = cvProfileSec and cvProfileSec:GetInt() or 10
	end
	profileSec = math.Clamp(math.floor(profileSec), 0, 60)

	local snapshot = {
		survivorsEnabled = D3bot.SurvivorsEnabled,
		isEnabledCached = D3bot.IsEnabledCached,
		zombiesCountAddition = D3bot.ZombiesCountAddition,
		survivorCountAddition = D3bot.SurvivorCountAddition,
		wave = (GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 1,
		waveEnd = (GAMEMODE and GAMEMODE.GetWaveEnd and GAMEMODE:GetWaveEnd()) or nil,
	}

	local firstTier = table.remove(queue, 1)
	startNextQueuedTier(firstTier, queue, seed, profileSec, snapshot, {}, ply)
end

function Scenario.Stop(ply)
	if not activeState then
		timer.Remove(TIMER_NEXT_TIER)
		D3bot.ScenarioOverrideCounts = nil
		emit(ply, "No active scenario benchmark.")
		return
	end
	finishActiveTier(true, ply)
end

function Scenario.Status(ply)
	if not activeState then
		emit(ply, "Status: IDLE (no active scenario benchmark).")
		return
	end
	local st = activeState
	local elapsed = SysTime() - st.startSysTime
	local remaining = math.max(0, st.tier.duration - elapsed)
	local f = st.benchFrameStats or computeFrameStats(st.frameSamplesMs)
	local curKb = collectgarbage("count")
	local e = st.events
	if st.phase == "warmup" then
		local waitRem = math.max(0, (st.zombieReleaseAt or CurTime()) - CurTime())
		emit(ply, string.format("Status: WARMUP (humans positioning; zombies join in %.1fs at %.2fs intervals) | tier='%s' seed=%d",
			waitRem, st.zombieIntervalSec or 0.3, st.tier.name, st.seed))
	elseif st.phase == "profiling" then
		local profElapsed = SysTime() - (st.profileStartSysTime or SysTime())
		local profRem = math.max(0, (st.profileSec or 0) - profElapsed)
		emit(ply, string.format("Status: PROFILING (Phase 2) tier='%s' (%.1fs / %ds, %.1fs left) | seed=%d",
			st.tier.name, profElapsed, st.profileSec or 0, profRem, st.seed))
	else
		emit(ply, string.format("Status: RUNNING (Phase 1) tier='%s' (%.1fs / %ds, %.1fs left) | seed=%d",
			st.tier.name, elapsed, st.tier.duration, remaining, st.seed))
	end
	emit(ply, string.format("  Frame ms (n=%d): avg=%.3f p50=%.3f p95=%.3f p99=%.3f max=%.3f (>15ms=%d)",
		f.count, f.avgMs, f.p50Ms, f.p95Ms, f.p99Ms, f.maxMs, f.ticksOver15Ms))
	emit(ply, string.format("  Memory KB: start=%.1f current=%.1f peak=%.1f delta=%+.1f",
		st.startMemKb, curKb, math.max(st.peakMemKb, curKb), curKb - st.startMemKb))
	emit(ply, string.format("  AI Events: cadeDmg=%.1f nailsBroken=%d propsBroken=%d humDown=%d humRescue=%d humDeath=%d zomDeath=%d nests=%d bosses=%d",
		e.barricadeDamage, e.nailsDestroyed, e.propsBroken, e.humanDowned, e.humanRescues, e.humanDeaths, e.zombieDeaths, e.nestsBuilt, e.bossSpawns))
end

-- ============================================================================
-- Side-by-Side Regression Comparison (d3bot_scenario_compare <fileA> <fileB>)
-- ============================================================================
local function resolveScenarioFile(nameOrPath)
	local clean = tostring(nameOrPath or ""):gsub("^data/", "")
	if clean == "" then return nil end
	if not clean:find("%.json$") then
		clean = clean .. ".json"
	end
	if file.Exists(clean, "DATA") then return clean end
	local inDir = BENCH_DIR .. "/" .. clean
	if file.Exists(inDir, "DATA") then return inDir end
	return nil
end

local function formatDeltaPct(beforeVal, afterVal, lowerIsBetter)
	if not beforeVal or beforeVal == 0 then return "N/A", "PASS" end
	local pct = ((afterVal - beforeVal) / math.abs(beforeVal)) * 100
	local verdict = "PASS"
	if lowerIsBetter then
		if pct >= 15.0 then verdict = "REGRESSION"
		elseif pct <= -10.0 then verdict = "IMPROVED" end
	end
	return string.format("%+.1f%%", pct), verdict
end

function Scenario.Compare(ply, fileAArg, fileBArg)
	local pathA = resolveScenarioFile(fileAArg)
	local pathB = resolveScenarioFile(fileBArg)
	if not pathA or not pathB then
		emit(ply, "Usage: d3bot_scenario_compare <fileA> <fileB> (files in data/" .. BENCH_DIR .. "/)")
		if not pathA then emit(ply, "  Could not find fileA: " .. tostring(fileAArg)) end
		if not pathB then emit(ply, "  Could not find fileB: " .. tostring(fileBArg)) end
		return
	end

	local repA = util.JSONToTable(file.Read(pathA, "DATA") or "")
	local repB = util.JSONToTable(file.Read(pathB, "DATA") or "")
	if not (repA and repA.frameStats and repB and repB.frameStats) then
		emit(ply, "Error: One or both benchmark files do not contain valid scenario report JSON.")
		return
	end

	local fA, fB = repA.frameStats, repB.frameStats
	local mA, mB = repA.memory or {}, repB.memory or {}
	local eA, eB = repA.events or {}, repB.events or {}

	emit(ply, string.rep("=", 86))
	emit(ply, string.format("SCENARIO BENCHMARK COMPARISON | A: %s (%s) vs B: %s (%s)",
		tostring(repA.map), tostring(repA.tier), tostring(repB.map), tostring(repB.tier)))
	emit(ply, "  File A: data/" .. pathA)
	emit(ply, "  File B: data/" .. pathB)
	emit(ply, string.rep("-", 86))
	emit(ply, string.format("%-26s | %14s | %14s | %10s | %s", "Metric", "Before (A)", "After (B)", "Delta", "Verdict"))
	emit(ply, string.rep("-", 86))

	local rows = {
		{ "Frame Avg (ms)",   fA.avgMs or 0,   fB.avgMs or 0,   "%.3f ms", true },
		{ "Frame P50 (ms)",   fA.p50Ms or 0,   fB.p50Ms or 0,   "%.3f ms", true },
		{ "Frame P95 (ms)",   fA.p95Ms or 0,   fB.p95Ms or 0,   "%.3f ms", true },
		{ "Frame P99 (ms)",   fA.p99Ms or 0,   fB.p99Ms or 0,   "%.3f ms", true },
		{ "Frame Max (ms)",   fA.maxMs or 0,   fB.maxMs or 0,   "%.3f ms", true },
		{ "Ticks > 15ms",     fA.ticksOver15Ms or 0, fB.ticksOver15Ms or 0, "%d", true },
		{ "Memory Peak (KB)", mA.peakKb or 0,  mB.peakKb or 0,  "%.1f KB", true },
		{ "Memory Delta (KB)",mA.deltaKb or 0, mB.deltaKb or 0, "%+.1f KB", true },
		{ "Barricade Damage", eA.barricadeDamage or 0, eB.barricadeDamage or 0, "%.1f", false },
		{ "Nails Destroyed",  eA.nailsDestroyed or 0,  eB.nailsDestroyed or 0,  "%d", false },
		{ "Survivor Downed",  eA.humanDowned or 0,     eB.humanDowned or 0,     "%d", false },
		{ "Survivor Rescues", eA.humanRescues or 0,    eB.humanRescues or 0,    "%d", false },
		{ "Survivor Deaths",  eA.humanDeaths or 0,     eB.humanDeaths or 0,     "%d", false },
		{ "Zombie Deaths",    eA.zombieDeaths or 0,    eB.zombieDeaths or 0,    "%d", false },
		{ "Nests Built",      eA.nestsBuilt or 0,      eB.nestsBuilt or 0,      "%d", false },
		{ "Boss Spawns",      eA.bossSpawns or 0,      eB.bossSpawns or 0,      "%d", false },
	}

	for _, r in ipairs(rows) do
		local label, valA, valB, fmt, lowerBetter = r[1], r[2], r[3], r[4], r[5]
		local deltaStr, verdict = formatDeltaPct(valA, valB, lowerBetter)
		emit(ply, string.format("%-26s | %14s | %14s | %10s | %s",
			label,
			string.format(fmt, valA),
			string.format(fmt, valB),
			deltaStr,
			verdict))
	end

	if repA.profiler and repB.profiler then
		local function findSubPct(prof, subName)
			for _, s in ipairs(prof.subsystems or {}) do
				if s.name == subName then return s.selfPct or 0 end
			end
			return 0
		end
		local d3A = findSubPct(repA.profiler, "DEbot / D3bot")
		local d3B = findSubPct(repB.profiler, "DEbot / D3bot")
		local dStr, dVerdict = formatDeltaPct(d3A, d3B, true)
		emit(ply, string.rep("-", 86))
		emit(ply, string.format("%-26s | %14s | %14s | %10s | %s",
			"DEbot Self CPU Share",
			string.format("%.1f%%", d3A),
			string.format("%.1f%%", d3B),
			dStr,
			dVerdict))
		local topA = repA.profiler.topSelf and repA.profiler.topSelf[1]
		local topB = repB.profiler.topSelf and repB.profiler.topSelf[1]
		if topA then
			emit(ply, string.format("  Top #1 Self Hotspot (A): %s (%s:%d) %.1f%% (%.2fms)",
				topA.name, topA.path, topA.line or 0, topA.selfPct or 0, topA.selfMs or 0))
		end
		if topB then
			emit(ply, string.format("  Top #1 Self Hotspot (B): %s (%s:%d) %.1f%% (%.2fms)",
				topB.name, topB.path, topB.line or 0, topB.selfPct or 0, topB.selfMs or 0))
		end
	end
	emit(ply, string.rep("=", 86))
end

-- ============================================================================
-- Console Commands
-- ============================================================================
concommand.Add("d3bot_scenario_run", function(ply, cmd, args)
	if not isAuthorized(ply) then return end
	Scenario.Run(ply, args[1], args[2], args[3], args[4])
end)

concommand.Add("d3bot_scenario_stop", function(ply)
	if not isAuthorized(ply) then return end
	Scenario.Stop(ply)
end)

concommand.Add("d3bot_scenario_status", function(ply)
	if not isAuthorized(ply) then return end
	Scenario.Status(ply)
end)

concommand.Add("d3bot_scenario_compare", function(ply, cmd, args)
	if not isAuthorized(ply) then return end
	Scenario.Compare(ply, args[1], args[2])
end)

concommand.Add("d3bot_scenario_save_cade", function(ply)
	if not isAuthorized(ply) then return end
	Scenario.SaveCurrentBarricade(ply)
end)
