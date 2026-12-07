-- ============================================================================
-- sv_zs_classtraits.lua — DEbot Dynamic 81-Class Registry & Trait System
-- Dynamically inspects GAMEMODE.ZombieClasses (deduplicating numeric vs string
-- keys) and weapons.GetStored at runtime so ALL vanilla + zombie_survival_change
-- + extrazombie classes work with zero hardcoded name typos.
-- Fixes the double wave-unlock bug (ZS pre-multiplies CLASS.Wave!).
-- Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

D3bot.ClassTraits = D3bot.ClassTraits or {}
local CT = D3bot.ClassTraits

CT._ByIndex = {}
CT._ByName = {}
CT._ByLowerName = {}
CT._All = {}
CT._Initialized = false
CT._LastClassCount = 0

local function lowerStr(s)
	return type(s) == "string" and string.lower(s) or ""
end

local function containsAny(haystack, patterns)
	if haystack == "" then return false end
	for i = 1, #patterns do
		if string.find(haystack, patterns[i], 1, true) then
			return true
		end
	end
	return false
end

---Build modular AI trait flags & combat scores for a zombie class table.
local function buildClassInfo(idx, cls)
	local name = cls.Name or tostring(idx)
	local lname = lowerStr(name)
	local swepName = cls.SWEP or ""
	local lswep = lowerStr(swepName)
	local swepTab = (weapons and weapons.GetStored and swepName ~= "") and weapons.GetStored(swepName) or nil

	local traits = {}

	-- Core archetype flags
	local isBoss = cls.Boss == true
	local isCrow = (lname == "crow" or lswep == "weapon_zs_crow")
	local isFleshCreeper = (lname == "flesh creeper" or lswep == "weapon_zs_fleshcreeper")
	local isCrab = (containsAny(lname, { "headcrab", "crab" }) and not isBoss)
		or (swepTab ~= nil and (swepTab.HitRecovery ~= nil or swepTab.SpitWindUp ~= nil) and not isBoss)
	local isBaby = containsAny(lname, { "gore child", "shadow child" }) and not containsAny(lname, { "giga" })

	if isCrab then traits.crab = true end
	if isCrow then traits.crow = true end
	if isFleshCreeper then traits.flesh_creeper = true end
	if isBoss then traits.boss_special = true end

	-- Mobility traits from SWEP metadata or class properties
	if swepTab then
		if swepTab.PounceVelocity then traits.pounce = true end
		if swepTab.GetClimbing or swepTab.ClimbSpeed or swepTab.CanClimb then traits.climb = true end
	end
	if containsAny(lname, { "fast zombie", "lacerator", "slingshot", "agile" }) then
		traits.pounce = true
		traits.climb = true
	end

	-- Hull size -> large_hull_duck & door_opener
	local hullHeight = 72
	local hullWidth = 32
	if cls.Hull and cls.Hull[2] then
		hullHeight = cls.Hull[2].z or 72
		hullWidth = math.max(math.abs(cls.Hull[2].x or 16), math.abs(cls.Hull[2].y or 16)) * 2
	end
	local modelScale = cls.ModelScale or 1
	local effectiveHeight = hullHeight * modelScale
	local effectiveWidth = hullWidth * modelScale

	if effectiveHeight > 78 or effectiveWidth > 42
		or containsAny(lname, { "ass kicker", "shit slapper", "doom crab", "extinction crab", "titan", "puke pus", "bonemesh", "tickle monster" }) then
		traits.large_hull_duck = true
	end
	if containsAny(lname, { "doom crab", "extinction crab" }) or (isBoss and effectiveWidth > 44) then
		traits.door_opener = true
	end

	-- Specific modular ability traits (tailored to zombie_survival_change's 75 classes)
	local rangedProfile = nil

	-- 0a. 3D flying Wisps (Wil O' Wisp / Cool Wisp)
	if lname == "wil o' wisp" or lname == "cool wisp"
		or containsAny(lswep, { "weapon_zs_special_wow", "weapon_zs_coolwisp" }) then
		traits.wisp_fly = true
	end

	-- 0b. Chem Burster (irreversible 2.1s suicide charge on IN_ATTACK)
	if containsAny(lname, { "chem burster" }) or containsAny(lswep, { "weapon_zs_burster" }) then
		traits.chem_burster = true
	end

	-- 0c. Charger (IN_ATTACK2 critical charge: 2.5x speed, 1.75s knockdown, 2x prop damage)
	if lname == "charger" or containsAny(lswep, { "lacerator_charging" }) then
		traits.charger_charge = true
		traits.pounce = nil
		traits.climb = nil
	end

	-- 0d. Poison Headcrab / Barbed Headcrab (IN_ATTACK2 ranged spit / bristle)
	if containsAny(lname, { "poison headcrab", "barbed headcrab" })
		or containsAny(lswep, { "poisonheadcrab", "barbedheadcrab" }) then
		traits.poison_spit_crab = true
		traits.ranged = true
	end

	-- 1. Ranged flesh / poison / frost / bone throwers (with real projectile velocities & ranges)
	if lname == "elder ghoul" or containsAny(lswep, { "weapon_zs_elderghoul" }) then
		traits.ghoul_poison = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 350, minRange = 110, maxRange = 430, cd = 3.2, antiCade = true }
	elseif lname == "noxious ghoul" or containsAny(lswep, { "weapon_zs_noxiousghoul" }) then
		traits.ghoul_poison = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 400, minRange = 110, maxRange = 480, cd = 3.2, antiCade = true }
	elseif lname == "frigid ghoul" or lname == "chilled ghoul" or lname == "frigid revenant"
		or containsAny(lswep, { "chilledghoul", "frigidrevenant" }) then
		traits.ghoul_poison = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 750, minRange = 140, maxRange = 760, cd = 3.2, antiCade = true }
	elseif lname == "ghoul" or containsAny(lswep, { "weapon_zs_ghoul" }) then
		traits.ghoul_poison = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 660, minRange = 140, maxRange = 680, cd = 3.2, antiCade = true }
	elseif lname == "vile bloated zombie" or containsAny(lswep, { "vilebloatedzombie" }) then
		traits.ghoul_poison = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 400, minRange = 110, maxRange = 480, cd = 3.8, antiCade = true }
	elseif lname == "wild poison zombie" or containsAny(lswep, { "wildpoisonzombie" }) then
		traits.ghoul_poison = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 420, minRange = 130, maxRange = 520, cd = 4.3, antiCade = true }
	elseif lname == "poison zombie" or containsAny(lswep, { "weapon_zs_poisonzombie" }) then
		traits.ghoul_poison = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 380, minRange = 130, maxRange = 470, cd = 4.3, antiCade = true }
	elseif lname == "bonemesh" or containsAny(lswep, { "weapon_zs_bonemesh" }) then
		traits.bonemesh_throw = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 600, minRange = 160, maxRange = 700, cd = 1.4, antiCade = true }
	elseif lname == "doom crab" or lname == "extinction crab"
		or containsAny(lswep, { "doomcrab", "extinctioncrab" }) then
		traits.crab_bone_throw = true
		traits.ranged_flesh = true
		traits.ranged = true
		rangedProfile = { speed = 600, minRange = 250, maxRange = 720, cd = 3.6, antiCade = true }
	end

	-- 2. Shade / Frost Shade rock/ice control + Shift shield (Death uses scythe, NOT shade_throw)
	if lname == "shade" or lname == "frost shade"
		or containsAny(lswep, { "weapon_zs_shade", "weapon_zs_frostshade" }) then
		traits.shade_throw = true
		traits.shade_shield = true
		traits.ranged = true
	end
	if lname == "death" or containsAny(lswep, { "weapon_zs_deathscythe" }) then
		traits.death_boss = true
		traits.boss_special = true
	end

	-- 3. Devourer & 噩梦屠夫 grapple hook (2150 u/s) + 噩梦屠夫 fast Shade Shield
	if containsAny(lname, { "devourer" }) or containsAny(lswep, { "devourer", "weapon_zs_butt_a" })
		or string.find(name, "噩梦屠夫", 1, true) then
		traits.devourer_grapple = true
		traits.ranged = true
		if containsAny(lswep, { "weapon_zs_butt_a" }) or string.find(name, "噩梦屠夫", 1, true) then
			traits.shade_shield = true
		end
	end

	-- 4. Giga Gore Child / Giga Shadow Child baby throwing + 150u knockdown cry
	if containsAny(lname, { "giga gore child", "giga shadow child" })
		or containsAny(lswep, { "gigagorechild", "gigashadowchild" }) then
		traits.giga_baby_throw = true
		traits.boss_special = true
	end

	-- 5. Puke Pus ranged 35-projectile vomit barrage (on IN_ATTACK, no melee!)
	if containsAny(lname, { "puke pus" }) or containsAny(lswep, { "weapon_zs_pukepus" }) then
		traits.pukepus_vomit = true
		traits.ranged = true
		traits.boss_special = true
	end

	-- 6. Howler (240u AoE fear/freeze + 50% DR + 80u ally battlecry on IN_ATTACK2)
	if lname == "howler" or containsAny(lswep, { "weapon_zs_howler" }) then
		traits.howler_howl = true
		traits.boss_special = true
	end

	-- 7. The Butcher (30s 4x attack speed bloodlust on IN_RELOAD)
	if lname == "the butcher" or containsAny(lswep, { "weapon_zs_butcherknifez" }) then
		traits.butcher_bloodlust = true
		traits.boss_special = true
	end

	-- 8. humantraitor (IN_RELOAD 6s invuln + 300u AOE ultimate, 120s CD — NOT disguise!)
	if containsAny(lname, { "humantraitor" }) or containsAny(lswep, { "weapon_zs_boss_longsword" }) then
		traits.humantraitor = true
	end

	-- 9. Wraith / Tormented Wraith (IN_SPEED slow-stealth; Tormented Wraith fast IN_ATTACK2 claw)
	if containsAny(lname, { "wraith" }) or containsAny(lswep, { "wraith" }) then
		traits.wraith_stealth = true
		if containsAny(lname, { "tormented" }) or containsAny(lswep, { "tormented" }) then
			traits.tormented_wraith = true
		end
	end

	-- 10. Iron Armor (server-triggered zs_ironarmor_skill honeycomb bullet shield)
	if containsAny(lname, { "iron armor" }) or containsAny(lswep, { "weapon_zs_ironarmor" }) then
		traits.iron_armor_shield = true
	end

	-- 11. Legacy/optional addon traits (kept harmlessly for external class packs)
	if lname == "tank" or containsAny(lswep, { "weapon_zs_tank" }) then
		traits.tank_rock = true
		traits.ranged = true
		traits.large_hull_duck = true
	end
	if containsAny(lname, { "undertaker" }) or containsAny(lswep, { "undertaker" }) then
		traits.undertaker_dart = true
		traits.ranged = true
	end
	if containsAny(lname, { "zombine" }) or containsAny(lswep, { "zombine" }) then
		traits.zombine_grenade = true
	end
	if containsAny(lname, { "disguisezombie", "disguise" }) or containsAny(lswep, { "disguise" }) then
		traits.disguise = true
	end

	-- 12. General heavy/boss flag for remaining non-Boss flagged heavy classes
	if containsAny(lname, { "nightmare", "tickle", "titan", "ass kicker", "shit slapper" }) then
		traits.boss_special = true
	end

	-- Compute dynamic barricade & chase weights from real CLASS.Attack or SWEP stats
	local speed = tonumber(cls.Speed) or 180
	local health = tonumber(cls.Health) or 100
	local meleeDmg = 25
	local propDmgBonus = 0
	if cls.Attack then
		meleeDmg = tonumber(cls.Attack.damage) or meleeDmg
		propDmgBonus = tonumber(cls.Attack.damage_vs_props) or propDmgBonus
	elseif swepTab then
		meleeDmg = tonumber(swepTab.MeleeDamage) or tonumber(swepTab.Primary and swepTab.Primary.Damage) or meleeDmg
		propDmgBonus = tonumber(swepTab.MeleeDamageVsProps) or 0
	end

	local barricadeWeight = math.max(5, meleeDmg * 1.4 + propDmgBonus * 3.0 + math.min(health, 600) * 0.05)
	if containsAny(lname, { "gore blaster", "noxious", "charging", "charger", "elder ghoul", "poison zombie", "super zombie", "bloated", "zombine", "iron armor", "titan" }) then
		barricadeWeight = barricadeWeight + 40
	end
	if isFleshCreeper then
		barricadeWeight = 5
	end

	local chaseWeight = math.max(5, (speed - 120) * 0.8 + (traits.pounce and 35 or 0) + (traits.climb and 25 or 0))
	if containsAny(lname, { "fast zombie", "lacerator", "slingshot", "wraith", "agile", "frigid revenant", "cool wisp", "painful skeletons", "disguise" }) then
		chaseWeight = chaseWeight + 35
	end
	if isFleshCreeper then
		chaseWeight = 5
	end

	local balancedWeight = math.max(10, (barricadeWeight + chaseWeight) * 0.5)

	return {
		Index = cls.Index or idx,
		Name = name,
		Table = cls,
		Boss = isBoss,
		Hidden = cls.Hidden == true,
		Disabled = cls.Disabled == true,
		Locked = cls.Locked == true,
		IsCrab = isCrab,
		IsCrow = isCrow,
		IsFleshCreeper = isFleshCreeper,
		IsBaby = isBaby,
		Speed = speed,
		Health = health,
		HullHeight = effectiveHeight,
		HullWidth = effectiveWidth,
		WeaponClass = swepName,
		Traits = traits,
		RangedProfile = rangedProfile,
		BarricadeWeight = barricadeWeight,
		ChaseWeight = chaseWeight,
		BalancedWeight = balancedWeight,
	}
