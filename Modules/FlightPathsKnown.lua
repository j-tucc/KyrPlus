-- Flight Paths Known (was QuestieFlightPaths): records which flight paths this character knows and shows it on
-- Questie's flight master tooltips and as green (known) or red (not known) Leatrix Maps flight icons. Works with
-- either map addon or both; the recording runs either way.
--
-- The client says which flight paths are known only while a flight map is open. On this client a flight map lists
-- every node of its continent and only the known ones are CURRENT or REACHABLE, so opening one flight map per
-- continent syncs that whole continent. (C_TaxiMap's isUndiscovered reports unknown nodes as discovered here, so it
-- is not used.)
local _, ns = ...

local mapAddons = {} -- { addon = "AddonName", command = "/qfp word", Init, Refresh, Reset, Report }, filled below

local db -- this character's data: { version, known = {[name]=true}, seen = {[name]=true}, npcNode = {[npcId]=name} }

local function Print(msg)
	ns.Print("Flight paths: " .. msg)
end

local function Key(name)
	return type(name) == "string" and name:lower() or nil
end

---@return boolean|nil known, nil until a flight map listing this node has been opened
local function IsKnown(nodeName)
	local k = Key(nodeName)
	if not k then return nil end
	if db.known[k] then return true end
	if db.seen[k] then return false end
	return nil
end

-- The taxi node name of the flight master with this NPC id, learned by talking to them
local function NodeOfNpc(npcId)
	return db.npcNode[npcId]
end

local function RefreshMaps()
	for _, map in ipairs(mapAddons) do
		if map.active and map.Refresh then map.Refresh() end
	end
end

------------------------------------------------------------------------------------------------------------------------
-- Recording from an open flight map
------------------------------------------------------------------------------------------------------------------------

local function NpcIdFromGuid(guid)
	if type(guid) ~= "string" then return end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind == "Creature" then return tonumber(id) end
end

local function RecordFlightMap()
	local currentName
	for i = 1, NumTaxiNodes() or 0 do
		local name, kind = TaxiNodeName(i), TaxiNodeGetType(i)
		local k = Key(name)
		if k and k ~= "" and type(kind) == "string" then
			db.seen[k] = true
			db.known[k] = (kind == "CURRENT" or kind == "REACHABLE") or nil
			if kind == "CURRENT" then currentName = name end
		end
	end
	-- The flight master being talked to stands at the current node: remember that exact pairing
	local npcId = NpcIdFromGuid(UnitGUID("npc"))
	if npcId and currentName then db.npcNode[npcId] = currentName end
	RefreshMaps()
end

------------------------------------------------------------------------------------------------------------------------
-- Questie: a line on each "Flight Master" townsfolk map icon tooltip saying whether the flight path is known.
--
-- Questie's townsfolk menu draws flight masters with QuestieMap:ShowNPC(id, icon, scale, title, body, ..., key),
-- passing a fresh body table per NPC that becomes the icon's tooltip body. Questie renders that table each time the
-- tooltip shows, so rewriting it in place is enough. Each flight master is matched to the nearest taxi node of your
-- side on its spawn's map, or to the node you saw them standing at.
------------------------------------------------------------------------------------------------------------------------

