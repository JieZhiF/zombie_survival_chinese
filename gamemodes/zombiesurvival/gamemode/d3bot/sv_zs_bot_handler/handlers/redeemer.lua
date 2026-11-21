-- ============================================================================
-- redeemer.lua — DEbot v2 Redeemer Team Handler
-- Delegates cleanly to Survivor_Fallback. Pure Lua 5.1 / LuaJIT compliant.
-- ============================================================================

D3bot.Handlers.Redeemer = D3bot.Handlers.Redeemer or {}
local HANDLER = D3bot.Handlers.Redeemer

HANDLER.Fallback = true

function HANDLER.SelectorFunction(zombieClassName, teamId)
	if not TEAM_REDEEMER then return false end
	return teamId == TEAM_REDEEMER
end

local function getSurvivor()
	return D3bot.Handlers.Survivor_Fallback
end

function HANDLER.UpdateBotCmdFunction(bot, cmd)
	local s = getSurvivor()
	if s then return s.UpdateBotCmdFunction(bot, cmd) end
end

function HANDLER.ThinkFunction(bot)
	local s = getSurvivor()
	if s then return s.ThinkFunction(bot) end
end

function HANDLER.OnTakeDamageFunction(bot, dmg)
	local s = getSurvivor()
	if s then return s.OnTakeDamageFunction(bot, dmg) end
end

function HANDLER.OnDoDamageFunction(bot, ent, dmg)
	local s = getSurvivor()
	if s then return s.OnDoDamageFunction(bot, ent, dmg) end
end

function HANDLER.OnDeathFunction(bot)
	local s = getSurvivor()
	if s then return s.OnDeathFunction(bot) end
end

function HANDLER.CanBeTgt(bot, target)
	local s = getSurvivor()
	if s and s.IsEnemy then return s.IsEnemy(bot, target) end
	return false
end
