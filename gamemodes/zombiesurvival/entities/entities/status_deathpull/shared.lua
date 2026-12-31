--[[
    死神牵引状态

    游戏内位置：被死神 R 键锁定后出现；前 2 秒减速，随后无法移动，但可以攻击和转向
    文件位置：
        本文件    entities/entities/status_deathpull/shared.lua
        关联      status_deathpull/init.lua     服务端到期
                  status_deathpull/cl_init.lua  被吸者屏幕传送特效
                  entities/weapons/weapon_zs_deathscythe.lua  施加与移除本状态
    常改：
        减速时长    ENT.SlowTime    L18
    区域：
        1 定义    2 移动限制
]]

ENT.Type = "anim"
ENT.Base = "status__base"
ENT.Ephemeral = true

-- 前 2 秒减速，之后定身；全程不调用 Freeze，避免旧 bug 把攻击一起禁掉
ENT.SlowTime = 2

local CurTime = CurTime

AccessorFuncDT(ENT, "Duration", "Float", 0)
AccessorFuncDT(ENT, "StartTime", "Float", 4)

function ENT:Initialize()
	self.BaseClass.Initialize(self)
	hook.Add("Move", self, self.Move)
end

function ENT:PlayerSet()
	self:SetStartTime(CurTime())
end

---@param pl Player
---@param move CMoveData
function ENT:Move(pl, move)
	if pl ~= self:GetOwner() then
		return
	end

	local elapsed = CurTime() - self:GetStartTime()
	if elapsed < self.SlowTime then
		local sloweffect = 1 - 0.4 * (pl.SlowEffTakenMul or 1)
		move:SetMaxSpeed(move:GetMaxSpeed() * sloweffect)
		move:SetMaxClientSpeed(move:GetMaxClientSpeed() * sloweffect)
		return
	end

	-- 定身只清移动，不锁视角、不拦截攻击键
	move:SetForwardSpeed(0)
	move:SetSideSpeed(0)
	move:SetUpSpeed(0)
	move:SetMaxSpeed(0)
	move:SetMaxClientSpeed(0)
end
