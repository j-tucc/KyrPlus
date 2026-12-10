-- The Kyr Plus window (/kyr), laid out after Leatrix Plus's options panel: sections in a menu down the left, each
-- tweak's switch in two columns under headings, the tooltip beside the window, and a Reload button in the footer
-- that lights up once a switch no longer matches what's running.
--
-- Pages come from the modules: module.category picks the page, module.group the heading on it. Nothing here
-- touches Blizzard frames, so opening the window or flipping a switch can't taint anything.
local ADDON, ns = ...

local WIDTH, HEIGHT = 570, 370
local MENU_WIDTH, FOOTER_HEIGHT = 130, 48
local CONTENT_X = 146 -- left edge of a page's content
local COLUMN_X = { 146, 340 }
local TOP_Y = -72 -- first heading
local ROW = 20
local LABEL_MAX = 152 -- longest checkbox label before it's cut short
local CATEGORY_ORDER = { "Automation", "Interface", "Items", "Quests & Maps", "Characters" } -- others follow, A to Z
local PARCHMENT = "Interface\\ACHIEVEMENTFRAME\\UI-GuildAchievement-Parchment-Horizontal-Desaturated.png"

local panel
local pages, pageNames = {}, {}
local checkboxes = {}
local reloadButton, reloadText
local tipOwner

local function PanelDB()
	ns.db.panel = ns.db.panel or {}
	return ns.db.panel
end

local function Sound(kit)
	if PlaySound and SOUNDKIT and SOUNDKIT[kit] then PlaySound(SOUNDKIT[kit]) end
end

---------------------------------------------------------------- tooltips, beside the window

local function AnchorTip()
	GameTooltip:ClearAllPoints()
	local room = UIParent:GetRight() * UIParent:GetEffectiveScale() - panel:GetRight() * panel:GetEffectiveScale()
	if room < 320 * GameTooltip:GetEffectiveScale() then
		GameTooltip:SetPoint("TOPRIGHT", panel, "TOPLEFT", -4, 0)
	else
		GameTooltip:SetPoint("TOPLEFT", panel, "TOPRIGHT", 4, 0)
	end
end

-- A control's tooltip: self.tiptitle, self.tiptext, and self:TipNotes() for coloured notes { text, r, g, b }.
local function ShowTip(self)
	tipOwner = self
	GameTooltip:SetOwner(self, "ANCHOR_NONE")
	AnchorTip()
	GameTooltip:SetText(self.tiptitle, 1, 0.82, 0, 1, true)
	if self.tiptext then
		GameTooltip:AddLine(self.tiptext, 1, 1, 1, true)
	end
	local notes = self.TipNotes and self:TipNotes()
	if notes and #notes > 0 then
		GameTooltip:AddLine(" ")
		for _, note in ipairs(notes) do
			GameTooltip:AddLine(note[1], note[2], note[3], note[4], true)
		end
	end
	GameTooltip:Show()
end

local function HideTip()
	if tipOwner and GameTooltip:IsOwned(tipOwner) then
		GameTooltip:Hide()
	end
	tipOwner = nil
end

---------------------------------------------------------------- state

local function AnyPending()
	for _, module in ipairs(ns.modules) do
		if ns.IsPending(module) then return true end
	end
	return false
end

local function UpdateFooter()
	local pending = AnyPending()
	reloadButton:SetEnabled(pending)
	reloadButton:SetAlpha(pending and 1 or 0.3)
	reloadText:SetShown(pending)
end

local function UpdateCheckbox(cb)
	cb:SetChecked(ns.IsOn(cb.module))
	if ns.MissingRequirement(cb.module) then
		cb.label:SetTextColor(0.5, 0.5, 0.5)
	else
		cb.label:SetTextColor(1, 1, 1)
	end
end

local function Refresh()
	for _, cb in ipairs(checkboxes) do
		UpdateCheckbox(cb)
	end
	UpdateFooter()
end

---------------------------------------------------------------- controls

