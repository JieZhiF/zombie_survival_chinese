-- ============================================================================
-- status_deathpull/cl_init.lua - 死神牵引状态（客户端屏幕特效）
-- ============================================================================

INC_CLIENT()

local tabColor = {
	["$pp_colour_addr"] = 0.08,
	["$pp_colour_addg"] = 0,
	["$pp_colour_addb"] = 0.12,
	["$pp_colour_brightness"] = -0.04,
	["$pp_colour_contrast"] = 1.12,
	["$pp_colour_colour"] = 0.55,
	["$pp_colour_mulr"] = 0.15,
	["$pp_colour_mulg"] = 0,
	["$pp_colour_mulb"] = 0.2,
}

function ENT:Initialize()
	self.BaseClass.Initialize(self)
	hook.Add("RenderScreenspaceEffects", self, self.RenderScreenspaceEffects)
end

function ENT:RenderScreenspaceEffects()
	local owner = self:GetOwner()
	if owner ~= MySelf then
		return
	end

	DrawColorModify(tabColor)
	DrawToyTown(2, ScrH() * 0.35)
end
