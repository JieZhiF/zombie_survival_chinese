-- ============================================================================
-- sv_downed.lua — PvE 倒地 module：状态迁移实现（服务端）
-- ============================================================================
-- 实现进入倒地（Enter）、真死转僵尸（TrueDeath / ChangeToZombieDelayed）
-- 与复活家族（Revive / AutoRevive / SelfRevive：三种复活变体共用一个入口）。
-- 倒地期间的救援读条逐帧逻辑（RescueThink）、虚血衰减与 DT 同步（StatusThink）、
-- 倒地前武器保存/拉起后补回（SaveWeapons / RestoreWeapons）同归本 module，
-- 主循环（GM:ThinkPlayersFrame）与 status_zsdowned 实体只做薄分发（adapter）。
-- 参数读取一律经 sh_downed.lua 的 interface（ZSDowned.Limit 等），不再有兜底字面量。
-- gamemode/init.lua 原位的 GM:EnterZSDowned / GM:EnterZSDownedTrueDeath
-- 保留为薄委托，外部调用点（地图/脚本）按原接口不变。
-- ============================================================================

local gm = GM or GAMEMODE

-- ---------------------------------------------------------------------------
-- 真死的转僵尸执行体（走原版"被感染"循环：真人僵尸补位，d3bot 自动减少僵尸 bot）
-- 延迟一帧执行：防止人类死亡时爆炸连锁误伤队友。
-- 真死与环境/自爆死亡两条路径共用（DoPlayerDeath 的直接变僵尸分支）。
-- ---------------------------------------------------------------------------
function ZSDowned.ChangeToZombieDelayed(pl)
	if pl:IsValid() then
		if pl.ChangeTeamFrags then
			pl:SetFrags(pl.ChangeTeamFrags)
			pl.ChangeTeamFrags = 0
		end

		pl:ChangeTeam(TEAM_UNDEAD)
	end
end

-- ---------------------------------------------------------------------------
-- 人类被僵尸攻击致死：进入倒地状态（限次内倒地；超过上限直接真死）
-- ---------------------------------------------------------------------------
function ZSDowned.Enter(pl, attacker)
	if not pl:IsValid() then return end
	if gm.RoundEnded or pl:Team() ~= TEAM_HUMAN then return end
	if pl:IsBot() and not (D3bot and D3bot.AllowBotDowned ~= false) then
		ZSDowned.TrueDeath(pl)
		return
	end

	-- 限次倒地：超过上限直接真死
	pl.ZSDownedCount = (pl.ZSDownedCount or 0) + 1
	local downcount = pl.ZSDownedCount
	if downcount > ZSDowned.Limit then
		ZSDowned.TrueDeath(pl)
		return
	end

	-- 虚血上限（按倒地次数递减，解析规则收在 sh_downed.lua）
	local downedmax = ZSDowned.ComputeDownedHealth(pl:GetMaxHealth(), downcount)

	-- 记录倒地前的武器（拉起后补回，L4D2 式"倒地起来保留武器"）
	ZSDowned.SaveWeapons(pl)

	local status = pl:GiveStatus("zsdowned")
	if status and status:IsValid() then
		status:SetDownedHealth(downedmax)
		status:SetDownedHealthMax(downedmax)
		status:SetDownedCount(downcount)

		-- 固定倒地位置到状态实体（服务端同步到客户端，供存活玩家标记使用）
		-- 死亡玩家实体位置在客户端可能不同步，状态实体位置是可靠的
		status:SetPos(pl:GetPos())
		status:SetAngles(pl:GetAngles())

		-- 通知客户端显示倒地
		net.Start(NET_MSG.ZSDOWNED)
			net.WriteEntity(pl)
			net.WriteUInt(downcount, 8)
			net.WriteFloat(downedmax)
		net.Broadcast()
	end
end