end

---Rebuild the class trait registry from GAMEMODE.ZombieClasses (deduplicating numeric vs string keys).
function CT.Refresh()
	local gm = GAMEMODE
	if not gm or not gm.ZombieClasses then return end

	local byIndex = {}
	local byName = {}
	local byLowerName = {}
	local all = {}
	local seenTables = {}

	-- Pass 1: Numeric keys first (canonical ordered list in ZS)
	for k, cls in pairs(gm.ZombieClasses) do
		if type(k) == "number" and type(cls) == "table" and not seenTables[cls] then
			seenTables[cls] = true
			local info = buildClassInfo(k, cls)
			byIndex[info.Index] = info
			byName[info.Name] = info
			byLowerName[lowerStr(info.Name)] = info
			all[#all + 1] = info
		end
	end

	-- Pass 2: Any string-only registered classes not present under numeric keys
	for k, cls in pairs(gm.ZombieClasses) do
		if type(k) == "string" and type(cls) == "table" and not seenTables[cls] then
			seenTables[cls] = true
			local idx = cls.Index or (#all + 1)
			local info = buildClassInfo(idx, cls)
			byIndex[info.Index] = info
			byName[info.Name] = info
			byName[k] = info
			byLowerName[lowerStr(info.Name)] = info
			byLowerName[lowerStr(k)] = info
			all[#all + 1] = info
		end
	end

	table.sort(all, function(a, b)
		return (a.Index or 9999) < (b.Index or 9999)
	end)

	CT._ByIndex = byIndex
	CT._ByName = byName
	CT._ByLowerName = byLowerName
	CT._All = all
	CT._Initialized = true
	CT._LastClassCount = #all
end

local function ensureInitialized()
	local gm = GAMEMODE
	if not gm or not gm.ZombieClasses then return false end
	if not CT._Initialized or CT._LastClassCount == 0 then
		CT.Refresh()
	end
	return CT._Initialized
end

---Get metadata & traits for a zombie class by numeric index or name string.
---@param classIndexOrName number|string|table|nil
---@return table|nil
function CT.GetClassInfo(classIndexOrName)
	if not classIndexOrName then return nil end
	if not ensureInitialized() then return nil end

	local t = type(classIndexOrName)
	if t == "number" then
		return CT._ByIndex[classIndexOrName]
	elseif t == "string" then
		return CT._ByName[classIndexOrName] or CT._ByLowerName[lowerStr(classIndexOrName)]
	elseif t == "table" then
		if classIndexOrName.Index and CT._ByIndex[classIndexOrName.Index] then
			return CT._ByIndex[classIndexOrName.Index]
		end
		if classIndexOrName.Name then
			return CT._ByName[classIndexOrName.Name] or CT._ByLowerName[lowerStr(classIndexOrName.Name)]
		end
	end
	return nil
end

---Get ClassInfo for a bot player's current zombie class.
---@param bot GPlayer
---@return table|nil
function CT.GetBotClassInfo(bot)
	if not IsValid(bot) then return nil end
	if bot.GetZombieClass then
		local info = CT.GetClassInfo(bot:GetZombieClass())
		if info then return info end
	end
	if bot.GetZombieClassTable then
		local cls = bot:GetZombieClassTable()
		if cls then return CT.GetClassInfo(cls) end
	end
	return nil
end

---Check if a class (index, name, or bot player) has a given modular trait.
---@param target any
---@param trait string
---@return boolean
function CT.HasTrait(target, trait)
	if not target or not trait then return false end
	local info
	if type(target) == "Player" or (type(target) == "table" and target.GetZombieClass) then
		info = CT.GetBotClassInfo(target)
	else
		info = CT.GetClassInfo(target)
	end
	return info ~= nil and info.Traits[trait] == true
end

---Get numeric class index by class name (case-insensitive fallback).
---@param name string
---@return number|nil
function CT.GetIndexByName(name)
	local info = CT.GetClassInfo(name)
	return info and info.Index or nil
end

---Get Flesh Creeper class index.
---@return number|nil
function CT.GetFleshCreeperIndex()
	local info = CT.GetClassInfo("Flesh Creeper")
	return info and info.Index or nil
end

---Returns true if the class is a boss class.
---@param classIndexOrName number|string|table
---@return boolean
function CT.IsBoss(classIndexOrName)
	local info = CT.GetClassInfo(classIndexOrName)
	return info ~= nil and info.Boss == true
end

---Check if a zombie class is currently unlocked.
---Fixes the legacy double wave-unlock bug: ZS already pre-multiplies CLASS.Wave
---inside GM:RegisterZombieClass, so we NEVER multiply by maxWave again!
---@param classIndexOrName number|string|table
---@return boolean
function CT.IsUnlocked(classIndexOrName)
	local info = CT.GetClassInfo(classIndexOrName)
	if not info then return false end
	local cls = info.Table
	if not cls then return false end

	local gm = GAMEMODE
	-- Prefer ZS's authoritative unlock function when available.
	if gm and gm.IsClassUnlocked then
		local ok, unlocked = pcall(gm.IsClassUnlocked, gm, info.Name)
		if ok and unlocked ~= nil then
			return unlocked == true
		end
	end

	if cls.Locked then return false end
	if cls.Unlocked then return true end
	if cls.Boss then return true end

	local currentWave = (gm and gm.GetWave) and gm:GetWave() or 1
	local waveReq = cls.Wave
	if waveReq == nil then
		return true
	end

	-- Note: In ZS, cls.Wave is already stored as an integer wave number (e.g. 0, 1, 2, 3, 4, 5, 6),
	-- NOT a fraction. Never multiply by maxWave.
	if waveReq <= currentWave then
		return true
	end

	-- During intermission, ZS previews next wave classes
	if gm and gm.GetWaveActive and not gm:GetWaveActive() and (currentWave + 1) >= waveReq then
		return true
	end

	return false
end

---Returns true if a class is eligible for regular zombie bots (not boss, hidden, disabled, Crow, Initial Dead, etc.).
local function isEligibleRegularClass(info, excludeFleshCreeper)
	if not info or not info.Table then return false end
	local cls = info.Table
	if info.Boss or cls.Boss then return false end
	if info.Hidden or cls.Hidden then return false end
	if info.Disabled or cls.Disabled then return false end
	if cls.Locked then return false end
	if info.IsCrow or info.IsBaby then return false end

	local lname = lowerStr(info.Name)
	if lname == "crow" or lname == "initial dead" or lname == "zombie torso" or lname == "zombie legs" then
		return false
	end
	if excludeFleshCreeper and info.IsFleshCreeper then
		return false
	end
	return CT.IsUnlocked(info.Index)
end

---Get all unlocked regular (non-boss, non-hidden, non-disabled, non-Crow, non-Initial Dead) zombie class tables.
---@param excludeFleshCreeper boolean|nil
---@return table[] Array of GAMEMODE.ZombieClasses entries
function CT.GetUnlockedRegularClasses(excludeFleshCreeper)
	if not ensureInitialized() then return {} end

	local out = {}
	for i = 1, #CT._All do
		local info = CT._All[i]
		if isEligibleRegularClass(info, excludeFleshCreeper) then
			out[#out + 1] = info.Table
		end
	end
	return out
end

---Pick a weighted unlocked regular zombie class for the requested tactical mode.
---@param mode string|nil "barricade" | "chase" | "balanced" (default "balanced")
---@param excludeFleshCreeper boolean|nil
---@return table|nil zombieClassTable
function CT.PickWeightedClass(mode, excludeFleshCreeper)
	if not ensureInitialized() then return nil end
	mode = mode or "balanced"

	local candidates = {}
	local totalWeight = 0

	for i = 1, #CT._All do
		local info = CT._All[i]
		if isEligibleRegularClass(info, excludeFleshCreeper) then
			local w
			if mode == "barricade" then
				w = info.BarricadeWeight
			elseif mode == "chase" then
				w = info.ChaseWeight
			else
				w = info.BalancedWeight
			end
			w = math.max(1, w or 10)
			totalWeight = totalWeight + w
			candidates[#candidates + 1] = { cls = info.Table, weight = w }
		end
	end

	if #candidates == 0 then
		local gm = GAMEMODE
		if gm and gm.ZombieClasses and gm.DefaultZombieClass then
			return gm.ZombieClasses[gm.DefaultZombieClass]
		end
		return nil
	end

	local roll = math.random() * totalWeight
	local acc = 0
	for i = 1, #candidates do
		acc = acc + candidates[i].weight
		if roll <= acc then
			return candidates[i].cls
		end
	end

	return candidates[#candidates].cls
end

if hook and hook.Add then
	local hookPrefix = (D3bot.BotHooksId or "D3bot") .. "_ClassTraits_"
	hook.Add("InitPostEntity", hookPrefix .. "Init", function()
		CT.Refresh()
	end)
	hook.Add("PreRestartRound", hookPrefix .. "Restart", function()
		CT.Refresh()
	end)
end
