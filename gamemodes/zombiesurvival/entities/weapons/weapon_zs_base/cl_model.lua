--[[*******************************************************
	SWEP Construction Kit base code
		Created by Clavus
	Available for public use, thread at:
	   facepunch.com/threads/1032378


	DESCRIPTION:
		This script is meant for experienced scripters
		that KNOW WHAT THEY ARE DOING. Don't come to me
		with basic Lua questions.

		Just copy into your SWEP or SWEP base of choice
		and merge with your own code.

		The SWEP.VElements, SWEP.WElements and
		SWEP.ViewModelBoneMods tables are all optional
		and only have to be visible to the client.
********************************************************]]

function SWEP:Anim_Initialize()

	-- other initialize code goes here

	if CLIENT then

		-- Create a new table for every weapon instance
		self.VElements = table.FullCopy( self.VElements )
		-- [挂件一次声明] 声明 WElementsFromView（sh_elements.lua）时世界模挂件由
		-- 视模派生，不再双份维护 WElements；未声明的武器保持旧双份表路径
		if self.WElementsFromView then
			self:BuildWorldElements()
		else
			self.WElements = table.FullCopy( self.WElements )
		end
		self.ViewModelBoneMods = table.FullCopy( self.ViewModelBoneMods )

		self:CreateModels(self.VElements) -- create viewmodels
		self:CreateModels(self.WElements) -- create worldmodels

		-- init view model bone build function
		if IsValid(self:GetOwner()) then
			local vm = self:GetOwner():GetViewModel()
			if IsValid(vm) then
				self:ResetBonePositions(vm)

				-- Init viewmodel visibility
				--[[if (self.ShowViewModel == nil or self.ShowViewModel) then
					vm:SetColor(Color(255,255,255,255))
				else
					-- we set the alpha to 1 instead of 0 because else ViewModelDrawn stops being called
					vm:SetColor(Color(255,255,255,1))
					-- ^ stopped working in GMod 13 because you have to do Entity:SetRenderMode(1) for translucency to kick in
					-- however for some reason the view model resets to render mode 0 every frame so we just apply a debug material to prevent it from drawing
					vm:SetMaterial("Debug/hsv")
				end]]
			end
		end

	end

end

function SWEP:Anim_Holster()

	if CLIENT and IsValid(self:GetOwner()) then
		local vm = self:GetOwner():GetViewModel()
		if IsValid(vm) then
			self:ResetBonePositions(vm)
		end
	end

	return true
end

function SWEP:Anim_OnRemove()
	self:Anim_Holster()
	if CLIENT then
		self:RemoveModels()
	end
end

