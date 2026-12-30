-- ============================================================================
-- weapon_zs_buffgun.lua - 管理员Buff枪
-- 负责：管理员专属状态效果枪械：
--       右键 打开 buff 选择面板（状态 + 时长）
--       左键 发射子弹（不分敌我），命中玩家给予所选 buff
--       R 键 对自己施加所选 buff
-- ============================================================================
AddCSLuaFile()

-- 继承基础枪械母本
SWEP.Base = "weapon_zs_base"

-- 武器显示名称与描述（本地化）
SWEP.PrintName = ""..translate.Get("weapon_zs_buffgun")
SWEP.Description = ""..translate.Get("weapon_zs_buffgun_description")

-- 管理工具枪：不参与品质/改装系统
SWEP.AllowQualityWeapons = false

if CLIENT then
	-- 武器槽位：手枪槽
	SWEP.Slot = GAMEMODE:GetWeaponSlot("WeaponSelectSlotPistols")
	SWEP.SlotPos = 9
	SWEP.SlotGroup = WEPSELECT_PISTOL
	SWEP.WeaponType = "pistol"

	-- HUD 3D 展示参数
	SWEP.HUD3DBone = "v_weapon.Glock_Slide"
	SWEP.HUD3DPos = Vector(5, 0.25, -0.8)
	SWEP.HUD3DAng = Angle(90, 0, 0)
end

-- 手持姿势与模型（使用 Glock18 外观）
SWEP.HoldType = "pistol"
SWEP.ViewModel = "models/weapons/cstrike/c_pist_glock18.mdl"
SWEP.WorldModel = "models/weapons/w_pist_glock18.mdl"
SWEP.UseHands = true
SWEP.ViewModelFlip = false
-- 射击参数：0 伤害，纯 buff 弹
SWEP.Primary.Sound = Sound("Weapon_Glock.Single")
SWEP.Primary.Damage = 0
SWEP.Primary.NumShots = 1
SWEP.Primary.Delay = 0.3
SWEP.Primary.ClipSize = 1
SWEP.Primary.Automatic = false
SWEP.Primary.Ammo = ""

-- 命中扩散与曳光效果
SWEP.ConeMin = 0.4
SWEP.ConeMax = 0.4
SWEP.TracerName = "tooltracer"

-- 参数类型定义：不同 buff 使用各自对应的数值语义（均在 int8 范围 -128..127 内）
SWEP.BuffParamTypes = {
	duration = {
		titleKey = "buffgun_duration_title",
		unitKey = "buffgun_duration_sec",
		values = { 5, 10, 20, 30, 60, -1 },
	},
	duration_timed = {
		titleKey = "buffgun_duration_title",
		unitKey = "buffgun_duration_sec",
		values = { 3, 5, 10, 20, 30, 60 },
	},
	damage = {
		titleKey = "buffgun_param_damage_title",
		unitKey = "buffgun_unit_damage",
		values = { 5, 10, 20, 30, 50, 100 },
	},
	charges = {
		titleKey = "buffgun_param_charges_title",
		unitKey = "buffgun_unit_charges",
		values = { 1, 2, 3, 5, 10, 20 },
	},
	heal = {
		titleKey = "buffgun_param_heal_title",
		unitKey = "buffgun_unit_heal",
		values = { 15, 30, 45, 60, 75 },
	},
}

