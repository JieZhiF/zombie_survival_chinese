-- ============================================================================
-- sh_debugregistry.lua — ZS 调试选项总表（调试信息单一数据源 / Single Source of Truth）
-- ============================================================================
-- [作用]
--   把原本散落在各个模块里的调试开关（ConVar）、调试命令（ConCommand）
--   集中登记到一张表里，统一附带：分类、所属端（client/server）、
--   取值类型与范围、中英文名称、中英文详细描述、来源文件。
--   调试菜单（!debugmenu / zs_debugmenu）与 `zs_debug_dump` 全部从本表读取，
--   新增调试项只需在此处加一条，界面与导出会自动出现。
--
-- [登记方式]
--   开关型（ConVar）：
--     {
--       id       = "唯一ID",
--       realm    = "client" | "server",   -- 该 ConVar 属于哪一端
--       kind     = "bool" | "int" | "float", -- 取值类型
--       cvar     = "控制台变量名",
--       default  = "默认值（字符串）",
--       min/max  = 数字（仅 kind == "int" | "float" 时需要）,
--       category = 分类ID（见 ZS_DEBUG.Categories）,
--       name     = { zh = "中文名", en = "English name" },
--       desc     = { zh = "中文描述", en = "English description" },
--       source   = "定义该 ConVar 的文件（便于回溯）",
--       danger   = true,                  -- 可选：改动有风险/会影响其他玩家时标注
--     }
--
--   命令型（ConCommand）：
--     {
--       id       = "唯一ID",
--       realm    = "client" | "server",   -- 命令必须在哪一端执行
--       kind     = "action",
--       command  = "要执行的 ConCommand 名",
--       category = "tools",
--       name/desc/source 同上,
--       danger   = true,                  -- 可选
--     }
--
-- [注意]
--   本文件为纯数据表，服务端与客户端都会加载（由 shared.lua include）。
--   不要在延迟回调（timer/hook/concommand）里引用全局 GM，用 GAMEMODE。
-- ============================================================================

