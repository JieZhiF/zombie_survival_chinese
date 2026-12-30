-- 本文件负责管理击杀图标（killicon）的注册、查找以及击杀/死亡信息的网络消息处理和屏幕显示

-- 检查killicon系统是否支持GetFont方法，如果不支持则扩展killicon库的功能
if not killicon.GetFont then
	-- 保存原始的killicon.AddFont和killicon.Add函数引用
	local OldAddFont = killicon.AddFont
	local OldAdd = killicon.Add

	-- 存储所有通过字体注册的击杀图标信息（类名 -> {字体名, 字符, 颜色}）
	local storedfonts = {}
	-- 存储所有通过纹理注册的击杀图标信息（类名 -> {纹理路径, 颜色}）
	local storedicons = {}

	-- 扩展killicon.AddFont：在调用原始函数的同时，将注册信息缓存到storedfonts表中
	function killicon.AddFont(sClass, sFont, sLetter, cColor)
		cColor = cColor or color_white
		storedfonts[sClass] = {sFont, sLetter, cColor}
		return OldAddFont(sClass, sFont, sLetter, cColor)
	end

	-- 扩展killicon.Add：在调用原始函数的同时，将注册信息缓存到storedicons表中
	function killicon.Add(sClass, sTexture, cColor)
		cColor = cColor or color_white
		storedicons[sClass] = {sTexture, cColor}
		return OldAdd(sClass, sTexture, cColor)
	end

	-- 添加killicon.AddAlias方法：为指定类名创建一个别名，指向已注册的基础类图标
	function killicon.AddAlias(sClass, sBaseClass)
		if storedfonts[sBaseClass] then
			return killicon.AddFont(sClass, storedfonts[sBaseClass][1], storedfonts[sBaseClass][2], storedfonts[sBaseClass][3])
		elseif storedicons[sBaseClass] then
			return killicon.Add(sClass, storedicons[sBaseClass][1], storedicons[sBaseClass][2])
		end
	end

	-- 获取指定类名的击杀图标（优先查找字体图标，再查找纹理图标）
	function killicon.Get(sClass)
		return killicon.GetFont(sClass) or killicon.GetIcon(sClass)
	end

	-- 获取指定类名的字体图标信息
	function killicon.GetFont(sClass)
		return storedfonts[sClass]
	end

	-- 获取指定类名的纹理图标信息
	function killicon.GetIcon(sClass)
		return storedicons[sClass]
	end
end

-- 基础击杀图标注册：使用zsdeathnoticecs字体，默认字母"C"
killicon.AddFont("default", "zsdeathnoticecs", "C")
killicon.AddFont("suicide", "zsdeathnoticecs", "C")
killicon.AddFont("player", "zsdeathnoticecs", "C")
killicon.AddFont("worldspawn", "zsdeathnoticecs", "C")
killicon.AddFont("func_move_linear", "zsdeathnoticecs", "C")
killicon.AddFont("func_rotating", "zsdeathnoticecs", "C")
killicon.AddFont("trigger_hurt", "zsdeathnoticecs", "C")

-- 物理投射物击杀图标：使用zsdeathnotice字体，字母"9"
killicon.AddFont("prop_physics", "zsdeathnotice", "9")
killicon.AddFont("prop_physics_respawnable", "zsdeathnotice", "9")
killicon.AddFont("prop_physics_multiplayer", "zsdeathnotice", "9")
killicon.AddFont("func_physbox", "zsdeathnotice", "9")

-- 基础武器击杀图标（HL2原版武器）
killicon.AddFont("weapon_smg1", "zsdeathnotice", "/")
killicon.AddFont("weapon_357", "zsdeathnotice", ".")
killicon.AddFont("weapon_ar2", "zsdeathnotice", "2")
killicon.AddFont("crossbow_bolt", "zsdeathnotice", "1")
killicon.AddFont("weapon_shotgun", "zsdeathnotice", "0")
killicon.AddFont("rpg_missile", "zsdeathnotice", "3")
killicon.AddFont("npc_grenade_frag", "zsdeathnotice", "4")
killicon.AddFont("weapon_pistol", "zsdeathnotice", "-")
killicon.AddFont("prop_combine_ball", "zsdeathnotice", "8")
killicon.AddFont("grenade_ar2", "zsdeathnotice", "7")
killicon.AddFont("weapon_stunstick", "zsdeathnotice", "!")
killicon.AddFont("weapon_slam", "zsdeathnotice", "*")
killicon.AddFont("weapon_crowbar", "zsdeathnotice", "6")

-- 特殊效果击杀图标
killicon.Add("headshot", "zombiesurvival/killicons/zs_headshot")
killicon.Add("redeem", "killicon/redeem_v2")

