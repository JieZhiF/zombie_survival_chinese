--[[
    铁甲体（Iron Armor）— 僵尸职业

    游戏内位置：第 4 波起解锁的僵尸职业；按 G 展开 3 秒绿色蜂窝护盾，
                护盾期间受到的子弹伤害减半（冷却 20 秒）
    文件位置：
        本文件    gamemode/zombieclasses/ironarmor.lua   职业属性、技能裁决、服务端入口、客户端按键与护盾渲染
        关联      entities/weapons/weapon_zs_ironarmor.lua     职业爪武器（攻击档案 adapter）
                  gamemode/languages/english.lua / chinese_simple.lua   职业名 / 描述 / 操作 / 武器名
                  gamemode/cl_deathnotice.lua    击杀图标注册
    常改：
        生命值              CLASS.Health             L44
        护盾持续 / 冷却      CLASS.IronArmorSkill     L84
        护盾半径            CLASS.IronArmorSkill.radius   L88
        按键                KEY_SKILL                L198
        蜂窝密度 / 镂空      SHIELD_SUBDIV / SHIELD_CELL_HOLE   L220
    区域：
        1 职业属性   2 技能配置与伤害裁决   3 服务端技能
        4 客户端按键   5 蜂窝护盾渲染
]]

-- ============================================================================
-- 1. 职业属性
-- ============================================================================

-- 基础职业：新鲜死者（继承声音、动画、腿部复活等默认行为）
CLASS.Base = "freshdead"
-- 使用本文件指定的模型，而不是阵亡玩家的模型（基类默认 true）
CLASS.UsePreviousModel = false

-- 职业显示名称
CLASS.Name = "Iron Armor"
-- 翻译键名
CLASS.TranslationName = "class_ironarmor"
-- 描述文本键名
CLASS.Description = "description_ironarmor"
-- 控制帮助文本键名
CLASS.Help = "controls_ironarmor"

-- 出现波次：总波数的 4/6，默认 6 波制下即第 4 波解锁
CLASS.Wave = 4 / 6

-- 生命值
CLASS.Health = 280
-- 移动速度（重甲，比新鲜死者慢）
CLASS.Speed = 180
-- 击杀得分
CLASS.Points = CLASS.Health / GM.HumanoidZombiePointRatio

-- 绑定的武器
CLASS.SWEP = "weapon_zs_ironarmor"
-- 使用经典僵尸修复版模型（装甲外观由客户端绿色调制表现）
CLASS.Model = Model("models/player/zombie_classic_hbfix.mdl")
-- 语音音调
CLASS.VoicePitch = 0.6
-- 可嘲讽
CLASS.CanTaunt = true
-- 不可假死（G 键留给护盾技能，不与其他按键语义冲突）
CLASS.CanFeignDeath = false

-- [攻击档案] 攻击数据在本文件声明，武器 weapon_zs_ironarmor 是解析它的薄 adapter
CLASS.Attack = {
	damage = 26,
	delay = 1.15,
	reach = 50,
	size = 5.2,
	force_scale = 1.2,
	sounds = {
		alert = { "npc/zombie/zombie_alert1.wav", 75, 85, 95 },
		idle = { "npc/zombie/zombie_alert1.wav", 75, 85, 95 },
		attack = { "npc/zombie/zo_attack1.wav", 75, 90, 100 },
	},
}

-- ============================================================================
-- 2. 技能配置与伤害裁决
-- ============================================================================

-- 技能参数集中在此，便于数值调整；服务端与客户端共用同一份表
-- duration            护盾持续秒数
-- cooldown            从激活时刻起算的冷却秒数
-- bullet_damage_scale 护盾期间子弹伤害倍率（0.5 = 减半）
-- radius              护盾球半径（世界单位）
CLASS.IronArmorSkill = {
	duration = 3,
	cooldown = 20,
	bullet_damage_scale = 0.5,
	radius = 54,
}

-- 延迟上下文（concommand / hook）里全局 CLASS 已被加载器清空，装载期先捕获
local IRONARMOR_CLASSNAME = CLASS.Name
local IRONARMOR_SKILL = CLASS.IronArmorSkill

