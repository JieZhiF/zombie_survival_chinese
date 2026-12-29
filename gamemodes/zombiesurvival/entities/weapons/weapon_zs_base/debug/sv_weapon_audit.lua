-- ============================================================================
-- zs_weapon_audit.lua - 全武器枪口锚点审计（服务端一次性诊断）
--
-- [用法] 服务器控制台 / RCON：
--     zs_weapon_audit            审计全部武器，结果写入 data/zs_weapon_audit.txt
--     zs_weapon_audit 40         同上，但只输出前 40 条问题（省略 = 全部）
--
-- [检查内容] 对每把有 ViewModel 的武器，用真实模型实例枚举：
--   · 视模型是否可加载
--   · 命名附件 muzzle / muzzle_flash 是否存在
--   · 无名附件数量（CS:S 与 ARC9 枪模普遍只有无名 1/2 号）
--   · 可作为 QCA 参考骨骼的候选
--   · 是否已声明 QCAs.muzzle，或命中模型级 MODEL_ANCHORS
--   · ViewModelFlip 的原始声明值（注意：该字段多在 if CLIENT 内，
--     服务端读到的常是基座默认值，故此处仅记录、不作结论）
--
-- [输出分类]
--   OK            有命名 muzzle/muzzle_flash，锚点最可靠
--   MODEL_ANCHOR  无命名附件，但命中了模型级锚点表（已修复）
--   ONLY_UNNAMED  无命名附件且无模型级锚点，靠 1 号附件回退（有风险）
--   NO_ATTACH     完全无附件（僵尸手/爪，正常）
--   BAD_MODEL     模型加载失败
--
-- [注意] 本文件在 weapon_zs_base 内，由 AutoInclude 加载，属服务端脚本。
--   它不做任何渲染，可安全在生产服运行；结果只在控制台与 data 文件。
-- ============================================================================

if not SERVER then return end

local QCA_BONE_CANDIDATES = {
	"v_weapon.AK47_Parent",
	"v_weapon.Parent",
	"v_weapon.parent",
	"Weapon",
	"Weapon_Parent",
	"ValveBiped.Bip01_R_Hand",
}

-- 统计容器
local function NewStat()
	return {
		total = 0, withVM = 0, badModel = 0,
		ok = 0, modelAnchor = 0, onlyUnnamed = 0, noAttach = 0,
		ownQCA = 0, flipTrue = 0, flipFalse = 0,
	}
end

-- 单个模型探测（返回分类所需信息）
local function ProbeModel(vm)
	local e = ents.Create("prop_dynamic")
	if not IsValid(e) then return nil, "ents.Create failed" end

	e:SetModel(vm)
	if not e:GetModel() then
		e:Remove()
		return nil, "model missing"
	end

	local named, unnamed = {}, 0
	for k, v in pairs(e:GetAttachments()) do
		local n = v.name
		if n and n ~= "" and n ~= tostring(k) then
			named[n] = k
		else
			unnamed = unnamed + 1
		end
	end

	local bone
	for _, bn in ipairs(QCA_BONE_CANDIDATES) do
		if e:LookupBone(bn) then bone = bn break end
	end

	e:Remove()

	return {
		hasMuzzle = named["muzzle"] ~= nil,
		hasFlash = named["muzzle_flash"] ~= nil,
		unnamed = unnamed,
		bone = bone,
	}
end

