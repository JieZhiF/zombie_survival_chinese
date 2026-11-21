-- ============================================================================
-- init.lua - PvE 人类倒地状态（服务端）：DT 同步 adapter
-- 本实体只承担 DT 同步职责：虚血/次数/救援者的 DT 槽位在 shared.lua。
-- 状态迁移与逐帧策略（进入倒地、虚血衰减、真死、救援读条、武器存取）全部归
-- downed module（gamemode/sh_downed.lua + sv_downed.lua）；此处仅保留
-- status__base 生命周期回调的薄分发（adapter seam）。
-- ============================================================================
INC_SERVER()

-- 虚血流失速率 / 救援读条时长等参数归 downed module（sh_downed.lua）所有，
-- 本实体不持有任何参数默认值（旧 ENT.HealthDrain 三源不一致已消除）。

-- 状态挂接（策略实现见 ZSDowned.OnStatusApplied：无敌期/布娃娃/隐藏本体/通知脚本）
function ENT:PlayerSet(pPlayer, bExists)
	ZSDowned.OnStatusApplied(pPlayer, self, bExists)
end

-- 保留空 Think 覆盖 status__base 的 DieTime 自删逻辑（本状态无到期语义，
-- 生命周期由 downed module 的 ZSDowned.StatusThink 管理：真死/被救走/离队时移除）。
function ENT:Think()
	self:NextThink(CurTime() + 3600)
	return true
end

-- 状态摘除（策略实现见 ZSDowned.OnStatusCleared：清注册 + 解除无敌）
function ENT:OnRemove()
	ZSDowned.OnStatusCleared(self)
end
