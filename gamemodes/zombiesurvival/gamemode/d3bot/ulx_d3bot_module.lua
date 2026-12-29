--[[
    DEbot ULX 聊天与控制台指令模块

    游戏内位置：聊天输入 `!human`、`!botmod`、`!botmodperm`、`!bot <子命令>` 或服务端控制台 `ulx d3bot ...`
    文件位置：
        本文件    d3bot/ulx_d3bot_module.lua            全部 ULX 指令注册与权限校验
        关联      lua/ulx/modules/sh/ulx_zs_builtin_bot.lua  外部让位检查并转发装载本文件
                  d3bot/languages/d3bot_chinesesim.lua  中英文指令回复翻译键
                  其余见 docs/ai/index.md
    常改：
        指令注册辅助    registerCmd      指令注册区，L227
        数量修正处理    applyBotMod      人口控制指令区，L265
    区域：
        1 防重入与回执辅助  2 玩家自赎(!human)  3 人口与波次管理
        4 导航网格编辑指令  5 追踪面板与道具管理
]]

-- Double-load guard (standalone addon + embedded ZS module may both try to load this file).
if D3bot and D3bot._ULXLoaded then return end
if D3bot then D3bot._ULXLoaded = true else
	if _G.D3bot_ULXLoadedEarly then return end
	_G.D3bot_ULXLoadedEarly = true
end

-- Console-safe reply: RCON / server console callers are not valid entities.
local function reply(caller, msg)
	if IsValid(caller) then
		caller:ChatPrint(msg)
	else
		print(msg)
	end
end

-- Commands that need a physical player (position / eye trace).
local function requirePlayer(caller)
	if IsValid(caller) and caller:IsPlayer() then return true end
	print("This command can only be used by an in-game player.")
	return false
end
if engine.ActiveGamemode() == "zombiesurvival" then
	hook.Add("PlayerSpawn", "!human info", function(pl)
		if not D3bot.IsEnabledCached or not D3bot.IsSelfRedeemEnabled or pl:Team() ~= TEAM_UNDEAD or LASTHUMAN or GAMEMODE.ZombieEscape or GAMEMODE:GetWave() > D3bot.SelfRedeemWaveMax then return end
		local hint = translate.ClientFormat(pl, "D3bot_redeemwave", D3bot.SelfRedeemWaveMax + 1)
		pl:PrintMessage(HUD_PRINTCENTER, hint)
		pl:ChatPrint(hint)
	end)
	
	function ulx.giveHumanLoadout(pl)
		pl:Give("weapon_zs_fists")
		pl:Give("weapon_zs_peashooter")
		pl:GiveAmmo(50, "pistol")
	end
	
	function ulx.tryBringToHumans(pl)
		local potSpawnTgts = team.GetPlayers(TEAM_HUMAN)
		for i = 1, 5 do
			local potSpawnTgtOrNil = table.Random(potSpawnTgts)
			if IsValid(potSpawnTgtOrNil) and not util.TraceHull{
				start = potSpawnTgtOrNil:GetPos(),
				endpos = potSpawnTgtOrNil:GetPos(),
				mins = pl:OBBMins(),
				maxs = pl:OBBMaxs(),
				filter = potSpawnTgts,
				mask = MASK_PLAYERSOLID }.Hit then
				pl:SetPos(potSpawnTgtOrNil:GetPos())
				break
			end
		end
	end
	
	-- Keyed by SteamID64 (UniqueID as fallback), so reconnecting can't reset cooldown and tier.
	local nextByKey = {}
	local tierByKey = {}
	local function getPlKey(pl)
		return pl:SteamID64() or tostring(pl:UniqueID())
	end
	hook.Add("PreRestartRound", "D3bot_ULX_HumanCooldownReset", function()
		nextByKey = {}
		tierByKey = {}
	end)
	function ulx.human(pl)
		if not IsValid(pl) then print("!human can only be used by an in-game player.") return end
		local plKey = getPlKey(pl)
		if not D3bot.IsEnabledCached then
			local response = translate.ClientGet(pl, "D3bot_botmapsonly")
			pl:ChatPrint(response)
			pl:PrintMessage(HUD_PRINTCENTER, response)
			return
		end
		if not D3bot.IsSelfRedeemEnabled then
			local response = translate.ClientGet(pl, "D3bot_selfredeemdisabled")
			pl:ChatPrint(response)
			pl:PrintMessage(HUD_PRINTCENTER, response)
			return
		end
		if GAMEMODE:GetWave() > D3bot.SelfRedeemWaveMax then
			local response = translate.ClientFormat(pl, "D3bot_toolate", D3bot.SelfRedeemWaveMax + 1)
			pl:ChatPrint(response)
			pl:PrintMessage(HUD_PRINTCENTER, response)
			return
		end
		if pl:Team() == TEAM_HUMAN then
			local response = translate.ClientGet(pl, "D3bot_alreadyhum")
			pl:ChatPrint(response)
			pl:PrintMessage(HUD_PRINTCENTER, response)
			return
		end
		if pl:Team() ~= TEAM_UNDEAD then
			pl:ChatPrint("This command can only be used by zombies.")
			return
		end
		local remainingTime = (nextByKey[plKey] or 0) - CurTime()
		if remainingTime > 0 then
			local response = translate.ClientFormat(pl, "D3bot_selfredeemrecenty", math.ceil(remainingTime))
			pl:ChatPrint(response)
			pl:PrintMessage(HUD_PRINTCENTER, response)
			return
		end
		if GAMEMODE.RoundEnded then
			return
		end
		if LASTHUMAN then
			local response = translate.ClientGet(pl, "D3bot_noredeemlasthuman")
			pl:ChatPrint(response)
			pl:PrintMessage(HUD_PRINTCENTER, response)
			return
		end
		if GAMEMODE.ZombieEscape then
			local response = translate.ClientGet(pl, "D3bot_noredeemzombieescape")
			pl:ChatPrint(response)
			pl:PrintMessage(HUD_PRINTCENTER, response)
			return
		end
		local nextTier = (tierByKey[plKey] or 0) + 1
		tierByKey[plKey] = nextTier
		local cooldown = nextTier * 30
		nextByKey[plKey] = CurTime() + cooldown
		local response = translate.ClientFormat(pl, "D3bot_selfredeemcooldown", math.ceil(cooldown))
		pl:ChatPrint(response)
		pl:PrintMessage(HUD_PRINTCENTER, response)
		pl:ChangeTeam(TEAM_HUMAN)
		pl:SetDeaths(0)
		pl:SetPoints(0)
		pl:DoHulls()
		pl:UnSpectateAndSpawn()
		pl:StripWeapons()
		pl:StripAmmo()
		ulx.giveHumanLoadout(pl)
		ulx.tryBringToHumans(pl)
	end
	local cmd = ulx.command("Zombie Survival", "ulx human", ulx.human, "!human", true)
	cmd:defaultAccess(ULib.ACCESS_ALL)
	cmd:help("If you're a zombie, you can use this command to instantly respawn as a human with a default loadout.")

	function ulx.killnests(caller)
		local nests = ents.FindByClass("prop_creepernest")
		local killedCount = 0

		for _, nest in ipairs(nests) do
			if IsValid(nest) then
				nest:Remove()
				killedCount = killedCount + 1
			end
		end

		if killedCount > 0 then
			if IsValid(caller) then
				reply(caller, "Removed " .. killedCount .. " zombie nest(s).")
			else
				print("Removed " .. killedCount .. " zombie nest(s).")
			end
			-- Notify all players
			for _, pl in ipairs(player.GetAll()) do
				if not pl:IsBot() then
					pl:PrintMessage(HUD_PRINTTALK, "[ADMIN] " .. killedCount .. " zombie nest(s) destroyed.")
				end
			end
		else
			if IsValid(caller) then
				reply(caller, "No zombie nests found.")
			else
				print("No zombie nests found.")
			end
		end
	end
	local killnests = ulx.command("ZS ULX Commands", "ulx killnests", ulx.killnests, "!killnests")
	killnests:defaultAccess(ULib.ACCESS_ADMIN)
	killnests:help("Removes all zombie nests from the map.")

	---------------------------------
	-- ZS ULX Commands
	---------------------------------

	-- Extend the current wave to 100 hours from now
	function ulx.waveduration100h(caller)
		-- Check if we're in a wave
		local currentWave = GAMEMODE:GetWave()
		if currentWave < 1 then
			local msg = "Cannot extend wave duration - no wave is active yet (still in wave 0 preparation)."
			if IsValid(caller) then
				reply(caller, msg)
			else
				print(msg)
			end
			return
		end

		-- Set wave end to 100 hours from now (360000 seconds)
		local duration = 360000
		local newEndTime = CurTime() + duration

		-- Use the gamemode's SetWaveEnd function
		GAMEMODE:SetWaveEnd(newEndTime)

		local message = "Wave " .. currentWave .. " extended to 100 hours from now."
		if IsValid(caller) then
			reply(caller, message)
		else
			print(message)
		end

		-- Notify all players
		for _, pl in ipairs(player.GetAll()) do
			if not pl:IsBot() and pl ~= caller then
				pl:PrintMessage(HUD_PRINTTALK, "[ADMIN] " .. message)
			end
		end
	end
	local waveduration100h = ulx.command("ZS ULX Commands", "ulx waveduration100h", ulx.waveduration100h, "!waveduration100h")
	waveduration100h:defaultAccess(ULib.ACCESS_ADMIN)
	waveduration100h:help("Extends the current wave to 100 hours from now.")
