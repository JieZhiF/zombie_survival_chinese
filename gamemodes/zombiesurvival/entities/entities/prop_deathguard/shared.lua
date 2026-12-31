--[[
    死神装甲骷髅兵

    游戏内位置：死神按 G 后在身边从地下爬出；左手铁包木盾（木芯+铁边铁箍）、右手单手剑、眼睛发光
    文件位置：
        本文件    entities/entities/prop_deathguard/shared.lua
        关联      prop_deathguard/init.lua     出土、AI、近战
                  prop_deathguard/cl_init.lua  盾剑附件、发光眼
                  entities/weapons/weapon_zs_deathscythe.lua  G 键召唤入口
    常改：
        生命      ENT.GuardHealth     L20
        近战伤害  ENT.MeleeDamage     L22
    区域：
        1 定义
]]

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Death Guard"
ENT.Spawnable = false
ENT.AdminOnly = true

ENT.GuardHealth = 450
ENT.MeleeDamage = 18
ENT.MeleeRange = 70
ENT.MoveSpeed = 145
ENT.RiseTime = 1.35
ENT.RiseDepth = 58
