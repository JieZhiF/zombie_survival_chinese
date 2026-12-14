-- ============================================================================
-- DModelPanelEx - 模型面板扩展
-- 继承自 DModelPanel，增强 SetModel 的序列回退、AutoCam 自动取景，
-- 并支持第三人称 SCK 挂件（WElements / WElementsFromView）与联合包围盒取景
-- ============================================================================
-- 区域地图（VGUI 四字段）
-- [区域] 模型加载与清理
-- [位置] SetModel() / SetWeaponModel() / ClearWElements() / OnRemove()
-- [作用] 清理旧实体与客户端挂件，按 WElementsFromView / WElements 建表建模
-- [常改] 回退序列列表、渲染组
--
-- [区域] 自动取景与旋转居中
-- [位置] AutoCam() / GetPreviewBounds() / ComputePreviewBounds() / LayoutEntity()
-- [作用] 合并底模与挂件包围盒，使武器绕自身视觉中心旋转并自动取景
-- [常改] 默认相机方向系数、最小包围距离下限
--
-- [区域] 第三人称挂件绘制
-- [位置] DrawModel() / DrawWElements() / GetWElementBoneOrientation()
-- [作用] 按 ShowBaseModel 与骨骼回退链绘制底模及 WElements 挂件
-- [常改] 骨骼回退优先级、Sprite 材质创建参数
-- ============================================================================

local PANEL = {}

local RENDER_GROUP_MODEL = RENDER_GROUP_OPAQUE_ENTITY or RENDERGROUP_OTHER

local function copyElementValue(v, depth)
	local t = type(v)
	if t == "table" then
		if depth >= 8 then return v end
		local out = {}
		for k, sub in pairs(v) do
			out[k] = copyElementValue(sub, depth + 1)
		end
		return out
	end

	if t == "userdata" and isvector and isvector(v) then
		return Vector(v.x, v.y, v.z)
	end
	if t == "userdata" and isangle and isangle(v) then
		return Angle(v.p, v.y, v.r)
	end

	return v
end

local function applyCachedScaleMatrix(v, model)
	local sz = v.size
	if not sz then return end
	local mat = v._ScaleMatrix
	if not mat then
		mat = Matrix()
		v._ScaleMatrix = mat
	end
	if v._AppliedScaleModel ~= model or v._LastSizeX ~= sz.x or v._LastSizeY ~= sz.y or v._LastSizeZ ~= sz.z then
		mat:Identity()
		mat:Scale(sz)
		model:EnableMatrix("RenderMultiply", mat)
		v._AppliedScaleModel = model
		v._LastSizeX = sz.x
		v._LastSizeY = sz.y
		v._LastSizeZ = sz.z
	end
end

local function applyElementStaticAppearance(v, model)
	if v.material == "" then
		model:SetMaterial("")
	elseif v.material and model:GetMaterial() ~= v.material then
		model:SetMaterial(v.material)
	end

	if v.skin and v.skin ~= model:GetSkin() then
		model:SetSkin(v.skin)
	end

	if v.bodygroup then
		for bgIdx, bgVal in pairs(v.bodygroup) do
			if type(bgIdx) == "number" and model:GetBodygroup(bgIdx) ~= bgVal then
				model:SetBodygroup(bgIdx, bgVal)
			end
		end
	end
end

local function expandBoundsWithBox(totalMins, totalMaxs, bmins, bmaxs, pos, ang, sizeVec)
	if not bmins or not bmaxs then return totalMins, totalMaxs end

	local sx = sizeVec and sizeVec.x or 1
	local sy = sizeVec and sizeVec.y or 1
	local sz = sizeVec and sizeVec.z or 1
	local angZero = Angle(0, 0, 0)

	local xs = {bmins.x * sx, bmaxs.x * sx}
	local ys = {bmins.y * sy, bmaxs.y * sy}
	local zs = {bmins.z * sz, bmaxs.z * sz}

	for ix = 1, 2 do
		for iy = 1, 2 do
			for iz = 1, 2 do
				local wp = LocalToWorld(Vector(xs[ix], ys[iy], zs[iz]), angZero, pos, ang)
				if not totalMins then
					totalMins = Vector(wp.x, wp.y, wp.z)
					totalMaxs = Vector(wp.x, wp.y, wp.z)
				else
					if wp.x < totalMins.x then totalMins.x = wp.x end
					if wp.y < totalMins.y then totalMins.y = wp.y end
					if wp.z < totalMins.z then totalMins.z = wp.z end
					if wp.x > totalMaxs.x then totalMaxs.x = wp.x end
					if wp.y > totalMaxs.y then totalMaxs.y = wp.y end
					if wp.z > totalMaxs.z then totalMaxs.z = wp.z end
				end
			end
		end
	end

	return totalMins, totalMaxs
