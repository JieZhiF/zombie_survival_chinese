-- ============================================================================
-- sh_downed.lua — PvE 倒地 module：共享 interface 与参数唯一真相源
-- ============================================================================
-- module 职责：
--   * 参数唯一真相源：倒地上限 / 虚血比例 / 虚血流失速率 / 救援读条时长 / 救援距离。
--     zs_down* ConVar 也在本文件登记，默认值一律取自 ZSDowned.Defaults ——
--     调用方、status 实体、ConVar 三处不再各写一份兜底值（旧实现三处不一致）。
--   * 纯解析：按倒地次数取虚血比例、折算虚血上限（无引擎依赖，可直跑测试）。
--   * 状态迁移与复活（进入倒地 / 真死转僵尸 / 三种复活变体）：实现见 sv_downed.lua。
--
-- interface（调用方只需要知道这些）：
--   ZSDowned.Limit                     当前生效的每局最大倒地次数（zs_downlimit）
--   ZSDowned.HealthDrain               当前生效的虚血每秒流失速率（zs_downdrain）
--   ZSDowned.RescueTime                当前生效的救援读条时长/秒（zs_downrescuetime）
--   ZSDowned.RescueRange               当前生效的救援距离/单位（zs_downrescuerange）
--   ZSDowned.GetHealthRatio(n)         按倒地次数取虚血比例（超出次数表用最后一项）
--   ZSDowned.ComputeDownedHealth(maxhp, n)  折算虚血上限（>=1）
--   ZSDowned.Enter(pl, attacker)       进入倒地（限次内倒地、超限真死）—— sv_downed.lua
--   ZSDowned.TrueDeath(pl)             真死（变僵尸）—— sv_downed.lua
--   ZSDowned.Revive(pl, rescuer)       唯一复活入口（rescuer：nil=波间自动 / pl=自救 / 他人=队友救援）—— sv_downed.lua
--   ZSDowned.SelfRevive(pl)            自救策略（校验 / 扣次数 / 文案；R 键与 zs_selfrevive 共用）—— sv_downed.lua
--   ZSDowned.AutoRevive()              波间自动救起全体倒地人类 —— sv_downed.lua
--
-- 读 interface（客户端 HUD 与服务端共用；数据源是 DT 同步 adapter 实体）：
--   ZSDowned.IsDowned(pl)              是否处于倒地状态
--   ZSDowned.GetStatus(pl)             取 DT 同步 adapter 实体（未倒地为 nil）
--   ZSDowned.GetHealth(pl)             当前虚血
--   ZSDowned.GetHealthMax(pl)          虚血上限
--   ZSDowned.GetDownCount(pl)          本局已倒地次数（DT 同步值）
--   ZSDowned.GetRescuer(pl)            当前救援者
--   ZSDowned.GetRescueProgress(pl)     救援读条进度（0~1，已归一）
--   ZSDowned.GetDownedPos(pl)          倒地标记锚点（状态实体固定位置）
--
-- 倒地期间逐帧驱动（读条 / 虚血衰减 / DT 同步；主循环只薄分发）—— sv_downed.lua：
--   ZSDowned.PlayerThink(pl)           每玩家每帧分发（主循环 GM:ThinkPlayersFrame 调用）
--   ZSDowned.FindTargetNear(pl)        查找附近可救援的倒地队友
--   ZSDowned.StartRescue(rescuer, target) 发起救援（读条开始）
--   ZSDowned.SaveWeapons(pl) / RestoreWeapons(pl)  倒地前武器保存 / 拉起后补回（同一 module）
--
-- 纯解析（可直跑测试）：
--   ZSDowned.NormalizeProgress(p)      读条进度归一到 0~1
--
-- 不变量：限次内倒地、超限真死的行为与旧实现逐条一致；
--         status_zsdowned 实体只是 DT 同步 adapter，不持有参数。
-- ============================================================================

ZSDowned = {}

