D3bot.Names = D3bot.Names or {"Bot"}

local names = {}

-- Resolve an explicit Lua include path so D3bot.LoadNameFile() works both during
-- boot and when invoked later from ConVar callbacks / InitPostEntity / lua_run.
local function resolveNameFileIncludePath(nameFile)
	local relPath = "names/" .. nameFile .. ".lua"
	local searchRoot = D3bot.LuaSearchRoot or "d3bot/"
	local includePrefix = D3bot.IncludePrefix or "d3bot/"
	local candidates = {
		searchRoot .. relPath,
		includePrefix .. relPath,
		relPath,
	}

	if file and file.Exists then
		for _, candidate in ipairs(candidates) do
			if file.Exists(candidate, "LUA") then
				return candidate
			end
		end
		if file.Exists("gamemodes/" .. searchRoot .. relPath, "LUA") then
			return searchRoot .. relPath
		end
		return nil
	end

	return relPath
end

function D3bot.LoadNameFile(nameFile)
	if not nameFile or nameFile == "" then return false end
	if not string.match(nameFile, "^[%w_%-]+$") then
		ErrorNoHalt("[D3bot] Invalid name file: " .. tostring(nameFile) .. "\n")
		return false
	end

	local includePath = resolveNameFileIncludePath(nameFile)
	if not includePath then
		ErrorNoHalt("[D3bot] Name file not found: " .. (D3bot.LuaSearchRoot or "d3bot/") .. "names/" .. nameFile .. ".lua\n")
		return false
	end

	local prevNames = D3bot.Names
	local sentinel = {}
	D3bot.Names = sentinel
	include(includePath)
	if D3bot.Names == sentinel or type(D3bot.Names) ~= "table" or #D3bot.Names == 0 then
		D3bot.Names = (type(prevNames) == "table" and #prevNames > 0) and prevNames or {"Bot"}
		ErrorNoHalt("[D3bot] Failed to load name file: " .. tostring(includePath) .. "\n")
		return false
	end

	D3bot.LoadedNameFile = nameFile
	names = {}
	return true
end

do
	local initialNameFile = D3bot.BotNameFile
	if GetConVar then
		local cv = GetConVar("d3bot_name_file")
		local override = cv and cv:GetString() or ""
		if override ~= "" then
			initialNameFile = override
		end
	end
	if initialNameFile and initialNameFile ~= "" then
		if not D3bot.LoadNameFile(initialNameFile) and initialNameFile ~= D3bot.BotNameFile then
			D3bot.LoadNameFile(D3bot.BotNameFile)
		end
	end
end

local function getUsernames()
	local usernames = {}
	for k, v in pairs(player.GetAll()) do
		usernames[v:Nick()] = v
	end
	return usernames
end

function D3bot.GetUsername()
	local usernames = getUsernames()

	if #names == 0 then
		local source = D3bot.Names
		if type(source) ~= "table" or #source == 0 then source = {"Bot"} end
		names = table.Copy(source)
	end
	local name = table.remove(names, math.random(#names))

	if usernames[name] then
		local number = 2
		while usernames[name .. "(" .. number .. ")"] do
			number = number + 1
		end
		return name .. "(" .. number .. ")"
	end
	return name
end
