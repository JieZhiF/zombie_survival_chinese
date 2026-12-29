-- ============================================================================
-- sh_serialization.lua - 通用序列化工具（SRL 格式，纯 Lua 递归下降解析）
-- 负责：将 Lua table 序列化为可存储/传输的字符串（Serialize），
--       以及将 "SRL={...}" 格式字符串安全反序列化回 table（Deserialize）；
--       支持 string/number/boolean/nil/Vector/Angle/嵌套 table，
--       彻底不使用 CompileString / RunString / loadstring / setfenv。
-- ============================================================================

local SRL_MAX_LEN = 8 * 1024 * 1024
local SRL_MAX_DEPTH = 64
local SRL_MAX_NODES = 200000

local ESCAPE_MAP = {
	a = "\a",
	b = "\b",
	f = "\f",
	n = "\n",
	r = "\r",
	t = "\t",
	v = "\v",
	["\\"] = "\\",
	["\""] = "\"",
	["'"] = "'",
	["\n"] = "\n",
}

local function ParseSRL(sIn)
	if type(sIn) ~= "string" then return nil, "not a string" end
	local len = #sIn
	if len == 0 then return {}, nil end
	if len > SRL_MAX_LEN then return nil, "payload exceeds max length" end

	local pos = 1
	local nodes = 0

	local function skipWS()
		while pos <= len do
			local b = string.byte(sIn, pos)
			if b == 32 or b == 9 or b == 10 or b == 13 then
				pos = pos + 1
			else
				break
			end
		end
	end

	local function bumpNode()
		nodes = nodes + 1
		if nodes > SRL_MAX_NODES then
			error("node limit exceeded", 0)
		end
	end

	local function parseString()
		pos = pos + 1 -- skip opening '"'
		local parts = {}
		local segStart = pos
		while pos <= len do
			local b = string.byte(sIn, pos)
			if b == 34 then -- '"'
				if pos > segStart then
					parts[#parts + 1] = string.sub(sIn, segStart, pos - 1)
				end
				pos = pos + 1
				return table.concat(parts)
			elseif b == 92 then -- '\'
				if pos > segStart then
					parts[#parts + 1] = string.sub(sIn, segStart, pos - 1)
				end
				pos = pos + 1
				if pos > len then error("unterminated escape", 0) end
				local ch = string.sub(sIn, pos, pos)
				if ch >= "0" and ch <= "9" then
					local dStart = pos
					local count = 1
					pos = pos + 1
					while count < 3 and pos <= len do
						local nb = string.byte(sIn, pos)
						if nb >= 48 and nb <= 57 then
							pos = pos + 1
							count = count + 1
						else
							break
						end
					end
					local code = tonumber(string.sub(sIn, dStart, pos - 1))
					if not code or code > 255 then error("invalid decimal escape", 0) end
					parts[#parts + 1] = string.char(code)
				else
					if ch == "\r" then
						if string.byte(sIn, pos + 1) == 10 then pos = pos + 1 end
						parts[#parts + 1] = "\n"
					else
						local mapped = ESCAPE_MAP[ch]
						if not mapped then error("invalid escape: \\" .. ch, 0) end
						parts[#parts + 1] = mapped
					end
					pos = pos + 1
				end
				segStart = pos
			else
				pos = pos + 1
			end
		end
		error("unterminated string", 0)
	end

	local function parseNumber()
		local s, e = string.find(sIn, "^[+-]?%d+%.%d*[eE][+-]?%d+", pos)
		if not s then s, e = string.find(sIn, "^[+-]?%.%d+[eE][+-]?%d+", pos) end
		if not s then s, e = string.find(sIn, "^[+-]?%d+[eE][+-]?%d+", pos) end
		if not s then s, e = string.find(sIn, "^[+-]?%d+%.%d*", pos) end
		if not s then s, e = string.find(sIn, "^[+-]?%.%d+", pos) end
		if not s then s, e = string.find(sIn, "^[+-]?%d+", pos) end
		if not s then error("invalid number at pos " .. pos, 0) end

		local raw = string.sub(sIn, s, e)
		local num = tonumber(raw)
		if not num or num ~= num or num == math.huge or num == -math.huge then
			error("non-finite number: " .. raw, 0)
		end
		pos = e + 1
		-- Reject malformed adjacent dot/identifier like 1..2 or 1abc
		local nb = string.byte(sIn, pos)
		if nb == 46 or (nb and ((nb >= 65 and nb <= 90) or (nb >= 97 and nb <= 122) or nb == 95)) then
			error("malformed number near pos " .. pos, 0)
		end
		return num
	end

	local function parseVecOrAng(isVector)
		skipWS()
		if string.byte(sIn, pos) ~= 40 then error("expected '('", 0) end
		pos = pos + 1
		local args = {}
		for idx = 1, 3 do
			skipWS()
			args[idx] = parseNumber()
			skipWS()
			if idx < 3 then
				if string.byte(sIn, pos) ~= 44 then error("expected ','", 0) end
				pos = pos + 1
			end
		end
		if string.byte(sIn, pos) ~= 41 then error("expected ')'", 0) end
		pos = pos + 1
		bumpNode()
		if isVector then
			return Vector(args[1], args[2], args[3])
		end
		return Angle(args[1], args[2], args[3])
	end

	local parseValue

	local function parseTable(depth)
		if depth > SRL_MAX_DEPTH then error("nesting depth exceeded", 0) end
		if string.byte(sIn, pos) ~= 123 then error("expected '{'", 0) end
		pos = pos + 1
		bumpNode()

		local out = {}
		local arrIdx = 1

		while true do
			skipWS()
			if pos > len then error("unterminated table", 0) end
			local b = string.byte(sIn, pos)
			if b == 125 then -- '}'
				pos = pos + 1
				return out
			end

			if b == 91 then -- '[' key ']' '=' value
				local nb = string.byte(sIn, pos + 1)
				if nb == 91 or nb == 61 then error("long bracket disallowed", 0) end
				pos = pos + 1
				skipWS()
				local kb = string.byte(sIn, pos)
				local key
				if kb == 34 then
					key = parseString()
				elseif kb == 45 or kb == 43 or kb == 46 or (kb and kb >= 48 and kb <= 57) then
					key = parseNumber()
				elseif string.sub(sIn, pos, pos + 3) == "true" then
					local after = string.byte(sIn, pos + 4)
					if after and ((after >= 65 and after <= 90) or (after >= 97 and after <= 122) or (after >= 48 and after <= 57) or after == 95) then
						error("invalid key identifier", 0)
					end
					key = true
					pos = pos + 4
				elseif string.sub(sIn, pos, pos + 4) == "false" then
					local after = string.byte(sIn, pos + 5)
					if after and ((after >= 65 and after <= 90) or (after >= 97 and after <= 122) or (after >= 48 and after <= 57) or after == 95) then
						error("invalid key identifier", 0)
					end
					key = false
					pos = pos + 5
				else
					error("invalid table key at pos " .. pos, 0)
				end

				skipWS()
				if string.byte(sIn, pos) ~= 93 then error("expected ']'", 0) end
				pos = pos + 1
				skipWS()
				if string.byte(sIn, pos) ~= 61 then error("expected '='", 0) end
				pos = pos + 1
				skipWS()
				local val = parseValue(depth + 1)
				bumpNode()
				out[key] = val
			else
				local val = parseValue(depth + 1)
				bumpNode()
				out[arrIdx] = val
				arrIdx = arrIdx + 1
			end

			skipWS()
			local sep = string.byte(sIn, pos)
			if sep == 44 then -- ','
				pos = pos + 1
			elseif sep == 125 then -- '}'
				pos = pos + 1
				return out
			else
				error("expected ',' or '}' at pos " .. pos, 0)
			end
		end
	end

	parseValue = function(depth)
		skipWS()
		if pos > len then error("unexpected end of input", 0) end
		local b = string.byte(sIn, pos)
		if b == 123 then
			return parseTable(depth)
		elseif b == 34 then
			bumpNode()
			return parseString()
		elseif b == 45 or b == 43 or b == 46 or (b >= 48 and b <= 57) then
			bumpNode()
			return parseNumber()
		elseif (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 95 then
			local _, e = string.find(sIn, "^[A-Za-z_][A-Za-z0-9_]*", pos)
			local word = string.sub(sIn, pos, e)
			pos = e + 1
			if word == "true" then
				bumpNode()
				return true
			elseif word == "false" then
				bumpNode()
				return false
			elseif word == "nil" then
				bumpNode()
				return nil
			elseif word == "Vector" then
				return parseVecOrAng(true)
			elseif word == "Angle" then
				return parseVecOrAng(false)
			else
				error("disallowed identifier: " .. word, 0)
			end
		else
			error("unexpected character at pos " .. pos, 0)
		end
	end

	skipWS()
	if string.sub(sIn, pos, pos + 3) == "SRL=" then
		pos = pos + 4
		skipWS()
	end
	if string.byte(sIn, pos) ~= 123 then
		return nil, "expected root table '{'"
	end

	local ok, res = pcall(parseTable, 1)
	if not ok then
		return nil, tostring(res)
	end

	skipWS()
	if pos <= len then
		return nil, "trailing data at pos " .. pos
	end

	return res, nil
end

-- 反序列化函数：将序列化字符串转换回 Lua table（纯 Lua 解析，无动态代码执行）
-- @param sIn 输入的序列化字符串
-- @return 反序列化后得到的 table
function Deserialize(sIn)
	if type(sIn) ~= "string" or #sIn == 0 then return {} end

	local res, err = ParseSRL(sIn)
	if err then
		print("Deserialization error: " .. err)
		return {}
	end
	return type(res) == "table" and res or {}
end

-- 定义允许进行序列化的数据类型表
local allowedtypes = {}
allowedtypes["string"] = true
allowedtypes["number"] = true
allowedtypes["table"] = true
allowedtypes["Vector"] = true
allowedtypes["Angle"] = true
allowedtypes["boolean"] = true

-- 内部递归函数：将 Lua table 转换为可求值的字符串表示
-- @param tab 要转换的 table
-- @param done 已处理过的 table 记录，用于防止循环引用
-- @return 序列化后的字符串
local function MakeTable(tab, done)
	local str = ""
	local done = done or {}

	-- 检查 table 是否为顺序索引（数组）
	local sequential = table.IsSequential(tab)

	-- 遍历 table 中的所有键值对
	for key, value in pairs(tab) do
		local keytype = type(key)
		local valuetype = type(value)

		-- 仅序列化允许的数据类型
		if allowedtypes[keytype] and allowedtypes[valuetype] then
			-- 如果是顺序数组，键使用空字符串（隐式索引）；否则生成键的字符串表示
			if sequential then
				key = ""
			else
				if keytype == "number" or keytype == "boolean" then 
					key ="["..tostring(key).."]="
				else
					key = "["..string.format("%q", tostring(key)).."]="
				end
			end

			-- 递归处理嵌套 table，并检测循环引用
			if valuetype == "table" and not done[value] then
				done[value] = true
				-- 如果 table 有自定义的 _serialize 方法，则使用该方法
				if type(value._serialize) == "function" then
					str = str..key..value:_serialize()..","
				else
					str = str..key.."{"..MakeTable(value, done).."},"
				end
			else
				-- 根据值类型生成对应的字符串表示
				if valuetype == "string" then 
					value = string.format("%q", value)
				elseif valuetype == "Vector" then
					value = "Vector("..value.x..","..value.y..","..value.z..")"
				elseif valuetype == "Angle" then
					value = "Angle("..value.pitch..","..value.yaw..","..value.roll..")"
				else
					value = tostring(value)
				end

				str = str .. key .. value .. ","
			end
		end
	end

	-- 去掉末尾多余的逗号
	if string.EndsWith(str, ",") then
		return string.sub(str, 1, #str - 1)
	else
		return str
	end
end

-- 序列化函数：将 Lua table 转换为可存储或传输的字符串
-- @param tIn 要序列化的 table
-- @param bRaw 是否以原始格式输出（不加 "SRL=" 前缀）
-- @return 序列化后的字符串
function Serialize(tIn, bRaw)
	-- 检查 table 是否完全为空
	if #tIn == 0 then
		local empty = true
		for k in pairs(tIn) do
			empty = false
			break
		end
		if empty then
			return ""
		end
	end

	-- 原始模式：不添加 "SRL=" 前缀，只返回花括号包裹的内容
	if bRaw then
		return "{"..MakeTable(tIn).."}"
	end

	-- 标准模式：添加 "SRL={" 前缀以便反序列化时识别
	return "SRL={"..MakeTable(tIn).."}"
end