end

local function registerCmd(camelCaseName, access, ...)
	local func
	local params = {}
	for idx, arg in ipairs{ ... } do
		if istable(arg) then
			table.insert(params, arg)
		elseif isfunction(arg) then
			func = arg
			break
		else
			break
		end
	end
	ulx["d3bot" .. camelCaseName] = func
	local cmdStr = (access == ULib.ACCESS_SUPERADMIN and "d3bot " or "") .. camelCaseName:lower()
	local chatStr = (access == ULib.ACCESS_SUPERADMIN and "bot " or "") .. camelCaseName:lower()
	local cmd = ulx.command("D3bot", cmdStr, func, "!" .. chatStr)
	for i, param in ipairs(params) do cmd:addParam(param) end
	cmd:defaultAccess(access)
end
local function registerSuperadminCmd(camelCaseName, ...) registerCmd(camelCaseName, ULib.ACCESS_SUPERADMIN, ...) end
local function registerAdminCmd(camelCaseName, ...) registerCmd(camelCaseName, ULib.ACCESS_ADMIN, ...) end

local plsParam = { type = ULib.cmds.PlayersArg }
local numParam = { type = ULib.cmds.NumArg }
local strParam = { type = ULib.cmds.StringArg }
local strRestParam = { type = ULib.cmds.StringArg, ULib.cmds.takeRestOfLine }
local optionalStrParam = { type = ULib.cmds.StringArg, ULib.cmds.optional }

---@param n number
---@return string
local function formatBotModFormula(n)
	return "[formula + (" .. tostring(n) .. ")]"
end

---@param caller Player|nil
---@param num number
---@param permanent boolean
local function applyBotMod(caller, num, permanent)
	local former = D3bot.ZombiesCountAddition or 0
	local nextVal = math.Round(num)
	if permanent then
		local cvZombiesMod = GetConVar and GetConVar("d3bot_zombies_mod")
		if cvZombiesMod then
			cvZombiesMod:SetInt(nextVal)
		end
	end
	-- 当 permanent == false 时仅对当前地图生效，换图自动还原。
	D3bot.ZombiesCountAddition = nextVal

	local key = permanent and "D3bot_botmod_perm" or "D3bot_botmod_temp"
	local fallback = permanent
		and "Permanent zombie count modifier (d3bot_zombies_mod) changed from %s to %s."
		or "Map zombie count modifier changed from %s to %s (current map only; use !botmodperm for permanent)."
	local a, b = formatBotModFormula(former), formatBotModFormula(nextVal)
	local msg
	if translate and translate.ClientFormat and IsValid(caller) then
		msg = translate.ClientFormat(caller, key, a, b)
	elseif translate and translate.Format then
		msg = translate.Format(key, a, b)
	end
	if not msg or msg == "" or msg == key then
		msg = string.format(fallback, a, b)
	end
	reply(caller, msg)
