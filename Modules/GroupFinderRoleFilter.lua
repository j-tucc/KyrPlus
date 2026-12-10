-- Group Finder Filter (was Group Finder Role Filter): adds Tank / Healer / DPS filters to Blizzard's Vanilla-style
-- group finder (Blizzard_GroupFinder_VanillaStyle: LFGParentFrame / LFGBrowseFrame).
--
-- How it works: after Blizzard's LFGBrowseFrame:UpdateResults() fills the ScrollBox, we replace the data provider
-- with a filtered copy built from LFGBrowseFrame.results. Blizzard's own tables (self.results) are only read, never
-- written. Signing up / inviting still runs through Blizzard's code.
--
-- The group finder loads on demand, so this module waits for it rather than using `requires`.
local _, ns = ...

local BLIZZ_ADDON = "Blizzard_GroupFinder_VanillaStyle"

local DEFAULTS = {
	enabled = true,     -- master switch
	tank = true,
	healer = true,
	dps = true,
	leaderOnly = false, -- groups: match on the leader's role only
	showNoRole = true,  -- keep listings that have no role info
}

local db
local browse          -- LFGBrowseFrame once loaded
local panel           -- our filter panel
local hooked = false
local lastShown, lastTotal = 0, 0
local RETAIN = ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition

local function Print(msg)
	ns.Print("Group Finder Filter: " .. tostring(msg))
end

---------------------------------------------------------------------------
-- Role detection
---------------------------------------------------------------------------

local ASSIGNED = { TANK = "tank", HEALER = "healer", DAMAGER = "dps" }

-- Adds a player's roles into `set`. Prefers the roles they listed (lfgRoles), falls back to the role they're
-- assigned in the group. Returns true if any role info was found.
local function AddRoles(set, lfgRoles, assignedRole)
	local found = false
	if type(lfgRoles) == "table" and (lfgRoles.tank or lfgRoles.healer or lfgRoles.dps) then
		if lfgRoles.tank then set.tank = true end
		if lfgRoles.healer then set.healer = true end
		if lfgRoles.dps then set.dps = true end
		found = true
	elseif assignedRole and ASSIGNED[assignedRole] then
		set[ASSIGNED[assignedRole]] = true
		found = true
	end
	return found
end

-- Returns lfgRoles, assignedRole, isLeader for member `i` of a listing.
local function GetMember(resultID, i)
	if C_LFGList.GetSearchResultPlayerInfo then
		local ok, info = pcall(C_LFGList.GetSearchResultPlayerInfo, resultID, i)
		if ok and type(info) == "table" then
			return info.lfgRoles, info.assignedRole, info.isLeader
		end
	end
	if C_LFGList.GetSearchResultMemberInfo then
		-- Older API: name, assignedRole, classFile, ... (no lfgRoles)
		local ok, a, b = pcall(C_LFGList.GetSearchResultMemberInfo, resultID, i)
		if ok then
			if type(a) == "table" then return a.lfgRoles, a.assignedRole, a.isLeader end
			return nil, b, i == 1
		end
	end
end

local function LeaderRoles(resultID, set)
	if C_LFGList.GetSearchResultLeaderInfo then
		local ok, info = pcall(C_LFGList.GetSearchResultLeaderInfo, resultID)
		if ok and type(info) == "table" and AddRoles(set, info.lfgRoles, info.assignedRole) then
			return true
		end
	end
	if C_LFGList.GetSearchResultMemberCounts then
		local ok, c = pcall(C_LFGList.GetSearchResultMemberCounts, resultID)
		if ok and type(c) == "table" and (c.LEADER_ROLE_TANK or c.LEADER_ROLE_HEALER or c.LEADER_ROLE_DAMAGER) then
			if c.LEADER_ROLE_TANK then set.tank = true end
			if c.LEADER_ROLE_HEALER then set.healer = true end
			if c.LEADER_ROLE_DAMAGER then set.dps = true end
			return true
		end
	end
	return false
end