-- ---------------------------------------------------------------------------
-- 虚血归零 / 倒地次数耗尽：真死（掉装备 + 变僵尸，走原版"被感染"循环）
-- ---------------------------------------------------------------------------
function ZSDowned.TrueDeath(pl, dropPos)
	if not pl:IsValid() then return end

	local status = pl.ZSDowned
	local pos = dropPos or (status and status:IsValid() and status:GetPos()) or pl:GetPos()
	local savedWeapons = pl.ZSDownedWeapons
	pl.ZSDownedWeapons = nil -- 真死变僵尸，不再需要补回武器

	pl:RemoveStatus("zsdowned", true, true)

	if pl:Team() == TEAM_HUMAN then
		if not gm.RoundEnded then
			local liveClasses = {}
			for _, wep in pairs(pl:GetWeapons()) do
				if wep and wep:IsValid() and wep.GetClass then
					liveClasses[wep:GetClass()] = true
				end
			end

			pl:DropAll()

			-- 若引擎在死亡时已清空武器列表，则按倒地前保存的清单兜底掉出 prop_weapon（避免与 DropAll 重复）
			if savedWeapons and not GAMEMODE.ZombieEscape then
				local zmax = pl:OBBMaxs().z * 0.75
				for _, data in ipairs(savedWeapons) do
					if data.Class and not liveClasses[data.Class] then
						local ent = ents.Create("prop_weapon")
						if ent and ent:IsValid() then
							ent:SetWeaponType(data.Class)
							ent:Spawn()
							if data.Clip1 and data.Clip1 >= 0 and ent.SetClip1 then
								ent:SetClip1(data.Clip1)
							end
							if data.Clip2 and data.Clip2 >= 0 and ent.SetClip2 then
								ent:SetClip2(data.Clip2)
							end
							ent.DroppedTime = CurTime()
							ent:SetPos(pos + Vector(math.Rand(-16, 16), math.Rand(-16, 16), math.Rand(2, zmax)))
							ent:SetAngles(VectorRand():Angle())
							local phys = ent:GetPhysicsObject()
							if phys:IsValid() then
								phys:AddAngleVelocity(Vector(math.Rand(-720, 720), math.Rand(-720, 720), math.Rand(-720, 720)))
								phys:ApplyForceCenter(phys:GetMass() * (math.Rand(32, 328) * VectorRand():GetNormalized()))
							end
						end
					end
				end
			end
		end

		timer.Simple(0, function()
			if pl:IsValid() then
				ZSDowned.ChangeToZombieDelayed(pl)
			end
		end)
	end

	net.Start(NET_MSG.ZSTRUEDEATH)
		net.WriteEntity(pl)
	net.Broadcast()
end

-- ---------------------------------------------------------------------------
-- 复活家族：队友手动救援 / 波次间隙自动救起 / 消耗次数自救 三种变体共用一个复活入口，
-- 善后脊柱（移除状态 → 恢复本体与武器显示 → 原地重生 → 安全落点 → 视角）只实现一次。
-- ---------------------------------------------------------------------------

-- 在倒地位置附近找安全复活点（无碰撞），避免重生后卡墙/卡模型
function ZSDowned.FindSafeRevivePos(pl, pos)
	-- 玩家包围盒尺寸（站立）
	local mins = pl:OBBMins()
	local maxs = pl:OBBMaxs()
	local filter = pl

	-- 候选点：原位置、向上 0/32/64 单位、向四周 50 单位偏移
	local candidates = {
		pos,
		pos + Vector(0, 0, 32),
		pos + Vector(0, 0, 64),
		pos + Vector(50, 0, 0),
		pos + Vector(-50, 0, 0),
		pos + Vector(0, 50, 0),
		pos + Vector(0, -50, 0),
		pos + Vector(0, 0, 128),
	}

	for _, cand in ipairs(candidates) do
		-- 检查该点是否有足够空间容纳玩家（TraceHull 无碰撞）
		local tr = util.TraceHull({
			start = cand,
			endpos = cand + Vector(0, 0, 2),
			mins = mins,
			maxs = maxs,
			mask = MASK_SOLID,
			filter = filter,
		})

		if not tr.Hit then
			return cand
		end
	end

	-- 全部候选都卡，退回原位置（最差情况）
	return pos
end

