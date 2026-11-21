
return function(lib)
	lib.ExtraPropsDir = "extraprops/"
	lib.ExtraPropsPath = lib.ExtraPropsDir .. game.GetMap() .. ".json"
	lib.ExtraPropsLegacyPath = lib.ExtraPropsDir .. game.GetMap() .. ".txt"
	lib.ExtraPropsSeparator = ";"
	lib.ExtraPropSeparator = ","

	lib.ExtraPropByEnt = {}

	file.CreateDir(lib.ExtraPropsDir)

	-- Returns a list of { Model, Pos, Ang }, reading JSON first and the legacy txt format as fallback.
	local function readExtraPropDefs()
		local defs = {}
		if file.Exists(lib.ExtraPropsPath, "DATA") then
			local data = util.JSONToTable(file.Read(lib.ExtraPropsPath, "DATA") or "")
			if type(data) == "table" then
				for _, d in ipairs(data) do
					if type(d) == "table" and type(d.model) == "string" and d.model ~= "" then
						table.insert(defs, {
							Model = d.model,
							Pos = Vector(tonumber(d.x) or 0, tonumber(d.y) or 0, tonumber(d.z) or 0),
							Ang = Angle(tonumber(d.p) or 0, tonumber(d.yaw) or 0, tonumber(d.r) or 0) })
					end
				end
			end
			return defs
		end
		if file.Exists(lib.ExtraPropsLegacyPath, "DATA") then
			local raw = file.Read(lib.ExtraPropsLegacyPath, "DATA") or ""
			for _, serialized in ipairs(string.Explode(lib.ExtraPropsSeparator, raw)) do
				local x, y, z, p, y2, r, model = unpack(string.Explode(lib.ExtraPropSeparator, serialized))
				if model and model ~= "" then
					table.insert(defs, {
						Model = model,
						Pos = Vector(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0),
						Ang = Angle(tonumber(p) or 0, tonumber(y2) or 0, tonumber(r) or 0) })
				end
			end
		end
		return defs
	end

	function lib.ReloadExtraProps()
		for ent in pairs(lib.ExtraPropByEnt) do if IsValid(ent) then ent:Remove() end end
		lib.ExtraPropByEnt = {}
		for _, extraProp in ipairs(readExtraPropDefs()) do
			local ent = ents.Create("prop_physics")
			if IsValid(ent) then
				lib.ExtraPropByEnt[ent] = extraProp
				ent:SetModel(extraProp.Model)
				ent:SetPos(extraProp.Pos)
				ent:SetAngles(extraProp.Ang)
				ent:Spawn()
			end
		end
		if GAMEMODE.SetupProps then gamemode.Call("SetupProps") end
	end
	hook.Add("InitPostEntityMap", "D3bot_ExtraProps_InitPostEntity", function() lib.ReloadExtraProps() end)

	function lib.SaveExtraProps()
		local out = {}
		for ent, v in pairs(lib.ExtraPropByEnt) do
			if IsValid(ent) then
				-- Use the live transform, the prop might have been moved after being registered.
				local pos, ang = ent:GetPos(), ent:GetAngles()
				v.Pos, v.Ang = pos, ang
				table.insert(out, { model = v.Model, x = pos.x, y = pos.y, z = pos.z, p = ang.p, yaw = ang.y, r = ang.r })
			else
				lib.ExtraPropByEnt[ent] = nil
			end
		end
		file.CreateDir(lib.ExtraPropsDir)
		file.Write(lib.ExtraPropsPath, util.TableToJSON(out))
	end

	function lib.GetIsExtraProp(ent) return lib.ExtraPropByEnt[ent] ~= nil end

	function lib.TrySetExtraProp(ent)
		if IsValid(ent) and not lib.GetIsExtraProp(ent) and ent:GetClass() == "prop_physics" then
			lib.ExtraPropByEnt[ent] = {
				Model = ent:GetModel(),
				Pos = ent:GetPos(),
				Ang = ent:GetAngles() }
			return true
		end
		return false
	end
	function lib.TryUnsetExtraProp(ent)
		if lib.GetIsExtraProp(ent) then
			lib.ExtraPropByEnt[ent] = nil
			return true
		end
		return false
	end
end
