--[[
    sv_input_guard.lua — 服务端 net / concommand 统一校验与节流中间件

    文件位置：
        本文件    gamemode/sv_input_guard.lua
        关联      gamemode/init.lua             在 shared.lua 之后、所有 sv_* 模块之前引入
                  gamemode/sv_concommands.lua   高频玩家命令与管理命令
                  gamemode/mapeditor.lua        超级管理员地图编辑命令
                  gamemode/skillweb/sv_skillweb.lua
                  gamemode/sv_weapon_customize.lua
                  gamemode/sv_debugmenu.lua
                  gamemode/sv_nailsave.lua
                  gamemode/sv_tutorial.lua
]]

if not SERVER then return end

ZSGuard = ZSGuard or {}

local cooldowns = {} -- [pl] = { [key] = nextAllowedCurTime }

hook.Add("PlayerDisconnected", "ZSGuard_CleanupCooldowns", function(pl)
	cooldowns[pl] = nil
end)

---校验玩家实体有效性（兼容桩对象）
---@param pl any
---@return boolean
function ZSGuard.ValidPlayer(pl)
	return IsValid(pl) and (not pl.IsPlayer or pl:IsPlayer())
end

---校验字符串类型及可选最大长度
---@param s any
---@param maxLen number|nil
---@return boolean
function ZSGuard.ValidString(s, maxLen)
	if type(s) ~= "string" then return false end
	if maxLen and #s > maxLen then return false end
	return true
end

---校验有限数值并按可选上下界钳制
---@param n any
---@param minV number|nil
---@param maxV number|nil
---@return number|nil
function ZSGuard.FiniteNumber(n, minV, maxV)
	n = tonumber(n)
	if not n or n ~= n or n == math.huge or n == -math.huge then return nil end
	if minV and n < minV then return minV end
	if maxV and n > maxV then return maxV end
	return n
end

---按玩家 + key 执行冷却节流；PlayerDisconnected 自动清理防内存泄漏
---@param pl Player
---@param key string
---@param cooldown number|nil
---@return boolean
function ZSGuard.CanRun(pl, key, cooldown)
	if not cooldown or cooldown <= 0 then return true end
	if not IsValid(pl) then return false end

	local now = CurTime()
	local bucket = cooldowns[pl]
	if not bucket then
		bucket = {}
		cooldowns[pl] = bucket
	end

	local nextTime = bucket[key]
	if nextTime and nextTime > now then
		return false
	end

	bucket[key] = now + cooldown
	return true
end

---清理指定玩家的冷却记录（主要供测试或显式重置）
---@param pl Player
function ZSGuard.ClearCooldowns(pl)
	cooldowns[pl] = nil
end

local function checkAccess(pl, opts)
	if not opts then return true end

	if opts.valid ~= false and not ZSGuard.ValidPlayer(pl) then return false end
	if opts.connected and not (pl.IsConnected and pl:IsConnected()) then return false end
	if opts.notZombieEscape and GAMEMODE and GAMEMODE.ZombieEscape then return false end
	if opts.human and not (pl.IsValidLivingHuman and pl:IsValidLivingHuman()) then return false end
	if opts.humanTeam and not (pl.Alive and pl:Alive() and pl.Team and pl:Team() == TEAM_HUMAN) then return false end
	if opts.zombie and not (pl.IsValidZombie and pl:IsValidZombie()) then return false end
	if opts.superadmin and not (pl.IsSuperAdmin and pl:IsSuperAdmin()) then return false end
	if opts.admin and not (pl.IsAdmin and pl:IsAdmin()) then return false end
	if opts.check and not opts.check(pl) then return false end

	return true
end

---注册带统一校验与节流的 ConCommand
---@param name string
---@param opts table|function|nil
---@param fn function|nil
function ZSGuard.ConCommand(name, opts, fn)
	if type(opts) == "function" then
		fn = opts
		opts = nil
	end

	local key = (opts and opts.key) or ("cmd:" .. tostring(name))
	local cd = opts and opts.cooldown

	concommand.Add(name, function(sender, command, arguments)
		if opts and opts.requireArgs and (not arguments or #arguments == 0) then return end
		if not checkAccess(sender, opts) then return end
		if cd and not ZSGuard.CanRun(sender, key, cd) then return end
		return fn(sender, command, arguments)
	end)
end

---注册带统一校验与节流的 net.Receive
---@param msg string
---@param opts table|function|nil
---@param fn function|nil
function ZSGuard.NetReceive(msg, opts, fn)
	if type(opts) == "function" then
		fn = opts
		opts = nil
	end

	local key = (opts and opts.key) or ("net:" .. tostring(msg))
	local cd = opts and opts.cooldown

	net.Receive(msg, function(len, pl)
		if not checkAccess(pl, opts) then return end
		if cd and not ZSGuard.CanRun(pl, key, cd) then return end
		return fn(len, pl)
	end)
end