-- 可选状态列表（status_ 实体名 -> 菜单显示名 + 参数类型 + 分类），数组保证菜单顺序
SWEP.BuffList = {
	-- 负面 / 控制（debuff）
	{ status = "freeze", label = translate.Get("Status_Frozen"), paramType = "duration", category = "debuff" },
	{ status = "frost", label = translate.Get("Status_Frost"), paramType = "duration", category = "debuff" },
	{ status = "slow", label = translate.Get("Status_Slow"), paramType = "duration", category = "debuff" },
	{ status = "burn", label = translate.Get("Status_Burning"), paramType = "duration_timed", category = "debuff" },
	{ status = "poison", label = translate.Get("Status_Poison"), paramType = "damage", category = "debuff" },
	{ status = "bleed", label = translate.Get("Status_Bleed"), paramType = "damage", category = "debuff" },
	{ status = "stun", label = translate.Get("Status_Stun"), paramType = "duration", category = "debuff" },
	{ status = "knockdown", label = translate.Get("Status_KnockDown"), paramType = "duration", category = "debuff" },
	{ status = "sickness", label = translate.Get("Status_Sickness"), paramType = "duration", category = "debuff" },
	{ status = "enfeeble", label = translate.Get("Status_Enfeeble"), paramType = "duration", category = "debuff" },
	{ status = "frightened", label = translate.Get("Status_Tremor"), paramType = "duration", category = "debuff" },
	{ status = "dimvision", label = translate.Get("Status_DimVision"), paramType = "duration", category = "debuff" },
	{ status = "chaos", label = translate.Get("Status_Chaos"), paramType = "duration", category = "debuff" },
	{ status = "electrified", label = translate.Get("Status_Electrified"), paramType = "duration", category = "debuff" },
	-- 正面增益（buff）
	{ status = "reaper", label = translate.Get("Status_Reaper"), paramType = "duration", category = "buff" },
	{ status = "strengthdartboost", label = translate.Get("Status_Strength"), paramType = "duration", category = "buff" },
	{ status = "adrenalineamp", label = translate.Get("Status_Adrenaline"), paramType = "duration", category = "buff" },
	{ status = "healdartboost", label = translate.Get("Status_Speed"), paramType = "duration", category = "buff" },
	{ status = "medrifledefboost", label = translate.Get("Status_Defence"), paramType = "duration", category = "buff" },
	{ status = "invincible", label = translate.Get("Status_Invincible"), paramType = "duration", category = "buff" },
	{ status = "nodamage", label = translate.Get("Status_NoDamage"), paramType = "charges", category = "buff" },
	{ status = "fastreload", label = translate.Get("Status_FastReload"), paramType = "duration", category = "buff" },
	{ status = "fastshoot", label = translate.Get("Status_FastShoot"), paramType = "duration", category = "buff" },
	{ status = "zombie_regen", label = translate.Get("Status_ZombieRegen"), paramType = "heal", category = "buff" },
}

-- 默认时长表（兼容旧引用）
SWEP.BuffDurations = SWEP.BuffParamTypes.duration.values

-- 状态名 -> 显示名 / 完整配置 查找表（服务端校验 + 命中消息 + UI 用）
SWEP.BuffLookup = {}
SWEP.BuffEntries = {}
for _, entry in ipairs(SWEP.BuffList) do
	SWEP.BuffLookup[entry.status] = entry.label
	SWEP.BuffEntries[entry.status] = entry
end

-- 获取指定状态对应的参数配置
local function GetBuffParamSpec(wep, status)
	local entry = wep and wep.BuffEntries and wep.BuffEntries[status]
	local ptype = entry and entry.paramType or "duration"
	return wep.BuffParamTypes[ptype] or wep.BuffParamTypes.duration
end

-- 格式化参数值文本（时长/伤害/次数/生命值/永久）
local function FormatBuffParam(wep, status, value)
	if value == -1 then
		return translate.Get("buffgun_perm")
	end
	local spec = GetBuffParamSpec(wep, status)
	return string.format(translate.Get(spec.unitKey), value)
end

-- ==== 服务端工具函数 ====
-- 判断玩家当前是否已拥有该状态（burn 走实体火焰系统，其余走状态实体）
local function HasBuffStatus(pl, status)
	if status == "burn" then
		return pl:GetNWFloat("FireDieTime", 0) > CurTime()
	end

	local cur = pl:GetStatus(status)
	return cur ~= nil and cur:IsValid()
end

-- 未选择 buff 提示节流：按住 R 或连点左键最多每秒提示一次，避免刷屏
local function NotifyNoSelection(wep, pl)
	local now = CurTime()
	if now < (wep.NextNoSelectionMsg or 0) then return end
	wep.NextNoSelectionMsg = now + 1
	pl:PrintMessage(HUD_PRINTTALK, translate.Get("buffgun_no_selection"))
end

-- 清除目标身上由 Buff 枪管理的所有状态（避免误删持物/倒地/幽灵等内部状态）
local function ClearBuffs(wep, target)
	if not IsValid(target) then return 0 end

	local cleared = 0
	if target:GetNWFloat("FireDieTime", 0) > CurTime() or target:IsOnFire() then
		target:Extinguish()
		target:SetNWFloat("FireDieTime", 0)
		cleared = cleared + 1
	end

	for _, entry in ipairs(wep.BuffList) do
		if entry.status ~= "burn" and target:RemoveStatus(entry.status, true, true) then
			cleared = cleared + 1
		end
	end

	return cleared
end

