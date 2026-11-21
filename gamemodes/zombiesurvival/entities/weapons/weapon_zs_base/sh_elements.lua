-- ============================================================================
-- weapon_zs_base/sh_elements.lua - SCK 挂件一次声明（module）
-- 视模/世界模挂件只声明一次：武器声明 VElements（视模，完整）+ WElementsFromView
--（世界模派生规格），世界模挂件由视模派生——挂件数据不再近似复制两份。
--
-- [interface] ZSKit.DeriveWElements(view, spec) —— 纯逻辑（不触碰 GMod API，
--   可被纯 luajit 单测直接 dofile）。输入视模挂件表 + 派生规格，输出世界模挂件表。
-- [adapter]   cl_model.lua 的 Anim_Initialize 在建模前派生（见该文件锚点注释）。
--
-- [派生规格 WElementsFromView]
--   Bone  = "ValveBiped.Bip01_R_Hand"  —— 世界模统一目标骨（缺省 = 视模骨原样）
--   Skip  = { "元素名", ... }           —— 视模独有元素（不派生到世界模）
--   ["元素名"] = { 逐元差异覆盖，只写差异项：
--       bone / rel / pos / angle / size / color / material 等；
--       bone 显式写出即覆盖 Bone 规则（保留视模骨时照抄视模骨名） }
-- 其余字段（type/model/skin/bodygroup/surpresslightning/draw_func 等）原样继承。
--
-- [复制语义] 元素逐字段深拷贝（表格递归，Vector/Angle 构造同值新对象），
-- 与旧版 table.FullCopy 双份声明的实例隔离语义一致；不接触自引用表。
-- ============================================================================

ZSKit = ZSKit or {}

local function copy_value(v, depth)
	local t = type(v)

	if t == "table" then
		if depth >= 8 then return v end -- 深度护栏：挂件字段最多三四层（color/bodygroup）
		local out = {}
		for k, sub in pairs(v) do
			out[k] = copy_value(sub, depth + 1)
		end
		return out
	end

	-- Vector/Angle 是 userdata：构造同值新对象（纯测试环境下无 GMod 全局，跳过）
	if t == "userdata" and isvector and isvector(v) then
		return Vector(v.x, v.y, v.z)
	end
	if t == "userdata" and isangle and isangle(v) then
		return Angle(v.p, v.y, v.r)
	end

	return v
end

function ZSKit.CopyElement(elem)
	return copy_value(elem, 1)
end

-- [纯核心] 视模挂件表 + 派生规格 → 世界模挂件表（全新表，不共享嵌套引用）
function ZSKit.DeriveWElements(view, spec)
	local out = {}
	local skip = spec.Skip
	local bone_rule = spec.Bone

	for name, elem in pairs(view) do
		if not (skip and skip[name]) then
			local dst = ZSKit.CopyElement(elem)
			local over = spec[name]

			if over then
				for k, v in pairs(over) do
					dst[k] = copy_value(v, 1)
				end
			end

			-- 骨骼规则：逐元覆盖 > 统一目标骨 > 视模骨原样
			if not (over and over.bone) and bone_rule then
				dst.bone = bone_rule
			end

			out[name] = dst
		end
	end

	return out
end

-- [adapter] 实例侧入口：Anim_Initialize 建模前调用（cl_model.lua）
function SWEP:BuildWorldElements()
	if not self.WElementsFromView then return end

	self.WElements = ZSKit.DeriveWElements(self.VElements, self.WElementsFromView)
end