-- ============================================================
-- 僵尸类击杀图标注册
-- ============================================================
-- 基础僵尸
killicon.Add("weapon_zs_zombie", "zombiesurvival/killicons/zombie")
killicon.Add("weapon_zs_zombie_gore_blaster", "zombiesurvival/killicons/zombie", Color(255, 0, 0))
-- 骷髅类僵尸
killicon.Add("weapon_zs_skeleton", "zombiesurvival/killicons/skeletal_walker")
killicon.Add("weapon_zs_skeletallurker", "zombiesurvival/killicons/skeletal_lurker")
-- 新鲜尸体/敏捷尸体/经典僵尸/超级僵尸
killicon.Add("weapon_zs_freshdead", "zombiesurvival/killicons/fresh_dead")
killicon.Add("weapon_zs_agiledead", "zombiesurvival/killicons/fresh_dead")
killicon.Add("weapon_zs_classiczombie", "zombiesurvival/killicons/fresh_dead")
killicon.Add("weapon_zs_superzombie", "zombiesurvival/killicons/fresh_dead")
-- 躯干/腿部类僵尸
killicon.Add("weapon_zs_zombietorso", "zombiesurvival/killicons/torso")
killicon.Add("weapon_zs_fastzombietorso", "zombiesurvival/killicons/fast_torso")
killicon.Add("weapon_zs_fastzombietorso_slingshot", "zombiesurvival/killicons/fast_torso", Color(163, 94, 99))
-- 阴影类僵尸
killicon.Add("weapon_zs_shadowlurker", "zombiesurvival/killicons/skeletal_lurker", Color(20, 20, 20))
killicon.Add("weapon_zs_shadowwalker", "zombiesurvival/killicons/skeletal_walker", Color(50, 50, 50))
-- 腿部类特殊僵尸
killicon.Add("weapon_zs_zombielegs", "zombiesurvival/killicons/legs")
killicon.Add("weapon_zs_fastzombielegs", "zombiesurvival/killicons/fast_legs")
killicon.Add("weapon_zs_asskicker", "zombiesurvival/killicons/legs")
killicon.Add("weapon_zs_shitslapper", "zombiesurvival/killicons/torso")
-- 梦魇类僵尸
killicon.Add("weapon_zs_nightmare", "zombiesurvival/killicons/nightmare2")
killicon.Add("weapon_zs_anightmare", "zombiesurvival/killicons/ancient_nightmare")
-- 呕吐/搔痒类僵尸
killicon.Add("weapon_zs_pukepus", "zombiesurvival/killicons/pukepus")
killicon.Add("weapon_zs_ticklemonster", "zombiesurvival/killicons/tickle")
-- 乌鸦僵尸
killicon.Add("weapon_zs_crow", "zombiesurvival/killicons/crow")
-- 快速僵尸
killicon.Add("weapon_zs_fastzombie", "zombiesurvival/killicons/fastzombie")
killicon.Add("weapon_zs_fastzombie_slingshot", "zombiesurvival/killicons/fastzombie", Color(163, 94, 99))
-- 毒僵尸
killicon.Add("weapon_zs_poisonzombie", "zombiesurvival/killicons/poisonzombie")
killicon.Add("weapon_zs_wildpoisonzombie", "zombiesurvival/killicons/poisonzombie", Color(190, 240, 0))
killicon.Add("weapon_zs_chemzombie", "zombiesurvival/killicons/chemzombie")
-- 食尸鬼类
killicon.Add("weapon_zs_ghoul", "zombiesurvival/killicons/ghoul")
killicon.Add("weapon_zs_chilledghoul", "zombiesurvival/killicons/ghoul", Color(20, 20, 250))
killicon.Add("weapon_zs_elderghoul", "zombiesurvival/killicons/ghoul", Color(170, 220, 0))
killicon.Add("dummy_chemzombie", "zombiesurvival/killicons/chemzombie")
-- 幽灵类僵尸
killicon.Add("weapon_zs_wraith", "zombiesurvival/killicons/wraithv2")
-- 头蟹类
killicon.Add("weapon_zs_headcrab", "zombiesurvival/killicons/headcrab")
killicon.Add("weapon_zs_doomcrab", "zombiesurvival/killicons/headcrab", Color(25, 25, 25))
killicon.Add("weapon_zs_fastheadcrab", "zombiesurvival/killicons/fastheadcrab")
killicon.Add("weapon_zs_bloodsucker_headcrab", "zombiesurvival/killicons/fastheadcrab", Color(175, 100, 100))
killicon.Add("weapon_zs_poisonheadcrab", "zombiesurvival/killicons/poisonheadcrab")
killicon.Add("weapon_zs_barbedheadcrab", "zombiesurvival/killicons/poisonheadcrab", Color(236, 218, 0))
-- 投射物类
killicon.Add("projectile_poisonspit", "zombiesurvival/killicons/projectile_poisonspit")
killicon.Add("projectile_poisonflesh", "zombiesurvival/killicons/projectile_poisonflesh")
killicon.Add("projectile_poisonpuke", "zombiesurvival/killicons/pukepus")
-- 特殊效果类
killicon.Add("weapon_zs_special_wow", "sprites/glow04_noz")
killicon.Add("weapon_zs_coolwisp", "sprites/glow04_noz", Color(0, 180, 255))
killicon.Add("projectile_wispball", "sprites/glow04_noz")
-- 血肉爬行/臃肿僵尸
killicon.Add("weapon_zs_fleshcreeper", "zombiesurvival/killicons/fleshcreeper")
killicon.Add("weapon_zs_bloatedzombie", "zombiesurvival/killicons/bloatedzombie")
killicon.Add("weapon_zs_vilebloatedzombie", "zombiesurvival/killicons/bloatedzombie", Color(10, 94, 0))
-- 巨量出血/出血孩子类
killicon.Add("weapon_zs_gigagorechild", "zombiesurvival/killicons/gigagorechild")
killicon.Add("weapon_zs_gorechild", "zombiesurvival/killicons/gorechild")
killicon.Add("weapon_zs_gigashadowchild", "zombiesurvival/killicons/gigagorechild", Color(0, 0, 0))
killicon.Add("weapon_zs_shadowgorechild", "zombiesurvival/killicons/gorechild", Color(0, 0, 0))
-- 阴影/骨网/吞噬类
killicon.Add("weapon_zs_shade", "zombiesurvival/killicons/shadev2", Color(0, 50, 255))
killicon.Add("weapon_zs_bonemesh", "zombiesurvival/killicons/bonemesh")
killicon.Add("projectile_bonemesh", "zombiesurvival/killicons/projectile_bonemesh")
killicon.Add("projectile_doomcrab", "zombiesurvival/killicons/projectile_bonemesh", Color(30, 30, 30))
-- 红色骨髓/撕裂者/吞噬者
killicon.Add("weapon_zs_redmarrow", "zombiesurvival/killicons/skeletal_walker", Color(255,0,0))
killicon.Add("weapon_zs_lacerator", "zombiesurvival/killicons/lacerator")
killicon.Add("weapon_zs_lacerator_charging", "zombiesurvival/killicons/lacerator", Color(180, 45, 0))
killicon.Add("weapon_zs_devourer", "zombiesurvival/killicons/devourer")
killicon.Add("projectile_devourer", "zombiesurvival/killicons/devourer")
-- 冰霜阴影/根除者/嚎叫者
killicon.Add("weapon_zs_frostshade", "zombiesurvival/killicons/shadev2", Color(0, 190, 255))
killicon.Add("projectile_shadeice", "zombiesurvival/killicons/projectile_shadeice")
killicon.Add("status_frostshadeshield", "zombiesurvival/killicons/shadev2", Color(0, 190, 255))
killicon.Add("weapon_zs_eradicator", "zombiesurvival/killicons/poisonzombie", Color(66, 0, 0))
killicon.Add("weapon_zs_howler", "zombiesurvival/killicons/howler")
killicon.Add("weapon_zs_extinctioncrab", "zombiesurvival/killicons/fastheadcrab", Color(100, 20, 0))
killicon.Add("projectile_extinctioncrab", "zombiesurvival/killicons/fastheadcrab", Color(100, 20, 0))
killicon.Add("weapon_zs_ironarmor", "zombiesurvival/killicons/zombie", Color(80, 210, 120))
-- 冰霜亡魂/骷髅骗术/折磨幽灵/毒气食尸鬼/电子僵尸
killicon.Add("weapon_zs_frigidrevenant", "zombiesurvival/killicons/skeletal_walker", Color(50, 90, 135))
killicon.Add("weapon_zs_skelesham", "zombiesurvival/killicons/skeletal_walker", Color(220, 200, 150))
killicon.Add("weapon_zs_tormentedwraith", "zombiesurvival/killicons/wraithv2", Color(190, 255, 190))
killicon.Add("weapon_zs_noxiousghoul", "zombiesurvival/killicons/ghoul", Color(230, 130, 190))
killicon.Add("weapon_zs_electron", "zombiesurvival/killicons/weapon_zs_electron")