local function Run(maxIssues)
	maxIssues = tonumber(maxIssues) or math.huge

	local Report, Issues = {}, {}
	local stat = NewStat()

	-- 收集唯一武器类名（GetList 返回原始表，Class 字段为 ClassName）
	local seen, order = {}, {}
	for _, w in ipairs(weapons.GetList()) do
		local cls = w.ClassName
		if cls and not seen[cls] then
			seen[cls] = true
			order[#order + 1] = cls
		end
	end
	table.sort(order)

	-- 模型级锚点表（从基座取，避免重复维护）
	local baseTbl = weapons.GetStored("weapon_zs_base") or {}
	local modelAnchors = baseTbl.MODEL_ANCHORS

	local function AddIssue(s)
		Issues[#Issues + 1] = s
	end

	for _, cls in ipairs(order) do
		stat.total = stat.total + 1

		local w = weapons.Get(cls) or weapons.GetStored(cls) or {}
		local vm = w.ViewModel
		if (not vm or vm == "") and baseTbl.ViewModel then vm = baseTbl.ViewModel end

		if w.QCAs and w.QCAs.muzzle then stat.ownQCA = stat.ownQCA + 1 end
		if w.ViewModelFlip == true then stat.flipTrue = stat.flipTrue + 1
		elseif w.ViewModelFlip == false then stat.flipFalse = stat.flipFalse + 1 end

		if vm and vm ~= "" then
			stat.withVM = stat.withVM + 1

			local info, err = ProbeModel(vm)
			if not info then
				stat.badModel = stat.badModel + 1
				AddIssue(("BAD_MODEL|%s|%s|%s"):format(cls, vm, tostring(err)))
			else
				local hasModelAnchor = modelAnchors and modelAnchors[vm] ~= nil
				local ownQCA = (w.QCAs and w.QCAs.muzzle) and true or false

				local cat
				if info.hasMuzzle or info.hasFlash then
					cat = "OK"
					stat.ok = stat.ok + 1
				elseif ownQCA then
					cat = "OK(QCA)"
					stat.ok = stat.ok + 1
				elseif hasModelAnchor then
					cat = "MODEL_ANCHOR"
					stat.modelAnchor = stat.modelAnchor + 1
				elseif info.unnamed > 0 then
					cat = "ONLY_UNNAMED"
					stat.onlyUnnamed = stat.onlyUnnamed + 1
					AddIssue(("ONLY_UNNAMED|%s|%s|unnamed=%d|bone=%s"):format(
						cls, vm, info.unnamed, tostring(info.bone)))
				else
					cat = "NO_ATTACH"
					stat.noAttach = stat.noAttach + 1
				end

				Report[#Report + 1] = ("%s|%s|vm=%s|bone=%s|un=%d|flip=%s"):format(
					cat, cls, vm, tostring(info.bone), info.unnamed, tostring(w.ViewModelFlip))
			end
		end
	end

	-- 汇总
	local out = {}
	out[#out + 1] = "===== ZS 枪口锚点审计 ====="
	out[#out + 1] = ("时间: %s"):format(os.date("%Y-%m-%d %H:%M:%S"))
	out[#out + 1] = ""
	out[#out + 1] = ("武器类总数        : %d"):format(stat.total)
	out[#out + 1] = ("有 ViewModel      : %d"):format(stat.withVM)
	out[#out + 1] = ("模型加载失败      : %d"):format(stat.badModel)
	out[#out + 1] = ""
	out[#out + 1] = ("OK 命名附件       : %d"):format(stat.ok)
	out[#out + 1] = ("MODEL_ANCHOR 命中 : %d"):format(stat.modelAnchor)
	out[#out + 1] = ("ONLY_UNNAMED 风险 : %d"):format(stat.onlyUnnamed)
	out[#out + 1] = ("NO_ATTACH 无附件  : %d"):format(stat.noAttach)
	out[#out + 1] = ""
	out[#out + 1] = ("已声明 QCAs.muzzle : %d"):format(stat.ownQCA)
	out[#out + 1] = ("ViewModelFlip=true : %d  | =false: %d"):format(stat.flipTrue, stat.flipFalse)
	out[#out + 1] = ("（flip 多为 if CLIENT 内声明，服务端值不可作为客户端结论）")
	out[#out + 1] = ""
	out[#out + 1] = ("===== 问题清单（共 %d 条，本页显示 %d）====="):format(
		#Issues, math.min(#Issues, maxIssues))
	for i = 1, math.min(#Issues, maxIssues) do
		out[#out + 1] = ("%d. %s"):format(i, Issues[i])
	end
	out[#out + 1] = ""
	out[#out + 1] = ("===== 逐武器明细（共 %d 条）====="):format(#Report)
	for _, line in ipairs(Report) do
		out[#out + 1] = line
	end

	file.Write("zs_weapon_audit.txt", table.concat(out, "\n"))

	MsgN(("[ZS-AUDIT] 完成：%d 把武器 / 命名 %d / 模型锚点 %d / 无名风险 %d / 无附件 %d")
		:format(stat.total, stat.ok, stat.modelAnchor, stat.onlyUnnamed, stat.noAttach))
	MsgN("[ZS-AUDIT] 明细已写入 data/zs_weapon_audit.txt")
end

local nextAuditTime = 0
concommand.Add("zs_weapon_audit", function(ply, cmd, args)
	if IsValid(ply) and not ply:IsSuperAdmin() then return end

	local now = RealTime()
	if now < nextAuditTime then
		MsgN("[ZS-AUDIT] 命令冷却中，请稍后再试")
		return
	end
	nextAuditTime = now + 10

	Run(args[1])
end, nil, "审计全武器枪口锚点，结果写入 data/zs_weapon_audit.txt。参数：可选的问题条数上限")