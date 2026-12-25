D3bot.Names = D3bot.Names or {"Bot"}

local names = {}

-- GMod resolves include() relative to the currently executing file (sv_names.lua),
-- so "names/<BotNameFile>.lua" works in both standalone and embedded modes.
function D3bot.LoadNameFile(nameFile)
	if not nameFile or nameFile == "" then return false end
	if not string.match(nameFile, "^[%w_%-]+$") then
		ErrorNoHalt("[D3bot] Invalid name file: " .. tostring(nameFile) .. "\n")
		return false
	end

	local relPath = "names/" .. nameFile .. ".lua"
	local searchRoot = D3bot.LuaSearchRoot or "d3bot/"
	local exists = true
	if file and file.Exists then
		exists = file.Exists(searchRoot .. relPath, "LUA")
			or file.Exists("gamemodes/" .. searchRoot .. relPath, "LUA")
	end
	if not exists then
		ErrorNoHalt("[D3bot] Name file not found: " .. searchRoot .. relPath .. "\n")
		return false
	end

	local prevNames = D3bot.Names
	D3bot.Names = {"Bot"}
	include(relPath)
	if type(D3bot.Names) ~= "table" or #D3bot.Names == 0 then
		D3bot.Names = prevNames or {"Bot"}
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