if CLIENT then

	local VEC_ONE = Vector(1, 1, 1)
	local VEC_ZERO = Vector(0, 0, 0)
	local ANG_ZERO = Angle(0, 0, 0)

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

	SWEP.vRenderOrder = nil
	function SWEP:Anim_ViewModelDrawn()

		if self.SyncCustomizeState then
			self:SyncCustomizeState()
		end

		local vm = self:GetOwner():GetViewModel()
		if not IsValid(vm) then return end

		self:UpdateBonePositions(vm)

		-- [视模型手部 IK] LHIK 左手跟随（opt-in，见 cl_viewik.lua）：
		-- 与 SCK 骨骼修改同一管线，矩阵改动进入本帧渲染
		if self.ApplyLeftHandIK then
			self:ApplyLeftHandIK(vm)
		end

		if (not self.VElements) then return end
		if (not self.vRenderOrder) then

			-- we build a render order because sprites need to be drawn after models
			self.vRenderOrder = {}

			for k, v in pairs( self.VElements ) do
				if (v.type == "Model") then
					table.insert(self.vRenderOrder, 1, k)
				elseif (v.type == "Sprite" or v.type == "Quad") then
					table.insert(self.vRenderOrder, k)
				end
			end

		end

		for k, name in ipairs( self.vRenderOrder ) do

			local v = self.VElements[name]
			if (not v) then self.vRenderOrder = nil break end
			-- 添加对 active 属性的检查，如果为 false 则跳过绘制
			if not (v.hide or v.active == false) and v.bone then

			local model = v.modelEnt
			local sprite = v.spriteMaterial

			local pos, ang = self:GetBoneOrientation( self.VElements, v, vm )

			if pos then

			if (v.type == "Model" and IsValid(model)) then

				model:SetPos(pos + ang:Forward() * v.pos.x + ang:Right() * v.pos.y + ang:Up() * v.pos.z )
				ang:RotateAroundAxis(ang:Up(), v.angle.y)
				ang:RotateAroundAxis(ang:Right(), v.angle.p)
				ang:RotateAroundAxis(ang:Forward(), v.angle.r)

				model:SetAngles(ang)
				--model:SetModelScale(v.size)
				applyCachedScaleMatrix(v, model)

				if (v.material == "") then
					model:SetMaterial("")
				elseif (model:GetMaterial() ~= v.material) then
					model:SetMaterial( v.material )
				end

				if (v.skin and v.skin ~= model:GetSkin()) then
					model:SetSkin(v.skin)
				end

				if (v.bodygroup) then
					for k, v in ipairs( v.bodygroup ) do
						if (model:GetBodygroup(k) ~= v) then
							model:SetBodygroup(k, v)
						end
					end
				end

				if (v.surpresslightning) then
					render.SuppressEngineLighting(true)
				end

				render.SetColorModulation(v.color.r/255, v.color.g/255, v.color.b/255)
				render.SetBlend(v.color.a/255)
				local inversed = v.size and (v.size.x * v.size.y * v.size.z < 0)
				if inversed then
					render.CullMode(MATERIAL_CULLMODE_CW)
				end
				model:DrawModel()
				if inversed then
					render.CullMode(MATERIAL_CULLMODE_CCW)
				end
				render.SetBlend(1)
				render.SetColorModulation(1, 1, 1)

				if (v.surpresslightning) then
					render.SuppressEngineLighting(false)
				end

			elseif (v.type == "Sprite" and sprite) then

				local drawpos = pos + ang:Forward() * v.pos.x + ang:Right() * v.pos.y + ang:Up() * v.pos.z
				render.SetMaterial(sprite)
				render.DrawSprite(drawpos, v.size.x, v.size.y, v.color)

			elseif (v.type == "Quad" and v.draw_func) then

				local drawpos = pos + ang:Forward() * v.pos.x + ang:Right() * v.pos.y + ang:Up() * v.pos.z
				ang:RotateAroundAxis(ang:Up(), v.angle.y)
				ang:RotateAroundAxis(ang:Right(), v.angle.p)
				ang:RotateAroundAxis(ang:Forward(), v.angle.r)

				cam.Start3D2D(drawpos, ang, v.size)
					local info = v.info
					if not info then
						info = {}
						v.info = info
					end
					info.pos = drawpos
					info.angle = ang
					v.draw_func( self )
				cam.End3D2D()

			end
			end
			end

		end

	end

	SWEP.wRenderOrder = nil
	function SWEP:Anim_DrawWorldModel()

		if (self.ShowWorldModel == nil or self.ShowWorldModel) then
			self:DrawModel()
		end

		self:Anim_DrawWElements()

	end

	-- 绘制 SCK 世界模型挂件（WElements）；供 Anim_DrawWorldModel 与 TPIK 镜像路径共用
	function SWEP:Anim_DrawWElements()

		if self.SyncCustomizeState then
			self:SyncCustomizeState()
		end

		if (not self.WElements) then return end

		if (not self.wRenderOrder) then

			self.wRenderOrder = {}

			for k, v in pairs( self.WElements ) do
				if (v.type == "Model") then
					table.insert(self.wRenderOrder, 1, k)
				elseif (v.type == "Sprite" or v.type == "Quad") then
					table.insert(self.wRenderOrder, k)
				end
			end

		end

		local bone_ent
		if (IsValid(self:GetOwner())) then
			bone_ent = self:GetOwner()
		else
			-- when the weapon is dropped
			bone_ent = self
		end

		for k, name in pairs( self.wRenderOrder ) do

			local v = self.WElements[name]
			if (not v) then self.wRenderOrder = nil break end
			-- 添加对 active 属性的检查，如果为 false 则跳过绘制
			if not (v.hide or v.active == false) then

			local pos, ang

			if (v.bone) then
				pos, ang = self:GetBoneOrientation( self.WElements, v, bone_ent )
			else
				pos, ang = self:GetBoneOrientation( self.WElements, v, bone_ent, "ValveBiped.Bip01_R_Hand" )
			end

			if pos then

			local model = v.modelEnt
			local sprite = v.spriteMaterial

			if (v.type == "Model" and IsValid(model)) then

				model:SetPos(pos + ang:Forward() * v.pos.x + ang:Right() * v.pos.y + ang:Up() * v.pos.z )
				ang:RotateAroundAxis(ang:Up(), v.angle.y)
				ang:RotateAroundAxis(ang:Right(), v.angle.p)
				ang:RotateAroundAxis(ang:Forward(), v.angle.r)

				model:SetAngles(ang)
				--model:SetModelScale(v.size)
				applyCachedScaleMatrix(v, model)

				if (v.material == "") then
					model:SetMaterial("")
				elseif (model:GetMaterial() ~= v.material) then
					model:SetMaterial( v.material )
				end

				if (v.skin and v.skin ~= model:GetSkin()) then
					model:SetSkin(v.skin)
				end

				if (v.bodygroup) then
					for k, v in ipairs( v.bodygroup ) do
						if (model:GetBodygroup(k) ~= v) then
							model:SetBodygroup(k, v)
						end
					end
				end

				if (v.surpresslightning) then
					render.SuppressEngineLighting(true)
				end

				render.SetColorModulation(v.color.r/255, v.color.g/255, v.color.b/255)
				render.SetBlend(v.color.a/255)
				local inversed = v.size and (v.size.x * v.size.y * v.size.z < 0)
				if inversed then
					render.CullMode(MATERIAL_CULLMODE_CW)
				end
				model:DrawModel()
				if inversed then
					render.CullMode(MATERIAL_CULLMODE_CCW)
				end
				render.SetBlend(1)
				render.SetColorModulation(1, 1, 1)

				if (v.surpresslightning) then
					render.SuppressEngineLighting(false)
				end

			elseif (v.type == "Sprite" and sprite) then

				local drawpos = pos + ang:Forward() * v.pos.x + ang:Right() * v.pos.y + ang:Up() * v.pos.z
				render.SetMaterial(sprite)
				render.DrawSprite(drawpos, v.size.x, v.size.y, v.color)

			elseif (v.type == "Quad" and v.draw_func) then

				local drawpos = pos + ang:Forward() * v.pos.x + ang:Right() * v.pos.y + ang:Up() * v.pos.z
				ang:RotateAroundAxis(ang:Up(), v.angle.y)
				ang:RotateAroundAxis(ang:Right(), v.angle.p)
				ang:RotateAroundAxis(ang:Forward(), v.angle.r)

				cam.Start3D2D(drawpos, ang, v.size)
					v.draw_func( self )
				cam.End3D2D()

			end
			end
			end

		end

	end

	function SWEP:GetBoneOrientation( basetab, tab, ent, bone_override )

		local bone, pos, ang
		if (tab.rel and tab.rel ~= "") then

			local v = basetab[tab.rel]

			if (not v) then return end

			-- Technically, if there exists an element with the same name as a bone
			-- you can get in an infinite loop. Let's just hope nobody's that stupid.
			pos, ang = self:GetBoneOrientation( basetab, v, ent )

			if (not pos) then return end

			pos = pos + ang:Forward() * v.pos.x + ang:Right() * v.pos.y + ang:Up() * v.pos.z
			ang:RotateAroundAxis(ang:Up(), v.angle.y)
			ang:RotateAroundAxis(ang:Right(), v.angle.p)
			ang:RotateAroundAxis(ang:Forward(), v.angle.r)

		else

			bone = ent:LookupBone(bone_override or tab.bone)

			if (not bone) then return end

			pos, ang = Vector(0,0,0), Angle(0,0,0)
			local m = ent:GetBoneMatrix(bone)
			if (m) then
				pos, ang = m:GetTranslation(), m:GetAngles()
			end

			if (IsValid(self:GetOwner()) and self:GetOwner():IsPlayer() and
				ent == self:GetOwner():GetViewModel() and self.ViewModelFlip) then
				ang.r = -ang.r -- Fixes mirrored models
			end

		end

		return pos, ang
	end

	function SWEP:CreateModels( tab )

		if (not tab) then return end

		-- Create the clientside models here because Garry says we can't do it in the render hook
		for k, v in pairs( tab ) do
			-- 添加对 active 属性的检查
			if v.active == false then
				-- 如果该元素被设置为 inactive，并且它之前被创建过，则移除它
				if (v.type == "Model" and IsValid(v.modelEnt)) then
					v.modelEnt:Remove()
					v.modelEnt = nil
					v.createdModel = nil -- 重置创建状态
				elseif (v.type == "Sprite" and v.spriteMaterial) then
					v.spriteMaterial = nil -- 移除材质引用
					v.createdSprite = nil
				end
			else

			-- 以下是原有的模型创建逻辑
			if (v.type == "Model" and v.model and v.model ~= "" and (not IsValid(v.modelEnt) or v.createdModel ~= v.model) and
					string.find(v.model, ".mdl") and file.Exists (v.model, "GAME") ) then

				if (IsValid(v.modelEnt)) then -- 如果模型存在但其定义已更改，则移除旧模型
					v.modelEnt:Remove()
					v.modelEnt = nil
				end

				v.modelEnt = ClientsideModel(v.model, RENDER_GROUP_VIEW_MODEL_OPAQUE)
				if (IsValid(v.modelEnt)) then
					v.modelEnt:SetPos(self:GetPos())
					v.modelEnt:SetAngles(self:GetAngles())
					v.modelEnt:SetParent(self)
					v.modelEnt:SetNoDraw(true)
					v.createdModel = v.model
				else
					v.modelEnt = nil
				end

			elseif (v.type == "Sprite" and v.sprite and v.sprite ~= "" and (not v.spriteMaterial or v.createdSprite ~= v.sprite)
				and file.Exists ("materials/"..v.sprite..".vmt", "GAME")) then

				local name = v.sprite.."-"
				local params = { ["$basetexture"] = v.sprite }
				-- make sure we create a unique name based on the selected options
				local tocheck = { "nocull", "additive", "vertexalpha", "vertexcolor", "ignorez" }
				for i, j in pairs( tocheck ) do
					if (v[j]) then
						params["$"..j] = 1
						name = name.."1"
					else
						name = name.."0"
					end
				end

				v.createdSprite = v.sprite
				v.spriteMaterial = CreateMaterial(name,"UnlitGeneric",params)

			end
			end
		end

	end
	local allbones
	local hasGarryFixedBoneScalingYet = true

	function SWEP:UpdateBonePositions(vm)

		if self.ViewModelBoneMods then

			if (not vm:GetBoneCount()) then return end

			-- !not WORKAROUND !! --
			-- We need to check all model names :/
			local loopthrough = self.ViewModelBoneMods
			if (not hasGarryFixedBoneScalingYet) then
				allbones = {}
				for i=0, vm:GetBoneCount() do
					local bonename = vm:GetBoneName(i)
					if (self.ViewModelBoneMods[bonename]) then
						allbones[bonename] = self.ViewModelBoneMods[bonename]
					else
						allbones[bonename] = {
							scale = Vector(1,1,1),
							pos = Vector(0,0,0),
							angle = Angle(0,0,0)
						}
					end
				end

				loopthrough = allbones
			end
			-- !! ----------- !! --

			for k, v in pairs( loopthrough ) do
				local bone = vm:LookupBone(k)

				if bone then

				-- !not WORKAROUND !! --
				local s = v.scale
				local p = v.pos
				if (not hasGarryFixedBoneScalingYet) then
					s = Vector(v.scale.x, v.scale.y, v.scale.z)
					p = Vector(v.pos.x, v.pos.y, v.pos.z)
					local ms = Vector(1, 1, 1)
					local cur = vm:GetBoneParent(bone)
					while(cur >= 0) do
						local pscale = loopthrough[vm:GetBoneName(cur)].scale
						ms = ms * pscale
						cur = vm:GetBoneParent(cur)
					end
					s = s * ms
				end
				-- !! ----------- !! --

				if vm:GetManipulateBoneScale(bone) ~= s then
					vm:ManipulateBoneScale( bone, s )
				end
				if vm:GetManipulateBoneAngles(bone) ~= v.angle then
					vm:ManipulateBoneAngles( bone, v.angle )
				end
				if vm:GetManipulateBonePosition(bone) ~= p then
					vm:ManipulateBonePosition( bone, p )
				end
				end
			end
		else
			self:ResetBonePositions(vm)
		end

	end

	function SWEP:ResetBonePositions(vm)
		-- New code
		vm:SetColor(color_white)
		vm:SetMaterial("")
		--------

		if (not vm:GetBoneCount()) then return end
		for i=0, vm:GetBoneCount() do
			vm:ManipulateBoneScale( i, VEC_ONE )
			vm:ManipulateBoneAngles( i, ANG_ZERO )
			vm:ManipulateBonePosition( i, VEC_ZERO )
		end

	end

	--[[*************************
		Global utility code
	*************************]]

	-- Fully copies the table, meaning all tables inside this table are copied too and so on (normal table.Copy copies only their reference).
	-- Does not copy entities of course, only copies their reference.
	-- WARNING: do not use on tables that contain themselves somewhere down the line or you'll get an infinite loop

