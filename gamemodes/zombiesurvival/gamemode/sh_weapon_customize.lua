--[[
    武器配件改造注册表与纯逻辑（共享）

    游戏内位置：靠近武器重组机按 E 打开重组界面 ->「武器改造」标签页
    文件位置：
        本文件    gamemode/sh_weapon_customize.lua    槽位/配件配置表、序列化、状态校验与武器应用
        关联      gamemode/sv_weapon_customize.lua    服务端鉴权与 NWString 同步
                  gamemode/vgui/pweaponcustomize.lua  ARC9 风格 3D 改造界面
                  gamemode/vgui/premantle.lua         重组机标签页宿主
    常改：
        武器槽位配置    CURATED_PROFILES              L279
        自动探测前缀    AUTO_SLOT_PREFIX_RULES        L696
        3D基准朝向提示  ALIGN_HINTS                   L1269
    区域：
        1 槽位与配件数据   2 序列化与解析   3 武器实例探测与校验   4 挂件/音效/倍率应用
]]

ZSWeaponCustomize = ZSWeaponCustomize or {}

if GM then
	GM.WeaponCustomize = ZSWeaponCustomize
elseif GAMEMODE then
	GAMEMODE.WeaponCustomize = ZSWeaponCustomize
end

-- ============================================================================
-- 1 槽位与配件数据
-- ============================================================================

