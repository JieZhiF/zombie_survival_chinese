-- cl_init.lua (客户端)
INC_CLIENT()

ENT.NextEmit = 0

local vecChaosGravity = Vector(0, 0, 20)

-- 追踪所有活跃的 status_chaos 实体集合，避免 GetOwner() 未同步导致引用计数失步
local ActiveChaosEntities = {}

-- 变量，用于存储上一帧的视角角度，以实现平滑的鼠标反转
local previousViewAngles = nil

-- 判断本地玩家当前是否被任一有效 status_chaos 实体影响
local function HasActiveLocalChaos()
    local lp = LocalPlayer()
    if not IsValid(lp) then return false end

    for ent in pairs(ActiveChaosEntities) do
        if not IsValid(ent) then
            ActiveChaosEntities[ent] = nil
        elseif ent:GetOwner() == lp then
            return true
        end
    end

    return false
end

-- 当实体在客户端初始化时调用
function ENT:Initialize()
    self.BaseClass.Initialize(self) -- 调用基类的Initialize
    ActiveChaosEntities[self] = true
end

-- 当实体在客户端被移除时调用
function ENT:OnRemove()
    self.BaseClass.OnRemove(self)
    ActiveChaosEntities[self] = nil

    if not HasActiveLocalChaos() then
        -- 重置上一帧的角度变量，为下次激活做准备
        previousViewAngles = nil
    end
end

-- [[ 输入反转钩子 ]]
-- 这个钩子只添加一次，在文件加载时。实时校验活跃状态实体集合，避免计数卡死。
hook.Add("CreateMove", "GlobalChaos_ReverseControls", function(cmd)
    -- 如果本地玩家没有混乱效果，则清空缓存角度并直接返回
    if not HasActiveLocalChaos() then
        previousViewAngles = nil
        return
    end
    
	-- 1. 反转键盘移动 (前进/后退/左右)
	cmd:SetForwardMove(cmd:GetForwardMove() * -1)
	cmd:SetSideMove(cmd:GetSideMove() * -1)
	-- 可选：反转向上移动（跳跃/蹲下）
	-- cmd:SetUpMove(cmd:GetUpMove() * -1)

    -- 2. 反转鼠标视角 (通过存储上一帧角度的可靠方法)

    -- 如果 previousViewAngles 尚未初始化 (例如，在效果激活的第一帧)，则进行初始化
    if not previousViewAngles then
        previousViewAngles = cmd:GetViewAngles()
        return -- 跳过第一帧的反转，以避免视角跳跃
    end

    -- 获取引擎根据本帧鼠标移动计算出的新视角
    local newAngles = cmd:GetViewAngles()

    -- 计算出由鼠标移动产生的视角变化量 (delta)，归一化避免跨越 ±180° yaw 接缝时异常翻转
    local delta = newAngles - previousViewAngles
    delta.p = math.NormalizeAngle(delta.p)
    delta.y = math.NormalizeAngle(delta.y)
    delta.r = math.NormalizeAngle(delta.r)

    -- 从上一帧的视角中减去这个变化量，得到反转后的新视角
    local invertedAngle = previousViewAngles - delta
    invertedAngle.p = math.Clamp(invertedAngle.p, -89, 89)
    invertedAngle.y = math.NormalizeAngle(invertedAngle.y)
    invertedAngle.r = math.NormalizeAngle(invertedAngle.r)

    -- 将我们计算出的反转视角应用到移动指令中
    cmd:SetViewAngles(invertedAngle)

    -- **极其重要的一步**: 更新上一帧的角度为我们刚刚设置的反转角度
    -- 这样，下一帧的计算就会基于这个新的、被反转了的角度
    previousViewAngles = invertedAngle
end)


-- [[ 粒子效果绘制逻辑 ]]
function ENT:Draw()
	local owner = self:GetOwner()
	if not IsValid(owner) or not owner:Alive() or (owner == LocalPlayer() and not LocalPlayer():ShouldDrawLocalPlayer()) then return end
	local zct = owner:GetZombieClassTable()
	if zct and zct.IgnoreTargetAssist then return end
	if owner.SpawnProtection then return end

	if CurTime() < self.NextEmit then return end
	self.NextEmit = CurTime() + 0.1

	local pos = owner:WorldSpaceCenter()
	pos.z = pos.z + 24

	local emitter = ParticleEmitter(pos)
	if not emitter then return end
	emitter:SetNearClip(16, 24)

	for i = 1, 3 do
		local particle = emitter:Add("sprites/light_glow02_add", pos + VectorRand() * 8)
		if particle then
			particle:SetDieTime(math.Rand(0.6, 1.2))
			particle:SetStartAlpha(200)
			particle:SetEndAlpha(0)
			particle:SetStartSize(1)
			particle:SetEndSize(5)
			particle:SetRoll(math.Rand(0, 360))
			particle:SetRollDelta(math.Rand(-5, 5))
			particle:SetGravity(vecChaosGravity)
			particle:SetAirResistance(150)
			particle:SetColor(150, 0, 255)
		end
	end

	emitter:Finish()
end
