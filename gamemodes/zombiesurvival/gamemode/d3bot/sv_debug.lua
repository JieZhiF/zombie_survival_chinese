-- #### Debug stuff ####
-- Everything lives in the D3bot.Debug namespace; no globals are created.

D3bot.Debug = D3bot.Debug or {}
local Debug = D3bot.Debug

function Debug.GetPlayerByName(name)
	name = string.lower(tostring(name or ""))
	for _, v in ipairs(player.GetHumans()) do
		if string.find(string.lower(v:Name()), name, 1, true) ~= nil then
			return v
		end
	end
end

-- Client side debug overlay helpers (run through SendLua).
local Cl = {}
Debug.Cl = Cl
Debug.ClDebugOverlay = Cl
D3bot.ClDebugOverlay = Cl
D3bot.GetPlayerByName = Debug.GetPlayerByName

local function vec(v) return string.format("Vector(%f,%f,%f)", v.x, v.y, v.z) end
local function ang(a) return string.format("Angle(%f,%f,%f)", a.p, a.y, a.r) end
local function col(c) return string.format("Color(%d,%d,%d,%d)", c.r, c.g, c.b, c.a or 255) end
-- Lua string literal, safe against quotes, backslashes and newlines.
local function str(text)
	return (string.format("%q", tostring(text)):gsub("\\\n", "\\n"))
end
local function send(pl, code)
	if IsValid(pl) then pl:SendLua(code) end
end

function Cl.Axis(pl, origin, a, size, lifetime, ignoreZ)
	send(pl, string.format("debugoverlay.Axis(%s,%s,%f,%f,%s)", vec(origin), ang(a), size, lifetime or 1, tostring(ignoreZ or false)))
end
function Cl.Box(pl, origin, mins, maxs, lifetime, color)
	send(pl, string.format("debugoverlay.Box(%s,%s,%s,%f,%s)", vec(origin), vec(mins), vec(maxs), lifetime or 1, col(color or Color(255, 255, 255))))
end
function Cl.Cross(pl, position, size, lifetime, color, ignoreZ)
	send(pl, string.format("debugoverlay.Cross(%s,%f,%f,%s,%s)", vec(position), size, lifetime or 1, col(color or Color(255, 255, 255)), tostring(ignoreZ or false)))
end
function Cl.EntityTextAtPosition(pl, pos, line, text, lifetime, color)
	send(pl, string.format("debugoverlay.EntityTextAtPosition(%s,%d,%s,%f,%s)", vec(pos), line, str(text), lifetime or 1, col(color or Color(255, 255, 255))))
end
function Cl.Line(pl, pos1, pos2, lifetime, color, ignoreZ)
	send(pl, string.format("debugoverlay.Line(%s,%s,%f,%s,%s)", vec(pos1), vec(pos2), lifetime or 1, col(color or Color(255, 255, 255)), tostring(ignoreZ or false)))
end
function Cl.Sphere(pl, origin, size, lifetime, color, ignoreZ)
	send(pl, string.format("debugoverlay.Sphere(%s,%f,%f,%s,%s)", vec(origin), size, lifetime or 1, col(color or Color(255, 255, 255)), tostring(ignoreZ or false)))
end

function Debug.DrawPath(pl, path, lifetime, color, ignoreZ)
	local oldPos
	for _, node in pairs(path) do
		local pos = node.Pos
		if pos and oldPos then
			Cl.Line(pl, pos, oldPos, lifetime, color, ignoreZ)
		end
		oldPos = pos
	end
end

function Debug.DrawNodeMetadata(pl, nodeMetadata, lifetime, color)
	for node, metadata in pairs(nodeMetadata) do
		local pos = node.Pos
		Cl.EntityTextAtPosition(pl, pos, 1, "ZDF = " .. tostring(metadata.ZombieDeathFactor), lifetime, color)
		Cl.EntityTextAtPosition(pl, pos, 2, "Survivors F. = " .. tostring(metadata.PlayerFactorByTeam and metadata.PlayerFactorByTeam[TEAM_SURVIVOR]), lifetime, color)
		Cl.EntityTextAtPosition(pl, pos, 3, "Undead F. = " .. tostring(metadata.PlayerFactorByTeam and metadata.PlayerFactorByTeam[TEAM_UNDEAD]), lifetime, color)
	end
end
