-- ============================================================================
-- prop_deathguard/init.lua - 死神装甲骷髅兵（服务器）
-- 负责：出土、追击人类、近战；模型只用本仓库/HL2/CSS 现成资源
-- ============================================================================

INC_SERVER()

local CurTime = CurTime
local IsValid = IsValid
local ents_Create = ents.Create
local util_IsValidModel = util.IsValidModel

local function PickModel(candidates, fallback)
	for i = 1, #candidates do
		local mdl = candidates[i]
		if util_IsValidModel(mdl) then
			return mdl
		end
	end
	return fallback
end

function ENT:Initialize()
	local model = PickModel({
		"models/player/skeleton.mdl",
		"models/player/zombie_classic_hbfix.mdl",
		"models/player/zombie_classic.mdl",
	}, "models/player/zombie_classic.mdl")

	self:SetModel(model)
	self:SetHealth(self.GuardHealth)
	self:SetMaxHealth(self.GuardHealth)
	self:SetMoveType(MOVETYPE_STEP)
	self:SetSolid(SOLID_BBOX)
	self:SetCollisionGroup(COLLISION_GROUP_NPC)
	self:SetCollisionBounds(Vector(-16, -16, 0), Vector(16, 16, 72))
	self:SetTrigger(false)
	self:DrawShadow(true)
	self:SetColor(Color(150, 150, 158))

	self.GroundPos = self:GetPos()
	self:SetPos(self.GroundPos - Vector(0, 0, self.RiseDepth))
	self.RiseEnd = CurTime() + self.RiseTime
	self.NextAttack = 0
	self.NextMoveThink = 0
	self.Rising = true

	local rise = self:LookupSequence("zombie_slump_rise_02_fast")
	if not rise or rise < 0 then
		rise = self:LookupSequence("zombie_slump_rise")
	end
	if rise and rise >= 0 then
		self:ResetSequence(rise)
		self:SetPlaybackRate(1)
	end

	self:EmitSound("physics/concrete/boulder_impact_hard" .. math.random(1, 4) .. ".wav", 75, 70)
	self:NextThink(CurTime())
end

function ENT:SetGuardOwner(pl)
	self.GuardOwner = pl
	self:SetOwner(pl)
end

function ENT:AttachGear()
	if self.GearAttached then
		return
	end
	self.GearAttached = true

	local shieldModel = PickModel({
		"models/props_debris/wood_board05a.mdl",
		"models/props_debris/wood_chunk05f.mdl",
		"models/props_junk/wood_crate001a.mdl",
	}, "models/props_junk/wood_crate001a.mdl")
	local ironModel = PickModel({
		"models/props_debris/metal_panel01a.mdl",
		"models/props_debris/metal_panel02a.mdl",
		"models/props_c17/TrapPropeller_Blade.mdl",
	}, "models/props_debris/metal_panel01a.mdl")
	local swordModel = PickModel({
		"models/weapons/w_knife_t.mdl",
		"models/weapons/w_knife_ct.mdl",
		"models/weapons/w_stunbaton.mdl",
		"models/weapons/w_crowbar.mdl",
	}, "models/weapons/w_crowbar.mdl")
	local armorModel = PickModel({
		"models/props_debris/metal_panel02a.mdl",
		"models/props_debris/metal_panel01a.mdl",
	}, "models/props_debris/metal_panel01a.mdl")

	-- 铁包木头：公开资料里的 heater 盾是木芯外包窄铁边/铁箍，盾高约及膝、宽约肩宽。
	-- 木板做主体，略大的铁板垫后露出铁边；横竖铁箍由客户端补画。剑按单手剑比例略放大。
	-- 预览里原先盾/甲过大、离手太远，这里收小并贴近手骨
	self.Shield = self:MakeGear(shieldModel, "ValveBiped.Bip01_L_Hand", Vector(2.4, 1.2, 0), Angle(0, 80, 90), 0.42, Color(132, 92, 48))
	self.ShieldRim = self:MakeGear(ironModel, "ValveBiped.Bip01_L_Hand", Vector(2.1, 1.2, 0), Angle(0, 80, 90), 0.48, Color(112, 112, 120))
	self.Sword = self:MakeGear(swordModel, "ValveBiped.Bip01_R_Hand", Vector(2.6, 0.6, -1.2), Angle(0, 90, -80), 1.25, Color(200, 200, 210))
	self.Armor = self:MakeGear(armorModel, "ValveBiped.Bip01_Spine2", Vector(3.2, 0, 0), Angle(0, 90, 90), 0.20, Color(130, 130, 140))
end

