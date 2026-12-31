--[[
    死神镰刀（Death Boss 专用）

    游戏内位置：成为死神 BOSS 后手持；左键镰刀连击，R 吸取 1200 内一名人类，G 在身边召唤两名装甲骷髅兵
    文件位置：
        本文件    entities/weapons/weapon_zs_deathscythe.lua    技能、落点、HUD、镰刀外观
        关联      gamemode/zombieclasses/boss_death.lua         职业属性、动画、外观
                  entities/weapons/weapon_zs_scythe/            人类巨型镰刀基类
                  entities/entities/status_deathpull/           被吸者减速/定身（可攻击）
                  entities/entities/prop_deathguard/            G 键召唤的装甲骷髅兵
                  gamemode/d3bot/.../undead_fallback.lua        机器人死神技能决策
    常改：
        近战伤害        SWEP.MeleeDamage           L32
        牵引距离        SWEP.TeleportRange         L40
        减速时长        SWEP.PullSlowTime          L41
        召唤冷却        SWEP.SummonDelay           L46
    区域：
        1 属性与 DT     2 输入     3 牵引
        4 召唤          5 镰刀外观与 HUD
]]
AddCSLuaFile()

SWEP.Base = "weapon_zs_scythe"

SWEP.PrintName = "" .. translate.Get("weapon_zs_deathscythe")
SWEP.Description = "" .. translate.Get("weapon_zs_deathscythe_description")
SWEP.HoldType = "melee2"

SWEP.ZombieOnly = true
SWEP.AllowQualityWeapons = false

SWEP.MeleeDamage = 40
SWEP.MeleeRange = 90
SWEP.MeleeSize = 4
SWEP.MeleeKnockBack = 0
SWEP.Primary.Delay = 1.1

SWEP.Secondary.Automatic = false

SWEP.TeleportRange = 1200
SWEP.PullSlowTime = 2
SWEP.PullRootTime = 0.55
SWEP.TeleportPullRadius = 56
SWEP.TeleportCooldown = 12
SWEP.TeleportFailCooldown = 6
SWEP.SummonDelay = 18
SWEP.SummonCount = 2
SWEP.MaxGuards = 4

-- 传送状态需要显式注册 DT。
-- 注意不能占用 0 号槽，因为基类 weapon_zs_basemelee 已用它同步 PowerCombo。
-- Float 4 是基类 ParryTime，牵引冷却用 Float 5，召唤冷却用 Float 6。
function SWEP:SetupDataTables()
	self.BaseClass.SetupDataTables(self)
	self:NetworkVar("Entity", 1, "TeleportTarget")
	self:NetworkVar("Float", 2, "TeleportEndTime")
	self:NetworkVar("Float", 3, "TeleportStartTime")
	self:NetworkVar("Float", 5, "TeleportReady")
	self:NetworkVar("Float", 6, "SummonReady")
end

local math_random = math.random
local math_Clamp = math.Clamp
local math_Round = math.Round
local math_cos = math.cos
local math_sin = math.sin
local math_rad = math.rad
local CurTime = CurTime
local IsValid = IsValid
local ents_FindByClass = ents.FindByClass
local player_GetAll = player.GetAll
local util_TraceHull = util.TraceHull

function SWEP:IsTeleporting()
	return self:GetTeleportEndTime() > CurTime()
end

---@param victim Player
---@return boolean
function SWEP:CanTargetHuman(victim)
	if not (IsValid(victim) and victim:IsValidLivingHuman()) then
		return false
	end
	if victim.GetStatus and IsValid(victim:GetStatus("zsdowned")) then
		return false
	end
	return true
end