-- ---------------------------------------------------------------------------
-- 参数唯一真相源：ConVar 默认值与一切兜底读取都从这里取，禁止在别处写字面量
-- ---------------------------------------------------------------------------
ZSDowned.Defaults = {
	DownLimit = 3,                     -- 每局最大倒地次数（超过则被放倒直接真死）
	HealthDrain = 1.5,                 -- 倒地虚血每秒流失速率
	HealthRatios = { 0.5, 0.35, 0.2 }, -- 虚血比例随倒地次数递减：第1次 50%，第2次 35%，第3次 20%
	RescueTime = 2.5,                  -- 救援读条时长（秒）
	RescueRange = 120,                 -- 救援距离（单位）
}

local Defaults = ZSDowned.Defaults

-- ---------------------------------------------------------------------------
-- zs_down* ConVar（默认值从 Defaults 推导；当前生效值镜像到模块字段）
-- 语义与旧实现一致：初始值不夹取，运行期变更时夹取。
-- ---------------------------------------------------------------------------
ZSDowned.Limit = CreateConVar("zs_downlimit", tostring(Defaults.DownLimit), FCVAR_REPLICATED + FCVAR_ARCHIVE + FCVAR_NOTIFY, "PvE：每局最大倒地次数，超过则被放倒直接真死。"):GetInt()
cvars.AddChangeCallback("zs_downlimit", function(cvar, oldvalue, newvalue)
	ZSDowned.Limit = math.max(0, tonumber(newvalue) or Defaults.DownLimit)
end)

ZSDowned.HealthDrain = CreateConVar("zs_downdrain", tostring(Defaults.HealthDrain), FCVAR_REPLICATED + FCVAR_ARCHIVE + FCVAR_NOTIFY, "PvE：倒地虚血每秒衰减量。"):GetFloat()
cvars.AddChangeCallback("zs_downdrain", function(cvar, oldvalue, newvalue)
	ZSDowned.HealthDrain = math.max(0, tonumber(newvalue) or Defaults.HealthDrain)
end)

ZSDowned.RescueRange = CreateConVar("zs_downrescuerange", tostring(Defaults.RescueRange), FCVAR_REPLICATED + FCVAR_ARCHIVE + FCVAR_NOTIFY, "PvE：救援倒地队友的距离（单位）。"):GetInt()
cvars.AddChangeCallback("zs_downrescuerange", function(cvar, oldvalue, newvalue)
	ZSDowned.RescueRange = math.max(32, tonumber(newvalue) or Defaults.RescueRange)
end)

ZSDowned.RescueTime = CreateConVar("zs_downrescuetime", tostring(Defaults.RescueTime), FCVAR_REPLICATED + FCVAR_ARCHIVE + FCVAR_NOTIFY, "PvE：救援倒地队友的读条时长（秒）。"):GetFloat()
cvars.AddChangeCallback("zs_downrescuetime", function(cvar, oldvalue, newvalue)
	ZSDowned.RescueTime = math.max(0.5, tonumber(newvalue) or Defaults.RescueTime)
end)

-- zs_downmarker 是客户端本地设置（CreateClientConVar，见 cl_init.lua），
-- 每个玩家可单独设置倒地队友标记的显示模式（0=不显示 1=可见 2=穿墙），不进参数镜像。

-- ---------------------------------------------------------------------------
-- 纯解析（无引擎依赖，可直跑测试）
-- ---------------------------------------------------------------------------