function ENT:MakeGear(model, boneName, pos, ang, scale, color)
	local gear = ents_Create("prop_dynamic")
	if not IsValid(gear) then
		return NULL
	end

	gear:SetModel(model)
	gear:SetPos(self:GetPos())
	gear:SetAngles(self:GetAngles())
	gear:SetParent(self)
	gear:SetOwner(self)
	gear:Spawn()
	gear:SetSolid(SOLID_NONE)
	gear:SetCollisionGroup(COLLISION_GROUP_IN_VEHICLE)
	gear:SetModelScale(scale, 0)
	gear:SetColor(color)
	-- 盾剑模型没有对应骨骼，不用 BONEMERGE，直接 FollowBone
	local bone = self:LookupBone(boneName)
	if bone then
		gear:FollowBone(self, bone)
		gear:SetLocalPos(pos)
		gear:SetLocalAngles(ang)
	end
	self:DeleteOnRemove(gear)
	return gear
end

function ENT:FinishRise()
	if not self.Rising then
		return
	end
	self.Rising = false
	self:SetPos(self.GroundPos)
	self:AttachGear()

	local idle = self:LookupSequence("idle_subtle")
	if not idle or idle < 0 then
		idle = self:LookupSequence("Idle_Unarmed")
	end
	if idle and idle >= 0 then
		self:ResetSequence(idle)
	end
end

function ENT:FindTarget()
	local best, bestDist
	local origin = self:GetPos()
	local players = player.GetAll()
	for i = 1, #players do
		local pl = players[i]
		if pl:IsValidLivingHuman() and not (pl.GetStatus and IsValid(pl:GetStatus("zsdowned"))) then
			local dist = origin:DistToSqr(pl:GetPos())
			if not bestDist or dist < bestDist then
				best = pl
				bestDist = dist
			end
		end
	end
	return best
end

function ENT:Think()
	local now = CurTime()
	local owner = self.GuardOwner
	if not (IsValid(owner) and owner:Alive() and owner:Team() == TEAM_UNDEAD) then
		self:Remove()
		return
	end

	if self.Rising then
		local frac = 1 - math.Clamp((self.RiseEnd - now) / self.RiseTime, 0, 1)
		local pos = self.GroundPos - Vector(0, 0, self.RiseDepth * (1 - frac))
		self:SetPos(pos)
		if frac >= 1 then
			self:FinishRise()
		end
		self:NextThink(now)
		return true
	end

	if now >= (self.NextMoveThink or 0) then
		self.NextMoveThink = now + 0.15
		local target = self:FindTarget()
		self.Target = target
		if IsValid(target) then
			local dest = target:GetPos()
			local mypos = self:GetPos()
			local dir = dest - mypos
			dir.z = 0
			local dist = dir:Length()
			if dist > 1 then
				dir:Normalize()
				self:SetAngles(Angle(0, dir:Angle().yaw, 0))
				if dist > self.MeleeRange * 0.7 then
					local nextpos = mypos + dir * math.min(self.MoveSpeed * 0.15, dist)
					local tr = util.TraceHull({
						start = mypos + Vector(0, 0, 8),
						endpos = nextpos + Vector(0, 0, 8),
						mins = Vector(-14, -14, 0),
						maxs = Vector(14, 14, 68),
						filter = self,
						mask = MASK_NPCSOLID,
					})
					if not tr.Hit then
						local ground = util.TraceHull({
							start = nextpos + Vector(0, 0, 36),
							endpos = nextpos - Vector(0, 0, 48),
							mins = Vector(-14, -14, 0),
							maxs = Vector(14, 14, 8),
							filter = self,
							mask = MASK_NPCSOLID,
						})
						if ground.Hit and not ground.StartSolid then
							nextpos.z = ground.HitPos.z
						end
						self:SetPos(nextpos)
					end
				end
			end

			if dist <= self.MeleeRange and now >= self.NextAttack then
				self.NextAttack = now + 1.15
				self:EmitSound("weapons/crowbar/crowbar_impact" .. math.random(1, 2) .. ".wav", 70, 95)
				local dmg = DamageInfo()
				dmg:SetAttacker(IsValid(owner) and owner or self)
				dmg:SetInflictor(self)
				dmg:SetDamage(self.MeleeDamage)
				dmg:SetDamageType(DMG_SLASH)
				dmg:SetDamageForce(dir * 200)
				target:TakeDamageInfo(dmg)
			end
		end
	end

	self:NextThink(now)
	return true
end

function ENT:OnTakeDamage(dmginfo)
	local attacker = dmginfo:GetAttacker()
	if IsValid(attacker) and attacker:IsPlayer() and attacker:Team() == TEAM_UNDEAD then
		return
	end

	self:SetHealth(self:Health() - dmginfo:GetDamage())
	if self:Health() <= 0 then
		self:EmitSound("npc/zombie/zombie_die" .. math.random(1, 3) .. ".wav", 75, 90)
		self:Remove()
	end
end

function ENT:UpdateTransmitState()
	return TRANSMIT_PVS
end
