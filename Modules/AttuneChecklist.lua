-- Attune Checklist: a "Checklist" tab on Attune's dungeon pages. It lists the quests to have in your quest log before
-- you go in, then the quests you pick up inside, each with a box ticked while the quest is in your log.
--
-- Attune keeps each dungeon as a chain of steps (Attune_Data.steps): Pick Up, Quest, Turn In, Kill, Item, ...
-- each with a LOCATION, the step IDs it FOLLOWS, and MARKER = "dungeon" on the steps that belong to the dungeon.
-- A quest goes on the list when:
--   * it is picked up at the dungeon itself                                 -> "Picked up inside"
--   * it is picked up elsewhere and marked as a dungeon quest, or a Kill / Item / Interact step in the dungeon
--     follows its pick-up                                                   -> "Have these before you go in"
-- Lead-up quests that only unlock those (no marker, nothing in the dungeon) are left out.
--
-- Attune draws a dungeon page in Attune_Select(attuneId), which is hooked. The page's scroll frame is found from
-- Attune's chain frame (Attune_GraphRoot, a child of the scroll frame's content). The tabs and the checklist are
-- children of that scroll frame, so they hide with it.

local _, ns = ...

local QUEST_TYPES = { ["Pick Up"] = true, ["Quest"] = true }
local OBJECTIVE_TYPES = { ["Kill"] = true, ["Item"] = true, ["Interact"] = true }

local ROW_HEIGHT = 22
local issecret = issecretvalue or function() return false end

local db               -- this module's saved table: { tab = "chain" | "checklist" }
local host             -- the dungeon page's scroll frame (AceGUI ScrollFrame widget frame)
local current          -- the attune shown: { id, name, levels }
local tabs = {}        -- "chain" / "checklist" -> button
local panel, scroll, content, header
local rows, sections = {}, {}
local dungeonNames     -- set of every dungeon's name, to tell this dungeon's steps from another's

------------------------------------------------------------------------------------------------------------------------
-- Reading Attune's data
------------------------------------------------------------------------------------------------------------------------

local function DungeonsGroup()
	return AttuneLang and AttuneLang["DUNGEONS"] or "DUNGEONS"
end

local function AttuneById(id)
	if Attune_Data.attuneById and Attune_Data.attuneById[id] then return Attune_Data.attuneById[id] end
	for _, a in ipairs(Attune_Data.attunes or {}) do
		if a.ID == id then return a end
	end
end

local function DungeonNames()
	if dungeonNames then return dungeonNames end
	dungeonNames = {}
	for _, a in ipairs(Attune_Data.attunes or {}) do
		if a.GROUP == DungeonsGroup() and a.NAME then dungeonNames[a.NAME] = true end
	end
	return dungeonNames
end

