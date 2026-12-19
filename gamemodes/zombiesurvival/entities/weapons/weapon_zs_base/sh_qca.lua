-- ============================================================================
-- weapon_zs_base/sh_qca.lua - 数据驱动锚点系统（QC $attachment 的 Lua 替代）
--
-- [背景] ZS 视模型普遍缺少为特效/IK 设计的 QC $attachment 锚点，
--        ARC9 直接 GetAttachment(QCA索引) 的路线走不通。改为作者在 SWEP 表里
--        声明局部坐标锚点（Lua 数据替代 QC 烘焙），运行时经骨骼矩阵换算。
--
-- [两个锚点] 各管一件事，是不同的点，不要混用：
--   muzzle —— 枪口，枪管最前端。决定枪口火焰、曳光起点、动态光的位置与朝向。
--   eject  —— 抛壳口，枪身中部的抛壳窗。决定弹壳抛出的位置。
--   可调参数：位置 pos、朝向 ang、参考骨骼 bone，以及 muzzle 的枪口光 light。
--
-- [完整可复制范例] 直接挑一个用，改 bone / pos / ang 即可：
--
--   -- ① 最简：只给枪口位置与朝向
--   SWEP.QCAs = {
--       muzzle = {
--           bone = "ValveBiped.Bip01_R_Hand",
--           pos  = Vector(39.7721, -6.8233, -4.0555),
--           ang  = Angle(0, 0, 90),
--       },
--   }
--
--   -- ② 带枪口光（颜色/亮度/光斑/衰减/时长 全部可调）
--   SWEP.QCAs = {
--       muzzle = {
--           bone = "ValveBiped.Bip01_R_Hand",
--           pos  = Vector(39.7721, -6.8233, -4.0555),
--           ang  = Angle(0, 0, 90),
--           light = {
--               r = 255, g = 200, b = 60,   -- 颜色 0..255
--               Brightness = 2.5,           -- 亮度
--               Size = 320,                 -- 光斑半径（单位）
--               Decay = 2500,               -- 衰减速度
--               DieTime = 0.1,              -- 持续秒数
--           },
--       },
--   }
--
--   -- ③ 枪口 + 抛壳口（弹壳从抛壳窗飞出，而不是从枪管口）
--   SWEP.QCAs = {
--       muzzle = {
--           bone = "v_weapon.AK47_Parent",
--           pos  = Vector(0, 3.8657, -25.5269),
--           ang  = Angle(90, 0, 0),
--       },
--       eject = {
--           bone = "v_weapon.AK47_Parent",   -- 可与 muzzle 共用参考骨骼
--           pos  = Vector(0, 5.4653, -5.3320),
--           ang  = Angle(0, 165, 0),
--       },
--   }
--
--   -- ④ 只改光、不动位置（位置走模型表或附件链）
--   SWEP.MuzzleLight = { r = 255, g = 230, b = 150, Size = 280 }
--
--   -- ⑤ 关灯
--   SWEP.MuzzleLight = false
--   -- 或 SWEP.QCAs = { muzzle = { bone = "...", pos = ..., ang = ..., light = false } }
--
-- [注意事项]
--   · bone 必须填。省略会让 GetQCA 返回 declared=false，QCA 分支不启用
--     （保守设计：避免"以为生效了其实是模型根坐标兜底"）。
--   · ang 不要省略。缺省是 Angle(0,0,0)，火焰朝向会偏；想沿用附件朝向就别写 QCA。
--   · light 缺省字段自动用 ARC9 原值（244,209,66 / 2 / 256 / 2500 / 0.1s），
--     逐字段回退，只写 Size 也生效。
--   · 优先级：武器自己的 QCAs → 模型级 MODEL_ANCHORS → 引擎附件回退链。
--   · 逐枪声明会覆盖同模型的兄弟武器（模型表见本文件下方）。
--
-- [消费方] GetTracerOrigin / SpawnMuzzleFX（muzzle）；
--           SpawnSuppressedFireFX 的 ResolveShellOrigin（eject）；
--           zs_muzzleflash 的 GetMuzzleLight（light）。
-- ============================================================================

