-- Pure LuaJIT test for bot avatar resolver (cl_botavatar.lua) and Chinese bot name table (d3bot/names/zs_chinese.lua)

local ROOT = arg and arg[1] or "."

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(string.format("[FAIL] %s: expected %q, got %q", label, tostring(expected), tostring(actual)), 2)
	end
end

local function assertTrue(cond, label)
	if not cond then
		error(string.format("[FAIL] %s", label), 2)
	end
end

-- Stub GMod globals needed by cl_botavatar.lua
local mockFiles = {
	"01798896251fed5de8588d94a9560515.vmt",
	"b_03e234d6893fc79508e3207e480209d7.vmt",
	"b_109cb08943c3bba7ca31888f907efdd0.vmt",
	"kemiya.vmt",
	"LSN.vmt",
	"odoko.vmt",
	"robot.vmt",
}

local gm = {}
_G.GM = gm
_G.GAMEMODE = gm
_G.file = {
	Find = function(pattern, path, sorting)
		if pattern == "materials/botavatar/*.vmt" then
			return mockFiles
		end
		return {}
	end,
}

local loader, loadErr = loadfile(ROOT .. "/gamemodes/zombiesurvival/gamemode/cl_botavatar.lua")
assertTrue(loader ~= nil, "load cl_botavatar.lua: " .. tostring(loadErr))
loader()

-- 1. ExtractBotAvatarCode
assertEq(gm:ExtractBotAvatarCode("狼少年今天也在說謊LSN"), "LSN", "basic Chinese + uppercase pinyin")
assertEq(gm:ExtractBotAvatarCode("狼少年今天也在說謊LSN(2)"), "LSN", "duplicate suffix (2)")
assertEq(gm:ExtractBotAvatarCode("狼少年今天也在說謊LSN (3) "), "LSN", "trailing space + duplicate suffix")
assertEq(gm:ExtractBotAvatarCode("机械哨兵ROBOT"), "ROBOT", "ROBOT suffix")
assertEq(gm:ExtractBotAvatarCode("纯中文没有拼音"), nil, "pure Chinese returns nil")
assertEq(gm:ExtractBotAvatarCode(""), nil, "empty string returns nil")
assertEq(gm:ExtractBotAvatarCode(nil), nil, "nil returns nil")

-- 2. Dedicated avatar match (case-insensitive)
assertEq(gm:GetBotAvatarByNick("狼少年今天也在說謊LSN"), "botavatar/LSN", "exact LSN match")
assertEq(gm:GetBotAvatarByNick("狼少年今天也在說謊lsn"), "botavatar/LSN", "lowercase lsn -> LSN.vmt")
assertEq(gm:GetBotAvatarByNick("狼少年今天也在說謊LSN(2)"), "botavatar/LSN", "LSN(2) -> LSN.vmt")
assertEq(gm:GetBotAvatarByNick("机械哨兵ROBOT"), "botavatar/robot", "uppercase ROBOT -> robot.vmt")
assertEq(gm:GetBotAvatarByNick("测试Kemiya"), "botavatar/kemiya", "mixed-case Kemiya -> kemiya.vmt")
assertEq(gm:GetBotAvatarByNick("测试ODOKO"), "botavatar/odoko", "uppercase ODOKO -> odoko.vmt")

-- 3. Deterministic fallback & dedicated avatar isolation
local dedicated = {
	["botavatar/LSN"] = true,
	["botavatar/kemiya"] = true,
	["botavatar/odoko"] = true,
	["botavatar/robot"] = true,
}
local fallbackA1 = gm:GetBotAvatarByNick("夜行猫头鹰YXM")
local fallbackA2 = gm:GetBotAvatarByNick("夜行猫头鹰YXM")
assertEq(fallbackA1, fallbackA2, "fallback is deterministic for same nick")
assertTrue(not dedicated[fallbackA1], "fallback must not steal dedicated named avatar: " .. tostring(fallbackA1))

local fallbackNoCode = gm:GetBotAvatarByNick("无拼音机器人")
assertTrue(not dedicated[fallbackNoCode], "no-code fallback must not steal dedicated named avatar: " .. tostring(fallbackNoCode))

