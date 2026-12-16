-- Rested Forever: /xp shows every character Alts Forever knows about, how much rested XP each has built up
-- (estimated for logged-out ones) and which logged out outside an inn. Reads AltsForeverDB only; never writes to it.
-- Characters can be hidden from the list (deleted ones, say): the names are kept in this module's own saved table, so
-- nothing is removed from Alts Forever, and the Hidden view brings them back.
local _, ns = ...

---------------------------------------------------------------------------
-- Tunables (Classic rules; Forever may differ)
---------------------------------------------------------------------------
-- Rested XP builds at 5% of a level per 8 hours logged out in an inn or city...
local RATE_RESTING = 0.05 / (8 * 3600)    -- fraction of a level per second
-- ...and a quarter of that anywhere else.
local AWAY_FACTOR = 0.25
-- Classic caps rested XP at 150% of a level.
local BASE_CAP = 1.5
-- Forever's Legacy talent "Well Rested" (0-5 ranks, stored by Alts Forever as c.wellRested) makes rested XP build
-- 4% faster and raises the cap 4% per rank: 150% x 1.20 = 180% at rank 5, which matches the save file exactly.
local WELL_RESTED_STEP = 0.04
local MAX_RANK = 5
local REFRESH_SECONDS = 15                -- panel refresh while open

---------------------------------------------------------------------------
local floor, max, min, format = math.floor, math.max, math.min, string.format
local ROW_H, PANEL_W, PANEL_H = 50, 440, 470

local db -- this module's saved table: pos = { point, relativePoint, x, y }, hidden = { [character key] = true }
local frame, footer, empty, content, title, viewButton
local showHidden = false -- the Hidden view: lists the hidden characters instead
local Refresh
local rows = {}