SWEP.QCAs = SWEP.QCAs or {}

-- ============================================================================
-- 模型级枪口锚点表（ZSMuzzleAnchors）
--
-- [为什么需要] ZS 有 386 把武器共用到 24 个 CS:S 视模型，这些模型只有无名
-- 1/2 号附件（没有 "muzzle"），第一人称火焰只能靠附件回退链猜，曳光与火焰
-- 的锚点因此容易分叉。逐把武器写 QCA 不现实，这里按**模型路径**登记锚点，
-- 同模型的武器全部自动受益，且不影响任何已单独声明 QCAs.muzzle 的武器。
--
-- [数据来源] 对每个模型实测 GetAttachment(1) 的 (Pos, Ang)，经 WorldToLocal
-- 换算到参考骨骼局部系。全部 24 项往返自检：位置误差 0.000000、
-- 朝向误差 ≤ 0.028°，即与原附件位姿等价。
--
-- [参考骨骼选择] CS:S 枪模除 ak47 外都没有 v_weapon.* 枪身骨骼，只有
-- ValveBiped.Bip01_R_Hand；ak47 有 v_weapon.AK47_Parent（优先用枪身骨骼，
-- 它与枪管绑定更紧，不会受手指动画影响）。
--
-- [字段含义] 每条锚点含两组数据：
--   pos/ang —— 「muzzle」枪口锚点：枪口火焰、曳光弹、动态光的生成点与朝向。
--              枪口方向 = ang:Forward()。
--   eject   —— 「eject」弹壳锚点：抛壳窗位置，弹壳从此处抛出。
--              与 muzzle 是不同的点：枪口在枪管最前端，抛壳口在枪身中部。
--
-- [覆盖方式] 武器要自定义某个模型的锚点，仍在自己文件里写 SWEP.QCAs，
-- 它的优先级高于本表。
-- ============================================================================
local MODEL_ANCHORS = {
	["models/weapons/cstrike/c_mach_m249para.mdl"] = {   -- mach_m249para
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(43.7227, -5.9802, -4.5263),
		ang = Angle(-0.000, -0.002, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(19.7006, -6.8432, -4.0693),
			ang = Angle(0.000, -90.002, 90.000),
		},
	},
	["models/weapons/cstrike/c_pist_deagle.mdl"] = {   -- pist_deagle
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(32.1011, -6.3160, -3.1133),
		ang = Angle(0.000, 0.003, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(24.9011, -6.3164, -3.2466),
			ang = Angle(-20.000, 90.003, -90.000),
		},
	},
	["models/weapons/cstrike/c_pist_elite.mdl"] = {   -- pist_elite
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(29.1710, -6.5828, -3.3162),
		ang = Angle(0.113, 0.019, 90.937),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(29.1853, 6.4277, -3.3133),
			ang = Angle(0.124, -0.168, 90.736),
		},
	},
	["models/weapons/cstrike/c_pist_fiveseven.mdl"] = {   -- pist_fiveseven
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(28.4815, -5.9503, -3.5310),
		ang = Angle(0.000, 0.002, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(22.8815, -5.9505, -3.3977),
			ang = Angle(-40.000, 90.002, 90.000),
		},
	},
	["models/weapons/cstrike/c_pist_glock18.mdl"] = {   -- pist_glock18
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(28.2154, -5.7354, -3.6709),
		ang = Angle(0.366, 0.528, 101.004),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(23.6542, -5.6852, -3.5635),
			ang = Angle(-10.969, 87.401, 96.955),
		},
	},
	["models/weapons/cstrike/c_pist_p228.mdl"] = {   -- pist_p228
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(28.2517, -5.9087, -3.3518),
		ang = Angle(0.000, 0.003, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(23.9851, -5.9089, -3.1518),
			ang = Angle(-20.000, 90.003, -90.000),
		},
	},
	["models/weapons/cstrike/c_pist_usp.mdl"] = {   -- pist_usp
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(32.5287, -6.0375, -3.5278),
		ang = Angle(0.000, 90.000, 90.004),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(24.7953, -6.0375, -3.3273),
			ang = Angle(-20.000, 89.998, -89.996),
		},
	},
	["models/weapons/cstrike/c_rif_ak47.mdl"] = {   -- rif_ak47
		bone = "v_weapon.AK47_Parent",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(0.0000, 3.8657, -25.5269),
		ang = Angle(90.000, -0.000, 0.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(0.0000, 5.4653, -5.3320),
			ang = Angle(0.000, 165.000, -0.000),
		},
	},
	["models/weapons/cstrike/c_rif_aug.mdl"] = {   -- rif_aug
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(38.9687, -5.7715, -5.0498),
		ang = Angle(0.000, 3.003, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(13.6355, -6.4394, -4.3031),
			ang = Angle(12.953, 59.135, -97.631),
		},
	},
	["models/weapons/cstrike/c_rif_famas.mdl"] = {   -- rif_famas
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(34.6070, -6.1565, -4.9291),
		ang = Angle(0.114, 0.021, 90.940),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(11.4231, -6.9468, -4.0829),
			ang = Angle(-19.060, -89.940, 89.880),
		},
	},
	["models/weapons/cstrike/c_rif_galil.mdl"] = {   -- rif_galil
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(47.7154, -6.3331, -5.2824),
		ang = Angle(-0.000, -0.002, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(24.0115, -5.4781, -4.5429),
			ang = Angle(-0.000, 89.998, -90.000),
		},
	},
	["models/weapons/cstrike/c_rif_m4a1.mdl"] = {   -- rif_m4a1
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(39.7721, -6.8233, -4.0555),
		ang = Angle(1.146, -0.088, 85.500),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(17.4192, -6.6493, -3.4889),
			ang = Angle(-5.913, 59.591, -85.238),
		},
	},
	["models/weapons/cstrike/c_rif_sg552.mdl"] = {   -- rif_sg552
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(44.0323, -7.9648, -6.7537),
		ang = Angle(0.000, 0.000, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(26.5656, -7.9648, -5.4203),
			ang = Angle(-11.953, 84.889, -88.939),
		},
	},
	["models/weapons/cstrike/c_shot_m3super90.mdl"] = {   -- shot_m3super90
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(40.0786, -7.4916, -4.3844),
		ang = Angle(0.000, 0.000, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(22.6120, -6.9583, -4.3177),
			ang = Angle(0.000, 55.000, -90.000),
		},
	},
	["models/weapons/cstrike/c_shot_xm1014.mdl"] = {   -- shot_xm1014
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(42.5338, -6.3717, -3.9511),
		ang = Angle(0.000, 0.801, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(20.5359, -6.6793, -3.9511),
			ang = Angle(-12.952, 59.934, -82.369),
		},
	},
	["models/weapons/cstrike/c_smg_mac10.mdl"] = {   -- smg_mac10
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(30.2284, -6.8591, -4.3991),
		ang = Angle(-0.484, 4.873, 97.636),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(24.5293, -7.5665, -3.8046),
			ang = Angle(-7.085, -65.030, 87.927),
		},
	},
	["models/weapons/cstrike/c_smg_mp5.mdl"] = {   -- smg_mp5
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(30.7948, -5.2934, -4.7817),
		ang = Angle(-0.000, -0.000, 89.997),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(19.3281, -5.1600, -3.9818),
			ang = Angle(-20.003, -90.001, 90.000),
		},
	},
	["models/weapons/cstrike/c_smg_p90.mdl"] = {   -- smg_p90
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(29.3135, -5.6128, -5.6719),
		ang = Angle(0.000, 0.002, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(13.4469, -5.6135, -9.6719),
			ang = Angle(28.024, 112.798, -128.830),
		},
	},
	["models/weapons/cstrike/c_smg_tmp.mdl"] = {   -- smg_tmp
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(40.0271, -6.9488, -4.6667),
		ang = Angle(0.000, 0.001, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(20.6938, -6.9493, -4.0000),
			ang = Angle(-12.952, 59.134, 97.631),
		},
	},
	["models/weapons/cstrike/c_smg_ump45.mdl"] = {   -- smg_ump45
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(40.2010, -8.2656, -6.6334),
		ang = Angle(0.000, 0.000, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(26.7344, -8.2656, -6.5000),
			ang = Angle(-14.665, 77.590, -86.811),
		},
	},
	["models/weapons/cstrike/c_snip_awp.mdl"] = {   -- snip_awp
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(46.0344, -7.0899, -4.2949),
		ang = Angle(0.000, 0.000, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(20.2344, -7.4101, -4.1615),
			ang = Angle(0.000, 90.000, -90.000),
		},
	},
	["models/weapons/cstrike/c_snip_g3sg1.mdl"] = {   -- snip_g3sg1
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(46.3344, -6.1562, -5.3323),
		ang = Angle(0.000, 0.000, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(22.0677, -6.1562, -5.5990),
			ang = Angle(-20.000, -90.000, -90.000),
		},
	},
	["models/weapons/cstrike/c_snip_scout.mdl"] = {   -- snip_scout
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(41.9729, -6.6679, -5.0651),
		ang = Angle(0.000, 0.000, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(19.5729, -6.6679, -4.5984),
			ang = Angle(-20.000, 90.000, -90.000),
		},
	},
	["models/weapons/cstrike/c_snip_sg550.mdl"] = {   -- snip_sg550
		bone = "ValveBiped.Bip01_R_Hand",
		-- muzzle：枪口特效（火焰 / 曳光 / 动态光的生成点与朝向）
		pos = Vector(58.7094, -7.3827, -4.7318),
		ang = Angle(0.000, 0.000, 90.000),
		-- eject：弹壳抛出点（抛壳窗）
		eject = {
			pos = Vector(24.5760, -7.1161, -3.9318),
			ang = Angle(-10.000, 90.000, -90.000),
		},
	},
}

