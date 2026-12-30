-- ============================================================================
-- status_electrified/init.lua - 感电状态（服务器）
-- 负责：携带感电的僵尸被击中时，若周围存在其他同样处于感电状态的僵尸，
--       则对被击中目标造成 15 点电击伤害，并额外连锁最多 2 名感电僵尸，
--       每次连锁伤害衰减 20%（15 -> 12 -> 9.6）
-- ============================================================================
INC_SERVER()

ENT.BaseDamage = 15
ENT.MaxExtraTargets = 2
ENT.DamageDecay = 0.8
ENT.ChainRadius = 70
ENT.ChainCooldown = 0.15
ENT.NextChain = 0

-- 递归保护锁，防止连锁伤害再次触发感电钩子造成死循环
local inChainDamage = false

-- ==== SetDie - 设置结束时间：0 立即结束，-1 永久，正数设定剩余时长 ====
function ENT:SetDie(fTime)
	if fTime == 0 or not fTime then
		self.DieTime = 0
		self:SetDuration(0)
	elseif fTime == -1 then
		self.DieTime = 999999999
		self:SetDuration(-1)
	else
		self.DieTime = CurTime() + fTime
		self:SetDuration(fTime)
	end
end

-- ==== SpawnArcEffect - 复用电击器电弧特效表现感电连锁 ====
local function SpawnArcEffect(fromPos, toPos)
	local ed = EffectData()
	ed:SetStart(fromPos)
	ed:SetOrigin(toPos)
	util.Effect("tracer_zapper", ed, true, true)
end

-- ==== ExecuteChain - 在递归保护内执行连锁伤害与电弧表现 ====
local function ExecuteChain(self, owner, candidates, attacker, inflictor)
	local dmg = self.BaseDamage
	local prevPos = owner:WorldSpaceCenter()

	-- 对被击中的感电目标造成 15 点基础感电伤害
	owner:TakeSpecialDamage(dmg, DMG_SHOCK, attacker, inflictor, prevPos)
	owner:EmitSound("ambient/energy/zap1.wav", 65, math.random(135, 155), 0.55, CHAN_AUTO)

	-- 额外连锁最多 2 名周围的感电僵尸，每次伤害减少 20%
	local chainCount = math.min(#candidates, self.MaxExtraTargets)
	for i = 1, chainCount do
		local target = candidates[i].ent
		if IsValid(target) and target:IsValidLivingZombie() then
			dmg = dmg * self.DamageDecay
			local nextPos = target:WorldSpaceCenter()
			SpawnArcEffect(prevPos, nextPos)
			target:TakeSpecialDamage(dmg, DMG_SHOCK, attacker, inflictor, nextPos)
			prevPos = nextPos
		end
	end
end

-- ==== EntityTakeDamage - 感电触发判定：周围须有其他感电僵尸才连锁 ====
function ENT:EntityTakeDamage(ent, dmginfo)
	if inChainDamage then return end

	local owner = self:GetOwner()
	if ent ~= owner or not IsValid(owner) or not owner:IsValidLivingZombie() then return end
	if dmginfo:GetDamage() <= 0 then return end

	local now = CurTime()
	if now < (self.NextChain or 0) then return end

	local origin = owner:WorldSpaceCenter()
	local nearby = ents.FindInSphere(origin, self.ChainRadius)
	local candidates = nil

	for i = 1, #nearby do
		local other = nearby[i]
		if other ~= owner and IsValid(other) and other:IsPlayer() and other:IsValidLivingZombie() and other:GetStatus("electrified") then
			if not candidates then
				candidates = {}
			end
			candidates[#candidates + 1] = {
				ent = other,
				dist = origin:DistToSqr(other:WorldSpaceCenter()),
			}
		end
	end

	-- 周围没有其他感电僵尸时不触发额外伤害
	if not candidates then return end

	table.sort(candidates, function(a, b)
		return a.dist < b.dist
	end)

	self.NextChain = now + self.ChainCooldown

	local attacker = dmginfo:GetAttacker()
	if not IsValid(attacker) then attacker = owner end
	local inflictor = dmginfo:GetInflictor()
	if not IsValid(inflictor) then inflictor = self end

	inChainDamage = true
	local ok, err = pcall(ExecuteChain, self, owner, candidates, attacker, inflictor)
	inChainDamage = false

	if not ok and ErrorNoHalt then
		ErrorNoHalt("[status_electrified] chain error: " .. tostring(err) .. "\n")
	end
end