local function buildM4Profile(withStats)
	local function m4Stats(tbl)
		return withStats and tbl or nil
	end
	return {
		{
			id = "sights",
			nameKey = "cust_slot_sights",
			icon = "optic",
			anchorElem = { "reflux", "sights_whocares", "tango", "acock", "reciever+++++++++" },
			options = {
				{
					id = "reflux",
					nameKey = "cust_opt_reflux",
					descKey = "cust_desc_reflux",
					icon = "optic_holo",
					elements = {
						"reflux", "reflux+", "reflux++", "reflux+++", "reflux++++",
						"reflux+++++", "reflux++++++", "reflux+++++++", "reflux++++++++",
					},
					default = true,
					magnification = 1.15,
					ironPos = { -7.63, -2, 1.5 },
					ironAng = { 0, -1.5, -1.23 },
				},
				{
					id = "sights_whocares",
					nameKey = "cust_opt_whocares",
					descKey = "cust_desc_whocares",
					icon = "optic_iron",
					elements = {
						"sights_whocares", "sights_whocares+", "sights_whocares++", "sights_whocares+++",
						"sights_whocares+++++", "sights_whocares++++++", "sights_whocares+++++++", "sights_whocares++++++++",
					},
					magnification = 1.0,
					ironPos = { -7.63, -2, 1.17 },
					ironAng = { 0, -1.5, -1.23 },
					stats = m4Stats({ adsTimeMult = 0.88, coneMaxMult = 0.96 }),
				},
				{
					id = "tango",
					nameKey = "cust_opt_tango",
					descKey = "cust_desc_tango",
					icon = "optic_scope",
					-- 跳过 tango+++++++ / tango++++++++（依赖不存在的 !tfa_rtmaterial）
					elements = {
						"tango", "tango+", "tango++", "tango+++", "tango+++++", "tango++++++",
					},
					magnification = 1.35,
					ironPos = { -7.55, -2.6, 1.21 },
					ironAng = { 0, -1.5, -1.23 },
					stats = m4Stats({ coneMinMult = 0.85, adsTimeMult = 1.15 }),
				},
				{
					id = "acock",
					nameKey = "cust_opt_acog",
					descKey = "cust_desc_acog",
					icon = "optic_scope",
					elements = { "acock", "acock+" },
					magnification = 1.25,
					ironPos = { -7.55, -2.4, 1.27 },
					ironAng = { 0, -1.5, -1.23 },
					stats = m4Stats({ coneMinMult = 0.90, adsTimeMult = 1.08 }),
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					magnification = 1.0,
					ironPos = { -7.63, -2, 2.38 },
					ironAng = { 0, -1.5, -1.23 },
					stats = m4Stats({ adsTimeMult = 0.82, walkSpeedMult = 1.03 }),
				},
			},
		},
		{
			id = "muzzle",
			nameKey = "cust_slot_muzzle",
			icon = "muzzle",
			anchorElem = { "sosilence+", "muzzlehui", "stvol" },
			options = {
				{
					id = "sosilence",
					nameKey = "cust_opt_silencer_std",
					descKey = "cust_desc_silencer_std",
					icon = "muzzle_silencer",
					elements = { "sosilence+" },
					default = true,
					silenced = true,
				},
				{
					id = "sosilence_heavy",
					nameKey = "cust_opt_silencer_heavy",
					descKey = "cust_desc_silencer_heavy",
					icon = "muzzle_silencer",
					elements = { "sosilence", "sosilence+", "sosilence++" },
					silenced = true,
					stats = m4Stats({ recoilMult = 0.86, coneMinMult = 0.90, adsTimeMult = 1.08, walkSpeedMult = 0.97, delayMult = 1.04 }),
				},
				{
					id = "muzzlehui",
					nameKey = "cust_opt_compensator",
					descKey = "cust_desc_compensator",
					icon = "muzzle_brake",
					elements = { "muzzlehui", "muzzlehui+", "muzzlehui++", "muzzlehui+++" },
					silenced = false,
					unsilencedSound = "Weapon_Pyatnadtsat.SingleHeavy",
					stats = m4Stats({ damageMult = 1.06, recoilMult = 0.80, coneMaxMult = 1.10 }),
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					silenced = false,
					unsilencedSound = "Weapon_Pyatnadtsat.SingleHeavy",
					stats = m4Stats({ delayMult = 0.96, adsTimeMult = 0.92, recoilMult = 1.12 }),
				},
			},
		},
		{
			id = "foregrip",
			nameKey = "cust_slot_foregrip",
			icon = "foregrip",
			anchorElem = { "foregrip_normal", "foregrip_skeleton", "foregrip_mark" },
			options = {
				{
					id = "foregrip_normal",
					nameKey = "cust_opt_foregrip_normal",
					descKey = "cust_desc_foregrip_normal",
					icon = "foregrip",
					elements = { "foregrip_normal", "foregrip_normal+" },
					default = true,
				},
				{
					id = "foregrip_skeleton",
					nameKey = "cust_opt_foregrip_skeleton",
					descKey = "cust_desc_foregrip_skeleton",
					icon = "foregrip",
					elements = {
						"foregrip_skeleton", "foregrip_skeleton+", "foregrip_skeleton++",
						"foregrip_skeleton+++", "foregrip_skeleton++++",
					},
					stats = m4Stats({ adsTimeMult = 0.88, walkSpeedMult = 1.03, recoilMult = 1.08 }),
				},
				{
					id = "foregrip_mark",
					nameKey = "cust_opt_foregrip_mark",
					descKey = "cust_desc_foregrip_mark",
					icon = "foregrip",
					elements = { "foregrip_mark", "foregrip_mark+" },
					stats = m4Stats({ coneMinMult = 0.85, recoilMult = 0.88, adsTimeMult = 1.12, walkSpeedMult = 0.97 }),
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					stats = m4Stats({ adsTimeMult = 0.90, recoilMult = 1.15, coneMaxMult = 1.10 }),
				},
			},
		},
		{
			id = "handguard",
			nameKey = "cust_slot_handguard",
			icon = "handguard",
			anchorElem = { "handle_magpul", "handle_skelet" },
			options = {
				{
					id = "handle_magpul",
					nameKey = "cust_opt_handguard_magpul",
					descKey = "cust_desc_handguard_magpul",
					icon = "handguard",
					elements = { "handle_magpul", "handle_magpul+", "handle_magpul++", "handle_magpul+++" },
					default = true,
				},
				{
					id = "handle_skelet",
					nameKey = "cust_opt_handguard_skelet",
					descKey = "cust_desc_handguard_skelet",
					icon = "handguard",
					elements = { "handle_skelet" },
					stats = m4Stats({ adsTimeMult = 0.90, walkSpeedMult = 1.04, delayMult = 0.96, recoilMult = 1.08 }),
				},
			},
		},
		{
			id = "stock",
			nameKey = "cust_slot_stock",
			icon = "stock",
			anchorElem = { "stock+++", "stock_mark", "stock++" },
			options = {
				{
					id = "stock_std",
					nameKey = "cust_opt_stock_std",
					descKey = "cust_desc_stock_std",
					icon = "stock",
					elements = { "stock+++", "stock++++", "stock+++++", "stock++++++", "stock+++++++", "stock++++++++" },
					default = true,
				},
				{
					id = "stock_mark",
					nameKey = "cust_opt_stock_mark",
					descKey = "cust_desc_stock_mark",
					icon = "stock",
					elements = { "stock_mark", "stock_mark+", "stock_mark++" },
					stats = m4Stats({ recoilMult = 0.84, coneMinMult = 0.88, adsTimeMult = 1.12, walkSpeedMult = 0.96 }),
				},
				{
					id = "none",
					nameKey = "cust_opt_stock_buffer",
					descKey = "cust_desc_stock_buffer",
					icon = "none",
					elements = {},
					stats = m4Stats({ walkSpeedMult = 1.07, adsTimeMult = 0.84, recoilMult = 1.24, coneMaxMult = 1.15 }),
				},
			},
		},
		{
			id = "tactical",
			nameKey = "cust_slot_tactical",
			icon = "tactical",
			anchorElem = { "lasersigmaedit+" },
			options = {
				{
					id = "laser",
					nameKey = "cust_opt_laser_red",
					descKey = "cust_desc_laser_red",
					icon = "tactical",
					elements = { "lasersigmaedit+", "laserbeam" },
					default = true,
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					stats = m4Stats({ adsTimeMult = 0.95, coneMaxMult = 1.18, coneMinMult = 1.06 }),
				},
			},
		},
	}
end

