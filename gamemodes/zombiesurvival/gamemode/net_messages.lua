-- ============================================================
-- net_messages.lua — 网络消息 ID 常量表（服务端/客户端共享）
-- 集中定义所有 net.Start / net.Receive 使用的消息字符串。
-- 新增消息：在此登记一行，并在调用处使用 NET_MSG 常量引用，
-- 避免手写字符串拼写错误。
-- 本表即注册表：服务端注册由 init.lua GM:AddNetworkStrings 从本表
-- 全量推导（不再手写平行注册清单），故登记一行 = 完成注册 + 常量引用。
-- ============================================================
NET_MSG = {
	-- 回合与游戏状态类消息
	GAMESTATE = "zs_gamestate",
	WAVESTART = "zs_wavestart",
	WAVEEND = "zs_waveend",
	LASTHUMAN = "zs_lasthuman",
	GAMEMODECALL = "zs_gamemodecall",
	TUTORIAL_DONE = "zs_tutorial_done",
	LASTHUMANPOS = "zs_lasthumanpos",
	ENDROUND = "zs_endround",
	CENTERNOTIFY = "zs_centernotify",
	TOPNOTIFY = "zs_topnotify",
	ZVOLS = "zs_zvols",
	NEXTBOSS = "zs_nextboss",
	CLASSUNLOCK = "zs_classunlock",
	-- 印记腐化/恢复与玩家状态类消息
	SIGILCORRUPTED = "zs_sigilcorrupted",
	SIGILUNCORRUPTED = "zs_sigiluncorrupted",
	SURVIVOR = "zs_survivor",
	ITEMSTOCK = "zs_itemstock",
	PLAYERREDEEMED = "zs_playerredeemed",
	DOHULLS = "zs_dohulls",
	PENALTY = "zs_penalty",
	NEXTRESUPPLYUSE = "zs_nextresupplyuse",
	STOWAGECACHES = "zs_stowagecaches",
	-- 生涯统计类消息
	LIFESTATS = "zs_lifestats",
	LIFESTATSBD = "zs_lifestatsbd",
	LIFESTATSHD = "zs_lifestatshd",
	LIFESTATSBE = "zs_lifestatsbe",
	-- Boss 生成/击杀类消息
	BOSS_SPAWNED = "zs_boss_spawned",
	BOSS_SLAIN = "zs_boss_slain",
	-- 得分与屏幕提示类消息
	COMMISSION = "zs_commission",
	HEALOTHER = "zs_healother",
	HEALBY = "zs_healby",
	BUFFBY = "zs_buffby",
	BUFFWITH = "zs_buffwith",
	REPAIROBJECT = "zs_repairobject",
	WORLDHINT = "zs_worldhint",
	HONMENTION = "zs_honmention",
	FLOATSCORE = "zs_floatscore",
	FLOATSCORE_VEC = "zs_floatscore_vec",
	-- 伤害与部位损伤类消息
	ZCLASS = "zs_zclass",
	DMG = "zs_dmg",
	DMG_PROP = "zs_dmg_prop",
	LEGDAMAGE = "zs_legdamage",
	ARMDAMAGE = "zs_armdamage",
	-- 弹药与起始资产类消息
	EXTRASTARTINGWORTH = "zs_extrastartingworth",
	AMMOPICKUP = "zs_ammopickup",
	AMMOGIVE = "zs_ammogive",
	AMMOGIVEN = "zs_ammogiven",
	-- 可部署物与消耗品类消息
	DEPLOYABLELOST = "zs_deployablelost",
	DEPLOYABLECLAIM = "zs_deployableclaim",
	DEPLOYABLEOUT = "zs_deployableout",
	TRINKETCONSUMED = "zs_trinketconsumed",
	NAILREMOVED = "zs_nailremoved",
	-- 重铸/换职业类消息
	REMANTLERCONTENT = "zs_remantlercontent",
	WEAPON_CUSTOMIZE = "zs_weapon_customize", -- 武器改造配件同步（客户端 → 服务端鉴权后 NWString 广播）
	CLASSUNLOCKSTATE = "zs_classunlockstate",
	CHANGECLASS = "zs_changeclass",
	CURRENTROUND = "zs_currentround",
	ZSFRIEND = "zs_zsfriend",
	ZSFRIENDADDED = "zs_zsfriendadded",
	NAMECARD = "zs_namecard", -- 名片选择上报（客户端 → 服务端鉴权后 NWString 广播）
	-- 巢穴建造与观察类消息
	REMANTLECONF = "zs_remantleconf",
	NESTBUILT = "zs_nestbuilt",
	NESTSPEC = "zs_nestspec",
	TVCAMERA = "zs_tvcamera",
	-- 变异与库存类消息
	MUTATIONS_TABLE = "zs_mutations_table",
	INVENTORYITEM = "zs_inventoryitem",
	TRYCRAFT = "zs_trycraft",
	UPDATEALTSELWEP = "zs_updatealtselwep",
	INVITEM = "zs_invitem",
	INVGIVEN = "zs_invgiven",
	WIPEINVENTORY = "zs_wipeinventory",
	-- 技能树类消息
	SKILLS_ACTIVE = "zs_skills_active",
	SKILLS_UNLOCKED = "zs_skills_unlocked",
	SKILLS_DESIRED = "zs_skills_desired",
	SKILL_IS_DESIRED = "zs_skill_is_desired",
	SKILL_IS_UNLOCKED = "zs_skill_is_unlocked",
	SKILLS_ALL_DESIRED = "zs_skills_all_desired",
	SKILL_SET_DESIRED = "zs_skill_set_desired",
	SKILLS_INIT = "zs_skills_init",
	SKILLS_RESET = "zs_skills_reset",
	SKILLS_REMORT = "zs_skills_remort",
	SKILLS_NEXTRESET = "zs_skills_nextreset",
	SKILLS_NOTIFY = "zs_skills_notify",
	SKILLS_REFUNDED = "zs_skills_refunded",
	-- 击杀反馈与状态类消息
	CROW_KILL_CROW = "zs_crow_kill_crow",
	PL_KILL_PL = "zs_pl_kill_pl",
	PLS_KILL_PL = "zs_pls_kill_pl",
	PL_KILL_SELF = "zs_pl_kill_self",
	DEATH = "zs_death",
	AFK_STATE = "zs_afk_state",
	-- 钉枪配置与幽灵预览类消息
	NAILPLACER_SPAWN = "zs_nailplacer_spawn",
	NAILPLACER_MENU = "zs_nailplacer_menu",
	NAILPLACER_MODELCHECK = "zs_nailplacer_modelcheck",
	NAILPLACER_BADMODEL = "zs_nailplacer_badmodel",
	NAILPLACER_LEVELCFG = "zs_nailplacer_levelcfg",
	NAILPLACER_LEVELRULES = "zs_nailplacer_levelrules",
	NAILPLACER_GHOSTS = "zs_nailplacer_ghosts",
	NAILPLACER_SETLEVEL = "zs_nailplacer_setlevel",
	-- 自定义弹药与特殊武器类消息
	CUSAMMO = "cusammo",
	CUSAMMO_REMOVEALL = "cusammo_removeall",
	ELECTROHAMMER_SKILL = "zs_electrohammer_skill",
	TELEPORTDAGGERCOOLDOWN = "TeleportDaggerCooldown",
	PLATINUM_STAR_WORLD = "zs_platinum_star_world",
	THEWORLD_SCREENFX = "zs_theworld_screenfx",
	THEWORLD_ENDFX = "zs_theworld_endfx",
	BOX_REWARD = "zs_box_reward",
	DEMONBLADE_SLAY = "DemonBlade_Slay",
	DEMONBLADE_EVADE = "DemonBlade_Evade",
	BUFFGUN_SELECT = "zs_buffgun_select",
	SPAWNMENU = "zs_spawnmenu",
	LASTSPAWNCHOICE = "zs_lastspawnchoice", -- 服务器将最终分配阵营回写客户端本地 cvar（zs_lastspawnchoice）
	-- PvE 倒地系统消息
	ZSDOWNED = "zs_zsdowned",       -- 玩家进入倒地（虚血+次数）
	ZSTRUEDEATH = "zs_zstruedeath", -- 玩家真死（变僵尸）
	ZSRESCUE = "zs_zsrescue",       -- 玩家开始救援倒地队友（读条）
	-- 语音提示类消息（voice_ 前缀为语音预留）
	VOICE_EYEPAIN = "voice_eyepain",
	VOICE_GIVEAMMO = "voice_giveammo",
	VOICE_DEATH = "voice_death",
	VOICE_ZOMBIEDEATH = "voice_zombiedeath",
	VOICE_PAIN = "voice_pain",
	VOICE_ZOMBIEPAIN = "voice_zombiepain",
	-- 调试菜单类消息（!debugmenu / zs_debugmenu）
	DEBUGMENU = "zs_debugmenu",             -- 客户端 → 服务端：取状态 / 改写服务端 ConVar / 执行诊断命令
	DEBUGMENU_STATE = "zs_debugmenu_state", -- 服务端 → 客户端：调试项取值快照与单项更新
	-- DEbot 导航网格与路径调试消息
	D3BOT_NAVMESH = "D3bot Map NavMesh",             -- 服务端 → 客户端：全量导航网格预览同步
	D3BOT_NAVMESH_DELTA = "D3bot Map NavMesh Delta", -- 服务端 → 客户端：增量导航网格节点/连接更新
	D3BOT_DEBUG_PATH = "D3bot Debug Path",           -- 服务端 → 客户端：寻路调试折线坐标同步
	D3BOT_NAVMESH_EDITOR_CMD = "D3bot NavMesh Editor Cmd",     -- 客户端 → 服务端：路径编辑器指令与准星目标同步
	D3BOT_NAVMESH_EDITOR_STATE = "D3bot NavMesh Editor State", -- 服务端 → 客户端：路径编辑器状态/选区/撤销栈同步
	D3BOT_NAVMESH_DEBUG_OVERLAY = "D3bot NavMesh Debug Overlay", -- 服务端 → 客户端：按需下发 Live 流场/黑名单/死亡热区叠加层
	D3BOT_NAVMESH_VALIDATE = "D3bot NavMesh Validate",           -- 服务端 → 客户端：网格质检报告同步
	D3BOT_RECAST_OVERLAY = "D3bot Recast Overlay",               -- 服务端 → 客户端：按需下发 Recast 3D 可行走三角网格可视化
	D3BOT_TRACERT_STATE = "D3bot Tracert State",                 -- 服务端 → 客户端：僵尸全过程追踪 HUD 与视角同步
	D3BOT_TRACERT_CMD = "D3bot Tracert Cmd",                     -- 客户端 → 服务端：追踪器目标切换/视角/自杀控制指令
	D3BOT_TRACERT_LIST = "D3bot Tracert List",                   -- 服务端 → 客户端：僵尸机器人选择列表同步
	-- 轻量 UI 音效与开发热重载消息（替代 SendLua 字符串编译与 254B 截断）
	UI_SOUND = "zs_uisound",
	DEVRELOAD = "zs_devreload",
}
