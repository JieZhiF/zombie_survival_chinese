--[[
    SCK 工作台纯逻辑

    游戏内位置：管理员持有 SWEP Construction Kit 并打开工作台后，导入、合并与 TPIK 预设都走这里
    文件位置：
        本文件    gamemode/sck/sh_sck_studio.lua                         解析、继承合并、派生世界模、TPIK 文本
        关联      entities/weapons/swep_construction_kit/menu/studio.lua  工作台界面，调用本文件
                  gamemode/cl_tpik.lua                                   运行时读取 SWEP.ZSTPIKPose
                  entities/weapons/weapon_zs_base/sh_elements.lua        WElementsFromView 派生规则
    常改：
        解析上限        MAX_SOURCE_BYTES     L28
        TPIK 文本前缀   TPIK_SHARE_PREFIX    L30
    区域：
        1 常量与拷贝   2 源码扫描   3 字面量解析
        4 武器导入     5 合并与预设 6 TPIK 数据
]]

ZSSCKStudio = ZSSCKStudio or {}

local MAX_SOURCE_BYTES = 1536 * 1024
local MAX_DEPTH = 32
local TPIK_SHARE_PREFIX = "ZSTPIK1:"

ZSSCKStudio.MAX_SOURCE_BYTES = MAX_SOURCE_BYTES
ZSSCKStudio.TPIK_SHARE_PREFIX = TPIK_SHARE_PREFIX

-- ============================================================================
-- 1 常量与拷贝
-- ============================================================================

local function is_vec(v)
	return type(v) == "table" and v.x ~= nil and v.p == nil and v.r ~= nil or (type(v) == "userdata" and isvector and isvector(v))
end

local function copy_value(v, depth)
	local t = type(v)
	if t == "table" then
		if depth >= 8 then
			return v
		end
		local out = {}
		for k, sub in pairs(v) do
			out[k] = copy_value(sub, depth + 1)
		end
		return out
	end
	if t == "userdata" and isvector and isvector(v) then
		return Vector(v.x, v.y, v.z)
	end
	if t == "userdata" and isangle and isangle(v) then
		return Angle(v.p, v.y, v.r)
	end
	if t == "table" then
		return v
	end
	return v
end

function ZSSCKStudio.Copy(v)
	return copy_value(v, 1)
end

local function vec(x, y, z)
	if Vector then
		return Vector(x or 0, y or 0, z or 0)
	end
	return { x = x or 0, y = y or 0, z = z or 0 }
end

local function ang(p, y, r)
	if Angle then
		return Angle(p or 0, y or 0, r or 0)
	end
	return { p = p or 0, y = y or 0, r = r or 0 }
end

local function col(r, g, b, a)
	if Color then
		return Color(r or 255, g or 255, b or 255, a or 255)
	end
	return { r = r or 255, g = g or 255, b = b or 255, a = a or 255 }
end

-- ============================================================================
-- 2 源码扫描
-- ============================================================================

