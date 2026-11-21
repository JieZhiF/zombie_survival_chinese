local CNavLink = D3bot.CNavLink or {}
CNavLink.__index = CNavLink

function CNavLink:new(areaA, areaB, initData)
	local meta = initData or {}
	meta.Params = meta.Params or {}
	return setmetatable({
		area_1 = areaA,
		area_2 = areaB,
		metaData = meta,
	}, CNavLink)
end

function CNavLink:GetMetaData()
	self.metaData = self.metaData or {}
	self.metaData.Params = self.metaData.Params or {}
	return self.metaData
end

function CNavLink:GetLinkedAreas()
	return self.area_1, self.area_2
end

setmetatable(CNavLink, {
	__call = function(cls, areaA, areaB, initData)
		return cls:new(areaA, areaB, initData)
	end,
})

D3bot.CNavLink = CNavLink

---@class GCNavArea
local CNavArea = FindMetaTable("CNavArea")

local NavAreaMetaData = D3bot._NavAreaMetaData or {}
local NavAreaLinks = D3bot._NavAreaLinks or {}
D3bot._NavAreaMetaData = NavAreaMetaData
D3bot._NavAreaLinks = NavAreaLinks

if CNavArea then
	function CNavArea:GetMetaData()
		if not self:IsValid() then return { Params = {} } end
		local id = self:GetID()
		local meta = NavAreaMetaData[id]
		if not meta then
			meta = { Params = {} }
			NavAreaMetaData[id] = meta
		elseif not meta.Params then
			meta.Params = {}
		end
		return meta
	end

	function CNavArea:CreateLink(area, data)
		if not IsValid(self) or not IsValid(area) then return nil end
		local selfId = self:GetID()
		local areaId = area:GetID()
		local areaLinksSelf = NavAreaLinks[selfId]
		if not areaLinksSelf then
			areaLinksSelf = {}
			NavAreaLinks[selfId] = areaLinksSelf
		end
		local areaLinksArea = NavAreaLinks[areaId]
		if not areaLinksArea then
			areaLinksArea = {}
			NavAreaLinks[areaId] = areaLinksArea
		end
		local link = D3bot.CNavLink(self, area, data)
		areaLinksSelf[#areaLinksSelf + 1] = link
		areaLinksArea[#areaLinksArea + 1] = link
		return link
	end

	function CNavArea:SharesLink(area)
		if not IsValid(self) or not IsValid(area) then return nil end
		local areaLinks = NavAreaLinks[self:GetID()]
		if not areaLinks then return nil end
		for _, link in ipairs(areaLinks) do
			local a1, a2 = link:GetLinkedAreas()
			if (self == a1 or self == a2) and (area == a1 or area == a2) then
				return link
			end
		end
		return nil
	end
end

function D3bot.SetupSourceNavLinks()
	if not D3bot.ValveNav and not D3bot.UsingSourceNav then return end
	if not navmesh or not navmesh.GetAllNavAreas then return end

	local allAreas = navmesh.GetAllNavAreas()
	table.sort(allAreas, function(a, b)
		return a:GetID() < b:GetID()
	end)

	for _, area in ipairs(allAreas) do
		local adj = area:GetAdjacentAreas()
		table.sort(adj, function(a, b)
			return a:GetID() < b:GetID()
		end)

		for _, neighbor in ipairs(adj) do
			if not area:SharesLink(neighbor) and area:IsConnected(neighbor) then
				local link = area:CreateLink(neighbor)
				local linkData = link:GetMetaData()

				if area:HasAttributes(NAV_MESH_WALK) and neighbor:HasAttributes(NAV_MESH_WALK) then
					linkData.Params.Walking = "Needed"
				end

				-- Require BOTH cliff and run attributes (HasAttributes is a bitwise OR test).
				if area:HasAttributes(NAV_MESH_CLIFF) and area:HasAttributes(NAV_MESH_RUN) then
					linkData.Params.Pouncing = "Needed"
				end
			end
		end

		local areaData = area:GetMetaData()

		if area:HasAttributes(NAV_MESH_CLIFF) and area:HasAttributes(NAV_MESH_OBSTACLE_TOP) then
			areaData.Params.Climbing = "Needed"
		end

		if area:HasAttributes(NAV_MESH_JUMP) then
			areaData.Params.Jump, areaData.Params.JumpTo = "Always", "Always"
		end

		if area:HasAttributes(NAV_MESH_NO_JUMP) then
			areaData.Params.Jump, areaData.Params.JumpTo = "Disabled", "Disabled"
		end

		if area:HasAttributes(NAV_MESH_CROUCH) then
			areaData.Params.Duck, areaData.Params.DuckTo = "Always", "Always"
		end

		if area:HasAttributes(NAV_MESH_STAND) then
			areaData.Params.Duck, areaData.Params.DuckTo = "Disabled", "Disabled"
		end

		if area:HasAttributes(NAV_MESH_AVOID) then
			areaData.Params.See = "Disabled"
		end

		if area:HasAttributes(NAV_MESH_DONT_HIDE) then
			areaData.Params.Aim, areaData.Params.AimTo = "Straight", "Straight"
		end

		if area:HasAttributes(NAV_MESH_FUNC_COST) then
			areaData.Params.Cost = true
		end

		if area:HasAttributes(NAV_MESH_TRANSIENT) then
			areaData.Params.Condition = "Unblocked"
		end

		if area:HasAttributes(NAV_MESH_NAV_BLOCKER) then
			areaData.Params.Condition = "Blocked"
		end
	end
end

hook.Add("InitPostEntity", "D3bot.SetupNavLinks", function()
	if not D3bot.ValveNav and not D3bot.UsingSourceNav then return end
	timer.Simple(0.1, function()
		D3bot.SetupSourceNavLinks()
	end)
end)