local CurTime = CurTime
local IsValid = IsValid
local math_abs = math.abs
local math_ceil = math.ceil
local math_cos = math.cos
local math_floor = math.floor
local math_rad = math.rad
local math_sin = math.sin
local math_sqrt = math.sqrt

--[[
    子弹伤害减半。GM:ScalePlayerDamage 只在子弹伤害时调用职业钩子，
    且本函数返回空值，默认的爆头 ×2 / 腿部 ÷4 仍会照常生效。
]]
---@param pl Player
---@param hitgroup number
---@param dmginfo CTakeDamageInfo
function CLASS:ScalePlayerDamage(pl, hitgroup, dmginfo)
	if pl.IronArmorUntil and pl.IronArmorUntil > CurTime() then
		dmginfo:ScaleDamage(IRONARMOR_SKILL.bullet_damage_scale)
	end
end

-- ============================================================================
-- 3. 服务端技能
-- ============================================================================
if SERVER then
	---@param pl Player
	---@return boolean
	local function IsIronArmor(pl)
		if not IsValid(pl) or not pl:Alive() or pl:Team() ~= TEAM_UNDEAD then
			return false
		end

		local classtab = pl:GetZombieClassTable()
		return classtab ~= nil and classtab.Name == IRONARMOR_CLASSNAME
	end

	---@param pl Player
	---@return boolean
	local function ActivateIronArmor(pl)
		if not IsIronArmor(pl) then return false end

		local curtime = CurTime()
		local readyat = pl.NextIronArmorSkill or 0
		if readyat > curtime then
			pl:CenterNotify(COLOR_RED, translate.ClientFormat(pl, "ironarmor_cooldown", math_ceil(readyat - curtime)))
			return false
		end

		pl.IronArmorUntil = curtime + IRONARMOR_SKILL.duration
		pl.NextIronArmorSkill = curtime + IRONARMOR_SKILL.cooldown
		-- 客户端只读这个 NW 浮点做渲染，结束时间由时间戳自然失效，无需再发一次清零
		pl:SetNWFloat("zs_ironarmor_until", pl.IronArmorUntil)

		pl:EmitSound("weapons/physcannon/physcannon_charge.wav", 75, 120)
		pl:CenterNotify(COLOR_GREEN, translate.ClientGet(pl, "ironarmor_activated"))
		return true
	end

	-- 客户端按键轮询发来的请求；服务端重新校验职业、存活与冷却
	---@param pl Player
	local function OnIronArmorSkillCommand(pl)
		ActivateIronArmor(pl)
	end

	concommand.Add("zs_ironarmor_skill", OnIronArmorSkillCommand)

	-- Shift（备用使用键）在本职业没有动作：护盾固定在 G，不继承基类的假死
	---@param pl Player
	function CLASS:AltUse(pl)
	end

	---@param pl Player
	function CLASS:OnSpawned(pl)
		pl.IronArmorUntil = nil
		pl.NextIronArmorSkill = nil
		pl:SetNWFloat("zs_ironarmor_until", 0)
	end
end

-- 客户端在此处结束
if not CLIENT then return end

-- 击杀图标
CLASS.Icon = "zombiesurvival/killicons/zombie"

---@param pl Player
function CLASS:PrePlayerDraw(pl)
	-- 轻微绿灰色调制，让经典僵尸模型更有“铁甲”质感
	render.SetColorModulation(0.66, 0.9, 0.72)
end

---@param pl Player
function CLASS:PostPlayerDraw(pl)
	render.SetColorModulation(1, 1, 1)
end

-- ============================================================================
-- 4. 客户端按键
-- ============================================================================

-- G 键在 GMod 默认配置里没有绑定，直接轮询物理按键，不依赖玩家改 bind
local KEY_SKILL = KEY_G
local keyHeld = false

