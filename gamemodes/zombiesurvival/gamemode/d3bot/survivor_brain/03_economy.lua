--[[
    幸存者决策脑子模块 03：真实 ZS 经济（补给箱、点数商店、重构台与初始配装）

    游戏内位置：由 `d3bot/sv_survivor_brain.lua` 按固定顺序装载
    文件位置：
        本文件    d3bot/survivor_brain/03_economy.lua    补给/商店站点筛选、购买决策、重构升级与 Worth 配装
        关联      d3bot/sv_survivor_brain.lua            门面与子模块装载器
                  d3bot/survivor_brain/05_think.lua      Think 中调用商店/补给与升级流程
    常改：
        商店上下文决策  SB.ChooseShopPurchaseFromContext  点数商店区，L199
        重构台升级      SB.FindUpgradeTarget              重构升级区，L466
        初始配装选择    SB.ChooseInitialBotLoadout        初始配装区，L566
    区域：
        1 补给箱与商店站点筛选  2 点数商店购买决策  3 重构台武器升级  4 合法 Worth 初始配装
]]

local SB = D3bot.SurvivorBrain
local _I = SB._Internal
local STARTER_WEAPONS = _I.STARTER_WEAPONS
local isToolOrNonCombat = SB.IsToolOrNonCombat
local getMedkitAmmo = SB.GetMedkitAmmo
local mathMin = math.min
local mathMax = math.max
local mathSqrt = math.sqrt
local mathFloor = math.floor

local scratchShopCtx = {}
local scratchShopCompatCtx = {}

-- 7. 真实 ZS 经济：补给箱、军火箱与印记点数商店
--------------------------------------------------------------------------------

---检查 `bot` 当前是否满足补给箱使用条件（遵守 ZS 冷却与 Stowage 规则）。
---@param bot Player
---@param now number|nil
---@return boolean
function SB.CanUseResupplyBox(bot, now)
	if not IsValid(bot) then return false end
	local gm = GAMEMODE
	if gm and gm.GetWave and gm:GetWave() <= 0 then return false end
	now = now or (CurTime and CurTime() or 0)
	local stowage = SKILL_STOWAGE and bot.IsSkillActive and bot:IsSkillActive(SKILL_STOWAGE)
	if stowage then
		return (bot.StowageCaches or 0) > 0
	end
	return now >= (bot.NextResupplyUse or 0)
end

---仅按距离与安全（敌人接近与毒气）评估补给/商店站点成本；越低越好，超出 `maxDist` 返回 `math.huge`。
---@param botPos Vector
---@param stationPos Vector
---@param maxDist number|nil
---@param enemies table|nil
---@param gasList table|nil
---@return number cost
---@return number distSqr
function SB.ScoreSupplyStationCost(botPos, stationPos, maxDist, enemies, gasList)
	if not botPos or not stationPos then return math.huge, math.huge end
	local d2 = botPos:DistToSqr(stationPos)
	local limit = maxDist or SB.SUPPLY_SEARCH_DIST
	if d2 > limit * limit then return math.huge, d2 end
	local cost = mathSqrt(d2)

	-- 惩罚靠近僵尸的站点，避免 Bot 为补给/购物走入埋伏
	if enemies and #enemies > 0 then
		local dangerR2 = 420 * 420
		for i = 1, #enemies do
			local e = enemies[i]
			if IsValid(e) and e.GetPos then
				local ed2 = stationPos:DistToSqr(e:GetPos())
				if ed2 < dangerR2 then
					local ed = mathSqrt(ed2)
					cost = cost + (1 - ed / 420) * 950
				end
			end
		end
	end

	-- 惩罚位于毒气中的站点
	if gasList and #gasList > 0 then
		local gox, goy = SB.ComputeGasAvoidanceOffset(stationPos, gasList, SB.GAS_AVOID_RADIUS)
		if (gox * gox + goy * goy) > 100 then
			cost = cost + mathSqrt(gox * gox + goy * goy) * 6.0
		end
	end

	return cost, d2
