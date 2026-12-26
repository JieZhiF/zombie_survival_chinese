--[[
    DEbot 事件驱动世界实体缓存（WorldCache）

    游戏内位置：服务端常驻，供僵尸/幸存者 AI、SmartSpawn 与导演系统零扫描查询
    文件位置：
        本文件    d3bot/sv_zs_worldcache.lua    路障、巢穴、印记、出生点、毒气、部署物、逃脱门与弹体缓存
        关联      d3bot/sv_survivor_brain.lua   读取路障/巢穴/部署物/印记/逃脱门/毒气
                  d3bot/sv_zs_director.lua      读取人类/巢穴/出生点缓存
                  其余见 docs/ai/index.md
    常改：
        路障列表查询    WC.GetBarricades      查询接口区，L371
        逃脱门查询      WC.GetEscapeDoors     查询接口区，L501
    区域：
        1 实体白名单与脏标记  2 分类重建器  3 缓存查询接口  4 实体生命周期钩子
]]

D3bot.WorldCache = D3bot.WorldCache or {}
local WC = D3bot.WorldCache

local PROP_CLASSES = {
	"prop_physics",
	"prop_physics_multiplayer",
	"prop_obj_board",
	"prop_aegisboard",
	"prop_deployablebarricade",
}

local ZOMBIE_SPAWN_CLASSES = {
	"info_player_undead",
	"info_player_zombie",
	"info_zombiespawn",
}

local BOSS_SPAWN_CLASSES = {
	"info_player_zombie_boss",
	"info_player_undead_boss",
}

local HUMAN_SPAWN_CLASSES = {
	"info_player_human",
	"info_player_start",
}

local GAS_CLASSES = {
	"zombiegasses",
	"prop_poisongas",
	"env_poisongas",
	"point_poisongas",
	"prop_gascan",
	"env_zombiegas",
	"point_zombiegasser",
	"info_zombiegas",
	"prop_zombiegas",
	"prop_deployableemitter_gas",
	"status_poisonzombie",
}

local DEPLOYABLE_PATTERNS = {
	"prop_*turret",
	"prop_arsenalcrate",
	"prop_resupplybox",
	"prop_zapper*",
	"prop_repairfield",
	"prop_medicfield",
	"prop_remantler",
	"prop_ffemitter",
	"prop_manhack*",
}

-- Internal cached arrays & sets
WC._Barricades = {}
WC._BarricadeSet = {}
WC._UnnailedProps = {}
WC._NestsAll = {}
WC._NestsBuilt = {}
WC._SigilsAll = {}
WC._SigilsUncorrupted = {}
WC._ZombieSpawns = {}
WC._BossSpawns = {}
WC._HumanSpawns = {}
WC._GasSpawners = {}
WC._Deployables = {}
WC._DeployableSet = {}
WC._EscapeDoors = {}
WC._ZombieProjectiles = {}

-- Dirty flags for lazy + staggered rebuild
WC._Dirty = {
	barricades = true,
	nests = true,
	sigils = true,
	spawns = true,
	gas = true,
	deployables = true,
	escapes = true,
}

-- Per-tick player caches & barricade rebuild throttle
WC._PlayersTick = -1
WC._PlayersCache = {}
WC._HumansTick = -1
WC._HumansCache = {}
WC._LastFullRefresh = 0
WC._NextBarricadeRebuild = 0

local BARRICADE_REBUILD_COOLDOWN = 0.25

local REFRESH_INTERVAL = 5.0

---Returns true if the entity is a nailed barricade prop or barricade object.
---@param ent any
---@return boolean
function WC.IsBarricadeEntity(ent)
	if not IsValid(ent) then return false end
	if ent.D3bot_IsBarricade and ent:D3bot_IsBarricade() then
		return true
	end
	if ent.IsNailed and ent:IsNailed() then
		return true
	end
	if ent.GetNumNails and ent:GetNumNails() > 0 then
		return true
	end
	if ent.IsBarricadeObject or (ent.IsBarricadeProp and ent:IsBarricadeProp()) then
		return true
	end
	local cls = ent:GetClass()
	if cls == "prop_obj_board" or cls == "prop_aegisboard" or cls == "prop_deployablebarricade" or string.find(cls, "barricade", 1, true) then
		return true
	end
	return false
end