local function StepsOf(attuneId)
	if Attune_Data.stepsByAttune and Attune_Data.stepsByAttune[attuneId] then
		return Attune_Data.stepsByAttune[attuneId]
	end
	local list = {}
	for _, s in ipairs(Attune_Data.steps or {}) do
		if s.ID_ATTUNE == attuneId then list[#list + 1] = s end
	end
	return list
end

-- Steps this character's race and the game's patch show (Attune's own filter)
local function Shown(s)
	if type(showPatchStep) == "function" then
		local ok, shown = pcall(showPatchStep, s)
		if ok then return shown end
	end
	return true
end

local function QuestId(s)
	local raw = s.ID_WOWHEAD
	local id = tonumber(raw)
	if not id and type(raw) == "string" then id = tonumber(raw:match("^(%d+)")) end
	return id
end

local function FollowIds(s)
	local ids = {}
	for id in tostring(s.FOLLOWS or ""):gmatch("[^&|]+") do ids[#ids + 1] = strtrim(id) end
	return ids
end

---@return table before, table inside: lists of { qid, location, after = qid or nil, stage }
local function BuildChecklist(attuneId, dungeon)
	local steps, byId, followers = {}, {}, {}
	for _, s in ipairs(StepsOf(attuneId)) do
		if Shown(s) then
			steps[#steps + 1] = s
			byId[s.ID] = s
		end
	end
	for _, s in ipairs(steps) do
		for _, id in ipairs(FollowIds(s)) do
			followers[id] = followers[id] or {}
			table.insert(followers[id], s)
		end
	end

	-- The quest a step comes after, when that is another quest (a chain), for a hint
	local function QuestBefore(s)
		for _, id in ipairs(FollowIds(s)) do
			local prev = byId[id]
			if prev and (QUEST_TYPES[prev.TYPE] or prev.TYPE == "Turn In") and QuestId(prev) ~= QuestId(s) then
				return QuestId(prev)
			end
		end
	end

	local others = DungeonNames()
	local entries = {} -- qid -> entry
	for _, s in ipairs(steps) do
		local qid = QUEST_TYPES[s.TYPE] and QuestId(s)
		if qid then
			local where
			if s.LOCATION == dungeon then
				where = "inside"
			elseif others[s.LOCATION] then
				where = nil -- a lead-up quest done in another dungeon
			else
				-- What the quest asks for: the Kill / Item / Interact steps straight after its pick-up
				local here, elsewhere = false, false
				for _, f in ipairs(followers[s.ID] or {}) do
					if OBJECTIVE_TYPES[f.TYPE] then
						if f.LOCATION == dungeon then here = true
						elseif others[f.LOCATION] then elsewhere = true end
					end
				end
				if here or (s.MARKER == "dungeon" and not elsewhere) then where = "before" end
			end
			local old = entries[qid]
			-- One quest can show as several steps: picked up inside wins
			if where and (not old or (where == "inside" and old.where ~= "inside")) then
				entries[qid] = {
					qid = qid, where = where, location = s.LOCATION or "", after = QuestBefore(s),
					stage = tonumber(s.STAGE) or 0,
				}
			end
		end
	end

	local before, inside = {}, {}
	for _, e in pairs(entries) do
		table.insert(e.where == "inside" and inside or before, e)
	end
	return before, inside
end

------------------------------------------------------------------------------------------------------------------------
-- Quest state
------------------------------------------------------------------------------------------------------------------------

local function Readable(ok, v) return ok and not issecret(v) and v end

local function InLog(qid)
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local index = Readable(pcall(C_QuestLog.GetLogIndexForQuestID, qid))
		if type(index) == "number" and index > 0 then return true end
	end
	if C_QuestLog and C_QuestLog.IsOnQuest then
		if Readable(pcall(C_QuestLog.IsOnQuest, qid)) == true then return true end
	end
	if GetQuestLogIndexByID then
		local index = Readable(pcall(GetQuestLogIndexByID, qid))
		if type(index) == "number" and index > 0 then return true end
	end
	return false
end

local function Completed(qid)
	if type(Attune_QuestFlaggedCompleted) == "function" then
		local done = Readable(pcall(Attune_QuestFlaggedCompleted, qid))
		if done then return true end
	end
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		return Readable(pcall(C_QuestLog.IsQuestFlaggedCompleted, qid)) == true
	end
	return false
end

local requested = {}

local function QuestName(qid)
	local name
	if C_QuestLog and C_QuestLog.GetTitleForQuestID then
		name = Readable(pcall(C_QuestLog.GetTitleForQuestID, qid))
	end
	if type(name) == "string" and name ~= "" then return name end
	if not requested[qid] and C_QuestLog and C_QuestLog.RequestLoadQuestByID then
		requested[qid] = true
		pcall(C_QuestLog.RequestLoadQuestByID, qid)
	end
	return "Quest #" .. qid
end

local function QuestLevel(qid)
	local q = Attune_Data.quests and Attune_Data.quests[qid]
	return q and tonumber(q[1])
end

------------------------------------------------------------------------------------------------------------------------
-- The checklist panel
------------------------------------------------------------------------------------------------------------------------

local function RowTooltip(row)
	if not row.qid then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if not pcall(GameTooltip.SetHyperlink, GameTooltip, "quest:" .. row.qid) then
		GameTooltip:SetText(row.name:GetText())
	end
	if row.afterText then GameTooltip:AddLine(row.afterText, 0.7, 0.7, 0.7, true) end
	GameTooltip:Show()
end

local function GetRow(i)
	local row = rows[i]
	if row then return row end
	row = CreateFrame("Frame", nil, content)
	row:SetHeight(ROW_HEIGHT)
	row:EnableMouse(true)
	row:SetScript("OnEnter", RowTooltip)
	row:SetScript("OnLeave", GameTooltip_Hide)

	-- The box shows the quest log: it is not clicked
	row.box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
	row.box:SetSize(22, 22)
	row.box:SetPoint("LEFT", 4, 0)
	row.box:EnableMouse(false)

	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.name:SetPoint("LEFT", row.box, "RIGHT", 4, 0)
	row.name:SetJustifyH("LEFT")

	row.where = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.where:SetPoint("RIGHT", -8, 0)
	row.where:SetJustifyH("RIGHT")
	row.name:SetPoint("RIGHT", row.where, "LEFT", -8, 0)

	rows[i] = row
	return row
end

local function GetSection(i)
	local s = sections[i]
	if s then return s end
	s = CreateFrame("Frame", nil, content)
	s:SetHeight(30)
	s.title = s:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	s.title:SetPoint("BOTTOMLEFT", 4, 4)
	s.count = s:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	s.count:SetPoint("BOTTOMRIGHT", -8, 5)
	s.line = s:CreateTexture(nil, "ARTWORK")
	s.line:SetColorTexture(1, 0.82, 0, 0.35)
	s.line:SetHeight(1)
	s.line:SetPoint("BOTTOMLEFT", 0, 0)
	s.line:SetPoint("BOTTOMRIGHT", 0, 0)
	sections[i] = s
	return s
end

local function SortEntries(list)
	table.sort(list, function(a, b)
		if a.location ~= b.location then return a.location < b.location end
		local la, lb = QuestLevel(a.qid) or 0, QuestLevel(b.qid) or 0
		if la ~= lb then return la < lb end
		return QuestName(a.qid) < QuestName(b.qid)
	end)
end

local function Render()
	if not panel or not current then return end
	local before, inside = BuildChecklist(current.id, current.name)
	SortEntries(before)
	SortEntries(inside)

	header:SetText(current.name .. (current.levels and ("  |cff999999(" .. current.levels .. ")|r") or ""))

	local width = math.max(200, scroll:GetWidth())
	content:SetWidth(width)
	local y, rowIndex = 0, 0

	local function AddSection(index, title, list, emptyText)
		local s = GetSection(index)
		local ready = 0
		for _, e in ipairs(list) do
			if InLog(e.qid) or Completed(e.qid) then ready = ready + 1 end
		end
		s.title:SetText(title)
		s.count:SetText(#list > 0 and string.format("%s%d / %d in log|r", ready == #list and "|cff40ff40" or "|cffffd100", ready, #list) or "")
		s:ClearAllPoints()
		s:SetPoint("TOPLEFT", 0, -y)
		s:SetPoint("TOPRIGHT", 0, -y)
		s:Show()
		y = y + 34

		if #list == 0 then
			rowIndex = rowIndex + 1
			local row = GetRow(rowIndex)
			row.qid, row.afterText = nil, nil
			row.box:Hide()
			row.name:SetText("|cff999999" .. emptyText .. "|r")
			row.where:SetText("")
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetPoint("TOPRIGHT", 0, -y)
			row:Show()
			y = y + ROW_HEIGHT
		end

		for _, e in ipairs(list) do
			rowIndex = rowIndex + 1
			local row = GetRow(rowIndex)
			local inLog, done = InLog(e.qid), Completed(e.qid)
			local level = QuestLevel(e.qid)
			row.qid = e.qid
			row.afterText = e.after and ("Comes after: " .. QuestName(e.after)) or nil
			row.box:Show()
			row.box:SetChecked(inLog or done)
			row.box:SetAlpha(done and not inLog and 0.4 or 1)
			local text = (level and ("|cff999999[" .. level .. "]|r ") or "") .. QuestName(e.qid)
			if done and not inLog then
				text = "|cff808080" .. (level and ("[" .. level .. "] ") or "") .. QuestName(e.qid) .. "  (already done)|r"
			elseif inLog then
				text = text .. "  |cff40ff40in log|r"
			elseif e.after then
				text = text .. "  |cff999999(after " .. QuestName(e.after) .. ")|r"
			end
			row.name:SetText(text)
			row.where:SetText(e.location)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetPoint("TOPRIGHT", 0, -y)
			row:Show()
			y = y + ROW_HEIGHT
		end
		y = y + 12
	end

	AddSection(1, "Have these before you go in", before, "No quests to pick up beforehand.")
	AddSection(2, "Picked up inside", inside, "No quests picked up inside.")

	for i = rowIndex + 1, #rows do rows[i]:Hide() end
	content:SetHeight(math.max(1, y))
end

local function CreatePanel()
	panel = CreateFrame("Frame", "KyrPlusAttuneChecklist", host)
	local bg = panel:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.04, 0.04, 0.05, 0.97)
	panel:EnableMouse(true) -- keep clicks and drags off Attune's chain underneath
	panel:EnableMouseWheel(true)

	header = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	header:SetPoint("TOPLEFT", 12, -10)
	header:SetJustifyH("LEFT")

	scroll = CreateFrame("ScrollFrame", "KyrPlusAttuneChecklistScroll", panel, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 8, -46)
	scroll:SetPoint("BOTTOMRIGHT", -30, 8)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(1, 1)
	scroll:SetScrollChild(content)
	scroll:SetScript("OnSizeChanged", function() if panel:IsShown() then Render() end end)

	panel:SetScript("OnShow", Render)
end

------------------------------------------------------------------------------------------------------------------------
-- Tabs
------------------------------------------------------------------------------------------------------------------------

local function ShowTab(which)
	db.tab = which
	for name, button in pairs(tabs) do
		if name == which then button:LockHighlight() else button:UnlockHighlight() end
	end
	if which == "checklist" then
		panel:Show()
		Render()
	else
		panel:Hide()
	end
end

local function CreateTab(name, text)
	local b = CreateFrame("Button", nil, host, "UIPanelButtonTemplate")
	b:SetSize(90, 22)
	b:SetText(text)
	b:SetScript("OnClick", function() ShowTab(name) end)
	tabs[name] = b
	return b
end

-- Put the tabs and the panel on the dungeon page's scroll frame, above Attune's chain and its zoom slider
local function Attach(frame)
	if not panel then
		host = frame
		CreatePanel()
		CreateTab("checklist", "Checklist")
		CreateTab("chain", "Quest Chain")
	end
	host = frame
	panel:SetParent(host)
	panel:ClearAllPoints()
	panel:SetAllPoints(host)
	panel:SetFrameStrata(host:GetFrameStrata())
	panel:SetFrameLevel(host:GetFrameLevel() + 60)
	-- Left of Attune's zoom slider (160 wide, 26 from the right edge)
	tabs.checklist:SetParent(host)
	tabs.checklist:ClearAllPoints()
	tabs.checklist:SetPoint("TOPRIGHT", host, "TOPRIGHT", -196, -10)
	tabs.chain:SetParent(host)
	tabs.chain:ClearAllPoints()
	tabs.chain:SetPoint("RIGHT", tabs.checklist, "LEFT", -4, 0)
	for _, b in pairs(tabs) do
		b:SetFrameStrata(host:GetFrameStrata())
		b:SetFrameLevel(host:GetFrameLevel() + 70)
	end
end

local function HideAll()
	if not panel then return end
	panel:Hide()
	for _, b in pairs(tabs) do b:Hide() end
end

-- The dungeon page's scroll frame, found from Attune's chain frame
local function PageFrame()
	local root = _G.Attune_GraphRoot
	local content = root and root:GetParent()
	local widget = content and content.obj
	return widget and widget.frame
end

local function OnSelect(attuneId)
	current = nil
	local a = attuneId and AttuneById(attuneId)
	local frame = PageFrame()
	if not a or a.GROUP ~= DungeonsGroup() or not frame then
		HideAll()
		return
	end
	current = { id = a.ID, name = a.NAME, levels = a.LEVELS }
	Attach(frame)
	for _, b in pairs(tabs) do b:Show() end
	ShowTab(db.tab == "checklist" and "checklist" or "chain")
end

------------------------------------------------------------------------------------------------------------------------
-- Setup and updates
------------------------------------------------------------------------------------------------------------------------

local pending = false
local function RenderSoon()
	if pending or not (panel and panel:IsVisible()) then return end
	pending = true
	C_Timer.After(0.2, function()
		pending = false
		if panel:IsVisible() then Render() end
	end)
end

local function OnQuestChange()
	RenderSoon()
end

ns.RegisterModule({
	key = "attuneChecklist",
	name = "Attune Checklist",
	category = "Quests & Maps",
	group = "Dungeons",
	description = "Adds a Checklist tab to Attune's dungeon pages: the quests to have in your quest log before you go in, and the ones you pick up inside, each ticked while it's in your log.",
	requires = "Attune",
	requiresTitle = "Attune",
	OnLogin = function(moduleDB)
		db = moduleDB
		if type(Attune_Select) ~= "function" or type(Attune_Data) ~= "table" then
			ns.Print("Attune Checklist: this version of Attune isn't one it knows, so there's no checklist.")
			return
		end
		hooksecurefunc("Attune_Select", OnSelect)
		-- Attune's Results view replaces the dungeon pages: take the tabs off until a page is shown again
		if type(Attune_ToggleView) == "function" then
			hooksecurefunc("Attune_ToggleView", function()
				local resultsButton = _G.GuildButton
				local treeShown = resultsButton and AttuneLang and resultsButton:GetText() == AttuneLang["Results"]
				if not treeShown then HideAll() end
			end)
		end
		local f = CreateFrame("Frame")
		f:RegisterEvent("QUEST_LOG_UPDATE")
		f:RegisterEvent("QUEST_ACCEPTED")
		f:RegisterEvent("QUEST_REMOVED")
		f:RegisterEvent("QUEST_TURNED_IN")
		f:RegisterEvent("QUEST_DATA_LOAD_RESULT")
		f:SetScript("OnEvent", OnQuestChange)
	end,
})
