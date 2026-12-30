-- ============================================================================
-- status_fastshoot/shared.lua - 急速射击状态（共享）
-- 负责：声明持续时间/起始时间 DT 访问器
-- ============================================================================
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "status__base"
-- 短暂状态标记：死亡/重生时自动清除
ENT.Ephemeral = true

AccessorFuncDT(ENT, "Duration", "Float", 0)
AccessorFuncDT(ENT, "StartTime", "Float", 4)

-- ==== Initialize - 初始化：调用基类 ====
function ENT:Initialize()
	self.BaseClass.Initialize(self)
end

-- ==== PlayerSet - 绑定到玩家时记录状态起始时间 ====
function ENT:PlayerSet()
	self:SetStartTime(CurTime())
end