end

---仅按距离与安全挑选最佳补给箱。
---@param bot Player
---@param enemies table|nil
---@param gasList table|nil
---@return Entity|nil ent
---@return number distSqr
---在候选列表中按距离与安全成本挑选最优补给/商店站点，支持叠加既有最优解。
---@param botPos Vector
---@param list table
---@param classFilter string|nil
---@param enemies table|nil
---@param gasList table|nil
---@param best Entity|nil
---@param bestCost number|nil
---@param bestDistSqr number|nil
---@return Entity|nil best
---@return number bestCost
---@return number bestDistSqr
local function pickBestSupplyStation(botPos, list, classFilter, enemies, gasList, best, bestCost, bestDistSqr)
	bestCost = bestCost or math.huge
	bestDistSqr = bestDistSqr or math.huge
	for i = 1, #list do
		local ent = list[i]
		if IsValid(ent) and (not classFilter or ent:GetClass() == classFilter) then
			local cost, d2 = SB.ScoreSupplyStationCost(botPos, ent:GetPos(), SB.SUPPLY_SEARCH_DIST, enemies, gasList)
			if cost < bestCost then
				bestCost = cost
				bestDistSqr = d2
				best = ent
			end
		end
	end
	return best, bestCost, bestDistSqr
end

function SB.FindResupplyBox(bot, enemies, gasList)
	if not SB.CanUseResupplyBox(bot) then return nil, math.huge end
	local wc = D3bot.WorldCache
	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	local best, _, bestDistSqr = pickBestSupplyStation(bot:GetPos(), deps, "prop_resupplybox", enemies, gasList)
	return best, bestDistSqr
end

---查找最佳可用点数商店站点（同时包含 `prop_arsenalcrate` 与未腐化 `prop_obj_sigil`，对齐原生 `meta:NearArsenalCrate()`）。
---@param bot Player
---@param enemies table|nil
---@param gasList table|nil
---@return Entity|nil ent
---@return number distSqr
function SB.FindShopStation(bot, enemies, gasList)
	if not IsValid(bot) then return nil, math.huge end
	local wc = D3bot.WorldCache
	local botPos = bot:GetPos()
	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	local best, bestCost, bestDistSqr = pickBestSupplyStation(botPos, deps, "prop_arsenalcrate", enemies, gasList)
	local sigils = wc and wc.GetSigils and wc.GetSigils(true) or {}
	best, _, bestDistSqr = pickBestSupplyStation(botPos, sigils, nil, enemies, gasList, best, bestCost, bestDistSqr)
	return best, bestDistSqr
end

-- 向后兼容别名
SB.FindArsenalCrate = SB.FindShopStation

---Estimate whether bot needs ammo from a resupply box or points shop.
function SB.NeedsAmmoSupply(bot)
	if not IsValid(bot) or not bot.GetWeapons then return false, nil end
	local weps = bot:GetWeapons()
	local anyRanged = false
	local bestNeedWeapon = nil
	local lowestRatio = math.huge

	for i = 1, #weps do
		local w = weps[i]
		if IsValid(w) and not isToolOrNonCombat(w:GetClass()) then
			local maxClip = w.GetMaxClip1 and w:GetMaxClip1() or 0
			local ammoType = w.GetPrimaryAmmoType and w:GetPrimaryAmmoType() or -1
			if maxClip > 0 and ammoType and ammoType >= 0 then
				anyRanged = true
				local clip = mathMax(0, w.Clip1 and w:Clip1() or 0)
				local reserve = mathMax(0, bot.GetAmmoCount and bot:GetAmmoCount(ammoType) or 0)
				local ratio = (clip + reserve) / maxClip
				if ratio < lowestRatio then
					lowestRatio = ratio
					bestNeedWeapon = w
				end
			end
		end
	end

	if anyRanged and lowestRatio <= 2.2 then
		return true, bestNeedWeapon
	end
	return false, bestNeedWeapon
end