do
	local KEY = "Flight Master" -- Questie's townsfolk key
	local MATCH_DISTANCE = 0.06  -- in map fractions: a flight master stands next to its node

	local TEXT_KNOWN   = "|cff40ff40Flight path known|r"
	local TEXT_UNKNOWN = "|cffff5050Flight path not known|r"
	local TEXT_UNSURE  = "|cff999999Flight path: not synced (talk to a flight master on this continent)|r"
	local TEXT_NOMATCH = "|cff999999Flight path: no taxi node found for this flight master|r"

	local QuestieMap, QuestieDB, ZoneDB
	local bodies = setmetatable({}, { __mode = "k" }) -- tooltip body table -> npcId
	local matches = {} -- npcId -> node name, or false when nothing matched

	local function OurSide(faction)
		local F = (Enum and Enum.FlightPathFaction) or {}
		local mine = UnitFactionGroup("player")
		if faction == (F.Horde or 1) then return mine == "Horde" end
		if faction == (F.Alliance or 2) then return mine == "Alliance" end
		return true
	end

	local function NodeXY(node)
		local p = node.position
		if type(p) ~= "table" then return end
		local x, y = p.x, p.y
		if (x == nil or y == nil) and p.GetXY then x, y = p:GetXY() end
		return x, y
	end

	local function NodesForMap(uiMapId)
		if not (C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then return nil end
		local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, uiMapId)
		return ok and type(nodes) == "table" and nodes or nil
	end

	---@return string|nil nodeName
	local function Match(npcId)
		local exact = NodeOfNpc(npcId) -- seen standing there: always right
		if exact then return exact end
		if matches[npcId] ~= nil then return matches[npcId] or nil end

		local best, bestDist
		for areaId, coords in pairs(QuestieDB.QueryNPCSingle(npcId, "spawns") or {}) do
			local uiMapId = ZoneDB:GetUiMapIdByAreaId(areaId)
			local nodes = uiMapId and type(coords) == "table" and NodesForMap(uiMapId)
			for _, node in ipairs(nodes or {}) do
				local nx, ny = NodeXY(node)
				if nx and type(node.name) == "string" and OurSide(node.faction) then
					for _, spawn in ipairs(coords) do
						local sx, sy = spawn[1], spawn[2]
						if type(sx) == "number" and type(sy) == "number" then
							local d = math.sqrt((nx - sx / 100) ^ 2 + (ny - sy / 100) ^ 2)
							if d < MATCH_DISTANCE and (not bestDist or d < bestDist) then
								best, bestDist = node.name, d
							end
						end
					end
				end
			end
		end
		matches[npcId] = best or false
		return best
	end

	local function StatusLine(npcId)
		local node = Match(npcId)
		if not node then return TEXT_NOMATCH end
		local known = IsKnown(node)
		if known == true then return TEXT_KNOWN end
		if known == false then return TEXT_UNKNOWN end
		return TEXT_UNSURE
	end

	local function FillBody(body, npcId)
		wipe(body)
		body[1] = StatusLine(npcId)
	end

	local function Track(npcId, body)
		if type(npcId) ~= "number" or type(body) ~= "table" then return end
		bodies[body] = npcId
		FillBody(body, npcId)
	end

	-- Icons Questie drew before the hook was in place
	local function TrackExisting()
		for npcId, names in pairs(QuestieMap.manualFrames and QuestieMap.manualFrames[KEY] or {}) do
			for _, name in ipairs(names) do
				local data = _G[name] and _G[name].data
				if data and data.id == npcId and data.ManualTooltipData and data.ManualTooltipData.Body then
					Track(npcId, data.ManualTooltipData.Body)
				end
			end
		end
	end

	local function Refresh()
		for body, npcId in pairs(bodies) do FillBody(body, npcId) end
	end

	table.insert(mapAddons, {
		addon = "Questie",
		command = "questie",

		Init = function()
			if not QuestieLoader then return end
			QuestieMap = QuestieLoader:ImportModule("QuestieMap")
			QuestieDB = QuestieLoader:ImportModule("QuestieDB")
			ZoneDB = QuestieLoader:ImportModule("ZoneDB")
			hooksecurefunc(QuestieMap, "ShowNPC", function(_, npcId, _, _, _, body, _, typ)
				if typ == KEY then Track(npcId, body) end
			end)
			TrackExisting()
			-- A flight path learned since the icons were drawn shows when the map opens again
			WorldMapFrame:HookScript("OnShow", Refresh)
		end,

		Refresh = Refresh,

		Reset = function() wipe(matches) end,

		-- /qfp questie: what each flight master on the map matched
		Report = function()
			local seen, list = {}, {}
			for _, npcId in pairs(bodies) do
				if not seen[npcId] then
					seen[npcId] = true
					local node = Match(npcId)
					local known = node and IsKnown(node)
					list[#list + 1] = string.format("  %s (%d) -> %s [%s]",
						QuestieDB.QueryNPCSingle(npcId, "name") or "?", npcId, node or "no node",
						known == true and "known" or known == false and "not known" or "not synced")
				end
			end
			table.sort(list)
			Print(#list .. " Questie flight masters on the map:")
			for _, line in ipairs(list) do print(line) end
		end,
	})
end

------------------------------------------------------------------------------------------------------------------------
-- Leatrix Maps: flight point icons green when known, red when not, untouched until synced.
--
-- Leatrix Maps draws its points of interest as pooled frames on the world map canvas, marked isLeaMapsPin, with
-- pin.data = { kind, x, y, name, ... }. A flight point's kind is FlightA, FlightH or FlightN and its name is the taxi
-- node's own ("Refuge Pointe, Arathi"). Leatrix sets a pin's icon up and then shows it, so a hook on each pin's Show
-- tints it after every setup.
------------------------------------------------------------------------------------------------------------------------

do
	local TINT_KNOWN   = { 0.3, 1, 0.3 }
	local TINT_UNKNOWN = { 1, 0.25, 0.25 }

	local hookedPins = {}

	local function TintPin(pin)
		if not pin.textures then return end
		local data, tint = pin.data, nil
		if data and type(data[1]) == "string" and data[1]:find("^Flight") then
			local known = IsKnown(data[4])
			if known == true then tint = TINT_KNOWN elseif known == false then tint = TINT_UNKNOWN end
		end
		if not tint and not pin.qfpTinted then return end
		for _, tex in ipairs(pin.textures) do
			-- The icons are colored by faction: grey them first so green and red read clearly
			tex:SetDesaturated(tint ~= nil)
			if tint then tex:SetVertexColor(tint[1], tint[2], tint[3]) else tex:SetVertexColor(1, 1, 1) end
		end
		pin.qfpTinted = tint ~= nil
	end

	local function TintAll()
		for _, child in ipairs({ WorldMapFrame:GetCanvas():GetChildren() }) do
			if child.isLeaMapsPin then
				if not hookedPins[child] then
					hookedPins[child] = true
					hooksecurefunc(child, "Show", TintPin)
				end
				if child:IsShown() then TintPin(child) end
			end
		end
	end

	table.insert(mapAddons, {
		addon = "Leatrix_Maps",

		Init = function()
			-- Leatrix creates pins as the map changes: find new ones once it has drawn them
			local later = function() C_Timer.After(0, TintAll) end
			WorldMapFrame:HookScript("OnShow", later)
			hooksecurefunc(WorldMapFrame, "OnMapChanged", later)
		end,

		Refresh = TintAll,
	})
end

------------------------------------------------------------------------------------------------------------------------
-- Setup and /qfp
------------------------------------------------------------------------------------------------------------------------

local function InitDB(charDB)
	db = charDB
	db.known = db.known or {}
	db.seen = db.seen or {}
	db.npcNode = db.npcNode or {}
	db.synced = nil -- from 1.0.0
	if (db.version or 0) < 2 then
		wipe(db.known); wipe(db.seen) -- before 1.2.0 unknown (DISTANT) nodes were recorded as known
		db.version = 2
	end
end

local function StartMap(map)
	if map.active or not C_AddOns.IsAddOnLoaded(map.addon) then return end
	map.active = true
	map.Init()
end

local function SortedKeys(set)
	local list = {}
	for k in pairs(set) do list[#list + 1] = k end
	table.sort(list)
	return list
end

local function SlashCommand(msg)
	msg = strtrim((msg or ""):lower())

	if msg == "reset" then
		wipe(db.known); wipe(db.seen); wipe(db.npcNode)
		for _, map in ipairs(mapAddons) do
			if map.active and map.Reset then map.Reset() end
		end
		RefreshMaps()
		Print("Forgot all recorded flight paths. Talk to a flight master on each continent to sync again.")
		return
	end

	for _, map in ipairs(mapAddons) do
		if map.active and map.command == msg and map.Report then
			map.Report()
			return
		end
	end

	local known, unknown = SortedKeys(db.known), {}
	for _, k in ipairs(SortedKeys(db.seen)) do
		if not db.known[k] then unknown[#unknown + 1] = k end
	end
	Print(#known .. " known, " .. #unknown .. " not known (continents you opened a flight map on):")
	for _, k in ipairs(known) do print("  |cff40ff40" .. k .. "|r") end
	for _, k in ipairs(unknown) do print("  |cffff5050" .. k .. "|r") end

	local active = {}
	for _, map in ipairs(mapAddons) do
		if map.active then
			active[#active + 1] = map.addon .. (map.command and (" (/qfp " .. map.command .. ")") or "")
		end
	end
	print("  Showing on: " .. (#active > 0 and table.concat(active, ", ") or "nothing (neither Questie nor Leatrix Maps is loaded)"))
	print("  /qfp reset to forget recorded flight paths")
end

ns.RegisterModule({
	key = "flightPathsKnown",
	name = "Flight Paths Known",
	category = "Quests & Maps",
	group = "Flight paths",
	description = "Shows which flight paths this character knows: a line on Questie's flight master tooltips, and green (known) or red (not known) Leatrix Maps flight icons. Open a flight map once per continent to sync it.",
	commands = "/qfp lists the flight paths this character knows. Also /qfp questie and /qfp reset.",
	perCharacter = true,
	OnLogin = function(_, charDB)
		InitDB(charDB)
		for _, map in ipairs(mapAddons) do StartMap(map) end

		local events = CreateFrame("Frame")
		events:RegisterEvent("ADDON_LOADED")
		events:RegisterEvent("TAXIMAP_OPENED")
		events:RegisterEvent("TAXIMAP_CLOSED")
		events:SetScript("OnEvent", function(_, event, name)
			if event == "ADDON_LOADED" then
				-- A map addon that loaded after login
				for _, map in ipairs(mapAddons) do
					if map.addon == name then StartMap(map) end
				end
			elseif event == "TAXIMAP_OPENED" then
				C_Timer.After(0.1, RecordFlightMap) -- the map fills in its nodes as it opens
			else
				RefreshMaps()
			end
		end)

		SLASH_KYRPLUS_FLIGHTPATHSKNOWN1 = "/qfp"
		SlashCmdList.KYRPLUS_FLIGHTPATHSKNOWN = SlashCommand
	end,
})