---@return boolean
local function IsLocalIronArmor()
	local pl = LocalPlayer()
	if not IsValid(pl) or not pl:Alive() or pl:Team() ~= TEAM_UNDEAD then
		return false
	end

	local classtab = pl:GetZombieClassTable()
	return classtab ~= nil and classtab.Name == IRONARMOR_CLASSNAME
end

-- ============================================================================
-- 5. 蜂窝护盾渲染
-- ============================================================================

local math_pi = math.pi

-- 网格细分：二十面体每个面细分成 n×n，取其对偶得到 (10n²+2) 个格子，
-- 六边形彼此共边、严丝合缝地铺满整个球面（其中 12 个是五边形）
local SHIELD_SUBDIV = 7
-- 格子中间的镂空比例：1 = 没有镂空，越小格子中间越透
local SHIELD_CELL_HOLE = 0.8
-- 格心亮度：格心压暗、格边最亮，蜂窝的绿色线条由此而来
local SHIELD_CENTER_BRIGHT = 0.06
-- 格边亮度
local SHIELD_EDGE_BRIGHT = 1
-- 镜头在护盾内部（自己第一人称）时的亮度系数：压暗才不会糊住视野
local SHIELD_INSIDE_SCALE = 0.5
-- 轮廓亮度：正对镜头的格子压暗、靠近轮廓的格子发亮，这是“球”的主要视觉线索
local SHIELD_RIM_MIN = 0.6
local SHIELD_RIM_POWER = 1.2

-- 护盾发光色（加色混合，亮度由顶点色给）
local SHIELD_EDGE_R = 40
local SHIELD_EDGE_G = 255
local SHIELD_EDGE_B = 125

local matShield
local shieldCells
local shieldCellCount = 0

local mesh_Begin = mesh.Begin
local mesh_End = mesh.End
local mesh_Position = mesh.Position
local mesh_Color = mesh.Color
local mesh_AdvanceVertex = mesh.AdvanceVertex
local render_SetMaterial = render.SetMaterial
local render_SetColorMaterial = render.SetColorMaterial
local render_DrawSphere = render.DrawSphere
local player_GetAll = player.GetAll
local Vector = Vector
local Color = Color

-- 护盾体积光颜色（固定值，避免每帧新建 Color 对象）
local SHIELD_VOLUME_COLOR = Color(20, 120, 55, 10)

-- 复用的位置向量：mesh.Position 会立即拷走数值，不必每顶点新建
local shieldPos = Vector(0, 0, 0)

