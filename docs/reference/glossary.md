# 术语表

项目里混着英文标识符、中文注释和几个自造词。这页只解释「读代码时会撞见、但字面猜不出」的词；命名、注释等规则以仓库根目录的 `SPEC.md` 为准。

| 术语 | 含义 | 代码位置 | 容易混淆 |
| --- | --- | --- | --- |
| **ZSDowned** | PvE 人类倒地系统的 module 命名空间：参数、状态迁移、读接口都挂在它下面 | [`sh_downed.lua`][sh_downed]、[`sv_downed.lua`][sv_downed] | 不是僵尸的 `status_revive`；`init.lua` 里的 `GM:EnterZSDowned` 只是薄委托 |
| **status_zsdowned** | 倒地状态的 DT 同步实体，只存虚血/上限/次数/救援者/读条 | `entities/entities/status_zsdowned/` | 规则不在实体里，别把参数写进 DT |
| **remantle** | 武器的「改造分支」体系：同一把枪的多种变体（`_r1`/`_r2`），按品质档位解锁 | [`sh_weaponquality.lua`][quality] `GM:AddNewRemantleBranch` | 和「品质升级」共用一套表，但不是同一个动作 |
| **quality / 品质** | 武器品质等级与修饰器（伤害/弹匣等加权） | [`sh_weaponquality.lua`][quality] `GM.WeaponQualityModifiers` | 品质影响数值；remantle 换分支 |
| **worth** | 商店/点数菜单入口 | [`cl_init.lua`][cl_init] `GM:OpenWorth` | 与军械库 `OpenArsenalMenu` 是两个面板，共用物品信息查看器 |
| **arsenal / 军械库** | 武器购买与预览面板 | [`vgui/parsenal.lua`][parsenal] `GM:OpenArsenalMenu` | 不是 `pworth`；caliber/库存逻辑在共享表里 |
| **trinket / 饰品** | 背包里可装备的被动道具，物品 ID 前缀 `trinket_` | [`skillweb/sh_skillweb.lua`][trinket] `meta:HasTrinket`；[`sv_components.lua`][components] `GM.StarterTrinkets` | 「饰品」≠「技能」：`HasTrinket` 查库存物品，`IsSkillActive` 查技能激活 |
| **SCK** | `swep_construction_kit`：视模/世界模挂件的运行时与编辑器 | `entities/weapons/swep_construction_kit/` | 基类里是 `VElements` / `WElementsFromView`，不是 SCK 本体 |
| **狙击镜 / Scoped** | 开镜武器：主视角 FOV 深缩放 + 全屏经典遮罩（PIP 画中画已于 2026-11 移除） | [`cl_scope.lua`][cl_scope] + `sh_scope.lua` | 深倍率语义是 FOV 倍率（`IronsightsMultiplier`），不是灵敏度 |
| **ADS** | Aim Down Sights：普通机瞄，主视角 FOV 按倍率除 | [`sh_sighting.lua`][sighting]、[`sh_sights.lua`][sights] | 普通枪不要写 `IronsightsMultiplier`（那是经典狙击遗留语义） |
| **DeathClass** | Boss 变身时保存的原职业；死亡后重生回原职业 | [`init.lua`][init] 变身段 | 不是「死亡后变成的职业」，方向相反 |
| **NET_MSG** | 网络消息名常量表，字符串统一 `zs_` 前缀 | [`net_messages.lua`][netmsg] | 名字是常量键，实际发送用 `NET_MSG.XXX` |
| **scrap / 废料** | 拆解武器返还的货币性资源 | [`sh_weaponquality.lua`][quality] `GM:GetDismantleScrap` | 与点数（points）不是同一种货币 |
| **波次 / intermission** | 一波僵尸的清场与波间准备期；波间会触发自动救起 | [`init.lua`][init] `SetWaveStart` / `AutoReviveDowned` | `wave == 0` 是准备阶段，不是第一波 |

## 读法建议

- 看到 `GM:XXX` 先判断它是**入口**还是**薄委托**：倒地与武器基类都改成了 module，`init.lua` / `sh_shoot.lua` 里只剩转发。
- 看到 `status_*` 先分清是「玩家 buff/debuff」还是「同步 adapter」：`status_zsdowned` 属于后者。
- 看到 `_r1` / `_r2` / `_boss` / `_ex` 后缀，先回武器文件确认是 remantle 分支还是独立武器实体。

[sh_downed]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_downed.lua
[sv_downed]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sv_downed.lua
[quality]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/sh_weaponquality.lua#L160
[cl_init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/cl_init.lua#L2689
[parsenal]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/vgui/parsenal.lua#L973
[trinket]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/skillweb/sh_skillweb.lua#L132
[components]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/inventory/server/sv_components.lua#L9
[cl_scope]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/cl_scope.lua
[sighting]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_sighting.lua
[sights]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/entities/weapons/weapon_zs_base/sh_sights.lua
[init]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/init.lua
[netmsg]: https://github.com/JieZhiF/zombie_survival_modified_edition/blob/main/gamemodes/zombiesurvival/gamemode/net_messages.lua