-- R键：开始牵引 / 再按取消
function SWEP:Reload()
	local owner = self:GetOwner()
	if not IsValid(owner) then
		return
	end

	local now = CurTime()
	if (self.NextReloadToggle or 0) > now then
		return
	end
	self.NextReloadToggle = now + 0.35

	if SERVER and self:IsTeleporting() then
		self:StopTeleport("cancel")
		return
	end

	if CLIENT then
		return
	end

	if self:IsTeleporting() then
		return
	end

	if now < (self:GetTeleportReady() or 0) then
		return
	end

	local victim = self:FindTeleportTarget()
	if not victim then
		return
	end

	self:StartTeleport(victim)
end

function SWEP:SecondaryAttack()
end

function SWEP:Think()
	self.BaseClass.Think(self)

	if not SERVER or not self:IsTeleporting() then
		return
	end

	local owner = self:GetOwner()
	local victim = self:GetTeleportTarget()

	if not (IsValid(owner) and owner:Alive() and owner:Team() == TEAM_UNDEAD) then
		self:StopTeleport("invalid")
		return
	end

	if not self:CanTargetHuman(victim) then
		self:StopTeleport("invalid")
	end
end

function SWEP:Holster()
	if SERVER then
		self:StopTeleport("holster")
	end
	return self.BaseClass.Holster(self)
end

function SWEP:OnRemove()
	if SERVER then
		self:StopTeleport("remove")
	end
	if self.BaseClass.OnRemove then
		self.BaseClass.OnRemove(self)
	end
end