-- ============================================================
-- 炮塔类击杀图标
-- ============================================================
killicon.Add("prop_gunturret", "zombiesurvival/killicons/weapon_zs_gunturret2")
killicon.Add("prop_gunturret_assault", "zombiesurvival/killicons/weapon_zs_assaultturret.png")
killicon.Add("prop_gunturret_buckshot", "zombiesurvival/killicons/weapon_zs_gunturret_buckshot")
killicon.Add("prop_gunturret_rocket", "zombiesurvival/killicons/weapon_zs_gunturret_rocket")
killicon.AddFont("weapon_zs_gunturretcontrol", "zsdeathnotice", "*")
killicon.Add("weapon_zs_gunturret", "zombiesurvival/killicons/weapon_zs_gunturret2")
killicon.Add("weapon_zs_gunturret_assault", "zombiesurvival/killicons/weapon_zs_assaultturret.png")
killicon.Add("weapon_zs_gunturret_buckshot", "zombiesurvival/killicons/weapon_zs_gunturret_buckshot")
killicon.Add("weapon_zs_gunturret_rocket", "zombiesurvival/killicons/weapon_zs_gunturret_rocket")

-- ============================================================
-- 投掷物/爆炸物类击杀图标
-- ============================================================
killicon.AddFont("projectile_zsgrenade", "zsdeathnotice", "4")
killicon.Add("projectile_proxymine", "zombiesurvival/killicons/weapon_zs_proxymine")
killicon.AddFont("weapon_zs_grenade", "zsdeathnotice", "4")
killicon.AddFont("weapon_zs_zegrenade", "zsdeathnotice", "4")
killicon.Add("weapon_zs_proxymine", "zombiesurvival/killicons/weapon_zs_proxymine")
killicon.Add("weapon_zs_detpack", "zombiesurvival/killicons/weapon_zs_detpack2")
killicon.Add("prop_detpack", "zombiesurvival/killicons/weapon_zs_detpack2")
killicon.Add("weapon_zs_detpackremote", "zombiesurvival/killicons/weapon_zs_detpack2")