-- 取某把武器的模型级锚点（按视模型路径查表）；无匹配返回 nil
-- 返回该模型的整条记录：{ bone, pos, ang, eject = {pos, ang} }
local function GetModelAnchor(wep)
	local mdl = wep.ViewModel
	if not mdl or mdl == "" then return nil end
	return MODEL_ANCHORS[mdl]
end

-- 模型记录 → 单个锚点的声明表
-- 模型表把多个锚点合并成一条（共用 bone，muzzle 用顶层 pos/ang），
-- 这里拆出调用方要的那一个；eject 是嵌套子表，muzzle 是顶层字段。
local function PickModelAnchor(rec, name)
	if not rec then return nil end
	if name == "muzzle" then
		-- 顶层 pos/ang 就是枪口；light 也挂在顶层（可选），一并透传，
		-- 否则模型表里写的枪口光会被静默丢弃
		return { bone = rec.bone, pos = rec.pos, ang = rec.ang, light = rec.light }
	end
	local sub = rec[name]
	if istable(sub) then
		return { bone = rec.bone, pos = sub.pos, ang = sub.ang, light = sub.light }
	end
	return nil
end

-- 导出给诊断工具（debug/sv_weapon_audit.lua）读取，避免重复维护一份表
SWEP.MODEL_ANCHORS = MODEL_ANCHORS