end

registerAdminCmd("BotMod", numParam, function(caller, num)
	applyBotMod(caller, num, false)
end)

do
	local function botModPermHandler(caller, num)
		applyBotMod(caller, num, true)
	end
	ulx.d3botBotModPerm = botModPermHandler
	local permCmd = ulx.command("D3bot", "d3bot botmodperm", botModPermHandler, "!botmodperm")
	permCmd:addParam(numParam)
	permCmd:defaultAccess(ULib.ACCESS_SUPERADMIN)
end

registerSuperadminCmd("ViewMesh", plsParam, function(caller, pls) for k, pl in pairs(pls) do D3bot.SetMapNavMeshUiSubscription(pl, "view") end end)
registerSuperadminCmd("EditMesh", plsParam, function(caller, pls) for k, pl in pairs(pls) do D3bot.SetMapNavMeshUiSubscription(pl, "edit") end end)
registerSuperadminCmd("ViewMeshSpec", plsParam, function(caller, pls) for k, pl in pairs(pls) do D3bot.SetMapNavMeshUiSubscription(pl, "view", true) end end)
registerSuperadminCmd("EditMeshSpec", plsParam, function(caller, pls) for k, pl in pairs(pls) do D3bot.SetMapNavMeshUiSubscription(pl, "edit", true) end end)
registerSuperadminCmd("HideMesh", plsParam, function(caller, pls) for k, pl in pairs(pls) do D3bot.SetMapNavMeshUiSubscription(pl, nil) end end)

registerSuperadminCmd("SaveMesh", function(caller)
	local ok, backupPath = D3bot.SaveMapNavMesh()
	if not ok then
		reply(caller, "[DEbot] Save failed.")
		return
	end
	local extra = backupPath and (" (backup: data/" .. backupPath .. ")") or ""
	reply(caller, "[DEbot] Draft saved" .. extra .. ". Run !bot publishmesh or d3bot_nav_publish to apply to live bots.")
end)
registerSuperadminCmd("PublishMesh", function(caller)
	if D3bot.PublishDraftToLive and D3bot.PublishDraftToLive() then
		reply(caller, "[DEbot] Published draft navmesh to live bots and refreshed FlowField.")
	else
		reply(caller, "[DEbot] Publish failed.")
	end
end)
registerSuperadminCmd("UndoMesh", function(caller)
	if not D3bot.UndoNavMeshDraft then return end
	local ok, label = D3bot.UndoNavMeshDraft()
	if ok then
		D3bot.UpdateMapNavMeshUiSubscribers()
		reply(caller, "[DEbot] Undone: " .. tostring(label or "edit"))
	else
		reply(caller, "[DEbot] Nothing to undo.")
	end
end)
registerSuperadminCmd("RedoMesh", function(caller)
	if not D3bot.RedoNavMeshDraft then return end
	local ok, label = D3bot.RedoNavMeshDraft()
	if ok then
		D3bot.UpdateMapNavMeshUiSubscribers()
		reply(caller, "[DEbot] Redone: " .. tostring(label or "edit"))
	else
		reply(caller, "[DEbot] Nothing to redo.")
	end
end)
registerSuperadminCmd("ReloadMesh", function(caller)
	D3bot.LoadMapNavMesh()
	D3bot.UpdateMapNavMeshUiSubscribers()
	reply(caller, "Reloaded.")
end)
registerSuperadminCmd("ValidateMesh", function(caller)
	if not D3bot.NavValidator or not D3bot.NavValidator.Validate then
		reply(caller, "[DEbot] Validator unavailable.")
		return
	end
	local report = D3bot.NavValidator.Validate(D3bot.GetDraftMapNavMesh())
	if IsValid(caller) and D3bot.SendNavValidateReport then
		D3bot.SendNavValidateReport(caller, report)
	end
	local c = report.counts or {}
	reply(caller, string.format("[DEbot] Validation: %d total (%d errors, %d warnings, %d info).",
		c.total or 0, c.error or 0, c.warn or 0, c.info or 0))
end)
registerSuperadminCmd("GenerateMesh", function(caller)
	if not requirePlayer(caller) then return end
	D3bot.GenerateAndConvertNavmesh(caller:GetPos(), caller:IsOnGround(), function()
		D3bot.UpdateMapNavMeshUiSubscribers()
	end)
end)
registerSuperadminCmd("RefreshMeshView", function(caller)
	D3bot.UpdateMapNavMeshUiSubscribers()
	reply(caller, "Refreshed.")
end)

registerSuperadminCmd("SetParam", strParam, strParam, optionalStrParam, function(caller, id, name, serializedNumOrStrOrEmpty)
	D3bot.TryCatch(function()
		local draft = D3bot.GetDraftMapNavMesh()
		local item = draft.ItemById[D3bot.DeserializeNavMeshItemId(id)]
		if not item then error("Invalid item ID.") end
		if D3bot.PushNavMeshUndoSnapshot then D3bot.PushNavMeshUndoSnapshot("设置参数 " .. tostring(name)) end
		item:SetParam(name, serializedNumOrStrOrEmpty)
		if IsValid(caller) and D3bot.SetLastMapNavMeshParam then
			D3bot.SetLastMapNavMeshParam(caller, name, serializedNumOrStrOrEmpty)
		end
		draft:InvalidateCache()
		D3bot.UpdateMapNavMeshUiSubscribers()
	end, function(errorMsg)
		reply(caller, "Error. Re-check your parameters.")
	end)
end)