-- ============================================================
-- 枪械类击杀图标（zsdeathnoticecs字体）
-- ============================================================
killicon.AddFont("weapon_zs_stubber", "zsdeathnoticecs", "n")
killicon.AddFont("weapon_zs_zestubber", "zsdeathnoticecs", "n")
killicon.AddFont("weapon_zs_hunter", "zsdeathnoticecs", "r")
killicon.Add("weapon_zs_spinfusor", "zombiesurvival/killicons/weapon_zs_spinfusor2")
killicon.Add("projectile_disc", "zombiesurvival/killicons/weapon_zs_spinfusor")
killicon.AddFont("weapon_zs_tosser", "zsdeathnotice", "/")
killicon.Add("weapon_zs_hurricane", "zombiesurvival/killicons/weapon_zs_hurricane2")
killicon.AddFont("weapon_zs_owens", "zsdeathnotice", "-")
killicon.AddFont("weapon_zs_battleaxe", "zsdeathnoticecs", "y")
killicon.AddFont("weapon_zs_zebattleaxe", "zsdeathnoticecs", "y")
killicon.AddFont("weapon_zs_boomstick", "zsdeathnotice", "0")
killicon.Add("weapon_zs_annabelle", "zombiesurvival/killicons/weapon_zs_annabelle2")
killicon.AddFont("weapon_zs_silencer", "zsdeathnoticecs", "d")
killicon.AddFont("weapon_zs_zesilencer", "zsdeathnoticecs", "d")
killicon.Add("weapon_zs_blaster", "zombiesurvival/killicons/weapon_zs_blaster")
killicon.Add("weapon_zs_sawedoff", "zombiesurvival/killicons/weapon_zs_sawedoff2")
killicon.AddFont("weapon_zs_eraser", "zsdeathnoticecs", "u")
killicon.AddFont("weapon_zs_zeeraser", "zsdeathnoticecs", "u")
killicon.Add("weapon_zs_tempest", "zombiesurvival/killicons/weapon_zs_tempest")
killicon.Add("weapon_zs_zetempest", "zombiesurvival/killicons/weapon_zs_tempest")
killicon.AddFont("weapon_zs_sweepershotgun", "zsdeathnoticecs", "k")
killicon.Add("weapon_zs_oberon", "zombiesurvival/killicons/weapon_zs_oberon2")
killicon.AddFont("weapon_zs_zesweeper", "zsdeathnoticecs", "k")
killicon.AddFont("weapon_zs_barricadekit", "zsdeathnotice", "3")
killicon.AddFont("weapon_zs_bulletstorm", "zsdeathnoticecs", "m")
killicon.AddFont("weapon_zs_zebulletstorm", "zsdeathnoticecs", "m")
killicon.AddFont("weapon_zs_crossbow", "zsdeathnotice", "1")
killicon.AddFont("projectile_arrow", "zsdeathnotice", "1")
killicon.Add("projectile_arrow_mini", "zombiesurvival/killicons/weapon_zs_artemis3")
killicon.Add("weapon_zs_artemis", "zombiesurvival/killicons/weapon_zs_artemis3")
killicon.AddFont("weapon_zs_deagle", "zsdeathnoticecs", "f")
killicon.AddFont("weapon_zs_zedeagle", "zsdeathnoticecs", "f")
killicon.AddFont("weapon_zs_glock3", "zsdeathnoticecs", "c")
killicon.AddFont("weapon_zs_zeglock", "zsdeathnoticecs", "c")
killicon.AddFont("weapon_zs_magnum", "zsdeathnotice", ".")
killicon.Add("weapon_zs_novacolt", "zombiesurvival/killicons/weapon_zs_novacolt2")
killicon.AddFont("weapon_zs_peashooter", "zsdeathnoticecs", "a")
killicon.AddFont("weapon_zs_smg", "zsdeathnoticecs", "x")
killicon.AddFont("weapon_zs_zesmg", "zsdeathnoticecs", "x")
killicon.AddFont("weapon_zs_swissarmyknife", "zsdeathnoticecs", "j")
killicon.AddFont("weapon_zs_pomendao", "zsdeathnoticecs", "j")
killicon.AddFont("weapon_zs_zeknife", "zsdeathnoticecs", "j")
killicon.AddFont("weapon_zs_uzi", "zsdeathnoticecs", "l")
killicon.AddFont("weapon_zs_inferno", "zsdeathnoticecs", "e")
killicon.AddFont("weapon_zs_zeinferno", "zsdeathnoticecs", "e")
killicon.AddFont("weapon_zs_m4", "zsdeathnoticecs", "w")
killicon.AddFont("weapon_zs_zem4", "zsdeathnoticecs", "w")
killicon.AddFont("weapon_zs_stm4", "zsdeathnoticecs", "w", Color(0,176,220))
killicon.AddFont("weapon_zs_superde", "zsdeathnoticecs", "f", Color(0,176,220))
killicon.AddFont("weapon_zs_reaper", "zsdeathnoticecs", "q")
killicon.AddFont("weapon_zs_crackler", "zsdeathnoticecs", "t")
killicon.AddFont("weapon_zs_pulserifle", "zsdeathnotice", "2")
killicon.AddFont("weapon_zs_akbar", "zsdeathnoticecs", "b")
killicon.AddFont("weapon_zs_zeakbar", "zsdeathnoticecs", "b")
killicon.AddFont("weapon_zs_ender", "zsdeathnoticecs", "v")
killicon.AddFont("weapon_zs_redeemers", "zsdeathnoticecs", "s")
killicon.AddFont("weapon_zs_juggernaut", "zsdeathnoticecs", "z")
killicon.AddFont("weapon_zs_amigo", "zsdeathnoticecs", "A")
killicon.AddFont("weapon_zs_zeamigo", "zsdeathnoticecs", "A")
killicon.Add("weapon_zs_gluon", "zombiesurvival/killicons/weapon_zs_gluon2")
killicon.Add("weapon_zs_aspirant", "zombiesurvival/killicons/weapon_zs_aspirant2")
killicon.AddFont("weapon_zs_flashbomb", "zsdeathnoticecs", "P")
killicon.AddFont("projectile_flashbomb", "zsdeathnoticecs", "P")
killicon.Add("weapon_zs_slugrifle", "zombiesurvival/killicons/weapon_zs_slugrifle2")
killicon.Add("weapon_zs_z9000", "zombiesurvival/killicons/weapon_zs_z9000")
killicon.Add("weapon_zs_waraxe", "zombiesurvival/killicons/weapon_zs_waraxe2")
killicon.Add("weapon_zs_fracture", "zombiesurvival/killicons/weapon_zs_fracture2")
killicon.Add("weapon_zs_molotov", "zombiesurvival/killicons/weapon_zs_molotov2")
killicon.Add("projectile_zsmolotov", "zombiesurvival/killicons/weapon_zs_molotov2")
killicon.Add("env_molotovflame", "zombiesurvival/killicons/weapon_zs_molotov2")
killicon.Add("weapon_zs_scar", "zombiesurvival/killicons/weapon_zs_scar2")
killicon.Add("weapon_zs_nexus", "zombiesurvival/killicons/weapon_zs_scar2")
killicon.Add("weapon_zs_quasar", "zombiesurvival/killicons/weapon_zs_quasar2")
killicon.Add("weapon_zs_inquisitor", "zombiesurvival/killicons/weapon_zs_inquisitor2")
killicon.Add("projectile_arrow_inq", "zombiesurvival/killicons/weapon_zs_inquisitor2")
killicon.Add("weapon_zs_longarm", "zombiesurvival/killicons/weapon_zs_longarm2")
killicon.AddFont("weapon_zs_minelayer", "zsdeathnotice", "3")
killicon.Add("projectile_impactmine", "zombiesurvival/killicons/impact_mine")
killicon.Add("projectile_impactmine_kin", "zombiesurvival/killicons/weapon_zs_enkindlermine.png")
killicon.Add("weapon_zs_jackhammer", "zombiesurvival/killicons/weapon_zs_jackhammer2")
killicon.AddFont("weapon_zs_quicksilver", "zsdeathnoticecs", "i")
killicon.AddFont("weapon_zs_zequicksilver", "zsdeathnoticecs", "i")
killicon.Add("weapon_zs_zeus", "zombiesurvival/killicons/weapon_zs_zeus")
killicon.Add("weapon_zs_charon", "zombiesurvival/killicons/weapon_zs_charon3")
killicon.Add("weapon_zs_slinger", "zombiesurvival/killicons/weapon_zs_slinger")
killicon.Add("weapon_zs_novablaster", "zombiesurvival/killicons/weapon_zs_novablaster2")
killicon.Add("weapon_zs_colossus", "zombiesurvival/killicons/weapon_zs_colossus3")
killicon.Add("weapon_zs_corgasgrenade", "zombiesurvival/killicons/weapon_zs_corgasgrenade2")
killicon.Add("projectile_corgasgrenade", "zombiesurvival/killicons/weapon_zs_corgasgrenade2")
killicon.Add("weapon_zs_crygasgrenade", "zombiesurvival/killicons/weapon_zs_corgasgrenade2", Color(0, 220, 220))
killicon.Add("projectile_crygasgrenade", "zombiesurvival/killicons/weapon_zs_corgasgrenade2", Color(0, 220, 220))
killicon.Add("weapon_zs_bloodshotbomb", "zombiesurvival/killicons/weapon_zs_corgasgrenade2", Color(220, 0, 0))
killicon.Add("weapon_zs_broadside", "zombiesurvival/killicons/weapon_zs_broadside2")
killicon.Add("weapon_zs_tithonus", "zombiesurvival/killicons/weapon_zs_tithonus2")
killicon.Add("weapon_zs_seditionist", "zombiesurvival/killicons/weapon_zs_seditionist2")
killicon.Add("weapon_zs_hyena", "zombiesurvival/killicons/weapon_zs_hyena")
killicon.Add("weapon_zs_barrage", "zombiesurvival/killicons/weapon_zs_barrage")
killicon.Add("weapon_zs_hephaestus", "zombiesurvival/killicons/weapon_zs_heph")
killicon.Add("weapon_zs_innervator", "zombiesurvival/killicons/weapon_zs_innervator2")
killicon.Add("weapon_zs_cosmos", "zombiesurvival/killicons/weapon_zs_cosmos2")
killicon.Add("weapon_zs_blareduct", "zombiesurvival/killicons/weapon_zs_blareduct2")
killicon.Add("weapon_zs_cinderrod", "zombiesurvival/killicons/weapon_zs_blareduct2")
killicon.Add("weapon_zs_shroud", "zombiesurvival/killicons/weapon_zs_shroud2")
killicon.Add("weapon_zs_stabber", "zombiesurvival/killicons/weapon_zs_stabber")
killicon.Add("weapon_zs_bulwark", "zombiesurvival/killicons/weapon_zs_bulwark2")
killicon.Add("weapon_zs_deathdealers", "zombiesurvival/killicons/weapon_zs_deathdealers")
killicon.Add("weapon_zs_galestorm", "zombiesurvival/killicons/weapon_zs_galestorm")
killicon.Add("weapon_zs_battlerifle", "zombiesurvival/killicons/weapon_zs_battlerifle")
killicon.Add("weapon_zs_eminence", "zombiesurvival/killicons/weapon_zs_eminence")
killicon.Add("weapon_zs_gladiator", "zombiesurvival/killicons/weapon_zs_gladiator")
killicon.Add("weapon_zs_medicrifle", "zombiesurvival/killicons/weapon_zs_convalescence")
killicon.Add("weapon_zs_ripper", "zombiesurvival/killicons/weapon_zs_ripper")
killicon.Add("weapon_zs_smelter", "zombiesurvival/killicons/weapon_zs_flakcannon")
killicon.Add("weapon_zs_avelyn", "zombiesurvival/killicons/weapon_zs_avelyn")
killicon.Add("weapon_zs_enderp", "zombiesurvival/killicons/weapon_zs_enderp")
killicon.Add("weapon_zs_asmd", "zombiesurvival/killicons/weapon_zs_asmd")
killicon.Add("weapon_zs_antidoteshot", "zombiesurvival/killicons/weapon_zs_purger.png")
killicon.Add("weapon_zs_onyx", "zombiesurvival/killicons/weapon_zs_onyx.png")
killicon.Add("weapon_zs_enkindler", "zombiesurvival/killicons/weapon_zs_enkindler.png")
killicon.Add("weapon_zs_renegade", "zombiesurvival/killicons/weapon_zs_renegade.png")
killicon.Add("weapon_zs_healingray", "zombiesurvival/killicons/weapon_zs_healingray.png")
killicon.Add("weapon_zs_proliferator", "zombiesurvival/killicons/weapon_zs_proliferator.png")
killicon.Add("weapon_zs_pollutor", "zombiesurvival/killicons/weapon_zs_proliferator.png")

