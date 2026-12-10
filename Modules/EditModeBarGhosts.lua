-- Edit Mode Bar Ghosts: a "Hide action bar overlays" box under the Edit Mode window. While it is ticked, the action
-- bars' Edit Mode overlays (the highlighted boxes you drag) are invisible and let the mouse through, and every other
-- frame's overlay is lifted above the action bars, so a frame under a bar can be clicked and dragged on its own.
--
-- Edit Mode keeps its movable frames in EditModeManagerFrame.registeredSystemFrames. Each has .system (the kind,
-- Enum.EditModeSystem.ActionBar for action bars) and .Selection, the overlay. Edit Mode shows an overlay again each
-- time it highlights or selects it, so those calls are hooked to keep the setting.
local _, ns = ...

local RAISED_STRATA = "DIALOG" -- above the action bars and their buttons

local BAR_NAMES = { -- in case a bar is not marked as an action bar system
	MainMenuBar = true, MainActionBar = true, MultiBarBottomLeft = true, MultiBarBottomRight = true,
	MultiBarRight = true, MultiBarLeft = true, MultiBar5 = true, MultiBar6 = true, MultiBar7 = true,
	StanceBar = true, PetActionBar = true, PossessActionBar = true,
}

local db -- this module's saved table: hideBars
local hooked, strataOf = {}, {}
local box

local function IsBar(frame)
	local kind = Enum and Enum.EditModeSystem and Enum.EditModeSystem.ActionBar
	if kind ~= nil and frame.system == kind then return true end
	local name = frame.GetName and frame:GetName()
	return name ~= nil and BAR_NAMES[name] == true
end

local function Active()
	return db and db.hideBars and EditModeManagerFrame and EditModeManagerFrame:IsShown()
end

-- Put one frame's overlay into the state the box asks for
local function Apply(selection)
	local frame = selection and selection.qfgFrame
	if not frame or InCombatLockdown() then return end
	local on = Active()
	if IsBar(frame) then
		selection:SetAlpha(on and 0 or 1)
		selection:EnableMouse(not on)
	else
		if strataOf[selection] == nil then strataOf[selection] = selection:GetFrameStrata() end
		selection:SetFrameStrata(on and RAISED_STRATA or strataOf[selection])
	end
end

local function Systems()
	return EditModeManagerFrame and EditModeManagerFrame.registeredSystemFrames or {}
end

local function ApplyAll()
	for _, frame in ipairs(Systems()) do
		local selection = frame.Selection
		if selection then
			selection.qfgFrame = frame
			if not hooked[selection] then
				hooked[selection] = true
				hooksecurefunc(selection, "Show", Apply)
				if selection.ShowHighlighted then hooksecurefunc(selection, "ShowHighlighted", Apply) end
				if selection.ShowSelected then hooksecurefunc(selection, "ShowSelected", Apply) end
			end
			Apply(selection)
		end
	end
end

local function SetHidden(on)
	db.hideBars = on and true or false
	if box then box:SetChecked(db.hideBars) end
	-- A bar that is selected stays selected underneath: let go of it so its settings window closes too
	if on and EditModeManagerFrame and EditModeManagerFrame.ClearSelectedSystem then
		pcall(EditModeManagerFrame.ClearSelectedSystem, EditModeManagerFrame)
	end
	ApplyAll()
end

local function CreateBox()
	local holder = CreateFrame("Frame", nil, EditModeManagerFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
	holder:SetSize(230, 30)
	holder:SetPoint("TOPLEFT", EditModeManagerFrame, "BOTTOMLEFT", 0, -2)
	if holder.SetBackdrop then
		holder:SetBackdrop({ bgFile = "Interface/Tooltips/UI-Tooltip-Background",
			edgeFile = "Interface/Tooltips/UI-Tooltip-Border", edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		holder:SetBackdropColor(0, 0, 0, 0.85)
	end

	box = CreateFrame("CheckButton", nil, holder, "UICheckButtonTemplate")
	box:SetSize(24, 24)
	box:SetPoint("LEFT", 6, 0)
	box:SetChecked(db.hideBars)
	box:SetScript("OnClick", function(self) SetHidden(self:GetChecked()) end)

	local label = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetPoint("LEFT", box, "RIGHT", 2, 0)
	label:SetText("Hide action bar overlays")
	holder:SetWidth(label:GetStringWidth() + 46)

	box:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Hide action bar overlays")
		GameTooltip:AddLine("Lets you click and drag the frames underneath your action bars without moving the bars. Untick to move the bars again. /ebg toggles it.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
end

ns.RegisterModule({
	key = "editModeBarGhosts",
	name = "Edit Mode Bar Ghosts",
	description = "Adds a \"Hide action bar overlays\" box under the Edit Mode window, so you can select and move the frames under your action bars without moving the bars.",
	category = "Interface",
	group = "Edit Mode",
	commands = "/ebg ticks or unticks the box, even with Edit Mode closed.",
	OnLogin = function(moduleDB)
		db = moduleDB
		if not EditModeManagerFrame then
			ns.Print("Edit Mode Bar Ghosts: Edit Mode was not found.")
			return
		end
		CreateBox()
		-- Systems are all registered by the time Edit Mode opens; closing it puts every overlay back
		EditModeManagerFrame:HookScript("OnShow", ApplyAll)
		EditModeManagerFrame:HookScript("OnHide", ApplyAll)

		SLASH_KYRPLUS_EDITMODEBARGHOSTS1 = "/ebg"
		SlashCmdList.KYRPLUS_EDITMODEBARGHOSTS = function()
			SetHidden(not db.hideBars)
			ns.Print("action bar overlays " .. (db.hideBars and "hidden" or "shown") ..
				(EditModeManagerFrame:IsShown() and "" or " (takes effect in Edit Mode)"))
		end
	end,
})