-- 施加 buff：按各自参数语义处理（燃烧/毒伤/流血/次数无敌/僵尸回血/常规计时）
local function ApplyBuff(target, status, value, attacker)
	if status == "burn" then
		if value <= 0 then return end
		target:Ignite(value)
	elseif status == "poison" then
		-- poison/bleed 负数语义为移除伤害，禁止传入非正数
		if value <= 0 then return end
		target:AddPoisonDamage(value, attacker)
	elseif status == "bleed" then
		if value <= 0 then return end
		target:AddBleedDamage(value, attacker)
	elseif status == "nodamage" then
		if value <= 0 then return end
		local st = target:GiveStatus("nodamage", -1)
		if IsValid(st) then
			st:SetCharges(value)
		end
	elseif status == "zombie_regen" then
		if value <= 0 then return end
		local st = target:GiveStatus("zombie_regen")
		if IsValid(st) then
			st:SetHealLeft(value)
		end
	else
		target:GiveStatus(status, value)
	end
end

-- ==== 服务端：接收客户端的选择请求 ====
if SERVER then
	net.Receive(NET_MSG.BUFFGUN_SELECT, function(len, pl)
		local wep = net.ReadEntity()
		local status = net.ReadString()
		local param = net.ReadInt(8)

		if not IsValid(wep) or wep:GetClass() ~= "weapon_zs_buffgun" or wep:GetOwner() ~= pl then return end
		if not gamemode.Call("PlayerIsAdmin", pl) then return end

		-- 立即清除自身全部 Buff（不覆盖当前已选模式）
		if status == "clear_self" then
			if param ~= 0 then return end
			local now = CurTime()
			if now < (wep.NextClearSelf or 0) then return end
			wep.NextClearSelf = now + 0.5
			local count = ClearBuffs(wep, pl)
			pl:PrintMessage(HUD_PRINTTALK, translate.Format("buffgun_cleared_self", count))
			return
		end

		-- 切换为清除模式（左键清除命中目标，R 键清除自身）
		if status == "clear" then
			if param ~= 0 then return end
			wep.BuffStatus = "clear"
			wep.BuffDuration = 0
			wep:SetDTString(1, "clear")
			wep:SetDTFloat(1, 0)
			return
		end

		if not wep.BuffLookup[status] then return end
		if (status == "poison" or status == "bleed" or status == "burn" or status == "nodamage" or status == "zombie_regen") and param <= 0 then return end

		local spec = GetBuffParamSpec(wep, status)
		local valid
		for _, allowed in ipairs(spec.values) do
			if allowed == param then
				valid = true
				break
			end
		end
		if not valid then return end

		-- 保存选择（服务端权威），并同步到客户端用于面板勾选显示
		wep.BuffStatus = status
		wep.BuffDuration = param
		wep:SetDTString(1, status)
		wep:SetDTFloat(1, param)
	end)
end

-- ==== PrimaryAttack - 左键射击（不分敌我） ====
function SWEP:PrimaryAttack()
	local owner = self:GetOwner()

	if SERVER then
		if not gamemode.Call("PlayerIsAdmin", owner) then return end
		if not self.BuffStatus then
			NotifyNoSelection(self, owner)
			return
		end
	end

	if self:GetNextPrimaryFire() > CurTime() then return end
	self:SetNextPrimaryFire(CurTime() + self.Primary.Delay)

	self:ShootBullets(self.Primary.Damage, self.Primary.NumShots, self.ConeMin)
end

-- ==== BulletCallback - 子弹命中回调：对命中的玩家施加所选 buff ====
SWEP.BulletCallback = function(attacker, tr, dmginfo)
	if not SERVER then return end

	local target = tr.Entity
	if not IsValid(target) or not target:IsPlayer() or not target:Alive() then return end

	local wep = attacker:GetActiveWeapon()
	if not IsValid(wep) or not wep.BuffLookup or not wep.BuffStatus then return end
	if not gamemode.Call("PlayerIsAdmin", attacker) then return end

	-- 清除模式：移除目标身上全部受管状态
	if wep.BuffStatus == "clear" then
		local count = ClearBuffs(wep, target)
		if CurTime() >= (wep.NextHitMsg or 0) then
			wep.NextHitMsg = CurTime() + 1
			attacker:PrintMessage(HUD_PRINTTALK, translate.Format("buffgun_cleared_target", target:Name(), count))
		end
		return
	end

	ApplyBuff(target, wep.BuffStatus, wep.BuffDuration, attacker)

	-- 命中提示节流：最多每秒一条，避免按住左键刷屏
	if CurTime() >= (wep.NextHitMsg or 0) then
		wep.NextHitMsg = CurTime() + 1
		local paramText = FormatBuffParam(wep, wep.BuffStatus, wep.BuffDuration)
		attacker:PrintMessage(HUD_PRINTTALK, translate.Format("buffgun_hit", wep.BuffLookup[wep.BuffStatus] or wep.BuffStatus, target:Name(), paramText))
	end