-- 带颜色的特殊武器变体
killicon.AddFont("weapon_zs_origin12", "zsdeathnoticecs", "v", Color(160,32,240))
killicon.AddFont("weapon_zs_vepr12", "zsdeathnoticecs", "v",  Color(255,165,0))
killicon.AddFont("weapon_zs_81", "zsdeathnoticecs", "b", Color(255,165,0))
killicon.AddFont("weapon_zs_hunter_bear", "zsdeathnoticecs", "r", Color(255,165,0))
killicon.AddFont("weapon_zs_magnum_a", "zsdeathnotice", ".", Color(255,165,0))
killicon.AddFont("weapon_zs_famas_g2", "zsdeathnoticecs", "t", Color(0,176,220))
killicon.Add("weapon_zs_suicidebomb", "zombiesurvival/killicons/weapon_zs_detpack2", Color(105,105,105))
killicon.Add("weapon_zs_m82a3", "zombiesurvival/killicons/weapon_zs_renegade.png", Color(105,105,105))
killicon.AddFont("weapon_zs_teleportationdagger", "zsdeathnoticecs", "j", Color(255,165,0))

-- ============================================================
-- 近战武器类击杀图标
-- ============================================================
killicon.Add("weapon_zs_axe", "zombiesurvival/killicons/weapon_zs_axe")
killicon.Add("weapon_zs_sawhack", "zombiesurvival/killicons/weapon_zs_sawhack.png")
killicon.Add("weapon_zs_keyboard", "zombiesurvival/killicons/weapon_zs_keyboard")
killicon.Add("weapon_zs_sledgehammer", "zombiesurvival/killicons/weapon_zs_sledgehammer")
killicon.Add("weapon_zs_megamasher", "zombiesurvival/killicons/weapon_zs_megamasher2")
killicon.Add("weapon_zs_fryingpan", "zombiesurvival/killicons/weapon_zs_fryingpan")
killicon.Add("weapon_zs_pot", "zombiesurvival/killicons/weapon_zs_pot")
killicon.Add("weapon_zs_plank", "zombiesurvival/killicons/weapon_zs_plank")
killicon.Add("weapon_zs_hammer", "zombiesurvival/killicons/weapon_zs_hammer2")
killicon.Add("weapon_zs_hammer_r", "zombiesurvival/killicons/weapon_zs_hammer2", Color(50, 255, 50))
killicon.Add("weapon_zs_hammer_sp", "zombiesurvival/killicons/weapon_zs_hammer2", Color(0, 180, 255))
killicon.Add("weapon_zs_shovel", "zombiesurvival/killicons/weapon_zs_shovel")
killicon.Add("weapon_zs_hook", "zombiesurvival/killicons/weapon_zs_hook2")
killicon.Add("weapon_zs_meattenderizer", "zombiesurvival/killicons/weapon_zs_meattenderizer2")
killicon.Add("weapon_zs_lamp", "zombiesurvival/killicons/weapon_zs_lamp")
killicon.Add("weapon_zs_pipe", "zombiesurvival/killicons/weapon_zs_pipe")
killicon.Add("weapon_zs_wrench", "zombiesurvival/killicons/weapon_zs_wrench")
killicon.AddFont("weapon_zs_crowbar", "zsdeathnotice", "6")
killicon.AddFont("weapon_zs_stunbaton", "zsdeathnotice", "!")
killicon.Add("weapon_zs_bust", "zombiesurvival/killicons/weapon_zs_bust2")
killicon.Add("weapon_zs_butcherknife", "zombiesurvival/killicons/weapon_zs_butcherknife2")
killicon.Add("weapon_zs_butcherknifez", "zombiesurvival/killicons/butcher")
killicon.Add("weapon_zs_electrohammer", "zombiesurvival/killicons/weapon_zs_electrohammer")
killicon.Add("weapon_zs_specterviper", "zombiesurvival/killicons/weapon_zsw_spectreandviper.png")
killicon.Add("weapon_zs_flarepistol", "zombiesurvival/killicons/weapon_zsw_flarepistol.png")
killicon.Add("projectile_flare", "zombiesurvival/killicons/weapon_zsw_flarepistol.png")
killicon.Add("weapon_zs_annihilator", "zombiesurvival/killicons/weapon_zsw_annihilator.png")
killicon.Add("projectile_stickybomb", "zombiesurvival/killicons/weapon_zsw_annihilator.png")
killicon.Add("weapon_zs_grenadelocknload", "zombiesurvival/killicons/weapon_zsw_grenadelocknload.png")
killicon.Add("projectile_grenadelauncher", "zombiesurvival/killicons/weapon_zsw_grenadelocknload.png")
killicon.Add("prop_meathook", "zombiesurvival/killicons/weapon_zs_hook2")
killicon.Add("weapon_zs_kongolaxe", "zombiesurvival/killicons/weapon_zs_kongolaxe2")
killicon.Add("weapon_zs_fists", "zombiesurvival/killicons/weapon_zs_fists")
killicon.Add("weapon_zs_harpoon", "zombiesurvival/killicons/weapon_zs_harpoon2")
killicon.Add("weapon_zs_harpoon_te", "zombiesurvival/killicons/weapon_zs_harpoon2")
killicon.Add("prop_harpoon", "zombiesurvival/killicons/weapon_zs_harpoon2")
killicon.Add("projectile_harpoon", "zombiesurvival/killicons/weapon_zs_harpoon2")
killicon.Add("projectile_harpoon_te", "zombiesurvival/killicons/weapon_zs_harpoon2")
killicon.Add("weapon_zs_frotchet", "zombiesurvival/killicons/weapon_zs_frotchet")
killicon.Add("env_protrusionspike", "zombiesurvival/killicons/env_protrusionspike")
killicon.Add("weapon_zs_longsword", "zombiesurvival/killicons/weapon_zs_longsword2")
killicon.Add("weapon_zs_firesword", "zombiesurvival/killicons/weapon_zs_longsword2", Color(207, 24, 24))
killicon.Add("weapon_firesword_x", "zombiesurvival/killicons/weapon_zs_longsword2", Color(255, 215, 0))
killicon.Add("weapon_zs_rebarmace", "zombiesurvival/killicons/weapon_zs_rebarmace2")
killicon.Add("weapon_zs_executioner", "zombiesurvival/killicons/weapon_zs_executioner2")
killicon.Add("weapon_zs_brassknuckles", "zombiesurvival/killicons/weapon_zs_brassknuckles")
killicon.Add("weapon_zs_powerfists", "zombiesurvival/killicons/weapon_zs_powerfist.png")
killicon.Add("weapon_zs_ladel", "zombiesurvival/killicons/weapon_zs_ladel")
killicon.Add("weapon_zs_glassbottle", "zombiesurvival/killicons/glass_bottle")
killicon.Add("weapon_zs_crackedbottle", "zombiesurvival/killicons/glass_bottle")
killicon.Add("weapon_zs_graveshovel", "zombiesurvival/killicons/weapon_zs_graveshovel")
killicon.Add("weapon_zs_graveshovelz", "zombiesurvival/killicons/butcher", Color(100, 0, 220))
killicon.Add("weapon_zs_pushbroom", "zombiesurvival/killicons/weapon_zs_broom")
killicon.Add("weapon_zs_scythe", "zombiesurvival/killicons/weapon_zs_scythe2")
killicon.Add("weapon_zs_harpoon_sp", "zombiesurvival/killicons/weapon_zs_harpoon2")
killicon.Add("weapon_zs_kongolaxe_sp", "zombiesurvival/killicons/weapon_zs_kongolaxe2")
killicon.AddFont("weapon_zs_famas_s", "zsdeathnoticecs", "t")

