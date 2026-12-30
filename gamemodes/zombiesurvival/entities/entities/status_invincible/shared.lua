-- ============================================================================
-- status_invincible/shared.lua - 无敌状态（共享）
-- 负责：声明持续时间/起始时间 DT 访问器；服务端注册 EntityTakeDamage 监听
--       将拥有者受到的所有伤害归零并播放闪避音效
-- ============================================================================
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "status__base"
-- 短暂状态标记：死亡/重生时自动清除
ENT.Ephemeral = true

-- 状态持续时间（秒，-1 表示永久）
AccessorFuncDT(ENT, "Duration", "Float", 0)
-- 状态开始时间（CurTime 时间戳）
AccessorFuncDT(ENT, "StartTime", "Float", 4)

-- ==== Initialize - 初始化：服务端注册受击拦截钩子 ====
function ENT:Initialize()
	self.BaseClass.Initialize(self)

	if SERVER then
		hook.Add("EntityTakeDamage", self, self.EntityTakeDamage)
	end
end

-- ==== PlayerSet - 附加到玩家：记录状态开始时间 ====
function ENT:PlayerSet()
	self:SetStartTime(CurTime())
end
