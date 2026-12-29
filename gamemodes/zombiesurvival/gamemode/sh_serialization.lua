-- ============================================================================
-- sh_serialization.lua - 通用序列化工具（SRL 格式）
-- 负责：将 Lua table 序列化为可存储/传输的字符串（Serialize），
--       以及将 "SRL={...}" 格式字符串反序列化回 table（Deserialize）；
--       支持 string/number/boolean/Vector/Angle/嵌套 table，
--       带循环引用保护与沙盒执行环境，防止反序列化时执行恶意代码。
--       地图配置、玩家档案等持久化数据均使用本格式（见 profiler_premade/ 等）。
-- ============================================================================
-- 本文件提供了将Lua table（表）序列化为字符串以及从字符串反序列化回table的功能，主要用于数据存储或网络传输。

-- Deserialize 将一个序列化后的字符串转换回Lua table
-- Serialize 将一个Lua table转换为序列化字符串

-- 沙盒环境，限制反序列化时只能使用 Vector 和 Angle 两种特殊类型，防止恶意代码执行
local sandbox_env = {Vector = Vector, Angle = Angle}

-- 反序列化白名单词法校验：仅允许 SRL={...} 数据字面量及 Vector/Angle 构造，
-- 杜绝语句分隔符、注释、长括号、函数定义、循环及字符串元表方法调用
local SRL_MAX_LEN = 8 * 1024 * 1024
local SRL_MAX_DEPTH = 64
local SRL_ALLOWED_IDENTS = {Vector = true, Angle = true, ["true"] = true, ["false"] = true}

local function IsValidSRLSyntax(sIn)
	local len = #sIn
	if len > SRL_MAX_LEN then return false end

	local i = 5 -- sIn 已确保以 "SRL={" 开头
	local depth = 0
	local lastIdent = nil

	while i <= len do
		local b = string.byte(sIn, i)
		if b == 32 or b == 9 or b == 10 or b == 13 then -- 空白字符
			i = i + 1
		elseif b == 34 then -- 双引号字符串 "..."
			lastIdent = nil
			i = i + 1
			local closed = false
			while i <= len do
				local c = string.byte(sIn, i)
				if c == 92 then -- 转义字符 \x
					i = i + 2
				elseif c == 34 then
					closed = true
					i = i + 1
					break
				else
					i = i + 1
				end
			end
			if not closed then return false end
		elseif b == 123 then -- '{'
			lastIdent = nil
			depth = depth + 1
			if depth > SRL_MAX_DEPTH then return false end
			i = i + 1
		elseif b == 125 then -- '}'
			lastIdent = nil
			depth = depth - 1
			if depth < 0 then return false end
			i = i + 1
			if depth == 0 then
				-- 根表闭合后只允许尾部空白
				while i <= len do
					local ws = string.byte(sIn, i)
					if ws ~= 32 and ws ~= 9 and ws ~= 10 and ws ~= 13 then return false end
					i = i + 1
				end
				return true
			end
		elseif b == 91 then -- '['（禁止长字符串 [[ 或 [=）
			lastIdent = nil
			local nextb = string.byte(sIn, i + 1)
			if nextb == 91 or nextb == 61 then return false end
			i = i + 1
		elseif b == 40 then -- '(' 仅允许紧跟 Vector 或 Angle
			if lastIdent ~= "Vector" and lastIdent ~= "Angle" then return false end
			lastIdent = nil
			i = i + 1
		elseif b == 93 or b == 41 or b == 44 or b == 61 or b == 43 then -- ] ) , = +
			lastIdent = nil
			i = i + 1
		elseif b == 45 then -- '-'（禁止注释 --）
			lastIdent = nil
			if string.byte(sIn, i + 1) == 45 then return false end
			i = i + 1
		elseif (b >= 48 and b <= 57) or b == 46 then -- 数字 / 小数点（禁止 .. 与孤立 '.'）
			lastIdent = nil
			if b == 46 and string.byte(sIn, i + 1) == 46 then return false end
			local s, e = string.find(sIn, "^%d*%.?%d+[eE][+-]?%d+", i)
			if not s then
				s, e = string.find(sIn, "^%d+%.%d*", i)
			end
			if not s then
				s, e = string.find(sIn, "^%.%d+", i)
			end
			if not s then
				s, e = string.find(sIn, "^%d+", i)
			end
			if not s then return false end
			i = e + 1
		elseif (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 95 then -- 标识符
			local _, e = string.find(sIn, "^[A-Za-z_][A-Za-z0-9_]*", i)
			if not e then return false end
			local word = string.sub(sIn, i, e)
			if not SRL_ALLOWED_IDENTS[word] then return false end
			lastIdent = word
			i = e + 1
		else
			return false
		end
	end

	return false
end

-- 反序列化函数：将序列化字符串转换回 Lua table
-- @param sIn 输入的序列化字符串
-- @return 反序列化后得到的 table
function Deserialize(sIn)
	local out = {}

	-- 类型与非空校验，避免 file.Read 返回 nil 时报错
	if type(sIn) ~= "string" or #sIn == 0 or string.sub(sIn, -1) ~= "}" then return out end

	-- 如果字符串开头不是 "SRL="，则手动补上该前缀
	if string.sub(sIn, 1, 4) ~= "SRL=" then sIn = "SRL="..sIn end

	-- 如果前缀后的第一个字符不是 "{"，说明格式错误，返回空表
	if string.sub(sIn, 5, 5) ~= "{" then return out end

	-- 严格词法校验，防止绕过前缀/后缀执行任意循环、异常或元表方法调用
	if not IsValidSRLSyntax(sIn) then
		print("Deserialization error: rejected invalid SRL payload")
		return out
	end

	-- 拼接 " return SRL" 以构成合法的 Lua 返回语句，用于 CompileString 编译执行
	sIn = sIn.." return SRL"
	local func = CompileString(sIn, "deserialize", false)
	-- 如果编译返回的是字符串（错误信息），则打印错误
	if type(func) == "string" then
		print("Deserialization error: "..func)
	else
		-- 设置函数的沙盒环境，并用 pcall 执行保护
		setfenv(func, sandbox_env)
		local ok, res = pcall(func)
		if ok and type(res) == "table" then
			out = res
		elseif not ok then
			print("Deserialization error: "..tostring(res))
		end
	end

	return out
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