-- 复活入口（唯一实现）：
--   rescuer == nil   波间自动救起：只走善后脊柱（无回血、无提示）——保持既有表现
--   rescuer == pl    自救：善后 + 爬起回血 + 自救提示
--   rescuer 为他人   队友救援：善后 + 爬起回血 + 双向提示
function ZSDowned.Revive(pl, rescuer)
	if not pl:IsValid() then return end

	-- 必须处于倒地状态
	if not pl.ZSDowned or not pl.ZSDowned:IsValid() then return end

	-- 记录倒地位置（原地爬起用）
	local pos = pl:GetPos()
	local angles = pl:EyeAngles()

	pl:RemoveStatus("zsdowned", true, true)

	-- 恢复玩家本体与武器显示（PlayerSet 时隐藏了）
	pl:DrawWorldModel(true)
	pl:DrawViewModel(true)

	-- 倒地玩家是死亡状态，救起 = 原地重生回人类（不回到出生点）
	if not pl:Alive() then
		pl:UnSpectateAndSpawn()
		-- 在倒地位置附近找安全复活点（无碰撞），避免重生后卡墙
		pl:SetPos(ZSDowned.FindSafeRevivePos(pl, pos))
		pl:SetEyeAngles(angles)
	end

	-- 波间自动救起：保持既有表现（无回血、无提示）
	if rescuer == nil then return end

	-- 爬起回血（回一半虚血上限对应的血量）
	local maxhp = pl:GetMaxHealth()
	pl:SetHealth(math.min(maxhp, pl:Health() + math.floor(maxhp * 0.5)))

	if rescuer:IsValid() and rescuer ~= pl then
		pl:CenterNotify(COLOR_GREEN, "你已被 " .. rescuer:Name() .. " 救起")
		rescuer:CenterNotify(COLOR_GREEN, "你救起了 " .. pl:Name())
	elseif rescuer == pl then
		pl:CenterNotify(COLOR_GREEN, "你使用自救道具站了起来")
	end
end

-- 波间自动爬起（无人拉兜底）：遍历倒地人类走统一复活入口
function ZSDowned.AutoRevive()
	for _, pl in pairs(team.GetPlayers(TEAM_HUMAN)) do
		if pl.ZSDowned and pl.ZSDowned:IsValid() and not pl:Alive() then
			ZSDowned.Revive(pl, nil)
		end
	end
end

-- 自救（消耗一次自救次数）：按键 R 与 zs_selfrevive 命令共用此入口，行为与文案完全一致
function ZSDowned.SelfRevive(pl)
	if not pl:IsValid() then return end

	-- 必须在倒地状态
	if not pl.ZSDowned or not pl.ZSDowned:IsValid() then
		pl:CenterNotify(COLOR_RED, "你当前没有倒地，无法使用自救道具")
		return
	end

	-- 必须有自救次数
	if (pl.ZSSelfRevives or 0) <= 0 then
		pl:CenterNotify(COLOR_RED, "你没有自救道具（在军火箱商店购买）")
		return
	end

	-- 消耗一次自救次数并爬起
	pl.ZSSelfRevives = pl.ZSSelfRevives - 1
	ZSDowned.Revive(pl, pl)
	pl:CenterNotify(COLOR_GREEN, "你使用自救道具站了起来（剩余 " .. pl.ZSSelfRevives .. " 次）")
end

-- ---------------------------------------------------------------------------
-- 倒地前武器保存 / 拉起后补回（L4D2 式"倒地起来保留武器"）：同一 module 管理，
-- 不再分存两处（旧实现保存在 Enter、补回散落在 GM:PlayerSpawn）。
-- ---------------------------------------------------------------------------