local function isSigilCorrupted(sigil)
	if not IsValid(sigil) then return false end
	if sigil.GetSigilCorrupted then
		return sigil:GetSigilCorrupted() == true
	end
	return false
end

local function isDeployableClass(cls)
	if not cls then return false end
	if cls == "prop_arsenalcrate" or cls == "prop_resupplybox" or cls == "prop_repairfield"
		or cls == "prop_medicfield" or cls == "prop_remantler" or cls == "prop_ffemitter" then
		return true
	end
	if string.find(cls, "turret", 1, true) and string.sub(cls, 1, 5) == "prop_" then
		return true
	end
	if string.sub(cls, 1, 11) == "prop_zapper" or string.sub(cls, 1, 12) == "prop_manhack" then
		return true
	end
	return false
end

local function isGasClass(cls)
	for _, gcls in ipairs(GAS_CLASSES) do
		if cls == gcls then return true end
	end
	return false
end

local function isSpawnClass(cls)
	for _, scls in ipairs(ZOMBIE_SPAWN_CLASSES) do
		if cls == scls then return true end
	end
	for _, scls in ipairs(BOSS_SPAWN_CLASSES) do
		if cls == scls then return true end
	end
	for _, scls in ipairs(HUMAN_SPAWN_CLASSES) do
		if cls == scls then return true end
	end
	return false
end

