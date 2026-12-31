-- ============================================================================
-- 47_flesh_creeper_anim.lua — Issue #2 回归测试：血肉爬行者动画钩子判空保护
--
-- 运行：
--     luajit tools/gmod-test/pure/47_flesh_creeper_anim.lua
-- ============================================================================

local script = (arg and arg[0] or ""):gsub("\\", "/")
local here = script:match("^(.*)/[^/]+$") or "."
local ROOT = here .. "/../../.."

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS  " .. msg)
	else
		failures = failures + 1
		print("FAIL  " .. msg)
	end
end

local now = 10
CurTime = function() return now end
Model = function(s) return s end
Sound = function(s) return s end
Vector = function(x, y, z) return { x = x, y = y, z = z } end
IN_JUMP = 2
ACT_GLIDE = 27
SERVER = false
CLIENT = false
GM = { NoHeadboxZombiePointRatio = 10 }
GAMEMODE = {
	BaseClass = {
		UpdateAnimation = function() end,
	},
}
CLASS = {}

dofile(ROOT .. "/gamemodes/zombiesurvival/gamemode/zombieclasses/flesh_creeper.lua")

local function makeVel(len2dSqr)
	return {
		Length2DSqr = function() return len2dSqr end,
	}
end

local function makePlayer(wep)
	local state = { playbackRate = nil, cycle = nil }
	local pl = {
		state = state,
		GetActiveWeapon = function() return wep end,
		SetPlaybackRate = function(_, r) state.playbackRate = r end,
		GetPlaybackRate = function() return state.playbackRate or 1 end,
		SetCycle = function(_, c) state.cycle = c end,
	}
	return pl
end

-- 1. Issue #2 exact scenario: wep.IsInAttackAnim exists, GetHoldingRightClick is nil
local partialWep = {
	IsValid = function() return true end,
	IsInAttackAnim = function() return false end,
}
local pl1 = makePlayer(partialWep)
local ok1, a1, s1 = pcall(CLASS.CalcMainActivity, CLASS, pl1, makeVel(0))
check(ok1 and a1 == 1 and s1 == 2, "CalcMainActivity skips missing GetHoldingRightClick")
local ok2, r2 = pcall(CLASS.UpdateAnimation, CLASS, pl1, makeVel(0), 100)
check(ok2 and r2 == true, "UpdateAnimation skips missing GetHoldingRightClick")

-- 2. Missing GetAttackAnimTime / Primary.Delay during attack anim
local attackNoTime = {
	IsValid = function() return true end,
	IsInAttackAnim = function() return true end,
	Primary = { Delay = 0 },
}
local pl2 = makePlayer(attackNoTime)
local ok3, r3 = pcall(CLASS.UpdateAnimation, CLASS, pl2, makeVel(0), 100)
check(ok3 and r3 == true and pl2.state.cycle == nil, "UpdateAnimation guards missing GetAttackAnimTime / zero Delay")

-- 3. GetHoldingRightClick true, missing GetRightClickStart
local holdNoStart = {
	IsValid = function() return true end,
	IsInAttackAnim = function() return false end,
	GetHoldingRightClick = function() return true end,
}
local pl3 = makePlayer(holdNoStart)
local ok4, r4 = pcall(CLASS.UpdateAnimation, CLASS, pl3, makeVel(0), 100)
check(ok4 and r4 == true and pl3.state.cycle == nil, "UpdateAnimation guards missing GetRightClickStart")

-- 4. Normal weapon_zs_fleshcreeper behavior preserved
local normalAttackWep = {
	IsValid = function() return true end,
	IsInAttackAnim = function() return true end,
	GetAttackAnimTime = function() return now + 0.375 end,
	Primary = { Delay = 0.75 },
	GetHoldingRightClick = function() return false end,
}
local pl4 = makePlayer(normalAttackWep)
local a4, s4 = CLASS:CalcMainActivity(pl4, makeVel(0))
check(a4 == 1 and s4 == 14, "CalcMainActivity returns attack anim (1, 14)")
CLASS:UpdateAnimation(pl4, makeVel(0), 100)
check(pl4.state.playbackRate == 0 and math.abs(pl4.state.cycle - 0.5) < 0.001, "UpdateAnimation computes attack cycle")

local normalHoldWep = {
	IsValid = function() return true end,
	IsInAttackAnim = function() return false end,
	GetHoldingRightClick = function() return true end,
	GetRightClickStart = function() return now - 0.5 end,
}
local pl5 = makePlayer(normalHoldWep)
local a5, s5 = CLASS:CalcMainActivity(pl5, makeVel(0))
check(a5 == 1 and s5 == 21, "CalcMainActivity returns build anim (1, 21)")
CLASS:UpdateAnimation(pl5, makeVel(0), 100)
check(pl5.state.playbackRate == 0 and math.abs(pl5.state.cycle - 0.25) < 0.001, "UpdateAnimation computes hold cycle (delta <= 1)")

local normalPounceWep = {
	IsValid = function() return true end,
	IsPouncing = function() return true end,
}
local pl6 = makePlayer(normalPounceWep)
local a6, s6 = CLASS:CalcMainActivity(pl6, makeVel(0))
check(a6 == ACT_GLIDE and s6 == -1, "CalcMainActivity returns pounce anim (ACT_GLIDE, -1)")

-- 5. Nil / invalid weapon does not throw
local pl7 = makePlayer(nil)
local ok7, a7, s7 = pcall(CLASS.CalcMainActivity, CLASS, pl7, makeVel(100))
check(ok7 and a7 == 1 and s7 == 4, "CalcMainActivity handles nil weapon")
local ok8, r8 = pcall(CLASS.UpdateAnimation, CLASS, pl7, makeVel(0), 100)
check(ok8 and r8 == true, "UpdateAnimation handles nil weapon")

local invalidWep = { IsValid = function() return false end }
local pl8 = makePlayer(invalidWep)
local ok9, a9, s9 = pcall(CLASS.CalcMainActivity, CLASS, pl8, makeVel(0))
check(ok9 and a9 == 1 and s9 == 2, "CalcMainActivity handles invalid weapon")

if failures > 0 then
	print(string.format("\n%d check(s) failed", failures))
	os.exit(1)
end
print("\nALL CHECKS PASSED")