-- 保存倒地前的武器（类名 + 弹药总数 + 双弹匣）
function ZSDowned.SaveWeapons(pl)
	local weapons = {}
	for _, wep in pairs(pl:GetWeapons()) do
		if wep:IsValid() and wep.GetClass and not wep.Undroppable then
			local class = wep:GetClass()
			local ammo = wep.GetPrimaryAmmoCount and wep:GetPrimaryAmmoCount() or 0
			local clip1 = wep.GetClip1 and wep:Clip1() or -1
			local clip2 = wep.GetClip2 and wep:Clip2() or -1
			weapons[#weapons + 1] = { Class = class, Ammo = ammo, Clip1 = clip1, Clip2 = clip2 }
		end
	end
	pl.ZSDownedWeapons = weapons
end

-- 拉起重生后补回倒地前的武器（由 GM:PlayerSpawn 薄委托调用）
function ZSDowned.RestoreWeapons(pl)
	if not pl.ZSDownedWeapons then return end

	local saved = pl.ZSDownedWeapons
	pl.ZSDownedWeapons = nil

	for _, data in ipairs(saved) do
		if not pl:HasWeapon(data.Class) then
			pl:Give(data.Class)
		end

		local wep = pl:GetWeapon(data.Class)
		if wep and wep:IsValid() then
			if data.Ammo > 0 and wep.GetPrimaryAmmoCount then
				local cur = wep:GetPrimaryAmmoCount()
				if cur < data.Ammo then
					local ammotype = wep.Primary and wep.Primary.Ammo
					if ammotype and ammotype ~= "none" then
						pl:GiveAmmo(data.Ammo - cur, ammotype, true)
					end
				end
			end
			if data.Clip1 >= 0 and wep.SetClip1 then
				wep:SetClip1(data.Clip1)
			end
			if data.Clip2 >= 0 and wep.SetClip2 then
				wep:SetClip2(data.Clip2)
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- status 实体生命周期分发（status_zsdowned/init.lua 只剩薄分发，策略全在这里）
-- ---------------------------------------------------------------------------

-- 状态挂接（status__base 的 PlayerSet 回调）：无敌期 / 布娃娃 / 隐藏本体 / 通知武器脚本
function ZSDowned.OnStatusApplied(pPlayer, status, bExists)
	pPlayer.ZSDowned = status

	pPlayer:GodEnable()
	status.GodDisableTime = CurTime() + 0.2

	-- 确保倒地玩家有可见的布娃娃（死亡玩家本体不可见，靠布娃娃表现"倒在地上"）
	if not pPlayer:GetRagdollEntity() or not pPlayer:GetRagdollEntity():IsValid() then
		pPlayer:CreateRagdoll()
	end

	-- 隐藏玩家本体（由布娃娃代替显示），隐藏武器模型
	pPlayer:DrawWorldModel(false)
	pPlayer:DrawViewModel(false)

	-- 通知武器/技能脚本：玩家已被击倒
	pPlayer:CallWeaponFunction("KnockedDown", status, bExists)
end

-- 状态摘除（OnRemove 回调）：清注册 + 解除无敌
function ZSDowned.OnStatusCleared(status)
	local parent = status:GetOwner()
	if parent:IsValid() then
		parent.ZSDowned = nil
		parent:GodDisable()
	end
end

-- ---------------------------------------------------------------------------
-- 倒地期间逐帧驱动（主循环 GM:ThinkPlayersFrame 只做薄分发到这里）
-- ---------------------------------------------------------------------------

-- 每玩家每帧分发：倒地状态 tick（虚血衰减 / 真死 / DT 同步）+ 救援读条 tick
function ZSDowned.PlayerThink(pl)
	local status = pl.ZSDowned
	if status and status:IsValid() then
		ZSDowned.StatusThink(pl, status)
	end

	-- 读条仅人类救援者生效（与旧主循环的人类分支同界）
	if pl:Team() == TEAM_HUMAN and pl.ZSRescuing and pl.ZSRescuing:IsValid() then
		ZSDowned.RescueThink(pl)
	end
end

-- 倒地状态逐帧 tick：团队迁移清理 / 无敌解除 / 虚血衰减与真死 / 读条进度 DT 同步
function ZSDowned.StatusThink(pl, status)
	local fCurTime = CurTime()
	local owner = status:GetOwner()
	if owner:IsValid() then
		-- 倒地玩家是"死亡"状态（Alive()==false），不能因未存活就移除。
		-- 只在玩家离队/回合结束/被救走时移除。
		if owner:Team() ~= TEAM_HUMAN then
			status:Remove()
			return
		end

		if status.GodDisableTime and fCurTime >= status.GodDisableTime then
			owner:GodDisable()
			status.GodDisableTime = nil
		end

		-- 虚血持续衰减（Lua 侧逐帧精确扣减，DTFloat 按 0.1s 或变化 >=0.5 节流同步）
		local health = status._DownedHealth
		if health == nil then
			health = status:GetDownedHealth()
		end
		local drain = ZSDowned.HealthDrain
		health = health - drain * FrameTime()
		status._DownedHealth = health
		if health <= 0 then
			-- 虚血归零：真死（掉装备 + 变僵尸，走原版"被感染"循环）
			local dropPos = status:GetPos()
			status:Remove()
			ZSDowned.TrueDeath(owner, dropPos)
			return
		end
		if not status._NextHealthSync or fCurTime >= status._NextHealthSync
		or math.abs((status._LastSyncedHealth or -1) - health) >= 0.5 then
			status._NextHealthSync = fCurTime + 0.1
			status._LastSyncedHealth = health
			status:SetDownedHealth(health)
		end

		-- 同步救援进度到客户端（仅变化时写 DTFloat 2，避免无人救援时每帧写 0）
		local normProgress = ZSDowned.NormalizeProgress(status.RescueProgress)
		if normProgress ~= status._LastSyncedRescueProgress then
			status._LastSyncedRescueProgress = normProgress
			status:SetRescueProgress(normProgress)
		end
	end
end

-- ---------------------------------------------------------------------------
-- 救援读条（发起 / 查找 / 每帧累积与中断）：从主循环与 GM 散点收进 module
-- ---------------------------------------------------------------------------

-- 查找救援者附近可救援的倒地队友
function ZSDowned.FindTargetNear(pl)
	local plpos = pl:GetPos()
	local best
	local bestdist = ZSDowned.RescueRange ^ 2

	for _, other in pairs(team.GetPlayers(TEAM_HUMAN)) do
		if other ~= pl and not other:Alive() and other.ZSDowned and other.ZSDowned:IsValid() then
			local d = other:GetPos():DistToSqr(plpos)
			if d <= bestdist then
				bestdist = d
				best = other
			end
		end
	end

	return best
end

-- 开始救援：按下 E 发起，读条进度由 RescueThink 每帧驱动
function ZSDowned.StartRescue(rescuer, target)
	if not rescuer:IsValid() or not target:IsValid() or not target.ZSDowned or not target.ZSDowned:IsValid() then return end

	local status = target.ZSDowned

	-- 若已有其他救援者，允许接管并重置进度
	if status.Rescuer and status.Rescuer:IsValid() and status.Rescuer ~= rescuer then
		status.RescueProgress = nil
	end

	status.Rescuer = rescuer
	status:SetRescuer(rescuer)
	rescuer.ZSRescuing = target

	-- 通知客户端显示读条
	net.Start(NET_MSG.ZSRESCUE)
		net.WriteEntity(target)
		net.WriteEntity(rescuer)
	net.Broadcast()
end

-- 救援读条逐帧累积（松键/离圈/被救走/死亡中断）
function ZSDowned.RescueThink(pl)
	local target = pl.ZSRescuing
	if not IsValid(target) then
		pl.ZSRescuing = nil
		net.Start(NET_MSG.ZSRESCUE)
			net.WriteEntity(NULL)
			net.WriteEntity(pl)
		net.Broadcast()
		return
	end
	-- 松开 E / 离开范围 / 目标被救走 / 自己死亡 → 中断
	if not pl:KeyDown(IN_USE) or not pl:Alive() or not target.ZSDowned or not target.ZSDowned:IsValid()
	or pl:GetPos():DistToSqr(target:GetPos()) > ZSDowned.RescueRange ^ 2 then
		pl.ZSRescuing = nil
		local st = target.ZSDowned
		if st and st:IsValid() then
			st.RescueProgress = nil
			st.Rescuer = nil
			st:SetRescuer(NULL)
			st:SetRescueProgress(0)
		end

		-- 通知客户端取消救援读条
		net.Start(NET_MSG.ZSRESCUE)
			net.WriteEntity(NULL)
			net.WriteEntity(pl)
		net.Broadcast()
	else
		local st = target.ZSDowned
		if st and st:IsValid() then
			st.RescueProgress = (st.RescueProgress or 0) + FrameTime()
			if st.RescueProgress >= ZSDowned.RescueTime then
				pl.ZSRescuing = nil
				ZSDowned.Revive(target, pl)
			end
		end
	end
end

-- 回合重启时彻底清理倒地残留状态，防止上局保存的武器/倒地次数/自救次数跨回合继承
hook.Add("PreRestartRound", "ZSDowned_RoundReset", function()
	for _, pl in ipairs(player.GetAll()) do
		pl.ZSDownedWeapons = nil
		pl.ZSDownedCount = nil
		pl.ZSRescuing = nil
		pl.ZSSelfRevives = nil
		pl:RemoveStatus("zsdowned", true, true)
	end
end)