end

-- ==== Reload - R 键对自己施加所选 buff（或清除模式下清除自身） ====
function SWEP:Reload()
	if not SERVER then return end

	local owner = self:GetOwner()
	if not gamemode.Call("PlayerIsAdmin", owner) then return end
	if not self.BuffStatus then
		NotifyNoSelection(self, owner)
		return
	end

	if self.BuffStatus == "clear" then
		if CurTime() < (self.NextSelfBuff or 0) then return end
		self.NextSelfBuff = CurTime() + 1
		local count = ClearBuffs(self, owner)
		owner:PrintMessage(HUD_PRINTTALK, translate.Format("buffgun_cleared_self", count))
		return
	end

	-- 已拥有该状态时不重复施加，避免按住 R 键反复弹提示
	if HasBuffStatus(owner, self.BuffStatus) then return end
	if CurTime() < (self.NextSelfBuff or 0) then return end
	self.NextSelfBuff = CurTime() + 1

	ApplyBuff(owner, self.BuffStatus, self.BuffDuration, owner)
	owner:PrintMessage(HUD_PRINTTALK, translate.Get("buffgun_self_applied"))
end

-- ==== SecondaryAttack - 右键打开 buff 选择面板（服务端空实现，避免触发机瞄） ====
function SWEP:SecondaryAttack()
	if not CLIENT then return end

	self:OpenBuffMenu()
end

