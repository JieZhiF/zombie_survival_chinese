-- ============================================================================
-- gmapex/sh_serialization.lua - 地图扩展(GMAPEX)的序列化工具（SRL 格式，纯 Lua 解析）
-- 负责：与 gamemode/sh_serialization.lua 同源的 SRL 序列化/反序列化实现，
--       供地图扩展数据存储使用；带版本号守卫，避免与其他序列化模块
--       重复定义全局 Deserialize/Serialize 函数；
--       彻底不使用 CompileString / RunString / loadstring / setfenv。
-- ============================================================================

if SRL_VER and SRL_VER > 3 then return end
SRL_VER = 3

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
		pos = pos + 1
		local parts = {}
		local segStart = pos
		while pos <= len do
			local b = string.byte(sIn, pos)
			if b == 34 then
				if pos > segStart then
					parts[#parts + 1] = string.sub(sIn, segStart, pos - 1)
				end
				pos = pos + 1
				return table.concat(parts)
			elseif b == 92 then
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
			if b == 125 then
				pos = pos + 1
				return out
			end

			if b == 91 then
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
			if sep == 44 then
				pos = pos + 1
			elseif sep == 125 then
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

-- ==== Deserialize - 将序列化字符串反序列化回 Lua table（纯 Lua 解析，无动态代码执行）====
function Deserialize(sIn)
	if type(sIn) ~= "string" or #sIn == 0 then return {} end

	local res, err = ParseSRL(sIn)
	if err then
		print("Deserialization error: " .. err)
		return {}
	end
	return type(res) == "table" and res or {}
end

local allowedtypes = {}
allowedtypes["string"] = true
allowedtypes["number"] = true
allowedtypes["table"] = true
allowedtypes["Vector"] = true
allowedtypes["Angle"] = true
allowedtypes["boolean"] = true

local function MakeTable(tab, done)
	local str = ""
	done = done or {}

	local sequential = table.IsSequential(tab)

	for key, value in pairs(tab) do
		local keytype = type(key)
		local valuetype = type(value)

		if allowedtypes[keytype] and allowedtypes[valuetype] then
			if sequential then
				key = ""
			else
				if keytype == "number" or keytype == "boolean" then
					key = "[" .. tostring(key) .. "]="
				else
					key = "[" .. string.format("%q", tostring(key)) .. "]="
				end
			end

			if valuetype == "table" and not done[value] then
				done[value] = true
				if type(value._serialize) == "function" then
					str = str .. key .. value:_serialize() .. ","
				else
					str = str .. key .. "{" .. MakeTable(value, done) .. "},"
				end
			else
				if valuetype == "string" then
					value = string.format("%q", value)
				elseif valuetype == "Vector" then
					value = "Vector(" .. value.x .. "," .. value.y .. "," .. value.z .. ")"
				elseif valuetype == "Angle" then
					value = "Angle(" .. value.pitch .. "," .. value.yaw .. "," .. value.roll .. ")"
				else
					value = tostring(value)
				end

				str = str .. key .. value .. ","
			end
		end
	end

	if string.EndsWith(str, ",") then
		return string.sub(str, 1, #str - 1)
	else
		return str
	end
end

function Serialize(tIn, bRaw)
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

	if bRaw then
		return "{" .. MakeTable(tIn) .. "}"
	end

	return "SRL={" .. MakeTable(tIn) .. "}"
end
