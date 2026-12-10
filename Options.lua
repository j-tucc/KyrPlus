-- Options > AddOns > Kyr Plus: a title page with a button that opens the Kyr Plus window (as Leatrix Plus does).
local _, ns = ...

local registered

function ns.RegisterOptions()
	if registered or not (Settings and Settings.RegisterCanvasLayoutCategory) then
		return
	end
	registered = true

	local canvas = CreateFrame("Frame")

	local title = canvas:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
	title:SetPoint("TOP", 0, -72)
	title:SetText("Kyr Plus")
	local font, _, flags = title:GetFont()
	if font then title:SetFont(font, 64, flags) end

	local about = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	about:SetPoint("TOP", title, "BOTTOM", 0, -20)
	about:SetText("Small quality-of-life tweaks for WoW: Forever, each with its own switch.")

	local open = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
	open:SetSize(180, 32)
	open:SetPoint("TOP", about, "BOTTOM", 0, -40)
	open:SetText("Open Kyr Plus")
	open:SetScript("OnClick", function() ns.TogglePanel(true) end)

	local slash = canvas:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	slash:SetPoint("TOP", open, "BOTTOM", 0, -12)
	slash:SetText("or type /kyr")

	local category = Settings.RegisterCanvasLayoutCategory(canvas, "Kyr Plus")
	Settings.RegisterAddOnCategory(category)
	ns.optionsOpenButton = open
end