local CURATED_PROFILES = {
	["weapon_zs_m4"] = buildM4Profile(true),
	["weapon_zs_spm4"] = buildM4Profile(false),
	["weapon_zs_zem4"] = buildM4Profile(false),
	["weapon_zs_htf_amt"] = {
		{
			id = "sights",
			nameKey = "cust_slot_sights",
			icon = "optic",
			anchorElem = { "rumor", "slide_base++++" },
			options = {
				{
					id = "rumor",
					nameKey = "cust_opt_rumor",
					descKey = "cust_desc_rumor",
					icon = "optic_holo",
					elements = { "rumor", "rumor+", "rumor++", "rumor+++", "rumor++++", "red_dot" },
					default = true,
					magnification = 1.15,
					ironPos = { -6.05, -6.532, 2.2 },
					ironAng = { 0, 0, 0 },
				},
				{
					id = "none",
					nameKey = "cust_opt_iron_default",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					magnification = 1.0,
					ironPos = { -6.06, -0.784, 2.579 },
					ironAng = { 0.094, -0.08, -0.737 },
				},
			},
		},
		{
			id = "muzzle",
			nameKey = "cust_slot_muzzle",
			icon = "muzzle",
			anchorElem = { "sosilence", "slide_base++++++++" },
			options = {
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					default = true,
					silenced = false,
				},
				{
					id = "sosilence",
					nameKey = "cust_opt_silencer_std",
					descKey = "cust_desc_silencer_std",
					icon = "muzzle_silencer",
					elements = { "sosilence" },
					silenced = true,
				},
			},
		},
		{
			id = "tactical",
			nameKey = "cust_slot_tactical",
			icon = "tactical",
			anchorElem = { "lasers", "a_usm_base++++++" },
			options = {
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					default = true,
				},
				{
					id = "laser",
					nameKey = "cust_opt_laser_red",
					descKey = "cust_desc_laser_red",
					icon = "tactical",
					elements = { "lasers", "lasers+", "lasers++", "lasers+++" },
				},
			},
		},
	},
	["weapon_zs_peashooter"] = {
		{
			id = "sights",
			nameKey = "cust_slot_sights",
			icon = "optic",
			anchorElem = { "rumor", "slide_base++++" },
			options = {
				{
					id = "rumor",
					nameKey = "cust_opt_rumor",
					descKey = "cust_desc_rumor",
					icon = "optic_holo",
					elements = { "rumor", "rumor+", "rumor++", "rumor+++", "rumor++++", "red_dot" },
					default = true,
					magnification = 1.15,
					ironPos = { -6.05, -6.532, 2.2 },
					ironAng = { 0, 0, 0 },
				},
				{
					id = "none",
					nameKey = "cust_opt_iron_default",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					magnification = 1.0,
					ironPos = { -6.06, -0.784, 2.579 },
					ironAng = { 0.094, -0.08, -0.737 },
				},
			},
		},
		{
			id = "muzzle",
			nameKey = "cust_slot_muzzle",
			icon = "muzzle",
			anchorElem = { "sosilence", "slide_base++++++++" },
			options = {
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					default = true,
					silenced = false,
				},
				{
					id = "sosilence",
					nameKey = "cust_opt_silencer_std",
					descKey = "cust_desc_silencer_std",
					icon = "muzzle_silencer",
					elements = { "sosilence" },
					silenced = true,
				},
			},
		},
		{
			id = "tactical",
			nameKey = "cust_slot_tactical",
			icon = "tactical",
			anchorElem = { "lasersigmaedit+" },
			options = {
				{
					id = "laser",
					nameKey = "cust_opt_laser_red",
					descKey = "cust_desc_laser_red",
					icon = "tactical",
					elements = { "lasersigmaedit+", "laserbeam" },
					default = true,
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
				},
			},
		},
	},
	["weapon_zs_reaper"] = {
		{
			id = "sights",
			nameKey = "cust_slot_sights",
			icon = "optic",
			anchorElem = { "kalimatar", "pritsel", "ironas", "reciever+++++++" },
			options = {
				{
					id = "kalimatar",
					nameKey = "cust_opt_kalimatar",
					descKey = "cust_desc_kalimatar",
					icon = "optic_holo",
					elements = { "pritsel", "kalimatar", "kalimatar+" },
					default = true,
					magnification = 1.15,
					ironPos = { -8.641, -14, 2.4 },
					ironAng = { 0, 0, -2.429 },
				},
				{
					id = "iron",
					nameKey = "cust_opt_iron_default",
					descKey = "cust_desc_iron_default",
					icon = "optic_iron",
					elements = { "ironas", "ironas+", "ironas++", "ironas+++", "ironas++++", "ironas+++++", "ironas++++++" },
					magnification = 1.0,
					ironPos = { -8.641, -14, 3.09 },
					ironAng = { 0, 0, -2.429 },
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					magnification = 1.0,
					ironPos = { -8.641, -14, 4.9 },
					ironAng = { 0, 0, -2.429 },
				},
			},
		},
		{
			id = "muzzle",
			nameKey = "cust_slot_muzzle",
			icon = "muzzle",
			anchorElem = { "sosilence", "stvol" },
			options = {
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					default = true,
					silenced = false,
				},
				{
					id = "sosilence",
					nameKey = "cust_opt_silencer_std",
					descKey = "cust_desc_silencer_std",
					icon = "muzzle_silencer",
					elements = { "sosilence" },
					silenced = true,
				},
			},
		},
		{
			id = "magazine",
			nameKey = "cust_slot_magazine",
			icon = "magazine",
			anchorElem = { "magazine", "mag_extend" },
			options = {
				{
					id = "mag_std",
					nameKey = "cust_opt_mag_std",
					descKey = "cust_desc_mag_std",
					icon = "magazine",
					elements = { "magazine" },
					default = true,
				},
				{
					id = "mag_extend",
					nameKey = "cust_opt_mag_extend",
					descKey = "cust_desc_mag_extend",
					icon = "magazine",
					elements = { "mag_extend" },
				},
			},
		},
	},
	["weapon_zs_stubber"] = {
		{
			id = "sights",
			nameKey = "cust_slot_sights",
			icon = "optic",
			anchorElem = { "lutiscope+++", "lutiscope", "barrel++++" },
			options = {
				{
					id = "lutiscope",
					nameKey = "cust_opt_lutiscope",
					descKey = "cust_desc_lutiscope",
					icon = "optic_scope",
					elements = {
						"lutiscope", "lutiscope+", "lutiscope++", "lutiscope+++", "lutiscope++++",
						"lutiscope+++++", "lutiscope++++++", "lutiscope+++++++", "lutiscope++++++++",
						"lutiscope+++++++++", "lutiscope++++++++++",
					},
					default = true,
					magnification = 1.35,
					ironPos = { -7.198, -11.86, 2.747 },
					ironAng = { 0, 0, 0 },
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					disableScoped = true,
					magnification = 1.0,
					ironPos = { -7.198, -8, 3.65 },
					ironAng = { 0, 0, 0 },
				},
			},
		},
		{
			id = "muzzle",
			nameKey = "cust_slot_muzzle",
			icon = "muzzle",
			anchorElem = { "sosilence", "barrel" },
			options = {
				{
					id = "sosilence",
					nameKey = "cust_opt_silencer_std",
					descKey = "cust_desc_silencer_std",
					icon = "muzzle_silencer",
					elements = { "sosilence" },
					default = true,
					silenced = true,
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					silenced = false,
				},
			},
		},
	},
	["weapon_zs_htf_sg15"] = {
		{
			id = "tactical",
			nameKey = "cust_slot_tactical",
			icon = "tactical",
			anchorElem = { "lasersigmaedit+" },
			options = {
				{
					id = "laser",
					nameKey = "cust_opt_laser_red",
					descKey = "cust_desc_laser_red",
					icon = "tactical",
					elements = { "lasersigmaedit+", "laserbeam" },
					default = true,
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
				},
			},
		},
		{
			id = "magazine",
			nameKey = "cust_slot_magazine",
			icon = "magazine",
			anchorElem = { "mag", "mag_extend" },
			options = {
				{
					id = "mag_std",
					nameKey = "cust_opt_mag_std",
					descKey = "cust_desc_mag_std",
					icon = "magazine",
					elements = { "mag" },
					default = true,
				},
				{
					id = "mag_extend",
					nameKey = "cust_opt_mag_extend",
					descKey = "cust_desc_mag_extend",
					icon = "magazine",
					elements = { "mag_extend" },
				},
			},
		},
	},
	["weapon_zs_seditionist"] = {
		{
			id = "sights",
			nameKey = "cust_slot_sights",
			icon = "optic",
			anchorElem = { "scope", "back+" },
			options = {
				{
					id = "scope",
					nameKey = "cust_opt_scope_optic",
					descKey = "cust_desc_scope_optic",
					icon = "optic_scope",
					elements = { "scope", "scopeinnard", "scopeinnard+", "scopeinnard++" },
					default = true,
					magnification = 1.25,
					ironPos = { -6.36, 5, 1.6 },
					ironAng = { 0, 0, 0 },
				},
				{
					id = "none",
					nameKey = "cust_opt_iron_default",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
					magnification = 1.0,
					ironPos = { -6.36, 5, 2.85 },
					ironAng = { 0, 0, 0 },
				},
			},
		},
		{
			id = "tactical",
			nameKey = "cust_slot_tactical",
			icon = "tactical",
			anchorElem = { "laser", "laserbegins" },
			options = {
				{
					id = "laser",
					nameKey = "cust_opt_laser_red",
					descKey = "cust_desc_laser_red",
					icon = "tactical",
					elements = { "laser", "laserbeam", "laserbegins" },
					default = true,
				},
				{
					id = "none",
					nameKey = "cust_opt_none",
					descKey = "cust_desc_none",
					icon = "none",
					elements = {},
				},
			},
		},
	},
}