---@class SB_ShopPurchaseCtx
---@field bot Player|nil
---@field role string|nil
---@field points number|nil
---@field wave number|nil
---@field hasDefenseCades boolean|nil
---@field hasDeployables boolean|nil
---@field itemsTable table|nil 单元测试覆盖 `GAMEMODE.Items`
---@field waveActive boolean|nil 可选覆盖 `GAMEMODE:GetWaveActive()`

---纯函数点数商店决策（结构化上下文版）：返回 `PointShop=true` 的商品签名或 `nil`。
---严格遵守 `ps_` 前缀、SkillRequirement、NoClassicMode、NoZombieEscape、波次解锁（含波间 wave+1），且绝不购买可部署物。
---@param ctx SB_ShopPurchaseCtx|nil
---@return string|nil itemId
function SB.ChooseShopPurchaseFromContext(ctx)
	if not ctx then return nil end
	local bot = ctx.bot
	local role = ctx.role
	local points = ctx.points or 0
	local wave = ctx.wave
	local hasDefenseCades = ctx.hasDefenseCades
	local hasDeployables = ctx.hasDeployables
	local itemsTable = ctx.itemsTable
	local waveActive = ctx.waveActive
	if points < 5 then return nil end
	wave = mathMax(1, wave or 1)
	local gm = GAMEMODE
	local discount = (bot and bot.ArsenalDiscount) or 1
	local classic = gm and gm.IsClassicMode and gm:IsClassicMode() or false
	local zEscape = gm and gm.ZombieEscape == true or false
	local isWaveActive = waveActive
	if isWaveActive == nil then
		isWaveActive = (not gm or not gm.GetWaveActive) and true or (gm:GetWaveActive() == true)
	end
	local effectiveWave = wave + (isWaveActive and 0 or 1)
	local items = itemsTable or (gm and gm.Items)

	-- 对齐 sv_concommands.lua:99 的 Tier 解锁豁免规则（LockItemTiers/ObjectiveMap/ZombieEscape/Classic/自定义波次）
	local lockTiers = (not gm)
		or (gm.LockItemTiers ~= false
			and not gm.ObjectiveMap
			and not zEscape
			and not classic
			and (not gm.GetNumberOfWaves or not gm.NumberOfWaves or gm:GetNumberOfWaves() == gm.NumberOfWaves))

	local function isItemAllowed(it)
		if type(it) ~= "table" or not it.PointShop then return false end
		if classic and it.NoClassicMode then return false end
		if zEscape and it.NoZombieEscape then return false end
		if it.SkillRequirement and not (bot and bot.IsSkillActive and bot:IsSkillActive(it.SkillRequirement)) then
			return false
		end
		if it.Tier and lockTiers and it.Tier > effectiveWave then
			return false
		end
		return true
	end

	local function canAfford(id, it, fallbackPrice)
		if not isItemAllowed(it) then return false end
		local rawPrice = it.Price or fallbackPrice
		if not rawPrice then return false end
		local cost = it.AmmoAmount and mathMax(1, math.ceil(rawPrice * discount)) or mathFloor(rawPrice * discount)
		if points < cost then return false end
		if gm and gm.HasItemStocks and not gm:HasItemStocks(id) then return false end
		return true
	end

	local function findById(id)
		if itemsTable and itemsTable[id] then return itemsTable[id] end
		if FindItem then
			local it = FindItem(id)
			if it then return it end
		end
		if items then
			for _, it in pairs(items) do
				if type(it) == "table" and (it.Signature == id or it.ID == id) then
					return it
				end
			end
		end
		return nil
	end

	-- GM:AddPointShopItem 会自动加 "ps_" 前缀（sh_options.lua:182），优先匹配 "ps_<sig>" 且要求 PointShop=true（绝不买 Worth 专属初始物）。
	local function lookupPointShop(baseSig)
		local psId = (string.sub(baseSig, 1, 3) == "ps_") and baseSig or ("ps_" .. baseSig)
		local it = findById(psId)
		if it and it.PointShop then
			return it.Signature or it.ID or psId, it
		end
		local raw = findById(baseSig)
		if raw and raw.PointShop then
			return raw.Signature or raw.ID or baseSig, raw
		end
		return nil, nil
	end

	local function findAmmoItem(ammoName)
		if not ammoName or ammoName == "" then return nil, nil end
		local lowerAmmo = string.lower(ammoName)
		-- 精确匹配 ZS 原生点数商店弹药（Category == ITEMCAT_AMMO 且匹配 item.AmmoType）
		if items then
			for k, it in pairs(items) do
				if type(it) == "table" and it.PointShop
					and (not ITEMCAT_AMMO or it.Category == ITEMCAT_AMMO)
					and it.AmmoType
					and string.lower(tostring(it.AmmoType)) == lowerAmmo then
					local sig = it.Signature or it.ID or (type(k) == "string" and k or nil)
					if sig then return sig, it end
				end
			end
		end
		return lookupPointShop(lowerAmmo)
	end

	-- 1. Role tool if missing
	if role == SB.ROLES.MEDIC and not SB.GetMedkit(bot) then
		local id, it = lookupPointShop("medkit")
		if id and canAfford(id, it, 15) then
			return id
		end
	elseif role == SB.ROLES.ENGINEER and not classic then
		if hasDefenseCades and not SB.GetHammer(bot) then
			local id, it = lookupPointShop("crphmr")
			if id and canAfford(id, it, 25) then
				return id
			end
		elseif hasDeployables and not SB.GetWrench(bot) then
			local id, it = lookupPointShop("wrench")
			if id and canAfford(id, it, 20) then
				return id
			end
		end
	end

	-- 1b. 携带医疗包且电量危急时优先补充医疗能量
	if role == SB.ROLES.MEDIC then
		local mk = SB.GetMedkit(bot)
		if IsValid(mk) and getMedkitAmmo(bot, mk) < 15 then
			local id, it = findAmmoItem("Battery")
			if id and canAfford(id, it, 8) then
				return id
			end
		end
	end

	-- 2. Primary weapon ammo if running low
	local needsAmmo, lowWep = SB.NeedsAmmoSupply(bot)
	if needsAmmo and IsValid(lowWep) then
		local ammoId = lowWep.GetPrimaryAmmoType and lowWep:GetPrimaryAmmoType() or -1
		local ammoName = (ammoId and ammoId >= 0 and game and game.GetAmmoName) and game.GetAmmoName(ammoId) or nil
		if ammoName and ammoName ~= "" then
			local id, it = findAmmoItem(ammoName)
			if id and canAfford(id, it, 5) then
				return id
			end
		end
	end

	-- 3. Weapon upgrade (only guns, never deployables) when bot can afford a meaningfully stronger tier gun
	if items then
		local hasNonStarter = false
		local weps = bot.GetWeapons and bot:GetWeapons() or {}
		for i = 1, #weps do
			local w = weps[i]
			if IsValid(w) then
				local cls = w:GetClass()
				if not isToolOrNonCombat(cls) and not STARTER_WEAPONS[cls] then
					hasNonStarter = true
					break
				end
			end
		end

		local wantUpgrade = (not hasNonStarter) or (points >= 90)
		if wantUpgrade then
			local bestId, bestPrice = nil, -1
			for k, it in pairs(items) do
				if isItemAllowed(it) and it.Category == ITEMCAT_GUNS
					and it.SWEP and not (bot.HasWeapon and bot:HasWeapon(it.SWEP)) then
					local id = it.Signature or it.ID or (type(k) == "string" and k or nil)
					local cost = mathFloor((it.Price or 9999) * discount)
					if id and cost > bestPrice and cost <= points
						and (not gm or not gm.HasItemStocks or gm:HasItemStocks(id)) then
						bestPrice = cost
						bestId = id
					end
				end
			end
			if bestId then
				return bestId
			end
		end

		-- 4. 拥有主武器后的次级战术消耗品：(a) PvE 自救包（开启 ZSDowned 时限 1 个） (b) 点数充足时购入手雷
		if hasNonStarter and not classic and not zEscape then
			if ZSDowned and (ZSDowned.Limit or 0) > 0 and (bot.ZSSelfRevives or 0) <= 0 then
				local minReserve = (isWaveActive == false) and 45 or 65
				if points >= minReserve then
					local id, it = lookupPointShop("selfrevive")
					if id and canAfford(id, it, 40) then
						return id
					end
				end
			end
			if points >= 85 and not SB.FindReadyGrenade(bot) then
				local id, it = lookupPointShop("grenade")
				if id and canAfford(id, it, 35) then
					return id
				end
			end
		end
	end

	return nil
