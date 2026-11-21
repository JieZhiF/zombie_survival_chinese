--[[
    铁甲体爪武器（Iron Armor Claws）

    游戏内位置：铁甲体僵尸的主武器；左键爪击，右键尖叫
    文件位置：
        本文件    entities/weapons/weapon_zs_ironarmor.lua   职业爪武器（攻击档案 adapter）
        关联      gamemode/zombieclasses/ironarmor.lua        职业属性与 CLASS.Attack 攻击档案
                  entities/weapons/weapon_zs_zombie/         僵尸爪基座与攻击档案解析
    常改：
        攻击数值    gamemode/zombieclasses/ironarmor.lua 的 CLASS.Attack（伤害/攻速/音效都在那里）
    区域：
        1 继承与显示名
]]
AddCSLuaFile()

-- 继承僵尸爪基座
SWEP.Base = "weapon_zs_zombie"

-- 武器显示名称（由语言文件提供）
SWEP.PrintName = ""..translate.Get("weapon_zs_ironarmor")

-- 声明攻击数据从持有者职业的 CLASS.Attack 解析（基座 adapter 只对带此标记的武器生效）
SWEP.AttackFromClass = true