-- ============================================================
-- 道具/物品类击杀图标
-- ============================================================
killicon.Add("weapon_zs_stone", "zombiesurvival/killicons/weapon_zs_stone")
killicon.Add("projectile_stone", "zombiesurvival/killicons/weapon_zs_stone")
killicon.Add("projectile_shaderock", "zombiesurvival/killicons/weapon_zs_stone")
killicon.Add("weapon_zs_medicalkit", "zombiesurvival/killicons/weapon_zs_medkit")
killicon.Add("weapon_zs_medicgun", "zombiesurvival/killicons/weapon_zs_medicgun2")
killicon.Add("weapon_zs_strengthshot", "zombiesurvival/killicons/weapon_zs_medicgun2", Color(255, 50, 50))
killicon.Add("weapon_zs_arsenalcrate", "zombiesurvival/killicons/weapon_zs_arsenalcrate")
killicon.Add("weapon_zs_remantler", "zombiesurvival/killicons/weapon_zs_remantler2.png")
killicon.Add("weapon_zs_tv", "zombiesurvival/killicons/weapon_zs_tv.png")
killicon.Add("weapon_zs_barricadekit", "zombiesurvival/killicons/weapon_zs_barricadekit")
killicon.Add("weapon_zs_boardpack", "zombiesurvival/killicons/weapon_zs_boardpack")
-- 电子干扰器类
killicon.Add("weapon_zs_manhack", "zombiesurvival/killicons/weapon_zs_manhack")
killicon.Add("prop_manhack", "zombiesurvival/killicons/weapon_zs_manhack")
killicon.AddFont("weapon_zs_manhackcontrol", "zsdeathnotice", "*")
killicon.Add("weapon_zs_manhack_saw", "zombiesurvival/killicons/weapon_zs_manhack_saw")
killicon.Add("prop_manhack_saw", "zombiesurvival/killicons/weapon_zs_manhack_saw")
killicon.AddFont("weapon_zs_manhackcontrol_saw", "zsdeathnotice", "*")
killicon.Add("weapon_zs_messagebeacon", "zombiesurvival/killicons/weapon_zs_messagebeacon")
killicon.Add("prop_messagebeacon", "zombiesurvival/killicons/weapon_zs_messagebeacon")
killicon.Add("weapon_zs_oxygentank", "zombiesurvival/killicons/weapon_zs_oxygentank")
killicon.Add("weapon_zs_resupplybox", "zombiesurvival/killicons/weapon_zs_resupplybox")
killicon.Add("weapon_zs_spotlamp", "zombiesurvival/killicons/weapon_zs_spotlamp")
killicon.Add("prop_spotlamp", "zombiesurvival/killicons/weapon_zs_spotlamp")
-- 无人机类
killicon.Add("prop_drone", "zombiesurvival/killicons/weapon_zs_drone3.png")
killicon.Add("weapon_zs_drone", "zombiesurvival/killicons/weapon_zs_drone3.png")
killicon.Add("prop_drone_hauler", "zombiesurvival/killicons/weapon_zs_haulerdrone.png")
killicon.Add("weapon_zs_drone_hauler", "zombiesurvival/killicons/weapon_zs_haulerdrone.png")
killicon.Add("prop_drone_pulse", "zombiesurvival/killicons/weapon_zs_drone_pulse.png")
killicon.Add("weapon_zs_drone_pulse", "zombiesurvival/killicons/weapon_zs_drone_pulse.png")