-- ==== GetQCA - 取数据锚点的世界坐标 ====
-- name 锚点名："muzzle"（枪口特效）或 "eject"（弹壳抛出点）。
-- wm=true 以武器世界模型为参考系，否则用第一人称视模型。
-- 查找优先级：武器自己的 SWEP.QCAs[name] → 模型级 MODEL_ANCHORS[ViewModel]
-- （仅非 wm 时；模型表是按视模型实测的，不适用于世界模型）
-- 返回 pos, ang；锚点未声明或模型无效返回 nil。
-- 第三返回值 declared 标记"是否真正命中了作者声明的锚点"：
--   true  = 锚点存在且参考骨骼解析成功
--   false = 锚点存在但骨骼缺失，返回值是模型根坐标系兜底
--   第四返回值 tab 是原始声明表（消费方可能要读额外字段，如 light 开关）
-- 消费方需要区分"作者真的指定了枪口"与"这里只是个兜底值"时必须看 declared，
-- 否则会把每一把没声明 QCA 的武器都误判成 QCA 路径。
function SWEP:GetQCA(name, wm)
	local tab = self.QCAs and self.QCAs[name]
	if not tab and not wm then
		tab = PickModelAnchor(GetModelAnchor(self), name)
	end
	if not tab then return nil end

	local mdl
	if wm then
		mdl = self
	else
		local owner = self:GetOwner()
		mdl = owner and owner:GetViewModel()
	end
	if not IsValid(mdl) then return nil end

	local lpos = tab.pos or vector_origin
	local lang = tab.ang or angle_zero

	if tab.bone then
		local idx = mdl:LookupBone(tab.bone)
		if idx then
			local mat = mdl:GetBoneMatrix(idx)
			if mat then
				local p, a = LocalToWorld(lpos, lang, mat:GetTranslation(), mat:GetAngles())
				return p, a, true, tab
			end
		end
	end

	-- 骨骼缺失/未声明：模型根坐标系兜底（保证锚点永远有值，消费方免判空层级）
	local p, a = LocalToWorld(lpos, lang, mdl:GetPos(), mdl:GetAngles())
	return p, a, false, tab
