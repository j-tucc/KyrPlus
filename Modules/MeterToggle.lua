-- Meter Toggle: /dps shows or hides the client's built-in damage meter.
--
-- How the game does it: Blizzard_DamageMeter (loaded at startup, not load-on-demand) shows itself only while the
-- "damageMeterEnabled" CVar is on. Options > Advanced > Enable Damage Meter and the Edit Mode checkbox both set that
-- CVar, and the meter reacts to CVAR_UPDATE. /dps sets the same CVar, so the game's own options stay in step and
-- nothing extra is saved. Edit Mode's per-layout Visibility setting (Always / In Combat / In Group / Hidden) still
-- applies on top; /dps never edits the layout, since addon writes to Edit Mode taint it.
--
-- Combat: in combat the meter's data is secret, and Blizzard's meter code compares it (e.g. durationSeconds ~= 0).
-- If addon code makes the meter refresh in combat, that code runs tainted and errors. So a change asked for in
-- combat waits for PLAYER_REGEN_ENABLED.
local _, ns = ...

local CVAR = "damageMeterEnabled"
local METER_ADDON = "Blizzard_DamageMeter"

local frame
local pending -- state (true/false) to apply when combat ends, or nil
local warnedTaint = false

local function OnOff(enabled)
	return enabled and "|cff40ff40on|r" or "|cffff4040off|r"
end

local function HasMeter()
	return C_CVar.GetCVar(CVAR) ~= nil
end

local function IsEnabled()
	return C_CVar.GetCVarBool(CVAR) == true
end

local function GetVisibility()
	return DamageMeter and DamageMeter.visibility
end

local function VisibilityText(visibility)
	local V = Enum.DamageMeterVisibility
	if not V or visibility == nil then
		return "unknown"
	elseif visibility == V.Always then
		return HUD_EDIT_MODE_SETTING_DAMAGE_METER_VISIBILITY_ALWAYS or "Always"
	elseif visibility == V.InCombat then
		return HUD_EDIT_MODE_SETTING_DAMAGE_METER_VISIBILITY_IN_COMBAT or "In Combat"
	elseif visibility == V.InGroup then
		return HUD_EDIT_MODE_SETTING_DAMAGE_METER_VISIBILITY_IN_GROUP or "In Group"
	elseif visibility == V.Hidden then
		return HUD_EDIT_MODE_SETTING_DAMAGE_METER_VISIBILITY_HIDDEN or "Hidden"
	end
	return tostring(visibility)
end

-- Why a meter that is switched on might still be off screen. "" if nothing to say.
local function OnScreenNote()
	local available, reason = C_DamageMeter.IsDamageMeterAvailable()
	if not available then
		return " Not available right now" .. ((reason and reason ~= "") and (": " .. reason) or ".")
	end
	local V = Enum.DamageMeterVisibility
	local visibility = GetVisibility()
	if not V or visibility == nil or visibility == V.Always then
		return ""
	elseif visibility == V.InGroup and IsInGroup() then
		return ""
	end
	return (" Edit Mode visibility is \"%s\", so it isn't always on screen."):format(VisibilityText(visibility))
end

-- Blizzard caches this CVar in CVarCallbackRegistry and the meter reads that cache. If our change ever left the
-- cached value tainted, the meter would run tainted in combat and break, so say so once rather than fail silently.
local function CheckTaint()
	local registry = CVarCallbackRegistry
	if warnedTaint or not issecurevariable or not (registry and registry.cvarValueCache) then
		return
	end
	local secure, taintedBy = issecurevariable(registry.cvarValueCache, CVAR)
	if not secure then
		warnedTaint = true
		ns.Print(("Warning: the damage meter setting is now tainted (by %s). If the meter shows errors in combat, /reload and use Options > Advanced instead."):format(tostring(taintedBy)))
	end
end

local function Apply(enable)
	pending = nil
	frame:UnregisterEvent("PLAYER_REGEN_ENABLED")

	-- Only a fallback: Forever loads Blizzard_DamageMeter at startup.
	if enable and not C_AddOns.IsAddOnLoaded(METER_ADDON) then
		local loaded, reason = C_AddOns.LoadAddOn(METER_ADDON)
		if not loaded then
			ns.Print("Couldn't load the damage meter (" .. tostring(reason) .. ").")
			return
		end
	end

	if IsEnabled() ~= enable then
		if not C_CVar.SetCVar(CVAR, enable and "1" or "0") then
			ns.Print("The game refused to change the damage meter setting.")
			return
		end
	end

	ns.Print("Damage meter " .. OnOff(enable) .. "." .. (enable and OnScreenNote() or ""))
	C_Timer.After(0, CheckTaint)
end

local function Request(enable)
	if not HasMeter() then
		ns.Print("This client has no built-in damage meter.")
		return
	end

	if InCombatLockdown() then
		if enable == IsEnabled() then
			pending = nil
			frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
			ns.Print("Damage meter stays " .. OnOff(enable) .. ".")
		else
			pending = enable
			frame:RegisterEvent("PLAYER_REGEN_ENABLED")
			ns.Print("In combat: the damage meter will turn " .. OnOff(enable) .. " when combat ends.")
		end
		return
	end

	Apply(enable)
end

local function Status()
	if not HasMeter() then
		ns.Print("This client has no built-in damage meter.")
		return
	end
	local shown = DamageMeter and DamageMeter:IsShown()
	ns.Print(("Damage meter %s, on screen: %s, Edit Mode visibility: %s.%s"):format(
		OnOff(IsEnabled()), shown and "yes" or "no", VisibilityText(GetVisibility()),
		IsEnabled() and OnScreenNote() or ""))
	if pending ~= nil then
		ns.Print("Turning " .. OnOff(pending) .. " when combat ends.")
	end
	local registry = CVarCallbackRegistry
	if issecurevariable and registry and registry.cvarValueCache then
		local secure, taintedBy = issecurevariable(registry.cvarValueCache, CVAR)
		ns.Print("Setting taint: " .. (secure and "clean" or ("tainted by " .. tostring(taintedBy))))
	end
end

ns.RegisterModule({
	key = "meterToggle",
	name = "Meter Toggle",
	description = "Adds /dps to show or hide the built-in damage meter. It changes the same setting as Options > Advanced > Enable Damage Meter, and waits until combat ends if you use it in combat.",
	category = "Interface",
	group = "Damage meter",
	commands = "/dps shows or hides the damage meter. Also /dps on, /dps off and /dps status.",
	OnLogin = function()
		frame = CreateFrame("Frame")
		frame:SetScript("OnEvent", function(_, event)
			if event == "PLAYER_REGEN_ENABLED" and pending ~= nil then
				Apply(pending)
			end
		end)

		SLASH_KYRPLUS_METERTOGGLE1 = "/dps"
		SlashCmdList.KYRPLUS_METERTOGGLE = function(msg)
			msg = strtrim(msg or ""):lower()
			if msg == "" or msg == "toggle" then
				local current = pending
				if current == nil then
					current = IsEnabled()
				end
				Request(not current)
			elseif msg == "on" or msg == "show" then
				Request(true)
			elseif msg == "off" or msg == "hide" then
				Request(false)
			elseif msg == "status" then
				Status()
			else
				ns.Print("/dps toggles the damage meter. Also: /dps on, /dps off, /dps status.")
			end
		end
	end,
})