-- ============================================================================
-- ZS_OPTION —— 选项描述符 seam（设置面板 × 调试镜像的单一数据源）
-- ============================================================================
-- [作用]
--   一个设置 = 一个 convar 键 = 一条描述符。选项面板（vgui/poptions.lua）的行与
--   调试菜单（ZS_DEBUG.Options）的设置镜像都从这里推导，不再各自手抄：
--   * 读写：默认适配到 convar（Read/Write），下拉行不再手写成对闭包；
--   * 镜像：debug = 调试菜单镜像条目的 realm/kind/default/min/max/enum 事实来源。
--
-- [interface]
--   ZS_OPTION.Get(key)          取描述符
--   ZS_OPTION.Bind(row)         面板行 → 补全 type/label/convar/min/max/decimals/choices/读写闭包
--   ZS_OPTION.Read(key) / ZS_OPTION.Write(key, value)   默认读写适配（convar）
--
-- [显式 adapter（非 convar 类设置）]
--   描述符覆盖不到的行在 poptions.lua 里以 `adapter = true` 显式保留原样并注明原因：
--   名片选择（zs_namecard，需网络上报鉴权）、默认团队（zs_alwaysspawnmenu + zs_lastspawnchoice
--   复合语义）、环境音乐集（zs_beatset_*，读 GAMEMODE 状态）、
--   颜色四元组行（r/g/b/a 各自一键）与字体行。
-- ============================================================================
ZS_OPTION = ZS_OPTION or {}
ZS_OPTION_DESCRIPTORS = {
	["zs_alwaysshownails"] = {
		kind = "checkbox", label = "Option_AlwaysShowNailHealth" },
	["zs_drawxp"] = {
		kind = "checkbox", label = "Option_ShowXP" },
	["zs_nofloatingscore"] = {
		kind = "checkbox", label = "Option_NoFloatingScore" },
	["zs_hidepacks"] = {
		kind = "checkbox", label = "Option_HideWeaponAndPack" },
	["zs_showfriends"] = {
		kind = "checkbox", label = "Option_NoFriendOpacity" },
	["zs_postprocessing"] = {
		kind = "checkbox", label = "Option_EnablePostProcessing" },
	["zs_filmgrain"] = {
		kind = "checkbox", label = "Option_EnableFilmGrain" },
	["zs_colormod"] = {
		kind = "checkbox", label = "Option_EnableColorMod" },
	["zs_drawpainflash"] = {
		kind = "checkbox", label = "Option_EnableHumanHealthFlash" },
	["zs_fonteffects"] = {
		kind = "checkbox", label = "Option_EnableFontEffects" },
	["zs_auras"] = {
		kind = "checkbox", label = "Option_EnableHealthAura" },
	["zs_damagefloaters"] = {
		kind = "checkbox", label = "Option_EnableDamageIndicators" },
	["zs_movementviewroll"] = {
		kind = "checkbox", label = "Option_EnableMovementViewRoll" },
	["zs_messagebeaconshow"] = {
		kind = "checkbox", label = "Option_EnableMessageBeaconVisibility" },
	["zs_filmmode"] = {
		kind = "checkbox", label = "Option_FilmMode" },
	["zs_hideviewmodels"] = {
		kind = "checkbox", label = "Option_HideViewModels" },
	["zs_damagefloaterswalls"] = {
		kind = "checkbox", label = "Option_DamageFloatersWalls" },
	["zs_nailplacer_ghostmode"] = {
		kind = "checkbox", label = "Option_GhostMode" },
	["zs_tpik"] = {
		kind = "checkbox", label = "Option_EnableTPIK" },
	["zs_interfacesize"] = {
		kind = "slider", label = "Option_InterfaceHUDScale", min = 0.7, max = 1.6, decimals = 1 },
	["zs_ironsightzoom"] = {
		kind = "slider", label = "Option_IronsightZoom", min = 0, max = 1, decimals = 2 },
	["zs_filmgrainopacity"] = {
		kind = "slider", label = "Option_FilmGrain", min = 0, max = 255, decimals = 0 },
	["zs_transparencyradius"] = {
		kind = "slider", label = "Option_TransparencyRadius", min = 0, max = 8192, decimals = 0 },
	["zs_transparencyradius3p"] = {
		kind = "slider", label = "Option_ThirdPersonTransparencyRadius", min = 0, max = 8192, decimals = 0 },
	["zs_weaponhudmode"] = {
		kind = "combo", label = "Option_WeaponHUDDisplay", choices = { { text = "Option_3DDisplay", value = 0 }, { text = "Option_2DDisplay", value = 1 }, { text = "Option_AllDisplay", value = 2 } } },
	["zs_healthtargetdisplay"] = {
		kind = "combo", label = "Option_HumanHealthDisplay", choices = { { text = "Option_PercentageHealth", value = 0 }, { text = "Option_NumericHealth", value = 1 } } },
	["zs_downmarker"] = {
		kind = "combo", label = "Option_DownedMarker", choices = { { text = "Option_DownedMarkerOff", value = 0 }, { text = "Option_DownedMarkerVisible", value = 1 }, { text = "Option_DownedMarkerWallhack", value = 2 } } },
	["zs_beats"] = {
		kind = "checkbox", label = "Option_EnableAmbientMusic" },
	["zs_playmusic"] = {
		kind = "checkbox", label = "Option_EnableLastManMusic" },
	["zs_beatsvolume"] = {
		kind = "slider", label = "Option_MusicVolume", min = 0, max = 100, decimals = 0 },
	["zs_ironsightscrosshair"] = {
		kind = "checkbox", label = "Option_DrawCrosshairOnAim" },
	["zs_nocrosshairrotate"] = {
		kind = "checkbox", label = "Option_DisableCrosshairRotate" },
	["zs_crosshair_cicrle"] = {
		kind = "checkbox", label = "Option_Usecirclecrosshair" },
	["zsw_enable_cooldown"] = {
		kind = "checkbox", label = "Option_zsw_Cooldown_Enable" },
	["zsw_enable_hud"] = {
		kind = "checkbox", label = "Option_zsw_enable_hud" },
	["zsw_enable_rts_hud"] = {
		kind = "checkbox", label = "Option_zsw_rts_hud" },
	["zsw_crosshair_mode"] = {
		kind = "checkbox", label = "Option_zsw_crosshair_mode" },
	["zs_crosshairlines"] = {
		kind = "slider", label = "Option_CrosshairLineCount", min = 2, max = 8, decimals = 0 },
	["zs_crosshairoffset"] = {
		kind = "slider", label = "Option_CrosshairAngleOffset", min = 0, max = 90, decimals = 0 },
	["zs_crosshairthickness"] = {
		kind = "slider", label = "Option_CrosshairThickness", min = 0.5, max = 2, decimals = 1 },
	-- ===== CS2 风格准星（2026-09 重做版口径；绘制见 cl_crosshair.lua）=====
	["zs_xh_style"] = {
		kind = "combo", label = "Option_CS2XH_Style", choices = {
			{ text = "Option_CS2XH_Style0", value = 0 },
			{ text = "Option_CS2XH_Style1", value = 1 },
			{ text = "Option_CS2XH_Style2", value = 2 },
			{ text = "Option_CS2XH_Style3", value = 3 },
			{ text = "Option_CS2XH_Style4", value = 4 },
			{ text = "Option_CS2XH_Style5", value = 5 },
			{ text = "Option_CS2XH_Style6", value = 6 },
			{ text = "Option_CS2XH_Style7", value = 7 },
			{ text = "Option_CS2XH_Style8", value = 8 },
			{ text = "Option_CS2XH_Style9", value = 9 },
		} },
	["zs_xh_length"] = {
		kind = "slider", label = "Option_CS2XH_Length", min = 0, max = 255, decimals = 0 },
	["zs_xh_gap"] = {
		kind = "slider", label = "Option_CS2XH_Gap", min = -10, max = 128, decimals = 0 },
	["zs_xh_thickness"] = {
		kind = "slider", label = "Option_CS2XH_Thickness", min = 0, max = 32, decimals = 0 },
	["zs_xh_dot"] = {
		kind = "checkbox", label = "Option_CS2XH_Dot" },
	["zs_xh_t"] = {
		kind = "checkbox", label = "Option_CS2XH_T" },
	["zs_xh_outline"] = {
		kind = "combo", label = "Option_CS2XH_Outline", choices = {
			{ text = "Option_CS2XH_Outline0", value = 0 },
			{ text = "Option_CS2XH_Outline1", value = 1 },
			{ text = "Option_CS2XH_Outline2", value = 2 },
		} },
	["zs_xh_screenheight"] = {
		kind = "slider", label = "Option_CS2XH_ScreenHeight", min = 240, max = 4320, decimals = 0 },
	["zs_xh_dynamic_spread_limit"] = {
		kind = "slider", label = "Option_CS2XH_SpreadLimit", min = 0, max = 255, decimals = 0 },
	["zs_xh_dynamic_splitdist"] = {
		kind = "slider", label = "Option_CS2XH_SplitDist", min = 0, max = 127, decimals = 0 },
	["zs_xh_dynamic_splitalpha_innermod"] = {
		kind = "slider", label = "Option_CS2XH_InnerAlpha", min = 0, max = 1, decimals = 2 },
	["zs_xh_dynamic_splitalpha_outermod"] = {
		kind = "slider", label = "Option_CS2XH_OuterAlpha", min = 0.3, max = 1, decimals = 2 },
	["zs_xh_dynamic_maxdist_splitratio"] = {
		kind = "slider", label = "Option_CS2XH_SplitRatio", min = 0, max = 1, decimals = 2 },
	["zs_xh_sniper_width"] = {
		kind = "slider", label = "Option_CS2XH_SniperWidth", min = 0, max = 20, decimals = 0 },
	["mat_specular"] = {
		kind = "checkbox", label = "Option_ReflectObjects" },
	["r_eyes"] = {
		kind = "checkbox", label = "Option_CharacterEyes" },
	["r_eyemove"] = {
		kind = "checkbox", label = "Option_FixCharacterEyes" },
	["cl_drawownshadow"] = {
		kind = "checkbox", label = "Option_ShowOwnShadow" },
	["mat_reduceparticles"] = {
		kind = "checkbox", label = "Option_ReduceEffects" },
	["zs_weapon_fx_mode"] = {
		kind = "combo", label = "Option_WeaponFXMode", choices = {
			{ text = "Option_WeaponFXMode_ARC9", value = 0 },
			{ text = "Option_WeaponFXMode_Vanilla", value = 1 },
			{ text = "Option_WeaponFXMode_Disabled", value = 2 },
		} },
	["r_WaterDrawReflection"] = {
		kind = "checkbox", label = "Option_ShowWaterReflection" },
	["r_WaterDrawRefraction"] = {
		kind = "checkbox", label = "Option_ShowWaterRefraction" },
	["violence_ablood"] = {
		kind = "checkbox", label = "Option_ShowZombieBlood" },
	["violence_agibs"] = {
		kind = "checkbox", label = "Option_ShowZombieSkull" },
	["violence_hblood"] = {
		kind = "checkbox", label = "Option_ShowHumanBlood" },
	["violence_hgibs"] = {
		kind = "checkbox", label = "Option_ShowHumanSkull" },
	["r_lod"] = {
		kind = "slider", label = "Option_ModelDetailLevel", min = -1, max = 2, decimals = 0 },
	["zs_thirdpersonknockdown"] = {
		kind = "checkbox", label = "Option_ThirdPersonKnockdown" },
	["zs_alwaysvolunteer"] = {
		kind = "checkbox", label = "Option_AlwaysBecomeZombie" },
	["zs_alwaysquickbuy"] = {
		kind = "checkbox", label = "Option_AlwaysQuickBuy" },
	["zs_suicideonchange"] = {
		kind = "checkbox", label = "Option_SuicideOnZombieSwitch" },
	["zs_noredeem"] = {
		kind = "checkbox", label = "Option_DisableAutoRevive" },
	["zs_nousetodeposit"] = {
		kind = "checkbox", label = "Option_DisableAmmoFromBoxes" },
	["zs_nopickupprops"] = {
		kind = "checkbox", label = "Option_DisablePropPickup" },
	["zs_noironsights"] = {
		kind = "checkbox", label = "Option_DisableIronSights" },
	["zs_disablescopes"] = {
		kind = "checkbox", label = "Option_DisableScopes" },
	["zs_nobosspick"] = {
		kind = "checkbox", label = "Option_PreventBossPick" },
	["zs_one_click_unlock"] = {
		kind = "checkbox", label = "Option_OneClickUnluck" },
	["zs_dmgnumberscale"] = {
		kind = "slider", label = "Option_DamageNumberSize", min = 0.5, max = 2, decimals = 1 },
	["zs_dmgnumberspeed"] = {
		kind = "slider", label = "Option_DamageNumberSpeed", min = 0, max = 1, decimals = 1 },
	["zs_dmgnumberlife"] = {
		kind = "slider", label = "Option_DamageNumberLife", min = 0.2, max = 1.5, decimals = 1 },
	["zs_proprotationsens"] = {
		kind = "slider", label = "Option_PropRotationSensitivity", min = 0.1, max = 4, decimals = 1 },
	["zs_proprotationsnap"] = {
		kind = "combo", label = "Option_PropRotationAngle", choices = { { text = "Option_PropRotationAngle_NONE", value = 0 }, { text = "Option_PropRotationAngle_15", value = 15 }, { text = "Option_PropRotationAngle_30", value = 30 }, { text = "Option_PropRotationAngle_45", value = 45 } } },
	["zs_wepslot_unarmed"] = {
		kind = "slider", label = "Option_wepslot_unarmed", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_melee"] = {
		kind = "slider", label = "Option_wepslot_melee", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_repairtools"] = {
		kind = "slider", label = "Option_wepslot_repairtools", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_pistols"] = {
		kind = "slider", label = "Option_wepslot_pistols", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_smgs"] = {
		kind = "slider", label = "Option_wepslot_smgs", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_assaultrifles"] = {
		kind = "slider", label = "Option_wepslot_assaultrifles", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_rifles"] = {
		kind = "slider", label = "Option_wepslot_rifles", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_shotguns"] = {
		kind = "slider", label = "Option_wepslot_shotguns", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_bolt"] = {
		kind = "slider", label = "Option_wepslot_bolt", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_medicaltools"] = {
		kind = "slider", label = "Option_wepslot_medicaltools", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_medkits"] = {
		kind = "slider", label = "Option_wepslot_medkits", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_deployables"] = {
		kind = "slider", label = "Option_wepslot_deployables", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_misctools"] = {
		kind = "slider", label = "Option_wepslot_misctools", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_explosives"] = {
		kind = "slider", label = "Option_wepslot_explosives", min = 0, max = 6, decimals = 0 },
	["zs_wepslot_food"] = {
		kind = "slider", label = "Option_wepslot_food", min = 0, max = 6, decimals = 0 },
	["zs_hide_namecards"] = {
		kind = "checkbox", label = "Option_NameCardHideOthers" },
	-- ==== 以下为手写补充：调试镜像独有键（设置面板不暴露的客户端诊断开关） ====
	["developer"] = {
		kind = "bool", label = "Engine developer",
		debug = { realm = "client", kind = "bool", default = "0" },
	},
	["zs_tpik_debug"] = {
		kind = "bool", label = "Option_TPIKDebug",
		debug = { realm = "client", kind = "bool", default = "0" },
	},
	["zs_pclassdebug"] = {
		kind = "bool", label = "Option_PClassDebug",
		debug = { realm = "client", kind = "bool", default = "0" },
	},
	["zs_pclass_3d"] = {
		kind = "bool", label = "Option_PClass3D",
		debug = { realm = "client", kind = "bool", default = "0" },
	},
	["zs_killnotice_debug"] = {
		kind = "bool", label = "Option_KillNoticeDebug",
		debug = { realm = "client", kind = "bool", default = "0" },
	},
	["zs_namecard_debug"] = {
		kind = "bool", label = "Option_NameCardDebug",
		debug = { realm = "server", kind = "bool", default = "0" },
	},
	["pinv_perf"] = {
		kind = "bool", label = "Option_PinvPerf",
		debug = { realm = "client", kind = "bool", default = "0" },
	},
	["zs_devreload"] = {
		kind = "bool", label = "Option_DevReload",
		debug = { realm = "server", kind = "bool", default = "0" },
	},
	["zs_debugmenu_access"] = {
		kind = "int", label = "Option_DebugMenuAccess",
		debug = { realm = "server", kind = "int", default = "0", min = 0, max = 2,
			enum = { [0] = { zh = "仅管理员", en = "Admins only" },
			         [1] = { zh = "所有人",   en = "Everyone" },
			         [2] = { zh = "仅超管",   en = "Superadmins only" } } },
	},
	-- ==== DEbot 服务端运行时控制（仅调试菜单暴露） ====
	["zs_builtin_bot"] = {
		kind = "bool", label = "Option_ZSBuiltinBot",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_enabled"] = {
		kind = "bool", label = "Option_D3botEnabled",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_survivors_enabled"] = {
		kind = "bool", label = "Option_D3botSurvivorsEnabled",
		debug = { realm = "server", kind = "bool", default = "0" },
	},
	["d3bot_smartspawn"] = {
		kind = "bool", label = "Option_D3botSmartSpawn",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_debug_ai"] = {
		kind = "bool", label = "Option_D3botDebugAI",
		debug = { realm = "server", kind = "bool", default = "0" },
	},
	["d3bot_zombies_mod"] = {
		kind = "int", label = "Option_D3botZombiesMod",
		debug = { realm = "server", kind = "int", default = "0", min = -32, max = 64 },
	},
	["d3bot_scheduler_budget_ms"] = {
		kind = "int", label = "Option_D3botSchedulerBudgetMs",
		debug = { realm = "server", kind = "int", default = "2", min = 1, max = 10 },
	},
	["d3bot_scenario_profile_sec"] = {
		kind = "int", label = "Option_D3botScenarioProfileSec",
		debug = { realm = "server", kind = "int", default = "10", min = 0, max = 60 },
	},
	["d3bot_scenario_zombie_delay"] = {
		kind = "float", label = "Option_D3botScenarioZombieDelay", min = 0, max = 60, decimals = 1,
		debug = { realm = "server", kind = "float", default = "12", min = 0, max = 60, decimals = 1 },
	},
	["d3bot_scenario_zombie_interval"] = {
		kind = "float", label = "Option_D3botScenarioZombieInterval", min = 0.05, max = 5.0, decimals = 2,
		debug = { realm = "server", kind = "float", default = "0.3", min = 0.05, max = 5.0, decimals = 2 },
	},
	["d3bot_flowfield_interval"] = {
		kind = "float", label = "Option_D3botFlowFieldInterval", min = 0.3, max = 5.0, decimals = 1,
		debug = { realm = "server", kind = "float", default = "1.0", min = 0.3, max = 5.0, decimals = 1 },
	},
	["d3bot_blacklist_ttl"] = {
		kind = "int", label = "Option_D3botBlacklistTTL",
		debug = { realm = "server", kind = "int", default = "25", min = 5, max = 300 },
	},
	["d3bot_stuck_suicide"] = {
		kind = "bool", label = "Option_D3botStuckSuicide",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_stuck_suicide_sec"] = {
		kind = "int", label = "Option_D3botStuckSuicideSec",
		debug = { realm = "server", kind = "int", default = "15", min = 5, max = 120 },
	},
	["d3bot_objective_split_pct"] = {
		kind = "int", label = "Option_D3botObjectiveSplitPct",
		debug = { realm = "server", kind = "int", default = "25", min = 0, max = 80 },
	},
	["d3bot_utility_brain"] = {
		kind = "bool", label = "Option_D3botUtilityBrain",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_context_steering"] = {
		kind = "bool", label = "Option_D3botContextSteering",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_bandit_director"] = {
		kind = "bool", label = "Option_D3botBanditDirector",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_recast_nav"] = {
		kind = "bool", label = "Option_D3botRecastNav",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_recast_barricades"] = {
		kind = "bool", label = "Option_D3botRecastBarricades",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_survivor_brain"] = {
		kind = "bool", label = "Option_D3botSurvivorBrain",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_survivor_real_economy"] = {
		kind = "bool", label = "Option_D3botSurvivorRealEconomy",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_survivor_roles"] = {
		kind = "bool", label = "Option_D3botSurvivorRoles",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
	["d3bot_survivor_tactics"] = {
		kind = "bool", label = "Option_D3botSurvivorTactics",
		debug = { realm = "server", kind = "bool", default = "1" },
	},
}

function ZS_OPTION.Get(key)
	return ZS_OPTION_DESCRIPTORS[key]
end

-- 默认读写适配到 convar；描述符/行可用 read / write 覆盖
-- 注意：ConVar 没有 GetNumber，数值读取只能用 GetFloat / GetInt。
-- 这里必须用 GetFloat：滑条描述符带 decimals（如 zs_ironsightzoom 0..1 保留两位），
-- 用 GetInt 会把 0.35 截断成 0。
function ZS_OPTION.Read(key)
	local cv = GetConVar and GetConVar(key)
	if not cv then return nil end
	return cv:GetFloat()
end

function ZS_OPTION.Write(key, value)
	RunConsoleCommand(key, tostring(value))
end

-- 面板行补全：一行只带 key，其余（类型/文案/范围/选择项/读写闭包）由描述符驱动
local KIND_TO_TYPE = { checkbox = "checkbox", slider = "slider", combo = "combobox", string = "combobox" }

function ZS_OPTION.Bind(row)
	if not row.key or row.adapter then return row end
	local d = ZS_OPTION_DESCRIPTORS[row.key]
	if not d then return row end

	local out = {}
	for k, v in pairs(row) do out[k] = v end
	out.type = row.type or KIND_TO_TYPE[d.kind]
	out.label = row.label or d.label
	out.convar = row.convar or row.key
	out.min = row.min or d.min
	out.max = row.max or d.max
	out.decimals = row.decimals or d.decimals

	if d.choices and not out.choices then
		local chs = {}
		for _, c in ipairs(d.choices) do
			chs[#chs + 1] = { text = translate.Get(c.text) or c.text, value = c.value }
		end
		out.choices = chs
	end

	if not out.getdefault then
		out.getdefault = function() return ZS_OPTION.Read(row.key) end
	end
	if not out.onselect then
		out.onselect = function(_, value) ZS_OPTION.Write(row.key, value) end
	end
	return out
end


ZS_DEBUG = ZS_DEBUG or {}

-- 注册表版本号：改动结构时递增，便于排查“菜单与注册表不匹配”
ZS_DEBUG.Version = "1.1"

-- ============================================================================
-- 访问权限等级（对应服务端 ConVar zs_debugmenu_access）
-- ============================================================================
ZS_DEBUG.ACCESS_ADMIN = 0      -- 仅管理员（IsAdmin）
ZS_DEBUG.ACCESS_EVERYONE = 1   -- 所有人
ZS_DEBUG.ACCESS_SUPERADMIN = 2 -- 仅超级管理员（IsSuperAdmin）

-- ============================================================================
-- 分类表：菜单左侧的分类列表按此顺序显示
-- ============================================================================
ZS_DEBUG.Categories = {
	{ id = "draw",   name = { zh = "调试绘制",     en = "Debug Draw" },          icon = "icon16/picture.png" },
	{ id = "ui",     name = { zh = "界面诊断",     en = "UI Diagnostics" },      icon = "icon16/application.png" },
	{ id = "perf",   name = { zh = "性能分析",     en = "Profiling" },           icon = "icon16/timeline_marker.png" },
	{ id = "system", name = { zh = "系统 / 开发",  en = "System / Dev" },        icon = "icon16/wrench.png" },
	{ id = "tools",  name = { zh = "诊断命令",     en = "Diagnostic Commands" }, icon = "icon16/bug.png" },
}

-- ============================================================================
-- 调试选项总表
-- ============================================================================
ZS_DEBUG.Options = {
	-- ========================================================================
	-- 调试绘制：让引擎/代码把内部状态画到屏幕上
	-- ========================================================================
	{
		id = "developer",
		key = "developer",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["developer"] 推导
		category = "draw",
		name = { zh = "引擎开发者模式 developer", en = "Engine developer mode" },
		desc = {
			zh = "引擎级开关：只有 developer 1 时，debugoverlay 绘制的内容才会真正显示在画面上。\n"
				.. "TPIK 手臂 IK 调试线等“画线类”调试必须同时打开本项，否则开关打开也看不到任何线。",
			en = "Engine-level switch: debugoverlay output is only rendered when developer is 1.\n"
				.. "Line-based debug helpers (e.g. TPIK IK chains) require this to be enabled as well.",
		},
		source = "引擎内置 ConVar",
	},

	{
		id = "tpik_debug",
		key = "zs_tpik_debug",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["zs_tpik_debug"] 推导
		category = "draw",
		name = { zh = "TPIK 手臂 IK 调试线", en = "TPIK arm IK debug lines" },
		desc = {
			zh = "在已解算的玩家手臂上绘制 肩→肘→手 的 IK 链（右臂红色 / 左臂青色）。\n"
				.. "用于判断第三人称持枪的手臂骨骼是否解算正确、镜像是否接管。\n"
				.. "需要同时开启 developer 1 才可见。",
			en = "Draws the shoulder->elbow->hand IK chain on solved player arms (right = red, left = cyan).\n"
				.. "Use it to verify third-person arm solving and whether the mirror took over.\n"
				.. "Requires developer 1 to be visible.",
		},
		source = "gamemode/cl_tpik.lua",
	},

	{
		id = "act_d3bot_recast_draw",
		realm = "server",
		kind = "action",
		command = "d3bot_recast_draw",
		category = "draw",
		closeMenu = true,
		name = { zh = "Recast 3D 混合导航网格与实时路径（开关）", en = "Recast 3D Hybrid NavMesh & Live Paths (Toggle)" },
		desc = {
			zh = "开关 Sunrust 风格 Recast 3D 可行走三角网格叠加层，并同步绘制附近机器人的真实实时路径折线（青色=Recast 3D，橙色=D3botNav 回退）。\n"
				.. "点击后自动关闭调试菜单方便直接观察 3D 画面。",
			en = "Toggles the Sunrust-style 3D Recast walkable triangle overlay along with live bot path polylines (cyan = Recast 3D, amber = D3botNav fallback).\n"
				.. "Closes the debug menu automatically for an unobstructed 3D view.",
		},
		source = "gamemode/d3bot/sv_recast_bridge.lua",
	},

	-- ========================================================================
	-- 界面诊断
	-- ========================================================================
	{
		id = "pclassdebug",
		key = "zs_pclassdebug",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["zs_pclassdebug"] 推导
		category = "ui",
		name = { zh = "职业选择诊断输出", en = "Class select diagnostics" },
		desc = {
			zh = "职业选择界面（pclassselect）的诊断日志：卡片数量、模型加载失败、无效配置等都会打到控制台。\n"
				.. "排查“职业卡片空白 / 模型不显示”时打开。",
			en = "Diagnostic log for the class-select panel: card counts, model load failures, invalid configs.\n"
				.. "Enable when investigating blank class cards or missing models.",
		},
		source = "gamemode/vgui/pclassselect.lua",
	},

	{
		id = "pclass_3d",
		key = "zs_pclass_3d",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["zs_pclass_3d"] 推导
		category = "ui",
		name = { zh = "职业选择 3D 模型预览", en = "Class select 3D model preview" },
		desc = {
			zh = "把职业选择界面的 2D 击杀图标替换为 3D 模型预览。\n"
				.. "原本用于校验僵尸/人类模型渲染是否正确，也可当作单纯的预览开关。",
			en = "Replaces the 2D kill icons in the class-select panel with live 3D model previews.\n"
				.. "Originally added to validate model rendering; also works as a plain preview toggle.",
		},
		source = "gamemode/vgui/pclassselect.lua",
	},

	{
		id = "killnotice_debug",
		key = "zs_killnotice_debug",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["zs_killnotice_debug"] 推导
		category = "ui",
		name = { zh = "击杀通知调试输出", en = "Kill notice debug output" },
		desc = {
			zh = "击杀播报（cl_deathnotice）的调试输出：打印本地玩家对象与高亮配色配置。\n"
				.. "排查“击杀信息不显示 / 高亮颜色不对”时打开；平时保持关闭以免控制台刷屏卡顿。",
			en = "Debug output for the kill feed (cl_deathnotice): prints the local player object and highlight config.\n"
				.. "Enable when the kill feed is missing or highlights look wrong; keep off to avoid console spam.",
		},
		source = "gamemode/cl_deathnotice.lua",
	},

	{
		id = "namecard_debug",
		key = "zs_namecard_debug",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["zs_namecard_debug"] 推导
		category = "ui",
		name = { zh = "名片系统调试输出", en = "Name card debug output" },
		desc = {
			zh = "服务端名片系统的调试输出，打印名片鉴权、材质解析与 NWString 同步过程。\n"
				.. "排查“玩家名片不显示 / 显示成默认名片”时打开。",
			en = "Server-side name card debug output: authorization, material resolution and NWString sync.\n"
				.. "Enable when player name cards fail to show or fall back to default.",
		},
		source = "gamemode/sv_namecards.lua",
	},

	-- ========================================================================
	-- 性能分析
	-- ========================================================================
	{
		id = "pinv_perf",
		key = "pinv_perf",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["pinv_perf"] 推导
		category = "perf",
		name = { zh = "背包面板性能探针", en = "Inventory performance probes" },
		desc = {
			zh = "背包面板（pinventory）的性能探针：记录面板打开耗时、重建次数等。\n"
				.. "关闭时保留累计值，重新打开不会清零，方便对比多次开合的开销。",
			en = "Performance probes for the inventory panel: open cost, rebuild counts, etc.\n"
				.. "Counters persist across toggles, so you can compare repeated open/close costs.",
		},
		source = "gamemode/vgui/pinventory.lua",
	},

	-- ========================================================================
	-- 系统 / 开发
	-- ========================================================================
	{
		id = "devreload",
		key = "zs_devreload",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["zs_devreload"] 推导
		category = "system",
		name = { zh = "开发热重载 (vgui)", en = "Dev hot reload (vgui)" },
		desc = {
			zh = "监视 gamemode/vgui 下所有 .lua 以及字体/选项文件的修改时间，\n"
				.. "变化时自动把新内容广播给所有客户端执行（等效于自动 lua_openscript_cl）。\n"
				.. "UI 迭代时免 restartmap；正式游玩请务必关闭。",
			en = "Watches every .lua under gamemode/vgui plus the font/options files and, on change,\n"
				.. "broadcasts the new contents to all clients (like an automatic lua_openscript_cl).\n"
				.. "Speeds up UI iteration without restartmap; keep it OFF during normal play.",
		},
		source = "gamemode/sv_devreload.lua",
		danger = true,
	},

	{
		id = "menu_access",
		key = "zs_debugmenu_access",  -- 设置镜像：事实由 ZS_OPTION_DESCRIPTORS["zs_debugmenu_access"] 推导
		enum = { [0] = { zh = "仅管理员", en = "Admins only" },
		         [1] = { zh = "所有人",   en = "Everyone" },
		         [2] = { zh = "仅超管",   en = "Superadmins only" } },
		category = "system",
		name = { zh = "调试菜单访问权限", en = "Debug menu access level" },
		desc = {
			zh = "谁可以输入 !debugmenu 打开调试菜单：\n"
				.. "  0 = 仅管理员（默认）\n"
				.. "  1 = 所有人\n"
				.. "  2 = 仅超级管理员\n"
				.. "注意：本项自身也受权限限制，改成 2 之后只有超管能改回来。",
			en = "Who may open the debug menu with !debugmenu:\n"
				.. "  0 = admins only (default)\n"
				.. "  1 = everyone\n"
				.. "  2 = superadmins only\n"
				.. "Note: this option itself is permission-gated; setting 2 leaves only superadmins able to revert it.",
		},
		source = "gamemode/sv_debugmenu.lua",
		danger = true,
	},

	-- ========================================================================
	-- 诊断命令（ConCommand）：点一下按钮就执行
	-- ========================================================================
	{
		id = "act_printdxinfo",
		realm = "client",
		kind = "action",
		command = "printdxinfo",
		category = "tools",
		name = { zh = "打印 DirectX 信息", en = "Print DirectX info" },
		desc = {
			zh = "把客户端的 DX 等级、HDR 支持、像素/顶点着色器版本打印到控制台。\n"
				.. "排查“画面效果异常 / 着色器不生效”时先看这一项。",
			en = "Prints DX level, HDR support and pixel/vertex shader versions to the console.\n"
				.. "First thing to check when visuals or shaders misbehave.",
		},
		source = "gamemode/cl_util.lua",
	},

	{
		id = "act_tpik_status",
		realm = "client",
		kind = "action",
		command = "zs_tpik_status",
		category = "tools",
		name = { zh = "TPIK 状态总览", en = "TPIK status overview" },
		desc = {
			zh = "打印 TPIK 各开关的当前值，并逐个玩家列出：武器、镜像是否存在、最近解算时间与未生效原因。\n"
				.. "排查“第三人称手臂不动 / TPIK 不生效”时的首选命令。",
			en = "Prints all TPIK toggles plus a per-player breakdown: weapon, mirror presence, last solve age and the reason it is inactive.\n"
				.. "The go-to command when third-person arms freeze or TPIK stops working.",
		},
		source = "gamemode/cl_tpik.lua",
	},



	{
		id = "act_namecard_check",
		realm = "client",
		kind = "action",
		command = "zs_namecard_check",
		category = "tools",
		name = { zh = "名片系统自检", en = "Name card self-check" },
		desc = {
			zh = "依次检查名片 ConVar、注册表、材质文件（png/vmt）与 NWString 同步结果，输出到控制台。\n"
				.. "排查名片相关问题时无需再逐项手查。",
			en = "Checks the name card ConVar, registry, material files (png/vmt) and NWString sync in order.\n"
				.. "A one-shot report instead of checking each piece by hand.",
		},
		source = "gamemode/cl_namecards.lua",
	},

	{
		id = "act_reload_fonts",
		realm = "client",
		kind = "action",
		command = "zs_reload_fonts",
		category = "tools",
		name = { zh = "重新加载字体", en = "Reload fonts" },
		desc = {
			zh = "重新应用玩家自定义字体（ZSFont.Initialize）。改完字体文件或出现方块字体时用。",
			en = "Re-applies player custom fonts (ZSFont.Initialize). Use after editing font files or when text renders as boxes.",
		},
		source = "gamemode/cl_font.lua",
	},

	{
		id = "act_debug_dump",
		realm = "client",
		kind = "action",
		command = "zs_debug_dump",
		category = "tools",
		name = { zh = "导出全部调试状态", en = "Dump all debug state" },
		desc = {
			zh = "把调试注册表中的每一项（客户端 + 服务端）连同当前取值打印到控制台，\n"
				.. "便于复制给别人复现问题或写入反馈报告。",
			en = "Prints every registry entry (client + server) with its current value to the console,\n"
				.. "handy for pasting into a bug report.",
		},
		source = "gamemode/cl_debugmenu.lua",
	},

	{
		id = "act_profiler_viz",
		realm = "server",
		kind = "action",
		command = "zs_profiler_viz",
		category = "tools",
		name = { zh = "可视化导航节点", en = "Visualize nav nodes" },
		desc = {
			zh = "为自动学习到的僵尸寻路节点各生成一个红色无碰撞 Breen 模型，在地图上直观查看节点分布。\n"
				.. "用于地图制作与 AI 寻路排查；节点实体不会自动清除，需要重开地图。",
			en = "Spawns a red, non-solid Breen model at every learned zombie pathing node to inspect node coverage.\n"
				.. "Intended for mapping and AI pathing checks; markers are not auto-removed, so reload the map afterwards.",
		},
		source = "gamemode/sv_profiling.lua",
		danger = true,
	},

	{
		id = "act_shitmap_check",
		realm = "server",
		kind = "action",
		command = "zs_shitmap_check",
		category = "tools",
		name = { zh = "地图实体统计", en = "Map entity census" },
		desc = {
			zh = "统计当前地图的传送门 / 按钮 / 门（含移动平台）数量，输出到控制台。\n"
				.. "用于快速判断地图是否存在大量异常实体。",
			en = "Counts teleporters, buttons and doors/movers on the current map and prints the totals.\n"
				.. "A quick way to spot maps with abnormal entity counts.",
		},
		source = "gamemode/sv_concommands.lua",
	},

	{
		id = "act_debot_nav_edit",
		realm = "server",
		kind = "action",
		command = "d3bot_nav_edit",
		category = "tools",
		closeMenu = true,
		name = { zh = "DEbot 路径编辑器（开关）", en = "DEbot NavMesh Editor (Toggle)" },
		desc = {
			zh = "开关 DEbot 混合导航网格路径编辑器（默认进入假死飞行漫游视角，不触发 ZS 死亡/回合结束；自动联动 Recast 3D 三角面与实时路径，支持 Undo/Redo、自动备份、连画与发布同步 BlockAll）。\n"
				.. "仅超级管理员可执行；退出后自动还原原位置与武器。",
			en = "Toggles the DEbot hybrid navmesh editor (defaults to safe fake-dead roam camera without triggering ZS round end; auto-pairs Recast 3D triangles & live bot paths, Undo/Redo, auto-backup, and BlockAll publish sync).\n"
				.. "SuperAdmin only; restores original position and weapons on exit.",
		},
		source = "gamemode/d3bot/2_mapnavmeshui_sv.lua",
		danger = true,
	},

	{
		id = "act_d3bot_tracert",
		realm = "server",
		kind = "action",
		command = "d3bot_tracert",
		category = "tools",
		closeMenu = true,
		name = { zh = "DEbot 僵尸全过程追踪器 (Tracert)", en = "DEbot Zombie Lifecycle Tracer (Tracert)" },
		desc = {
			zh = "打开僵尸选择面板（若准星正对僵尸则直接锁定），将视角切换为目标僵尸（空格切 1P/3P），并在屏幕中间下方实时展示其决策意图、HTN、Bandit、寻路引擎与完整生命周期时间线。\n"
				.. "追踪期间管理员处于安全假死保护（不触发回合结束），并可自主选择处死僵尸、禁僵尸自杀或自身自杀。",
			en = "Opens the zombie selector (or locks the aimed zombie), switches camera to the bot (Space toggles 1P/3P), and renders a bottom-center live tracert HUD with UtilityBrain/HTN/Bandit/Nav telemetry and full lifecycle timeline.\n"
				.. "Keeps the viewer in safe fake-dead protection (never ends round) with optional suicide controls.",
		},
		source = "gamemode/d3bot/sv_tracert.lua",
	},

	{
		id = "act_d3bot_recast_status",
		realm = "server",
		kind = "action",
		command = "d3bot_recast_status",
		category = "tools",
		name = { zh = "查看 Recast 原生 3D 导航状态", en = "Recast Native 3D Nav Status" },
		desc = {
			zh = "在控制台输出原生 64 位 gmsv_zsnav 的运行状态：瓦片数、多边形数、内存占用、缓存加载耗时与动态障碍物 OBB 数量。",
			en = "Prints native 64-bit gmsv_zsnav status to console: tiles, polygons, RAM usage, cache load time, and dynamic OBB obstacles.",
		},
		source = "gamemode/d3bot/sv_recast_bridge.lua",
	},

	{
		id = "act_d3bot_recast_reload",
		realm = "server",
		kind = "action",
		command = "d3bot_recast_reload",
		category = "tools",
		name = { zh = "重新加载/烘焙当前地图 Recast 网格", en = "Reload / Rebake Current Map Recast Mesh" },
		desc = {
			zh = "在后台单线程异步重新加载或重建当前地图的原生 Recast/Detour 3D 导航网格缓存（不卡主线程）。",
			en = "Queues an asynchronous background reload/rebake of the current map's native Recast/Detour 3D navmesh cache.",
		},
		source = "gamemode/d3bot/sv_recast_bridge.lua",
		danger = true,
	},

	{
		id = "act_d3bot_bandit_status",
		realm = "server",
		kind = "action",
		command = "d3bot_bandit_status",
		category = "tools",
		name = { zh = "查看 Bandit 宏观导演状态", en = "Bandit Macro Director Status" },
		desc = {
			zh = "在控制台输出 Phase 2 在线 Contextual Bandit 当前局势分桶、激活策略臂、累计拉动次数与破防/绕后/拆目标倍率。",
			en = "Prints Phase 2 online Contextual Bandit context bucket, active strategy arm, pulls, and breach/flank/objective multipliers to console.",
		},
		source = "gamemode/d3bot/sv_bandit_director.lua",
	},

	{
		id = "act_d3bot_bandit_reset",
		realm = "server",
		kind = "action",
		command = "d3bot_bandit_reset",
		category = "tools",
		name = { zh = "重置当前地图 Bandit 学习统计", en = "Reset Current Map Bandit Stats" },
		desc = {
			zh = "清空当前地图的在线 Bandit 策略臂统计并恢复均衡初始权重（同时重写对应地图 JSON 存档）。",
			en = "Clears online Bandit arm statistics for the current map and resets strategy multipliers to balanced defaults.",
		},
		source = "gamemode/d3bot/sv_bandit_director.lua",
		danger = true,
	},

	-- ========================================================================
	-- DEbot AI 控制与场景性能基准
	-- ========================================================================
	{
		id = "zs_builtin_bot",
		key = "zs_builtin_bot",
		category = "system",
		name = { zh = "启用 ZSC 内置机器人", en = "Enable ZSC built-in bot" },
		desc = {
			zh = "控制是否加载 ZSC 内置机器人模块（zs_builtin_bot）。\n"
				.. "设为 0 并切换地图/重启后将完全禁用内置机器人，可无缝安装外部 DEbot / D3bot 或其他机器人插件。",
			en = "Controls whether ZSC loads its built-in bot module (zs_builtin_bot).\n"
				.. "Set to 0 and change map/restart to disable it completely and use an external bot addon.",
		},
		source = "gamemode/sh_d3bot_bridge.lua",
		danger = true,
	},

	{
		id = "d3bot_enabled",
		key = "d3bot_enabled",
		category = "system",
		name = { zh = "DEbot AI 总开关", en = "DEbot AI master switch" },
		desc = {
			zh = "实时启用或停用 DEbot 机器人 AI 主循环与人口调度（d3bot_enabled）。\n"
				.. "关闭后机器人将停止寻路与自动补位。",
			en = "Enables or disables the DEbot AI runtime and population supervisor (d3bot_enabled).\n"
				.. "When disabled, bots stop pathfinding and auto-spawning.",
		},
		source = "gamemode/d3bot/sv_config.lua",
		danger = true,
	},

	{
		id = "d3bot_survivors_enabled",
		key = "d3bot_survivors_enabled",
		category = "system",
		name = { zh = "DEbot 幸存者（人类）机器人", en = "DEbot Survivor (Human) bots" },
		desc = {
			zh = "允许 DEbot 生成并接管人类阵营幸存者机器人（含自动切枪、走打拉扯、救倒地队友、守防线/印记与撤离）。",
			en = "Allows DEbot to spawn and control Survivor (human team) bots (weapon selection, kiting while shooting, reviving downed teammates, holding cades/sigils, and extraction).",
		},
		source = "gamemode/d3bot/sv_config.lua",
		danger = true,
	},

	{
		id = "d3bot_smartspawn",
		key = "d3bot_smartspawn",
		category = "system",
		name = { zh = "DEbot 智能僵尸选点重生", en = "DEbot FlowField smart zombie spawn" },
		desc = {
			zh = "启用基于 FlowField 距离场的僵尸出生点与巢穴智能选择，使僵尸优先从靠近人类防线的前线节点出生。",
			en = "Enables FlowField-backed smart zombie spawn point and nest selection near the human frontline.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_debug_ai",
		key = "d3bot_debug_ai",
		category = "system",
		name = { zh = "DEbot AI 详细诊断日志", en = "DEbot AI verbose debug logging" },
		desc = {
			zh = "在服务端控制台输出 DEbot 状态机切换、选点评分与寻路回退诊断信息。平时保持关闭以免刷屏。",
			en = "Prints verbose DEbot FSM transitions, spot scoring and pathing diagnostics to the server console.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_zombies_mod",
		key = "d3bot_zombies_mod",
		category = "system",
		name = { zh = "DEbot 僵尸数量永久附加修正", en = "DEbot persistent zombie bot count modifier" },
		desc = {
			zh = "在基础僵尸数量公式上永久增减僵尸机器人数量（等效于 !botmodperm，跨图生效；仅本图临时调整请用 !botmod）。",
			en = "Persistent additive modifier on top of the base zombie bot count formula (equivalent to !botmodperm; use !botmod for current-map-only changes).",
		},
		source = "gamemode/d3bot/sv_config.lua",
		danger = true,
	},

	{
		id = "d3bot_flowfield_interval",
		key = "d3bot_flowfield_interval",
		category = "system",
		name = { zh = "DEbot 流场基础刷新周期 (s)", en = "DEbot FlowField refresh interval (s)" },
		desc = {
			zh = "FlowField 反向 Dijkstra 距离场的基础刷新周期（0.3–5.0s）；人类跨节点移动最快 0.5s 响应，全员原地守点自动延长至 2.5 倍周期。",
			en = "Base FlowField refresh interval (0.3-5.0s); reacts in >=0.5s when humans change nodes and relaxes to 2.5x while stationary.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_blacklist_ttl",
		key = "d3bot_blacklist_ttl",
		category = "system",
		name = { zh = "DEbot 黑名单导航边过期时间 (s)", en = "DEbot blacklisted nav edge TTL (s)" },
		desc = {
			zh = "机器人临时拉黑受阻导航边后的自动解封秒数（d3bot_blacklist_ttl），防止通道被永久封死。",
			en = "Seconds before a temporarily blacklisted navigation edge expires automatically (d3bot_blacklist_ttl).",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_stuck_suicide",
		key = "d3bot_stuck_suicide",
		category = "system",
		name = { zh = "DEbot 卡死超时自杀重刷", en = "DEbot stuck zombie suicide recovery" },
		desc = {
			zh = "允许普通僵尸在长时间严重卡死且换目标脱困失败后自动自杀并重新选点刷怪（Boss 不轻易自杀，改为拉回导航节点）。",
			en = "Allows regular zombies to suicide and respawn via SmartSpawn after prolonged stuck recovery failure (Bosses warp to a valid nav node instead).",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_stuck_suicide_sec",
		key = "d3bot_stuck_suicide_sec",
		category = "system",
		name = { zh = "DEbot 卡死兜底超时阈值 (s)", en = "DEbot stuck recovery timeout (s)" },
		desc = {
			zh = "僵尸持续严重卡死且无有效伤害输出达到该秒数后，触发普通僵尸自杀重刷或 Boss（2 倍时长）导航节点拉回。",
			en = "Seconds of sustained stuck state without damage before triggering regular zombie respawn or Boss nav-node warp (2x timeout).",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_objective_split_pct",
		key = "d3bot_objective_split_pct",
		category = "system",
		name = { zh = "DEbot 拆部署物/符印分流比例 (%)", en = "DEbot deployable/sigil split ratio (%)" },
		desc = {
			zh = "僵尸重选全局目标时，分流去拆毁炮塔、补给箱、军火箱与未腐化符印的百分比；其余僵尸按距离加权压迫人类与救人者。",
			en = "Percentage of zombie target rerolls routed to turrets, crates, deployables, and uncorrupted sigils; the rest pressure humans and rescuers.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_utility_brain",
		key = "d3bot_utility_brain",
		category = "system",
		name = { zh = "DEbot Utility AI + HTN 战术决策脑", en = "DEbot Utility AI + HTN Tactical Brain" },
		desc = {
			zh = "启用基于 IAUS 响应曲线的 6 意图连续决策脑与轻量 HTN 战术执行器（追击、破防、绕后、拆目标、伏击、战术撤退）。",
			en = "Enables the IAUS 6-intent Utility AI brain and lightweight HTN tactical runner (hunt, breach, flank, objective, ambush, regroup).",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_context_steering",
		key = "d3bot_context_steering",
		category = "system",
		name = { zh = "DEbot 8 槽位 Context Steering 避障", en = "DEbot 8-Slot Context Steering" },
		desc = {
			zh = "启用局部 8 方向 Context Steering 避障与尸群侧向分流，减少僵尸挤在门框、拐角与队友身后互卡。",
			en = "Enables local 8-slot Context Steering obstacle and crowd separation to reduce doorway/corner clumping.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_bandit_director",
		key = "d3bot_bandit_director",
		category = "system",
		name = { zh = "DEbot 在线 Bandit 宏观导演", en = "DEbot Online Contextual Bandit Director" },
		desc = {
			zh = "启用零真人遥测的在线 Discounted-UCB1 宏观导演，按局势分桶自动微调破防/绕后/拆目标/刷兵倾向并按地图持久化。",
			en = "Enables the zero-telemetry online Discounted-UCB1 macro director that adapts breach/flank/objective/reroll bias per context bucket.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_recast_nav",
		key = "d3bot_recast_nav",
		category = "system",
		name = { zh = "DEbot 原生 64 位 Recast 3D 导航", en = "DEbot Native 64-bit Recast 3D Nav" },
		desc = {
			zh = "启用原生 C++ gmsv_zsnav (Recast & Detour) 3D 寻路后端；遇到梯子/断层/缺失模块时自动无感回退至 D3botNav/SourceNav。",
			en = "Enables native C++ gmsv_zsnav (Recast & Detour) 3D pathfinding with automatic seamless fallback to D3botNav/SourceNav on partial routes.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_recast_barricades",
		key = "d3bot_recast_barricades",
		category = "system",
		name = { zh = "DEbot 路障动态同步至 Recast 障碍", en = "DEbot Dynamic Barricade OBB Sync to Recast" },
		desc = {
			zh = "将玩家钉好的路障与编辑器的 BlockAll 区域动态同步为 DetourTileCache OBB 障碍物，使僵尸自动绕开封死通道。",
			en = "Dynamically syncs nailed player barricades and editor BlockAll volumes into DetourTileCache OBB obstacles.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_survivor_brain",
		key = "d3bot_survivor_brain",
		category = "system",
		name = { zh = "DEbot 幸存者决策脑 (IAUS + HTN)", en = "DEbot Survivor Utility Brain" },
		desc = {
			zh = "启用幸存者（人类）机器人的 IAUS Utility + HTN 决策脑（目标评分、协同救援、站位避险、医疗与保守工兵）。关闭时回退旧版 survivor_fallback 逻辑。",
			en = "Enables the IAUS Utility + HTN decision brain for survivor bots (disabling falls back to legacy survivor_fallback logic).",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_survivor_real_economy",
		key = "d3bot_survivor_real_economy",
		category = "system",
		name = { zh = "DEbot 幸存者真实经济与弹药", en = "DEbot Survivor Real Economy" },
		desc = {
			zh = "开启时人类 Bot 遵守真实弹药消耗、去补给箱按 E 补弹、在军火箱用点数买枪/弹药/工具；关闭时恢复机器人自动补弹以方便压测。",
			en = "When enabled, survivor bots use real ammo, resupply boxes, and arsenal crate shopping; disable for infinite-ammo stress testing.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_survivor_roles",
		key = "d3bot_survivor_roles",
		category = "system",
		name = { zh = "DEbot 幸存者动态小队分工", en = "DEbot Survivor Adaptive Squad Roles" },
		desc = {
			zh = "根据队伍人数与场上防线自适应分配火力输出、战地医疗与保守工兵角色。",
			en = "Adaptively assigns assault, medic, and conservative engineer roles based on squad size and active defenses.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_survivor_tactics",
		key = "d3bot_survivor_tactics",
		category = "system",
		name = { zh = "DEbot 幸存者二期战术反射", en = "DEbot Survivor Phase 2 Tactics" },
		desc = {
			zh = "启用毒液/飞蟹/冲锋躲避、狙击开镜、霰弹控距、聚群投雷、印记逃生传送与人类防卡死脱困。",
			en = "Enables projectile/pounce/charge dodging, sniper scoping, shotgun range weighting, grenade throws, sigil escape teleport, and stuck recovery.",
		},
		source = "gamemode/d3bot/sv_config.lua",
	},

	{
		id = "d3bot_scheduler_budget_ms",
		key = "d3bot_scheduler_budget_ms",
		category = "perf",
		name = { zh = "DEbot 协程调度每帧预算 (ms)", en = "DEbot scheduler tick budget (ms)" },
		desc = {
			zh = "限制 D3bot.Scheduler 异步任务（如爬行者搜寻筑巢点、导航网格生成）每帧最多消耗的毫秒数。",
			en = "Maximum CPU budget per tick in milliseconds for D3bot.Scheduler time-sliced coroutines.",
		},
		source = "gamemode/d3bot/sv_config.lua",
		danger = true,
	},

	{
		id = "d3bot_scenario_profile_sec",
		key = "d3bot_scenario_profile_sec",
		category = "perf",
		name = { zh = "场景基准 Mini Profiler 采样时长 (s)", en = "Scenario Mini Profiler window (s)" },
		desc = {
			zh = "场景基准 Phase 1 帧时测试结束后，自动追加的 Phase 2 函数级热点剖析窗口秒数（0 = 关闭）。\n"
				.. "两阶段隔离采样，避免 debug.sethook 污染真实帧时 P50/P95/P99。",
			en = "Duration in seconds of the Phase 2 function-level Mini Profiler window appended after Phase 1 frame-time benchmarking (0 = disabled).",
		},
		source = "gamemode/d3bot/sv_scenario_bench.lua",
	},

	{
		id = "d3bot_scenario_zombie_delay",
		key = "d3bot_scenario_zombie_delay",
		category = "perf",
		name = { zh = "场景压测僵尸延迟入场 (s)", en = "Scenario zombie join delay (s)" },
		desc = {
			zh = "场景压力测试开始时先全部生成人类 Bot，等待该秒数（默认 12 秒，推荐 10-15 秒）让人类就位后再开始加入僵尸。",
			en = "Seconds to wait after spawning survivor bots before zombies begin joining during scenario stress tests (default 12s).",
		},
		source = "gamemode/d3bot/sv_scenario_bench.lua",
	},

	{
		id = "d3bot_scenario_zombie_interval",
		key = "d3bot_scenario_zombie_interval",
		category = "perf",
		name = { zh = "场景压测僵尸加入间隔 (s)", en = "Scenario zombie spawn interval (s)" },
		desc = {
			zh = "场景压力测试预热结束后，每只僵尸 Bot 逐只加入的时间间隔（默认 0.3s），避免瞬间同时刷出造成卡顿与扎堆。",
			en = "Interval in seconds between each zombie bot joining after warmup in scenario stress tests (default 0.3s).",
		},
		source = "gamemode/d3bot/sv_scenario_bench.lua",
	},

	{
		id = "act_d3bot_scenario_low",
		realm = "server",
		kind = "action",
		command = "d3bot_scenario_run_low",
		category = "tools",
		name = { zh = "DEbot 场景基准：低负载 (Low)", en = "DEbot Scenario Benchmark: Low" },
		desc = {
			zh = "自动重装当前地图已保存防线，启动低负载（4 人类 Bot vs 8 僵尸 Bot，第 1 波）AI 对战基准测试并生成帧时 P50/P95/P99 报告。",
			en = "Reloads the saved map barricade and runs the Low load-tier (4 Survivor Bots vs 8 Zombie Bots, Wave 1) AI scenario benchmark.",
		},
		source = "gamemode/d3bot/sv_scenario_bench.lua",
		danger = true,
	},

	{
		id = "act_d3bot_scenario_medium",
		realm = "server",
		kind = "action",
		command = "d3bot_scenario_run_medium",
		category = "tools",
		name = { zh = "DEbot 场景基准：中负载 (Medium)", en = "DEbot Scenario Benchmark: Medium" },
		desc = {
			zh = "自动重装当前地图已保存防线，启动中负载（8 人类 Bot vs 16 僵尸 Bot，第 3 波）AI 对战基准测试并生成帧时 P50/P95/P99 报告。",
			en = "Reloads the saved map barricade and runs the Medium load-tier (8 Survivor Bots vs 16 Zombie Bots, Wave 3) AI scenario benchmark.",
		},
		source = "gamemode/d3bot/sv_scenario_bench.lua",
		danger = true,
	},

	{
		id = "act_d3bot_scenario_high",
		realm = "server",
		kind = "action",
		command = "d3bot_scenario_run_high",
		category = "tools",
		name = { zh = "DEbot 场景基准：高负载 (High)", en = "DEbot Scenario Benchmark: High" },
		desc = {
			zh = "自动重装当前地图已保存防线，启动高负载（12 人类 Bot vs 24 僵尸 Bot + 2 Boss，第 5 波）AI 对战基准测试并生成帧时 P50/P95/P99 报告。",
			en = "Reloads the saved map barricade and runs the High load-tier (12 Survivor Bots vs 24 Zombie Bots + 2 Bosses, Wave 5) AI scenario benchmark.",
		},
		source = "gamemode/d3bot/sv_scenario_bench.lua",
		danger = true,
	},

	{
		id = "act_d3bot_scenario_stop",
		realm = "server",
		kind = "action",
		command = "d3bot_scenario_stop",
		category = "tools",
		name = { zh = "DEbot 场景基准：停止并还原", en = "DEbot Scenario Benchmark: Stop" },
		desc = {
			zh = "立即中止正在运行的 DEbot 场景基准测试，踢出基准专用机器人并恢复原有服务器配置。",
			en = "Aborts the active DEbot scenario benchmark, kicks benchmark-spawned bots, and restores server configuration.",
		},
		source = "gamemode/d3bot/sv_scenario_bench.lua",
		danger = true,
	},

	{
		id = "act_d3bot_scenario_status",
		realm = "server",
		kind = "action",
		command = "d3bot_scenario_status",
		category = "tools",
		name = { zh = "DEbot 场景基准：查看实时状态", en = "DEbot Scenario Benchmark: Status" },
		desc = {
			zh = "在控制台与聊天框打印当前 DEbot 场景基准的已运行时间、实时帧时分位数、Lua 内存增量与战斗统计。",
			en = "Prints elapsed time, live frame-time percentiles, Lua GC memory delta, and combat telemetry for the active scenario benchmark.",
		},
		source = "gamemode/d3bot/sv_scenario_bench.lua",
	},

	{
		id = "act_d3bot_benchmark",
		realm = "server",
		kind = "action",
		command = "d3bot_benchmark",
		category = "tools",
		name = { zh = "DEbot 寻路核心微基准测试", en = "DEbot pathfinding micro-benchmark" },
		desc = {
			zh = "对空间网格最近节点查询、D3botNav/SourceNav A* 寻路与二叉最小堆优先队列运行确定性微基准，并与当前地图 baseline 对比。",
			en = "Runs deterministic micro-benchmarks for spatial hash nearest-node lookup, A* pathfinding, and binary min-heap queue against the map baseline.",
		},
		source = "gamemode/d3bot/sv_benchmark.lua",
		danger = true,
	},

	{
		id = "act_d3bot_profile_run",
		realm = "server",
		kind = "action",
		command = "d3bot_profile_run",
		category = "tools",
		name = { zh = "DEbot 内置迷你 Profiler (10秒采样)", en = "DEbot Mini Profiler (10s capture)" },
		desc = {
			zh = "无界面服务端函数热点采样 10 秒，输出按子系统与 DEbot 文件归因的 Self/Inclusive 耗时、高频调用与单次卡顿尖峰报告到 data/d3bot/benchmarks/profiles/。",
			en = "Runs a 10-second headless server function profiler and saves subsystem/DEbot Self & Inclusive hotspot and spike reports to data/d3bot/benchmarks/profiles/.",
		},
		source = "gamemode/d3bot/sv_mini_profiler.lua",
		danger = true,
	},
}

-- ============================================================================
-- 内部缓存：按 ID / 按端 / 按分类建立索引，避免每帧遍历
-- ============================================================================
local ByID = {}
local ClientOptions = {}
local ServerOptions = {}
local ByCategory = {}

-- ============================================================================
-- 设置镜像事实推导（不再手抄）：realm/kind/cvar/default/min/max/enum
-- 全部来自 ZS_OPTION_DESCRIPTORS[key]——与选项面板共用同一描述符，零漂移。
-- ============================================================================
for _, opt in ipairs(ZS_DEBUG.Options) do
	if opt.key then
		local d = ZS_OPTION_DESCRIPTORS[opt.key]
		local dbg = d and d.debug
		opt.cvar = opt.key
		if dbg then
			opt.realm = dbg.realm
			opt.kind = dbg.kind
			opt.default = dbg.default
			opt.min = dbg.min
			opt.max = dbg.max
			opt.decimals = dbg.decimals
			opt.enum = dbg.enum
		end
	end
end

for _, opt in ipairs(ZS_DEBUG.Options) do
	ByID[opt.id] = opt
	opt.category = opt.category or "system"

	if opt.realm == "server" then
		ServerOptions[#ServerOptions + 1] = opt
	else
		ClientOptions[#ClientOptions + 1] = opt
	end

	local bucket = ByCategory[opt.category]
	if not bucket then
		bucket = {}
		ByCategory[opt.category] = bucket
	end
	bucket[#bucket + 1] = opt
end

ZS_DEBUG.ByID = ByID
ZS_DEBUG.ClientOptions = ClientOptions
ZS_DEBUG.ServerOptions = ServerOptions
ZS_DEBUG.ByCategory = ByCategory

-- ============================================================================
-- 服务端允许被客户端改写的 ConVar 白名单（安全边界）
-- 只有登记在注册表里的 server 端开关才允许通过调试菜单修改。
-- ============================================================================
ZS_DEBUG.ServerCvarWhitelist = {}
for _, opt in ipairs(ServerOptions) do
	if opt.kind ~= "action" and opt.cvar then
		ZS_DEBUG.ServerCvarWhitelist[opt.cvar] = opt
	end
end

-- ============================================================================
-- 服务端允许被客户端触发的诊断命令白名单（安全边界）
-- ============================================================================
ZS_DEBUG.ServerCommandWhitelist = {}
for _, opt in ipairs(ServerOptions) do
	if opt.kind == "action" and opt.command then
		ZS_DEBUG.ServerCommandWhitelist[opt.command] = opt
	end
end

-- ============================================================================
-- 语言判定：中文环境返回 true
-- 客户端读 gmod_language；服务端固定中文（与服务端控制台输出习惯一致）
-- ============================================================================
local function IsChinese()
	if not CLIENT then return true end

	local cvar = GetConVar and GetConVar("gmod_language")
	local lang = cvar and cvar:GetString() or "zh-CN"

	-- 以 en 开头的语言（en / en-PT）走英文，其余一律回落中文
	return not string.match(lang or "", "^en")
end

-- ============================================================================
-- ZS_DEBUG.Text(tbl) — 从 { zh = ..., en = ... } 中取出当前语言文本
-- ============================================================================
function ZS_DEBUG.Text(tbl)
	if type(tbl) ~= "table" then return tostring(tbl or "") end

	if IsChinese() then
		return tbl.zh or tbl.en or ""
	end

	return tbl.en or tbl.zh or ""
end

-- ============================================================================
-- ZS_DEBUG.TextFor(pl, tbl) — 按指定玩家的语言取文本（服务端给玩家发提示用）
-- 客户端调用时直接回落到 ZS_DEBUG.Text。
-- ============================================================================
function ZS_DEBUG.TextFor(pl, tbl)
	if type(tbl) ~= "table" then return tostring(tbl or "") end

	if not SERVER or not IsValid(pl) then
		return ZS_DEBUG.Text(tbl)
	end

	local lang = pl:GetInfo("gmod_language_rep") or "zh-CN"
	if string.match(lang, "^en") then
		return tbl.en or tbl.zh or ""
	end

	return tbl.zh or tbl.en or ""
end

-- ============================================================================
-- ZS_DEBUG.CategoryName(id) — 取分类显示名
-- ============================================================================
function ZS_DEBUG.CategoryName(id)
	for _, cat in ipairs(ZS_DEBUG.Categories) do
		if cat.id == id then return ZS_DEBUG.Text(cat.name) end
	end
	return id
end

-- ============================================================================
-- ZS_DEBUG.ClampValue(opt, raw) — 按选项定义规整取值
-- 返回：规范化后的字符串；非法时返回 nil
-- ============================================================================
function ZS_DEBUG.ClampValue(opt, raw)
	if not opt then return nil end

	local str = tostring(raw)

	if opt.kind == "bool" then
		local num = tonumber(str)
		if num == 1 or str == "true" then return "1" end
		if num == 0 or str == "false" then return "0" end
		return nil
	end

	if opt.kind == "int" then
		local num = tonumber(str)
		if not num then return nil end

		if opt.min then num = math.max(num, opt.min) end
		if opt.max then num = math.min(num, opt.max) end

		return tostring(math.floor(num + 0.5))
	end

	if opt.kind == "float" then
		local num = tonumber(str)
		if not num then return nil end

		if opt.min then num = math.max(num, opt.min) end
		if opt.max then num = math.min(num, opt.max) end

		local dec = math.max(0, math.floor(tonumber(opt.decimals) or 1))
		return string.format("%." .. tostring(dec) .. "f", num)
	end

	return str
end

-- ============================================================================
-- ZS_DEBUG.ReadValue(opt) — 读取选项当前值（字符串）；ConVar 不存在时返回 nil
-- ============================================================================
function ZS_DEBUG.ReadValue(opt)
	if not opt or not opt.cvar then return nil end

	local cvar = GetConVar and GetConVar(opt.cvar)
	if not cvar then return nil end

	return cvar:GetString()
end

-- ============================================================================
-- ZS_DEBUG.ValueLabel(opt, value) — 把取值转成便于阅读的显示文本
-- 例：bool -> 开 / 关；int 且有 enum -> 枚举文案；int -> 数字
-- ============================================================================
local LABEL_ON = { zh = "开", en = "On" }
local LABEL_OFF = { zh = "关", en = "Off" }
local LABEL_UNKNOWN = { zh = "未注册", en = "Not registered" }

function ZS_DEBUG.ValueLabel(opt, value)
	if value == nil then return ZS_DEBUG.Text(LABEL_UNKNOWN) end

	if opt.kind == "bool" then
		return ZS_DEBUG.Text(value == "1" and LABEL_ON or LABEL_OFF)
	end

	if opt.enum then
		local entry = opt.enum[tonumber(value)]
		if entry then return ZS_DEBUG.Text(entry) end
	end

	return tostring(value)
end
