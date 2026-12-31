-- ============================================================================
-- prop_deathguard/cl_init.lua - 死神装甲骷髅兵（客户端）
-- 负责：发光眼，以及铁包木盾上的铁箍（木芯由服务端木板承担）
-- ============================================================================

INC_CLIENT()

local matGlow = Material("sprites/glow04_noz")
local colEye = Color(255, 40, 40, 240)
local ironModel = "models/props_debris/metal_panel01a.mdl"

local function EnsureBand(self, key)
	local band = self[key]
	if IsValid(band) then
		return band
	end
	band = ClientsideModel(ironModel, RENDERGROUP_OPAQUE)
	if not IsValid(band) then
		return NULL
	end
	band:SetNoDraw(true)
	self[key] = band
	return band
end

function ENT:Initialize()
	self.EyeL = Vector(3, 2.2, 0)
	self.EyeR = Vector(3, -2.2, 0)
end

function ENT:OnRemove()
	if IsValid(self.BandH) then
		self.BandH:Remove()
	end
	if IsValid(self.BandV) then
		self.BandV:Remove()
	end
end

function ENT:DrawIronBands()
	local bone = self:LookupBone("ValveBiped.Bip01_L_Hand")
	if not bone then
		return
	end
	local matrix = self:GetBoneMatrix(bone)
	if not matrix then
		return
	end

	local pos = matrix:GetTranslation()
	local ang = matrix:GetAngles()
	local shieldPos = pos + ang:Forward() * 3.4 + ang:Right() * 2.1

	local bandH = EnsureBand(self, "BandH")
	local bandV = EnsureBand(self, "BandV")
	if not (IsValid(bandH) and IsValid(bandV)) then
		return
	end

	local matH = Matrix()
	matH:Scale(Vector(0.68, 0.08, 0.09))
	bandH:EnableMatrix("RenderMultiply", matH)
	bandH:SetPos(shieldPos)
	bandH:SetAngles(ang)
	bandH:SetColor(Color(150, 150, 158))
	bandH:DrawModel()

	local matV = Matrix()
	matV:Scale(Vector(0.08, 0.09, 0.68))
	bandV:EnableMatrix("RenderMultiply", matV)
	bandV:SetPos(shieldPos)
	bandV:SetAngles(ang)
	bandV:SetColor(Color(150, 150, 158))
	bandV:DrawModel()
end

function ENT:Draw()
	self:DrawModel()
	self:DrawIronBands()

	local bone = self:LookupBone("ValveBiped.Bip01_Head1")
	if not bone then
		return
	end

	local matrix = self:GetBoneMatrix(bone)
	if not matrix then
		return
	end

	local pos = matrix:GetTranslation()
	local ang = matrix:GetAngles()
	local left = pos + ang:Forward() * 3.2 + ang:Right() * -2.1 + ang:Up() * 1.4
	local right = pos + ang:Forward() * 3.2 + ang:Right() * 2.1 + ang:Up() * 1.4

	render.SetMaterial(matGlow)
	render.DrawSprite(left, 6, 6, colEye)
	render.DrawSprite(right, 6, 6, colEye)

	local light = DynamicLight(self:EntIndex())
	if light then
		light.pos = pos
		light.r = 255
		light.g = 30
		light.b = 30
		light.brightness = 1.4
		light.Decay = 400
		light.Size = 48
		light.DieTime = CurTime() + 0.1
	end
end
