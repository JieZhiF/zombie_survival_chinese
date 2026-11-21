-- ============================================================================
-- weapon_zs_base/debug/cl_muzzlefx_debug.lua - 枪口焰/曳光弹逐发自检（控制台）
-- ============================================================================
-- [作用]
--   每次本机开火后，在客户端控制台打印这一发枪口焰到底走的是哪条路径：
--     * 原版引擎火光（枪模序列事件 5001~5003）
--     * ARC9 PCF 粒子（zs_muzzleflash / SWEP.MuzzleParticle）
--   同时把“能不能真的显示出来”的依赖逐项查一遍并打印路径：
--     * 特效脚本是否已注册（effects.Create）
--     * 粒子系统名是否在已 AddParticles 的 PCF 里
--     * PCF 文件是否存在、文件里引用了哪些材质
--     * 材质 VMT / $basetexture -> VTF 是否存在、Material 运行时是否报错
--     * 第一人称枪口附件是否解析成功（失败时会回退世界坐标）
--     * 引擎原版火光事件是否真的被 FireAnimationEvent 屏蔽
--
-- [用法]
--   zs_muzzlefx_debug 0    关闭
--   zs_muzzlefx_debug 1    每发约 4 行摘要 + 首发时完整明细（默认）
--   zs_muzzlefx_debug 2    每发完整明细
--   zs_muzzlefx_check      立即对当前手持武器做一次完整检查（并清缓存重读）
--   zs_muzzlefx_audit      不依赖手持武器，审计 ARC9 两个 PCF 的粒子名/材质完整性
--
-- [删除]
--   删除本文件，并删掉下面两处调用即可（不影响武器逻辑）：
--     sh_anim.lua  SWEP:SpawnMuzzleFX 顶部
--     sh_shoot.lua SWEP:FireAnimationEvent 顶部
-- ============================================================================

if not CLIENT then return end

ZSMuzzleFXDebug = ZSMuzzleFXDebug or {}
local D = ZSMuzzleFXDebug

local cvDebug = CreateClientConVar("zs_muzzlefx_debug", "1", true, false,
	"枪口焰逐发自检：0=关闭 1=摘要(默认) 2=完整")

local PCF_FILES = {
	"particles/arc9_fas_muzzleflashes.pcf",
	"particles/arc9_muzzleflashes_test_b.pcf",
}

-- 枪口焰最关键的材质：每发都打印路径与状态
local KEY_MATERIALS = {
	"effects/fas_muzzleflash.vmt",
	"effects/fas_muzzleflash_flame.vmt",
	"particle/particle_glow_05_additive_far.vmt",
}

-- 当前 ZS 仓库自身 content/materials 里已经带了的 ARC9 枪口材质。
-- 其余材质由 ARC9 addon 或 HL2/CS:S 提供；审计时用这个表区分“ZS 自带/外部提供”。
local ZS_PROVIDED_MATERIALS = {
	["effects/fas_dust_a.vmt"] = true,
	["effects/fas_dust_a_near.vmt"] = true,
	["effects/fas_dust_b.vmt"] = true,
	["effects/fas_dust_thick.vmt"] = true,
	["effects/fas_flamering.vmt"] = true,
	["effects/fas_glow_debris.vmt"] = true,
	["effects/fas_heatwarp.vmt"] = true,
	["effects/fas_light_glare.vmt"] = true,
	["effects/fas_muzzle_break_test.vmt"] = true,
	["effects/fas_muzzle_break_test_b.vmt"] = true,
	["effects/fas_muzzleflash.vmt"] = true,
	["effects/fas_muzzleflash_flame.vmt"] = true,
	["effects/fas_muzzleflash_test_b.vmt"] = true,
	["effects/fas_smoke_beam.vmt"] = true,
	["effects/fas_smoke_trail.vmt"] = true,
	["effects/hl2_muzzleflash_add.vmt"] = true,
	["effects/sparkwires.vmt"] = true,
	["particle/anim_vapor.vmt"] = true,
	["particle/ins_smoketrail.vmt"] = true,
	["particle/muzzleflash1.vmt"] = true,
	["particle/particle_glow_05_additive_far.vmt"] = true,
}

-- 这些不在 ARC9/ZS 里，正常由 HL2/CS:S 提供；客户端没挂载对应游戏内容时会缺失。
local GAME_PROVIDED_MATERIALS = {
	["effects/ar2ground2.vmt"] = true,
	["effects/flash.vmt"] = true,
	["effects/muzzleflash_break.vmt"] = true,
	["effects/spark.vmt"] = true,
	["effects/sparkler.vmt"] = true,
	["effects/water_warp01.vmt"] = true,
	["particle/particle_glow_04_additive.vmt"] = true,
	["particle/particle_glow_05_additive.vmt"] = true,
	["particle/vistasmokev1/vistasmokev1.vmt"] = true,
}