-- ============================================================================
-- 客户端 buff 选择面板（ZSBuffGunMenu）
-- ============================================================================
-- 区域地图（VGUI 四字段）
-- [区域] 主窗口
-- [位置] SecondaryAttack() / PANEL:Init()
-- [作用] 创建屏幕居中的圆角窗口，持有武器引用并管理关闭
-- [常改] 窗口尺寸、背景、边框、标题
--
-- [区域] 状态列表
-- [位置] PANEL:Init() / PANEL:SelectStatus()
-- [作用] 展示全部可选状态，点击选中并高亮当前项
-- [常改] 行高、颜色、字号、滚动列表宽高
--
-- [区域] 时长按钮
-- [位置] PANEL:Init() / PANEL:ApplyDuration()
-- [作用] 为选中状态选择时长（含永久），点击后发送给服务端
-- [常改] 按钮尺寸、时长列表、点击后是否关闭
--
-- [区域] 当前选择
-- [位置] PANEL:RefreshHighlight()
-- [作用] 底部显示已选状态与时长，随选择实时更新
-- [常改] 文案格式、字体、位置
-- ============================================================================
if CLIENT then
	local BuffMenuPanel

	-- 预分配配色表，避免每帧 Paint 创建 Color 对象
	local colBg = Color(13, 17, 27, 244)
	local colHeaderBg = Color(19, 25, 40, 250)
	local colBorder = Color(54, 165, 255, 130)
	local colDivider = Color(255, 255, 255, 20)
	local colCardBg = Color(22, 28, 42, 225)
	local colCardBorder = Color(255, 255, 255, 18)
	local colBtnIdle = Color(32, 39, 56, 235)
	local colBtnHover = Color(48, 62, 92, 245)
	local colBtnSel = Color(24, 118, 208, 245)
	local colBtnSelBorder = Color(110, 200, 255, 230)
	local colParamSel = Color(26, 152, 102, 245)
	local colParamSelBorder = Color(110, 240, 180, 220)
	local colClearIdle = Color(78, 32, 38, 235)
	local colClearHover = Color(118, 44, 52, 245)
	local colClearSel = Color(175, 52, 62, 245)
	local colClearBorder = Color(240, 100, 110, 160)
	local colClearSelfIdle = Color(46, 30, 36, 235)
	local colClearSelfHover = Color(92, 40, 48, 245)
	local colTextMain = Color(240, 244, 250)
	local colTextSub = Color(148, 163, 184)
	local colTagBg = Color(14, 18, 28, 200)
	local colCatDebuff = Color(235, 98, 92)
	local colCatBuff = Color(68, 206, 156)
	local colCatClear = Color(245, 110, 105)
	local colCatNone = Color(120, 130, 148)
	local colFooterBg = Color(18, 23, 36, 245)
	local colScrollGrip = Color(66, 116, 178, 190)
	local colScrollTrack = Color(20, 26, 40, 160)

	local paramTagKeys = {
		duration = "buffgun_tag_sec",
		duration_timed = "buffgun_tag_sec",
		damage = "buffgun_tag_dmg",
		charges = "buffgun_tag_hits",
		heal = "buffgun_tag_hp",
	}

	local PANEL = {}

	-- ==== Init - 构建扩大后的现代化 Buff 枪面板 ====
	function PANEL:Init()
		self:SetTitle("")
		if IsValid(self.lblTitle) then
			self.lblTitle:SetVisible(false)
		end

		local fw = math.min(820, ScrW() - 40)
		local fh = math.min(640, ScrH() - 40)
		self:SetSize(fw, fh)
		self:SetPos((ScrW() - fw) / 2, (ScrH() - fh) / 2)

		if IsValid(self.btnClose) then
			self.btnClose:SetPos(fw - 38, 14)
			self.btnClose:SetSize(24, 24)
		end

		local contentTop = 72
		local footerH = 48
		local contentH = fh - contentTop - footerH - 18
		local rightW = 264
		local leftW = fw - rightW - 48

		-- 左侧：双列状态网格（可滚动）
		self.LeftWrap = vgui.Create("DPanel", self)
		self.LeftWrap:SetPos(16, contentTop)
		self.LeftWrap:SetSize(leftW, contentH)
		self.LeftWrap.Paint = function(me, w, h)
			draw.RoundedBox(8, 0, 0, w, h, colCardBg)
			surface.SetDrawColor(colCardBorder)
			surface.DrawOutlinedRect(0, 0, w, h)
			draw.SimpleText(translate.Get("buffgun_list_title"), "zs_wortharsenal", 14, 18, colTextMain, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

			-- 右上角简明分类图例
			draw.RoundedBox(3, w - 150, 13, 10, 10, colCatDebuff)
			draw.SimpleText(translate.Get("buffgun_cat_debuff"), "DefaultSmall", w - 134, 18, colTextSub, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			draw.RoundedBox(3, w - 76, 13, 10, 10, colCatBuff)
			draw.SimpleText(translate.Get("buffgun_cat_buff"), "DefaultSmall", w - 60, 18, colTextSub, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

			surface.SetDrawColor(colDivider)
			surface.DrawRect(12, 34, w - 24, 1)
		end

		self.StatusList = vgui.Create("DScrollPanel", self.LeftWrap)
		self.StatusList:SetPos(10, 42)
		self.StatusList:SetSize(leftW - 20, contentH - 52)

		local sbar = self.StatusList:GetVBar()
		if IsValid(sbar) then
			sbar:SetWide(6)
			sbar.Paint = function(me, w, h)
				draw.RoundedBox(3, 0, 0, w, h, colScrollTrack)
			end
			sbar.btnGrip.Paint = function(me, w, h)
				draw.RoundedBox(3, 0, 0, w, h, colScrollGrip)
			end
			sbar.btnUp.Paint = function() end
			sbar.btnDown.Paint = function() end
		end

		-- 右上：动态参数选择卡片
		local rightX = 16 + leftW + 16
		local clearCardH = 148
		local paramCardH = contentH - clearCardH - 14

		self.DurationPanel = vgui.Create("DPanel", self)
		self.DurationPanel:SetPos(rightX, contentTop)
		self.DurationPanel:SetSize(rightW, paramCardH)
		self.DurationPanel.Paint = function(me, w, h)
			draw.RoundedBox(8, 0, 0, w, h, colCardBg)
			surface.SetDrawColor(colCardBorder)
			surface.DrawOutlinedRect(0, 0, w, h)
			surface.SetDrawColor(colDivider)
			surface.DrawRect(12, 34, w - 24, 1)
		end

		local title = vgui.Create("DLabel", self.DurationPanel)
		title:SetFont("zs_wortharsenal")
		title:SetTextColor(colTextMain)
		title:SetText(translate.Get("buffgun_duration_title"))
		title:SetPos(14, 7)
		title:SizeToContents()
		self.ParamTitle = title

		self.ParamHint = vgui.Create("DLabel", self.DurationPanel)
		self.ParamHint:SetFont("DefaultSmall")
		self.ParamHint:SetTextColor(colTextSub)
		self.ParamHint:SetText(translate.Get("buffgun_param_hint"))
		self.ParamHint:SetPos(14, 48)
		self.ParamHint:SetSize(rightW - 28, 40)
		self.ParamHint:SetWrap(true)

		-- 右下：清除 Buff 操作卡片
		self.ClearPanel = vgui.Create("DPanel", self)
		self.ClearPanel:SetPos(rightX, contentTop + paramCardH + 14)
		self.ClearPanel:SetSize(rightW, clearCardH)
		self.ClearPanel.Paint = function(me, w, h)
			draw.RoundedBox(8, 0, 0, w, h, colCardBg)
			surface.SetDrawColor(colClearBorder)
			surface.DrawOutlinedRect(0, 0, w, h)
			draw.SimpleText(translate.Get("buffgun_clear_title"), "zs_wortharsenal", 14, 18, colCatClear, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			surface.SetDrawColor(colDivider)
			surface.DrawRect(12, 34, w - 24, 1)
		end

		self.ClearModeBtn = vgui.Create("DButton", self.ClearPanel)
		self.ClearModeBtn:SetText("")
		self.ClearModeBtn:SetPos(12, 46)
		self.ClearModeBtn:SetSize(rightW - 24, 42)
		self.ClearModeBtn.DoClick = function()
			self:SelectClearMode()
		end
		self.ClearModeBtn.Paint = function(me, w, h)
			local col = me.Selected and colClearSel or (me:IsHovered() and colClearHover or colClearIdle)
			draw.RoundedBox(6, 0, 0, w, h, col)
			if me.Selected or me:IsHovered() then
				surface.SetDrawColor(colClearBorder)
				surface.DrawOutlinedRect(0, 0, w, h)
			end
			draw.SimpleText(translate.Get("buffgun_clear_mode"), "zs_wortharsenal", w / 2, h / 2, colTextMain, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end

		self.ClearSelfBtn = vgui.Create("DButton", self.ClearPanel)
		self.ClearSelfBtn:SetText("")
		self.ClearSelfBtn:SetPos(12, 96)
		self.ClearSelfBtn:SetSize(rightW - 24, 40)
		self.ClearSelfBtn.DoClick = function()
			self:ClearSelfNow()
		end
		self.ClearSelfBtn.Paint = function(me, w, h)
			local col = me:IsHovered() and colClearSelfHover or colClearSelfIdle
			draw.RoundedBox(6, 0, 0, w, h, col)
			surface.SetDrawColor(colClearBorder)
			surface.DrawOutlinedRect(0, 0, w, h)
			draw.SimpleText(translate.Get("buffgun_clear_self_now"), "zs_wortharsenal", w / 2, h / 2, colTextMain, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end

		-- 底部状态栏
		self.Footer = vgui.Create("DPanel", self)
		self.Footer:SetPos(16, fh - footerH - 10)
		self.Footer:SetSize(fw - 32, footerH)
		self.Footer.DotColor = colCatNone
		self.Footer.Paint = function(me, w, h)
			draw.RoundedBox(8, 0, 0, w, h, colFooterBg)
			surface.SetDrawColor(colCardBorder)
			surface.DrawOutlinedRect(0, 0, w, h)
			draw.RoundedBox(5, 14, h / 2 - 5, 10, 10, me.DotColor)
		end

		self.SelectionLabel = vgui.Create("DLabel", self.Footer)
		self.SelectionLabel:SetFont("zs_wortharsenal")
		self.SelectionLabel:SetTextColor(colTextMain)
		self.SelectionLabel:SetPos(34, 4)
		self.SelectionLabel:SetSize(fw - 80, footerH - 8)
	end

	-- ==== SetWeapon - 绑定武器并构建双列状态卡片 ====
	function PANEL:SetWeapon(wep)
		self.Weapon = wep
		self.SelectedStatus = ""
		self.SelectedDuration = 0

		self.StatusButtons = {}
		local listW = self.StatusList:GetWide()
		local gap = 8
		local cols = 2
		local btnW = math.floor((listW - 14 - gap) / cols)
		local btnH = 40

		for idx, entry in ipairs(wep.BuffList) do
			local colIdx = (idx - 1) % cols
			local rowIdx = math.floor((idx - 1) / cols)
			local x = colIdx * (btnW + gap)
			local y = rowIdx * (btnH + gap)
			local accentCol = entry.category == "buff" and colCatBuff or colCatDebuff
			local tagKey = paramTagKeys[entry.paramType] or "buffgun_tag_sec"
			local tagText = translate.Get(tagKey)

			local btn = vgui.Create("DButton", self.StatusList)
			btn:SetText("")
			btn:SetSize(btnW, btnH)
			btn:SetPos(x, y)
			btn.Entry = entry
			btn.DoClick = function(me)
				self:SelectStatus(me.Entry.status)
			end
			btn.Paint = function(me, w, h)
				local bg = me.Selected and colBtnSel or (me:IsHovered() and colBtnHover or colBtnIdle)
				draw.RoundedBox(6, 0, 0, w, h, bg)
				draw.RoundedBoxEx(6, 0, 0, 4, h, accentCol, true, false, true, false)
				if me.Selected then
					surface.SetDrawColor(colBtnSelBorder)
					surface.DrawOutlinedRect(0, 0, w, h)
				end
				draw.SimpleText(me.Entry.label, "zs_wortharsenal", 14, h / 2, colTextMain, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

				-- 右侧参数类型小标签
				draw.RoundedBox(4, w - 46, h / 2 - 10, 38, 20, colTagBg)
				draw.SimpleText(tagText, "DefaultSmall", w - 27, h / 2, colTextSub, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
			end
			table.insert(self.StatusButtons, btn)
		end

		self.DurationButtons = {}

		-- 从服务端同步的选择初始化勾选
		self:SelectStatus(wep:GetDTString(1), true)
		if self.SelectedStatus ~= "" and self.SelectedStatus ~= "clear" then
			self.SelectedDuration = wep:GetDTFloat(1)
		end
		self:RefreshHighlight()
	end

	-- ==== RebuildParamButtons - 按当前所选 buff 的参数语义重建双列参数按钮 ====
	function PANEL:RebuildParamButtons()
		for _, btn in ipairs(self.DurationButtons or {}) do
			if IsValid(btn) then btn:Remove() end
		end
		self.DurationButtons = {}

		local wep = self.Weapon
		local isEmpty = not wep or self.SelectedStatus == "" or self.SelectedStatus == "clear"
		if IsValid(self.ParamHint) then
			self.ParamHint:SetVisible(isEmpty)
		end
		if isEmpty then
			if IsValid(self.ParamTitle) then
				self.ParamTitle:SetText(translate.Get("buffgun_duration_title"))
				self.ParamTitle:SizeToContents()
			end
			return
		end

		local spec = GetBuffParamSpec(wep, self.SelectedStatus)
		if IsValid(self.ParamTitle) then
			self.ParamTitle:SetText(translate.Get(spec.titleKey))
			self.ParamTitle:SizeToContents()
		end

		local panelW = self.DurationPanel:GetWide()
		local gap = 8
		local cols = 2
		local btnW = math.floor((panelW - 24 - gap) / cols)
		local btnH = 44
		local startY = 48

		for idx, val in ipairs(spec.values) do
			local colIdx = (idx - 1) % cols
			local rowIdx = math.floor((idx - 1) / cols)
			local dtext = FormatBuffParam(wep, self.SelectedStatus, val)

			local btn = vgui.Create("DButton", self.DurationPanel)
			btn:SetText("")
			btn:SetSize(btnW, btnH)
			btn:SetPos(12 + colIdx * (btnW + gap), startY + rowIdx * (btnH + gap))
			btn.Duration = val
			btn.DoClick = function(me)
				self:ApplyDuration(me.Duration)
			end
			btn.Paint = function(me, w, h)
				local bg = me.Selected and colParamSel or (me:IsHovered() and colBtnHover or colBtnIdle)
				draw.RoundedBox(6, 0, 0, w, h, bg)
				if me.Selected then
					surface.SetDrawColor(colParamSelBorder)
					surface.DrawOutlinedRect(0, 0, w, h)
				end
				draw.SimpleText(dtext, "zs_wortharsenal", w / 2, h / 2, colTextMain, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
			end
			table.insert(self.DurationButtons, btn)
		end
	end

	-- ==== SelectStatus - 选中状态并刷新参数按钮与高亮 ====
	function PANEL:SelectStatus(status, silent)
		self.SelectedStatus = status
		if not silent then
			self.SelectedDuration = 0
		end
		self:RebuildParamButtons()
		self:RefreshHighlight()
	end

	-- ==== SelectClearMode - 切换为清除模式并同步至服务端 ====
	function PANEL:SelectClearMode()
		if not IsValid(self.Weapon) then return end
		self.SelectedStatus = "clear"
		self.SelectedDuration = 0
		self:RebuildParamButtons()
		self:RefreshHighlight()

		net.Start(NET_MSG.BUFFGUN_SELECT)
			net.WriteEntity(self.Weapon)
			net.WriteString("clear")
			net.WriteInt(0, 8)
		net.SendToServer()

		self:Close()
	end

	-- ==== ClearSelfNow - 立即清除自身全部受管状态 ====
	function PANEL:ClearSelfNow()
		if not IsValid(self.Weapon) then return end
		net.Start(NET_MSG.BUFFGUN_SELECT)
			net.WriteEntity(self.Weapon)
			net.WriteString("clear_self")
			net.WriteInt(0, 8)
		net.SendToServer()
	end

	-- ==== ApplyDuration - 选中参数值并发送给服务端 ====
	function PANEL:ApplyDuration(duration)
		if self.SelectedStatus == "" or self.SelectedStatus == "clear" then return end

		self.SelectedDuration = duration
		self:RefreshHighlight()

		net.Start(NET_MSG.BUFFGUN_SELECT)
			net.WriteEntity(self.Weapon)
			net.WriteString(self.SelectedStatus)
			net.WriteInt(duration, 8)
		net.SendToServer()

		self:Close()
	end

	-- ==== RefreshHighlight - 刷新状态/参数/清除按钮高亮与底部文字 ====
	function PANEL:RefreshHighlight()
		local wep = self.Weapon
		for _, btn in ipairs(self.StatusButtons) do
			btn.Selected = btn.Entry.status == self.SelectedStatus
		end
		for _, btn in ipairs(self.DurationButtons) do
			btn.Selected = btn.Duration == self.SelectedDuration
		end
		if IsValid(self.ClearModeBtn) then
			self.ClearModeBtn.Selected = self.SelectedStatus == "clear"
		end

		local text = translate.Get("buffgun_none")
		local dotCol = colCatNone
		if self.SelectedStatus == "clear" then
			text = translate.Get("buffgun_current_clear")
			dotCol = colCatClear
		elseif self.SelectedStatus ~= "" and wep and wep.BuffLookup then
			local entry = wep.BuffEntries and wep.BuffEntries[self.SelectedStatus]
			dotCol = entry and entry.category == "buff" and colCatBuff or colCatDebuff
			local dtext = self.SelectedDuration ~= 0 and FormatBuffParam(wep, self.SelectedStatus, self.SelectedDuration) or translate.Get("buffgun_pick_duration")
			text = translate.Format("buffgun_current", wep.BuffLookup[self.SelectedStatus] or self.SelectedStatus, dtext)
		end

		if IsValid(self.Footer) then
			self.Footer.DotColor = dotCol
		end
		self.SelectionLabel:SetText(text)
	end

	-- ==== OnClose - 关闭时清理实例引用 ====
	function PANEL:OnClose()
		BuffMenuPanel = nil
		self:Remove()
	end

	-- ==== Paint - 整体背景、顶栏与边框 ====
	function PANEL:Paint(w, h)
		draw.RoundedBox(10, 0, 0, w, h, colBg)
		draw.RoundedBoxEx(10, 0, 0, w, 58, colHeaderBg, true, true, false, false)

		surface.SetDrawColor(colBorder)
		surface.DrawOutlinedRect(0, 0, w, h)
		surface.DrawRect(0, 58, w, 2)

		draw.SimpleText(translate.Get("weapon_zs_buffgun"), "BarrierFont", 18, 22, colTextMain, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		draw.SimpleText(translate.Get("buffgun_subtitle"), "DefaultSmall", 18, 44, colTextSub, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	end

	vgui.Register("ZSBuffGunMenu", PANEL, "DEXRoundedFrame")

	-- ==== OpenBuffMenu - 创建/复用 buff 选择面板 ====
	function SWEP:OpenBuffMenu()
		if not gamemode.Call("PlayerIsAdmin", LocalPlayer()) then return end

		if BuffMenuPanel and BuffMenuPanel:IsValid() then
			BuffMenuPanel:Remove()
		end
		BuffMenuPanel = vgui.Create("ZSBuffGunMenu")
		BuffMenuPanel:MakePopup()
		BuffMenuPanel:SetWeapon(self)
	end
end