-- 4. Empty folder fallback
mockFiles = {}
gm:ReloadBotAvatarCache()
assertEq(gm:GetBotAvatarByNick("狼少年今天也在說謊LSN"), "botavatar/odoko", "empty dir falls back to DEFAULT_BOT_AVATAR")

-- 5. Validate d3bot/names/zs_chinese.lua
_G.D3bot = {}
local namesLoader, namesErr = loadfile(ROOT .. "/gamemodes/zombiesurvival/gamemode/d3bot/names/zs_chinese.lua")
assertTrue(namesLoader ~= nil, "load zs_chinese.lua: " .. tostring(namesErr))
namesLoader()

assertTrue(type(D3bot.Names) == "table" and #D3bot.Names >= 20, "zs_chinese.lua should define at least 20 names")

local seenNames = {}
local seenCodes = {}
local hasLSN = false
for i, name in ipairs(D3bot.Names) do
	assertTrue(type(name) == "string" and name ~= "", "name #" .. i .. " must be non-empty string")
	assertTrue(not seenNames[name], "duplicate bot name: " .. name)
	seenNames[name] = true

	local code = gm:ExtractBotAvatarCode(name)
	assertTrue(code ~= nil and #code >= 2, "bot name missing pinyin code suffix: " .. name)
	local lc = string.lower(code)
	assertTrue(not seenCodes[lc], "duplicate pinyin code '" .. code .. "' on " .. name)
	seenCodes[lc] = true

	if name == "狼少年今天也在說謊LSN" then
		hasLSN = true
	end
end
assertTrue(hasLSN, "zs_chinese.lua must include 狼少年今天也在說謊LSN")

-- 6. Verify real materials/botavatar/*.vmt + *.vtf pairing on disk for EVERY name in zs_chinese.lua
local avatarDir = ROOT .. "/gamemodes/zombiesurvival/content/materials/botavatar/"
local diskByLower = {}
local p = io.popen('ls "' .. avatarDir .. '"/*.vmt 2>/dev/null')
assertTrue(p ~= nil, "list botavatar dir")
for line in p:lines() do
	local stem = string.match(line, "([^/]+)%.vmt$")
	if stem then
		diskByLower[string.lower(stem)] = stem
	end
end
p:close()

for _, name in ipairs(D3bot.Names) do
	local code = gm:ExtractBotAvatarCode(name)
	local stem = diskByLower[string.lower(code)]
	assertTrue(stem ~= nil, "missing .vmt for bot name " .. name .. " (code " .. tostring(code) .. ")")
	local vtf = io.open(avatarDir .. stem .. ".vtf", "rb")
	assertTrue(vtf ~= nil, "missing .vtf for " .. stem)
	local hdr = vtf:read(20)
	vtf:close()
	assertTrue(hdr ~= nil and string.sub(hdr, 1, 4) == "VTF\0", "invalid VTF signature for " .. stem)
end

-- 7. Verify UTF-8 length of "狼少年今天也在說謊LSN" is 12 chars / 30 bytes (would have been broken by byte truncation)
local lsnNick = "狼少年今天也在說謊LSN"
local _, charCount = string.gsub(lsnNick, "[^\128-\191]", "")
assertEq(#lsnNick, 30, "LSN nick byte length")
assertEq(charCount, 12, "LSN nick UTF-8 char length")

-- 8. Verify sv_config.lua keeps default upstream bot name file (fng_usernames)
local cfgFile = io.open(ROOT .. "/gamemodes/zombiesurvival/gamemode/d3bot/sv_config.lua", "r")
assertTrue(cfgFile ~= nil, "sv_config.lua readable")
local cfgContent = cfgFile:read("*a")
cfgFile:close()
assertTrue(string.find(cfgContent, 'D3bot%.BotNameFile%s*=%s*"fng_usernames"') ~= nil, "sv_config.lua must default D3bot.BotNameFile = \"fng_usernames\"")

print("[PASS] 38_bot_avatar_and_names: all assertions passed (" .. #D3bot.Names .. " Chinese bot names verified)")