end

local function readBoneTransform(ent, boneName)
	local bone = ent:LookupBone(boneName)
	if not bone then return nil, nil end

	local m = ent:GetBoneMatrix(bone)
	if m then
		return m:GetTranslation(), m:GetAngles()
	end

	if ent.GetBonePosition then
		local bpos, bang = ent:GetBonePosition(bone)
		if bpos then
			return bpos, bang or ent:GetAngles()
		end
	end

	return nil, nil
end

-- ============================================================================
-- ClearWElements - 释放挂件 ClientsideModel 与预览状态
-- ============================================================================
function PANEL:ClearWElements()
	if self.WElements then
		for _, v in pairs(self.WElements) do
			if IsValid(v.modelEnt) then
				v.modelEnt:Remove()
				v.modelEnt = nil
			end
		end
	end

	self.WElements = nil
	self.wRenderOrder = nil
	self.ShowBaseModel = nil
	self.CenterPivot = nil
	self.PreviewCenterOffset = nil
	self.PreviewBoundsMins = nil
	self.PreviewBoundsMaxs = nil
end

-- ============================================================================
-- ResolveWeaponWElements - 从武器表解析第三人称 WElements
-- 优先使用 WElementsFromView 从 VElements 派生，其次深拷贝 WElements
-- ============================================================================
---@param sweptable table|nil
---@return table|nil
function PANEL:ResolveWeaponWElements(sweptable)
	if not sweptable then return nil end

	if sweptable.WElementsFromView and sweptable.VElements and next(sweptable.VElements) ~= nil then
		if ZSKit and ZSKit.DeriveWElements then
			local derived = ZSKit.DeriveWElements(sweptable.VElements, sweptable.WElementsFromView)
			if derived and next(derived) ~= nil then
				return derived
			end
		end
	end

	if sweptable.WElements and next(sweptable.WElements) ~= nil then
		local out = {}
		for k, v in pairs(sweptable.WElements) do
			out[k] = copyElementValue(v, 1)
		end
		return out
	end

	return nil
end