-- 自动探测兜底规则：未显式配置槽位的 SCK 武器，按前缀聚合含 active=false 或配件关键词的组
local AUTO_SLOT_PREFIX_RULES = {
	{ pattern = "^sights?", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "scope", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "optic", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "reflux", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "tango", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "acock", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "rumor", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "kalimatar", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "pritsel", icon = "optic", nameKey = "cust_slot_sights" },
	{ pattern = "silenc", icon = "muzzle", nameKey = "cust_slot_muzzle" },
	{ pattern = "muzzle", icon = "muzzle", nameKey = "cust_slot_muzzle" },
	{ pattern = "laser", icon = "tactical", nameKey = "cust_slot_tactical" },
	{ pattern = "foregrip", icon = "foregrip", nameKey = "cust_slot_foregrip" },
	{ pattern = "stock", icon = "stock", nameKey = "cust_slot_stock" },
	{ pattern = "mag_extend", icon = "magazine", nameKey = "cust_slot_magazine" },
}

local function matchAutoRule(prefix)
	local low = string.lower(prefix)
	for _, rule in ipairs(AUTO_SLOT_PREFIX_RULES) do
		if string.find(low, rule.pattern) then
			return rule
		end
	end
	return nil
end

-- ============================================================================
-- 2 序列化与解析（纯逻辑，可独立测试）
-- ============================================================================