registerSuperadminCmd("SetMapParam", strParam, optionalStrParam, function(caller, name, serializedNumOrStrOrEmpty)
	D3bot.TryCatch(function()
		if D3bot.PushNavMeshUndoSnapshot then D3bot.PushNavMeshUndoSnapshot("设置地图参数 " .. tostring(name)) end
		D3bot.GetDraftMapNavMesh():SetParam(name, serializedNumOrStrOrEmpty)
		D3bot.SaveMapNavMeshParams()
		if D3bot.SyncMapParamToLive then D3bot.SyncMapParamToLive(name, serializedNumOrStrOrEmpty) end
		if string.lower(name) == "botmod" then
			if D3bot and D3bot.EnsureForcedCadeBots then
				D3bot.EnsureForcedCadeBots()
			end
		end
		if D3bot.BroadcastNavMeshEditorState then D3bot.BroadcastNavMeshEditorState() end
	end, function(errorMsg)
		reply(caller, "Error. Re-check your parameters.")
	end)
end)

registerSuperadminCmd("ViewPath", plsParam, strParam, strParam, function(caller, pls, startNodeId, endNodeId)
	if D3bot.UsingSourceNav then
		reply(caller, "This command is not available when using source navmeshes.")
		return
	end

	local startId = D3bot.DeserializeNavMeshItemId(startNodeId)
	local endId = D3bot.DeserializeNavMeshItemId(endNodeId)
	local abilities = {Walk = true, Jump = 250, Height = 72}
	local shown = 0
	for k, pl in pairs(pls) do
		-- Each target sees the mesh it is subscribed to: editors see the draft, everybody else the live mesh.
		local isEditor = D3bot.IsMapNavMeshEditor and D3bot.IsMapNavMeshEditor(pl)
		local nodeById = (isEditor and D3bot.GetDraftMapNavMesh() or D3bot.GetLiveMapNavMesh()).NodeById
		local startNode = nodeById[startId]
		local endNode = nodeById[endId]
		if not startNode or not endNode then
			reply(caller, "Not all specified nodes exist (for " .. tostring(pl:Nick()) .. ").")
		else
			local path = D3bot.GetBestMeshPathOrNil(startNode, endNode, nil, nil, abilities)
			if not path then
				reply(caller, "Couldn't find any path for the two specified nodes (for " .. tostring(pl:Nick()) .. ").")
			else
				D3bot.ShowMapNavMeshPath(pl, path)
				shown = shown + 1
			end
		end
	end
end)

registerSuperadminCmd("DebugPath", plsParam, optionalStrParam, function(caller, pls, serializedEntIdxOrEmpty)
	if D3bot.UsingSourceNav then
		reply(caller, "This command is not available when using source navmeshes.")
		return
	end

	if serializedEntIdxOrEmpty == "" and not requirePlayer(caller) then return end
	local ent = serializedEntIdxOrEmpty == "" and caller:GetEyeTrace().Entity or Entity(tonumber(serializedEntIdxOrEmpty) or -1)
	if not IsValid(ent) then
		reply(caller, "No entity cursored or invalid entity index specified.")
		return
	end
	reply(caller, "Debugging path from player to " .. tostring(ent) .. ".")
	for k, pl in pairs(pls) do D3bot.ShowMapNavMeshPath(pl, pl, ent) end
end)

registerSuperadminCmd("ResetPath", plsParam, function(caller, pls) for k, pl in pairs(pls) do D3bot.HideMapNavMeshPath(pl) end end)

registerAdminCmd("Tracert", optionalStrParam, function(caller, targetArg)
	if not requirePlayer(caller) then return end
	if not D3bot.Tracert or not D3bot.Tracert.HandleCommand then
		reply(caller, "[DEbot] Tracert module is not loaded.")
		return
	end
	local trimmed = isstring(targetArg) and string.Trim(targetArg) or ""
	local args = (trimmed ~= "") and { trimmed } or { "menu" }
	D3bot.Tracert.HandleCommand(caller, args)
end)

registerSuperadminCmd("KickBot", strRestParam, function(caller, botName)
	local targetBot = nil
	for _, pl in ipairs(player.GetAll()) do
		if pl:IsBot() and string.find(string.lower(pl:Nick()), string.lower(botName), 1, true) then
			targetBot = pl
			break
		end
	end

	if targetBot then
		local botNick = targetBot:Nick()
		local botTeam = targetBot:Team() == TEAM_HUMAN and "Human" or (targetBot:Team() == TEAM_UNDEAD and "Zombie" or "Spectator")
		targetBot:Kick("Kicked by admin (!bot kickbot)")

		if IsValid(caller) then
			reply(caller, "Kicked bot: " .. botNick .. " (" .. botTeam .. " team)")
		else
			print("Kicked bot: " .. botNick .. " (" .. botTeam .. " team)")
		end
	else
		if IsValid(caller) then
			reply(caller, "No bot found matching name: " .. botName)
		else
			print("No bot found matching name: " .. botName)
		end
	end
end)

registerSuperadminCmd("KickZombies", function(caller)
	local kickedCount = 0
	for _, pl in ipairs(player.GetAll()) do
		if pl:IsBot() and pl:Team() == TEAM_UNDEAD then
			pl:Kick("Kicked by admin (!bot kickzombies)")
			kickedCount = kickedCount + 1
		end
	end

	if kickedCount > 0 then
		if IsValid(caller) then
			reply(caller, "Kicked " .. kickedCount .. " zombie bot(s).")
		else
			print("Kicked " .. kickedCount .. " zombie bot(s).")
		end
		-- Notify all players
		for _, pl in ipairs(player.GetAll()) do
			if not pl:IsBot() then
				pl:PrintMessage(HUD_PRINTTALK, "[ADMIN] " .. kickedCount .. " zombie bot(s) kicked from server.")
			end
		end
	else
		if IsValid(caller) then
			reply(caller, "No zombie bots found to kick.")
		else
			print("No zombie bots found to kick.")
		end
	end
end)

