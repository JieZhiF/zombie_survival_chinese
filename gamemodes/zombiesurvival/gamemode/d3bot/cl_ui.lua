-- Meshing helper window. Open with the `d3bot_meshing_menu` console command.

local function UI(n)
	local scale = BetterScreenScale and BetterScreenScale() or (ScrH() / 1080)
	return n * scale
end

function D3bot.OpenMeshingWindow()
	if IsValid(D3bot.MeshingWindow) then
		D3bot.MeshingWindow:Remove()
		D3bot.MeshingWindow = nil
	end

	local dFrame = vgui.Create("DFrame")
	dFrame:SetCookieName("d3bot_meshingwindow")
	local frameWidth = math.Clamp(dFrame:GetCookieNumber("width", math.floor(UI(320))), UI(200), ScrW())
	local frameHeight = math.Clamp(dFrame:GetCookieNumber("height", math.floor(UI(420))), UI(200), ScrH())
	local frameX = dFrame:GetCookieNumber("x", math.floor(UI(50)))
	local frameY = dFrame:GetCookieNumber("y", math.floor(UI(50)))
	-- Saved position might be off screen after a resolution change.
	frameX = math.Clamp(frameX, -frameWidth + UI(80), ScrW() - UI(80))
	frameY = math.Clamp(frameY, 0, math.max(0, ScrH() - UI(40)))
	dFrame:SetSkin("Default")
	dFrame:SetPos(frameX, frameY)
	dFrame:SetSize(frameWidth, frameHeight)
	dFrame:SetTitle("D3bot Navmeshing")
	dFrame:SetSizable(true)
	dFrame:SetDraggable(true)
	dFrame:ShowCloseButton(true)
	dFrame:MakePopup()
	dFrame:SetKeyboardInputEnabled(false)
	D3bot.MeshingWindow = dFrame

	local function storeBounds()
		if not IsValid(dFrame) then return end
		local x, y, width, height = dFrame:GetBounds()
		dFrame:SetCookie("x", tostring(x))
		dFrame:SetCookie("y", tostring(y))
		dFrame:SetCookie("width", tostring(width))
		dFrame:SetCookie("height", tostring(height))
	end
	local oldOnRemove = dFrame.OnRemove
	dFrame.OnRemove = function(self)
		storeBounds()
		if oldOnRemove then oldOnRemove(self) end
	end

	local propertySheet = vgui.Create("DPropertySheet", dFrame)
	propertySheet:Dock(FILL)

	propertySheet:AddSheet("Main", vgui.Create("D3bot_MeshingMain", propertySheet), nil, false, false, "Edit modes")
	propertySheet:AddSheet("View", vgui.Create("D3bot_MeshingView", propertySheet), nil, false, false, "Drawing options")
	propertySheet:AddSheet("Help", vgui.Create("D3bot_MeshingHelp", propertySheet), nil, false, false, "Controls")
end

concommand.Add("d3bot_meshing_menu", function()
	if IsValid(D3bot.MeshingWindow) then
		D3bot.MeshingWindow:Remove()
		D3bot.MeshingWindow = nil
		return
	end
	D3bot.OpenMeshingWindow()
end)