-- Returns a set {tank=, healer=, dps=} and whether anything was known.
local function GetListingRoles(resultID)
	local info = C_LFGList.GetSearchResultInfo(resultID)
	if not info then return nil, false end
	local n = info.numMembers or 1
	local set = {}

	if n <= 1 then
		local lfg, assigned = GetMember(resultID, 1)
		if AddRoles(set, lfg, assigned) then return set, true end
		return set, LeaderRoles(resultID, set)
	end

	if db.leaderOnly then
		if LeaderRoles(resultID, set) then return set, true end
		for i = 1, n do
			local lfg, assigned, isLeader = GetMember(resultID, i)
			if isLeader then return set, AddRoles(set, lfg, assigned) end
		end
		return set, false
	end

	local known = false
	for i = 1, n do
		local lfg, assigned = GetMember(resultID, i)
		if AddRoles(set, lfg, assigned) then known = true end
	end
	if not known and C_LFGList.GetSearchResultMemberCounts then
		local ok, c = pcall(C_LFGList.GetSearchResultMemberCounts, resultID)
		if ok and type(c) == "table" then
			if (c.TANK or 0) > 0 then set.tank = true; known = true end
			if (c.HEALER or 0) > 0 then set.healer = true; known = true end
			if (c.DAMAGER or 0) > 0 then set.dps = true; known = true end
		end
	end
	return set, known
end

local function FilterActive()
	return db.enabled and not (db.tank and db.healer and db.dps)
end

local function Passes(resultID)
	local info = C_LFGList.GetSearchResultInfo(resultID)
	if info and info.hasSelf then return true end -- always show your own listing
	local set, known = GetListingRoles(resultID)
	if not known then return db.showNoRole end
	return (set.tank and db.tank) or (set.healer and db.healer) or (set.dps and db.dps) or false
end

---------------------------------------------------------------------------
-- Applying the filter to the browse list
---------------------------------------------------------------------------

local function UpdateCountText()
	if not panel then return end
	if browse and browse.searching then
		panel.count:SetText("Searching...")
	else
		panel.count:SetFormattedText("Showing %d of %d", lastShown, lastTotal)
	end
	panel.empty:SetShown(lastTotal > 0 and lastShown == 0 and browse and browse:IsShown() and not browse.searching)
end

-- Forever's browse list is a tree: optional "Solo Players" / "Groups" divider nodes with the listings nested under
-- them. This mirrors LFGBrowseMixin:UpdateResults (Blizzard_LFGVanilla_Browse.lua, forever branch 1.60.1) but skips
-- listings that fail the role filter.
local function BuildTree(results, filter)
	local dp = CreateTreeDataProvider()
	local shown = 0
	local useCategories = LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES and LFGVanillaBrowseDividerType
	local currentSubtree, currentCategory
	for index = 1, #results do
		local resultID = results[index]
		local info = C_LFGList.GetSearchResultInfo(resultID)
		if info and (not filter or Passes(resultID)) then
			shown = shown + 1
			local category
			if useCategories and not info.hasSelf then
				if (info.numMembers or 1) <= 1 then
					category = LFGVanillaBrowseDividerType.CategorySolo
				else
					category = LFGVanillaBrowseDividerType.CategoryGroup
				end
			end
			if category and category ~= currentCategory then
				currentCategory = category
				currentSubtree = dp:Insert({ index = nil, dividerType = category })
			end
			if currentSubtree then
				currentSubtree:Insert({ index = index, resultID = resultID, category = category })
			else
				dp:Insert({ index = index, resultID = resultID })
			end
		end
	end
	return dp, shown
end

local filteredLast = false -- whether the list on screen is our filtered copy

local function ApplyFilter()
	if not browse or not browse.ScrollBox then return end
	local results = browse.results or {}
	lastTotal = #results

	-- Blizzard shows a spinner / "no results" and no data provider in these states.
	if browse.searching or browse.searchFailed or (browse.totalResults or 0) == 0 then
		lastShown = 0
		if not browse.searching then lastTotal = 0 end
		filteredLast = false
		UpdateCountText()
		return
	end

	local active = FilterActive()
	if not active and not filteredLast then
		-- Blizzard's own list is on screen and unfiltered: leave it alone.
		lastShown = lastTotal
		UpdateCountText()
		return
	end

	local dp, shown = BuildTree(results, active)
	lastShown = shown
	filteredLast = active
	browse.ScrollBox:SetDataProvider(dp, RETAIN)
	UpdateCountText()
end

-- Blizzard's UpdateResults always rebuilds the full list, so whatever we had on screen is gone after it runs.
local function OnBlizzardUpdate()
	filteredLast = false
	ApplyFilter()
end

