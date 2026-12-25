--[[
    机器人头像解析模块（按名字末尾拼音码匹配专属头像 + 稳定哈希兜底）

    游戏内位置：TAB 计分板、悬停卡片、回合结算面板、击杀/提示列表、Instinct 透视名牌中的机器人头像
    文件位置：
        本文件    gamemode/cl_botavatar.lua                拼音码提取、大小写不敏感匹配、稳定兜底分配
        关联      gamemode/cl_scoreboard.lua               计分板行与悬停卡片（调用本模块）
                  gamemode/cl_instinct.lua                 扫描名牌头像（调用本模块）
                  gamemode/vgui/pendboard.lua              回合结算面板头像（调用本模块）
                  gamemode/vgui/dexnotificationslist.lua   提示列表头像（调用本模块）
                  gamemode/d3bot/names/zs_chinese.lua      中文机器人名字与拼音码表
    常改：
        兜底头像        DEFAULT_BOT_AVATAR       常量区，L22
        材质目录        BOT_AVATAR_DIR           常量区，L20
        通用池判定      IsGenericHashAvatar      索引构建区，L52
    区域：
        1 常量与缓存   2 索引构建   3 拼音码与头像解析   4 GM 接口
]]

local BOT_AVATAR_DIR = "materials/botavatar/"
local BOT_AVATAR_MAT_PREFIX = "botavatar/"
local DEFAULT_BOT_AVATAR = "botavatar/odoko"

-- 文件索引（首次查询时惰性构建）
local indexReady = false
local byLowerStem = {}
local genericList = {}
local allList = {}
-- 完整昵称 -> 兜底材质路径 的缓存，保证同一机器人在所有面板中头像一致
local fallbackCache = {}
-- 拼音码（小写） -> 专属材质路径或 false 的缓存
local codeCache = {}

---@param str string
---@return number
local function HashString(str)
	if util and util.CRC then
		local crc = tonumber(util.CRC(str))
		if crc then return crc end
	end

	-- 纯 Lua 兜底哈希（供无 GMod util 库的单元测试环境使用）
	local hash = 5381
	for i = 1, #str do
		hash = (hash * 33 + string.byte(str, i)) % 2147483647
	end
	return hash
end

---@param stem string
---@return boolean
local function IsGenericHashAvatar(stem)
	-- 通用随机池为哈希命名的头像（如 b_03e23... 或 32 位十六进制），避免把 LSN/kemiya 等专属头像分给无关机器人
	if string.match(stem, "^[0-9a-fA-F]+$") and #stem >= 16 then
		return true
	end
	if string.match(stem, "^b_[0-9a-fA-F]+$") and #stem >= 18 then
		return true
	end
	return false
end

---@return nil
local function EnsureIndex()
	if indexReady then return end
	indexReady = true

	byLowerStem = {}
	genericList = {}
	allList = {}
	fallbackCache = {}
	codeCache = {}

	local files = file.Find(BOT_AVATAR_DIR .. "*.vmt", "GAME", "sorted")
	if not files or #files == 0 then
		print("[BotAvatars] Error: No .vmt files found in " .. BOT_AVATAR_DIR .. ". Using default.")
		return
	end

	for _, vmtFile in ipairs(files) do
		local stem = string.gsub(vmtFile, "%.vmt$", "")
		local matPath = BOT_AVATAR_MAT_PREFIX .. stem
		local lowerStem = string.lower(stem)

		byLowerStem[lowerStem] = matPath
		table.insert(allList, matPath)
		if IsGenericHashAvatar(stem) then
			table.insert(genericList, matPath)
		end
	end
end

---@param nick string|nil
---@return string|nil
local function ExtractBotAvatarCode(nick)
	if not nick or nick == "" then return nil end

	-- 去掉尾部空白与重名后缀 "(2)"、"(3)" 等，避免干扰末尾拼音码提取
	nick = string.gsub(nick, "%s+$", "")
	nick = string.gsub(nick, "%s*%(%d+%)$", "")
	nick = string.gsub(nick, "%s+$", "")

	return string.match(nick, "([A-Za-z]+)$")
end

---@param nick string|nil
---@return string
local function GetFallbackBotAvatar(nick)
	EnsureIndex()

	local key = nick or ""
	local cached = fallbackCache[key]
	if cached then return cached end

	local pool = (#genericList > 0) and genericList or allList
	local chosen = DEFAULT_BOT_AVATAR
	if #pool > 0 then
		local idx = (HashString(key) % #pool) + 1
		chosen = pool[idx]
	end

	fallbackCache[key] = chosen
	return chosen
end

---@param nick string|nil
---@return string
local function GetBotAvatarByNick(nick)
	EnsureIndex()

	local code = ExtractBotAvatarCode(nick)
	if code then
		local lowerCode = string.lower(code)
		local material = codeCache[lowerCode]
		if material == nil then
			material = byLowerStem[lowerCode] or false
			codeCache[lowerCode] = material
		end
		if material then
			return material
		end
	end

	return GetFallbackBotAvatar(nick)
end

-- ============================================================
-- 4. GM 接口
-- ============================================================

---从机器人名字末尾提取拼音码（例如 "狼少年今天也在說謊LSN(2)" -> "LSN"）
---@param nick string|nil
---@return string|nil
function GM:ExtractBotAvatarCode(nick)
	return ExtractBotAvatarCode(nick)
end

---根据机器人名字解析专属头像材质路径（大小写不敏感），未命中时按名字哈希稳定分配通用头像
---@param nick string|nil
---@return string
function GM:GetBotAvatarByNick(nick)
	return GetBotAvatarByNick(nick)
end

---清空机器人头像索引缓存（新增/替换头像材质后可手动调用）
function GM:ReloadBotAvatarCache()
	indexReady = false
	EnsureIndex()
end
