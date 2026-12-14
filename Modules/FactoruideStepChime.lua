-- Factoruide Step Chime: plays a chime when you finish the Factoruide guide step you're on while playing: a quest
-- objective done, or a grind reaching its level. That's the moment to look at Factoruide's tracker again and pick
-- what's next. Accepts and turn-ins don't chime: you're at the quest window then, looking already.
--
-- Factoruide_Guide's Guide:Advance (Guide.lua) runs after quest log, XP, bag and other updates. It works out, for each
-- step of the current group, whether the step is done, and the first time one turns done while playing (not passed,
-- not marked by hand, not a background objective) it calls FG.Collector:RecordStep(index, step). It reads that field
-- on each call (FG:Try("step", FG.Collector.RecordStep, FG.Collector, i, step)), so a hooksecurefunc on the Collector,
-- which Factoruide_Profile always creates, runs after every one. When Factoruide's windows are hidden (its uiShown
-- setting, which the Forever Theme's "hide until a guide is loaded" also uses), there's no tracker to look at, so no
-- chime.
local _, ns = ...

local CHIME_KINDS = { objective = true, grind = true } -- Factoruide step kinds (step.k) that chime
local QUIET_FOR = 1 -- seconds: steps finished together (one kill doing two objectives) chime once

local function Kit(name, id) return (SOUNDKIT and SOUNDKIT[name]) or id end

-- The sounds to choose from, by ear (/fgchime): all are in the Forever client's SOUNDKIT
local SOUNDS = {
	{ name = "Stage done", kit = Kit("UI_SCENARIO_STAGE_END", 31757) },
	{ name = "Quest done", kit = Kit("UI_WORLDQUEST_COMPLETE", 73277) },
	{ name = "Classic quest complete", kit = Kit("IG_QUEST_LIST_COMPLETE", 878) },
	{ name = "Bell", kit = Kit("ALARM_CLOCK_WARNING_3", 12889) },
}
local FALLBACK = SOUNDS[3].kit -- a vanilla sound, if a newer one has no file on this client

local db
local lastChime = -math.huge

local function Sound()
	return SOUNDS[db.sound] or SOUNDS[1]
end

local function Play()
	-- On the Master channel, so it's heard with sound effects turned down
	if not PlaySound(Sound().kit, "Master") then
		PlaySound(FALLBACK, "Master")
	end
end

local function OnStepDone(_, _, step)
	if type(step) ~= "table" or not CHIME_KINDS[step.k] then return end
	if Factoruide:Get("uiShown") == false then return end
	local now = GetTime()
	if now - lastChime < QUIET_FOR then return end
	lastChime = now
	Play()
end

local function SlashCommand(msg)
	local pick = tonumber(strtrim(msg or ""))
	if pick and SOUNDS[pick] then
		db.sound = pick
	elseif pick then
		ns.Print("Factoruide chime: pick a sound from 1 to " .. #SOUNDS .. ".")
		return
	end
	Play()
	ns.Print("Factoruide chime: " .. Sound().name .. ". /fgchime 1-" .. #SOUNDS .. " picks another:")
	for i, sound in ipairs(SOUNDS) do
		print(("  %d. %s%s"):format(i, sound.name, sound == Sound() and " |cff40ff40(chosen)|r" or ""))
	end
end

ns.RegisterModule({
	key = "factoruideStepChime",
	name = "Factoruide Step Chime",
	description = "Plays a chime when you finish the Factoruide guide step you're on (a quest objective, or a grind to a level), so you know to look at its tracker and pick what's next. Accepts and turn-ins don't chime, and nothing plays while Factoruide's windows are hidden.",
	commands = "/fgchime plays the chime and lists the sounds. /fgchime 1-4 picks one.",
	category = "Quests & Maps",
	group = "Factoruide",
	requires = "Factoruide_Guide",
	requiresTitle = "Factoruide",
	OnLogin = function(moduleDB)
		db = moduleDB
		hooksecurefunc(Factoruide.Collector, "RecordStep", OnStepDone)
		SLASH_KYRPLUS_FACTORUIDESTEPCHIME1 = "/fgchime"
		SlashCmdList.KYRPLUS_FACTORUIDESTEPCHIME = SlashCommand
	end,
})
