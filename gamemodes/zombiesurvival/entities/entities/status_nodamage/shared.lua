-- ============================================================================
-- status_nodamage/shared.lua - 次数无敌状态（共享）
-- 负责：声明持续时间/起始时间/剩余格挡次数 DT 字段；服务端注册伤害拦截
-- ============================================================================
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "status__base"
-- 短暂状态标记：死亡/重生时自动清除
ENT.Ephemeral = true

-- 默认可格挡伤害次数（可供外部武器/技能调用 SetCharges 覆盖）
ENT.DefaultCharges = 3

-- 状态持续时间（秒，-1 表示永久）
AccessorFuncDT(ENT, "Duration", "Float", 0)
-- 状态开始时间（CurTime 时间戳）
AccessorFuncDT(ENT, "StartTime", "Float", 4)
-- 剩余无敌格挡次数
AccessorFuncDT(ENT, "Charges", "Int", 0)

-- ==== Initialize - 初始化：服务端注册受击拦截钩子 ====
function ENT:Initialize()
	self.BaseClass.Initialize(self)

	if SERVER then
		hook.Add("EntityTakeDamage", self, self.EntityTakeDamage)
	end
end

-- ==== PlayerSet - 附加/刷新到玩家：记录开始时间并重置默认次数 ====
function ENT:PlayerSet(pPlayer, bExists)
	self:SetStartTime(CurTime())
	if SERVER then
		self:SetCharges(self.DefaultCharges)
	end
end