local function MaxLevel()
	return (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
end

-- Same full-name rule as Alts Forever: newer builds return first name and surname as UnitName's two values, older
-- ones the full name as the first value.
local function PlayerKey()
	local first, surname = UnitName("player")
	if surname and surname ~= "" then return first .. " " .. surname end
	return first
end

local function Commas(n)
	n = floor(n + 0.5)
	if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
	local s = tostring(n)
	local k
	repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
	return s
end

local function Ago(seconds)
	if seconds < 60 then return "just now" end
	if seconds < 3600 then return format("%dm ago", floor(seconds / 60)) end
	if seconds < 48 * 3600 then return format("%dh ago", floor(seconds / 3600)) end
	return format("%dd ago", floor(seconds / 86400))
end

local function Duration(seconds)
	if seconds < 3600 then return format("%dm", math.ceil(seconds / 60)) end
	if seconds < 86400 then return format("%dh", math.ceil(seconds / 3600)) end
	local d = floor(seconds / 86400)
	local h = floor((seconds - d * 86400) / 3600)
	return h > 0 and format("%dd %dh", d, h) or format("%dd", d)
end

local function ClassHex(class)
	local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if not c then return "ffffffff" end
	return c.colorStr or format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
end

local function WellRestedRank(c)
	local alts = AltsForeverDB
	local rank = tonumber(c.wellRested) or (alts and tonumber(alts.wellRested)) or 0
	return max(0, min(MAX_RANK, rank))
end

---------------------------------------------------------------------------
-- The estimate. Returns a table describing one character, or nil if unusable.
---------------------------------------------------------------------------
local function Describe(key, c, now, liveKey)
	if type(c) ~= "table" then return nil end
	local live = (key == liveKey)
	local level, xp, xpMax, rested, resting, saved
	if live then
		level, xp, xpMax = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
		rested, resting, saved = GetXPExhaustion() or 0, IsResting() and true or false, now
	else
		level, xp, xpMax, rested = c.level, c.xp, c.xpMax, c.rested
		resting = c.resting and true or false   -- Alts Forever saves "not resting" as nil
		saved = max(tonumber(c.seen) or 0, tonumber(c.updated) or 0, tonumber(c.playedAt) or 0)
	end
	local d = {
		key = key, name = c.name or key, class = c.class, realm = c.realm or "?",
		level = level or 0, live = live, resting = resting,
		saved = saved > 0 and saved or nil,
	}
	d.maxed = d.level >= MaxLevel()
	if d.maxed or not xpMax or xpMax <= 0 or not rested then
		d.pct = -1
		return d
	end

	local bonus = 1 + WELL_RESTED_STEP * WellRestedRank(c)
	local cap = xpMax * BASE_CAP * bonus
	local rate = xpMax * RATE_RESTING * bonus * (resting and 1 or AWAY_FACTOR)
	local elapsed = (not live and d.saved) and max(0, now - d.saved) or 0
	local est
	if rested >= cap then
		est = rested                              -- never clamp a recorded value down
	else
		est = min(cap, rested + rate * elapsed)
	end
	d.xpMax, d.cap, d.rested, d.est = xpMax, cap, rested, est
	d.pct = est / xpMax * 100
	d.capPct = cap / xpMax * 100
	d.over = rested > cap + 0.5
	d.full = est >= cap - 0.5
	d.toFull = (not d.full) and (cap - est) / rate or 0
	return d
end

-- The characters for the current view, sorted, and how many are hidden. The character you're on is never hidden.
local function Collect()
	local alts = AltsForeverDB
	local list, hiddenCount = {}, 0
	local now, liveKey = time(), PlayerKey()
	if type(alts) ~= "table" or type(alts.chars) ~= "table" then return list, now, hiddenCount end
	for key, c in pairs(alts.chars) do
		local hidden = key ~= liveKey and db.hidden[key] or false
		if hidden then hiddenCount = hiddenCount + 1 end
		if hidden == showHidden then
			local d = Describe(key, c, now, liveKey)
			if d then list[#list + 1] = d end
		end
	end
	table.sort(list, function(a, b)
		if a.pct ~= b.pct then return a.pct > b.pct end
		if a.level ~= b.level then return a.level > b.level end
		return a.name < b.name
	end)
	return list, now, hiddenCount
end

-- Hide a character from the list, or bring it back when the Hidden view is showing
local function ToggleHidden(key)
	db.hidden[key] = not showHidden or nil
	GameTooltip:Hide()
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	Refresh()
end

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------
local function GetRow(i)
	if rows[i] then return rows[i] end
	local r = CreateFrame("Frame", nil, content)
	r:SetSize(PANEL_W - 60, ROW_H)
	r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)

	r.bg = r:CreateTexture(nil, "BACKGROUND")
	r.bg:SetAllPoints()
	r.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)

	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	r.name:SetPoint("TOPLEFT", 4, -3)
	r.name:SetJustifyH("LEFT")

	r.saved = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	r.saved:SetPoint("TOPRIGHT", -22, -5)
	r.saved:SetJustifyH("RIGHT")

	-- Hide (or, in the Hidden view, bring back): faint until the mouse is on it
	r.hide = CreateFrame("Button", nil, r)
	r.hide:SetSize(14, 14)
	r.hide:SetPoint("TOPRIGHT", -3, -3)
	r.hide.icon = r.hide:CreateTexture(nil, "ARTWORK")
	r.hide.icon:SetAllPoints()
	r.hide:SetAlpha(0.4)
	r.hide:SetScript("OnClick", function(self) ToggleHidden(self.key) end)
	r.hide:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if showHidden then
			GameTooltip:SetText("Show " .. self.name .. " again")
			GameTooltip:AddLine("Puts it back on the rested XP list.", 1, 0.82, 0, true)
		else
			GameTooltip:SetText("Hide " .. self.name)
			GameTooltip:AddLine("Takes it off this list, for a deleted character say. Hidden, at the top of the window, brings it back.",
				1, 0.82, 0, true)
		end
		GameTooltip:Show()
	end)
	r.hide:SetScript("OnLeave", function(self) self:SetAlpha(0.4); GameTooltip:Hide() end)

	r.bar = CreateFrame("StatusBar", nil, r)
	r.bar:SetPoint("TOPLEFT", 4, -19)
	r.bar:SetPoint("TOPRIGHT", -4, -19)
	r.bar:SetHeight(14)
	r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	r.bar:SetMinMaxValues(0, 1)
	r.bar.bg = r.bar:CreateTexture(nil, "BACKGROUND")
	r.bar.bg:SetAllPoints()
	r.bar.bg:SetColorTexture(0, 0, 0, 0.5)
	r.bar.text = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.bar.text:SetPoint("CENTER")

	r.warn = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	r.warn:SetPoint("TOPLEFT", 4, -36)
	r.warn:SetJustifyH("LEFT")
	r.warn:SetTextColor(1, 0.25, 0.25)

	rows[i] = r
	return r
end

local WARN_ICON = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:12:12|t "

