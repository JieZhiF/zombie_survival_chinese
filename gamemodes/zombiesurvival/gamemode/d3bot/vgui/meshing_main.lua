-- Panels of the meshing helper window (see cl_ui.lua).

local function UI(n)
	local scale = BetterScreenScale and BetterScreenScale() or (ScrH() / 1080)
	return n * scale
end

-- Has to match the server (2_mapnavmeshui_sv.lua) and client (2_mapnavmeshui_cl.lua) edit mode lists.
local editModeNames = {
	"Create Node",
	"Link Nodes",
	"Merge/Split/Extend Nodes",
	"Reposition Node",
	"Resize Node Area",
	"Copy Nodes",
	"Set/Unset Last Parameter",
	"Delete Item or Area",
}

local function addCheckBox(parent, text, convarName)
	local item = vgui.Create("DCheckBoxLabel", parent)
	item:Dock(TOP)
	item:DockMargin(UI(5), UI(5), UI(5), UI(5))
	item:SetTextColor(Color(0, 0, 0))
	item:SetText(text)
	item:SetConVar(convarName)
	return item
end

-- ## Main tab: edit mode selection ##
local MAIN = {}

function MAIN:Init()
	local list = vgui.Create("DListView", self)
	list:Dock(FILL)
	list:SetMultiSelect(false)
	list:AddColumn("Mode")
	for i, name in ipairs(editModeNames) do
		list:AddLine(i .. ": " .. name)
	end
	self.List = list
	self.SyncedMode = nil

	list.OnRowSelected = function(lst, index, row)
		if self.SyncingFromGame then return end
		self.SyncedMode = index
		D3bot.MapNavMeshEditMode = index
		RunConsoleCommand("d3bot_navmesh_editmode", tostring(index))
	end
end

function MAIN:Think()
	-- Follow mode changes made with RELOAD / number keys.
	local mode = D3bot.MapNavMeshEditMode
	if mode and mode ~= self.SyncedMode and editModeNames[mode] and IsValid(self.List) then
		self.SyncedMode = mode
		self.SyncingFromGame = true
		self.List:SelectItem(self.List:GetLine(mode))
		self.SyncingFromGame = false
	end
end

vgui.Register("D3bot_MeshingMain", MAIN, "DPanel")

-- ## View tab: drawing options ##
local VIEW = {}

function VIEW:Init()
	addCheckBox(self, "Smart draw (hide obscured nodes)", "d3bot_navmeshing_smartdraw")
	addCheckBox(self, "Preview of the selected tool", "d3bot_navmeshing_previewtool")

	local slider = vgui.Create("DNumSlider", self)
	slider:Dock(TOP)
	slider:DockMargin(UI(5), UI(5), UI(5), UI(5))
	slider:SetText("Draw distance (0 = off)")
	slider:SetMin(0)
	slider:SetMax(8000)
	slider:SetDecimals(0)
	slider:SetConVar("d3bot_navmeshing_drawdistance")
	slider.Label:SetTextColor(Color(0, 0, 0))
end

vgui.Register("D3bot_MeshingView", VIEW, "DPanel")

-- ## Help tab ##
local HELP = {}

function HELP:Init()
	local label = vgui.Create("DLabel", self)
	label:Dock(FILL)
	label:DockMargin(UI(8), UI(8), UI(8), UI(8))
	label:SetTextColor(Color(0, 0, 0))
	label:SetWrap(true)
	label:SetAutoStretchVertical(true)
	label:SetText("PRIMARY / SECONDARY FIRE: use the active tool.\nRELOAD: clear selection, or cycle the edit mode.\nNumber keys 1-8: pick an edit mode directly.\n\nModes: Create, Link, Merge/Split/Extend, Reposition, Resize Area, Copy, Set Last Parameter, Delete.")
end

vgui.Register("D3bot_MeshingHelp", HELP, "DPanel")