end

-- ==== ApplyMuzzleFlip - 镜像视模型的 muzzle 朝向修正 ====
-- [背景] ViewModelFlip=true 的武器，引擎/SCK 会按镜像处理视模型（SCK 自己在
-- GetBoneOrientation 里做 ang.r = -ang.r 修 roll）。QCA 换算出的 ang 是
-- "骨骼局部真实朝向"，在镜像渲染下若原样用作特效朝向，roll 会反 —— 表现为
-- 枪口焰/曳光的翻滚角与枪管不一致（尤其非对称火型、扁平光斑时可见）。
--
-- [范围] 只修 roll，不动 pos/pitch/yaw：镜像只翻转横轴（right/left 互换），
-- 在欧拉角上恰好等价于 roll 取反。
-- [取值] 读客户端 SWEP.ViewModelFlip（该字段普遍声明在 if CLIENT then 内，
-- 服务端读到的是基座默认值 true，故只在 CLIENT 侧调用本函数）。
local function ApplyMuzzleFlip(wep, ang)
	if ang and wep.ViewModelFlip then
		ang.r = -ang.r
	end
	return ang
end

-- ==== ZSFormatViewModelAttachment - 视模型空间 ↔ 主世界相机空间 FOV 换算 ====
-- 算法与 ARC9.FormatViewModelAttachment 一致（wiki 标准公式）：
--   bFrom = true  ：ViewModel 空间（fovviewmodel）→ 主世界空间（fov）
--   bFrom = false ：主世界空间（fov）→ ViewModel 空间（fovviewmodel）
-- 缺少 render.GetViewSetup() 或 FOV 非法时安全返回原坐标，避免 NaN。
if CLIENT then
	function ZSFormatViewModelAttachment(vOrigin, bFrom)
		if not isvector(vOrigin) then return vOrigin end
		if not (render and render.GetViewSetup) then return vOrigin end

		local view = render.GetViewSetup()
		if not istable(view) or not isvector(view.origin) or not isangle(view.angles) then
			return vOrigin
		end

		local vmFOV = tonumber(view.fovviewmodel_unscaled or view.fovviewmodel)
		local worldFOV = tonumber(view.fov_unscaled or view.fov)
		if not vmFOV or not worldFOV or vmFOV <= 0 or worldFOV <= 0 or vmFOV >= 179 or worldFOV >= 179 then
			return vOrigin
		end

		local nViewX = math.tan(vmFOV * math.pi / 360)
		local nWorldX = math.tan(worldFOV * math.pi / 360)
		if nViewX == 0 or nWorldX == 0 then return vOrigin end

		local vEyePos = Vector(view.origin.x, view.origin.y, view.origin.z)
		local aEyesRot = view.angles
		local vOffset = vOrigin - vEyePos
		local vForward = aEyesRot:Forward()
		local vRight = aEyesRot:Right()
		local vUp = aEyesRot:Up()

		local nFactor = bFrom and (nWorldX / nViewX) or (nViewX / nWorldX)
		vRight:Mul(vRight:Dot(vOffset) * nFactor)
		vUp:Mul(vUp:Dot(vOffset) * nFactor)
		vForward:Mul(vForward:Dot(vOffset))

		vEyePos:Add(vRight)
		vEyePos:Add(vUp)
		vEyePos:Add(vForward)
		return vEyePos
	end
