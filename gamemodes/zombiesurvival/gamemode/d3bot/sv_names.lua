D3bot.Names = {"Bot"}

-- GMod resolves include() relative to the currently executing file (sv_names.lua),
-- so "names/<BotNameFile>.lua" works in both standalone and embedded modes.
if D3bot.BotNameFile then
	local relPath = "names/" .. D3bot.BotNameFile .. ".lua"
	local searchRoot = D3bot.LuaSearchRoot or "d3bot/"
	local exists = true
	if file and file.Exists then
		exists = file.Exists(searchRoot .. relPath, "LUA")
			or file.Exists("gamemodes/" .. searchRoot .. relPath, "LUA")
	end
	if exists then
		include(relPath)
	else
		ErrorNoHalt("[D3bot] Name file not found: " .. searchRoot .. relPath .. "\n")
	end
end

local function getUsernames()
	local usernames = {}
	for k, v in pairs(player.GetAll()) do
		usernames[v:Nick()] = v
	end
	return usernames
end

local names = {}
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