--[[
    测地球 + 对偶：先把二十面体每个面细分成 n×n 的小三角形，再对每个顶点
    取相邻三角形的重心，按角度排成一圈——这一圈就是一颗六边形（二十面体
    原顶点处是五边形）。相邻格子共用同一批重心点，因此格子之间没有缝隙。
]]
---@return table
local function BuildShieldCells()
	local n = SHIELD_SUBDIV
	local icoT = (1 + math_sqrt(5)) / 2

	local icoVerts = {
		{ -1, icoT, 0 }, { 1, icoT, 0 }, { -1, -icoT, 0 }, { 1, -icoT, 0 },
		{ 0, -1, icoT }, { 0, 1, icoT }, { 0, -1, -icoT }, { 0, 1, -icoT },
		{ icoT, 0, -1 }, { icoT, 0, 1 }, { -icoT, 0, -1 }, { -icoT, 0, 1 },
	}
	local icoFaces = {
		{ 1, 12, 6 }, { 1, 6, 2 }, { 1, 2, 8 }, { 1, 8, 11 }, { 1, 11, 12 },
		{ 2, 6, 10 }, { 6, 12, 5 }, { 12, 11, 3 }, { 11, 8, 7 }, { 8, 2, 9 },
		{ 4, 10, 5 }, { 4, 5, 3 }, { 4, 3, 7 }, { 4, 7, 9 }, { 4, 9, 10 },
		{ 5, 10, 6 }, { 3, 5, 12 }, { 7, 3, 11 }, { 9, 7, 8 }, { 10, 9, 2 },
	}

	local verts = {}
	local lookup = {}
	local function AddPoint(x, y, z)
		local len = math_sqrt(x * x + y * y + z * z)
		x, y, z = x / len, y / len, z / len
		local key = string.format("%.4f_%.4f_%.4f", x, y, z)
		local id = lookup[key]
		if id then return id end

		id = #verts + 1
		verts[id] = { x, y, z }
		lookup[key] = id
		return id
	end

	-- 每个面细分成 n×n 个小三角形
	local tris = {}
	for f = 1, #icoFaces do
		local A = icoVerts[icoFaces[f][1]]
		local B = icoVerts[icoFaces[f][2]]
		local C = icoVerts[icoFaces[f][3]]

		local grid = {}
		for i = 0, n do
			grid[i] = {}
			for j = 0, n - i do
				local k = n - i - j
				grid[i][j] = AddPoint(
					A[1] * i + B[1] * j + C[1] * k,
					A[2] * i + B[2] * j + C[2] * k,
					A[3] * i + B[3] * j + C[3] * k)
			end
		end

		for i = 0, n - 1 do
			for j = 0, n - 1 - i do
				local p1 = grid[i][j]
				local p2 = grid[i + 1][j]
				local p3 = grid[i][j + 1]

				tris[#tris + 1] = { p1, p2, p3 }
				if i + j <= n - 2 then
					tris[#tris + 1] = { p2, grid[i + 1][j + 1], p3 }
				end
			end
		end
	end

	-- 测地球自身的顶点数；对偶点只作为多边形角点，不参与建格子
	local geoCount = #verts

	-- 收集每个顶点相邻三角形的重心（对偶点）
	local around = {}
	for i = 1, geoCount do
		around[i] = {}
	end

	for t = 1, #tris do
		local a, b, c = tris[t][1], tris[t][2], tris[t][3]
		local A, B, C = verts[a], verts[b], verts[c]
		local cen = AddPoint(
			(A[1] + B[1] + C[1]) / 3,
			(A[2] + B[2] + C[2]) / 3,
			(A[3] + B[3] + C[3]) / 3)

		around[a][#around[a] + 1] = cen
		around[b][#around[b] + 1] = cen
		around[c][#around[c] + 1] = cen
	end

	-- 每个顶点 → 一圈对偶点排成的多边形
	local cells = {}

	for v = 1, geoCount do
		local nrm = verts[v]
		local list = around[v]
		local count = #list

		-- 切平面基向量
		local upx, upy, upz = 0, 0, 1
		if math_abs(nrm[3]) > 0.9 then
			upx, upy, upz = 1, 0, 0
		end

		local tx = upy * nrm[3] - upz * nrm[2]
		local ty = upz * nrm[1] - upx * nrm[3]
		local tz = upx * nrm[2] - upy * nrm[1]
		local tlen = math_sqrt(tx * tx + ty * ty + tz * tz)
		tx, ty, tz = tx / tlen, ty / tlen, tz / tlen

		local bx = nrm[2] * tz - nrm[3] * ty
		local by = nrm[3] * tx - nrm[1] * tz
		local bz = nrm[1] * ty - nrm[2] * tx

		local order = {}
		for i = 1, count do
			local p = verts[list[i]]
			local dx = p[1] - nrm[1]
			local dy = p[2] - nrm[2]
			local dz = p[3] - nrm[3]

			order[i] = {
				math.atan2(dx * bx + dy * by + dz * bz, dx * tx + dy * ty + dz * tz),
				list[i],
			}
		end
		table.sort(order, function(a, b) return a[1] < b[1] end)

		local cell = { nrm[1], nrm[2], nrm[3], count }
		for i = 1, count do
			local p = verts[order[i][2]]

			-- 外圈：相邻格子的公共角点
			cell[#cell + 1] = p[1]
			cell[#cell + 1] = p[2]
			cell[#cell + 1] = p[3]

			-- 内圈：朝格心收一圈，中间留空，蜂窝才是线而不是实心片
			local ix = nrm[1] + (p[1] - nrm[1]) * SHIELD_CELL_HOLE
			local iy = nrm[2] + (p[2] - nrm[2]) * SHIELD_CELL_HOLE
			local iz = nrm[3] + (p[3] - nrm[3]) * SHIELD_CELL_HOLE
			local ilen = math_sqrt(ix * ix + iy * iy + iz * iz)

			cell[#cell + 1] = ix / ilen
			cell[#cell + 1] = iy / ilen
			cell[#cell + 1] = iz / ilen
		end

		cells[#cells + 1] = cell
	end

	return cells
end

--[[
    蜂窝护盾材质：只用顶点色，不需要纹理渲染目标，创建一次复用。
]]
---@return Material|nil
local function CreateShieldMaterial()
	return CreateMaterial("zs_ironarmor_hexglow", "UnlitGeneric", {
		["$basetexture"] = "white",
		["$vertexcolor"] = "1",
		["$vertexalpha"] = "1",
		["$additive"] = "1",
		["$nocull"] = "1",
		["$nolod"] = "1",
	})
end

local function EnsureShieldMaterial()
	if matShield then return end

	if not shieldCells then
		shieldCells = BuildShieldCells()
		shieldCellCount = #shieldCells
	end

	matShield = CreateShieldMaterial()
end

---@param center Vector
---@param radius number
---@param brightness number
local function DrawShieldCells(center, radius, brightness)
	render_SetMaterial(matShield)

	local campos = EyePos()
	local tcx = campos.x - center.x
	local tcy = campos.y - center.y
	local tcz = campos.z - center.z
	local tlen = math_sqrt(tcx * tcx + tcy * tcy + tcz * tcz)
	if tlen < 0.001 then return end
	tcx, tcy, tcz = tcx / tlen, tcy / tlen, tcz / tlen

	local cells = shieldCells
	local total = shieldCellCount
	local visibleTris = 0
	local i

	-- 只画朝向镜头的半球：背面的格子用加色叠上去会和正面糊成花斑
	for i = 1, total do
		local cell = cells[i]
		if cell[1] * tcx + cell[2] * tcy + cell[3] * tcz > -0.25 then
			visibleTris = visibleTris + cell[4] * 2
		end
	end
	if visibleTris == 0 then return end

	local cx, cy, cz = center.x, center.y, center.z
	local r = SHIELD_EDGE_R * brightness
	local g = SHIELD_EDGE_G * brightness
	local bl = SHIELD_EDGE_B * brightness
	local centerBright = SHIELD_CENTER_BRIGHT
	local edgeBright = SHIELD_EDGE_BRIGHT
	local rimMin = SHIELD_RIM_MIN
	local rimPower = SHIELD_RIM_POWER

	---@param dirx number
	---@param diry number
	---@param dirz number
	---@param base number
	local function emit(dirx, diry, dirz, base)
		-- 菲涅尔：正对镜头的方向压暗，切向（轮廓处）最亮
		local rim = 1 - math_abs(dirx * tcx + diry * tcy + dirz * tcz)
		local k = (rimMin + (1 - rimMin) * rim ^ rimPower) * base
		shieldPos.x = cx + dirx * radius
		shieldPos.y = cy + diry * radius
		shieldPos.z = cz + dirz * radius
		mesh_Position(shieldPos)
		mesh_Color(r * k, g * k, bl * k, 255)
		mesh_AdvanceVertex()
	end

	mesh_Begin(MATERIAL_TRIANGLES, visibleTris)
	for i = 1, total do
		local cell = cells[i]
		if cell[1] * tcx + cell[2] * tcy + cell[3] * tcz > -0.25 then
			local count = cell[4]
			for k = 1, count do
				local a1 = 5 + (k - 1) * 6
				local a2 = 5 + (k % count) * 6
				local b1 = a1 + 3
				local b2 = a2 + 3

				emit(cell[a1], cell[a1 + 1], cell[a1 + 2], edgeBright)
				emit(cell[b1], cell[b1 + 1], cell[b1 + 2], centerBright)
				emit(cell[b2], cell[b2 + 1], cell[b2 + 2], centerBright)

				emit(cell[a1], cell[a1 + 1], cell[a1 + 2], edgeBright)
				emit(cell[b2], cell[b2 + 1], cell[b2 + 2], centerBright)
				emit(cell[a2], cell[a2 + 1], cell[a2 + 2], edgeBright)
			end
		end
	end
	mesh_End()
end

-- 取角色身体中心：优先用脊柱骨骼（模型的实际中心），取不到再退回归一化碰撞盒中心
local SPINE_BONES = {
	"ValveBiped.Bip01_Spine2",
	"ValveBiped.Bip01_Spine1",
	"ValveBiped.Bip01_Spine",
	"ValveBiped.Bip01_Pelvis",
}
local shieldBoneCache = {}

---@param pl Player
---@return Vector
local function GetShieldCenter(pl)
	local model = pl:GetModel()
	local cache = shieldBoneCache[pl]
	if not cache or cache.model ~= model then
		local bone
		for i = 1, #SPINE_BONES do
			bone = pl:LookupBone(SPINE_BONES[i])
			if bone then break end
		end

		cache = { model = model, bone = bone }
		shieldBoneCache[pl] = cache
	end

	if cache.bone then
		local pos = pl:GetBonePosition(cache.bone)
		if pos then return pos end
	end

	return pl:WorldSpaceCenter()
end

---@param pl Player
---@param shieldEndTime number
---@param curtime number
local function DrawHoneycombShield(pl, shieldEndTime, curtime)
	local remaining = shieldEndTime - curtime
	local radius = IRONARMOR_SKILL.radius + math_sin(curtime * 7) * 1.5
	local brightness = 0.5 + math_abs(math_sin(curtime * 5)) * 0.3

	-- 最后 0.4 秒淡出，避免护盾瞬间消失
	if remaining < 0.4 then
		brightness = brightness * (remaining / 0.4)
	end

	local center = GetShieldCenter(pl)

	-- 自己第一人称时镜头就在护盾里，压暗一层，免得整个屏幕糊成绿色
	if EyePos():Distance(center) < radius then
		brightness = brightness * SHIELD_INSIDE_SCALE
	end

	-- 极淡的绿色体积光，让蜂窝有“包裹住身体”的观感
	render_SetColorMaterial()
	render_DrawSphere(center, radius - 2, 18, 18, SHIELD_VOLUME_COLOR)

	DrawShieldCells(center, radius, brightness)
end

---@param bDrawingDepth boolean
---@param bDrawingSkybox boolean
local function RenderIronArmorShields(bDrawingDepth, bDrawingSkybox)
	if bDrawingDepth or bDrawingSkybox then return end

	-- 纹理在渲染钩子里懒创建，保证 RT 生成时渲染上下文一定有效
	if not matShield then
		EnsureShieldMaterial()
		if not matShield then return end
	end

	local curtime = CurTime()
	local players = player_GetAll()
	for i = 1, #players do
		local pl = players[i]
		local shieldEndTime = pl:GetNWFloat("zs_ironarmor_until", 0)
		if shieldEndTime > curtime and pl:Alive() then
			DrawHoneycombShield(pl, shieldEndTime, curtime)
		end
	end
end

local function PollIronArmorSkillKey()
	local uiVisible = gui.IsGameUIVisible() or vgui.GetKeyboardFocus() ~= nil
	local down = not uiVisible and input.IsKeyDown(KEY_SKILL)
	if down then
		if not keyHeld then
			keyHeld = true
			if IsLocalIronArmor() then
				RunConsoleCommand("zs_ironarmor_skill")
			end
		end
	else
		keyHeld = false
	end
end

-- 进服后的第一帧 HUD 里预生成护盾纹理，避免第一次开技能时卡顿
hook.Add("HUDPaint", "ZS_IronArmorShieldInit", EnsureShieldMaterial)
hook.Add("Think", "ZS_IronArmorSkillKey", PollIronArmorSkillKey)
hook.Add("PostDrawTranslucentRenderables", "ZS_IronArmorShield", RenderIronArmorShields)