end

---向后兼容的平铺参数入口（复用 `scratchShopCompatCtx`，零每调用表分配）。
---新调用方请优先使用 `SB.ChooseShopPurchaseFromContext(ctx)`。
---@param bot Player|nil
---@param role string|nil
---@param points number|nil
---@param wave number|nil
---@param hasDefenseCades boolean|nil
---@param hasDeployables boolean|nil
---@param itemsTable table|nil
---@param waveActive boolean|nil
---@return string|nil itemId
function SB.ChooseShopPurchase(bot, role, points, wave, hasDefenseCades, hasDeployables, itemsTable, waveActive)
	scratchShopCompatCtx.bot = bot
	scratchShopCompatCtx.role = role
	scratchShopCompatCtx.points = points
	scratchShopCompatCtx.wave = wave
	scratchShopCompatCtx.hasDefenseCades = hasDefenseCades
	scratchShopCompatCtx.hasDeployables = hasDeployables
	scratchShopCompatCtx.itemsTable = itemsTable
	scratchShopCompatCtx.waveActive = waveActive
	return SB.ChooseShopPurchaseFromContext(scratchShopCompatCtx)
end

---尝试在军火箱附近执行合法的 ZS 点数商店购买（遵守全部 ZS 校验）。
function SB.TryShopPurchase(bot, role)
	if D3bot.SurvivorRealEconomy == false then return false end
	if not IsValid(bot) then return false end
	if not (bot.NearArsenalCrate and bot:NearArsenalCrate()) then return false end
	if gamemode and gamemode.Call and gamemode.Call("PlayerCanPurchase", bot) == false then return false end

	local wc = D3bot.WorldCache
	local cades = wc and wc.GetBarricades and wc.GetBarricades() or {}
	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	local wave = (GAMEMODE and GAMEMODE.GetWave and GAMEMODE:GetWave()) or 1
	local points = (bot.GetPoints and bot:GetPoints()) or 0

	scratchShopCtx.bot = bot
	scratchShopCtx.role = role
	scratchShopCtx.points = points
	scratchShopCtx.wave = wave
	scratchShopCtx.hasDefenseCades = #cades > 0
	scratchShopCtx.hasDeployables = #deps > 0
	scratchShopCtx.itemsTable = nil
	scratchShopCtx.waveActive = nil
	local itemId = SB.ChooseShopPurchaseFromContext(scratchShopCtx)
	if not itemId then return false end

	if concommand and concommand.Run then
		concommand.Run(bot, "zs_pointsshopbuy", { tostring(itemId) })
		return true
	end
	bot:ConCommand("zs_pointsshopbuy " .. tostring(itemId))
	return true