killicon.Add("prop_rollermine", "zombiesurvival/killicons/weapon_zs_rollermine.png")
killicon.Add("weapon_zs_rollermine", "zombiesurvival/killicons/weapon_zs_rollermine.png")
killicon.AddFont("weapon_zs_dronecontrol", "zsdeathnotice", "*")
killicon.AddFont("weapon_zs_rollerminecontrol", "zsdeathnotice", "*")
killicon.Add("weapon_zs_mediccloudbomb", "zombiesurvival/killicons/weapon_zs_mediccloudbomb")
killicon.Add("weapon_zs_nanitecloudbomb", "zombiesurvival/killicons/weapon_zs_mediccloudbomb", Color(255, 50, 255))
killicon.Add("weapon_zs_repairfield", "zombiesurvival/killicons/weapon_zs_repairfield")
killicon.Add("weapon_zs_medicfield", "zombiesurvival/killicons/weapon_zs_repairfield", Color(50, 180, 50))
killicon.Add("weapon_zs_ffemitter", "zombiesurvival/killicons/weapon_zs_ffemitter")
killicon.Add("weapon_zs_zapper", "zombiesurvival/killicons/weapon_zs_zapper")
killicon.Add("prop_zapper", "zombiesurvival/killicons/weapon_zs_zapper")
killicon.Add("weapon_zs_zapper_arc", "zombiesurvival/killicons/weapon_zs_dynamo")
killicon.Add("prop_zapper_arc", "zombiesurvival/killicons/weapon_zs_dynamo")
-- 食物类物品
killicon.Add("weapon_zs_f_banana", "zombiesurvival/killicons/food")
killicon.Add("weapon_zs_f_water", "zombiesurvival/killicons/food")
killicon.Add("weapon_zs_f_milk", "zombiesurvival/killicons/food")
killicon.Add("weapon_zs_f_orange", "zombiesurvival/killicons/food")
killicon.Add("weapon_zs_f_soda", "zombiesurvival/killicons/food")
killicon.Add("weapon_zs_f_watermelon", "zombiesurvival/killicons/food")
killicon.Add("weapon_zs_f_takeout", "zombiesurvival/killicons/food")
-- 符文碎片/小饰品/可制作物品
killicon.Add("weapon_zs_sigilfragment", "zombiesurvival/killicons/sigil_fragment")
killicon.Add("weapon_zs_corruptedfragment", "zombiesurvival/killicons/sigil_fragment", Color(50, 255, 50))
killicon.Add("weapon_zs_trinket", "zombiesurvival/killicons/weapon_zs_trinket")
killicon.Add("weapon_zs_craftables", "zombiesurvival/killicons/weapon_zs_craftables")
killicon.Add("weapon_zs_craftingpack", "zombiesurvival/killicons/weapon_zs_craftables")
killicon.Add("weapon_zs_camera", "zombiesurvival/killicons/weapon_zs_camera")
killicon.Add("weapon_zs_hammerdown","zombiesurvival/killicons/weapon_zs_hammerdown.png")
killicon.Add("weapon_zs_katana","zombiesurvival/killicons/weapon_zs_katana.png")
killicon.Add("weapon_zs_electron","zombiesurvival/killicons/weapon_zs_electron.png")
killicon.Add("weapon_zs_energysword","zombiesurvival/killicons/weapon_zs_energysword.png")
killicon.Add("weapon_zs_energysword_dasher","zombiesurvival/killicons/weapon_zs_energysword.png")

-- ============================================================
-- 状态效果/环境/弹药类击杀图标
-- ============================================================
killicon.Add("status_bleed", "zombiesurvival/killicons/bleed", Color(255, 0, 0))
killicon.Add("status_poison", "zombiesurvival/killicons/projectile_poisonflesh")
killicon.Add("env_fire", "zombiesurvival/killicons/burn")
killicon.Add("entityflame", "zombiesurvival/killicons/burn")

-- 弹药类型图标
killicon.Add("ammo_pistol", "zombiesurvival/killicons/pistol_ammo_icon", Color(255, 255, 200))
killicon.Add("ammo_shotgun", "zombiesurvival/killicons/shotgun_ammo_icon", Color(255, 140, 120))
killicon.Add("ammo_pulse", "zombiesurvival/killicons/pulse_ammo_icon", Color(150, 200, 255))
killicon.Add("ammo_rifle", "zombiesurvival/killicons/rifle_ammo_icon_2", Color(200, 200, 155))
killicon.Add("ammo_scrap", "zombiesurvival/killicons/scrap_ammo_icon", Color(150, 150, 150))
killicon.Add("ammo_smg", "zombiesurvival/killicons/smg_ammo_icon_2", Color(180, 180, 255))
killicon.Add("ammo_explosive", "zombiesurvival/killicons/explosive_ammo_icon_2", Color(250, 150, 50))
killicon.Add("ammo_chemical", "zombiesurvival/killicons/chemical_ammo_icon", Color(170, 250, 90))
killicon.Add("ammo_assault", "zombiesurvival/killicons/assault_rifle_ammo_icon", Color(200, 250, 200))
killicon.Add("ammo_bolts", "zombiesurvival/killicons/bolts_ammo_icon_2", Color(230, 230, 100))
killicon.Add("ammo_medpower", "zombiesurvival/killicons/medpower_ammo_icon")
killicon.Add("ammo_nail", "zombiesurvival/killicons/nail_ammo_icon_2")

-- 接收乌鸦击杀网络消息，在屏幕顶部显示击杀通知
net.Receive(NET_MSG.CROW_KILL_CROW, function(length)
	local victim = net.ReadString()
	local attacker = net.ReadString()

	GAMEMODE:TopNotify(attacker, " ", {killicon = "weapon_zs_crow"}, " ", victim)
end)

--[[
net.Receive(NET_MSG.PL_KILL_PL, function(length) -- 单独击杀
	local victim = net.ReadEntity()
	local attacker = net.ReadEntity()

	local inflictor = net.ReadString()

	local victimteam = net.ReadUInt(8)
	local attackerteam = net.ReadUInt(8)

	local headshot = net.ReadBit() == 1

	if victim:IsValid() and attacker:IsValid() then
		local attackername = attacker:Name()
		local victimname = victim:Name()

		if victim == MySelf then
			if victimteam == TEAM_HUMAN then
				gamemode.Call("LocalPlayerDied", attackername)
			end
		elseif attacker == MySelf then
			if attacker:Team() == TEAM_UNDEAD then
				gamemode.Call("FloatingScore", victim, "floatingscore_und", 1, 0)
			end
		end

		victim:CallZombieFunction5("OnKilled", attacker, attacker, attacker == victim, headshot, DamageInfo())

		MsgC(team.GetColor(attackerteam), attackername, color_white, " killed ", team.GetColor(victimteam), victimname, color_white, " with ", COLOR_YELLOW, inflictor, "\n")

		GAMEMODE:TopNotify(attacker, " ", {killicon = inflictor, headshot = headshot}, " ", victim)
	end
end)

net.Receive(NET_MSG.PLS_KILL_PL, function(length) -- 合作击杀
	local victim = net.ReadEntity()
	local attacker = net.ReadEntity()
	local assister = net.ReadEntity()

	local inflictor = net.ReadString()

	local victimteam = net.ReadUInt(8)
	local attackerteam = net.ReadUInt(8)

	local headshot = net.ReadBit() == 1

	if victim:IsValid() and attacker:IsValid() and assister:IsValid() then
		local victimname = victim:Name()
		local attackername = attacker:Name()
		local assistername = assister:Name()

		if victim == MySelf and victimteam == TEAM_HUMAN then
			gamemode.Call("LocalPlayerDied", attackername.." and "..assistername)
		end

		victim:CallZombieFunction5("OnKilled", attacker, attacker, attacker == victim, headshot, DamageInfo())

		MsgC(team.GetColor(attackerteam), attackername, " and ", team.GetColor(attackerteam), assistername, color_white, " killed ", team.GetColor(victimteam), victimname, color_white, " with ", COLOR_YELLOW, inflictor, "\n")

		GAMEMODE:TopNotify(attacker, " and ", assister, " ", {killicon = inflictor, headshot = headshot}, " ", victim)
	end
end)
]]