registerSuperadminCmd("KickAllBots", function(caller)
	local kickedCount = 0
	for _, pl in ipairs(player.GetAll()) do
		if pl:IsBot() then
			pl:Kick("Kicked by admin (!bot kickallbots)")
			kickedCount = kickedCount + 1
		end
	end

	if kickedCount > 0 then
		if IsValid(caller) then
			reply(caller, "Kicked " .. kickedCount .. " bot(s) from all teams.")
		else
			print("Kicked " .. kickedCount .. " bot(s) from all teams.")
		end
		-- Notify all players
		for _, pl in ipairs(player.GetAll()) do
			if not pl:IsBot() then
				pl:PrintMessage(HUD_PRINTTALK, "[ADMIN] All bots kicked from server (" .. kickedCount .. " total).")
			end
		end
	else
		if IsValid(caller) then
			reply(caller, "No bots found to kick.")
		else
			print("No bots found to kick.")
		end
	end
end)

registerSuperadminCmd("ProtectBot", strRestParam, function(caller, botName)
	local targetBot = nil
	for _, pl in ipairs(player.GetAll()) do
		if pl:IsBot() and string.find(string.lower(pl:Nick()), string.lower(botName), 1, true) then
			targetBot = pl
			break
		end
	end

	if targetBot then
		local botNick = targetBot:Nick()
		targetBot.D3bot_Protected = true

		if IsValid(caller) then
			reply(caller, "Protected bot from auto-kick: " .. botNick)
		else
			print("Protected bot from auto-kick: " .. botNick)
		end
	else
		if IsValid(caller) then
			reply(caller, "No bot found matching name: " .. botName)
		else
			print("No bot found matching name: " .. botName)
		end
	end
end)

registerSuperadminCmd("UnprotectBot", strRestParam, function(caller, botName)
	local targetBot = nil
	for _, pl in ipairs(player.GetAll()) do
		if pl:IsBot() and string.find(string.lower(pl:Nick()), string.lower(botName), 1, true) then
			targetBot = pl
			break
		end
	end

	if targetBot then
		local botNick = targetBot:Nick()
		targetBot.D3bot_Protected = false

		if IsValid(caller) then
			reply(caller, "Unprotected bot (can be auto-kicked): " .. botNick)
		else
			print("Unprotected bot (can be auto-kicked): " .. botNick)
		end
	else
		if IsValid(caller) then
			reply(caller, "No bot found matching name: " .. botName)
		else
			print("No bot found matching name: " .. botName)
		end
	end
end)