-- ARC9 PolyArms 武器实际用到的枪口粒子名（静态核对自
-- arc9_polyarms_project/lua/weapons/*.lua 的 SWEP.MuzzleParticle）。
-- 用于 zs_muzzlefx_audit：确认这些名字在当前注册的两个 PCF 里都能找到。
local ARC9_POLYARMS_PARTICLES = {
	"muzzleflash_1",
	"muzzleflash_3",
	"muzzleflash_4",
	"muzzleflash_OTS",
	"muzzleflash_SR25",
	"muzzleflash_ak47",
	"muzzleflash_ak74",
	"muzzleflash_lmg",
	"muzzleflash_m24",
	"muzzleflash_m3",
	"muzzleflash_m79",
	"muzzleflash_m82",
	"muzzleflash_mp5",
	"muzzleflash_pistol",
	"muzzleflash_pistol_deagle",
	"muzzleflash_slug",
	"muzzleflash_smg",
	"muzzleflash_suppressed",
	"muzzleflash_suppressed_shotgun",
	"muzzleflash_svd",
	"muzzleflash_vollmer",
}

local COL_TAG = Color(255, 205, 80)
local COL_OK = Color(110, 230, 110)
local COL_BAD = Color(255, 90, 90)
local COL_WARN = Color(255, 170, 60)
local COL_DIM = Color(160, 160, 160)

local pcfCache = {}
local matCache = {}
local effectCache = {}
local seenWeapon = setmetatable({}, { __mode = "k" })
local shotState = setmetatable({}, { __mode = "k" })
local totalShots = 0

local function emit(col, text)
	MsgC(COL_TAG, "[ZS-MUZZLE] ", col or color_white, text, "\n")
end

local function getLevel()
	if not cvDebug then return 1 end
	return math.Clamp(cvDebug:GetInt(), 0, 2)
end

local function normPath(p)
	p = tostring(p or ""):gsub("\\", "/"):lower()
	return (p:gsub("^materials/", ""))
end

-- ---------------------------------------------------------------------------
-- PCF：只做“字符串级”检查。PCF 是二进制 DMX，这里不解析粒子图，
-- 只确认文件存在、粒子名能在文件里找到、以及文件引用到的 .vmt 列表。
-- ---------------------------------------------------------------------------
local function GetPCF(path)
	local c = pcfCache[path]
	if c then return c end

	c = {
		path = path,
		exists = file.Exists(path, "GAME"),
		mats = {},
	}

	if c.exists then
		local data = file.Read(path, "GAME")
		if data and #data > 0 then
			c.bytes = #data
			c.lower = data:lower():gsub("\\", "/")

			local seen = {}
			for mat in c.lower:gmatch("([%w_%-%./]+%.vmt)") do
				if not seen[mat] then
					seen[mat] = true
					c.mats[#c.mats + 1] = mat
				end
			end
			table.sort(c.mats)
		end
	end

	pcfCache[path] = c
	return c
end

local function CheckEffect(name)
	name = tostring(name or ""):lower()
	if name == "" then return false, "空特效名" end
	if effectCache[name] ~= nil then return effectCache[name], nil end

	local ok, res = pcall(function()
		return effects and effects.Create and effects.Create(name)
	end)

	local exists = ok and res ~= nil
	effectCache[name] = exists
	return exists, (not ok) and tostring(res) or nil
end

-- ---------------------------------------------------------------------------
-- 材质：同时查 VMT 文件路径、$basetexture 指向的 VTF、以及运行时 Material
-- 是否变成 error 材质。判定以运行时 Material:IsError() 为准（兼容 VPK/GMA）。
-- ---------------------------------------------------------------------------
local function CheckMaterial(vmt)
	vmt = normPath(vmt)
	if vmt == "" then
		return { vmt = "", runtime_ok = false, vmt_exists = false }
	end
	if matCache[vmt] then return matCache[vmt] end

	local rec = {
		vmt = vmt,
		file = "materials/" .. vmt,
	}
	rec.vmt_exists = file.Exists(rec.file, "GAME")

	local matname = vmt:gsub("%.vmt$", "")
	local ok, mat = pcall(Material, matname)
	if ok and mat then
		rec.runtime_ok = not mat:IsError()
	else
		rec.runtime_ok = false
		rec.runtime_err = ok and "Material() 返回 nil" or tostring(mat)
	end

	local txt = file.Read(rec.file, "GAME")
	if txt then
		rec.readable = true
		-- VMT 里可能写反斜杠（particle\Particle_Glow_05），先统一成正斜杠再匹配
		txt = txt:gsub("\\", "/")
		rec.shader = txt:match('^%s*"([^"]+)"') or txt:match("^%s*(%w+)")
		local base = txt:match('%$basetexture"?%s+"([^"]+)"')
			or txt:match('%$basetexture"?%s+([%w_%-%./]+)')
		if base then
			base = base:lower()
			rec.tex = base
			rec.tex_file = "materials/" .. base .. (base:match("%.vtf$") and "" or ".vtf")
			rec.tex_exists = file.Exists(rec.tex_file, "GAME")
		end
	end

	matCache[vmt] = rec
	return rec
end

local function GetAttachmentInfo(owner)
	local vm = owner:GetViewModel()
	if not IsValid(vm) then return nil end

	local att = vm:LookupAttachment("muzzle")
	local attName = "muzzle"
	if att <= 0 then
		att = vm:LookupAttachment("muzzle_flash")
		attName = "muzzle_flash"
	end
	if att <= 0 then
		att = 1
		attName = "1(无名兜底)"
	end

	return {
		vm = vm,
		model = vm:GetModel(),
		att = att,
		name = attName,
		ok = att > 0 and vm:GetAttachment(att) ~= nil,
	}
end

-- ---------------------------------------------------------------------------
-- 单发报告
-- ---------------------------------------------------------------------------
local function Report(wep, forceFull)
	local owner = IsValid(wep) and wep:GetOwner() or nil
	if not IsValid(owner) or owner ~= LocalPlayer() then return end

	totalShots = totalShots + 1

	local level = getLevel()
	if level <= 0 then return end

	-- 上一发被屏蔽的引擎火光事件数（本发报告时读取，然后归零）
	local st = shotState[wep]
	local prevSuppressed = st and st.suppressed or 0
	local shotNo = (st and st.shots or 0) + 1
	shotState[wep] = { shots = shotNo, suppressed = 0 }

	local firstForWeapon = not seenWeapon[wep]
	seenWeapon[wep] = true

	local effect = wep.MuzzleFlashEffect
	local framework = wep.m_bFrameworkFire and true or false
	local engineSuppressed = framework and effect ~= false

	local modeKey, modeText, modeReason
	if effect == false then
		modeKey = "VANILLA"
		modeText = "原版（引擎序列 5001~5003）"
		modeReason = "MuzzleFlashEffect=false"
	elseif effect == nil then
		modeKey = "ARC9"
		modeText = "ARC9（默认回退 zs_muzzleflash）"
		modeReason = "MuzzleFlashEffect=nil"
	elseif isstring(effect) then
		if effect:lower() == "zs_muzzleflash" then
			modeKey = "ARC9"
			modeText = "ARC9（zs_muzzleflash）"
		else
			modeKey = "CUSTOM"
			modeText = "自定义特效（" .. effect .. "）"
		end
		modeReason = "MuzzleFlashEffect=" .. effect
	else
		modeKey = "INVALID"
		modeText = "配置错误"
		modeReason = "MuzzleFlashEffect 类型=" .. type(effect)
	end

	local problems = {}
	local notes = {}
	local full = (level >= 2) or forceFull or firstForWeapon

	emit(COL_TAG, string.format(
		"#%d %s | 模式: %s | 引擎原版火光: %s",
		totalShots, wep:GetClass(), modeText,
		engineSuppressed and "已屏蔽" or "未屏蔽"))

	if full then
		emit(COL_DIM, string.format(
			"    依据: %s | m_bFrameworkFire=%s | HoldType=%s | DoFireAnimation=%s",
			modeReason, tostring(wep.m_bFrameworkFire), tostring(wep.HoldType), tostring(wep.DoFireAnimation)))
	end

	if modeKey == "VANILLA" then
		emit(COL_DIM, "    本发不使用 ARC9 资源，由枪模序列内置事件产生原版火光。")

		if wep.DoFireAnimation == false then
			problems[#problems + 1] =
				"DoFireAnimation=false：关键帧被禁用，原版火光也不会出现（本发没有任何枪口焰）"
		end
		if not framework then
			emit(COL_WARN, "    注意: m_bFrameworkFire 未置位，该武器可能没有走框架开火路径")
		end
		if prevSuppressed > 0 then
			emit(COL_WARN, "    异常: 上一发仍屏蔽了 " .. prevSuppressed .. " 个引擎火光事件")
		end
	else
		if modeKey == "INVALID" then
			problems[#problems + 1] =
				"MuzzleFlashEffect 既不是字符串也不是 false/nil，util.Effect 会收到非法值"
		end

		local effectName = (isstring(effect) and effect) or "zs_muzzleflash"
		local effectOK, effectErr = CheckEffect(effectName)
		if not effectOK then
			problems[#problems + 1] = "特效脚本未注册: " .. effectName
				.. (effectErr and (" (" .. effectErr .. ")") or "")
		end

		-- 粒子名
		local particle = "muzzleflash_ar"
		local particleErr
		if wep.GetMuzzleParticle then
			local ok, p = pcall(wep.GetMuzzleParticle, wep)
			if ok then
				if isstring(p) and p ~= "" then
					particle = p
				else
					particleErr = "GetMuzzleParticle 返回 " .. type(p)
				end
			else
				particleErr = tostring(p)
			end
		end
		if particleErr then
			problems[#problems + 1] = "取粒子名失败: " .. particleErr
		end

		-- 粒子系统属于哪个 PCF（PCF 字符串表是 NUL 分隔的，用 \0name\0 精确匹配，
		-- 避免 muzzleflash_ar 误命中 muzzleflash_ar2 之类的更长名字）
		local pcf, pcfFound = nil, false
		local needle = "\0" .. particle:lower() .. "\0"
		for _, path in ipairs(PCF_FILES) do
			local c = GetPCF(path)
			if c.lower and c.lower:find(needle, 1, true) then
				pcf, pcfFound = c, true
				break
			end
		end

		if not pcfFound then
			problems[#problems + 1] = "粒子 " .. particle
				.. " 未在已注册 PCF 中找到（检查 sh_effects.lua 的 AddParticles 与拼写）"
		end

		-- 第一人称枪口附件（与服务端/第三人称无关）
		local attInfo = GetAttachmentInfo(owner)
		local thirdPerson = owner:ShouldDrawLocalPlayer() and true or false

		-- [QCA 状态] 数据锚点是否接管了特效位置。
		-- 来源有两种：武器自己的 QCAs，或按视模型命中的模型级锚点表，
		-- 两者都要报出来，否则只写了模型表的枪会显示"未声明"误导人。
		local qcaText = "未声明（走 QC 附件链）"
		local modelRec = wep.MODEL_ANCHORS and wep.ViewModel and wep.MODEL_ANCHORS[wep.ViewModel]
		if wep.QCAs and wep.QCAs.muzzle then
			local qp, qa, qdeclared = wep:GetQCA("muzzle", false)
			if qdeclared and isvector(qp) then
				qcaText = string.format("已生效[武器QCAs] | pos=%s ang=%s", tostring(qp), tostring(qa))
			else
				qcaText = "已声明但骨骼解析失败（回退模型根坐标，已弃用 → 走 QC 附件链）"
			end
		elseif modelRec then
			local qp, qa, qdeclared = wep:GetQCA("muzzle", false)
			if qdeclared and isvector(qp) then
				qcaText = string.format("已生效[模型表 %s] | pos=%s ang=%s",
					wep.ViewModel, tostring(qp), tostring(qa))
			else
				qcaText = "命中模型表但骨骼解析失败（回退 QC 附件链）"
			end
		end
		emit(COL_TAG, "QCA枪口: " .. qcaText)

		-- [eject 状态] 弹壳抛出点：数据锚点优先，其次引擎 eject 附件，
		-- 都没有就退回枪口（位置不对但可见）
		if modelRec and modelRec.eject then
			local ep, _, edeclared = wep:GetQCA("eject", false)
			if edeclared and isvector(ep) then
				emit(COL_TAG, string.format("QCA弹壳: 已生效[模型表] | pos=%s", tostring(ep)))
			else
				emit(COL_WARN, "QCA弹壳: 模型表有 eject 但骨骼解析失败 → 回退引擎附件")
			end
		elseif wep.QCAs and wep.QCAs.eject then
			emit(COL_TAG, "QCA弹壳: 已声明（使用武器自己的 QCAs.eject）")
		else
			local vmNow = owner:GetViewModel()
			local eatt = IsValid(vmNow) and vmNow:LookupAttachment("eject") or 0
			if eatt and eatt > 0 then
				emit(COL_DIM, string.format("QCA弹壳: 无数据锚点，用引擎 eject 附件 #%d", eatt))
			else
				emit(COL_WARN, "QCA弹壳: 无锚点且模型无 eject 附件 → 弹壳会从枪口抛出")
			end
		end

		if thirdPerson then
			emit(COL_DIM, "    第三人称: 本端第一人称分支不生成，由服务器世界坐标广播负责（粒子名按武器取）。")
		elseif not attInfo then
			problems[#problems + 1] = "取不到视模型，客户端第一人称特效不会生成"
		elseif attInfo.att <= 0 then
			problems[#problems + 1] = "视模型没有可用枪口附件"
		elseif not attInfo.ok then
			problems[#problems + 1] = "枪口附件 #" .. attInfo.att
				.. " (" .. attInfo.name .. ") 解析失败，将回退世界坐标"
		end

		-- 少数武器重写了 FireAnimationEvent（自行处理 5001/5003 等），
		-- 这时不能拿基座条件判断它到底有没有屏蔽，只提示，不误报。
		local baseSWEP = weapons and weapons.GetStored and weapons.GetStored("weapon_zs_base")
		local baseFAE = baseSWEP and baseSWEP.FireAnimationEvent
		local overridesFAE = baseFAE ~= nil and wep.FireAnimationEvent ~= baseFAE

		if overridesFAE then
			emit(COL_DIM, "    注意: 该武器重写了 FireAnimationEvent；引擎火光是否屏蔽由其实现决定，本检测未覆盖")
		elseif not engineSuppressed then
			problems[#problems + 1] =
				"引擎原版火光未被屏蔽（m_bFrameworkFire/MuzzleFlashEffect 条件不满足），可能与 ARC9 特效双焰"
		end

		-- 每发摘要：特效/粒子/PCF/视模型 一行
		local pcfState
		if pcf then
			pcfState = string.format("%s [存在, %s 字节, 命中]", pcf.path, tostring(pcf.bytes or "?"))
		else
			pcfState = "未命中（检查 sh_effects.lua 的 AddParticles 与粒子拼写）"
		end

		local attState = "无"
		if attInfo then
			attState = string.format("%s | #%d \"%s\"[%s]",
				attInfo.model, attInfo.att, attInfo.name, attInfo.ok and "OK" or "解析失败")
		end

		emit(COL_DIM, string.format(
			"    资产: 特效=%s[%s] | 粒子=%s | PCF=%s | 视模型 %s",
			effectName, effectOK and "已注册" or "未注册", particle, pcfState, attState))

		if not pcf then
			for _, path in ipairs(PCF_FILES) do
				local c = GetPCF(path)
				emit(COL_DIM, string.format("    PCF 候选: %s [%s, %s 字节, %d 个 .vmt]",
					c.path, c.exists and "存在" or "缺失", tostring(c.bytes or "?"), #c.mats))
			end
		end

		-- 每发都打印关键材质路径 + 状态
		local keyParts, keySet = {}, {}
		for _, m in ipairs(KEY_MATERIALS) do
			local rec = CheckMaterial(m)
			keySet[rec.vmt] = true
			keyParts[#keyParts + 1] = string.format("%s[%s]", rec.vmt, rec.runtime_ok and "OK" or "缺失")
		end

		-- 完整材质列表：PCF 内引用 + 关键材质去重
		local list, seen = {}, {}
		local function addMat(m)
			m = normPath(m)
			if m ~= "" and not seen[m] then
				seen[m] = true
				list[#list + 1] = m
			end
		end
		if pcf then
			for _, m in ipairs(pcf.mats) do addMat(m) end
		end
		for _, m in ipairs(KEY_MATERIALS) do addMat(m) end

		local okCount, badCount, badNonKey = 0, 0, 0
		for _, m in ipairs(list) do
			local rec = CheckMaterial(m)
			if rec.runtime_ok then
				okCount = okCount + 1
			else
				badCount = badCount + 1
				if keySet[rec.vmt] then
					problems[#problems + 1] = "关键材质缺失/加载失败: " .. rec.file
				else
					badNonKey = badNonKey + 1
				end
			end
		end
		if badNonKey > 0 then
			notes[#notes + 1] = string.format(
				"PCF 引用的 %d 个非关键材质运行时不可用（不一定被当前粒子使用，见上方明细）",
				badNonKey)
		end

		emit(COL_DIM, string.format(
			"    材质: %d/%d 运行时可用，%d 个缺失 | 关键材质: %s",
			okCount, #list, badCount, table.concat(keyParts, " | ")))

		if full or badCount > 0 then
			for _, m in ipairs(list) do
				local rec = CheckMaterial(m)
				local status, col
				if rec.runtime_ok then
					status, col = "OK", COL_OK
				elseif rec.vmt_exists then
					status, col = "加载失败", COL_BAD
				else
					status, col = "缺失", COL_BAD
				end

				local extra = ""
				if rec.tex then
					local texState = rec.tex_exists and "存在"
						or (rec.runtime_ok and "未找到（可能只在 VPK/GMA 内）" or "未找到")
					extra = string.format(" | $basetexture=%s -> %s [%s]",
						rec.tex, rec.tex_file, texState)
				elseif rec.readable then
					extra = " | 无 $basetexture" .. (rec.shader and ("（shader=" .. rec.shader .. "）") or "")
				elseif not rec.vmt_exists then
					extra = " | VMT 不可见（可能在 VPK/GMA 内）"
				end

				emit(col, string.format("      [%s] materials/%s%s", status, rec.vmt, extra))
			end
		end

		if prevSuppressed > 0 then
			emit(COL_DIM, "    上一发已屏蔽引擎火光事件 " .. prevSuppressed .. " 个（屏蔽生效）")
		end
	end

	if #problems == 0 then
		if #notes == 0 then
			emit(COL_OK, "    判定: 通过（路径/资源/屏蔽检查正常；实际画面仍需目视确认）")
		else
			emit(COL_WARN, "    判定: 通过（有提示，见下）")
		end
	else
		emit(COL_BAD, "    判定: 异常")
		for _, p in ipairs(problems) do
			emit(COL_BAD, "      - " .. p)
		end
	end
	for _, n in ipairs(notes) do
		emit(COL_WARN, "      * " .. n)
	end
end

local function SafeReport(wep, forceFull)
	local ok, err = pcall(Report, wep, forceFull)
	if not ok then
		MsgC(COL_BAD, "[ZS-MUZZLE] 检测器自身出错: " .. tostring(err) .. "\n")
	end
end

-- ---------------------------------------------------------------------------
-- 对外入口（由 sh_anim.lua / sh_shoot.lua 调用）
-- ---------------------------------------------------------------------------

-- 每次框架开火生成枪口焰时调用（只关心本机玩家）
function D.OnSpawnMuzzleFX(wep)
	if getLevel() <= 0 or not IsValid(wep) then return end
	local owner = wep.GetOwner and wep:GetOwner() or nil
	if not IsValid(owner) or owner ~= LocalPlayer() then return end
	SafeReport(wep, false)
end

-- 枪模序列火光事件 5001~5003 到达时调用
function D.OnFireAnimationEvent(wep, event, name)
	if getLevel() <= 0 or not IsValid(wep) then return end
	if event < 5001 or event > 5003 then return end

	local owner = wep.GetOwner and wep:GetOwner() or nil
	if not IsValid(owner) or owner ~= LocalPlayer() then return end

	local suppressed = wep.m_bFrameworkFire and wep.MuzzleFlashEffect ~= false
	if suppressed then
		local st = shotState[wep]
		if st then st.suppressed = st.suppressed + 1 end
		if getLevel() >= 2 then
			emit(COL_DIM, string.format("    引擎火光事件 %d (%s) 已屏蔽", event, tostring(name)))
		end
		return
	end

	if wep.MuzzleFlashEffect == false then
		emit(COL_DIM, string.format(
			"    原版引擎火光事件 %d 已触发（MuzzleFlashEffect=false，符合预期）", event))
	else
		emit(COL_BAD, string.format(
			"    未屏蔽的引擎火光事件 %d (%s) —— 原版火光仍会播放，可能与 ARC9 特效重叠",
			event, tostring(name)))
	end
end

-- ---------------------------------------------------------------------------
-- 手动完整检查
-- ---------------------------------------------------------------------------
function D.ClearCache()
	pcfCache = {}
	matCache = {}
	effectCache = {}
end

concommand.Add("zs_muzzlefx_check", function()
	local ply = LocalPlayer()
	local wep = IsValid(ply) and ply:GetActiveWeapon() or nil
	if not IsValid(wep) then
		emit(COL_WARN, "当前没有手持武器")
		return
	end
	D.ClearCache()
	SafeReport(wep, true)
end)

-- ---------------------------------------------------------------------------
-- ARC9 枪口焰资源审计（不依赖当前手持武器）
-- ---------------------------------------------------------------------------
function D.Audit()
	D.ClearCache()
	emit(COL_TAG, "===== ARC9 枪口焰资源审计 =====")

	local arc9Mounted = file.Exists("materials/effects/fas_debris.vmt", "GAME")
	local polyMounted = file.Exists("materials/stickers/uplp/paw.vmt", "GAME")
	emit(COL_DIM, string.format("扩展包: ARC9 基础=%s | PolyArms=%s",
		arc9Mounted and "已挂载" or "未挂载",
		polyMounted and "已挂载" or "未挂载"))

	-- 两个 PCF 的全部 .vmt 引用
	local mats, seen = {}, {}
	for _, path in ipairs(PCF_FILES) do
		local c = GetPCF(path)
		emit(COL_DIM, string.format("PCF %s [%s, %s 字节, %d 个 .vmt]",
			c.path, c.exists and "存在" or "缺失", tostring(c.bytes or "?"), #c.mats))
		for _, m in ipairs(c.mats) do
			m = normPath(m)
			if m ~= "" and not seen[m] then
				seen[m] = true
				mats[#mats + 1] = m
			end
		end
	end
	table.sort(mats)

	-- PolyArms 武器的枪口粒子名
	local missingParticles = {}
	for _, name in ipairs(ARC9_POLYARMS_PARTICLES) do
		local needle = "\0" .. name:lower() .. "\0"
		local found = false
		for _, path in ipairs(PCF_FILES) do
			local c = GetPCF(path)
			if c.lower and c.lower:find(needle, 1, true) then
				found = true
				break
			end
		end
		if not found then
			missingParticles[#missingParticles + 1] = name
		end
	end

	local particleOK = #ARC9_POLYARMS_PARTICLES - #missingParticles
	emit(particleOK == #ARC9_POLYARMS_PARTICLES and COL_OK or COL_BAD,
		string.format("PolyArms 枪口粒子定义: %d/%d 命中", particleOK, #ARC9_POLYARMS_PARTICLES))
	if #missingParticles > 0 then
		emit(COL_BAD, "  未命中: " .. table.concat(missingParticles, ", "))
	end

	-- 材质运行时完整性
	local okCount, bad = 0, {}
	for _, m in ipairs(mats) do
		local rec = CheckMaterial(m)
		if rec.runtime_ok then
			okCount = okCount + 1
		else
			bad[#bad + 1] = rec
		end
	end
	emit(#bad == 0 and COL_OK or COL_BAD,
		string.format("PCF 引用材质: %d/%d 运行时可用；缺失 %d", okCount, #mats, #bad))
	for _, rec in ipairs(bad) do
		local owner
		if ZS_PROVIDED_MATERIALS[rec.vmt] then
			owner = "ZS 自带但加载失败"
		elseif GAME_PROVIDED_MATERIALS[rec.vmt] then
			owner = "HL2/CS:S 基础材质，客户端需挂载游戏内容"
		else
			owner = "当前挂载找不到"
		end
		emit(COL_BAD, string.format("  [缺失] materials/%s（%s）%s", rec.vmt, owner,
			rec.vmt_exists and "（VMT 在，但 Material 加载失败）" or ""))
	end

	-- 关键材质始终打印路径
	for _, m in ipairs(KEY_MATERIALS) do
		local rec = CheckMaterial(m)
		local extra = ""
		if rec.tex then
			extra = string.format(" | $basetexture -> %s [%s]",
				rec.tex_file, rec.tex_exists and "存在" or "未找到")
		end
		emit(rec.runtime_ok and COL_OK or COL_BAD,
			string.format("  [%s] materials/%s [%s]%s",
				rec.runtime_ok and "OK" or "缺失", rec.vmt,
				ZS_PROVIDED_MATERIALS[rec.vmt] and "ZS 自带" or "外部/ARC9 提供", extra))
	end

	emit(COL_DIM, "说明: PCF 全量引用含 dust/smoke/spark（爆炸/余烟等系统），不一定被枪口粒子使用。")

	local nonGameBad = 0
	for _, rec in ipairs(bad) do
		if not GAME_PROVIDED_MATERIALS[rec.vmt] then
			nonGameBad = nonGameBad + 1
		end
	end
	if nonGameBad > 0 then
		emit(COL_WARN, string.format("仍有 %d 个非 HL2/CS:S 缺件（见上），检查 content/materials 是否完整。", nonGameBad))
	elseif #bad > 0 then
		emit(COL_DIM, "剩余缺失全部是 HL2/CS:S 基础材质；客户端挂载对应游戏内容后即可用。")
	end
end

concommand.Add("zs_muzzlefx_audit", function()
	local ok, err = pcall(D.Audit)
	if not ok then
		emit(COL_BAD, "审计自身出错: " .. tostring(err))
	end
end)

-- ---------------------------------------------------------------------------
-- 曳光弹检查：确认特效注册、三张材质、起点解析
-- ---------------------------------------------------------------------------
concommand.Add("zs_tracer_check", function()
	local ply = LocalPlayer()
	local wep = IsValid(ply) and ply:GetActiveWeapon() or nil
	if not IsValid(wep) then
		emit(COL_WARN, "当前没有手持武器")
		return
	end

	emit(COL_TAG, "===== 曳光弹检查 =====")

	local name = wep.TracerName
	local effectOK, effectErr = CheckEffect(name)
	emit(effectOK and COL_OK or COL_BAD, string.format(
		"TracerName=%s [%s]%s",
		tostring(name), effectOK and "已注册" or "未注册",
		(not effectOK and effectErr) and (" (" .. effectErr .. ")") or ""))

	local col = wep.TracerColor
	local colText = istable(col) and string.format("(%d,%d,%d,%d)", col.r or 0, col.g or 0, col.b or 0, col.a or 255)
		or tostring(col)
	emit(COL_DIM, string.format(
		"TracerSpeed=%s | TracerSize=%s | TracerColor=%s",
		tostring(wep.TracerSpeed), tostring(wep.TracerSize), colText))

	-- [枪口光] 参数优先级：QCAs.muzzle.light → SWEP.MuzzleLight → ARC9 原值；
	-- 任一层写 false 表示该武器关灯（此时 GetMuzzleLight 返回 nil）。
	-- 位置永远取自 QCA/附件解析，本表只管颜色与强度
	if wep.GetMuzzleLight then
		local lg = wep:GetMuzzleLight()
		if lg == nil then
			emit(COL_WARN, "枪口光: 已关闭（MuzzleLight 或 QCAs.muzzle.light = false）")
		else
			local anchor = wep.QCAs and wep.QCAs.muzzle
			local source = "ARC9 默认"
			if anchor and anchor.light then
				source = "QCAs.muzzle.light"
			elseif wep.MuzzleLight then
				source = "SWEP.MuzzleLight"
			end
			emit(COL_TAG, string.format(
				"枪口光[%s]: rgb=%d,%d,%d | Brightness=%s Size=%s Decay=%s 时长=%ss",
				source, lg.r, lg.g, lg.b,
				tostring(lg.Brightness), tostring(lg.Size), tostring(lg.Decay), tostring(lg.DieTime)))
		end
	end

	for _, m in ipairs({ "arc9/tracer.vmt", "effects/whiteflare.vmt", "effects/fas_smoke_beam.vmt" }) do
		local rec = CheckMaterial(m)
		local extra = ""
		if rec.tex then
			extra = string.format(" | $basetexture=%s -> %s [%s]",
				rec.tex, rec.tex_file, rec.tex_exists and "存在" or "未找到")
		end
		emit(rec.runtime_ok and COL_OK or COL_BAD, string.format(
			"[%s] materials/%s%s%s",
			rec.runtime_ok and "OK" or "缺失", rec.vmt,
			rec.vmt_exists and "" or "（VMT 不可见）", extra))
	end

	-- 起点解析：优先读 DescribeTracerOrigin 的层级标记（基座实现返回
	-- QCA / attachment:名字 / attachment:1 / eye / model 五级之一），
	-- 子类 override 不返回层级，标为 override 以区分自定义锚点
	local origin, _, src, dist
	if wep.DescribeTracerOrigin then
		origin, _, src, dist = wep:DescribeTracerOrigin()
	else
		origin = wep.GetTracerOrigin and wep:GetTracerOrigin()
	end

	emit(isvector(origin) and COL_OK or COL_BAD, string.format(
		"GetTracerOrigin=%s | isvector=%s",
		tostring(origin), tostring(isvector(origin))))
	emit(COL_TAG, string.format(
		"起点层级=%s | 离眼距=%s",
		tostring(src or "未知"),
		(isvector(origin) and dist and dist >= 0) and string.format("%.1f", dist) or "未知"))

	-- 起点合理性：曳光从眼睛出来通常意味着附件缺失（离眼距 ≈ 0）
	if isvector(origin) and dist and dist >= 0 and dist < 8 then
		emit(COL_WARN, "起点几乎贴在眼位：该模型可能没有 muzzle/muzzle_flash/1 号附件，曳光会从眼睛射出。")
	end

	emit(COL_DIM, "若材质均为 OK 但游戏里仍是黑条，检查 zs_tracer 的 beam 颜色/贴图和 render.SetMaterial 返回值。")
end)