-- ============================================================
-- 静态颜色常量声明（避免在消息高频触发时重复创建Color对象产生GC压力）
-- ============================================================
local COLOR_GOLD = Color(255, 215, 0)
local COLOR_LIGHT_RED = Color(255, 100, 100)

-- 自定义高亮底色
local BG_KILL = Color(255, 100, 100)    -- 我击杀别人的高亮底色
local BG_DEATH = Color(130, 30, 30, 190)  -- 我被击杀的深红底色

-- 调试开关：zs_killnotice_debug 1 启用（也可在 !debugmenu 调试菜单中一键开关）
-- 默认关闭，避免击杀高频发生时控制台刷屏卡顿
local CVAR_DEBUG_MODE = CreateClientConVar("zs_killnotice_debug", "0", true, false,
	"击杀播报调试输出：打印本地玩家对象与高亮配色配置")

-- 接收玩家击杀玩家的网络消息（包含击杀者、受害者、武器、是否爆头等信息）
net.Receive(NET_MSG.PL_KILL_PL, function(length)
	-- 从网络消息中读取各种数据
    local victim = net.ReadEntity()
    local attacker = net.ReadEntity()
    local inflictor = net.ReadString()
    local victimteam = net.ReadUInt(8)
    local attackerteam = net.ReadUInt(8)
    local headshot = net.ReadBit() == 1
    
    -- 安全获取本地玩家对象（MySelf或LocalPlayer()兜底）
    local lp = MySelf or LocalPlayer()

	-- 调试模式下打印本地玩家信息
    if CVAR_DEBUG_MODE:GetBool() then
        print("[ZS Kill] LocalPlayer:", lp)
    end
    
    -- 安全性判定：避免entity为nil时导致运行时报错崩溃
    if IsValid(victim) and IsValid(attacker) then
        local attackername = attacker:Name()
        local victimname = victim:Name()

		-- 如果受害者是本地玩家且是人类阵营，触发玩家死亡回调
        if victim == lp then
            if victimteam == TEAM_HUMAN then
                gamemode.Call("LocalPlayerDied", attackername)
            end
		-- 如果击杀者是本地玩家且是亡灵阵营，触发浮分显示
        elseif attacker == lp then
            if attacker:Team() == TEAM_UNDEAD then
                gamemode.Call("FloatingScore", victim, "floatingscore_und", 1, 0)
            end
        end

		-- 在受害者身上触发击杀回调函数
        victim:CallZombieFunction5("OnKilled", attacker, attacker, attacker == victim, headshot, DamageInfo())

		-- 在控制台输出击杀信息（带队伍颜色）
        MsgC(team.GetColor(attackerteam), attackername, color_white, " killed ", team.GetColor(victimteam), victimname, color_white, " with ", COLOR_YELLOW, inflictor, "\n")

        -- -----------------------------------------------------------------
        -- 【核心高亮逻辑控制】(动态底色配置)
        -- -----------------------------------------------------------------
        local highlightConfig = nil 

        if attacker == lp then
            -- 情况A：我击杀别人（金黄文字 + 高亮底色，强化反馈）
            highlightConfig = { 
                IsMeHighlight = true, 
                HighlightTextColor = COLOR_GOLD,
                HighlightBgColor = BG_KILL
            }
        elseif victim == lp then
            -- 情况B：我被别人击杀（亮红文字 + 醒目深红底色，危险警告）
            highlightConfig = { 
                IsMeHighlight = true, 
                HighlightTextColor = COLOR_LIGHT_RED,
                HighlightBgColor = BG_DEATH
            }
        end

		-- 调试模式下打印高亮配置
        if CVAR_DEBUG_MODE:GetBool() and highlightConfig then
            PrintTable(highlightConfig)
        end

        -- 发送击杀通知到屏幕顶部显示
        if highlightConfig then
			-- 带高亮配置的击杀通知
            GAMEMODE:TopNotify(highlightConfig, attacker, " ", {killicon = inflictor, headshot = headshot}, " ", victim)
        else
			-- 普通击杀通知（无高亮）
            GAMEMODE:TopNotify(attacker, " ", {killicon = inflictor, headshot = headshot}, " ", victim)
        end
    end
end)

-- 接收玩家自杀的网络消息
net.Receive(NET_MSG.PL_KILL_SELF, function(length)
	local victim = net.ReadEntity()
	local victimteam = net.ReadUInt(8)

	if victim:IsValid() then
		-- 如果自杀者是本地玩家且是人类阵营，触发玩家死亡回调
		if victim == MySelf and victimteam == TEAM_HUMAN then
			gamemode.Call("LocalPlayerDied")
		end

		-- 在受害者身上触发击杀回调（自杀场景下击杀者等于受害者）
		victim:CallZombieFunction5("OnKilled", victim, victim, true, false, DamageInfo())

		local victimname = victim:Name()

		-- 在控制台输出自杀信息
		MsgC(team.GetColor(victimteam), victimname, color_white, " killed themself", "\n")

		-- 在屏幕顶部显示自杀通知
		GAMEMODE:TopNotify({killicon = "suicide"}, " ", victim)
	end
end)

-- 接收玩家重生的网络消息
net.Receive(NET_MSG.PLAYERREDEEMED, function(length)
	local pl = net.ReadEntity()

	if pl:IsValid() then
		-- 在屏幕顶部显示某玩家被重生的通知
		GAMEMODE:TopNotify(translate.Format("x_redeemed", pl:Name()), " ", {killicon = "redeem"})

		-- 如果重生的是本地玩家，显示居中的提示文字并触发白屏闪光效果
		if pl == MySelf then
			GAMEMODE:CenterNotify(COLOR_CYAN, translate.Get("you_redeemed"))

			util.WhiteOut(3)
		end
	end
end)

-- 接收通用死亡网络消息（非玩家之间的击杀，如NPC、环境伤害等）
net.Receive(NET_MSG.DEATH, function(length)
	local victim = net.ReadEntity()
	local inflictor = net.ReadString()
	local attacker = "#" .. net.ReadString()
	local victimteam = net.ReadUInt(8)

	if victim:IsValid() then
		-- 如果受害者是本地玩家且是人类阵营，触发玩家死亡回调
		if victim == MySelf and victimteam == TEAM_HUMAN then
			gamemode.Call("LocalPlayerDied")
		end

		-- 在受害者身上触发击杀回调（击杀者使用字符串标识）
		victim:CallZombieFunction5("OnKilled", attacker, NULL, attacker == victim, false, DamageInfo())

		local victimname = victim:Name()

		-- 在控制台输出死亡信息
		MsgC(team.GetColor(victimteam), victimname, color_white, " was killed by ", COLOR_YELLOW, attacker, color_white, " with ", COLOR_YELLOW, inflictor, "\n")

		-- 在屏幕顶部显示死亡通知
		GAMEMODE:TopNotify(COLOR_RED, attacker, " ", {deathicon = inflictor}, " ", victim)
	end
end)