end

----------------
-- Extra code --
----------------

function SWEP:RemoveModels()
	if (self.VElements) then
		for k, v in pairs( self.VElements ) do
			if (IsValid( v.modelEnt )) then
				v.modelEnt:Remove()
				v.modelEnt = nil
			end
		end
	end
	if (self.WElements) then
		for k, v in pairs( self.WElements ) do
			if (IsValid( v.modelEnt )) then
				v.modelEnt:Remove()
				v.modelEnt = nil
			end
		end
	end
end

function SWEP:DrawWorldModel()
	local owner = self:GetOwner()
	-- 在特定情况下（如玩家为隐形人或处于出生保护）不绘制世界模型。
	if owner:IsValid() and (owner.ShadowMan or owner.SpawnProtection) then return end

	-- ZS TPIK：由客户端镜像世界模型接管第三人称绘制（见 gamemode/cl_tpik.lua）。
	-- 镜像 bonemerge 到玩家，位置与原生引擎绘制一致；返回 true 时跳过引擎模型。
	if ZSTPIK and ZSTPIK.DrawMirror and ZSTPIK.DrawMirror(self, owner) then
		self:Anim_DrawWElements() -- 镜像已代替引擎模型，SCK 挂件仍需绘制
		return
	end

	self:Anim_DrawWorldModel()
end