-- ============================================================================
-- swep_construction_kit/server.lua - SCK 武器构造工具包（服务器端）
-- 负责：拾取限制、部署/收起/丢弃处理、全部设计模式控制台命令
-- ============================================================================
-- ==== CanPickup - 拾取限制：SCK 武器需按 R 或未被丢弃时才可捡起 ====
local function CanPickup( pl, wep )
	if (wep:GetClass() == "swep_construction_kit") then
		return pl:KeyDown(IN_RELOAD) or not wep.Dropped
	end

end
hook.Add("PlayerCanPickupWeapon","SCKPickup",CanPickup)


-- ==== Deploy - 部署时记录持有者 ====
function SWEP:Deploy()
	self.LastOwner = self:GetOwner()
end

-- ==== Holster - 收起时退出第三人称 ====
function SWEP:Holster()
	self:SetThirdPerson( false )
	return true
end

-- ==== OnDrop - 丢弃时退出第三人称并通知客户端 ====
function SWEP:OnDrop()
	self:SetThirdPerson( false )
	if (IsValid(self.LastOwner)) then
		self.LastOwner:SendLua("Entity("..self:EntIndex().."):OnDropWeapon()")
	end
	self.LastOwner = nil
end

-- ==== ForceDesignMode - 将武器强制挂接到目标实体（设计模式） ====
function SWEP:ForceDesignMode( ent )
	if ent and ent:IsValid() then
		self:SetPos( ent:LocalToWorld( ent:OBBCenter() ) )
		self:SetParent( ent )
		self:SetOwner( ent )
	end
end

-- 统一权限与路径守卫：swep_construction_kit 仅限管理员/开发工具使用
local function GetAdminSCKSWEP( pl )
	if not IsValid(pl) or not pl:IsAdmin() then return NULL end
	return GetSCKSWEP( pl )
end

local function IsSafeModelPath( path )
	return isstring(path) and #path > 0 and #path <= 260 and not path:find("%.%.") and string.StartWith(path, "models/")
end

-- 数值有限性校验（防 nil / NaN / ±Inf）
local function IsFiniteNumber(n)
	return isnumber(n) and n == n and n ~= math.huge and n ~= -math.huge
end

-- ==== Cmd_SetHoldType - 控制台命令：设置持枪姿势 ====
local function Cmd_SetHoldType( pl, cmd, args )

	local holdtype = args[1]
	local wep = GetAdminSCKSWEP( pl )
	if (IsValid(wep) and holdtype and table.HasValue( wep:GetHoldTypes(), holdtype )) then
		wep:SetWeaponHoldType( holdtype )
		wep.HoldType = holdtype
	end

end
concommand.Add("swepck_setholdtype", Cmd_SetHoldType)