end

-- ==== HasCustomMuzzleQCA - 判断是否显式声明了武器级 QCAs.muzzle ====
-- 区分「武器自身覆写 QCA」与「仅命中 MODEL_ANCHORS 模型表」。
function SWEP:HasCustomMuzzleQCA()
	return istable(self.QCAs) and self.QCAs.muzzle ~= nil
end

-- ==== GetQCAForFX - 特效专用 QCA（含 flip 修正）====
-- 与 GetQCA 相同，但把 ang 按 ViewModelFlip 修正后再返回。
-- 枪口焰 / 曳光等**视觉**消费方用这个；纯位置判定仍可用 GetQCA。
function SWEP:GetQCAForFX(name, wm)
	local p, a, declared, tab = self:GetQCA(name, wm)
	if p and a and not wm then
		a = ApplyMuzzleFlip(self, a)
	end
	return p, a, declared, tab
end

-- ==== GetTracerOrigin - 曳光/特效起点基座实现 ====
-- 解析顺序：QCA["muzzle"]（世界模型系）→ 引擎附件 "muzzle"
--           → 引擎附件 "muzzle_flash" → 1 号附件 → 眼位。
-- 后三级与 sh_anim.lua CacheViewFXAtts 的视模型回退链保持一致：
-- CS:S 老枪模普遍只有无名 1 号附件，只认 "muzzle" 会让曳光退回眼位，
-- 而同一次开火的枪口焰却挂在枪口上——两者起点分裂，观感就是
-- "火焰在枪口、弹道从眼睛出来"。
-- 存量 override（dag/redeemers/deathdealers）优先级更高，不受影响；
-- 新武器只需声明 QCAs.muzzle 即可获得正确起点。
local TRACER_ATT_NAMES = { "muzzle", "muzzle_flash" }

-- 归一化 GetAttachment 的返回形态（新版单表 {Pos,Ang} / 旧版双值）
local function ReadAttachment(mdl, idx)
	if not (idx and idx > 0) then return nil end
	local r1, r2 = mdl:GetAttachment(idx)
	if isvector(r1) then return r1, r2 end
	if istable(r1) and isvector(r1.Pos) then return r1.Pos, r1.Ang end
	return nil
end

function SWEP:GetTracerOrigin()
	local qpos, qang, declared = self:GetQCA("muzzle", true)
	-- 只在作者锚点真正命中时采信：骨骼缺失的根坐标兜底会让起点落到模型原点
	if declared then return qpos, qang, "QCA:muzzle" end

	for _, name in ipairs(TRACER_ATT_NAMES) do
		local apos, aang = ReadAttachment(self, self:LookupAttachment(name))
		if apos then return apos, aang, "attachment:" .. name end
	end

	-- [末级兜底] 无名 1 号附件：CS:S 枪模的枪口就在这里
	local apos, aang = ReadAttachment(self, 1)
	if apos then return apos, aang, "attachment:1(无名)" end

	local owner = self:GetOwner()
	if IsValid(owner) then return owner:GetShootPos(), owner:EyeAngles(), "eye(眼位兜底)" end

	return self:GetPos(), self:GetAngles(), "model(模型原点)"
end

-- ==== DescribeTracerOrigin - 诊断用：起点命中层级 + 离眼距 ====
-- 仅被 debug/cl_muzzlefx_debug.lua 的 zs_tracer_check 调用，不参与渲染。
-- 第三返回值来自基座实现；子类 override（dag/redeemers/deathdealers）
-- 不返回它，这里标为 override 以便区分"基座链路"与"武器自定义锚点"。
function SWEP:DescribeTracerOrigin()
	local pos, ang, src = self:GetSafeTracerOrigin()

	local owner = self:GetOwner()
	local dist = -1
	if IsValid(owner) and isvector(pos) then
		dist = math.sqrt(pos:DistToSqr(owner:GetShootPos()))
	end

	return pos, ang, src or "override(武器自定义)", dist
