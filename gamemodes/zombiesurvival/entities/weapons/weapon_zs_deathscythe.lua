--[[
    死神镰刀（Death Boss 专用）

    游戏内位置：成为死神 BOSS 后手持；左键镰刀连击，右键投掷强化骷髅巢穴，R 锁定一名人类并在引导结束后拽到身边
    文件位置：
        本文件    entities/weapons/weapon_zs_deathscythe.lua    技能、传送落点、HUD
        关联      gamemode/zombieclasses/boss_death.lua         职业属性、动画、外观
                  entities/weapons/weapon_zs_scythe/            人类巨型镰刀基类（连击/模型）
                  entities/entities/prop_thrownskeleton/        右键投出的巢穴
                  gamemode/d3bot/.../undead_fallback.lua        机器人死神技能决策
    常改：
        近战伤害        SWEP.MeleeDamage           L32
        引导时长        SWEP.TeleportDuration      L41
        牵引距离        SWEP.TeleportRange         L40
        召唤冷却        SWEP.SummonDelay           L45
        巢穴上限        SWEP.MaxNests              L49
    区域：
        1 属性与 DT     2 输入与安全兜底     3 牵引引导
        4 落点与召唤    5 客户端 HUD
]]
AddCSLuaFile()

SWEP.Base = "weapon_zs_scythe"

SWEP.PrintName = "" .. translate.Get("weapon_zs_deathscythe")
SWEP.Description = "" .. translate.Get("weapon_zs_deathscythe_description")
SWEP.HoldType = "melee2"

SWEP.ZombieOnly = true
SWEP.AllowQualityWeapons = false

SWEP.MeleeDamage = 52
SWEP.MeleeRange = 90
SWEP.MeleeSize = 4
SWEP.MeleeKnockBack = 0
SWEP.Primary.Delay = 1.15

SWEP.Secondary.Automatic = false

SWEP.TeleportRange = 1200
SWEP.TeleportDuration = 2.4
SWEP.TeleportPullRadius = 56
SWEP.TeleportCooldown = 12
SWEP.TeleportFailCooldown = 6
SWEP.SummonDelay = 18
SWEP.SummonCount = 2
SWEP.SummonCountLarge = 3
SWEP.SummonLargeHumanCount = 8
SWEP.MaxNests = 6

-- 传送状态需要显式注册 DT。
-- 注意不能占用 0 号槽，因为基类 weapon_zs_basemelee 已用它同步 PowerCombo。
-- Float 4 是基类 ParryTime，牵引冷却用 Float 5。
function SWEP:SetupDataTables()
	self.BaseClass.SetupDataTables(self)
	self:NetworkVar("Entity", 1, "TeleportTarget")
	self:NetworkVar("Float", 2, "TeleportEndTime")
	self:NetworkVar("Float", 3, "TeleportStartTime")
	self:NetworkVar("Float", 5, "TeleportReady")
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
local util_TraceLine = util.TraceLine
local team_NumPlayers = team.NumPlayers

-- 是否正在传送引导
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

-- R键：开始牵引 / 再按取消。用短防抖避免按住 R 时立刻取消。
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