-- ==== Cmd_ToggleThirdPerson - 控制台命令：切换第三人称 ====
local function Cmd_ToggleThirdPerson( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (IsValid(wep)) then
		wep:ToggleThirdPerson()
	end

end
concommand.Add("swepck_togglethirdperson", Cmd_ToggleThirdPerson)

-- ==== Cmd_PlayAnimation - 控制台命令：播放指定序列动画 ====
local function Cmd_PlayAnimation( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (IsValid(wep)) then
		local anim = tonumber(args[1] or 0)
		local playback = tonumber(args[2] or 1)
		if not IsFiniteNumber(anim) or not IsFiniteNumber(playback) then return end
		anim = math.floor(anim)
		playback = math.Clamp(playback, -10, 10)
		--wep:ResetSequenceInfo()

		local vm = pl:GetViewModel()
		if not IsValid(vm) then return end

		vm:ResetSequenceInfo()
		vm:SetCycle(0)
		vm:SendViewModelMatchingSequence( anim )
		vm:SetPlaybackRate(playback)
	end

end
concommand.Add("swepck_playanimation", Cmd_PlayAnimation)

-- ==== Cmd_HidePlayer - 控制台命令：隐藏/显示玩家模型 ====
local function Cmd_HidePlayer( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (IsValid(wep)) then
		local hide = tobool(args[1] or 0)

		pl:SetRenderMode( RENDERMODE_TRANSALPHA )
		pl:SetColor( hide and Color( 0, 0, 0, 0 ) or color_white )

	end

end
concommand.Add("swepck_hideplayer", Cmd_HidePlayer)

-- ==== Cmd_ToggleSights - 控制台命令：切换机瞄 ====
local function Cmd_ToggleSights( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (IsValid(wep)) then
		wep:ToggleIronSights()
	end

end
concommand.Add("swepck_toggleironsights", Cmd_ToggleSights)

-- ==== Cmd_ViewModelFOV - 控制台命令：设置第一人称视野 ====
local function Cmd_ViewModelFOV( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (IsValid(wep)) then
		local fov = tonumber(args[1] or wep.ViewModelFOV)
		if not IsFiniteNumber(fov) then return end
		wep.ViewModelFOV = math.Clamp(fov, 1, 179)
	end

end
concommand.Add("swepck_viewmodelfov", Cmd_ViewModelFOV)

-- ==== Cmd_ViewModel - 控制台命令：更换第一人称模型 ====
local function Cmd_ViewModel( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (not IsValid(wep)) then return end
	local newmod = args[1] or wep.ViewModel
	newmod = newmod..".mdl"
	if not IsSafeModelPath(newmod) or not file.Exists(newmod, "GAME") then return end

	--util.PrecacheModel(newmod)
	local vm = pl:GetViewModel()
	if not IsValid(vm) then return end
	local quotedMod = string.format("%q", newmod)
	wep.ViewModel = newmod
	vm:SetWeaponModel(Model(newmod), wep)
	pl:SendLua("local w = LocalPlayer():GetActiveWeapon() if IsValid(w) then w.ViewModel = " .. quotedMod .. " end")
	--pl:SendLua([[LocalPlayer():GetViewModel():SetModel("]]..newmod..[[")]])
	pl:SendLua("local vm = LocalPlayer():GetViewModel() if IsValid(vm) then vm:SetWeaponModel(Model(" .. quotedMod .. "), Entity(" .. wep:EntIndex() .. ")) end")

	local quickswitch = nil
	for k, v in pairs( pl:GetWeapons() ) do
		if (v:GetClass() ~= wep:GetClass()) then
			quickswitch = v:GetClass()
			break
		end
	end

	if (quickswitch) then
		pl:SelectWeapon( quickswitch )
		pl:SelectWeapon( wep:GetClass() )
	else
		pl:ChatPrint("Switch weapons to make the new viewmodel show up")
	end

	--print("Changed viewmodel to \""..wep.ViewModel.."\"")

end
concommand.Add("swepck_viewmodel", Cmd_ViewModel)

-- ==== Cmd_WorldModel - 控制台命令：更换第三人称模型 ====
local function Cmd_WorldModel( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (not IsValid(wep)) then return end
	local newmod = args[1] or wep.CurWorldModel
	newmod = newmod..".mdl"
	if not IsSafeModelPath(newmod) or not file.Exists(newmod, "GAME") then return end

	util.PrecacheModel(newmod)
	local quotedMod = string.format("%q", newmod)
	wep.CurWorldModel = newmod
	wep:SetModel(newmod)
	pl:SendLua("local w = LocalPlayer():GetActiveWeapon() if IsValid(w) then w.CurWorldModel = " .. quotedMod .. " w:CreateWeaponWorldModel() end")
	--print("Changed worldmodel to \""..wep.CurWorldModel.."\"")

end
concommand.Add("swepck_worldmodel", Cmd_WorldModel)

-- ==== Cmd_PlayerModel - 控制台命令：更换玩家模型 ====
local function Cmd_PlayerModel( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (not IsValid(wep)) then return end
	local newmod = args[1] or pl:GetModel()
	newmod = newmod..".mdl"
	if not IsSafeModelPath(newmod) or not file.Exists(newmod, "GAME") then return end

	util.PrecacheModel(newmod)

	pl:SetModel( newmod )

end
concommand.Add("swepck_playermodel", Cmd_PlayerModel)

-- ==== Cmd_PlayerModelScale - 控制台命令：缩放玩家模型 ====
local function Cmd_PlayerModelScale( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (not IsValid(wep)) then return end
	local sc = tonumber(args[1] or 1)
	if not IsFiniteNumber(sc) then return end
	sc = math.Clamp(sc, 0.1, 5)

	pl:SetModelScale( sc, 0.0001 )

end
concommand.Add("swepck_playermodelscale", Cmd_PlayerModelScale)

-- ==== Cmd_DropWep - 控制台命令：丢弃武器 ====
local function Cmd_DropWep( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	if (IsValid(wep)) then
		wep.Dropped = true
		pl:DropWeapon(wep)
	end

end
concommand.Add("swepck_dropwep", Cmd_DropWep)

-- ==== Cmd_GiveToEnt - 控制台命令：将武器交给准星实体（设计模式） ====
local function Cmd_GiveToEnt( pl, cmd, args )

	local wep = GetAdminSCKSWEP( pl )
	local ent = pl:GetEyeTrace().Entity
	if IsValid(wep) and IsValid( ent ) then
		wep.Dropped = true
		pl:DropWeapon(wep)

		wep:ForceDesignMode( ent )
	end

end
concommand.Add("swepck_givetoent", Cmd_GiveToEnt)