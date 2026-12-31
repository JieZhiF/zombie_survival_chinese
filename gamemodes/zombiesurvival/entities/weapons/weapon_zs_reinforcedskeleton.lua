--[[
    强化骷髅武器

    游戏内位置：玩家成为强化骷髅后手持；左键爪击，右键尖叫，R 举盾格挡约 0.5 秒
    文件位置：
        本文件    entities/weapons/weapon_zs_reinforcedskeleton.lua
        关联      entities/weapons/weapon_zs_skelesham.lua          普通骷髅武器，本武器继承其音效与材质
                  gamemode/zombieclasses/reinforced_skeleton.lua    格挡减伤在职业 ProcessDamage
    常改：
        格挡时长    SWEP.BlockDuration    L22
        格挡冷却    SWEP.BlockCooldown    L23
    区域：
        1 属性与同步    2 格挡输入    3 第一人称姿态
]]
AddCSLuaFile()

SWEP.Base = "weapon_zs_skelesham"

SWEP.PrintName = "" .. translate.Get("weapon_zs_reinforcedskeleton")

-- 格挡持续约 0.5 秒；从按下起 2.5 秒内不能再开，避免按住连开
SWEP.BlockDuration = 0.5
SWEP.BlockCooldown = 2.5

function SWEP:SetupDataTables()
	self:NetworkVar("Bool", 1, "ReinforcedBlocking")
	self:NetworkVar("Float", 1, "BlockEnd")
	self:NetworkVar("Float", 2, "NextBlock")
end

---@return boolean
function SWEP:IsBlocking()
	return self:GetReinforcedBlocking() and CurTime() < self:GetBlockEnd()
end

function SWEP:Reload()
	local owner = self:GetOwner()
	if not IsValid(owner) then
		return
	end
	if self:IsBlocking() then
		return
	end

	local now = CurTime()
	if now < (self:GetNextBlock() or 0) then
		return
	end

	self:SetReinforcedBlocking(true)
	self:SetBlockEnd(now + self.BlockDuration)
	self:SetNextBlock(now + self.BlockCooldown)

	if IsFirstTimePredicted() then
		owner:EmitSound("physics/wood/wood_plank_impact_soft" .. math.random(1, 3) .. ".wav", 70, 90)
		if SERVER then
			owner:AnimRestartGesture(GESTURE_SLOT_ATTACK_AND_RELOAD, ACT_GMOD_GESTURE_ITEM_PLACE, true)
		end
	end
end

function SWEP:PrimaryAttack()
	if self:IsBlocking() then
		return
	end
	self.BaseClass.PrimaryAttack(self)
end

function SWEP:SecondaryAttack()
	if self:IsBlocking() then
		return
	end
	self.BaseClass.SecondaryAttack(self)
end

function SWEP:Think()
	self.BaseClass.Think(self)

	if self:GetReinforcedBlocking() and CurTime() >= self:GetBlockEnd() then
		self:SetReinforcedBlocking(false)
	end
end

function SWEP:Holster()
	self:SetReinforcedBlocking(false)
	return true
end

if not CLIENT then
	return
end

-- 格挡时把僵尸手臂抬到面前，作为第一人称举盾姿态
function SWEP:GetViewModelPosition(pos, ang)
	if not self:IsBlocking() then
		return pos, ang
	end

	local frac = math.Clamp((self:GetBlockEnd() - CurTime()) / self.BlockDuration, 0, 1)
	local raise = math.sin(frac * math.pi) * 0.35 + 0.65

	pos = pos + ang:Up() * (5.5 * raise) + ang:Forward() * (2.2 * raise) - ang:Right() * (1.4 * raise)
	ang = Angle(ang.pitch, ang.yaw, ang.roll)
	ang:RotateAroundAxis(ang:Right(), -28 * raise)
	ang:RotateAroundAxis(ang:Forward(), 18 * raise)
	ang:RotateAroundAxis(ang:Up(), -8 * raise)
	return pos, ang
end

function SWEP:DrawHUD()
	self.BaseClass.DrawHUD(self)

	local owner = self:GetOwner()
	if not (IsValid(owner) and owner == MySelf) then
		return
	end

	local scale = BetterScreenScale()
	local now = CurTime()
	local text
	if self:IsBlocking() then
		text = translate.Get("reinforced_skeleton_blocking")
	elseif now < (self:GetNextBlock() or 0) then
		text = translate.Get("reinforced_skeleton_block_cd") .. "  " .. string.format("%.1f", self:GetNextBlock() - now)
	else
		text = translate.Get("reinforced_skeleton_block_ready")
	end

	draw.SimpleText(text, "ZSHUDFontSmallerNS", ScrW() * 0.5, ScrH() - 110 * scale, Color(220, 200, 150, 230), TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
end