local function rebuildBarricades()
	local barricades = {}
	local barricadeSet = {}
	local unnailed = {}
	local seen = {}

	for _, cls in ipairs(PROP_CLASSES) do
		local list = ents.FindByClass(cls)
		for _, ent in ipairs(list) do
			if IsValid(ent) and not seen[ent] then
				seen[ent] = true
				if WC.IsBarricadeEntity(ent) then
					barricades[#barricades + 1] = ent
					barricadeSet[ent] = true
				elseif cls == "prop_physics" or cls == "prop_physics_multiplayer" then
					unnailed[#unnailed + 1] = ent
				end
			end
		end
	end

	-- Also catch nailed entities via prop_nail parents if any non-standard class is nailed
	local nails = ents.FindByClass("prop_nail")
	for _, nail in ipairs(nails) do
		if IsValid(nail) then
			local base = nail.GetBaseEntity and nail:GetBaseEntity() or nail:GetParent()
			if IsValid(base) and not barricadeSet[base] and not base:IsWorld() and not base:IsPlayer() then
				barricades[#barricades + 1] = base
				barricadeSet[base] = true
			end
		end
	end

	WC._Barricades = barricades
	WC._BarricadeSet = barricadeSet
	WC._UnnailedProps = unnailed
	WC._Dirty.barricades = false
	WC._NextBarricadeRebuild = (CurTime and CurTime() or 0) + BARRICADE_REBUILD_COOLDOWN
end

local function rebuildNests()
	local allNests = {}
	local builtNests = {}
	local list = ents.FindByClass("prop_creepernest")
	for _, nest in ipairs(list) do
		if IsValid(nest) then
			allNests[#allNests + 1] = nest
			if nest.GetNestBuilt and nest:GetNestBuilt() then
				builtNests[#builtNests + 1] = nest
			end
		end
	end
	WC._NestsAll = allNests
	WC._NestsBuilt = builtNests
	WC._Dirty.nests = false
end

local function rebuildSigils()
	local allSigils = {}
	local uncorrupted = {}
	local list = ents.FindByClass("prop_obj_sigil")
	for _, sigil in ipairs(list) do
		if IsValid(sigil) then
			allSigils[#allSigils + 1] = sigil
			if not isSigilCorrupted(sigil) then
				uncorrupted[#uncorrupted + 1] = sigil
			end
		end
	end
	WC._SigilsAll = allSigils
	WC._SigilsUncorrupted = uncorrupted
	WC._Dirty.sigils = false
end

local function rebuildSpawns()
	local zSpawns = {}
	for _, cls in ipairs(ZOMBIE_SPAWN_CLASSES) do
		for _, ent in ipairs(ents.FindByClass(cls)) do
			if IsValid(ent) and ent.Disabled ~= true then
				zSpawns[#zSpawns + 1] = ent
			end
		end
	end

	local bSpawns = {}
	for _, cls in ipairs(BOSS_SPAWN_CLASSES) do
		for _, ent in ipairs(ents.FindByClass(cls)) do
			if IsValid(ent) and ent.Disabled ~= true then
				bSpawns[#bSpawns + 1] = ent
			end
		end
	end

	local hSpawns = {}
	for _, cls in ipairs(HUMAN_SPAWN_CLASSES) do
		for _, ent in ipairs(ents.FindByClass(cls)) do
			if IsValid(ent) and ent.Disabled ~= true then
				hSpawns[#hSpawns + 1] = ent
			end
		end
	end

	WC._ZombieSpawns = zSpawns
	WC._BossSpawns = bSpawns
	WC._HumanSpawns = hSpawns
	WC._Dirty.spawns = false
end

local function rebuildGas()
	local gasList = {}
	for _, cls in ipairs(GAS_CLASSES) do
		for _, ent in ipairs(ents.FindByClass(cls)) do
			if IsValid(ent) then
				local active = true
				if ent.IsActive then
					active = ent:IsActive()
				elseif ent.GetActive then
					active = ent:GetActive()
				elseif ent.Disabled then
					active = not ent.Disabled
				end
				if active then
					gasList[#gasList + 1] = ent
				end
			end
		end
	end
	WC._GasSpawners = gasList
	WC._Dirty.gas = false
end

local function rebuildDeployables()
	local deployables = {}
	local seen = {}
	for _, pattern in ipairs(DEPLOYABLE_PATTERNS) do
		for _, ent in ipairs(ents.FindByClass(pattern)) do
			if IsValid(ent) and not seen[ent] then
				seen[ent] = true
				deployables[#deployables + 1] = ent
			end
		end
	end
	WC._Deployables = deployables
	WC._DeployableSet = seen
	WC._Dirty.deployables = false
end

local function rebuildEscapeDoors()
	local doors = {}
	for _, ent in ipairs(ents.FindByClass("prop_obj_exit")) do
		if IsValid(ent) then
			doors[#doors + 1] = ent
		end
	end
	WC._EscapeDoors = doors
	WC._Dirty.escapes = false
end

local function pruneInvalid(list)
	local writeIdx = 0
	for i = 1, #list do
		local ent = list[i]
		if IsValid(ent) then
			writeIdx = writeIdx + 1
			if writeIdx ~= i then
				list[writeIdx] = ent
			end
		end
	end
	for i = writeIdx + 1, #list do
		list[i] = nil
	end
	return list
end

---Mark one or all cache categories dirty.
---@param category string|nil Optional category name ("barricades"|"nests"|"sigils"|"spawns"|"gas"|"deployables"|"escapes")
function WC.Invalidate(category)
	if category then
		if WC._Dirty[category] ~= nil then
			WC._Dirty[category] = true
		end
		return
	end
	for k in pairs(WC._Dirty) do
		WC._Dirty[k] = true
	end
	WC._NextBarricadeRebuild = 0
	WC._PlayersTick = -1
	WC._HumansTick = -1
end

---Get cached list of nailed barricade entities.
---@return table
function WC.GetBarricades()
	if WC._Dirty.barricades and (not CurTime or CurTime() >= (WC._NextBarricadeRebuild or 0)) then
		rebuildBarricades()
	else
		pruneInvalid(WC._Barricades)
	end
	return WC._Barricades
end

---Get cached list of unnailed physics props.
---@return table
function WC.GetUnnailedProps()
	if WC._Dirty.barricades and (not CurTime or CurTime() >= (WC._NextBarricadeRebuild or 0)) then
		rebuildBarricades()
	else
		pruneInvalid(WC._UnnailedProps)
	end
	return WC._UnnailedProps
end

---Get cached creeper nests (all or built-only).
---@param builtOnly boolean|nil
---@return table
function WC.GetNests(builtOnly)
	if WC._Dirty.nests then
		rebuildNests()
	else
		pruneInvalid(WC._NestsAll)
		if builtOnly then
			-- Refresh built list in-place from cached _NestsAll without calling ents.FindByClass
			local built = WC._NestsBuilt
			local w = 0
			for i = 1, #WC._NestsAll do
				local nest = WC._NestsAll[i]
				if nest.GetNestBuilt and nest:GetNestBuilt() then
					w = w + 1
					built[w] = nest
				end
			end
			for i = w + 1, #built do
				built[i] = nil
			end
		else
			pruneInvalid(WC._NestsBuilt)
		end
	end
	return builtOnly and WC._NestsBuilt or WC._NestsAll
end

---Get cached sigils (all or uncorrupted-only).
---@param uncorruptedOnly boolean|nil
---@return table
function WC.GetSigils(uncorruptedOnly)
	if WC._Dirty.sigils then
		rebuildSigils()
	else
		pruneInvalid(WC._SigilsAll)
		pruneInvalid(WC._SigilsUncorrupted)
	end
	return uncorruptedOnly and WC._SigilsUncorrupted or WC._SigilsAll
end

---Get cached active zombie spawn entities.
---@return table
function WC.GetZombieSpawns()
	if WC._Dirty.spawns then
		rebuildSpawns()
	else
		pruneInvalid(WC._ZombieSpawns)
	end
	return WC._ZombieSpawns
end

---Get cached dedicated boss spawn entities.
---@return table
function WC.GetBossSpawns()
	if WC._Dirty.spawns then
		rebuildSpawns()
	else
		pruneInvalid(WC._BossSpawns)
	end
	return WC._BossSpawns
end

---Get cached human spawn entities.
---@return table
function WC.GetHumanSpawns()
	if WC._Dirty.spawns then
		rebuildSpawns()
	else
		pruneInvalid(WC._HumanSpawns)
	end
	return WC._HumanSpawns
end

---Get cached active gas spawner entities.
---@return table
function WC.GetGasSpawners()
	if WC._Dirty.gas then
		rebuildGas()
	else
		pruneInvalid(WC._GasSpawners)
	end
	return WC._GasSpawners
end

---Get cached ZS deployable entities (turrets, arsenal, resupply, zappers, fields, etc.).
---@return table
function WC.GetDeployables()
	if WC._Dirty.deployables then
		rebuildDeployables()
	else
		pruneInvalid(WC._Deployables)
	end
	return WC._Deployables
end

---O(1) check whether an entity is a cached ZS deployable.
---@param ent any
---@return boolean
function WC.IsDeployable(ent)
	if not IsValid(ent) then return false end
	if WC._Dirty.deployables then
		rebuildDeployables()
	end
	return WC._DeployableSet[ent] == true
end

---Get cached escape exit door entities (`prop_obj_exit`, zero hot-path ents.FindByClass).
---@return table
function WC.GetEscapeDoors()
	if WC._Dirty.escapes then
		rebuildEscapeDoors()
	else
		pruneInvalid(WC._EscapeDoors)
	end
	return WC._EscapeDoors
end

---Get cached active zombie projectiles (event-driven, zero ents.FindByClass scan).
---@return table
function WC.GetZombieProjectiles()
	pruneInvalid(WC._ZombieProjectiles)
	return WC._ZombieProjectiles
end

---Get per-tick cached player.GetAll() list (reused as trace filter without reallocating per trace).
---@return table
function WC.GetPlayers()
	local now = CurTime()
	if WC._PlayersTick ~= now then
		WC._PlayersTick = now
		WC._PlayersCache = player.GetAll()
	end
	return WC._PlayersCache
end

---Get per-tick cached list of valid, living, non-spectator, targetable human players.
---@return table
function WC.GetHumans()
	local now = CurTime()
	if WC._HumansTick ~= now then
		WC._HumansTick = now
		local humans = {}
		local teamId = TEAM_HUMAN or TEAM_SURVIVOR
		local list = teamId and team.GetPlayers(teamId) or WC.GetPlayers()
		for _, pl in ipairs(list) do
			if IsValid(pl) and pl:Alive() and pl:GetObserverMode() == OBS_MODE_NONE and not pl:IsFlagSet(FL_NOTARGET) then
				if not teamId or pl:Team() == teamId then
					humans[#humans + 1] = pl
				end
			end
		end
		WC._HumansCache = humans
	end
	return WC._HumansCache
end

---Check if pos is within dist of any cached barricade.
---@param pos GVector
---@param dist number
---@return boolean
function WC.IsNearBarricade(pos, dist)
	if not pos then return false end
	local distSqr = (dist or 150) * (dist or 150)
	local barricades = WC.GetBarricades()
	for i = 1, #barricades do
		local ent = barricades[i]
		if IsValid(ent) and ent:GetPos():DistToSqr(pos) < distSqr then
			return true
		end
	end
	return false
end

---Check if pos is within dist of any cached unnailed physics prop.
---@param pos GVector
---@param dist number
---@return boolean
function WC.IsNearUnnailedProp(pos, dist)
	if not pos then return false end
	local distSqr = (dist or 150) * (dist or 150)
	local props = WC.GetUnnailedProps()
	for i = 1, #props do
		local ent = props[i]
		if IsValid(ent) and ent:GetPos():DistToSqr(pos) < distSqr then
			return true
		end
	end
	return false
end

---Find nearest cached barricade within maxDist.
---@param pos GVector
---@param maxDist number|nil
---@return GEntity|nil ent
---@return number dist
function WC.FindNearestBarricade(pos, maxDist)
	if not pos then return nil, math.huge end
	local maxDistSqr = maxDist and (maxDist * maxDist) or math.huge
	local bestEnt = nil
	local bestDistSqr = maxDistSqr
	local barricades = WC.GetBarricades()
	for i = 1, #barricades do
		local ent = barricades[i]
		if IsValid(ent) then
			local d2 = ent:GetPos():DistToSqr(pos)
			if d2 < bestDistSqr then
				bestDistSqr = d2
				bestEnt = ent
			end
		end
	end
	if bestEnt then
		return bestEnt, math.sqrt(bestDistSqr)
	end
	return nil, math.huge
end

---Find nearest cached nest to pos.
---@param pos GVector
---@param builtOnly boolean|nil
---@return GEntity|nil nest
---@return number distSqr
function WC.FindNearestNest(pos, builtOnly)
	if not pos then return nil, math.huge end
	local bestNest = nil
	local bestDistSqr = math.huge
	local nests = WC.GetNests(builtOnly)
	for i = 1, #nests do
		local nest = nests[i]
		if IsValid(nest) then
			local d2 = pos:DistToSqr(nest:GetPos())
			if d2 < bestDistSqr then
				bestDistSqr = d2
				bestNest = nest
			end
		end
	end
	return bestNest, bestDistSqr
end

---Find nearest cached sigil to pos.
---@param pos GVector
---@param uncorruptedOnly boolean|nil
---@return GEntity|nil sigil
---@return number distSqr
function WC.FindNearestSigil(pos, uncorruptedOnly)
	if not pos then return nil, math.huge end
	local bestSigil = nil
	local bestDistSqr = math.huge
	local sigils = WC.GetSigils(uncorruptedOnly)
	for i = 1, #sigils do
		local sigil = sigils[i]
		if IsValid(sigil) then
			local d2 = pos:DistToSqr(sigil:GetPos())
			if d2 < bestDistSqr then
				bestDistSqr = d2
				bestSigil = sigil
			end
		end
	end
	return bestSigil, bestDistSqr
end

--------------------------------------------------------------------------------
-- Event Hooks + Cheap Staggered Fallback Refresh (every 5s)
--------------------------------------------------------------------------------
if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_WorldCache_"

	hook.Add("OnNailCreated", hookPrefix .. "NailCreated", function()
		WC._Dirty.barricades = true
	end)

	hook.Add("OnNailDestroyed", hookPrefix .. "NailDestroyed", function()
		WC._Dirty.barricades = true
	end)

	hook.Add("OnNailRemoved", hookPrefix .. "NailRemoved", function()
		WC._Dirty.barricades = true
	end)

	hook.Add("PropBroken", hookPrefix .. "PropBroken", function()
		WC._Dirty.barricades = true
	end)

	hook.Add("NestDestroyed", hookPrefix .. "NestDestroyed", function()
		WC._Dirty.nests = true
	end)

	hook.Add("OnSigilCorrupted", hookPrefix .. "SigilCorrupted", function()
		WC._Dirty.sigils = true
		if D3bot.FlowField and D3bot.FlowField.Invalidate then
			D3bot.FlowField.Invalidate()
		end
	end)

	hook.Add("OnSigilUncorrupted", hookPrefix .. "SigilUncorrupted", function()
		WC._Dirty.sigils = true
		if D3bot.FlowField and D3bot.FlowField.Invalidate then
			D3bot.FlowField.Invalidate()
		end
	end)

	hook.Add("WaveStateChanged", hookPrefix .. "WaveStateChanged", function()
		WC._Dirty.spawns = true
		WC._Dirty.gas = true
		WC._Dirty.sigils = true
		WC._Dirty.nests = true
	end)

	hook.Add("PreRestartRound", hookPrefix .. "PreRestartRound", function()
		WC.Invalidate()
	end)

	hook.Add("InitPostEntity", hookPrefix .. "InitPostEntity", function()
		WC.Invalidate()
	end)

	local function isZombieProjectileClass(cls)
		if not cls or string.sub(cls, 1, 11) ~= "projectile_" then return false end
		return cls == "projectile_poisonspit"
			or cls == "projectile_poisonflesh"
			or cls == "projectile_poisonpuke"
			or cls == "projectile_bonemesh"
			or cls == "projectile_doomcrab"
			or cls == "projectile_extinctioncrab"
			or cls == "projectile_throwngib"
			or string.sub(cls, 1, 21) == "projectile_ghoulflesh"
	end

	local function handleEntityChange(ent)
		if not IsValid(ent) then return end
		local cls = ent:GetClass()
		if not cls then return end
		if isZombieProjectileClass(cls) then
			WC._ZombieProjectiles[#WC._ZombieProjectiles + 1] = ent
		elseif cls == "prop_creepernest" then
			WC._Dirty.nests = true
		elseif cls == "prop_obj_sigil" then
			WC._Dirty.sigils = true
		elseif cls == "prop_obj_exit" then
			WC._Dirty.escapes = true
		elseif cls == "prop_nail" or cls == "prop_physics" or cls == "prop_physics_multiplayer"
			or cls == "prop_obj_board" or cls == "prop_aegisboard" or cls == "prop_deployablebarricade" then
			WC._Dirty.barricades = true
		elseif isDeployableClass(cls) then
			WC._Dirty.deployables = true
		elseif isGasClass(cls) then
			WC._Dirty.gas = true
		elseif isSpawnClass(cls) then
			WC._Dirty.spawns = true
		end
	end

	-- Exact O(1) whitelist filter so prop_playergib/prop_ammo/prop_weapon/env_* never allocate timer.Simple closures.
	local TRACKED_EXACT_CLASSES = {
		prop_creepernest = true,
		prop_obj_sigil = true,
		prop_obj_exit = true,
		prop_nail = true,
		prop_physics = true,
		prop_physics_multiplayer = true,
		prop_obj_board = true,
		prop_aegisboard = true,
		prop_deployablebarricade = true,
	}
	for _, gcls in ipairs(GAS_CLASSES) do TRACKED_EXACT_CLASSES[gcls] = true end
	for _, scls in ipairs(ZOMBIE_SPAWN_CLASSES) do TRACKED_EXACT_CLASSES[scls] = true end
	for _, scls in ipairs(BOSS_SPAWN_CLASSES) do TRACKED_EXACT_CLASSES[scls] = true end
	for _, scls in ipairs(HUMAN_SPAWN_CLASSES) do TRACKED_EXACT_CLASSES[scls] = true end

	local function isPossiblyTrackedClass(cls)
		if not cls or cls == "" then return false end
		return TRACKED_EXACT_CLASSES[cls] == true or isDeployableClass(cls) or isZombieProjectileClass(cls)
	end

	hook.Add("OnEntityCreated", hookPrefix .. "EntityCreated", function(ent)
		if not IsValid(ent) then return end
		local cls = ent.GetClass and ent:GetClass() or nil
		if cls and not isPossiblyTrackedClass(cls) then return end
		-- Defer 0s so entity fields (e.g. nail state / owner) finish initializing
		if timer and timer.Simple then
			timer.Simple(0, function()
				if IsValid(ent) then
					handleEntityChange(ent)
				end
			end)
		else
			handleEntityChange(ent)
		end
	end)

	hook.Add("EntityRemoved", hookPrefix .. "EntityRemoved", function(ent)
		handleEntityChange(ent)
	end)

	-- Cheap staggered fallback refresh: refreshes ONE category per step every 5s total
	local categories = { "barricades", "nests", "sigils", "spawns", "gas", "deployables" }
	local nextStepIdx = 1
	local nextStepTime = 0

	hook.Add("Think", hookPrefix .. "StaggeredRefresh", function()
		local now = CurTime()
		if now < nextStepTime then return end
		nextStepTime = now + (REFRESH_INTERVAL / #categories)

		local cat = categories[nextStepIdx]
		nextStepIdx = (nextStepIdx % #categories) + 1
		WC._Dirty[cat] = true
	end)
end