-- Think 只做安全兜底，正常结束由服务器计时器负责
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
	---@param owner Player
	---@param victim Player
	---@return boolean
	function SWEP:HasPullLOS(owner, victim)
		local tr = util_TraceLine({
			start = owner:GetShootPos(),
			endpos = victim:WorldSpaceCenter(),
			filter = {owner, victim},
			mask = MASK_SOLID,
		})
		return not tr.Hit
	end

	-- 开始传送：只冻结死神，目标减速并可逃跑/断视线
	function SWEP:StartTeleport(victim)
		local owner = self:GetOwner()
		if not (IsValid(owner) and owner:Alive() and self:CanTargetHuman(victim)) then
			return false
		end

		if self:IsTeleporting() then
			self:StopTeleport("restart")
		end

		local starttime = CurTime()
		local endtime = starttime + self.TeleportDuration

		-- 引导期间先锁到结束时刻；真正冷却在完成/失败/取消时再写
		self:SetTeleportReady(endtime)
		self.TeleportOwner = owner
		self.TeleportVictim = victim

		self:SetTeleportTarget(victim)
		self:SetTeleportEndTime(endtime)
		self:SetTeleportStartTime(starttime)

		owner:Freeze(true)
		victim:GiveStatus("slow", self.TeleportDuration + 0.15)

		-- 双方 HUD 进度条数据
		owner:SetNWBool("DeathTeleportIsOwner", true)
		victim:SetNWBool("DeathTeleportIsOwner", false)
		owner:SetNWFloat("DeathTeleportStartTime", starttime)
		owner:SetNWFloat("DeathTeleportEndTime", endtime)
		victim:SetNWFloat("DeathTeleportStartTime", starttime)
		victim:SetNWFloat("DeathTeleportEndTime", endtime)

		-- 设置死神信息供客户端绘制方向指示
		victim:SetNWEntity("DeathScytheOwner", owner)

		-- 服务器计时器：到点必定完成并解冻
		self.TeleportTimerId = "deathscythe_teleport_" .. self:EntIndex()
		timer.Create(self.TeleportTimerId, self.TeleportDuration, 1, function()
			if IsValid(self) then
				self:FinishTeleport()
			end
		end)

		owner:EmitSound("hl1/ambience/particle_suck1.wav", 80, 110)
		victim:EmitSound("ambient/levels/citadel/weapon_disintegrate2.wav", 75, 90)
		return true
	end

	-- 完成传送：仍锁定且视线/距离有效才拽人，然后统一收尾
	function SWEP:FinishTeleport()
		-- 计时器到点即视为完成；不要用 IsTeleporting() 判断，
		-- 因为 timer 触发时 endtime 可能刚好已经 <= CurTime，IsTeleporting() 会返回 false。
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
			local maxRange = self.TeleportRange * 1.08
			if distSqr <= maxRange * maxRange and self:HasPullLOS(owner, victim) then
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

	-- 统一收尾：移除计时器、解除冻结、清空状态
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

		if IsValid(victim) then
			victim:Freeze(false)
			victim:SetNWBool("DeathTeleportIsOwner", false)
			victim:SetNWFloat("DeathTeleportStartTime", 0)
			victim:SetNWFloat("DeathTeleportEndTime", 0)
			victim:SetNWEntity("DeathScytheOwner", NULL)
		end

		local owner = self:GetOwner()
		if not IsValid(owner) then
			owner = self.TeleportOwner
		end

		if IsValid(owner) then
			owner:Freeze(false)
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

	-- 找准星方向上的一个可传送目标
	function SWEP:FindTeleportTarget()
		local owner = self:GetOwner()
		if not IsValid(owner) then
			return
		end

		local tr = owner:CompensatedMeleeTrace(self.TeleportRange, 8)
		local ent = tr.Entity

		if self:CanTargetHuman(ent) and self:HasPullLOS(owner, ent) then
			return ent
		end
	end

	-- 把目标传送到自己周围（严格空地检测，避免卡住）
	function SWEP:TeleportTargetToOwner(owner, victim)
		if not (IsValid(owner) and IsValid(victim)) then
			return
		end

		local bosspos = owner:GetPos()
		local mins = victim:OBBMins()
		local maxs = victim:OBBMaxs()
		local height = maxs.z - mins.z

		-- 过滤所有玩家，避免传送到别人身上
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

					-- 从上往下找地面；StartSolid 说明候选点本身卡在障碍里，直接跳过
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

						-- 检查头顶到站立空间是否通畅（没被路障/天花板挡住）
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
		-- 周围找不到，就在 boss 面朝方向前方再找
		if not spot then
			spot = FindSafeSpot(bosspos + owner:GetAimVector() * 80, self.TeleportPullRadius)
		end

		if spot then
			victim:SetPos(spot)
			victim:SetLocalVelocity(Vector(0, 0, 0))
		else
			-- 找不到空地时放到死神侧后方，避免直接塞进死神碰撞体或天花板
			local fallback = bosspos + owner:GetRight() * 36 + Vector(0, 0, 8)
			victim:SetPos(fallback)
			victim:SetLocalVelocity(Vector(0, 0, 0))
		end

		local victimIndex = victim:EntIndex()
		-- 传送后保险：0.3 秒后若仍卡在固体里，再找一次空位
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

	function SWEP:CountOwnedNests(owner)
		local count = 0
		local nests = ents_FindByClass("prop_thrownskeleton")
		for i = 1, #nests do
			local nest = nests[i]
			if IsValid(nest) and nest:GetOwner() == owner then
				count = count + 1
			end
		end
		return count
	end

	function SWEP:GetSummonCountNow()
		local humans = 0
		local players = player_GetAll()
		for i = 1, #players do
			if players[i]:IsValidLivingHuman() then
				humans = humans + 1
			end
		end
		if humans >= self.SummonLargeHumanCount then
			return self.SummonCountLarge
		end
		return self.SummonCount
	end
end

-- 右键：投掷强化骷髅巢穴
function SWEP:SecondaryAttack()
	local owner = self:GetOwner()
	if not IsValid(owner) then
		return
	end
	if self:IsTeleporting() then
		return
	end
	if CurTime() < self:GetNextSecondaryFire() then
		return
	end

	-- 冷却只在服务端结算，避免客户端预测与巢穴上限判定不同步
	if CLIENT then
		return
	end

	local want = self:GetSummonCountNow()
	if self:CountOwnedNests(owner) + want > self.MaxNests then
		self:SetNextSecondaryFire(CurTime() + 1)
		return
	end

	self:SetNextSecondaryFire(CurTime() + self.SummonDelay)

	owner:EmitSound("npc/zombie/zombie_voice_idle" .. math_random(14) .. ".wav", 75, 60)
	owner:EmitSound("physics/body/body_medium_impact_soft" .. math_random(1, 3) .. ".wav", 70, 80)
	owner.LastRangedAttack = CurTime()

	local shootpos = owner:GetShootPos()
	local aimvec = owner:GetAimVector()
	local right = owner:EyeAngles():Right()
	local count = self:GetSummonCountNow()

	for i = 1, count do
		local spread = (i - (count + 1) * 0.5) * 0.15
		self:ThrowSkeletonNest(owner, shootpos, aimvec + right * spread)
	end