registerSuperadminCmd("ListProtected", function(caller)
	local protectedBots = {}
	for _, pl in ipairs(player.GetAll()) do
		if pl:IsBot() and pl.D3bot_Protected then
			local teamName = pl:Team() == TEAM_HUMAN and "Human" or (pl:Team() == TEAM_UNDEAD and "Zombie" or "Spec")
			table.insert(protectedBots, pl:Nick() .. " (" .. teamName .. ")")
		end
	end

	if #protectedBots > 0 then
		if IsValid(caller) then
			reply(caller, "Protected bots (" .. #protectedBots .. "):")
			for _, info in ipairs(protectedBots) do
				reply(caller, "  - " .. info)
			end
		else
			print("Protected bots (" .. #protectedBots .. "):")
			for _, info in ipairs(protectedBots) do
				print("  - " .. info)
			end
		end
	else
		if IsValid(caller) then
			reply(caller, "No protected bots found.")
		else
			print("No protected bots found.")
		end
	end
end)

local modelOrNilByShortModel = {
	pole = "models/props_c17/signpole001.mdl",
	crate = "models/props_junk/wood_crate001a.mdl",
	barrel = "models/props_c17/oildrum001.mdl",
	oil = "models/props_c17/oildrum001_explosive.mdl",
	chair = "models/props_wasteland/controlroom_chair001a.mdl",
	couch = "models/props_c17/FurnitureCouch001a.mdl",
	bench = "models/props_c17/bench01a.mdl",
	cart = "models/props_junk/PushCart01a.mdl",
	bomb = "models/Combine_Helicopter/helicopter_bomb01.mdl",
	propane = "models/props_junk/propane_tank001a.mdl",
	saw = "models/props_junk/sawblade001a.mdl",
	bin = "models/props_junk/TrashBin01a.mdl",
	soda = "models/props_interiors/VendingMachineSoda01a.mdl",
	bucket = "models/props_junk/MetalBucket01a.mdl",
	paint = "models/props_junk/metal_paintcan001a.mdl",
	cabinet = "models/props_wasteland/controlroom_filecabinet002a.mdl",
	longbench = "models/props_wasteland/cafeteria_bench001a.mdl",
	longtable = "models/props_wasteland/cafeteria_table001a.mdl",
	container = "models/props_wasteland/cargo_container01.mdl",
	opencontainer = "models/props_wasteland/cargo_container01b.mdl",
	tub = "models/props_wasteland/laundry_cart001.mdl",
	ushelf = "models/props_wasteland/kitchen_shelf002a.mdl",
	shelf = "models/props_wasteland/kitchen_shelf001a.mdl",
	gas = "models/props_junk/gascan001a.mdl",
	skull = "models/Gibs/HGIBS.mdl",
	hula = "models/props_lab/huladoll.mdl",
	sign = "models/props_lab/bewaredog.mdl",
	ravenholm = "models/props_junk/ravenholmsign.mdl",
	can = "models/props_junk/PopCan01a.mdl",
	plasticcrate = "models/props_junk/PlasticCrate01a.mdl",
	tire = "models/props_vehicles/carparts_tire01a.mdl",
	register = "models/props_c17/cashregister01a.mdl",
	horse = "models/props_c17/statue_horse.mdl",
	bust = "models/props_combine/breenbust.mdl",
	battery = "models/items/car_battery01.mdl",
	desk = "models/props_interiors/Furniture_Desk01a.mdl",
	ovalbucket = "models/props_junk/MetalBucket02a.mdl",
	blastdoor = "models/props_lab/blastdoor001a.mdl",
	board = "models/props_junk/TrashDumpster02b.mdl",
	bed = "models/props_wasteland/prison_bedframe001b.mdl",
	door = "models/props_doors/door03_slotted_left.mdl",
	pallet = "models/props_junk/wood_pallet001a.mdl",
	square = "models/props_phx/construct/metal_plate1.mdl",
	rectangle = "models/props_phx/construct/metal_plate1x2.mdl",
	beam = "models/hunter/blocks/cube025x2x025.mdl",
	cube = "models/hunter/blocks/cube05x05x05.mdl",
	ball = "models/XQM/Rails/trackball_1.mdl",
	mine = "models/Roller.mdl",
	why = "models/props_c17/furniturearmchair001a.mdl",
	grate = "models/props_wasteland/prison_celldoor001b.mdl",
	fence = "models/props_c17/fence01b.mdl",
	laundry = "models/props_wasteland/laundry_cart002.mdl",
	heavy = "models/props_c17/Lockers001a.mdl",
	fridge = "models/props_c17/FurnitureFridge001a.mdl",
	wood = "models/props_debris/wood_board07a.mdl",
	shoe = "models/props_junk/Shoe001a.mdl",
	post = "models/props_trainstation/trainstation_post001.mdl" }
local MAX_SPAWNED_PROPS = 64
local spawnedPropSet = {}
local function countSpawnedProps()
	local n = 0
	for ent in pairs(spawnedPropSet) do
		if IsValid(ent) then n = n + 1 else spawnedPropSet[ent] = nil end
	end
	return n
end
registerAdminCmd("SpawnProp", strParam, function(caller, modelOrShortModel)
	if not requirePlayer(caller) then return end
	local requested = tostring(modelOrShortModel or "")
	if requested == "" or #requested > 200 or requested:find("[;,%c]") then
		reply(caller, "Invalid model string.")
		return
	end
	local model = modelOrNilByShortModel[requested:lower()] or requested
	if not model:lower():find("%.mdl$") or model:find("..", 1, true) or not util.IsValidModel(model) then
		reply(caller, "Invalid or unknown model.")
		return
	end
	if countSpawnedProps() >= MAX_SPAWNED_PROPS then
		reply(caller, "Spawned prop limit reached (" .. MAX_SPAWNED_PROPS .. ").")
		return
	end
	local prop = ents.Create("prop_physics")
	if not IsValid(prop) then reply(caller, "Failed to create prop.") return end
	prop:SetModel(model)
	local cursoredPosOrNil = caller:GetEyeTrace().HitPos
	if cursoredPosOrNil then prop:SetPos(cursoredPosOrNil + Vector(0, 0, 10)) end
	prop:SetAngles(Angle(0, caller:EyeAngles().y, 0))
	prop:Spawn()
	spawnedPropSet[prop] = true
	if GAMEMODE.SetupProps then gamemode.Call("SetupProps") end
end)
local function getEyeEntity(pl) return pl:GetEyeTrace().Entity end
local function getNiceName(ent) return IsValid(ent) and "entity #" .. ent:EntIndex() .. " '" .. (ent:GetClass() == "prop_physics" and ent:GetModel() or ent:GetClass()) .. "'" or "invalid entity" end
registerAdminCmd("GetModel", function(caller)
	if not requirePlayer(caller) then return end
	reply(caller, getNiceName(getEyeEntity(caller)))
end)

-- Entity removal: never worlds, players or map entities. Admins may only remove props spawned with SpawnProp
-- or extra props, superadmins may remove any other non-map entity.
local removeeByKey = {}
local function getCallerKey(caller) return caller:SteamID64() or tostring(caller:UniqueID()) end
local function canRemove(caller, ent)
	if not IsValid(ent) then return false, "Invalid entity." end
	if ent:IsWorld() or ent:IsPlayer() then return false, "That entity can't be removed." end
	if ent:CreatedByMap() then return false, "Map entities can't be removed." end
	if spawnedPropSet[ent] or (D3bot.GetIsExtraProp and D3bot.GetIsExtraProp(ent)) then return true end
	if caller:IsSuperAdmin() then return true end
	return false, "Only props spawned with SpawnProp or extra props can be removed (superadmin required otherwise)."
end
registerAdminCmd("Remove", function(caller)
	if not requirePlayer(caller) then return end
	local ent = getEyeEntity(caller)
	local ok, err = canRemove(caller, ent)
	if not ok then
		removeeByKey[getCallerKey(caller)] = nil
		reply(caller, err)
		return
	end
	removeeByKey[getCallerKey(caller)] = ent
	reply(caller, "Are you sure you want to remove " .. getNiceName(ent) .. "? Use ConfirmRemove (WARNING: some may break game) to remove it or use Remove to change entity.")
end)
registerAdminCmd("ConfirmRemove", function(caller)
	if not requirePlayer(caller) then return end
	local key = getCallerKey(caller)
	local ent = removeeByKey[key]
	removeeByKey[key] = nil
	local ok, err = canRemove(caller, ent)
	if not ok then
		reply(caller, err == "Invalid entity." and "Nothing to remove, use Remove first." or err)
		return
	end
	if D3bot.TryUnsetExtraProp then D3bot.TryUnsetExtraProp(ent) end
	spawnedPropSet[ent] = nil
	ent:Remove()
	reply(caller, "Removed.")
end)
hook.Add("PlayerDisconnected", "D3bot_ULX_RemoveeCleanup", function(pl)
	if IsValid(pl) and not pl:IsBot() then removeeByKey[getCallerKey(pl)] = nil end
end)
registerAdminCmd("PropList", function(caller) for shortModel, model in pairs(modelOrNilByShortModel) do reply(caller, shortModel .. ": " .. model) end end)
registerAdminCmd("IsExtraProp", function(caller)
	if not requirePlayer(caller) then return end
	local ent = getEyeEntity(caller)
	reply(caller, tostring(D3bot.GetIsExtraProp(ent)) .. " (" .. getNiceName(ent) .. ")")
end)
registerAdminCmd("ExtraProp", function(caller)
	if not requirePlayer(caller) then return end
	local ent = getEyeEntity(caller)
	reply(caller, getNiceName(ent) .. ":")
	if D3bot.GetIsExtraProp(ent) then
		reply(caller, "It's already an extra prop.")
		return
	end
	reply(caller, D3bot.TrySetExtraProp(ent) and "It's an extra prop now." or "Failed to make it an extra prop.")
end)
registerAdminCmd("UnextraProp", function(caller)
	if not requirePlayer(caller) then return end
	local ent = getEyeEntity(caller)
	reply(caller, getNiceName(ent) .. ":")
	reply(caller, D3bot.TryUnsetExtraProp(ent) and "It's not an extra prop anymore." or "Wasn't an extra prop anyway.")
end)
registerAdminCmd("SaveExtraProps", function(caller)
	D3bot.SaveExtraProps()
	reply(caller, "Saved.")
end)
registerAdminCmd("ReloadExtraProps", function(caller)
	D3bot.ReloadExtraProps()
	reply(caller, "Reloaded.")
end)

if engine.ActiveGamemode() == "zombiesurvival" then
	registerAdminCmd("ForceClass", strRestParam, function(caller, className)
		for classKey, class in ipairs(GAMEMODE.ZombieClasses) do
			if class.Name:lower() == className:lower() then
				for _, bot in ipairs(player.GetBots()) do
					if bot:Team() == TEAM_UNDEAD and bot:GetZombieClassTable().Index ~= class.Index then
						bot:Kill()
						bot.DeathClass = class.Index
					end
				end
				break
			end
		end
	end)

	registerSuperadminCmd("Control", plsParam, function(caller, pls) for k, pl in pairs(pls) do pl:D3bot_InitializeOrReset() end end)
	registerSuperadminCmd("Uncontrol", plsParam, function(caller, pls) for k, pl in pairs(pls) do pl:D3bot_Deinitialize() end end)
end

-- TODO: Add user command to check the version of D3bot

-- Credits for the ULX fix to C0nw0nk https://github.com/C0nw0nk/Garrys-Mod-Fake-Players/blob/f9561c3f8c3dc06dddedac92dfaf437af21a9d83/addons/fakeplayers/lua/autorun/server/sv_fakeplayers.lua#L217
if (ULib and ULib.bans) then
	--ULX has some strange bug / issue with NextBot's and Player Authentication.
	--[[
	[ERROR] Unauthed player
	  1. query - [C]:-1
	   2. fn - addons/ulx-v3_70/lua/ulx/modules/slots.lua:44
		3. unknown - addons/ulib-v2_60/lua/ulib/shared/hook.lua:110
	]]
	--Fix above error by adding acception for bots to the ulxSlotsDisconnect hook.
	-- Do NOT replace the ULX hook: human players still need ULX's reserved slots handling.
	-- Wrap the original so only bots are short-circuited.
	local function wrapUlxSlots()
		local playerDisconnectedHooks = hook.GetTable()["PlayerDisconnected"]
		local current = playerDisconnectedHooks and playerDisconnectedHooks["ulxSlotsDisconnect"]
		if current == nil or current == D3bot_ULXSlotsWrapper then return end
		local wrapper
		wrapper = function(ply, ...)
			if IsValid(ply) and ply:IsBot() then return end
			return current(ply, ...)
		end
		D3bot_ULXSlotsWrapper = wrapper
		hook.Add("PlayerDisconnected", "ulxSlotsDisconnect", wrapper)
	end
	wrapUlxSlots()
	-- ULX slots may be loaded after this module.
	hook.Add("InitPostEntity", "D3bot_ULX_WrapSlots", wrapUlxSlots)
	timer.Simple(0, wrapUlxSlots)
end

-- Register Simplified Chinese translations into ulx_zs_bundle's ulx.lang system (if present).
local d3botUlxZhCN = {
	["cat.D3bot"] = "D3bot 机器人",
	["cat.Zombie Survival"] = "僵尸生存",
	["cat.ZS ULX Commands"] = "ZS 僵尸生存指令",

	["cmd_title.ulx human"] = "复活为人类 (!human)",
	["cmd_help.ulx human"] = "若当前为僵尸，可使用此指令立即以默认装备复活为人类。",
	["cmd_title.ulx killnests"] = "清除所有僵尸巢穴",
	["cmd_help.ulx killnests"] = "移除地图上所有的僵尸巢穴。",
	["cmd_title.ulx waveduration100h"] = "延长当前波次 100 小时",
	["cmd_help.ulx waveduration100h"] = "将当前波次的结束时间延长至 100 小时后。",

	["cmd_title.botmod"] = "调整僵尸机器人数量（仅本图）",
	["cmd_help.botmod"] = "临时修改当前地图僵尸机器人数量公式的附加修正值（换图自动还原）。",
	["cmd_title.d3bot botmodperm"] = "永久调整僵尸机器人数量",
	["cmd_help.d3bot botmodperm"] = "永久修改 d3bot_zombies_mod 僵尸机器人数量附加修正值（跨图生效）。",
	["cmd_title.spawnprop"] = "生成物理道具",
	["cmd_help.spawnprop"] = "在准星指向位置生成指定的物理道具（支持模型路径或简称）。",
	["cmd_title.getmodel"] = "获取目标实体模型",
	["cmd_help.getmodel"] = "查看准星所指实体的编号、类名或模型路径。",
	["cmd_title.remove"] = "准备移除目标实体",
	["cmd_help.remove"] = "选中准星所指的可移除实体，需配合 ConfirmRemove 确认删除。",
	["cmd_title.confirmremove"] = "确认移除实体",
	["cmd_help.confirmremove"] = "确认删除上一步通过 Remove 选中的实体。",
	["cmd_title.proplist"] = "列出可用道具简称",
	["cmd_help.proplist"] = "列出 SpawnProp 支持的所有道具简称及其对应模型路径。",
	["cmd_title.isextraprop"] = "检查是否为额外道具",
	["cmd_help.isextraprop"] = "检查准星所指实体是否已标记为额外道具。",
	["cmd_title.extraprop"] = "标记为额外道具",
	["cmd_help.extraprop"] = "将准星所指实体标记为额外道具。",
	["cmd_title.unextraprop"] = "取消额外道具标记",
	["cmd_help.unextraprop"] = "取消准星所指实体的额外道具标记。",
	["cmd_title.saveextraprops"] = "保存额外道具",
	["cmd_help.saveextraprops"] = "将当前地图的额外道具配置保存到磁盘。",
	["cmd_title.reloadextraprops"] = "重载额外道具",
	["cmd_help.reloadextraprops"] = "从磁盘重新加载当前地图的额外道具配置。",
	["cmd_title.forceclass"] = "强制僵尸机器人兵种",
	["cmd_help.forceclass"] = "强制将所有僵尸机器人切换为指定的僵尸兵种。",

	["cmd_title.d3bot viewmesh"] = "查看导航网格",
	["cmd_help.d3bot viewmesh"] = "为目标玩家开启导航网格只读预览视图。",
	["cmd_title.d3bot editmesh"] = "编辑导航网格",
	["cmd_help.d3bot editmesh"] = "为目标玩家开启导航网格编辑视图。",
	["cmd_title.d3bot viewmeshspec"] = "旁观查看导航网格",
	["cmd_help.d3bot viewmeshspec"] = "为目标玩家开启旁观模式下的导航网格只读预览。",
	["cmd_title.d3bot editmeshspec"] = "旁观编辑导航网格",
	["cmd_help.d3bot editmeshspec"] = "为目标玩家开启旁观模式下的导航网格编辑视图。",
	["cmd_title.d3bot hidemesh"] = "隐藏导航网格",
	["cmd_help.d3bot hidemesh"] = "关闭目标玩家的导航网格显示。",
	["cmd_title.d3bot savemesh"] = "保存导航网格草稿",
	["cmd_help.d3bot savemesh"] = "将当前导航网格草稿保存到磁盘（含自动备份）。",
	["cmd_title.d3bot publishmesh"] = "发布导航网格",
	["cmd_help.d3bot publishmesh"] = "将导航网格草稿发布到在线机器人并刷新流场。",
	["cmd_title.d3bot undomesh"] = "撤销网格编辑",
	["cmd_help.d3bot undomesh"] = "撤销上一步导航网格草稿编辑操作。",
	["cmd_title.d3bot redomesh"] = "重做网格编辑",
	["cmd_help.d3bot redomesh"] = "重做上一步被撤销的导航网格草稿编辑操作。",
	["cmd_title.d3bot reloadmesh"] = "重载导航网格",
	["cmd_help.d3bot reloadmesh"] = "从磁盘重新加载当前地图的导航网格并刷新视图。",
	["cmd_title.d3bot validatemesh"] = "校验导航网格",
	["cmd_help.d3bot validatemesh"] = "校验当前导航网格草稿的连通性与参数错误并输出报告。",
	["cmd_title.d3bot generatemesh"] = "自动生成导航网格",
	["cmd_help.d3bot generatemesh"] = "从当前所处位置自动生成并转换地图导航网格。",
	["cmd_title.d3bot refreshmeshview"] = "刷新网格视图",
	["cmd_help.d3bot refreshmeshview"] = "向所有订阅玩家刷新导航网格显示。",
	["cmd_title.d3bot setparam"] = "设置网格节点参数",
	["cmd_help.d3bot setparam"] = "设置指定 ID 的导航网格节点或连线的参数值。",
	["cmd_title.d3bot setmapparam"] = "设置地图导航参数",
	["cmd_help.d3bot setmapparam"] = "设置当前地图的全局导航参数（如 BotMod 等）并保存。",
	["cmd_title.d3bot viewpath"] = "查看节点间路径",
	["cmd_help.d3bot viewpath"] = "为目标玩家可视化显示两个导航节点 ID 之间的最佳路径。",
	["cmd_title.d3bot debugpath"] = "调试实体路径",
	["cmd_help.d3bot debugpath"] = "调试显示目标玩家到准星所指（或指定编号）实体的导航路径。",
	["cmd_title.d3bot resetpath"] = "清除路径显示",
	["cmd_help.d3bot resetpath"] = "隐藏目标玩家身上的导航路径调试显示。",
	["cmd_title.tracert"] = "追踪僵尸面板 (!tracert)",
	["cmd_help.tracert"] = "打开僵尸追踪选择面板（不填参数直接开面板；也可填编号/名字/nearest/off/1p/3p）。",
	["cmd_title.d3bot kickbot"] = "踢出指定机器人",
	["cmd_help.d3bot kickbot"] = "按名称模糊匹配并踢出指定的机器人。",
	["cmd_title.d3bot kickzombies"] = "踢出所有僵尸机器人",
	["cmd_help.d3bot kickzombies"] = "踢出服务器中所有僵尸阵营的机器人。",
	["cmd_title.d3bot kickallbots"] = "踢出所有机器人",
	["cmd_help.d3bot kickallbots"] = "踢出服务器中所有阵营的机器人。",
	["cmd_title.d3bot protectbot"] = "保护机器人",
	["cmd_help.d3bot protectbot"] = "按名称匹配机器人，防止其被系统自动踢出。",
	["cmd_title.d3bot unprotectbot"] = "取消保护机器人",
	["cmd_help.d3bot unprotectbot"] = "按名称取消对机器人的防自动踢出保护。",
	["cmd_title.d3bot listprotected"] = "列出受保护机器人",
	["cmd_help.d3bot listprotected"] = "列出当前所有受防自动踢出保护的机器人。",
	["cmd_title.d3bot control"] = "接管控制玩家/机器人",
	["cmd_help.d3bot control"] = "初始化或重置 D3bot 对目标玩家或机器人的 AI 控制。",
	["cmd_title.d3bot uncontrol"] = "解除 AI 控制",
	["cmd_help.d3bot uncontrol"] = "解除 D3bot 对目标玩家或机器人的 AI 控制。",
}

local function registerD3botULXTranslations()
	if not ulx or not ulx.lang or not ulx.lang.Translations then return false end
	local zhCN = ulx.lang.Translations["zh-CN"]
	if not zhCN then
		zhCN = {}
		ulx.lang.Translations["zh-CN"] = zhCN
	end
	for k, v in pairs(d3botUlxZhCN) do
		if zhCN[k] == nil then
			zhCN[k] = v
		end
	end
	return true
end

if not registerD3botULXTranslations() then
	hook.Add("InitPostEntity", "D3bot_ULX_RegisterZhCN", registerD3botULXTranslations)
end
