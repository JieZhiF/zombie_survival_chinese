function D3bot.D3botNavAvailableAndActive()
	local liveMesh = D3bot.GetLiveMapNavMesh and D3bot.GetLiveMapNavMesh()
	if not liveMesh or not liveMesh.ItemById then return false end
	return next(liveMesh.ItemById) ~= nil
end

function D3bot.SourceNavAvailableAndActive()
	if not D3bot.ValveNav then return false end
	if not file.Exists("maps/" .. game.GetMap() .. ".nav", "GAME") then return false end
	if D3bot.UseConsoleBots then return false end
	return true
end

function D3bot.DesiredNavmeshType()
	local d3botNav = D3bot.D3botNavAvailableAndActive()
	local sourceNav = D3bot.SourceNavAvailableAndActive()

	local navType = (d3botNav and "D3botNav") or (sourceNav and "SourceNav") or ""

	if D3bot.ValveNavOverride and sourceNav then
		navType = "SourceNav"
	end

	return navType
end

function D3bot.IsEnabled()
	if engine.ActiveGamemode() ~= "zombiesurvival" then return false end
	local navmeshType = D3bot.DesiredNavmeshType()
	if navmeshType == "" then return false end
	return true
end

function D3bot.RefreshNavmeshState()
	D3bot.IsEnabledCached = D3bot.IsEnabled()
	D3bot.DesiredNavmeshTypeCached = D3bot.DesiredNavmeshType()
	D3bot.UsingSourceNav = (D3bot.DesiredNavmeshTypeCached == "SourceNav")
	return D3bot.DesiredNavmeshTypeCached
end

D3bot.RefreshNavmeshState()

if D3bot.DesiredNavmeshTypeCached ~= "" then
	print(string.format("D3bot: Using navmesh type %q.", D3bot.DesiredNavmeshTypeCached))
else
	print("D3bot: No navmesh available.")
end

if D3bot.UsingSourceNav then
	hook.Add("InitPostEntity", "D3bot.LoadValveNavMesh", function()
		navmesh.Load()
	end)
end