-- 按倒地次数取虚血比例；超出次数表用最后一项
function ZSDowned.GetHealthRatio(downcount)
	local ratios = Defaults.HealthRatios
	return ratios[downcount] or ratios[#ratios]
end

-- 折算虚血上限（至少 1 点）
function ZSDowned.ComputeDownedHealth(maxhealth, downcount)
	return math.max(1, math.floor(maxhealth * ZSDowned.GetHealthRatio(downcount)))
end

-- 读条进度归一到 0~1（唯一实现：status 实体的 DT 槽与 HUD 读数同源；分母取 zs_downrescuetime 当前值）
function ZSDowned.NormalizeProgress(progress)
	local rescuelen = ZSDowned.RescueTime
	return math.max(0, math.min(1, (progress or 0) / rescuelen))
end

-- ---------------------------------------------------------------------------
-- 读 interface（客户端 HUD（含倒地标记）与服务端共用）
-- 数据源是 DT 同步 adapter 实体（status_zsdowned）；调用方不再直接摸 DT 槽位。
-- ---------------------------------------------------------------------------

-- 取 DT 同步 adapter 实体（未倒地为 nil）
function ZSDowned.GetStatus(pl)
	if not pl or not pl:IsValid() then return nil end
	local status = pl.ZSDowned
	if status and status:IsValid() then
		return status
	end
	return nil
end

-- 是否处于倒地状态
function ZSDowned.IsDowned(pl)
	return ZSDowned.GetStatus(pl) ~= nil
end

-- 当前虚血（未倒地为 0）
function ZSDowned.GetHealth(pl)
	local status = ZSDowned.GetStatus(pl)
	return status and status:GetDownedHealth() or 0
end

-- 虚血上限（未倒地为 0）
function ZSDowned.GetHealthMax(pl)
	local status = ZSDowned.GetStatus(pl)
	return status and status:GetDownedHealthMax() or 0
end

-- 本局已倒地次数（DT 同步值；未倒地为 0）
function ZSDowned.GetDownCount(pl)
	local status = ZSDowned.GetStatus(pl)
	return status and status:GetDownedCount() or 0
end

-- 当前救援者（未倒地 / 无人救援为 nil）
function ZSDowned.GetRescuer(pl)
	local status = ZSDowned.GetStatus(pl)
	return status and status:GetRescuer() or nil
end

-- 救援读条进度（0~1，已归一）
function ZSDowned.GetRescueProgress(pl)
	local status = ZSDowned.GetStatus(pl)
	return status and (status:GetRescueProgress() or 0) or 0
end

-- 倒地标记锚点（服务端 Enter 时固定到状态实体的位置，最可靠）
function ZSDowned.GetDownedPos(pl)
	local status = ZSDowned.GetStatus(pl)
	return status and status:GetPos() or nil
end

-- ---------------------------------------------------------------------------
-- 客户端：救援会话状态 + status 实体的客户端行为（输入锁 / 布娃娃 / 跟随）
-- cl_init 的 HUD 与 net handler 只经这里的 interface 读写，不再自持状态；
-- status_zsdowned/cl_init.lua 只做生命周期薄分发（adapter）。
-- ---------------------------------------------------------------------------
if CLIENT then

	-- 救援会话读接口（读条 HUD 的"我在救谁 / 谁在救我"）
	function ZSDowned.GetRescuing(pl)
		return pl and pl.ZSRescuing or nil
	end

	function ZSDowned.GetRescuerName(pl)
		return pl and pl.ZSRescuerName or nil
	end

	-- ZSRESCUE 消息应用（含取消：target 无效 = 救援中断）
	function ZSDowned.ClientApplyRescue(target, rescuer)
		if MySelf and MySelf:IsValid() then
			if not target:IsValid() then
				-- 救援取消（NULL target）
				if rescuer == MySelf then
					MySelf.ZSRescuing = nil
				end
				return
			end
			if rescuer == MySelf then
				MySelf.ZSRescuing = target
			elseif target == MySelf then
				-- 倒地者视角：记录救援者（HUD 显示"XX 正在救援你"）
				MySelf.ZSRescuerName = rescuer:Name()
			end
		end
	end

	-- ZSDOWNED 消息应用（服务端实体已同步 DT，这里只记录倒地次数显示）
	function ZSDowned.ClientApplyDowned(pl, count)
		if pl == MySelf and MySelf:IsValid() then
			MySelf.ZSDownedCount = count
		end
	end

	-- ZSTRUEDEATH 消息应用：清除本地救援状态
	function ZSDowned.ClientApplyTrueDeath()
		if MySelf and MySelf:IsValid() then
			MySelf.ZSRescuing = nil
			MySelf.ZSRescuerName = nil
		end
	end

	-- 倒地自救——轮询物理 R 键（input.IsKeyDown 直接读键盘，不受死亡状态/按键派发影响）
	-- 死亡玩家的 GM:KeyPress/PlayerButtonDown 不触发，只能用物理检测
	function ZSDowned.ClientSelfRevivePoll()
		if MySelf and MySelf:IsValid() and ZSDowned.IsDowned(MySelf) then
			if input.IsKeyDown(KEY_R) and not MySelf.ZSReviveSent then
				MySelf.ZSReviveSent = true
				RunConsoleCommand("zs_selfrevive")
			elseif not input.IsKeyDown(KEY_R) then
				MySelf.ZSReviveSent = nil
			end
		end
	end

	-- ==== status 实体客户端行为（由 status_zsdowned/cl_init.lua 薄分发） ====

	-- 挂接输入钩子、记录初始视角、隐藏本体（由布娃娃代替显示）
	function ZSDowned.ClientStatusApplied(status)
		hook.Add("CreateMove", status, status.CreateMove)

		status:DrawShadow(false)
		status:SetRenderBounds(Vector(-40, -40, -18), Vector(40, 40, 80))

		local owner = status:GetOwner()
		if owner:IsValid() then
			owner.ZSDowned = status
			status.CommandYaw = owner:GetAngles().yaw

			-- 隐藏玩家本体（由布娃娃代替显示"倒在地上"，队友才能看到）
			owner:SetNoDraw(true)

			-- 通知武器/技能脚本：玩家已被击倒
			owner:CallWeaponFunction("KnockedDown", status, false)
		end
	end

	-- 输入接管：固定视角朝向，清除移动/攻击键，保留 R 键（自救）
	function ZSDowned.ClientCreateMove(status, cmd)
		if MySelf ~= status:GetOwner() then return end

		local ang = cmd:GetViewAngles()
		ang.yaw = status.CommandYaw or ang.yaw
		cmd:SetViewAngles(ang)

		-- 清除移动与攻击按键，但保留 IN_RELOAD（R 键用于倒地自救，不能被吞）
		cmd:ClearButtons(IN_RELOAD)
		cmd:ClearMovement()
	end

	-- 布娃娃吸附到固定倒地位置（服务端同步）+ 跟随
	function ZSDowned.ClientStatusThink(status)
		local owner = status:GetOwner()
		if owner:IsValid() then
			-- 位置由服务端同步（Enter 时固定），客户端不覆盖，保证标记位置准确

			-- 把倒地玩家的布娃娃吸到玩家位置，让队友能看到"有人倒在地上"
			local rag = owner:GetRagdollEntity()
			if rag and rag:IsValid() then
				local phys = rag:GetPhysicsObject()
				if phys and phys:IsValid() then
					phys:Wake()
					phys:ComputeShadowControl({secondstoarrive = 0.05, pos = owner:GetPos() + Vector(0, 0, 20), angle = phys:GetAngles(), maxangular = 2000, maxangulardamp = 10000, maxspeed = 5000, maxspeeddamp = 1000, dampfactor = 0.85, teleportdistance = 200, deltatime = FrameTime()})
				end
			end
		end
	end

	-- 解除输入接管、恢复显示（倒地布娃娃的清理交给服务端）
	function ZSDowned.ClientStatusRemoved(status)
		local owner = status:GetOwner()
		if owner:IsValid() then
			if owner.ZSDowned == status then
				owner.ZSDowned = nil
			end
			-- 恢复玩家本体显示（被救起/变僵尸后）
			-- 注意：DrawWorldModel/DrawViewModel 是服务端方法，客户端只恢复 SetNoDraw
			owner:SetNoDraw(false)

			-- 删除倒地布娃娃（避免残留）——客户端布娃娃是预测实体，直接删会不同步，
			-- 布娃娃的清理交给服务端（状态移除时）
		end
		hook.Remove("CreateMove", status)
	end

end