-- ============================================================================
-- CreateWElementModels - 为 WElements 表创建客户端模型与 Sprite 材质
-- ============================================================================
---@param elements table|nil
---@return table order
---@return boolean anyCreated
function PANEL:CreateWElementModels(elements)
	local order = {}
	local anyCreated = false
	if not elements then return order, anyCreated end

	local keys = {}
	for k in pairs(elements) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)

	for _, k in ipairs(keys) do
		local v = elements[k]
		if v and not v.hide and v.active ~= false then
			if v.type == "Model" then
				table.insert(order, 1, k)
				if ClientsideModel and v.model and v.model ~= "" and string.find(v.model, ".mdl", 1, true) and file.Exists(v.model, "GAME") then
					local ent = ClientsideModel(v.model, RENDER_GROUP_MODEL)
					if IsValid(ent) then
						ent:SetNoDraw(true)
						applyElementStaticAppearance(v, ent)
						v.modelEnt = ent
						v.createdModel = v.model
						anyCreated = true
					else
						v.modelEnt = nil
					end
				end
			elseif v.type == "Sprite" then
				order[#order + 1] = k
				if CreateMaterial and v.sprite and v.sprite ~= "" and file.Exists("materials/" .. v.sprite .. ".vmt", "GAME") then
					local name = v.sprite .. "-"
					local params = { ["$basetexture"] = v.sprite }
					local tocheck = { "nocull", "additive", "vertexalpha", "vertexcolor", "ignorez" }
					for _, flag in ipairs(tocheck) do
						if v[flag] then
							params["$" .. flag] = 1
							name = name .. "1"
						else
							name = name .. "0"
						end
					end
					v.createdSprite = v.sprite
					v.spriteMaterial = CreateMaterial(name, "UnlitGeneric", params)
					if v.spriteMaterial then
						anyCreated = true
					end
				end
			end
		end
	end

	return order, anyCreated
end

-- ============================================================================
-- GetWElementBoneOrientation - 解析 WElement 挂接骨骼或父级挂件的世界位姿
-- 底模缺失骨骼时逐级回退至 R_Hand 或实体原点，避免双持/道具底模部件丢失
-- ============================================================================
---@param ent Entity
---@param elements table
---@param tab table
---@param bone_override string|nil
---@param depth number|nil
---@return Vector|nil
---@return Angle|nil
function PANEL:GetWElementBoneOrientation(ent, elements, tab, bone_override, depth)
	depth = depth or 0
	if depth > 16 then return nil, nil end

	if tab.rel and tab.rel ~= "" then
		local parent = elements[tab.rel]
		if not parent then return nil, nil end

		local pos, ang = self:GetWElementBoneOrientation(ent, elements, parent, nil, depth + 1)
		if not pos then return nil, nil end

		local ppos = parent.pos
		local pang = parent.angle
		if ppos then
			pos = pos + ang:Forward() * ppos.x + ang:Right() * ppos.y + ang:Up() * ppos.z
		end
		if pang then
			ang:RotateAroundAxis(ang:Up(), pang.y)
			ang:RotateAroundAxis(ang:Right(), pang.p)
			ang:RotateAroundAxis(ang:Forward(), pang.r)
		end

		return pos, ang
	end

	local boneName = bone_override or tab.bone or "ValveBiped.Bip01_R_Hand"
	local pos, ang = readBoneTransform(ent, boneName)

	if not pos and (boneName == "ValveBiped.Anim_Attachment_RH" or boneName == "anim_attachment_RH") and ent.LookupAttachment then
		local attId = ent:LookupAttachment("anim_attachment_RH")
		if attId and attId > 0 then
			local att = ent:GetAttachment(attId)
			if att then
				pos, ang = att.Pos, att.Ang
			end
		end
	end

	if not pos and boneName ~= "ValveBiped.Bip01_R_Hand" then
		pos, ang = readBoneTransform(ent, "ValveBiped.Bip01_R_Hand")
	end

	if not pos then
		pos = ent:GetPos()
		ang = ent:GetAngles()
	end

	return Vector(pos.x, pos.y, pos.z), Angle(ang.p, ang.y, ang.r)
end

-- ============================================================================
-- ComputePreviewBounds - 计算底模与 WElements 联合包围盒并更新居中枢轴
-- ============================================================================
function PANEL:ComputePreviewBounds()
	if not IsValid(self.Entity) then return end

	local vecZero = Vector(0, 0, 0)
	local angZero = Angle(0, 0, 0)

	self.Entity:SetPos(vecZero)
	self.Entity:SetAngles(angZero)
	if self.Entity.InvalidateBoneCache then self.Entity:InvalidateBoneCache() end
	if self.Entity.SetupBones then self.Entity:SetupBones() end

	local totalMins, totalMaxs = nil, nil

	if self.ShowBaseModel ~= false then
		local bmins, bmaxs = self.Entity:GetRenderBounds()
		totalMins, totalMaxs = expandBoundsWithBox(totalMins, totalMaxs, bmins, bmaxs, vecZero, angZero, nil)
	end

	if self.WElements and self.wRenderOrder then
		for _, name in ipairs(self.wRenderOrder) do
			local v = self.WElements[name]
			if v and not v.hide and v.active ~= false and v.type == "Model" and IsValid(v.modelEnt) then
				local pos, ang = self:GetWElementBoneOrientation(self.Entity, self.WElements, v)
				if pos and ang then
					local epos = v.pos
					local eang = v.angle
					if epos then
						pos = pos + ang:Forward() * epos.x + ang:Right() * epos.y + ang:Up() * epos.z
					end
					if eang then
						ang:RotateAroundAxis(ang:Up(), eang.y)
						ang:RotateAroundAxis(ang:Right(), eang.p)
						ang:RotateAroundAxis(ang:Forward(), eang.r)
					end
					local emins, emaxs = v.modelEnt:GetRenderBounds()
					totalMins, totalMaxs = expandBoundsWithBox(totalMins, totalMaxs, emins, emaxs, pos, ang, v.size)
				end
			end
		end
	end

	if not totalMins or not totalMaxs then
		totalMins, totalMaxs = self.Entity:GetRenderBounds()
	end

	if self.CenterPivot and totalMins and totalMaxs then
		local center = (totalMins + totalMaxs) * 0.5
		self.PreviewCenterOffset = center
		self.PreviewBoundsMins = totalMins - center
		self.PreviewBoundsMaxs = totalMaxs - center
	else
		self.PreviewCenterOffset = nil
		self.PreviewBoundsMins = totalMins
		self.PreviewBoundsMaxs = totalMaxs
	end
end

-- ============================================================================
-- GetPreviewBounds - 获取当前预览模型（含 WElements）的有效包围盒
-- ============================================================================
---@return Vector|nil
---@return Vector|nil
function PANEL:GetPreviewBounds()
	if self.PreviewBoundsMins and self.PreviewBoundsMaxs then
		return self.PreviewBoundsMins, self.PreviewBoundsMaxs
	end

	if IsValid(self.Entity) then
		return self.Entity:GetRenderBounds()
	end

	return nil, nil
end

-- ============================================================================
-- SetModel - 创建客户端模型并选择默认动画序列
-- ============================================================================
function PANEL:SetModel(strModelName)
	self:ClearWElements()

	if IsValid(self.Entity) then
		self.Entity:Remove()
		self.Entity = nil
	end

	if not ClientsideModel then return end
	if not strModelName or strModelName == "" then return end

	self.Entity = ClientsideModel(strModelName, RENDER_GROUP_MODEL)
	if not IsValid(self.Entity) then return end

	self.Entity:SetNoDraw(true)

	local iSeq = self.Entity:LookupSequence("walk")
	if iSeq <= 0 then iSeq = self.Entity:LookupSequence("Run1") end
	if iSeq <= 0 then iSeq = self.Entity:LookupSequence("walk_all") end
	if iSeq <= 0 then iSeq = self.Entity:LookupSequence("WalkUnarmed_all") end
	if iSeq <= 0 then iSeq = self.Entity:LookupSequence("walk_all_moderate") end
	if iSeq > 0 then self.Entity:ResetSequence(iSeq) end
end

-- ============================================================================
-- SetWeaponModel - 按武器表加载第三人称模型（含 WElements 与 ShowWorldModel）
-- ============================================================================
---@param sweptable table|nil
---@param camDir Vector|nil
function PANEL:SetWeaponModel(sweptable, camDir)
	if not sweptable or not sweptable.WorldModel or sweptable.WorldModel == "" then
		self:SetModel("")
		return
	end

	self:SetModel(sweptable.WorldModel)
	if not IsValid(self.Entity) then return end

	local elements = self:ResolveWeaponWElements(sweptable)
	local wantBase = sweptable.ShowWorldModel == nil or sweptable.ShowWorldModel

	if elements then
		local order, anyCreated = self:CreateWElementModels(elements)
		self.WElements = elements
		self.wRenderOrder = order
		if not wantBase and not anyCreated then
			self.ShowBaseModel = true
		else
			self.ShowBaseModel = wantBase
		end
		self.CenterPivot = true
	else
		self.ShowBaseModel = true
		self.CenterPivot = false
	end

	self:ComputePreviewBounds()
	self:AutoCam(camDir)
end

-- ============================================================================
-- AutoCam - 按模型（及 WElements）联合包围盒自动设置相机视角
-- ============================================================================
---@param camDir Vector|nil
function PANEL:AutoCam(camDir)
	if IsValid(self.Entity) then
		local mins, maxs = self:GetPreviewBounds()
		if mins and maxs then
			local dist = math.max(mins:Distance(maxs), 1)
			self:SetCamPos(dist * (camDir or Vector(0.75, 0.75, 0.5)))
			self:SetLookAt((mins + maxs) * 0.5)
		end
	end
end

-- ============================================================================
-- LayoutEntity - 控制模型自转并在 CenterPivot 模式下保持视觉中心居中
-- ============================================================================
function PANEL:LayoutEntity(ent)
	if self.bAnimated then
		self:RunAnimation()
	end

	local ang = Angle(0, RealTime() * 10 % 360, 0)
	ent:SetAngles(ang)

	if self.CenterPivot and self.PreviewCenterOffset then
		local c = self.PreviewCenterOffset
		local offset = Vector(c.x, c.y, c.z)
		offset:Rotate(ang)
		ent:SetPos(-offset)
	else
		ent:SetPos(Vector(0, 0, 0))
	end
end

-- ============================================================================
-- DrawWElements - 在面板 3D 上下文中绘制第三人称 SCK 挂件
-- ============================================================================
---@param boneEnt Entity
function PANEL:DrawWElements(boneEnt)
	if not self.WElements or not self.wRenderOrder then return end

	local panelCol = self:GetColor() or color_white
	local baseR = panelCol.r / 255
	local baseG = panelCol.g / 255
	local baseB = panelCol.b / 255
	local baseBlend = (self:GetAlpha() / 255) * (panelCol.a / 255)

	for _, name in ipairs(self.wRenderOrder) do
		local v = self.WElements[name]
		if v and not v.hide and v.active ~= false then
			local pos, ang = self:GetWElementBoneOrientation(boneEnt, self.WElements, v)
			if pos and ang then
				local model = v.modelEnt
				local sprite = v.spriteMaterial
				local epos = v.pos
				local eang = v.angle

				if v.type == "Model" and IsValid(model) then
					if epos then
						pos = pos + ang:Forward() * epos.x + ang:Right() * epos.y + ang:Up() * epos.z
					end
					if eang then
						ang:RotateAroundAxis(ang:Up(), eang.y)
						ang:RotateAroundAxis(ang:Right(), eang.p)
						ang:RotateAroundAxis(ang:Forward(), eang.r)
					end

					model:SetPos(pos)
					model:SetAngles(ang)
					applyCachedScaleMatrix(v, model)
					applyElementStaticAppearance(v, model)

					local vc = v.color or color_white
					render.SetColorModulation(baseR * (vc.r / 255), baseG * (vc.g / 255), baseB * (vc.b / 255))
					render.SetBlend(baseBlend * (vc.a / 255))
					model:DrawModel()
				elseif v.type == "Sprite" and sprite then
					local drawpos = pos
					if epos then
						drawpos = pos + ang:Forward() * epos.x + ang:Right() * epos.y + ang:Up() * epos.z
					end
					local sz = v.size
					render.SetMaterial(sprite)
					render.DrawSprite(drawpos, sz and sz.x or 1, sz and sz.y or 1, v.color or color_white)
				end
			end
		end
	end

	render.SetColorModulation(baseR, baseG, baseB)
	render.SetBlend(baseBlend)
end

-- ============================================================================
-- DrawModel - 绘制底模与 WElements
-- ============================================================================
function PANEL:DrawModel()
	if not IsValid(self.Entity) then return end

	local enabled, leftx, topy, rightx, bottomy = surface.GetScissorRect()
	render.ClearDepth(false)
	render.SetScissorRect(leftx, topy, rightx, bottomy, enabled)

	local ret = self:PreDrawModel(self.Entity)
	if ret ~= false then
		if self.ShowBaseModel ~= false then
			self.Entity:DrawModel()
		end
		if self.WElements then
			if self.Entity.InvalidateBoneCache then self.Entity:InvalidateBoneCache() end
			if self.Entity.SetupBones then self.Entity:SetupBones() end
			self:DrawWElements(self.Entity)
		end
		self:PostDrawModel(self.Entity)
	end

	render.SetScissorRect(0, 0, 0, 0, false)
end

-- ============================================================================
-- OnRemove - 面板销毁时释放 WElements 与主体客户端模型
-- ============================================================================
function PANEL:OnRemove()
	self:ClearWElements()

	if IsValid(self.Entity) then
		self.Entity:Remove()
		self.Entity = nil
	end
end

vgui.Register("DModelPanelEx", PANEL, "DModelPanel")