end

---当 Bot 持有足够真实废料（`scrap`）时查找可升级主武器与最近最安全的重构台（`prop_remantler`）。
---@param bot Player
---@param enemies table|nil
---@param gasList table|nil
---@param swapApi table|nil Optional ZSWeaponSwap override for pure tests
---@return Entity|nil remantler
---@return Entity|nil weapon
---@return number distSqr
function SB.FindUpgradeTarget(bot, enemies, gasList, swapApi)
	if not IsValid(bot) or not bot.GetWeapons or not bot.GetAmmoCount then
		return nil, nil, math.huge
	end
	local scrap = bot:GetAmmoCount("scrap") or 0
	if scrap <= 0 then return nil, nil, math.huge end

	local swap = swapApi or ZSWeaponSwap
	local gm = GAMEMODE
	local weps = bot:GetWeapons()
	local bestWep, bestTier, bestCharge = nil, 99, math.huge

	for i = 1, #weps do
		local w = weps[i]
		if IsValid(w) then
			local cls = w:GetClass()
			if not isToolOrNonCombat(cls) and not STARTER_WEAPONS[cls] then
				local wtbl = (weapons and weapons.Get and weapons.Get(cls)) or w
				local maxClip = w.GetMaxClip1 and w:GetMaxClip1() or 0
				if maxClip > 0 and wtbl then
					local curTier = tonumber(wtbl.QualityTier) or 0
					local desiredTier = curTier + 1
					local upgradable = true
					if swap and swap.IsUpgradable then
						upgradable = swap.IsUpgradable(wtbl) == true
					else
						upgradable = curTier < 3
					end
					if upgradable then
						local charge = (swap and swap.GetUpgradeCharge) and swap.GetUpgradeCharge(wtbl, desiredTier) or 30
						if charge and charge > 0 and scrap >= charge then
							local alreadyOwned = false
							if gm and gm.GetWeaponClassOfQuality then
								local baseCls = (not wtbl.QualityTier) and cls or wtbl.BaseQuality
								local upgCls = gm:GetWeaponClassOfQuality(baseCls, desiredTier, wtbl.Branch)
								if upgCls and bot.HasWeapon and bot:HasWeapon(upgCls) then
									alreadyOwned = true
								elseif weapons and weapons.Get and upgCls and not weapons.Get(upgCls) then
									alreadyOwned = true
								end
							end
							if not alreadyOwned and (curTier < bestTier or (curTier == bestTier and charge < bestCharge)) then
								bestTier = curTier
								bestCharge = charge
								bestWep = w
							end
						end
					end
				end
			end
		end
	end

	if not IsValid(bestWep) then return nil, nil, math.huge end

	local wc = D3bot.WorldCache
	local deps = wc and wc.GetDeployables and wc.GetDeployables() or {}
	local botPos = bot:GetPos()
	local bestRem, bestCost, bestDistSqr = nil, math.huge, math.huge
	for i = 1, #deps do
		local ent = deps[i]
		if IsValid(ent) and ent:GetClass() == "prop_remantler" then
			local cost, d2 = SB.ScoreSupplyStationCost(botPos, ent:GetPos(), 1200, enemies, gasList)
			if cost < bestCost then
				bestCost = cost
				bestDistSqr = d2
				bestRem = ent
			end
		end
	end

	if not IsValid(bestRem) then return nil, nil, math.huge end
	return bestRem, bestWep, bestDistSqr
