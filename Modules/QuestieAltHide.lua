-- Hide Questie Markers on Alt: while Alt is held, Questie's kill (sword) and loot (bag) markers on the minimap are
-- hidden, so the tracking blips under them (Track Beasts, Track Humanoids and the like) can be seen.
--
-- Why the markers can't simply sit under the blips: the client draws tracking blips as part of the Minimap widget,
-- together with its terrain, so a frame is either above the whole minimap or hidden under its terrain. The client
-- also gives add-ons no way to read where the blips are, so the markers can't step aside only where a blip is.
--
-- Questie's minimap markers are its own Buttons (QuestieFrameN). Its private copy of HereBeDragons-Pins, the
-- QuestieLoader module "HBDPins", parents them to the Minimap. HBDPins.minimapPins holds every one it has placed, and
-- activeMinimapPins the ones in minimap range. Each marker has miniMapIcon = true and data.Icon, one of
-- Questie.ICON_TYPE_*. Questie and HBD show and hide markers as you move, and Questie sets each marker's frame alpha
-- (1, or 0.5 for a party member's objective) whenever it draws one. So the module hides a marker with frame alpha 0,
-- hides it again if Questie redraws it, and gives back the alpha it had. While hidden, a marker also ignores the mouse,
-- so hovering the minimap there shows the blip's tooltip rather than Questie's. Only Questie's frames are touched,
-- never the Minimap or any Blizzard frame, so nothing here can taint.
local _, ns = ...

local POLL = 0.1 -- seconds between looks while Alt is held: catches markers Questie draws or redraws meanwhile

local HBDPins -- Questie's HereBeDragons-Pins
local hiddenTypes = {} -- [Questie.ICON_TYPE_*] = true for the markers to hide
local hidden = {} -- frame -> { alpha = its alpha before, mouse = whether it took the mouse before }
local holding = false
local watcher -- shown only while Alt is held, so its poll costs nothing otherwise

local function IsTarget(frame)
	local data = frame.miniMapIcon and frame.data
	return type(data) == "table" and hiddenTypes[data.Icon] == true
end

local function HideMarkers(pins)
	for frame in pairs(pins or {}) do
		if type(frame) == "table" and IsTarget(frame) then
			local alpha = frame:GetAlpha()
			if alpha > 0 then -- not hidden yet, or Questie redrew it and set its alpha again
				local saved = hidden[frame]
				if saved then
					saved.alpha = alpha
				else
					hidden[frame] = { alpha = alpha, mouse = frame:IsMouseEnabled() }
				end
				frame:SetAlpha(0)
				frame:EnableMouse(false)
			end
		end
	end
end

local function RestoreMarkers()
	for frame, saved in pairs(hidden) do
		-- A marker Questie reused for something else meanwhile already has the alpha it should have
		if frame:GetAlpha() == 0 then
			frame:SetAlpha(saved.alpha)
		end
		if saved.mouse then
			frame:EnableMouse(true)
		end
	end
	wipe(hidden)
end

local function Update()
	if IsAltKeyDown() then
		if holding then
			HideMarkers(HBDPins.activeMinimapPins or HBDPins.minimapPins)
		else
			holding = true
			HideMarkers(HBDPins.minimapPins) -- every marker, so none flashes up as it comes into range
			watcher:Show()
		end
	elseif holding then
		holding = false
		watcher:Hide()
		RestoreMarkers()
	end
end

ns.RegisterModule({
	key = "questieAltHide",
	name = "Hide Questie Markers on Alt",
	description = "While you hold Alt, Questie's kill (sword) and loot (bag) markers on the minimap disappear, so the hunter tracking blips under them, such as Track Beasts, show. They come back when you let go. Quest givers, turn-ins and the world map are unchanged.",
	category = "Quests & Maps",
	group = "Minimap",
	requires = "Questie",
	requiresTitle = "Questie",
	OnLogin = function()
		HBDPins = QuestieLoader:ImportModule("HBDPins")
		local Q = Questie or {}
		hiddenTypes[Q.ICON_TYPE_SLAY or 1] = true
		hiddenTypes[Q.ICON_TYPE_LOOT or 2] = true

		-- Alt is watched two ways: the modifier event for a quick response, and a poll while it's held, which also
		-- notices a release the game never reported (Alt-Tab out of the game).
		-- A hidden frame still gets events; its OnUpdate runs only while it's shown.
		watcher = CreateFrame("Frame")
		watcher:Hide()
		local sinceLook = 0
		watcher:RegisterEvent("MODIFIER_STATE_CHANGED")
		watcher:SetScript("OnEvent", Update)
		watcher:SetScript("OnUpdate", function(_, elapsed)
			sinceLook = sinceLook + elapsed
			if sinceLook >= POLL then
				sinceLook = 0
				Update()
			end
		end)
	end,
})