-- Called when the user changes a setting: re-filter the current results.
local function Refresh()
	if panel then
		panel.tank:SetChecked(db.tank)
		panel.healer:SetChecked(db.healer)
		panel.dps:SetChecked(db.dps)
		panel.leader:SetChecked(db.leaderOnly)
		panel.noRole:SetChecked(db.showNoRole)
		panel.enabled:SetChecked(db.enabled)
		local a = db.enabled and 1 or 0.5
		panel.tank:SetAlpha(a); panel.healer:SetAlpha(a); panel.dps:SetAlpha(a)
		panel.leader:SetAlpha(a); panel.noRole:SetAlpha(a)
	end
	if browse and browse:IsShown() then
		-- A selected listing may have been filtered out; clear it like Blizzard does.
		if browse.selectionBehavior and browse.selectionBehavior.ClearSelections then
			pcall(browse.selectionBehavior.ClearSelections, browse.selectionBehavior)
		end
		ApplyFilter()
		if browse.UpdateButtonState then pcall(browse.UpdateButtonState, browse) end
	end
end

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------

local ROLE_ATLAS = {
	tank   = "groupfinder-icon-role-large-tank",
	healer = "groupfinder-icon-role-large-heal",
	dps    = "groupfinder-icon-role-large-dps",
}

local function MakeCheck(parent, label, roleKey, onClick)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	if roleKey then
		local icon = cb:CreateTexture(nil, "ARTWORK")
		icon:SetSize(16, 16)
		icon:SetPoint("LEFT", cb, "RIGHT", 0, 0)
		icon:SetAtlas(ROLE_ATLAS[roleKey], false)
		text:SetPoint("LEFT", icon, "RIGHT", 3, 0)
	else
		text:SetPoint("LEFT", cb, "RIGHT", 1, 0)
	end
	text:SetText(label)
	cb.label = text
	cb:SetScript("OnClick", onClick)
	return cb
end

