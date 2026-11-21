-- ============================================================================
-- cl_init.lua - PvE 人类倒地状态（客户端）：DT 同步 adapter
-- 输入锁（视角/移动）、布娃娃跟随、本体隐藏等客户端行为全部归 downed module
-- （gamemode/sh_downed.lua 的 ZSDowned.ClientStatus* 实现）；
-- 客户端 HUD（含倒地标记）经 ZSDowned 读 interface 取数，不直接摸 DT 槽位。
-- 本文件只做生命周期回调的薄分发（adapter seam）。
-- ============================================================================
INC_CLIENT()

-- 挂接输入钩子、记录初始视角、隐藏本体（实现见 ZSDowned.ClientStatusApplied）
function ENT:Initialize()
	ZSDowned.ClientStatusApplied(self)
end

-- 输入接管：固定视角朝向，清除移动/攻击键，保留 R 键（自救）（实现见 ZSDowned.ClientCreateMove）
function ENT:CreateMove(cmd)
	ZSDowned.ClientCreateMove(self, cmd)
end

-- 布娃娃吸附到固定倒地位置（服务端同步）+ 跟随（实现见 ZSDowned.ClientStatusThink）
function ENT:Think()
	ZSDowned.ClientStatusThink(self)

	self:NextThink(CurTime())
	return true
end

-- 解除输入接管、恢复显示（实现见 ZSDowned.ClientStatusRemoved）
function ENT:OnRemove()
	ZSDowned.ClientStatusRemoved(self)
end

-- ==== Draw - 自身不可见（HUD 由 zsdowned HUD 渲染） ====
function ENT:Draw()
end