if SERVER then
	function SWEP:StartTeleport(victim)
		local owner = self:GetOwner()
		if not (IsValid(owner) and owner:Alive() and self:CanTargetHuman(victim)) then
			return false
		end

		if self:IsTeleporting() then
			self:StopTeleport("restart")
		end

		local starttime = CurTime()
		local duration = self.PullSlowTime + self.PullRootTime
		local endtime = starttime + duration

		self:SetTeleportReady(endtime)
		self.TeleportOwner = owner
		self.TeleportVictim = victim

		self:SetTeleportTarget(victim)
		self:SetTeleportEndTime(endtime)
		self:SetTeleportStartTime(starttime)

		-- 不用 Freeze：Freeze 会禁攻击，这是旧牵引的已知 bug
		victim:GiveStatus("deathpull", duration + 0.2)

		owner:SetNWBool("DeathTeleportIsOwner", true)
		victim:SetNWBool("DeathTeleportIsOwner", false)
		owner:SetNWFloat("DeathTeleportStartTime", starttime)
		owner:SetNWFloat("DeathTeleportEndTime", endtime)
		victim:SetNWFloat("DeathTeleportStartTime", starttime)
		victim:SetNWFloat("DeathTeleportEndTime", endtime)
		victim:SetNWEntity("DeathScytheOwner", owner)

		self.TeleportTimerId = "deathscythe_teleport_" .. self:EntIndex()
		timer.Create(self.TeleportTimerId, duration, 1, function()
			if IsValid(self) then
				self:FinishTeleport()
			end
		end)

		owner:EmitSound("hl1/ambience/particle_suck1.wav", 80, 110)
		victim:EmitSound("ambient/levels/citadel/weapon_disintegrate2.wav", 75, 90)
		return true
	end

	function SWEP:FinishTeleport()
		if not self.TeleportVictim and not (self:GetTeleportTarget() and IsValid(self:GetTeleportTarget())) then
			return
		end

		local owner = self:GetOwner()
		if not IsValid(owner) then
			owner = self.TeleportOwner
		end
		local victim = self:GetTeleportTarget()
		if not IsValid(victim) then
			victim = self.TeleportVictim
		end

		local pulled = false
		if IsValid(owner) and owner:Alive() and self:CanTargetHuman(victim) then
			local distSqr = owner:GetPos():DistToSqr(victim:GetPos())
			local maxRange = self.TeleportRange * 1.15
			if distSqr <= maxRange * maxRange then
				local oldpos = victim:WorldSpaceCenter()
				self:TeleportTargetToOwner(owner, victim)
				pulled = true
				owner:EmitSound("hl1/fvox/activated.wav", 75, 100)
				victim:EmitSound("hl1/fvox/panic01.wav", 75, 120)

				local effectdata = EffectData()
				effectdata:SetOrigin(oldpos)
				effectdata:SetNormal(owner:GetUp())
				effectdata:SetEntity(victim)
				util.Effect("death_shade", effectdata, true, true)

				effectdata:SetOrigin(victim:WorldSpaceCenter())
				util.Effect("death_shade", effectdata, true, true)
			end
		end

		if pulled then
			self:SetTeleportReady(CurTime() + self.TeleportCooldown)
		else
			self:SetTeleportReady(CurTime() + self.TeleportFailCooldown)
			if IsValid(owner) then
				owner:EmitSound("buttons/button10.wav", 70, 80)
			end
		end

		self:StopTeleport("finish")
	end

	function SWEP:ClearVictimPull(victim)
		if not IsValid(victim) then
			return
		end
		victim:Freeze(false)
		local status = victim.GetStatus and victim:GetStatus("deathpull")
		if IsValid(status) then
			status:Remove()
		end
		victim:SetNWBool("DeathTeleportIsOwner", false)
		victim:SetNWFloat("DeathTeleportStartTime", 0)
		victim:SetNWFloat("DeathTeleportEndTime", 0)
		victim:SetNWEntity("DeathScytheOwner", NULL)
	end

	function SWEP:StopTeleport(reason)
		if self.TeleportTimerId then
			if timer.Exists(self.TeleportTimerId) then
				timer.Remove(self.TeleportTimerId)
			end
			self.TeleportTimerId = nil
		end

		local victim = self:GetTeleportTarget()
		if not IsValid(victim) then
			victim = self.TeleportVictim
		end
		self:ClearVictimPull(victim)

		local owner = self:GetOwner()
		if not IsValid(owner) then
			owner = self.TeleportOwner
		end

		if IsValid(owner) then
			owner:SetNWBool("DeathTeleportIsOwner", false)
			owner:SetNWFloat("DeathTeleportStartTime", 0)
			owner:SetNWFloat("DeathTeleportEndTime", 0)
		end

		self.TeleportOwner = nil
		self.TeleportVictim = nil
		self:SetTeleportTarget(NULL)
		self:SetTeleportEndTime(0)
		self:SetTeleportStartTime(0)

		if reason ~= "finish" and reason ~= "restart" then
			self:SetTeleportReady(CurTime() + self.TeleportFailCooldown)
		end
	end

	function SWEP:FindTeleportTarget()
		local owner = self:GetOwner()
		if not IsValid(owner) then
			return
		end

		local tr = owner:CompensatedMeleeTrace(self.TeleportRange, 10)
		local ent = tr.Entity
		if self:CanTargetHuman(ent) then
			return ent
		end
	end

	function SWEP:TeleportTargetToOwner(owner, victim)
		if not (IsValid(owner) and IsValid(victim)) then
			return
		end

		local bosspos = owner:GetPos()
		local mins = victim:OBBMins()
		local maxs = victim:OBBMaxs()
		local height = maxs.z - mins.z

		local filter = {owner, victim}
		for _, pl in ipairs(player_GetAll()) do
			if pl ~= owner and pl ~= victim then
				filter[#filter + 1] = pl
			end
		end

		local function FindSafeSpot(centerpos, radius)
			for r = 0, 2 do
				local curradius = radius * (1 + r * 0.6)
				for i = 1, 12 do
					local ang = (i - 1) * 30 + math_random() * 8
					local pos = centerpos + Angle(0, ang, 0):Forward() * curradius

					local tr = util_TraceHull({
						start = pos + Vector(0, 0, 96),
						endpos = pos + Vector(0, 0, -128),
						mins = mins,
						maxs = maxs,
						filter = filter,
						mask = MASK_PLAYERSOLID,
					})

					if tr.Hit and not tr.StartSolid and not tr.HitSky and not tr.HitNoDraw then
						local groundpos = tr.HitPos + Vector(0, 0, 2)
						local up = util_TraceHull({
							start = groundpos,
							endpos = groundpos + Vector(0, 0, height + 4),
							mins = mins,
							maxs = maxs,
							filter = filter,
							mask = MASK_PLAYERSOLID,
						})

						if not up.Hit and not up.StartSolid then
							return groundpos
						end
					end
				end
			end
		end

		local spot = FindSafeSpot(bosspos, self.TeleportPullRadius)
		if not spot then
			spot = FindSafeSpot(bosspos + owner:GetAimVector() * 80, self.TeleportPullRadius)
		end

		if spot then
			victim:SetPos(spot)
			victim:SetLocalVelocity(Vector(0, 0, 0))
		else
			local fallback = bosspos + owner:GetRight() * 36 + Vector(0, 0, 8)
			victim:SetPos(fallback)
			victim:SetLocalVelocity(Vector(0, 0, 0))
		end

		local victimIndex = victim:EntIndex()
		timer.Simple(0.3, function()
			if not IsValid(self) then
				return
			end
			local stuckVictim = Entity(victimIndex)
			if not (IsValid(stuckVictim) and stuckVictim:Alive()) then
				return
			end

			local stuck = util_TraceHull({
				start = stuckVictim:GetPos(),
				endpos = stuckVictim:GetPos() + Vector(0, 0, 1),
				mins = mins,
				maxs = maxs,
				filter = stuckVictim,
				mask = MASK_PLAYERSOLID,
			})

			if stuck.StartSolid then
				local respot = FindSafeSpot(IsValid(owner) and owner:GetPos() or bosspos, self.TeleportPullRadius)
				if respot then
					stuckVictim:SetPos(respot)
					stuckVictim:SetLocalVelocity(Vector(0, 0, 0))
				end
			end
		end)
	end

	function SWEP:CountOwnedGuards(owner)
		local count = 0
		local guards = ents_FindByClass("prop_deathguard")
		for i = 1, #guards do
			local guard = guards[i]
			if IsValid(guard) and guard.GuardOwner == owner then
				count = count + 1
			end
		end
		return count
	end

	function SWEP:FindGuardSpot(owner, side)
		local origin = owner:GetPos()
		local pos = origin + owner:GetRight() * (42 * side) + owner:GetForward() * 28
		local tr = util.TraceHull({
			start = pos + Vector(0, 0, 48),
			endpos = pos - Vector(0, 0, 80),
			mins = Vector(-16, -16, 0),
			maxs = Vector(16, 16, 72),
			filter = owner,
			mask = MASK_NPCSOLID,
		})
		if tr.Hit and not tr.StartSolid then
			return tr.HitPos + Vector(0, 0, 2)
		end
		return origin + owner:GetRight() * (36 * side)
	end

	function SWEP:TrySummonGuards()
		local owner = self:GetOwner()
		if not (IsValid(owner) and owner:Alive() and owner:Team() == TEAM_UNDEAD) then
			return false
		end
		if self:IsTeleporting() then
			return false
		end

		local now = CurTime()
		if now < (self:GetSummonReady() or 0) then
			return false
		end

		local living = self:CountOwnedGuards(owner)
		if living + self.SummonCount > self.MaxGuards then
			return false
		end

		self:SetSummonReady(now + self.SummonDelay)
		owner:EmitSound("npc/zombie/zombie_voice_idle" .. math_random(14) .. ".wav", 75, 55)
		owner:EmitSound("physics/concrete/concrete_break2.wav", 78, 70)

		for i = 1, self.SummonCount do
			local side = i == 1 and -1 or 1
			local guard = ents.Create("prop_deathguard")
			if IsValid(guard) then
				guard:SetPos(self:FindGuardSpot(owner, side))
				guard:SetAngles(Angle(0, owner:EyeAngles().yaw, 0))
				guard:Spawn()
				guard:SetGuardOwner(owner)
			end
		end
		return true
	end

	concommand.Add("zs_death_summon", function(pl)
		if not (IsValid(pl) and pl:Alive() and pl:Team() == TEAM_UNDEAD) then
			return
		end
		local classtab = pl:GetZombieClassTable()
		if not classtab or classtab.Name ~= "Death" then
			return
		end
		local wep = pl:GetActiveWeapon()
		if IsValid(wep) and wep.TrySummonGuards then
			wep:TrySummonGuards()
		end
	end)
end

if not CLIENT then
	return
end

-- 死神镰刀外观：公开形象里刃长大约是可见柄长的一半到三分之一；这里沿用原 SCK 长柄，把刃加长并改成暗紫金属
SWEP.VElements = {
	["stick1+++"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0, -0.327, -11.448), angle = Angle(0, 0, 180), size = Vector(0.7, 0.7, 1.35), color = Color(42, 28, 48, 255), surpresslightning = false, material = "models/cs_italy/pwtrim2", skin = 0, bodygroup = {} },
	["stick1+"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0, 2.653, 19.566), angle = Angle(0, 0, 180), size = Vector(0.7, 0.7, 1.35), color = Color(42, 28, 48, 255), surpresslightning = false, material = "models/cs_italy/pwtrim2", skin = 0, bodygroup = {} },
	["BLADE"] = { type = "Model", model = "models/gibs/manhack_gib05.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0.056, 15.0, 35.8), angle = Angle(-166.478, 90, 90), size = Vector(2.45, 0.95, 2.45), color = Color(70, 40, 90, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["BLADE+++"] = { type = "Model", model = "models/gibs/manhack_gib05.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0.056, 13.4, 31.2), angle = Angle(-174.937, 90, 90), size = Vector(2.15, 0.9, 2.15), color = Color(55, 30, 75, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["BLADE++"] = { type = "Model", model = "models/gibs/manhack_gib05.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0.056, 13.8, 33.1), angle = Angle(-171.433, 90, 90), size = Vector(2.2, 0.92, 2.2), color = Color(62, 34, 82, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["stick1"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(3.157, 1.488, 2.286), angle = Angle(180, 78.477, -7.24), size = Vector(0.7, 0.7, 1.35), color = Color(42, 28, 48, 255), surpresslightning = false, material = "models/cs_italy/pwtrim2", skin = 0, bodygroup = {} },
	["stick1++"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0.056, 1.58, 34.312), angle = Angle(180, 0, 0), size = Vector(0.9, 0.72, 1.3), color = Color(42, 28, 48, 255), surpresslightning = false, material = "models/cs_italy/pwtrim2", skin = 0, bodygroup = {} },
	["BACK"] = { type = "Model", model = "models/Gibs/helicopter_brokenpiece_03.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0.141, 0.136, 33.291), angle = Angle(7.782, -90, 99.166), size = Vector(0.07, 0.3, 0.07), color = Color(90, 50, 110, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["BLADE+"] = { type = "Model", model = "models/gibs/manhack_gib05.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0.056, 14.0, 34.2), angle = Angle(-166.478, 90, 90), size = Vector(2.3, 0.95, 2.3), color = Color(80, 42, 100, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["SAW"] = { type = "Model", model = "models/props_junk/sawblade001a.mdl", bone = "ValveBiped.Bip01_Spine4", rel = "stick1", pos = Vector(0.2, 8.4, 33.6), angle = Angle(0, 90, 78), size = Vector(0.42, 0.42, 0.42), color = Color(90, 50, 120, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
}

SWEP.WElements = {
	["blade++++"] = { type = "Model", model = "models/gibs/manhack_gib05.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0.056, 13.4, 31.2), angle = Angle(-174.937, 90, 90), size = Vector(2.15, 0.9, 2.15), color = Color(55, 30, 75, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["pole+"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0, 2.812, 19.566), angle = Angle(0, 0, 180), size = Vector(0.7, 0.7, 1.35), color = Color(42, 28, 48, 255), surpresslightning = false, material = "models/cs_italy/pwtrim2", skin = 0, bodygroup = {} },
	["blade++"] = { type = "Model", model = "models/gibs/manhack_gib05.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0.056, 14.0, 34.2), angle = Angle(-166.478, 90, 90), size = Vector(2.3, 0.95, 2.3), color = Color(80, 42, 100, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["blade+"] = { type = "Model", model = "models/gibs/manhack_gib05.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0.056, 15.0, 35.8), angle = Angle(-166.478, 90, 90), size = Vector(2.45, 0.95, 2.45), color = Color(70, 40, 90, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["blade+++"] = { type = "Model", model = "models/gibs/manhack_gib05.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0.056, 13.8, 33.1), angle = Angle(-171.433, 90, 90), size = Vector(2.2, 0.92, 2.2), color = Color(62, 34, 82, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["pole++"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0.056, 1.58, 34.312), angle = Angle(180, 0, 0), size = Vector(0.9, 0.72, 1.3), color = Color(42, 28, 48, 255), surpresslightning = false, material = "models/cs_italy/pwtrim2", skin = 0, bodygroup = {} },
	["back"] = { type = "Model", model = "models/Gibs/helicopter_brokenpiece_03.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0.141, 0.136, 33.291), angle = Angle(7.782, -90, 99.166), size = Vector(0.07, 0.3, 0.07), color = Color(90, 50, 110, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
	["pole"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "", pos = Vector(3.213, 1.246, 2.063), angle = Angle(177.371, 63.734, -7.24), size = Vector(0.7, 0.7, 1.35), color = Color(42, 28, 48, 255), surpresslightning = false, material = "models/cs_italy/pwtrim2", skin = 0, bodygroup = {} },
	["pole+++"] = { type = "Model", model = "models/Gibs/HGIBS_spine.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0, -0.327, -11.448), angle = Angle(0, 0, 180), size = Vector(0.7, 0.7, 1.35), color = Color(42, 28, 48, 255), surpresslightning = false, material = "models/cs_italy/pwtrim2", skin = 0, bodygroup = {} },
	["saw"] = { type = "Model", model = "models/props_junk/sawblade001a.mdl", bone = "ValveBiped.Bip01_R_Hand", rel = "pole", pos = Vector(0.2, 8.4, 33.6), angle = Angle(0, 90, 78), size = Vector(0.42, 0.42, 0.42), color = Color(90, 50, 120, 255), surpresslightning = false, material = "models/props_canal/metalwall005b", skin = 0, bodygroup = {} },
}

function SWEP:PreDrawViewModel(vm)
	if self:IsTeleporting() then
		return true
	end

	if self.ShowViewModel == false then
		render.SetBlend(0)
	end
end

function SWEP:DrawWorldModel()
	if self:IsTeleporting() then
		return
	end

	self.BaseClass.DrawWorldModel(self)
end

function SWEP:DrawBlockHUD() end
function SWEP:DrawMeleeHud() end
function SWEP:DrawCustomHUD() end
function SWEP:CooldownRingBinding2()
	return 0
end

function SWEP:DrawHUD()
	self.BaseClass.DrawHUD(self)

	local owner = self:GetOwner()
	if not (IsValid(owner) and owner == MySelf) then
		return
	end

	local scale = BetterScreenScale()
	local now = CurTime()
	local teleLeft = math.max((self:GetTeleportReady() or 0) - now, 0)
	local summonLeft = math.max((self:GetSummonReady() or 0) - now, 0)
	local x = ScrW() * 0.5
	local y = ScrH() - 118 * scale
	local colWait = self._DeathCdWait or Color(180, 140, 220, 230)
	local colReady = self._DeathCdReady or Color(210, 210, 210, 230)
	self._DeathCdWait = colWait
	self._DeathCdReady = colReady

	draw.SimpleText(
		translate.Get("death_scythe_cd_tele") .. "  " .. (teleLeft > 0 and string.format("%.1f", teleLeft) or translate.Get("death_scythe_ready")),
		"ZSHUDFontSmallerNS",
		x - 90 * scale,
		y,
		teleLeft > 0 and colWait or colReady,
		TEXT_ALIGN_CENTER,
		TEXT_ALIGN_BOTTOM
	)
	draw.SimpleText(
		translate.Get("death_scythe_cd_summon") .. "  " .. (summonLeft > 0 and string.format("%.1f", summonLeft) or translate.Get("death_scythe_ready")),
		"ZSHUDFontSmallerNS",
		x + 90 * scale,
		y,
		summonLeft > 0 and colWait or colReady,
		TEXT_ALIGN_CENTER,
		TEXT_ALIGN_BOTTOM
	)
end

local colBarBg = Color(0, 0, 0, 200)
local colBarEdge = Color(255, 255, 255, 60)
local colBarText = Color(255, 255, 255, 235)
local colOwnerBar = Color(120, 30, 160, 220)
local colVictimBar = Color(120, 20, 20, 220)
local matReaper = Material("zombiesurvival/reaper.png")
local matGlow = Material("sprites/glow04_noz")

local function DrawTeleportProgressBar(progress, color, text, hint)
	local scale = BetterScreenScale()
	local w = ScrW() * 0.3
	local h = 18 * scale
	local x = ScrW() * 0.5 - w * 0.5
	local y = ScrH() * 0.35

	surface.SetDrawColor(colBarBg)
	surface.DrawRect(x - 2, y - 2, w + 4, h + 4)
	surface.SetDrawColor(color)
	surface.DrawRect(x, y, w * progress, h)
	surface.SetDrawColor(colBarEdge)
	surface.DrawOutlinedRect(x - 2, y - 2, w + 4, h + 4)

	if text then
		draw.SimpleText(text, "ZSHUDFontSmallerNS", ScrW() * 0.5, y - 8, colBarText, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
	end
	if hint then
		draw.SimpleText(hint, "ZSHUDFontSmallestNS", ScrW() * 0.5, y + h + 6, colBarText, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
	end
end

local function DrawReaperPortrait(x, y, size)
	surface.SetDrawColor(0, 0, 0, 200)
	surface.DrawRect(x - size * 0.5 - 2, y - size * 0.5 - 2, size + 4, size + 4)
	surface.SetMaterial(matReaper)
	surface.SetDrawColor(255, 255, 255, 255)
	surface.DrawTexturedRect(x - size * 0.5, y - size * 0.5, size, size)
end

hook.Add("HUDPaint", "DeathTeleportProgress", function()
	if not MySelf or not MySelf:IsValid() then
		return
	end

	local endtime = MySelf:GetNWFloat("DeathTeleportEndTime", 0)
	local now = CurTime()
	if endtime <= now then
		return
	end

	local starttime = MySelf:GetNWFloat("DeathTeleportStartTime", 0)
	local progress = math_Clamp((now - starttime) / math.max(endtime - starttime, 0.001), 0, 1)

	if MySelf:GetNWBool("DeathTeleportIsOwner", false) then
		DrawTeleportProgressBar(progress, colOwnerBar, translate.Get("death_teleport_owner"))
	else
		DrawTeleportProgressBar(progress, colVictimBar, translate.Get("death_teleport_victim"), translate.Get("death_teleport_victim_hint"))
	end
end)

hook.Add("HUDPaint", "DeathTeleportDirectionIndicator", function()
	if not MySelf or not MySelf:IsValid() then
		return
	end

	local endtime = MySelf:GetNWFloat("DeathTeleportEndTime", 0)
	if endtime <= CurTime() then
		return
	end
	if MySelf:GetNWBool("DeathTeleportIsOwner", false) then
		return
	end

	local deathBoss = MySelf:GetNWEntity("DeathScytheOwner", NULL)
	if not IsValid(deathBoss) then
		return
	end

	local deathPos = deathBoss:EyePos()
	local myPos = MySelf:EyePos()
	local screenPos = deathPos:ToScreen()
	local cx = ScrW() * 0.5
	local cy = ScrH() * 0.5
	local scale = BetterScreenScale()
	local distance = myPos:Distance(deathPos)
	local icon = 36 * scale

	if not screenPos.visible then
		local eyeYaw = MySelf:EyeAngles().yaw
		local toYaw = (deathPos - myPos):Angle().yaw
		local yawDiff = math_rad(math.AngleDifference(toYaw, eyeYaw))
		local arrowDistance = 120 * scale
		local arrowX = cx + math_sin(yawDiff) * arrowDistance
		local arrowY = cy - math_cos(yawDiff) * arrowDistance

		DrawReaperPortrait(arrowX, arrowY, icon)
		draw.SimpleText(math_Round(distance) .. "u", "ZSHUDFontSmallestNS", arrowX, arrowY + icon * 0.55, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
	else
		DrawReaperPortrait(screenPos.x, screenPos.y - 28 * scale, icon)
		draw.SimpleText(math_Round(distance) .. "u", "ZSHUDFontSmallestNS", screenPos.x, screenPos.y + 8 * scale, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
	end
end)

-- 人类可见：死神在视野内时，头顶画向下箭头
hook.Add("HUDPaint", "DeathBossHeadArrow", function()
	if not MySelf or not MySelf:IsValid() or MySelf:Team() ~= TEAM_HUMAN or not MySelf:Alive() then
		return
	end

	local players = player_GetAll()
	for i = 1, #players do
		local pl = players[i]
		if IsValid(pl) and pl:Alive() and pl:Team() == TEAM_UNDEAD then
			local classtab = pl.GetZombieClassTable and pl:GetZombieClassTable()
			if classtab and classtab.Name == "Death" then
				local head = pl:EyePos() + Vector(0, 0, 14)
				local screen = head:ToScreen()
				if screen.visible then
					local tr = util.TraceLine({
						start = MySelf:EyePos(),
						endpos = head,
						filter = {MySelf, pl},
						mask = MASK_SOLID,
					})
					if not tr.Hit then
						local scale = BetterScreenScale()
						local x, y = screen.x, screen.y - 18 * scale
						surface.SetDrawColor(180, 40, 220, 230)
						surface.DrawLine(x, y - 16 * scale, x, y)
						surface.DrawLine(x, y, x - 8 * scale, y - 8 * scale)
						surface.DrawLine(x, y, x + 8 * scale, y - 8 * scale)
						surface.SetMaterial(matGlow)
						surface.SetDrawColor(200, 60, 255, 180)
						surface.DrawTexturedRect(x - 8 * scale, y - 8 * scale, 16 * scale, 16 * scale)
					end
				end
			end
		end
	end
end)

local keyHeld = false
hook.Add("Think", "ZS_DeathSummonKey", function()
	local uiVisible = gui.IsGameUIVisible() or vgui.GetKeyboardFocus() ~= nil
	local down = not uiVisible and input.IsKeyDown(KEY_G)
	if down then
		if not keyHeld then
			keyHeld = true
			local pl = LocalPlayer()
			if IsValid(pl) and pl:Alive() and pl:Team() == TEAM_UNDEAD then
				local classtab = pl:GetZombieClassTable()
				if classtab and classtab.Name == "Death" then
					RunConsoleCommand("zs_death_summon")
				end
			end
		end
	else
		keyHeld = false
	end
end)