local function FillRow(r, d, now)
	local realm = d.realm
	r.name:SetText(format("|c%s%s|r  |cffbbbbbbLv %d - %s|r%s", ClassHex(d.class), d.name,
		d.level, realm, d.live and "  |cff00ff00(you)|r" or ""))
	if d.live then
		r.saved:SetText("live")
	else
		r.saved:SetText(d.saved and ("saved " .. Ago(now - d.saved)) or "never saved")
	end
	r.hide.key, r.hide.name = d.key, d.name
	r.hide.icon:SetTexture(showHidden and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-GroupLoot-Pass-Up")
	r.hide:SetShown(not d.live)   -- the character you're on always stays on the list
	r.warn:SetText("")
	r:SetAlpha(1)

	if d.maxed then
		r.bar:SetValue(0)
		r.bar.text:SetText("|cff888888Max level|r")
		r:SetAlpha(0.45)
		return
	elseif d.pct < 0 then
		r.bar:SetValue(0)
		r.bar.text:SetText("|cff888888No XP data yet - log in once|r")
		return
	end

	r.bar:SetValue(min(1, d.est / d.cap))
	if d.over then
		r.bar:SetStatusBarColor(1, 0.5, 0)
	elseif d.full then
		r.bar:SetStatusBarColor(0.2, 0.9, 0.2)
	else
		r.bar:SetStatusBarColor(0.25, 0.45, 1)
	end

	local tail
	if d.over then
		tail = "|cffff8000over cap|r"
	elseif d.full then
		tail = "|cff40ff40full|r"
	else
		tail = "full in " .. Duration(d.toFull)
	end
	r.bar.text:SetText(format("%d%% of a level  -  %s XP%s  -  %s", floor(d.pct + 0.5),
		Commas(d.est), d.live and "" or " est.", tail))

	if not d.resting then
		if d.live then
			r.warn:SetText(WARN_ICON .. "Not resting here - log out in an inn or city")
		else
			r.warn:SetText(WARN_ICON .. "Not resting - logged out outside an inn/city (1/4 rate)")
		end
	end
end

function Refresh()
	local list, now, hiddenCount = Collect()
	if showHidden and hiddenCount == 0 then   -- the last one was brought back
		showHidden = false
		list, now, hiddenCount = Collect()
	end
	title:SetText(showHidden and "Hidden characters" or "Rested XP")
	viewButton:SetText(showHidden and "Back" or format("Hidden (%d)", hiddenCount))
	viewButton:SetShown(showHidden or hiddenCount > 0)
	for i, d in ipairs(list) do
		local r = GetRow(i)
		FillRow(r, d, now)
		r:Show()
	end
	for i = #list + 1, #rows do rows[i]:Hide() end
	content:SetHeight(max(10, #list * ROW_H))
	if type(AltsForeverDB) ~= "table" then
		empty:SetText("Alts Forever data not found.")
	elseif #list == 0 then
		empty:SetText("No characters recorded yet.")
	else
		empty:SetText("")
	end
	footer:SetText(format("Builds %.0f%%/8h resting, %.2f%%/8h elsewhere; cap %.0f%% (+%.0f%%/Well Rested rank). Drag to move.",
		RATE_RESTING * 8 * 3600 * 100, RATE_RESTING * AWAY_FACTOR * 8 * 3600 * 100, BASE_CAP * 100,
		WELL_RESTED_STEP * 100))
end

local function Build()
	frame = CreateFrame("Frame", "KyrPlusRestedXPFrame", UIParent, "BackdropTemplate")
	frame:SetSize(PANEL_W, PANEL_H)
	frame:SetPoint("CENTER")
	local p = db.pos
	if type(p) == "table" and p[1] then
		frame:ClearAllPoints()
		frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
	end
	frame:SetFrameStrata("DIALOG")
	frame:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 32,
		insets = { left = 11, right = 12, top = 12, bottom = 11 },
	})
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint()
		db.pos = { point, relPoint, x, y }
	end)
	frame:Hide()
	tinsert(UISpecialFrames, "KyrPlusRestedXPFrame")   -- Escape closes it

	title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", 0, -18)

	-- Switches to the hidden characters and back; only there while some are hidden
	viewButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	viewButton:SetSize(90, 20)
	viewButton:SetPoint("TOPLEFT", 18, -17)
	viewButton:SetScript("OnClick", function()
		showHidden = not showHidden
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Refresh()
	end)

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -6, -6)

	footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	footer:SetPoint("BOTTOMLEFT", 20, 18)
	footer:SetPoint("BOTTOMRIGHT", -20, 18)
	footer:SetJustifyH("LEFT")

	empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	empty:SetPoint("CENTER")

	local scroll = CreateFrame("ScrollFrame", "KyrPlusRestedXPScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 18, -44)
	scroll:SetPoint("BOTTOMRIGHT", -38, 38)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(PANEL_W - 56, 10)
	scroll:SetScrollChild(content)

	local since = 0
	frame:SetScript("OnShow", function() since = 0; showHidden = false; Refresh() end)
	frame:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since >= REFRESH_SECONDS then since = 0; Refresh() end
	end)

	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_XP_UPDATE")
	events:RegisterEvent("UPDATE_EXHAUSTION")
	events:RegisterEvent("PLAYER_UPDATE_RESTING")
	events:RegisterEvent("PLAYER_LEVEL_UP")
	events:SetScript("OnEvent", function()
		if frame:IsShown() then Refresh() end
	end)
end

ns.RegisterModule({
	key = "restedForever",
	name = "Rested Forever",
	category = "Characters",
	group = "Rested XP",
	description = "A window listing every character Alts Forever knows about, with how much rested XP each has built up (estimated for logged-out ones) and which ones logged out outside an inn. The x beside a character hides it, for deleted ones say, and Hidden at the top brings it back.",
	commands = "/xp opens or closes the rested XP window (also /restedforever).",
	requires = "AltsForever",
	requiresTitle = "Alts Forever",
	OnLogin = function(moduleDB)
		db = moduleDB
		db.hidden = db.hidden or {}
		Build()
		SLASH_KYRPLUS_RESTEDFOREVER1 = "/xp"
		SLASH_KYRPLUS_RESTEDFOREVER2 = "/restedforever"
		SlashCmdList.KYRPLUS_RESTEDFOREVER = function()
			frame:SetShown(not frame:IsShown())
		end
	end,
})
