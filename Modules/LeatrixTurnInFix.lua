-- Leatrix Turn-in Fix
--
-- Leatrix Plus "Automate quests" won't press Continue (or Complete) when a required item is a crafting reagent or
-- account-bound. On classic content lots of turn-in items are reagents (cloth, meat, Goretusk Liver...), so turn-ins
-- stall on the Continue page.
--
-- This finishes those turn-ins, but only when Leatrix itself did not act on the same dialog, and only under Leatrix's
-- own other rules: quest automation and "turn-in completed quests" on, override key, no gold or currency required,
-- not one of its blocked NPCs, and at most one reward choice.
--
-- Leatrix keeps its live settings private and writes them to LeaPlusDB on logout, so a change to its quest options
-- reaches this module after /reload.
local _, ns = ...

local lastComplete, lastReward = -1, -1

-- NPCs Leatrix never automates
local blocked = {}
for id in ([[15192 119388 6566 45400 18166 55402 6294 109227 99183 114719 111243
	87391 88570 142063 141584 142994 142995 142993 142998 143004 143005 143007
	143008 142685 142700 142997 142970 142969 142973 142977 142981 142157 142158
	142975 142983 142992 142159 193110]]):gmatch("%d+") do
	blocked[id] = true
end

local function opt(key)
	return LeaPlusDB and LeaPlusDB[key]
end

local function overrideDown()
	local k = opt("AutoQuestKeyMenu") or 1
	if k == 1 then return IsShiftKeyDown() end
	if k == 2 then return IsAltKeyDown() end
	if k == 3 then return IsControlKeyDown() end
	if k == 4 then return IsMetaKeyDown and IsMetaKeyDown() end
	return false
end

local function npcBlocked()
	local guid = UnitGUID("npc")
	if canaccessvalue and not canaccessvalue(guid) then return false end
	if not guid then return false end
	local id = select(6, strsplit("-", guid))
	return id and blocked[id] or false
end

local function needsCurrency()
	for i = 1, 6 do
		local item = _G["QuestProgressItem" .. i]
		if item and item:IsShown() and item.type == "required" and item.objectType == "currency" then
			return true
		end
	end
	return false
end

local function allowed()
	if opt("AutomateQuests") ~= "On" or opt("AutoQuestCompleted") ~= "On" then return false end
	-- Same as Leatrix: with "require override key" the key must be held, without it holding the key cancels
	-- automation.
	if (opt("AutoQuestShift") == "On") ~= (overrideDown() and true or false) then return false end
	if npcBlocked() then return false end
	if needsCurrency() then return false end
	local gold = GetQuestMoneyToGet()
	if gold and gold > 0 then return false end
	return true
end

local function OnEvent(_, event)
	if not allowed() then return end
	-- GetTime() is fixed for the whole frame, so a CompleteQuest/GetQuestReward call by Leatrix (or anyone) for this
	-- dialog stamps it with at least this time, whichever event handler ran first. Check one frame later.
	local at, quest = GetTime(), GetQuestID()
	if event == "QUEST_PROGRESS" then
		C_Timer.After(0, function()
			if lastComplete >= at then return end
			if not QuestFrameProgressPanel:IsShown() or GetQuestID() ~= quest then return end
			if IsQuestCompletable() then CompleteQuest() end
		end)
	else
		C_Timer.After(0, function()
			if lastReward >= at then return end
			if not QuestFrameRewardPanel:IsShown() or GetQuestID() ~= quest then return end
			local choices = GetNumQuestChoices()
			if choices <= 1 then GetQuestReward(choices) end
		end)
	end
end

ns.RegisterModule({
	key = "leatrixTurnInFix",
	name = "Leatrix Turn-in Fix",
	description = "Finishes quest turn-ins that Leatrix Plus's quest automation leaves waiting on Continue, which happens when a required item is a crafting reagent or account-bound. It follows Leatrix's own quest settings.",
	category = "Automation",
	group = "Quests",
	requires = "Leatrix_Plus",
	requiresTitle = "Leatrix Plus",
	OnLogin = function()
		hooksecurefunc("CompleteQuest", function() lastComplete = GetTime() end)
		hooksecurefunc("GetQuestReward", function() lastReward = GetTime() end)
		local f = CreateFrame("Frame")
		f:RegisterEvent("QUEST_PROGRESS")
		f:RegisterEvent("QUEST_COMPLETE")
		f:SetScript("OnEvent", OnEvent)
	end,
})
