<script setup lang="ts">
const faqItems = [
  {
    category: '商店与装备',
    title: '按 F2 为什么打不开开局商店（Worth），直接进了军械库？',
    body: '开局商店（Worth）仅在第 0 波准备阶段且尚未结账时可用。进入第 1 波后，按 F2 会自动切换为军械库（点数/废料商店）。',
    link: '/player/equipment',
    linkLabel: '查看商店与资源区别'
  },
  {
    category: '商店与装备',
    title: '为什么在军械库点购买提示距离不够或买不了？',
    body: '用点数购买必须站在军火箱附近，用废料购买必须站在重构台附近；此外高阶装备会受当前波次（Tier）、技能前置或全服库存上限限制。',
    link: '/player/equipment',
    linkLabel: '查看购买条件'
  },
  {
    category: '商店与装备',
    title: '为什么新买的枪弹药不是满的？',
    body: '部分武器默认启用「购买时空备弹」规则，购买时只含当前弹匣子弹，需要在商店滑动弹药倍数条另行补弹。',
    link: '/player/equipment',
    linkLabel: '查看弹药购买说明'
  },
  {
    category: '商店与装备',
    title: '武器配件改造在哪里打开？升级武器后配件会丢吗？',
    body: '靠近武器重组机按 E 打开重组界面，切到「武器改造」标签页即可。改造方案会自动保存预设，品质升级或重新拿到同款枪会自动延续配件。',
    link: '/player/equipment',
    linkLabel: '查看 3D 配件改造'
  },
  {
    category: '倒地与生存',
    title: '为什么有时被击倒进入倒地，有时却直接变僵尸了？',
    body: '只有被僵尸攻击致死且本局倒地次数未超上限（默认 3 次）才会倒地；摔死、自爆等环境伤害，或倒地次数用完，都会直接变僵尸。',
    link: '/player/survival',
    linkLabel: '查看完整倒地规则'
  },
  {
    category: '倒地与生存',
    title: '倒地了怎么自救？自救次数从哪来？',
    body: '在波次中通过点数商店购买自救道具即可增加自救次数。倒地后按 R 键或在聊天框输入 !selfrevive 就能立即起身。',
    command: '!selfrevive',
    link: '/player/survival',
    linkLabel: '查看三种复活方式'
  },
  {
    category: '倒地与生存',
    title: '看不到隔墙倒地的队友怎么办？',
    body: '在控制台将倒地标记设为穿墙模式（2），即可隔墙看到倒地队友的位置并及时去按 E 救援。',
    command: 'zs_downmarker 2',
    link: '/player/survival',
    linkLabel: '查看标记模式说明'
  },
  {
    category: '技能与职业',
    title: '在 F3 技能树里花点解锁了技能，为什么进局没效果？',
    body: '解锁只代表你拥有了这个节点，并不自动等于启用。再点一次已解锁节点确保它处于「激活」状态，效果才会生效。',
    link: '/player/progression',
    linkLabel: '查看技能解锁与激活'
  },
  {
    category: '技能与职业',
    title: '想重新分配技能点怎么洗点？为什么点不了重置？',
    body: '重置技能树需要角色等级 ≥ 10 级，且距离上次重置超过 1 小时冷却；重置会退还全部已花费技能点。',
    link: '/player/progression',
    linkLabel: '查看洗点与转生规则'
  },
  {
    category: '技能与职业',
    title: '当僵尸按 F3 换了新职业，为什么没有立刻变身？',
    body: '普通僵尸职业点选后只记录为下次重生职业，死亡复活后才会生效；BOSS 分类则是预约你下一次被系统选为 Boss 时的职业。',
    link: '/player/progression',
    linkLabel: '查看僵尸职业生效规则'
  },
  {
    category: '准星与外观',
    title: '导入别人的准星分享码提示无效怎么办？',
    body: '当前版本只接受 ZSXH-2 开头、总长 78 字符的分享码，粘贴时请确保首尾没漏字符，且不是已废弃的旧版本（ZSXH-1）代码。',
    link: '/player/customize',
    linkLabel: '查看 CS2 准星与分享码'
  },
  {
    category: '准星与外观',
    title: '开了屏蔽名片为什么自己的名片还在显示？',
    body: '这是正常设计：zs_hide_namecards 仅对你画面中「其他玩家」的名片生效，方便你专注于计分板信息，同时不影响你自己展示名片。',
    command: 'zs_hide_namecards 1',
    link: '/player/customize',
    linkLabel: '查看名片系统说明'
  }
]
</script>

# 常见问题与玩家术语

输入关键词或按分类筛选，快速定位你在对局中遇到的疑问。

## 高频问题速查

<QuickFilterList
  :items="faqItems"
  placeholder="输入关键词筛选（如 F2、倒地、技能、准星、废料、名片）"
/>

## 玩家常用术语通俗对照

| 术语 | 玩家视角理解 |
| --- | --- |
| **Worth（开局商店）** | 第 0 波准备期免费花初始预算挑起步装备的商店 |
| **军械库（Arsenal）** | 波次开始后，靠近军火箱按 F2 花点数买枪和弹药的商店 |
| **重构台 / 重组机** | 用于拆解换废料、用废料购物、武器品质升级与 3D 配件改造的设备 |
| **废料（Scrap）** | 拆解不需要的武器返还的独立资源，在重构台消费 |
| **饰品（Trinket）** | 放在背包里的被动增益道具，与 F3 技能树分开计算 |
| **改造分支（Remantle）** | 同一把枪在达到特定品质后可切换的进阶变体 |
| **波间期（Intermission）** | 一波僵尸全部清完后、下一波开始前的喘息期，倒地人类会自动起身 |