local function CreatePanel()
	if panel then return end
	local template = BackdropTemplateMixin and "BackdropTemplate" or nil
	panel = CreateFrame("Frame", "KyrPlusRoleFilterPanel", browse, template)
	panel:SetSize(150, 196)
	-- Dock outside the right edge of the whole group finder window so we never cover its list or scroll bar.
	-- Forever puts side tabs (Listing / Browsing / Who) on that edge at TOPRIGHT y=-60, so sit to the right of the
	-- tab column.
	local anchor = _G.LFGParentFrame or browse
	local sideTab = anchor.ListingTab
	if type(sideTab) == "table" and sideTab.GetRight then
		panel:SetPoint("TOPLEFT", sideTab, "TOPRIGHT", 4, 0)
	else
		panel:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 2, -60)
	end
	panel:SetFrameStrata(anchor:GetFrameStrata())
	panel:SetFrameLevel(anchor:GetFrameLevel() + 50)
	panel:SetToplevel(true)
	panel:EnableMouse(true)
	local bg = panel:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", 3, -3)
	bg:SetPoint("BOTTOMRIGHT", -3, 3)
	bg:SetColorTexture(0.05, 0.05, 0.05, 0.95)
	if panel.SetBackdrop then
		panel:SetBackdrop({
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 14,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		panel:SetBackdropBorderColor(0.6, 0.5, 0.3, 1)
	end

	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, -9)
	title:SetText("Role Filter")

	panel.enabled = MakeCheck(panel, "On", nil, function(self)
		db.enabled = self:GetChecked() and true or false
		Refresh()
	end)
	panel.enabled:SetPoint("TOPRIGHT", -30, -3)
	panel.enabled:SetSize(20, 20)

	local function roleClick(key)
		return function(self)
			db[key] = self:GetChecked() and true or false
			if not db.enabled then db.enabled = true end
			Refresh()
		end
	end
	panel.tank = MakeCheck(panel, "Tank", "tank", roleClick("tank"))
	panel.tank:SetPoint("TOPLEFT", 6, -28)
	panel.healer = MakeCheck(panel, "Healer", "healer", roleClick("healer"))
	panel.healer:SetPoint("TOPLEFT", panel.tank, "BOTTOMLEFT", 0, 2)
	panel.dps = MakeCheck(panel, "DPS", "dps", roleClick("dps"))
	panel.dps:SetPoint("TOPLEFT", panel.healer, "BOTTOMLEFT", 0, 2)

	panel.leader = MakeCheck(panel, "Leader role only", nil, function(self)
		db.leaderOnly = self:GetChecked() and true or false
		Refresh()
	end)
	panel.leader:SetPoint("TOPLEFT", panel.dps, "BOTTOMLEFT", 0, -4)
	panel.leader:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Leader role only")
		GameTooltip:AddLine("For groups, match only the leader's role instead of any member's.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	panel.leader:SetScript("OnLeave", GameTooltip_Hide)

	panel.noRole = MakeCheck(panel, "No role listed", nil, function(self)
		db.showNoRole = self:GetChecked() and true or false
		Refresh()
	end)
	panel.noRole:SetPoint("TOPLEFT", panel.leader, "BOTTOMLEFT", 0, 2)
	panel.noRole:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("No role listed")
		GameTooltip:AddLine("Keep listings from players who didn't pick any role. Only matters while a role is unticked.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	panel.noRole:SetScript("OnLeave", GameTooltip_Hide)

	panel.count = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.count:SetPoint("BOTTOMLEFT", 10, 10)
	panel.count:SetPoint("BOTTOMRIGHT", -10, 10)
	panel.count:SetJustifyH("LEFT")

	-- Shown over the list when the role filter hides every listing.
	panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	panel.empty:SetWidth(240)
	panel.empty:SetPoint("TOP", browse.BackgroundArt or browse.ScrollBox, "TOP", 0, -40)
	panel.empty:SetText("No listings match your role filter.")
	panel.empty:Hide()

	Refresh()
	UpdateCountText()
end

---------------------------------------------------------------------------
-- Hooking
---------------------------------------------------------------------------

local function TryHook()
	if hooked then return true end
	browse = _G.LFGBrowseFrame
	if not browse or type(browse.UpdateResults) ~= "function" or not browse.ScrollBox then
		return false
	end
	hooked = true
	CreatePanel()
	-- Runs after Blizzard has built its (unfiltered) data provider.
	hooksecurefunc(browse, "UpdateResults", OnBlizzardUpdate)
	browse:HookScript("OnHide", function() if panel then panel.empty:Hide() end end)
	if browse:IsShown() then ApplyFilter() end
	return true
end

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------

local function State(v) return v and "|cff00ff00on|r" or "|cffff4040off|r" end

local function SlashCommand(msg)
	msg = strlower(strtrim(msg or ""))
	if msg == "reset" then
		for k, v in pairs(DEFAULTS) do db[k] = v end
		Print("settings reset (all roles shown).")
	elseif msg == "toggle" then
		db.enabled = not db.enabled
		Print("filter " .. State(db.enabled))
	elseif msg == "on" or msg == "off" then
		db.enabled = (msg == "on")
		Print("filter " .. State(db.enabled))
	elseif msg == "tank" or msg == "healer" or msg == "dps" then
		db[msg] = not db[msg]
		db.enabled = true
		Print(msg .. " " .. State(db[msg]))
	elseif msg == "heal" then
		db.healer = not db.healer; db.enabled = true
		Print("healer " .. State(db.healer))
	elseif msg == "norole" then
		db.showNoRole = not db.showNoRole
		Print("listings with no role " .. State(db.showNoRole))
	elseif msg == "leader" then
		db.leaderOnly = not db.leaderOnly
		Print("leader role only " .. State(db.leaderOnly))
	else
		Print(("filter %s | tank %s, healer %s, dps %s | leader only %s | showing %d of %d")
			:format(State(db.enabled), State(db.tank), State(db.healer), State(db.dps),
				State(db.leaderOnly), lastShown, lastTotal))
		Print("/gfrf toggle | on | off | tank | healer | dps | leader | norole | reset")
		if not hooked then Print("group finder not loaded yet; open it once (it loads on demand).") end
		return
	end
	Refresh()
end

ns.RegisterModule({
	key = "groupFinderRoleFilter",
	name = "Group Finder Filter",
	category = "Interface",
	group = "Group finder",
	description = "Adds a Role Filter box beside the group finder with Tank, Healer and DPS ticks, so the Browse list only shows listings with the roles you want.",
	commands = "/gfrf shows the filter's state. Also /gfrf on, off, tank, healer, dps, leader, norole and reset.",
	OnLogin = function(moduleDB)
		db = moduleDB
		for k, v in pairs(DEFAULTS) do
			if db[k] == nil then db[k] = v end
		end
		if not TryHook() then
			local waiter = CreateFrame("Frame")
			waiter:RegisterEvent("ADDON_LOADED")
			waiter:SetScript("OnEvent", function(self, _, name)
				if name == BLIZZ_ADDON and TryHook() then self:UnregisterAllEvents() end
			end)
		end
		SLASH_KYRPLUS_GROUPFINDERROLEFILTER1 = "/gfrf"
		SlashCmdList.KYRPLUS_GROUPFINDERROLEFILTER = SlashCommand
	end,
})
