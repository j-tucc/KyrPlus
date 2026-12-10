-- Kyr Plus: small quality-of-life tweaks for WoW: Forever in one addon, each with its own switch in
-- the Kyr Plus window (/kyr, Panel.lua). Like Leatrix Plus, a switch takes effect after a reload:
-- most tweaks hook Blizzard functions, and a hook can't be taken back.
--
-- Each tweak is a file in Modules\ that calls ns.RegisterModule with:
--   key          saved-variable key; never rename it
--   name         the switch's label
--   description  the switch's tooltip
--   category     the window's section it's in (its menu entry), such as "Interface"
--   group        the heading it's under in that section
--   commands     optional, its slash commands, one sentence starting with the command
--   requires     optional addon folder name: the module only runs if that addon is loaded
--   requiresTitle  optional, that addon's name as players know it
--   perCharacter optional, true if the module also keeps data for each character
--   OnLoad(db, charDB)   optional, runs at ADDON_LOADED, before other addons' PLAYER_LOGIN code.
--                Not allowed with requires, since the required addon may load after Kyr Plus.
--   OnLogin(db, charDB)  optional, runs at PLAYER_LOGIN
-- db is the module's own saved table, KyrPlusDB.data[key], shared by every character. charDB is
-- this character's KyrPlusCharDB[key], passed only to modules with perCharacter. A module that
-- errors while starting is reported to the error handler (BugSack) and doesn't stop the others.

local ADDON, ns = ...

ns.modules = {} -- in TOC order
ns.active = {} -- key -> true for the modules running this session
local byKey = {}

function ns.Print(msg)
	print("|cff66ccffKyr Plus|r: " .. msg)
end

function ns.RegisterModule(module)
	assert(type(module.key) == "string" and not byKey[module.key], "Kyr Plus: missing or duplicate module key")
	assert(not (module.requires and module.OnLoad), "Kyr Plus: a module with requires starts at login only")
	ns.modules[#ns.modules + 1] = module
	byKey[module.key] = module
end

-- The saved switch: whether the module runs from the next reload on.
function ns.IsOn(module)
	return ns.db.enabled[module.key] ~= false
end

-- The addon a module needs but which isn't loaded, or nil.
function ns.MissingRequirement(module)
	if module.requires and not C_AddOns.IsAddOnLoaded(module.requires) then
		return module.requires
	end
end

-- True when the switch no longer matches what's running, so a reload would change something.
function ns.IsPending(module)
	local wantsToRun = ns.IsOn(module) and not ns.MissingRequirement(module)
	return wantsToRun ~= (ns.active[module.key] == true)
end

local function Start(module, method)
	local fn = module[method]
	if not fn then
		return
	end
	local data = ns.db.data
	data[module.key] = data[module.key] or {}
	local db, charDB = data[module.key], nil
	if module.perCharacter then
		ns.charDB[module.key] = ns.charDB[module.key] or {}
		charDB = ns.charDB[module.key]
	end
	xpcall(function() fn(db, charDB) end, geterrorhandler())
end

local function OnAddonLoaded()
	KyrPlusDB = KyrPlusDB or {}
	local db = KyrPlusDB
	db.enabled = db.enabled or {}
	db.data = db.data or {}
	ns.db = db
	KyrPlusCharDB = KyrPlusCharDB or {}
	ns.charDB = KyrPlusCharDB

	for _, module in ipairs(ns.modules) do
		if db.enabled[module.key] == nil then
			db.enabled[module.key] = true -- every tweak starts switched on
		end
	end

	for _, module in ipairs(ns.modules) do
		if ns.IsOn(module) and not module.requires then
			ns.active[module.key] = true
			Start(module, "OnLoad")
		end
	end
end

local function OnLogin()
	for _, module in ipairs(ns.modules) do
		if ns.IsOn(module) and module.requires and not ns.MissingRequirement(module) then
			ns.active[module.key] = true
		end
		if ns.active[module.key] then
			Start(module, "OnLogin")
		end
	end
	ns.RegisterOptions()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, name)
	if event == "ADDON_LOADED" then
		if name == ADDON then
			self:UnregisterEvent("ADDON_LOADED")
			OnAddonLoaded()
		end
	else
		self:UnregisterEvent("PLAYER_LOGIN")
		OnLogin()
	end
end)

local function PrintList()
	ns.Print("tweaks (/kyr opens the window to switch them):")
	for _, module in ipairs(ns.modules) do
		local state
		if ns.active[module.key] then
			state = "|cff40ff40on|r"
		elseif ns.IsOn(module) and ns.MissingRequirement(module) then
			state = "|cffffd100on, but " .. module.requires .. " isn't loaded|r"
		else
			state = "|cffff4040off|r"
		end
		local pending = ns.IsPending(module) and " (changes after /reload)" or ""
		print(("  %s: %s%s"):format(module.name, state, pending))
	end
end

SLASH_KYRPLUS1 = "/kyr"
SLASH_KYRPLUS2 = "/kyrplus"
SlashCmdList.KYRPLUS = function(msg)
	msg = strtrim(msg or ""):lower()
	if msg == "list" or msg == "status" then
		PrintList()
	elseif msg == "" then
		ns.TogglePanel()
	else
		ns.Print("/kyr opens the window. /kyr list shows every tweak and whether it's running.")
	end
end