end

-- ==== GetSafeTracerOrigin - 带合理性守卫的起点（枪口焰与曳光共用）====
-- GetTracerOrigin 的附件级读的是**世界模型**，本地第一人称下其骨骼可能
-- 未随视模型更新，返回上一次同步的陈旧点；模型无附件/骨骼缺失时还会落回
-- 模型原点。这类点离眼位要么极远、要么在身后，采信后表现为"第三人称
-- 火焰偏移""曳光从背后射出"。这里统一拦下，让两个特效系统拿到同一答案。
-- 返回 pos, ang, 来源标记；pos 为 nil 表示不可信，调用方必须自行兜底。
local MUZZLE_MAX_DIST_SQR = 128 * 128

function SWEP:GetSafeTracerOrigin()
	local pos, ang, src = self:GetTracerOrigin()

	local owner = self:GetOwner()
	if not IsValid(owner) or not isvector(pos) then
		return pos, ang, src
	end

	local eyePos = owner:GetShootPos()
	local eyeAng = owner:EyeAngles()
	if pos:DistToSqr(eyePos) > MUZZLE_MAX_DIST_SQR then
		return nil, nil, "rejected(过远):" .. tostring(src)
	end
	if (pos - eyePos):Dot(eyeAng:Forward()) < 0 then
		return nil, nil, "rejected(在身后):" .. tostring(src)
	end

	return pos, ang, src
end

-- ==== GetFirstPersonTracerOrigin - 本地第一人称曳光起点（主世界空间）====
-- 优先级：显式武器级 QCAs.muzzle → 视模型附件（muzzle → muzzle_flash → 1）
--         → 模型级 MODEL_ANCHORS → 返回 nil（由调用方回退 data:GetStart()）。
-- 通过合理性守卫后经 ZSFormatViewModelAttachment(..., true) 换算到主世界 FOV 空间，
-- 避免 ViewModelFOV 与 WorldFOV 差异导致曳光弹起点向准星偏移。
function SWEP:GetFirstPersonTracerOrigin()
	if not CLIENT then return nil end

	local owner = self:GetOwner()
	if not IsValid(owner) then return nil end
	local vm = owner:GetViewModel()
	if not IsValid(vm) then return nil end

	local pos, ang, src

	if self:HasCustomMuzzleQCA() then
		local qpos, qang, declared = self:GetQCAForFX("muzzle", false)
		if declared and isvector(qpos) then
			pos, ang, src = qpos, qang, "vm:QCA:muzzle"
		end
	end

	if not pos then
		for _, name in ipairs(TRACER_ATT_NAMES) do
			local apos, aang = ReadAttachment(vm, vm:LookupAttachment(name))
			if apos then
				pos, ang, src = apos, aang, "vm:attachment:" .. name
				break
			end
		end
	end
	if not pos then
		local apos, aang = ReadAttachment(vm, 1)
		if apos then
			pos, ang, src = apos, aang, "vm:attachment:1(无名)"
		end
	end

	if not pos then
		local qpos, qang, declared = self:GetQCAForFX("muzzle", false)
		if declared and isvector(qpos) then
			pos, ang, src = qpos, qang, "vm:MODEL_ANCHORS:muzzle"
		end
	end

	if not isvector(pos) then return nil, nil, "vm:missing" end

	local eyePos = owner:GetShootPos()
	local eyeAng = owner:EyeAngles()
	if pos:DistToSqr(eyePos) > MUZZLE_MAX_DIST_SQR then
		return nil, nil, "rejected(过远):" .. tostring(src)
	end
	if (pos - eyePos):Dot(eyeAng:Forward()) < 0 then
		return nil, nil, "rejected(在身后):" .. tostring(src)
	end

	if ZSFormatViewModelAttachment then
		pos = ZSFormatViewModelAttachment(pos, true)
	end

	return pos, ang, src
end