---将槽位选择表序列化为确定性字符串（格式："slot1=opt1;slot2=opt2"）
---@param stateTbl table|nil
---@return string
function ZSWeaponCustomize.Serialize(stateTbl)
	if type(stateTbl) ~= "table" then return "" end

	local keys = {}
	for k, v in pairs(stateTbl) do
		if type(k) == "string" and type(v) == "string" and k ~= "" and v ~= "" then
			keys[#keys + 1] = k
		end
	end
	if #keys == 0 then return "" end

	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do
		local cleanK = string.gsub(k, "[;=]", "")
		local cleanV = string.gsub(stateTbl[k], "[;=]", "")
		if cleanK ~= "" and cleanV ~= "" then
			parts[#parts + 1] = cleanK .. "=" .. cleanV
		end
	end
	return table.concat(parts, ";")
end

---将序列化的字符串解析为槽位选择表
---@param str string|nil
---@return table
function ZSWeaponCustomize.Deserialize(str)
	local out = {}
	if type(str) ~= "string" or str == "" then return out end

	for entry in string.gmatch(str, "[^;]+") do
		local k, v = string.match(entry, "^([^=]+)=([^=]+)$")
		if k and v and k ~= "" and v ~= "" then
			out[k] = v
		end
	end
	return out
end

-- ============================================================================
-- 3 武器实例探测与校验
-- ============================================================================

local function getWeaponTable(wepOrClass)
	if wepOrClass and type(wepOrClass) ~= "string" and wepOrClass.GetClass and (not wepOrClass.IsValid or wepOrClass:IsValid()) then
		local cls = wepOrClass:GetClass()
		return (wepOrClass.GetTable and wepOrClass:GetTable()) or (weapons and weapons.Get(cls)), cls
	end
	if type(wepOrClass) == "table" then
		return wepOrClass, wepOrClass.ClassName
	end
	if type(wepOrClass) == "string" then
		return weapons and weapons.Get(wepOrClass) or nil, wepOrClass
	end
	return nil, nil
end

---解析武器对应的预设档案键名（支持品质派生 BaseQuality 与继承 Base）
---@param wepOrClass Entity|table|string
---@return string|nil
function ZSWeaponCustomize.ResolveProfileKey(wepOrClass)
	local wtbl, cls = getWeaponTable(wepOrClass)
	if cls and CURATED_PROFILES[cls] then
		return cls
	end
	if wtbl then
		if wtbl.BaseQuality and CURATED_PROFILES[wtbl.BaseQuality] then
			return wtbl.BaseQuality
		end
		if wtbl.Base and CURATED_PROFILES[wtbl.Base] then
			return wtbl.Base
		end
	end
	return nil
end

local function hasAnyElement(velems, elemList)
	if not velems or not elemList then return false end
	for _, name in ipairs(elemList) do
		if velems[name] ~= nil then
			return true
		end
	end
	return false
end

local function filterProfileForWeapon(profile, wtbl)
	local velems = wtbl and wtbl.VElements
	-- 服务端若无法读到仅客户端声明的 VElements，仅保留非切换分支武器；客户端按 VElements 精确过滤
	if not velems or next(velems) == nil then
		if wtbl and wtbl.Branch and wtbl.BaseQuality and CURATED_PROFILES[wtbl.BaseQuality] then
			-- 品质分支可能整套替换 VElements（如 M4 R1 三连发分支），无 VElements 表时保守放行非分支
			return {}
		end
		return profile
	end

	local out = {}
	for _, slot in ipairs(profile) do
		local validOpts = {}
		local hasNonEmptyMatch = false
		for _, opt in ipairs(slot.options) do
			if #opt.elements == 0 then
				validOpts[#validOpts + 1] = opt
			elseif hasAnyElement(velems, opt.elements) then
				validOpts[#validOpts + 1] = opt
				hasNonEmptyMatch = true
			end
		end
		if hasNonEmptyMatch and #validOpts >= 2 then
			local cloned = {
				id = slot.id,
				nameKey = slot.nameKey,
				icon = slot.icon,
				anchorElem = slot.anchorElem,
				options = validOpts,
			}
			out[#out + 1] = cloned
		end
	end
	return out
end

local function buildAutoSlotsForWeapon(wtbl)
	local velems = wtbl and wtbl.VElements
	if not velems or next(velems) == nil then return {} end

	local groups = {}
	local groupOrder = {}
	for elemName, elem in pairs(velems) do
		local prefix = string.match(elemName, "^(.-)%+*$") or elemName
		local grp = groups[prefix]
		if not grp then
			grp = { prefix = prefix, elements = {}, hasInactive = false, rule = matchAutoRule(prefix) }
			groups[prefix] = grp
			groupOrder[#groupOrder + 1] = grp
		end
		grp.elements[#grp.elements + 1] = elemName
		if elem and elem.active == false then
			grp.hasInactive = true
		end
	end

	table.sort(groupOrder, function(a, b) return a.prefix < b.prefix end)

	local slots = {}
	for _, grp in ipairs(groupOrder) do
		if grp.rule or grp.hasInactive then
			table.sort(grp.elements)
			local defaultOn = not grp.hasInactive
			slots[#slots + 1] = {
				id = "auto_" .. grp.prefix,
				nameKey = grp.rule and grp.rule.nameKey or nil,
				displayName = grp.prefix,
				icon = grp.rule and grp.rule.icon or "tactical",
				anchorElem = { grp.elements[1] },
				options = {
					{
						id = "on",
						nameKey = "cust_opt_equipped",
						descKey = "cust_desc_auto_on",
						icon = grp.rule and grp.rule.icon or "tactical",
						elements = grp.elements,
						default = defaultOn,
					},
					{
						id = "off",
						nameKey = "cust_opt_none",
						descKey = "cust_desc_none",
						icon = "none",
						elements = {},
						default = not defaultOn,
					},
				},
			}
		end
	end
	return slots
end

---获取指定武器可用的改造槽位列表
---@param wepOrClass Entity|table|string
---@return table
function ZSWeaponCustomize.GetSlots(wepOrClass)
	local wtbl = getWeaponTable(wepOrClass)
	local key = ZSWeaponCustomize.ResolveProfileKey(wepOrClass)
	if key then
		return filterProfileForWeapon(CURATED_PROFILES[key], wtbl)
	end
	return buildAutoSlotsForWeapon(wtbl)
end

---根据槽位定义与当前状态（缺省回退 default）计算各槽位最终选中的 option
---@param slots table
---@param stateTbl table|nil
---@return table<string, table>
function ZSWeaponCustomize.ResolveSelectedOptions(slots, stateTbl)
	local selected = {}
	stateTbl = stateTbl or {}

	for _, slot in ipairs(slots) do
		local chosenId = stateTbl[slot.id]
		local found = nil
		local fallback = nil

		for _, opt in ipairs(slot.options) do
			if opt.default and not fallback then
				fallback = opt
			end
			if chosenId and opt.id == chosenId then
				found = opt
				break
			end
		end

		selected[slot.id] = found or fallback or slot.options[1]
	end

	return selected
end

---计算当前状态对应的所有受控挂件 active 映射
---@param slots table
---@param stateTbl table|nil
---@return table<string, boolean>
function ZSWeaponCustomize.ComputeActiveMap(slots, stateTbl)
	local activeMap = {}
	local selected = ZSWeaponCustomize.ResolveSelectedOptions(slots, stateTbl)

	-- 先将同一槽位下所有选项关联的元素置 false，再开启选中项的元素
	for _, slot in ipairs(slots) do
		for _, opt in ipairs(slot.options) do
			for _, elemName in ipairs(opt.elements) do
				activeMap[elemName] = false
			end
		end
	end

	for _, slot in ipairs(slots) do
		local opt = selected[slot.id]
		if opt then
			for _, elemName in ipairs(opt.elements) do
				activeMap[elemName] = true
			end
		end
	end

	return activeMap
end

---校验武器、槽位与选项是否合法
---@param wepOrClass Entity|table|string
---@param slotId string
---@param optionId string
---@return boolean
function ZSWeaponCustomize.ValidateChoice(wepOrClass, slotId, optionId)
	if type(slotId) ~= "string" or type(optionId) ~= "string" then return false end
	local slots = ZSWeaponCustomize.GetSlots(wepOrClass)
	for _, slot in ipairs(slots) do
		if slot.id == slotId then
			for _, opt in ipairs(slot.options) do
				if opt.id == optionId then
					return true
				end
			end
			return false
		end
	end
	return false
end

-- ============================================================================
-- 4 挂件/音效/倍率应用
-- ============================================================================

local function applyActiveToElementTable(elemTbl, activeMap)
	if not elemTbl then return false end
	local changed = false
	for elemName, wantActive in pairs(activeMap) do
		local elem = elemTbl[elemName]
		if elem then
			local curActive = elem.active ~= false
			if curActive ~= wantActive then
				elem.active = wantActive
				changed = true
			end
		end
	end
	return changed
end

---将自定义配置应用到武器实体（同步更新 VElements/WElements、开火音效、瞄准倍率）
---@param wep Entity
---@param stateTbl table|nil
---@return boolean
function ZSWeaponCustomize.ApplyToWeapon(wep, stateTbl)
	if not wep or (wep.IsValid and not wep:IsValid()) then return false end

	local slots = ZSWeaponCustomize.GetSlots(wep)
	if #slots == 0 then return false end

	local hasState = stateTbl ~= nil and next(stateTbl) ~= nil
	local selected = ZSWeaponCustomize.ResolveSelectedOptions(slots, stateTbl)
	local activeMap = ZSWeaponCustomize.ComputeActiveMap(slots, stateTbl)

	local vChanged = applyActiveToElementTable(wep.VElements, activeMap)
	local wChanged = applyActiveToElementTable(wep.WElements, activeMap)

	-- 视模与世界模 ClientsideModel 按新 active 状态热建/释放
	if CLIENT and (vChanged or wChanged) then
		wep.vRenderOrder = nil
		wep.wRenderOrder = nil
		if wep.CreateModels then
			if wep.VElements then wep:CreateModels(wep.VElements) end
			if wep.WElements then wep:CreateModels(wep.WElements) end
		end
	end

	-- 枪口消音状态切换开火音效（先复制 Primary 表避免污染类原型）
	local muzzleOpt = selected["muzzle"]
	if muzzleOpt and wep.Primary then
		if wep._CustOrigPrimarySound == nil then
			wep._CustOrigPrimarySound = wep.Primary.Sound
		end
		if not wep._CustPrimaryCopied and table and table.Copy then
			wep.Primary = table.Copy(wep.Primary)
			wep._CustPrimaryCopied = true
		end
		if not hasState then
			wep.Primary.Sound = wep._CustOrigPrimarySound
		elseif muzzleOpt.silenced == true and wep.Primary.SilencedSound then
			wep.Primary.Sound = wep.Primary.SilencedSound
		elseif muzzleOpt.silenced == false and muzzleOpt.unsilencedSound then
			wep.Primary.Sound = muzzleOpt.unsilencedSound
		elseif muzzleOpt.silenced == false then
			wep.Primary.Sound = wep._CustOrigPrimarySound
		end
	end

	-- 瞄具光学倍率、开镜贴瞄位置与经典狙击遮罩同步（同样按实例隔离 IronSights 表）
	local sightOpt = selected["sights"]
	if sightOpt then
		if wep.Scoped ~= nil or wep._CustOrigScoped ~= nil then
			if wep._CustOrigScoped == nil then
				wep._CustOrigScoped = wep.Scoped
			end
			if not hasState then
				wep.Scoped = wep._CustOrigScoped
			elseif sightOpt.disableScoped then
				wep.Scoped = false
			else
				wep.Scoped = wep._CustOrigScoped
			end
		end

		if wep.IronSights then
			if wep._CustOrigMagnification == nil then
				wep._CustOrigMagnification = wep.IronSights.Magnification
			end
			if wep._CustOrigIronPos == nil then
				wep._CustOrigIronPos = wep.IronSights.Pos
			end
			if wep._CustOrigIronAng == nil then
				wep._CustOrigIronAng = wep.IronSights.Ang
			end
			if not wep._CustIronCopied and table and table.Copy then
				wep.IronSights = table.Copy(wep.IronSights)
				wep._CustIronCopied = true
			end

			if not hasState then
				wep.IronSights.Magnification = wep._CustOrigMagnification
				wep.IronSights.Pos = wep._CustOrigIronPos
				wep.IronSights.Ang = wep._CustOrigIronAng
			else
				if sightOpt.magnification then
					wep.IronSights.Magnification = sightOpt.magnification
				end
				if Vector and sightOpt.ironPos then
					wep.IronSights.Pos = Vector(sightOpt.ironPos[1], sightOpt.ironPos[2], sightOpt.ironPos[3])
				elseif sightOpt.ironPos then
					wep.IronSights.Pos = sightOpt.ironPos
				end
				if Angle and sightOpt.ironAng then
					wep.IronSights.Ang = Angle(sightOpt.ironAng[1], sightOpt.ironAng[2], sightOpt.ironAng[3])
				elseif sightOpt.ironAng then
					wep.IronSights.Ang = sightOpt.ironAng
				end
			end
			-- 清除 sh_sighting 缓存，保证倍率切换立竿见影
			wep._SightingCache = nil
		end
	end

	-- 若武器尚未实例化独立 Primary 表（前面枪口块未复制时），此处补一次复制再写伤害与射速
	if wep.Primary then
		if not wep._CustPrimaryCopied and table and table.Copy then
			wep.Primary = table.Copy(wep.Primary)
			wep._CustPrimaryCopied = true
		end
	end

	-- 配件属性乘数应用（先快病原厂数值，防止重复切换累乘误差；仅带 opt.stats 的武器生效）
	if not wep._CustOrigStats then
		wep._CustOrigStats = {
			Damage = wep.Primary and wep.Primary.Damage or nil,
			Delay = wep.Primary and wep.Primary.Delay or nil,
			ConeMin = wep.ConeMin,
			ConeMax = wep.ConeMax,
			RecoilUp = wep.RecoilUp,
			RecoilSide = wep.RecoilSide,
			AimDownSightsTime = wep.AimDownSightsTime,
			WalkSpeed = wep.WalkSpeed,
		}
	end

	local damageMult = 1
	local delayMult = 1
	local coneMinMult = 1
	local coneMaxMult = 1
	local recoilMult = 1
	local adsTimeMult = 1
	local walkSpeedMult = 1

	if hasState then
		for _, opt in pairs(selected) do
			local st = opt and opt.stats
			if st then
				if st.damageMult then damageMult = damageMult * st.damageMult end
				if st.delayMult then delayMult = delayMult * st.delayMult end
				if st.coneMinMult then coneMinMult = coneMinMult * st.coneMinMult end
				if st.coneMaxMult then coneMaxMult = coneMaxMult * st.coneMaxMult end
				if st.recoilMult then recoilMult = recoilMult * st.recoilMult end
				if st.adsTimeMult then adsTimeMult = adsTimeMult * st.adsTimeMult end
				if st.walkSpeedMult then walkSpeedMult = walkSpeedMult * st.walkSpeedMult end
			end
		end
	end

	local orig = wep._CustOrigStats
	if wep.Primary and orig.Damage then
		wep.Primary.Damage = orig.Damage * damageMult
	end
	if wep.Primary and orig.Delay then
		wep.Primary.Delay = orig.Delay * delayMult
	end
	if orig.ConeMin ~= nil then
		wep.ConeMin = orig.ConeMin * coneMinMult
	end
	if orig.ConeMax ~= nil then
		wep.ConeMax = orig.ConeMax * coneMaxMult
	end
	if orig.RecoilUp ~= nil then
		wep.RecoilUp = orig.RecoilUp * recoilMult
	end
	if orig.RecoilSide ~= nil then
		wep.RecoilSide = orig.RecoilSide * recoilMult
	end
	if orig.AimDownSightsTime ~= nil then
		wep.AimDownSightsTime = orig.AimDownSightsTime * adsTimeMult
	end
	if orig.WalkSpeed ~= nil then
		wep.WalkSpeed = orig.WalkSpeed * walkSpeedMult
	end

	return true
end

---获取武器配件预设存储键（同一基底及强化品质共享配件记忆）
---@param wepOrClass Entity|table|string
---@return string|nil
function ZSWeaponCustomize.GetPresetKey(wepOrClass)
	local key = ZSWeaponCustomize.ResolveProfileKey(wepOrClass)
	if key then return key end
	local wtbl, cls = getWeaponTable(wepOrClass)
	if wtbl and wtbl.BaseQuality then return wtbl.BaseQuality end
	return cls
end

if CLIENT then
	function ZSWeaponCustomize.SaveClientPreset(wepOrClass, stateTbl)
		if not (cookie and cookie.Set) then return end
		local key = ZSWeaponCustomize.GetPresetKey(wepOrClass)
		if not key or key == "" then return end
		cookie.Set("zs_cust_preset_" .. key, ZSWeaponCustomize.Serialize(stateTbl))
	end

	function ZSWeaponCustomize.LoadClientPreset(wepOrClass)
		if not (cookie and cookie.GetString) then return {} end
		local key = ZSWeaponCustomize.GetPresetKey(wepOrClass)
		if not key or key == "" then return {} end
		local raw = cookie.GetString("zs_cust_preset_" .. key, "")
		return ZSWeaponCustomize.Deserialize(raw)
	end
end

local STAT_DISPLAY_RULES = {
	-- higherIsGood=true 表示数值>1为增益（如伤害+6%）；inverseRate=true 表示周期<1为速度提升（如 Delay 0.96 -> 射速 +4%）
	{ field = "damageMult", labelKey = "cust_stat_damage", fallback = "Damage", higherIsGood = true },
	{ field = "delayMult", labelKey = "cust_stat_firerate", fallback = "Fire Rate", inversePct = true, higherIsGood = true },
	{ field = "recoilMult", labelKey = "cust_stat_recoil", fallback = "Recoil", higherIsGood = false },
	{ field = "coneMinMult", labelKey = "cust_stat_spread_min", fallback = "Min Spread", higherIsGood = false },
	{ field = "coneMaxMult", labelKey = "cust_stat_spread_max", fallback = "Max Spread", higherIsGood = false },
	{ field = "adsTimeMult", labelKey = "cust_stat_ads_speed", fallback = "ADS Speed", inversePct = true, higherIsGood = true },
	{ field = "walkSpeedMult", labelKey = "cust_stat_movespeed", fallback = "Mobility", higherIsGood = true },
}

---将单个配件选项的数值修饰格式化为正负属性标签列表（供底栏 InfoBar 与单元测试共用）
---@param opt table|nil
---@param resolveFn fun(key:string, fallback:string):string|nil
---@return table[]
function ZSWeaponCustomize.FormatOptionStats(opt, resolveFn)
	local items = {}
	if not opt or not opt.stats then return items end

	local getTxt = resolveFn or function(_k, fb) return fb end
	for _, rule in ipairs(STAT_DISPLAY_RULES) do
		local v = opt.stats[rule.field]
		if v and math.abs(v - 1) >= 0.005 then
			local pct
			if rule.inversePct then
				pct = math.floor((1 - v) * 100 + 0.5)
			else
				pct = math.floor((v - 1) * 100 + 0.5)
			end
			if pct ~= 0 then
				local sign = pct > 0 and "+" or ""
				local isPro = (pct > 0 and rule.higherIsGood) or (pct < 0 and not rule.higherIsGood)
				items[#items + 1] = {
					text = getTxt(rule.labelKey, rule.fallback) .. " " .. sign .. tostring(pct) .. "%",
					isPro = isPro,
				}
			end
		end
	end
	return items
end

local ALIGN_HINTS = {
	["weapon_zs_m4"] = { axisElem = "stvol" },
	["weapon_zs_spm4"] = { axisElem = "stvol" },
	["weapon_zs_zem4"] = { axisElem = "stvol" },
	["weapon_zs_reaper"] = { axisElem = "stvol" },
	["weapon_zs_stubber"] = { axisElem = "barrel" },
	["weapon_zs_htf_amt"] = { front = "slide_base++++++", back = "slide_base++", top = "slide_base++++", bottom = "a_usm_base+++++" },
	["weapon_zs_peashooter"] = { front = "slide_base++++++", back = "slide_base++", top = "slide_base++++", bottom = "a_usm_base+++++" },
	["weapon_zs_htf_sg15"] = { axisElem = "stvol" },
	["weapon_zs_seditionist"] = { front = "back+++++", back = "back", top = "back+", bottom = "laser" },
}

---获取武器 3D 预览水平摆正参照元素名
---@param wepOrClass Entity|table|string
---@return table|nil
function ZSWeaponCustomize.GetAlignHints(wepOrClass)
	local key = ZSWeaponCustomize.ResolveProfileKey(wepOrClass)
	if key and ALIGN_HINTS[key] then
		return ALIGN_HINTS[key]
	end
	return nil
end

---将给定状态直接应用到一个临时 WElements 表上（供 3D 预览面板使用）
---@param wepOrClass Entity|table|string
---@param welements table|nil
---@param stateTbl table|nil
---@return boolean
function ZSWeaponCustomize.ApplyToPreviewElements(wepOrClass, welements, stateTbl)
	if not welements then return false end
	local slots = ZSWeaponCustomize.GetSlots(wepOrClass)
	if #slots == 0 then return false end
	local activeMap = ZSWeaponCustomize.ComputeActiveMap(slots, stateTbl)
	return applyActiveToElementTable(welements, activeMap)
end