local function strip_comments(src)
	local out = {}
	local i = 1
	local n = #src
	while i <= n do
		local c = src:sub(i, i)
		local nxt = src:sub(i + 1, i + 1)
		if c == "-" and nxt == "-" then
			if src:sub(i + 2, i + 3) == "[[" then
				local close = src:find("]]", i + 4, true)
				if not close then
					break
				end
				i = close + 2
			else
				local nl = src:find("\n", i + 2, true)
				if not nl then
					break
				end
				out[#out + 1] = "\n"
				i = nl + 1
			end
		elseif c == "/" and nxt == "*" then
			local close = src:find("*/", i + 2, true)
			if not close then
				break
			end
			i = close + 2
		elseif c == "\"" or c == "'" then
			local quote = c
			out[#out + 1] = c
			i = i + 1
			while i <= n do
				local ch = src:sub(i, i)
				out[#out + 1] = ch
				if ch == "\\" then
					i = i + 1
					if i <= n then
						out[#out + 1] = src:sub(i, i)
					end
				elseif ch == quote then
					break
				end
				i = i + 1
			end
			i = i + 1
		elseif c == "[" and src:sub(i + 1, i + 1) == "[" then
			local close = src:find("]]", i + 2, true)
			if not close then
				out[#out + 1] = src:sub(i)
				break
			end
			out[#out + 1] = src:sub(i, close + 1)
			i = close + 2
		else
			out[#out + 1] = c
			i = i + 1
		end
	end
	return table.concat(out)
end

local function skip_ws(src, i)
	local n = #src
	while i <= n do
		local c = src:sub(i, i)
		if c == " " or c == "\t" or c == "\r" or c == "\n" then
			i = i + 1
		else
			break
		end
	end
	return i
end

local function read_ident(src, i)
	local s, e = src:find("^[%a_][%w_]*", i)
	if not s then
		return nil, i
	end
	return src:sub(s, e), e + 1
end

-- 只收集不在 function 体内的 SWEP.字段 赋值。if CLIENT 里的声明要保留。
function ZSSCKStudio.CollectAssignments(src)
	local found = {}
	local i = 1
	local n = #src
	local func_depth = 0
	local block_stack = {}

	local function push(kind)
		block_stack[#block_stack + 1] = kind
		if kind == "function" then
			func_depth = func_depth + 1
		end
	end

	local function pop()
		local kind = block_stack[#block_stack]
		if not kind then
			return
		end
		block_stack[#block_stack] = nil
		if kind == "function" then
			func_depth = math.max(0, func_depth - 1)
		end
	end

	while i <= n do
		local c = src:sub(i, i)
		if c == "\"" or c == "'" then
			local quote = c
			i = i + 1
			while i <= n do
				local ch = src:sub(i, i)
				if ch == "\\" then
					i = i + 2
				elseif ch == quote then
					i = i + 1
					break
				else
					i = i + 1
				end
			end
		elseif c == "[" and src:sub(i + 1, i + 1) == "[" then
			local close = src:find("]]", i + 2, true)
			i = close and (close + 2) or (n + 1)
		else
			local ident, ni = read_ident(src, i)
			if ident then
				if ident == "function" then
					push("function")
				elseif ident == "if" or ident == "for" or ident == "while" then
					push(ident)
				elseif ident == "repeat" then
					push("repeat")
				elseif ident == "do" then
					-- for/while 的 do 不再额外入栈
					local prev = block_stack[#block_stack]
					if prev ~= "for" and prev ~= "while" then
						push("do")
					end
				elseif ident == "end" then
					pop()
				elseif ident == "until" then
					if block_stack[#block_stack] == "repeat" then
						pop()
					end
				elseif func_depth == 0 and ident == "SWEP" then
					local j = skip_ws(src, ni)
					local field
					if src:sub(j, j) == "." then
						field, j = read_ident(src, skip_ws(src, j + 1))
					elseif src:sub(j, j) == "[" then
						j = skip_ws(src, j + 1)
						local q = src:sub(j, j)
						if q == "\"" or q == "'" then
							local close = src:find(q, j + 1, true)
							if close then
								field = src:sub(j + 1, close - 1)
								j = skip_ws(src, close + 1)
								if src:sub(j, j) == "]" then
									j = j + 1
								end
							end
						end
					end
					if field then
						j = skip_ws(src, j)
						if src:sub(j, j) == "=" and src:sub(j + 1, j + 1) ~= "=" then
							found[#found + 1] = { field = field, value_at = j + 1 }
						end
					end
				end
				i = ni
			else
				i = i + 1
			end
		end
	end

	return found
end

-- ============================================================================
-- 3 字面量解析
-- ============================================================================

local function parse_string(src, i)
	local quote = src:sub(i, i)
	if quote ~= "\"" and quote ~= "'" then
		return nil, i, "expected string"
	end
	i = i + 1
	local buf = {}
	local n = #src
	while i <= n do
		local c = src:sub(i, i)
		if c == "\\" then
			local e = src:sub(i + 1, i + 1)
			local map = { n = "\n", t = "\t", r = "\r", ["\\"] = "\\", ["\""] = "\"", ["'"] = "'" }
			buf[#buf + 1] = map[e] or e
			i = i + 2
		elseif c == quote then
			return table.concat(buf), i + 1
		else
			buf[#buf + 1] = c
			i = i + 1
		end
	end
	return nil, i, "unterminated string"
end

local function parse_number(src, i)
	local s, e = src:find("^[%+%-]?%d+%.?%d*[eE][%+%-]?%d+", i)
	if not s then
		s, e = src:find("^[%+%-]?%d+%.%d+", i)
	end
	if not s then
		s, e = src:find("^[%+%-]?%d+", i)
	end
	if not s then
		s, e = src:find("^[%+%-]?%.%d+", i)
	end
	if not s then
		return nil, i, "expected number"
	end
	local num = tonumber(src:sub(s, e))
	if not num or num ~= num or num == math.huge or num == -math.huge then
		return nil, i, "non-finite number"
	end
	return num, e + 1
end

local parse_value

local function parse_call_args(src, i)
	i = skip_ws(src, i)
	if src:sub(i, i) ~= "(" then
		return nil, i, "expected ("
	end
	i = i + 1
	local args = {}
	while true do
		i = skip_ws(src, i)
		if src:sub(i, i) == ")" then
			return args, i + 1
		end
		local val, ni, err = parse_value(src, i, 1)
		if err then
			return nil, i, err
		end
		args[#args + 1] = val
		i = skip_ws(src, ni)
		local c = src:sub(i, i)
		if c == "," then
			i = i + 1
		elseif c == ")" then
			return args, i + 1
		else
			return nil, i, "expected comma or )"
		end
	end
end

local function parse_table(src, i, depth)
	if depth > MAX_DEPTH then
		return nil, i, "table too deep"
	end
	i = skip_ws(src, i)
	if src:sub(i, i) ~= "{" then
		return nil, i, "expected {"
	end
	i = i + 1
	local tbl = {}
	local array_i = 1
	while true do
		i = skip_ws(src, i)
		local c = src:sub(i, i)
		if c == "}" then
			return tbl, i + 1
		end
		if c == "" then
			return nil, i, "unterminated table"
		end

		local key
		if c == "[" then
			i = skip_ws(src, i + 1)
			local kv, ni, err = parse_value(src, i, depth + 1)
			if err then
				return nil, i, err
			end
			key = kv
			i = skip_ws(src, ni)
			if src:sub(i, i) ~= "]" then
				return nil, i, "expected ]"
			end
			i = skip_ws(src, i + 1)
			if src:sub(i, i) ~= "=" then
				return nil, i, "expected ="
			end
			i = i + 1
		else
			local ident, ni = read_ident(src, i)
			if ident then
				local after = skip_ws(src, ni)
				if src:sub(after, after) == "=" and src:sub(after + 1, after + 1) ~= "=" then
					key = ident
					i = after + 1
				end
			end
		end

		local val, ni, err = parse_value(src, i, depth + 1)
		if err then
			return nil, i, err
		end
		if key ~= nil then
			tbl[key] = val
		else
			tbl[array_i] = val
			array_i = array_i + 1
		end
		i = skip_ws(src, ni)
		c = src:sub(i, i)
		if c == "," or c == ";" then
			i = i + 1
		elseif c ~= "}" then
			return nil, i, "expected comma or }"
		end
	end
end

parse_value = function(src, i, depth)
	i = skip_ws(src, i)
	local c = src:sub(i, i)
	if c == "{" then
		return parse_table(src, i, depth or 1)
	end
	if c == "\"" or c == "'" then
		return parse_string(src, i)
	end
	if c == "-" or c == "+" or c == "." or c:match("%d") then
		return parse_number(src, i)
	end

	local ident, ni = read_ident(src, i)
	if not ident then
		return nil, i, "unsupported value"
	end
	if ident == "true" then
		return true, ni
	end
	if ident == "false" then
		return false, ni
	end
	if ident == "nil" then
		return nil, ni
	end
	if ident == "Vector" or ident == "Angle" or ident == "Color" then
		local args, ai, err = parse_call_args(src, ni)
		if err then
			return nil, ni, err
		end
		if ident == "Vector" then
			return vec(args[1], args[2], args[3]), ai
		end
		if ident == "Angle" then
			return ang(args[1], args[2], args[3]), ai
		end
		return col(args[1], args[2], args[3], args[4]), ai
	end

	-- 非字面量（translate.Get、变量、函数调用）一律跳过，不执行
	return nil, ni, "non-literal"
end

function ZSSCKStudio.ParseLiteral(src, i)
	return parse_value(src, i or 1, 1)
end

-- ============================================================================
-- 4 武器导入
-- ============================================================================

local SCALAR_FIELDS = {
	Base = true,
	ViewModel = true,
	WorldModel = true,
	HoldType = true,
	ViewModelFOV = true,
	ViewModelFlip = true,
	UseHands = true,
	ShowViewModel = true,
	ShowWorldModel = true,
	IronSightsPos = true,
	IronSightsAng = true,
	NoTPIK = true,
	TPIKParentToSpine4 = true,
	TPIKNoLeftHand = true,
	WorldModelMirror = true,
}

local TABLE_FIELDS = {
	VElements = true,
	WElements = true,
	ViewModelBoneMods = true,
	WElementsFromView = true,
	WorldModelOffset = true,
	ZSTPIKPose = true,
}

function ZSSCKStudio.ParseWeaponSource(src)
	if type(src) ~= "string" or src == "" then
		return nil, "empty"
	end
	if #src > MAX_SOURCE_BYTES then
		return nil, "too_large"
	end

	local stripped = strip_comments(src)
	local assigns = ZSSCKStudio.CollectAssignments(stripped)
	local data = { warnings = {} }
	local saw_visual = false

	for _, item in ipairs(assigns) do
		local field = item.field
		if SCALAR_FIELDS[field] or TABLE_FIELDS[field] then
			local val, _, err = parse_value(stripped, item.value_at, 1)
			if err == "non-literal" then
				data.warnings[#data.warnings + 1] = field
			elseif err then
				return nil, field .. ": " .. err
			else
				data[field] = val
				if TABLE_FIELDS[field] or field == "ViewModel" or field == "WorldModel" then
					saw_visual = true
				end
			end
		end
	end

	if stripped:find("wept%.VElements") or stripped:find("wept%.WElements") then
		data.warnings[#data.warnings + 1] = "variant_override"
	end

	data._saw_visual = saw_visual
	return data
end

local function merge_data(dst, src)
	for k, v in pairs(src) do
		if k ~= "warnings" and k ~= "_saw_visual" and k ~= "Base" then
			dst[k] = copy_value(v, 1)
		end
	end
	if src.warnings then
		dst.warnings = dst.warnings or {}
		for _, w in ipairs(src.warnings) do
			dst.warnings[#dst.warnings + 1] = w
		end
	end
	if src.Base then
		dst.Base = src.Base
	end
	return dst
end

-- read_file(path) 返回源码或 nil。path 使用 LUA 相对路径，例如 weapons/weapon_zs_m4.lua
function ZSSCKStudio.ResolveWeaponFiles(class, read_file)
	local paths = {
		"weapons/" .. class .. ".lua",
		"weapons/" .. class .. "/shared.lua",
		"weapons/" .. class .. "/cl_init.lua",
		"weapons/" .. class .. "/init.lua",
	}
	local chunks = {}
	for _, path in ipairs(paths) do
		local src = read_file(path)
		if type(src) == "string" and src ~= "" then
			chunks[#chunks + 1] = { path = path, src = src }
		end
	end
	return chunks
end

function ZSSCKStudio.ImportFromSources(class, read_file)
	local visited = {}
	local chain = {}

	local function walk(name, depth)
		if depth > 8 or visited[name] then
			return
		end
		visited[name] = true
		local chunks = ZSSCKStudio.ResolveWeaponFiles(name, read_file)
		local merged = { warnings = {} }
		local base
		for _, chunk in ipairs(chunks) do
			local parsed, err = ZSSCKStudio.ParseWeaponSource(chunk.src)
			if not parsed then
				merged.warnings[#merged.warnings + 1] = chunk.path .. ":" .. tostring(err)
			else
				merge_data(merged, parsed)
				if parsed.Base then
					base = parsed.Base
				end
			end
		end
		if base and base ~= name then
			walk(base, depth + 1)
		end
		chain[#chain + 1] = { class = name, data = merged, files = chunks }
	end

	walk(class, 1)

	-- walk 先写入基类再写入子类；按这个顺序覆盖，子类字段优先
	local out = { class = class, warnings = {}, files = {} }
	for i = 1, #chain do
		local node = chain[i]
		merge_data(out, node.data)
		for _, chunk in ipairs(node.files) do
			out.files[#out.files + 1] = chunk.path
		end
	end
	out.BaseChain = {}
	for i = 1, #chain do
		out.BaseChain[#out.BaseChain + 1] = chain[i].class
	end

	ZSSCKStudio.FinalizeImport(out)
	return out
end

local function skip_set(skip)
	if type(skip) ~= "table" then
		return nil
	end
	local set = {}
	for k, v in pairs(skip) do
		if type(k) == "number" then
			set[v] = true
		elseif v then
			set[k] = true
		end
	end
	return set
end

local function derive_welements(view, spec)
	local skip = skip_set(spec.Skip)
	if ZSKit and ZSKit.DeriveWElements then
		local normalized = {}
		for k, v in pairs(spec) do
			normalized[k] = v
		end
		normalized.Skip = skip
		return ZSKit.DeriveWElements(view, normalized)
	end
	local out = {}
	local bone_rule = spec.Bone
	for name, elem in pairs(view) do
		if not (skip and skip[name]) then
			local dst = copy_value(elem, 1)
			local over = spec[name]
			if type(over) == "table" then
				for k, v in pairs(over) do
					dst[k] = copy_value(v, 1)
				end
			end
			if not (type(over) == "table" and over.bone) and bone_rule then
				dst.bone = bone_rule
			end
			out[name] = dst
		end
	end
	return out
end

function ZSSCKStudio.FinalizeImport(data)
	data.warnings = data.warnings or {}
	if (not data.WElements or not next(data.WElements)) and data.VElements and data.WElementsFromView then
		data.WElements = derive_welements(data.VElements, data.WElementsFromView)
		data.derivedWorld = true
	end
	local has_elements = (data.VElements and next(data.VElements) ~= nil) or (data.WElements and next(data.WElements) ~= nil)
	local has_model = type(data.ViewModel) == "string" or type(data.WorldModel) == "string"
	data.supported = has_elements or has_model or data.WorldModelOffset ~= nil or data.ZSTPIKPose ~= nil
	return data
end

-- 从已注册 SWEP 表拷贝外观字段。引擎已经展开 Base，适合本模式 weapon_zs_*。
function ZSSCKStudio.ImportFromStored(class, stored)
	if type(stored) ~= "table" then
		return nil, "missing"
	end
	local data = { class = class, warnings = {}, files = {}, BaseChain = { stored.Base or class, class } }
	local keys = {
		"Base", "ViewModel", "WorldModel", "HoldType", "ViewModelFOV", "ViewModelFlip",
		"UseHands", "ShowViewModel", "ShowWorldModel", "IronSightsPos", "IronSightsAng",
		"NoTPIK", "TPIKParentToSpine4", "TPIKNoLeftHand", "WorldModelMirror",
		"VElements", "WElements", "ViewModelBoneMods", "WElementsFromView",
		"WorldModelOffset", "ZSTPIKPose",
	}
	for _, key in ipairs(keys) do
		if stored[key] ~= nil then
			data[key] = copy_value(stored[key], 1)
		end
	end
	if stored.IronSights and type(stored.IronSights) == "table" then
		data.IronSightsPos = data.IronSightsPos or copy_value(stored.IronSights.Pos, 1)
		data.IronSightsAng = data.IronSightsAng or copy_value(stored.IronSights.Ang, 1)
	end
	ZSSCKStudio.FinalizeImport(data)
	return data
end

function ZSSCKStudio.ClassFromFileName(name)
	if type(name) ~= "string" then
		return nil
	end
	name = name:gsub("\\", "/")
	local file = name:match("([^/]+)$") or name
	file = file:gsub("%.lua$", "")
	if file == "shared" or file == "cl_init" or file == "init" then
		file = name:match("([^/]+)/[^/]+$") or file
	end
	if not file:match("^[%w_]+$") then
		return nil
	end
	return file
end

-- ============================================================================
-- 5 合并与预设
-- ============================================================================

local function ensure_element(elem)
	elem.type = elem.type or "Model"
	elem.rel = elem.rel or ""
	elem.bone = elem.bone or "ValveBiped.Bip01_R_Hand"
	elem.model = elem.model or ""
	elem.sprite = elem.sprite or ""
	elem.material = elem.material or ""
	elem.pos = elem.pos or vec(0, 0, 0)
	elem.angle = elem.angle or ang(0, 0, 0)
	elem.size = elem.size or vec(1, 1, 1)
	elem.color = elem.color or col(255, 255, 255, 255)
	elem.skin = elem.skin or 0
	elem.bodygroup = elem.bodygroup or {}
	if elem.surpresslightning == nil then
		elem.surpresslightning = false
	end
	return elem
end

function ZSSCKStudio.NormalizeElements(tbl)
	local out = {}
	if type(tbl) ~= "table" then
		return out
	end
	for name, elem in pairs(tbl) do
		if type(elem) == "table" then
			out[name] = ensure_element(copy_value(elem, 1))
		end
	end
	return out
end

-- mode: "replace" 清空后写入；"merge" 同名覆盖、其余保留
function ZSSCKStudio.BuildPreset(imported, current, mode)
	current = current or {}
	mode = mode or "replace"
	local preset = {}

	if mode == "merge" then
		preset.v_models = ZSSCKStudio.NormalizeElements(current.v_models)
		preset.w_models = ZSSCKStudio.NormalizeElements(current.w_models)
		preset.v_bonemods = copy_value(current.v_bonemods or {}, 1)
		for k, v in pairs(ZSSCKStudio.NormalizeElements(imported.VElements)) do
			preset.v_models[k] = v
		end
		for k, v in pairs(ZSSCKStudio.NormalizeElements(imported.WElements)) do
			preset.w_models[k] = v
		end
		for k, v in pairs(imported.ViewModelBoneMods or {}) do
			preset.v_bonemods[k] = copy_value(v, 1)
		end
	else
		preset.v_models = ZSSCKStudio.NormalizeElements(imported.VElements)
		preset.w_models = ZSSCKStudio.NormalizeElements(imported.WElements)
		preset.v_bonemods = copy_value(imported.ViewModelBoneMods or {}, 1)
	end

	preset.ViewModel = imported.ViewModel or current.ViewModel
	preset.CurWorldModel = imported.WorldModel or current.CurWorldModel or current.WorldModel
	preset.HoldType = imported.HoldType or current.HoldType or "ar2"
	preset.ViewModelFOV = imported.ViewModelFOV or current.ViewModelFOV or 70
	preset.ViewModelFlip = imported.ViewModelFlip
	if preset.ViewModelFlip == nil then
		preset.ViewModelFlip = current.ViewModelFlip or false
	end
	preset.UseHands = imported.UseHands
	if preset.UseHands == nil then
		preset.UseHands = current.UseHands ~= false
	end
	preset.ShowViewModel = imported.ShowViewModel
	if preset.ShowViewModel == nil then
		preset.ShowViewModel = current.ShowViewModel ~= false
	end
	preset.ShowWorldModel = imported.ShowWorldModel
	if preset.ShowWorldModel == nil then
		preset.ShowWorldModel = current.ShowWorldModel ~= false
	end
	preset.IronSightsEnabled = true
	preset.IronSightsPos = imported.IronSightsPos or current.IronSightsPos or vec(0, 0, 0)
	preset.IronSightsAng = imported.IronSightsAng or current.IronSightsAng or ang(0, 0, 0)
	preset.WorldModelOffset = copy_value(imported.WorldModelOffset or current.WorldModelOffset, 1)
	preset.ZSTPIKPose = ZSSCKStudio.NormalizePose(imported.ZSTPIKPose or current.ZSTPIKPose, imported)
	preset._savename = imported.class
	preset._importClass = imported.class
	return preset
end

-- ============================================================================
-- 6 TPIK 数据
-- ============================================================================

local function default_state()
	return {
		pos = vec(0, 0, 0),
		ang = ang(0, 0, 0),
		bones = {},
	}
end

function ZSSCKStudio.DefaultPose()
	return {
		smoothing = 0.18,
		holdtype = "",
		fixHelpers = true,
		parentSpine = false,
		scale = 1,
		sightOffset = vec(0, 0, 0),
		states = {
			idle = default_state(),
			ironsights = default_state(),
			reload = default_state(),
		},
	}
end

function ZSSCKStudio.NormalizePose(pose, imported)
	local out = ZSSCKStudio.DefaultPose()
	if type(pose) == "table" then
		out.smoothing = tonumber(pose.smoothing) or out.smoothing
		out.holdtype = pose.holdtype or ""
		out.fixHelpers = pose.fixHelpers ~= false
		out.parentSpine = pose.parentSpine and true or false
		out.scale = tonumber(pose.scale) or 1
		if pose.sightOffset then
			out.sightOffset = copy_value(pose.sightOffset, 1)
		end
		if type(pose.states) == "table" then
			for name, st in pairs(pose.states) do
				if type(st) == "table" then
					out.states[name] = {
						pos = copy_value(st.pos or vec(0, 0, 0), 1),
						ang = copy_value(st.ang or ang(0, 0, 0), 1),
						bones = copy_value(st.bones or {}, 1),
					}
				end
			end
		end
	end

	local wo = imported and imported.WorldModelOffset
	if type(wo) == "table" and not pose then
		out.scale = tonumber(wo.Scale) or 1
		out.parentSpine = imported.TPIKParentToSpine4 and true or false
		if wo.TPIKPosSightOffset then
			out.sightOffset = copy_value(wo.TPIKPosSightOffset, 1)
		end
		out.states.idle.pos = copy_value(wo.TPIKPos or wo.Pos or vec(0, 0, 0), 1)
		out.states.idle.ang = copy_value(wo.TPIKAng or wo.Ang or ang(0, 0, 0), 1)
		out.states.ironsights.pos = copy_value(wo.TPIKPos or wo.Pos or vec(0, 0, 0), 1)
		out.states.ironsights.ang = copy_value(wo.TPIKAng or wo.Ang or ang(0, 0, 0), 1)
		if wo.Pos then
			out.states.reload.pos = copy_value(wo.Pos, 1)
			out.states.reload.ang = copy_value(wo.Ang or ang(0, 0, 0), 1)
		end
	end
	return out
end

function ZSSCKStudio.PoseToWorldModelOffset(pose)
	pose = ZSSCKStudio.NormalizePose(pose)
	local idle = pose.states.idle
	local sight = pose.states.ironsights
	return {
		Pos = copy_value(idle.pos, 1),
		Ang = copy_value(idle.ang, 1),
		TPIKPos = copy_value(sight.pos, 1),
		TPIKAng = copy_value(sight.ang, 1),
		Scale = pose.scale or 1,
		TPIKPosSightOffset = copy_value(pose.sightOffset, 1),
	}
end

local function fmt_num(n)
	return string.format("%.3f", tonumber(n) or 0)
end

local function fmt_vec(v)
	v = v or vec(0, 0, 0)
	return "Vector(" .. fmt_num(v.x) .. ", " .. fmt_num(v.y) .. ", " .. fmt_num(v.z) .. ")"
end

local function fmt_ang(a)
	a = a or ang(0, 0, 0)
	return "Angle(" .. fmt_num(a.p) .. ", " .. fmt_num(a.y) .. ", " .. fmt_num(a.r) .. ")"
end

function ZSSCKStudio.ExportPoseLua(pose)
	pose = ZSSCKStudio.NormalizePose(pose)
	local wo = ZSSCKStudio.PoseToWorldModelOffset(pose)
	local lines = {
		"SWEP.WorldModelOffset = {",
		"	Pos = " .. fmt_vec(wo.Pos) .. ", Ang = " .. fmt_ang(wo.Ang) .. ",",
		"	TPIKPos = " .. fmt_vec(wo.TPIKPos) .. ", TPIKAng = " .. fmt_ang(wo.TPIKAng) .. ",",
		"	Scale = " .. fmt_num(wo.Scale) .. ",",
		"	TPIKPosSightOffset = " .. fmt_vec(wo.TPIKPosSightOffset) .. ",",
		"}",
		"SWEP.ZSTPIKPose = {",
		"	smoothing = " .. fmt_num(pose.smoothing) .. ",",
		"	holdtype = " .. string.format("%q", pose.holdtype or "") .. ",",
		"	fixHelpers = " .. tostring(pose.fixHelpers and true or false) .. ",",
		"	parentSpine = " .. tostring(pose.parentSpine and true or false) .. ",",
		"	scale = " .. fmt_num(pose.scale) .. ",",
		"	sightOffset = " .. fmt_vec(pose.sightOffset) .. ",",
		"	states = {",
	}
	for _, name in ipairs({ "idle", "ironsights", "reload" }) do
		local st = pose.states[name] or default_state()
		lines[#lines + 1] = "		" .. name .. " = { pos = " .. fmt_vec(st.pos) .. ", ang = " .. fmt_ang(st.ang) .. ", bones = {"
		for bone, mod in pairs(st.bones or {}) do
			local bang = mod.ang or ang(0, 0, 0)
			local bpos = mod.pos or vec(0, 0, 0)
			lines[#lines + 1] = "			[" .. string.format("%q", bone) .. "] = { pos = " .. fmt_vec(bpos) .. ", ang = " .. fmt_ang(bang) .. " },"
		end
		lines[#lines + 1] = "		} },"
	end
	lines[#lines + 1] = "	},"
	lines[#lines + 1] = "}"
	if pose.parentSpine then
		lines[#lines + 1] = "SWEP.TPIKParentToSpine4 = true"
	end
	if pose.holdtype and pose.holdtype ~= "" then
		lines[#lines + 1] = "SWEP.HoldType = " .. string.format("%q", pose.holdtype)
	end
	return table.concat(lines, "\n")
end

-- 分享串只含数字与固定键，导入时再解析，不走 loadstring
function ZSSCKStudio.EncodePoseShare(pose)
	pose = ZSSCKStudio.NormalizePose(pose)
	local parts = {
		"sm=" .. fmt_num(pose.smoothing),
		"sc=" .. fmt_num(pose.scale),
		"ht=" .. tostring(pose.holdtype or ""),
		"fh=" .. (pose.fixHelpers and "1" or "0"),
		"ps=" .. (pose.parentSpine and "1" or "0"),
		"so=" .. fmt_num(pose.sightOffset.x) .. "," .. fmt_num(pose.sightOffset.y) .. "," .. fmt_num(pose.sightOffset.z),
	}
	for _, name in ipairs({ "idle", "ironsights", "reload" }) do
		local st = pose.states[name]
		parts[#parts + 1] = name .. "=" .. fmt_num(st.pos.x) .. "," .. fmt_num(st.pos.y) .. "," .. fmt_num(st.pos.z)
			.. "," .. fmt_num(st.ang.p) .. "," .. fmt_num(st.ang.y) .. "," .. fmt_num(st.ang.r)
	end
	return TPIK_SHARE_PREFIX .. table.concat(parts, ";")
end

function ZSSCKStudio.DecodePoseShare(text)
	if type(text) ~= "string" or text:sub(1, #TPIK_SHARE_PREFIX) ~= TPIK_SHARE_PREFIX then
		return nil, "bad_prefix"
	end
	if #text > 4096 then
		return nil, "too_large"
	end
	local pose = ZSSCKStudio.DefaultPose()
	local body = text:sub(#TPIK_SHARE_PREFIX + 1)
	for token in string.gmatch(body, "[^;]+") do
		local key, val = token:match("^([%w_]+)=(.*)$")
		if key == "sm" then
			pose.smoothing = tonumber(val) or pose.smoothing
		elseif key == "sc" then
			pose.scale = tonumber(val) or pose.scale
		elseif key == "ht" then
			pose.holdtype = val or ""
		elseif key == "fh" then
			pose.fixHelpers = val == "1"
		elseif key == "ps" then
			pose.parentSpine = val == "1"
		elseif key == "so" then
			local x, y, z = val:match("^([^,]+),([^,]+),([^,]+)$")
			if x then
				pose.sightOffset = vec(tonumber(x), tonumber(y), tonumber(z))
			end
		elseif pose.states[key] then
			local x, y, z, p, yw, r = val:match("^([^,]+),([^,]+),([^,]+),([^,]+),([^,]+),([^,]+)$")
			if x then
				pose.states[key].pos = vec(tonumber(x), tonumber(y), tonumber(z))
				pose.states[key].ang = ang(tonumber(p), tonumber(yw), tonumber(r))
			end
		end
	end
	return pose
end

function ZSSCKStudio.NewUndo()
	return { past = {}, future = {}, limit = 64 }
end

function ZSSCKStudio.PushUndo(stack, snapshot)
	stack.past[#stack.past + 1] = snapshot
	if #stack.past > stack.limit then
		table.remove(stack.past, 1)
	end
	stack.future = {}
end

function ZSSCKStudio.Undo(stack, current)
	local prev = stack.past[#stack.past]
	if prev == nil then
		return current, false
	end
	stack.past[#stack.past] = nil
	stack.future[#stack.future + 1] = current
	return prev, true
end

function ZSSCKStudio.Redo(stack, current)
	local nxt = stack.future[#stack.future]
	if nxt == nil then
		return current, false
	end
	stack.future[#stack.future] = nil
	stack.past[#stack.past + 1] = current
	return nxt, true
end
