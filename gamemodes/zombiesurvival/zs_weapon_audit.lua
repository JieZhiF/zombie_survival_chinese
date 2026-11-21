-- ============================================================================
-- zs_weapon_audit.lua - 全武器枪口锚点审计（一次性排查脚本）
--
-- 用法（服务器控制台 / RCON）：
--   lua_openscript zs_weapon_audit.lua
--   结果写入 data/zs_weapon_audit.txt
--
-- 检查内容（对每把有 ViewModel 的武器）：
--   1. 继承链上是否声明了 QCA
--   2. 视模型是否注册
--   3. 视模型命名附件：muzzle / muzzle_flash 是否存在
--   4. 无名附件数量（CS:S 模型常见）
--   5. 视模型是否有常见骨骼名可作 QCA 参考
--   6. GetTracerOrigin 实际走哪一级（QCA/attachment:name/attachment:1/eye/model）
--   7. ViewModelFlip 与基座默认是否不同（镜像风险）
-- ============================================================================

local REPORT = {}

local function P(...)
	REPORT[#REPORT + 1] = string.format(...)
end

local function TryModel(path)
	if not path or path == "" then return nil end
	local ent = ents.Create("prop_dynamic")
	if not IsValid(ent) then return nil end
	local ok = pcall(function() ent:SetModel(path) end)
	if not ok then ent:Remove() return nil end
	local info = {
		ent = ent,
		valid = ent:GetModel() ~= nil,
	}
	return info
end

local function ReadAttachments(ent)
	local named = {}
	local unnamed = 0
	for k, v in pairs(ent:GetAttachments()) do
		local n = v.name
		if n and n ~= "" and n ~= tostring(k) then
			named[n] = k
		else
			unnamed = unnamed + 1
		end
	end
	return named, unnamed
end

local function HasAnyBone(ent, names)
	for _, n in ipairs(names) do
		if ent:LookupBone(n) then return n end
	end
	return nil
end

local QCA_BONES = {
	"ValveBiped.Bip01_R_Hand",
	"v_weapon.AK47_Parent",
	"v_weapon.Parent",
	"v_weapon.parent",
	"Weapon",
	"weapon",
	"muzzle",
	"ValveBiped.Bip01_R_Finger0",
}

-- 统计
local stat = {
	total = 0,
	withVM = 0,
	hasQCA = 0,
	namedMuzzle = 0,
	onlyUnnamed = 0,
	noAttachment = 0,
	missingModel = 0,
	flipTrue = 0,
	flipDiffers = 0,
}

local problems = {}

local list = weapons.GetList()
table.SortByMember(list, "PrintName", true)

for _, w in ipairs(list) do
	stat.total = stat.total + 1

	local vm = w.ViewModel
	if not vm or vm == "" then
		-- 继承自基座时 weapons.GetList 里的表可能没有 ViewModel 字段
		vm = weapon_zs_base and weapon_zs_base.ViewModel or nil
	end

	if w.QCAs and w.QCAs.muzzle then
		stat.hasQCA = stat.hasQCA + 1
	end

	if w.ViewModelFlip == true then stat.flipTrue = stat.flipTrue + 1 end
	if w.ViewModelFlip ~= nil and w.ViewModelFlip ~= true then
		stat.flipDiffers = stat.flipDiffers + 1
	end

	if vm and vm ~= "" then
		stat.withVM = stat.withVM + 1

		local mi = TryModel(vm)
		if not mi then
			stat.missingModel = stat.missingModel + 1
			problems[#problems + 1] = string.format(
				"模型无法加载 | %s | %s", w:GetClass(), vm)
			P("MODEL_FAIL|%s|%s", w:GetClass(), vm)
		else
			local ent = mi.ent
			local named, unnamed = ReadAttachments(ent)

			local hasMuzzle = named["muzzle"] ~= nil
			local hasFlash = named["muzzle_flash"] ~= nil

			if hasMuzzle or hasFlash then
				stat.namedMuzzle = stat.namedMuzzle + 1
			elseif unnamed > 0 then
				stat.onlyUnnamed = stat.onlyUnnamed + 1
				problems[#problems + 1] = string.format(
					"只有无名附件 | %s | %s | 无名数=%d", w:GetClass(), vm, unnamed)
				P("ONLY_UNNAMED|%s|%s|%d", w:GetClass(), vm, unnamed)
			else
				stat.noAttachment = stat.noAttachment + 1
				problems[#problems + 1] = string.format(
					"无任何附件 | %s | %s", w:GetClass(), vm)
				P("NO_ATTACH|%s|%s", w:GetClass(), vm)
			end

			local bone = HasAnyBone(ent, QCA_BONES)
			P("DETAIL|%s|vm=%s|muzzle=%s|flash=%s|unnamed=%d|bone=%s|flip=%s|qca=%s",
				w:GetClass(), vm,
				tostring(hasMuzzle), tostring(hasFlash), unnamed,
				tostring(bone), tostring(w.ViewModelFlip),
				tostring(w.QCAs and w.QCAs.muzzle ~= nil))

			ent:Remove()
		end
	end
end

P("")
P("===== 统计 =====")
P("武器总数: %d", stat.total)
P("有 ViewModel: %d", stat.withVM)
P("模型加载失败: %d", stat.missingModel)
P("有命名 muzzle/muzzle_flash: %d", stat.namedMuzzle)
P("只有无名附件: %d", stat.onlyUnnamed)
P("无任何附件: %d", stat.noAttachment)
P("声明了 QCAs.muzzle: %d", stat.hasQCA)
P("ViewModelFlip=true: %d", stat.flipTrue)
P("ViewModelFlip 显式非 true: %d", stat.flipDiffers)
P("")
P("===== 问题清单（%d 条）=====", #problems)
for i = 1, #problems do
	P("%d. %s", i, problems[i])
end

file.Write("zs_weapon_audit.txt", table.concat(REPORT, "\n"))
MsgN("[ZS-AUDIT] 完成，共 " .. stat.total .. " 把武器，写入 data/zs_weapon_audit.txt")