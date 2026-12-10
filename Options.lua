-- Options > AddOns > Kyr Plus: one checkbox per tweak, built with the game's own Settings controls.
local _, ns = ...

local category

local function Tooltip(module)
	local text = module.description
	if module.commands then
		text = text .. "\n\n" .. module.commands
	end
	if module.requires then
		local missing = ns.MissingRequirement(module) and ", which isn't loaded right now" or ""
		text = text .. ("\n\nOnly works with %s%s."):format(module.requires, missing)
	end
	return text .. "\n\nTakes effect after you reload the UI."
end

function ns.RegisterOptions()
	if category or not (Settings and Settings.RegisterVerticalLayoutCategory) then
		return
	end
	local layout
	category, layout = Settings.RegisterVerticalLayoutCategory("Kyr Plus")

	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Tweaks", "Each switch takes effect after you reload the UI."))

	local sorted = {}
	for i, module in ipairs(ns.modules) do
		sorted[i] = module
	end
	table.sort(sorted, function(a, b) return a.name < b.name end)

	for _, module in ipairs(sorted) do
		local setting = Settings.RegisterAddOnSetting(category, "KyrPlus_" .. module.key, module.key, ns.db.enabled,
			Settings.VarType.Boolean, module.name, true)
		setting:SetValueChangedCallback(function()
			if ns.IsPending(module) then
				ns.Print(("%s turns %s after you reload the UI."):format(module.name, ns.IsOn(module) and "on" or "off"))
			end
		end)
		Settings.CreateCheckbox(category, setting, function() return Tooltip(module) end)
	end

	if CreateSettingsButtonInitializer then
		layout:AddInitializer(CreateSettingsButtonInitializer("Apply changes", RELOADUI or "Reload UI", ReloadUI,
			"Reloads the UI so switched tweaks turn on or off.", false))
	end

	Settings.RegisterAddOnCategory(category)
end

-- Returns false if there's no options panel to open.
function ns.OpenOptions()
	if not category then
		return false
	end
	Settings.OpenToCategory(category:GetID())
	return true
end