end

---在附近重构台（`prop_remantler`）执行合法的 `zs_upgrade`。
---@param bot Player
---@param targetWep Entity|nil
---@return boolean
function SB.TryRemantleUpgrade(bot, targetWep)
	if D3bot.SurvivorRealEconomy == false then return false end
	if not IsValid(bot) then return false end
	if not (bot.NearRemantler and bot:NearRemantler()) then return false end
	if IsValid(targetWep) and bot.GetActiveWeapon and bot:GetActiveWeapon() ~= targetWep and bot.SelectWeapon then
		bot:SelectWeapon(targetWep:GetClass())
	end
	if concommand and concommand.Run then
		concommand.Run(bot, "zs_upgrade", {})
		return true
	end
	bot:ConCommand("zs_upgrade")
	return true
end

---按小队分工选取合法的原生 `GM.StartLoadouts` 条目，规避 GMod 共享 SteamID64() 导致的 `GAMEMODE.CheckedOut` 冲突。
---@param role string
---@param startLoadouts table|nil
---@param hasDefenseObjects boolean
---@param randIndexFn function|nil
---@return table|nil loadout
function SB.ChooseInitialBotLoadout(role, startLoadouts, hasDefenseObjects, randIndexFn)
	if not startLoadouts or #startLoadouts == 0 then return nil end

	local function loadoutContains(list, needle)
		for i = 1, #list do
			if list[i] == needle then return true end
		end
		return false
	end

	if role == SB.ROLES.MEDIC then
		for i = 1, #startLoadouts do
			if loadoutContains(startLoadouts[i], "medkit") then
				return startLoadouts[i]
			end
		end
	elseif role == SB.ROLES.ENGINEER and hasDefenseObjects then
		for i = 1, #startLoadouts do
			if loadoutContains(startLoadouts[i], "crphmr") then
				return startLoadouts[i]
			end
		end
	end

	-- 突击手（或兜底）：优先标准枪械配装（跳过部署物/布雷/纯锤子包）
	local gunLoadouts = {}
	for i = 1, #startLoadouts do
		local entry = startLoadouts[i]
		if not loadoutContains(entry, "minelayer") and not loadoutContains(entry, "crphmr") and not loadoutContains(entry, "medkit") then
			gunLoadouts[#gunLoadouts + 1] = entry
		end
	end
	local pool = (#gunLoadouts > 0) and gunLoadouts or startLoadouts
	local idx = randIndexFn and randIndexFn(#pool) or math.random(#pool)
	idx = mathMax(1, mathMin(#pool, idx))
	return pool[idx]
end

---确保新出生的 Bot 每回合仅领取一次合法 Worth 初始装备（使用 `bot.D3bot_WorthCheckedOut` 独立标记）。
---@param bot Player
---@param role string|nil
---@return boolean granted
function SB.EnsureBotStartingLoadout(bot, role)
	if not IsValid(bot) or (bot.IsBot and not bot:IsBot()) then return false end
	if bot.D3bot_WorthCheckedOut then return false end
	local gm = GAMEMODE
	if not gm or gm.ZombieEscape or gm.StartingLoadout or gm.OverrideStartingWorth then
		bot.D3bot_WorthCheckedOut = true
		return false
	end
	if (gm.StartingWorth or 0) <= 0 or (gm.GetWave and gm:GetWave() >= 2) then
		bot.D3bot_WorthCheckedOut = true
		return false
	end

	-- 已持有真实战斗武器（如场景压测预装或先前已领取）
	local weps = bot.GetWeapons and bot:GetWeapons() or {}
	for i = 1, #weps do
		local w = weps[i]
		if IsValid(w) then
			local cls = w:GetClass()
			if not isToolOrNonCombat(cls) and cls ~= "weapon_zs_swissarmyknife" then
				bot.D3bot_WorthCheckedOut = true
				return false
			end
		end
	end

	local startLoadouts = gm.StartLoadouts
	if not startLoadouts or #startLoadouts == 0 or not FindStartingItem then
		return false
	end
	local wc = D3bot.WorldCache
	local hasDef = wc and ((wc.GetBarricades and #(wc.GetBarricades() or {}) > 0)
		or (wc.GetDeployables and #(wc.GetDeployables() or {}) > 0)) or false
	local loadout = SB.ChooseInitialBotLoadout(role or SB.GetBotRole(bot), startLoadouts, hasDef)
	if not loadout then return false end

	bot.D3bot_WorthCheckedOut = true
	local grantedAny = false
	for i = 1, #loadout do
		local tab = FindStartingItem(loadout[i])
		if tab then
			if tab.Callback then
				tab.Callback(bot)
				grantedAny = true
			elseif tab.SWEP then
				if bot.AddInventoryItem and bot:AddInventoryItem(tab.SWEP) then
					grantedAny = true
				else
					if bot.StripWeapon then bot:StripWeapon(tab.SWEP) end
					if bot.Give then bot:Give(tab.SWEP) end
					grantedAny = true
				end
			end
		end
	end
	if grantedAny and gamemode and gamemode.Call then
		gamemode.Call("RemoveDuplicateAmmo", bot)
	end
	return grantedAny
end

--------------------------------------------------------------------------------