end

function SWEP:ThrowSkeletonNest(owner, shootpos, veldir)
	if not SERVER then
		return
	end

	local ent = ents.Create("prop_thrownskeleton")
	if not IsValid(ent) then
		return
	end

	ent:SetPos(shootpos)
	ent:SetAngles(AngleRand())
	ent:SetOwner(owner)
	ent:Spawn()

	local phys = ent:GetPhysicsObject()
	if IsValid(phys) then
		phys:Wake()
		phys:SetVelocityInstantaneous(veldir:GetNormalized() * 700)
		phys:AddAngleVelocity(VectorRand() * math.Rand(200, 300))
		ent:SetPhysicsAttacker(owner)
	end
end

if not CLIENT then
	return
end

-- 传送时隐藏武器模型：第一人称直接跳过视图模型绘制（VElements 随之隐藏）
function SWEP:PreDrawViewModel(vm)
	if self:IsTeleporting() then
		return true
	end

	if self.ShowViewModel == false then
		render.SetBlend(0)
	end
end

-- 传送时隐藏武器模型：第三人称跳过世界模型与 WElements 绘制
function SWEP:DrawWorldModel()
	if self:IsTeleporting() then
		return
	end

	self.BaseClass.DrawWorldModel(self)
end

-- 移除继承的R键格挡HUD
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
	local summonLeft = math.max(self:GetNextSecondaryFire() - now, 0)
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

-- 传送进度条绘制辅助
local colBarBg = Color(0, 0, 0, 200)
local colBarEdge = Color(255, 255, 255, 60)
local colBarText = Color(255, 255, 255, 235)
local colOwnerBar = Color(120, 30, 160, 220)
local colVictimBar = Color(120, 20, 20, 220)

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

-- 死神本人与被传送玩家的进度条（双方都有）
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

-- 为被传送的玩家绘制死神方向指示（按视角偏航，而不是世界 XY）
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

	local deathScythePlayer = MySelf:GetNWEntity("DeathScytheOwner", NULL)
	if not IsValid(deathScythePlayer) then
		return
	end

	local deathPos = deathScythePlayer:EyePos()
	local myPos = MySelf:EyePos()
	local screenPos = deathPos:ToScreen()
	local cx = ScrW() * 0.5
	local cy = ScrH() * 0.5
	local scale = BetterScreenScale()

	if not screenPos.visible then
		local eyeYaw = MySelf:EyeAngles().yaw
		local toYaw = (deathPos - myPos):Angle().yaw
		local yawDiff = math_rad(math.AngleDifference(toYaw, eyeYaw))
		local arrowDistance = 110 * scale
		local arrowX = cx + math_sin(yawDiff) * arrowDistance
		local arrowY = cy - math_cos(yawDiff) * arrowDistance

		surface.DrawCircle(arrowX, arrowY, 28 * scale, 0, 0, 0)
		surface.DrawCircle(arrowX, arrowY, 28 * scale, 255, 50, 50)

		local arrowSize = 14 * scale
		local arrowAngle = -yawDiff + math.pi * 0.5
		local arrowX1 = arrowX + math_cos(arrowAngle + 2.5) * arrowSize
		local arrowY1 = arrowY + math_sin(arrowAngle + 2.5) * arrowSize
		local arrowX2 = arrowX + math_cos(arrowAngle - 2.5) * arrowSize
		local arrowY2 = arrowY + math_sin(arrowAngle - 2.5) * arrowSize

		surface.SetDrawColor(255, 50, 50, 255)
		surface.DrawLine(arrowX, arrowY, arrowX1, arrowY1)
		surface.DrawLine(arrowX, arrowY, arrowX2, arrowY2)
		surface.DrawLine(arrowX1, arrowY1, arrowX2, arrowY2)

		draw.SimpleText("☠", "DermaLarge", arrowX, arrowY, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	else
		local distance = myPos:Distance(deathPos)
		surface.DrawCircle(screenPos.x, screenPos.y, 22 * scale, 0, 0, 0)
		surface.DrawCircle(screenPos.x, screenPos.y, 22 * scale, 255, 50, 50)
		draw.SimpleText(math_Round(distance) .. "u", "ZSHUDFontSmallestNS", screenPos.x, screenPos.y + 28 * scale, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
	end
end)