local function ModuleNotes(cb)
	local module, notes = cb.module, {}
	if module.commands then
		notes[#notes + 1] = { module.commands, 1, 0.82, 0 }
	end
	if module.requires then
		local name = module.requiresTitle or module.requires
		if ns.MissingRequirement(module) then
			notes[#notes + 1] = { ("Needs %s, which isn't loaded, so this tweak is idle."):format(name), 1, 0.6, 0.2 }
		else
			notes[#notes + 1] = { ("Works with %s."):format(name), 0.6, 0.6, 0.6 }
		end
	end
	if ns.IsPending(module) then
		notes[#notes + 1] = { ("Turns %s when you reload the UI."):format(ns.IsOn(module) and "on" or "off"), 1, 0.6, 0.2 }
	else
		notes[#notes + 1] = { "Changes take effect when you reload the UI.", 0.6, 0.6, 0.6 }
	end
	return notes
end

local function OnCheckboxClick(cb)
	local on = cb:GetChecked() and true or false
	ns.db.enabled[cb.module.key] = on
	Sound(on and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
	UpdateFooter()
	if GameTooltip:IsOwned(cb) then ShowTip(cb) end -- the "turns on/off" note changed
end

local function MakeCheckbox(page, module, x, y)
	local cb = CreateFrame("CheckButton", nil, page, "ChatConfigCheckButtonTemplate")
	cb:SetPoint("TOPLEFT", x, y)
	cb.module = module
	cb.label = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	cb.label:SetPoint("LEFT", 20, 0)
	cb.label:SetJustifyH("LEFT")
	cb.label:SetWordWrap(false)
	cb.label:SetText(module.name)
	local width = cb.label:GetStringWidth()
	if width > LABEL_MAX then
		width = LABEL_MAX
		cb.label:SetWidth(width)
	end
	cb:SetHitRectInsets(0, 4 - width, 0, 0) -- the label is clickable too
	cb.tiptitle, cb.tiptext, cb.TipNotes = module.name, module.description, ModuleNotes
	cb:SetScript("OnEnter", ShowTip)
	cb:SetScript("OnLeave", HideTip)
	cb:SetScript("OnClick", OnCheckboxClick)
	checkboxes[#checkboxes + 1] = cb
	return cb
end

local function MakeHeading(parent, text, x, y)
	local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	fs:SetPoint("TOPLEFT", x, y)
	fs:SetText(text)
	return fs
end

local function MakeText(parent, text)
	local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	fs:SetWidth(WIDTH - CONTENT_X - 24)
	fs:SetJustifyH("LEFT")
	fs:SetText(text)
	return fs
end

local function MakeButton(parent, text, tip)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetText(text)
	button:SetSize(button:GetFontString():GetStringWidth() + 24, 25)
	button.tiptitle, button.tiptext = text, tip
	button:SetMotionScriptsWhileDisabled(true) -- the tooltip shows while it's greyed out
	button:SetScript("OnEnter", ShowTip)
	button:SetScript("OnLeave", HideTip)
	return button
end

---------------------------------------------------------------- pages and menu

local function ShowPage(name)
	if not pages[name] then name = "Home" end
	for pageName, page in pairs(pages) do
		page:SetShown(pageName == name)
	end
	PanelDB().page = name
end

local function MakeMenuButton(text, y)
	local button = CreateFrame("Button", nil, panel)
	button:SetSize(MENU_WIDTH - 18, 20)
	button:SetPoint("TOPLEFT", 16, y)
	button.hover = button:CreateTexture(nil, "BACKGROUND")
	button.hover:SetAllPoints()
	button.hover:SetColorTexture(0.3, 0.3, 0, 0.55)
	button.hover:Hide()
	button.selected = button:CreateTexture(nil, "BACKGROUND")
	button.selected:SetAllPoints()
	button.selected:SetColorTexture(0.3, 0.3, 0, 0.8)
	button.selected:Hide()
	button.text = button:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	button.text:SetPoint("LEFT", 16, 0)
	button.text:SetText(text)
	button:SetScript("OnEnter", function(self) self.hover:Show() end)
	button:SetScript("OnLeave", function(self) self.hover:Hide() end)
	button:SetScript("OnClick", function()
		Sound("IG_MAINMENU_OPTION")
		ShowPage(text)
	end)
	return button
end

local function MakePage(name, menuY)
	local page = CreateFrame("Frame", nil, panel)
	page:SetAllPoints()
	page:Hide()
	local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", CONTENT_X, -16)
	title:SetText(name)
	local button = MakeMenuButton(name, menuY)
	page:SetScript("OnShow", function() button.selected:Show() end)
	page:SetScript("OnHide", function() button.selected:Hide() end)
	page.menuButton = button
	pages[name] = page
	pageNames[#pageNames + 1] = name
	return page
end

-- The modules of each category, and the categories in menu order.
local function Categories()
	local byCategory = {}
	for _, module in ipairs(ns.modules) do
		local category = module.category or "Other"
		byCategory[category] = byCategory[category] or {}
		table.insert(byCategory[category], module)
	end
	local order, known = {}, {}
	for _, name in ipairs(CATEGORY_ORDER) do
		known[name] = true
		if byCategory[name] then order[#order + 1] = name end
	end
	local extra = {}
	for name in pairs(byCategory) do
		if not known[name] then extra[#extra + 1] = name end
	end
	table.sort(extra)
	for _, name in ipairs(extra) do order[#order + 1] = name end
	return order, byCategory
end

-- Groups in the order their first module loads, each under its heading in whichever column is shorter, with a
-- blank row between groups. Tweaks in a group go A to Z.
local function LayOutCategory(page, modules)
	local groups, byGroup = {}, {}
	for _, module in ipairs(modules) do
		local group = module.group or "General"
		if not byGroup[group] then
			byGroup[group] = {}
			groups[#groups + 1] = group
		end
		table.insert(byGroup[group], module)
	end
	local rows = { 0, 0 } -- rows used in each column
	for _, group in ipairs(groups) do
		local list = byGroup[group]
		table.sort(list, function(a, b) return a.name < b.name end)
		local column = rows[2] < rows[1] and 2 or 1
		local x = COLUMN_X[column]
		local row = rows[column] > 0 and rows[column] + 1 or 0
		MakeHeading(page, group, x, TOP_Y - row * ROW)
		for i, module in ipairs(list) do
			MakeCheckbox(page, module, x, TOP_Y - (row + i) * ROW)
		end
		rows[column] = row + 1 + #list
	end
end

local function BuildHome(page)
	MakeHeading(page, "Welcome to Kyr Plus.", CONTENT_X, TOP_Y)
	local intro = MakeText(page, "Small quality-of-life tweaks for WoW: Forever, each with its own switch. Pick a section on the left and hover over a tweak to see what it does.\n\nSwitches take effect when you reload the UI: the Reload button at the bottom lights up when there's something to apply.")
	intro:SetPoint("TOPLEFT", CONTENT_X, TOP_Y - 20)

	local heading = MakeHeading(page, "Commands", 0, 0)
	heading:ClearAllPoints()
	heading:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -16)
	local lines = {
		"|cffffd100/kyr|r opens or closes this window.",
		"|cffffd100/kyr list|r prints every tweak and whether it's running.",
	}
	local sorted = {}
	for i, module in ipairs(ns.modules) do sorted[i] = module end
	table.sort(sorted, function(a, b) return a.name < b.name end)
	for _, module in ipairs(sorted) do
		if module.commands then
			-- Gold for the command itself: everything up to the first space
			lines[#lines + 1] = module.commands:gsub("^(%S+)", "|cffffd100%1|r", 1)
		end
	end
	local commands = MakeText(page, table.concat(lines, "\n"))
	commands:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
end

---------------------------------------------------------------- the window

local function Parchment(width, height, point, shade, alpha, trimLeft)
	local t = panel:CreateTexture(nil, "BORDER")
	t:SetTexture(PARCHMENT)
	t:SetSize(width, height)
	t:SetPoint(point)
	t:SetVertexColor(shade, shade, shade, alpha)
	if trimLeft then t:SetTexCoord(0.09, 1, 0, 1) end
end

-- A faint edge one screen pixel wide, whatever the UI scale.
local function AddEdge()
	local edges = {}
	for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
		{ "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
		local t = panel:CreateTexture(nil, "ARTWORK")
		t:SetColorTexture(1, 1, 1, 0.12)
		t:SetPoint(side[1])
		t:SetPoint(side[2])
		t.horizontal = side[3]
		edges[#edges + 1] = t
	end
	local function Size()
		local px, scale = 1, panel:GetEffectiveScale()
		if PixelUtil and PixelUtil.GetPixelToUIUnitFactor and scale and scale > 0 then
			px = PixelUtil.GetPixelToUIUnitFactor() / scale
		end
		for _, t in ipairs(edges) do
			if t.horizontal then t:SetHeight(px) else t:SetWidth(px) end
		end
	end
	Size()
	panel:HookScript("OnShow", Size) -- (after SetScript("OnShow"), which would drop the hook)
end

local function Build()
	panel = CreateFrame("Frame", "KyrPlusPanel", UIParent)
	tinsert(UISpecialFrames, "KyrPlusPanel") -- Escape closes it
	panel:Hide()
	panel:SetSize(WIDTH, HEIGHT)
	panel:SetFrameStrata("FULLSCREEN_DIALOG")
	panel:SetToplevel(true)
	panel:SetClampedToScreen(true)
	panel:EnableMouse(true)
	panel:SetMovable(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		self:SetUserPlaced(false) -- the position is saved below, not in the layout cache
		local db = PanelDB()
		local point, _, relativePoint, x, y = self:GetPoint()
		db.point, db.relativePoint, db.x, db.y = point, relativePoint, x, y
	end)
	panel:SetScript("OnShow", function(self)
		local db = PanelDB()
		self:ClearAllPoints()
		self:SetPoint(db.point or "CENTER", UIParent, db.relativePoint or "CENTER", db.x or 0, db.y or 0)
		Refresh()
		Sound("IG_CHARACTER_INFO_OPEN")
	end)
	panel:SetScript("OnHide", function()
		HideTip()
		Sound("IG_CHARACTER_INFO_CLOSE")
	end)

	local background = panel:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0.05, 0.05, 0.05, 0.9)
	Parchment(WIDTH, FOOTER_HEIGHT, "BOTTOM", 0.5, 1)
	Parchment(WIDTH - MENU_WIDTH, HEIGHT - FOOTER_HEIGHT + 1, "TOPRIGHT", 0.7, 0.7, true)
	Parchment(MENU_WIDTH, HEIGHT - FOOTER_HEIGHT + 1, "TOPLEFT", 0.7, 0.7)
	AddEdge()

	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Kyr Plus")
	local version = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	version:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	version:SetText(C_AddOns.GetAddOnMetadata(ADDON, "Version") or "")

	local close = CreateFrame("Button", nil, panel)
	close:SetSize(30, 30)
	close:SetPoint("TOPRIGHT", 0, 0)
	close:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
	close:SetPushedTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
	close:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight")
	close:SetScript("OnClick", function() panel:Hide() end)

	reloadButton = MakeButton(panel, RELOADUI or "Reload UI",
		"Reloads the UI so the tweaks you switched turn on or off. You can switch several first and reload once.")
	reloadButton:SetPoint("BOTTOMRIGHT", -16, 10)
	reloadButton:SetScript("OnClick", ReloadUI)
	reloadText = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	reloadText:SetPoint("RIGHT", reloadButton, "LEFT", -10, 0)
	reloadText:SetText("Reload the UI to apply your changes.")

	-- Home first, then a gap, then a page per category (as Leatrix Plus spaces its menu)
	BuildHome(MakePage("Home", TOP_Y))
	local order, byCategory = Categories()
	for i, category in ipairs(order) do
		LayOutCategory(MakePage(category, TOP_Y - 20 - i * 20), byCategory[category])
	end
end

-- Opens or closes the window (show: true opens, false closes, nil toggles).
function ns.TogglePanel(show)
	if not panel then Build() end
	if show == nil then show = not panel:IsShown() end
	if show then
		panel:Show()
		ShowPage(PanelDB().page or "Home")
	else
		panel:Hide()
	end
end

-- For the offline test.
ns.panelInternals = { pages = pages, pageNames = pageNames, checkboxes = checkboxes,
	Reload = function() return reloadButton, reloadText end }
