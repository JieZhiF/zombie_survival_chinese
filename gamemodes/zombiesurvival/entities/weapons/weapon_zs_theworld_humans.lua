AddCSLuaFile()

SWEP.Base = "weapon_zs_t_doomorgan"
--weapon_zs_theworld_humans
SWEP.PrintName = ""..translate.Get("weapon_zs_theworld_humans")
SWEP.Description = "左键使用后,召唤白金之星替身，然后发动时停."

SWEP.Undroppable = true
SWEP.NoPickupNotification = true
SWEP.NoDismantle = true
SWEP.NoGlassWeapons = true

local STOP_DURATION = 5

function SWEP:PrimaryAttack()
    if not self:CanPrimaryAttack() then return end
    self:SetNextPrimaryFire(CurTime() + 120)

    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:IsPlayer() then return end

    if SERVER then
        -- 音效
        owner:EmitSound("weapons/bugbait/bugbait_squeeze3.wav", 70, 70)
        owner:EmitSound("physics/flesh/flesh_squishy_impact_hard3.wav", 65, 135, 1, CHAN_AUTO)

        -- 清除负面状态
        local statuses = {"enfeeble", "slow", "dimvision", "frost"}
        for _, status in pairs(statuses) do
            if owner:GetStatus(status) then
                owner:RemoveStatus(status)
            end
        end

        -- 广播提示 + 灰屏
        net.Start(NET_MSG.PLATINUM_STAR_WORLD)
        net.WriteEntity(owner)
        net.Broadcast()

        local instanceId = "TheWorldHumans_" .. owner:EntIndex() .. "_" .. math.floor(CurTime() * 1000)
        local frozenTargets = {}

        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) and ply ~= owner and ply:Team() ~= TEAM_SURVIVORS then
                ply.FrozenByTheWorldHumans = true
                ply.TheWorldHumansDamageBuffer = {}
                if not ply:IsFlagSet(FL_FROZEN) then
                    ply.TheWorldHumansAppliedFreeze = true
                    ply:Freeze(true)
                end
                frozenTargets[#frozenTargets + 1] = ply

                if not ply:IsBot() then
                    -- 发送屏幕变灰指令
                    net.Start(NET_MSG.THEWORLD_SCREENFX)
                    net.Send(ply)
                end
            end
        end

        -- 拦截伤害：独立钩子名与独立缓存字段，避免与 weapon_zs_t_theworld 冲突
        hook.Add("EntityTakeDamage", instanceId, function(target, dmginfo)
            if not target:IsPlayer() then return end

            local attacker = dmginfo:GetAttacker()
            if not IsValid(attacker) or not attacker:IsPlayer() then return end

            if target.FrozenByTheWorldHumans then
                if attacker:Team() == TEAM_SURVIVORS then
                    target.TheWorldHumansDamageBuffer = target.TheWorldHumansDamageBuffer or {}
                    table.insert(target.TheWorldHumansDamageBuffer, {
                        amount = dmginfo:GetDamage(),
                        attacker = attacker,
                        inflictor = dmginfo:GetInflictor(),
                        dmgtype = dmginfo:GetDamageType()
                    })
                end

                return true -- 阻止伤害立即生效
            end
        end)

        -- 解除冻结 & 伤害结算
        timer.Simple(STOP_DURATION, function()
            hook.Remove("EntityTakeDamage", instanceId)

            local fallbackAttacker = IsValid(owner) and owner or game.GetWorld()
            local fallbackInflictor = IsValid(self) and self or fallbackAttacker

            for _, ply in ipairs(frozenTargets) do
                if IsValid(ply) then
                    if ply.FrozenByTheWorldHumans then
                        ply.FrozenByTheWorldHumans = nil
                        local appliedFreeze = ply.TheWorldHumansAppliedFreeze
                        ply.TheWorldHumansAppliedFreeze = nil
                        if appliedFreeze and not ply.FrozenByTheWorldT then
                            ply:Freeze(false)
                        end

                        -- 结算缓存在其身上的伤害
                        local buf = ply.TheWorldHumansDamageBuffer
                        ply.TheWorldHumansDamageBuffer = nil
                        if buf then
                            for _, dmg in ipairs(buf) do
                                local dmginfo = DamageInfo()
                                dmginfo:SetDamage(dmg.amount)
                                dmginfo:SetAttacker(IsValid(dmg.attacker) and dmg.attacker or fallbackAttacker)
                                dmginfo:SetInflictor(IsValid(dmg.inflictor) and dmg.inflictor or fallbackInflictor)
                                dmginfo:SetDamageType(dmg.dmgtype or DMG_GENERIC)
                                ply:TakeDamageInfo(dmginfo)
                            end
                        end
                    end

                    -- 通知客户端恢复屏幕颜色
                    if not ply:IsBot() then
                        net.Start(NET_MSG.THEWORLD_ENDFX)
                        net.Send(ply)
                    end
                end
            end
        end)
    end
end

-- 客户端：聊天提示 + 灰屏 + 恢复
if CLIENT then
    local grayEndTime = 0

    net.Receive(NET_MSG.PLATINUM_STAR_WORLD, function()
        local ply = net.ReadEntity()
        if IsValid(ply) then
            chat.AddText(Color(0, 255, 255), "[时停] ", Color(255, 255, 255), ply:Nick(), " 召唤了白金之星替身。")
            chat.AddText(Color(255, 0, 255), "[时停] ", Color(255, 255, 255), "白金之星发动了 ", Color(255, 255, 0), "The World！")
            chat.AddText(Color(255, 0, 0), "[时停] ", Color(255, 255, 255), "所有人禁止移动和攻击！")
        end
    end)

    net.Receive(NET_MSG.THEWORLD_SCREENFX, function()
        grayEndTime = CurTime() + STOP_DURATION
    end)

    net.Receive(NET_MSG.THEWORLD_ENDFX, function()
        grayEndTime = 0 -- 立即取消灰屏
    end)

    local tTheWorldGrayMod = {
        ["$pp_colour_addr"] = 0,
        ["$pp_colour_addg"] = 0,
        ["$pp_colour_addb"] = 0,
        ["$pp_colour_brightness"] = -0.1,
        ["$pp_colour_contrast"] = 0.6,
        ["$pp_colour_colour"] = 0,
        ["$pp_colour_mulr"] = 0,
        ["$pp_colour_mulg"] = 0,
        ["$pp_colour_mulb"] = 0
    }

    hook.Add("RenderScreenspaceEffects", "TheWorldHumansGrayEffect", function()
        if CurTime() < grayEndTime then
            DrawColorModify(tTheWorldGrayMod)
        end
    end)
else
    -- 服务器网络消息注册统一在 GM:AddNetworkStrings
end
