-- Hide Party Text: hides the health and power numbers ("1,054 / 1,224") on the four party member frames, showing
-- them only while the mouse is over that member, and leaves the game's Status Text setting on for every other frame.
--
-- The game pools four party member buttons as PartyFrame.MemberFrame1..4, each with a health bar
-- (HealthBarContainer.HealthBar) and a power bar (ManaBar). Their texts are shown again whenever the game updates
-- them, so each text's Show is hooked to hide it straight away unless its member is hovered. Which texts the game
-- wants shown is remembered (Status Text decides: the centre text for Numeric, the side ones for Both), and hovering
-- any part of a member shows all of its wanted texts, both bars'. Smooth Animated Bars copies these texts and whether
-- they are shown onto its own bars, so its copies follow.
local _, ns = ...

local memberOf = {} -- text -> its member button
local textsOf = {}  -- member button -> { text, ... }
local barsOf = {}   -- member button -> { bar, ... }
local hovered = {}  -- member button -> true while the mouse is over it
local wanted = {}   -- text -> true while the game wants it shown
local hiding = false -- true while this module hides a text, so its Hide hook knows the game did not

local function HideNow(text)
	hiding = true
	text:Hide()
	hiding = false
end

local function OnGameShow(text)
	wanted[text] = true
	if not hovered[memberOf[text]] then HideNow(text) end
end

local function OnGameHide(text)
	if not hiding then wanted[text] = nil end
end

local function KeepHidden(text, member)
	if type(text) ~= "table" or not text.Hide or memberOf[text] then return end
	memberOf[text] = member
	table.insert(textsOf[member], text)
	hooksecurefunc(text, "Show", OnGameShow)
	hooksecurefunc(text, "Hide", OnGameHide)
	hooksecurefunc(text, "SetShown", function(self, shown)
		if shown then OnGameShow(self) else OnGameHide(self) end
	end)
	if text:IsShown() then OnGameShow(text) end
end

-- The texts of a bar: on the bar itself (TextStatusBar), or beside it on its parent or by its name
local function HideBarTexts(bar, member)
	if type(bar) ~= "table" then return end
	table.insert(barsOf[member], bar)
	local parent = bar.GetParent and bar:GetParent()
	local name = bar.GetName and bar:GetName()
	KeepHidden(bar.TextString, member); KeepHidden(bar.LeftText, member); KeepHidden(bar.RightText, member)
	KeepHidden(bar.ManaBarText, member); KeepHidden(bar.CenterText, member)
	if parent then
		KeepHidden(parent.HealthBarText, member); KeepHidden(parent.LeftText, member); KeepHidden(parent.RightText, member)
	end
	if name then
		KeepHidden(_G[name .. "Text"], member); KeepHidden(_G[name .. "TextLeft"], member)
		KeepHidden(_G[name .. "TextRight"], member)
	end
end

-- Let the game draw a hovered member's texts as Status Text has them, and hide them again on leaving
local function Redraw(member)
	for _, bar in ipairs(barsOf[member]) do
		if type(bar.UpdateTextString) == "function" then
			pcall(bar.UpdateTextString, bar)
		elseif type(TextStatusBar_UpdateTextString) == "function" then
			pcall(TextStatusBar_UpdateTextString, bar)
		end
	end
end

local ownerOf = {} -- the member button or one of its bars -> the member button

local function OnEnter(frame)
	local member = ownerOf[frame]
	if hovered[member] then return end
	hovered[member] = true
	Redraw(member)
	for _, text in ipairs(textsOf[member]) do
		if wanted[text] then text:Show() end
	end
end

-- Moving from the member onto one of its bars (or back) leaves one frame for another: still hovered
local function OnLeave(frame)
	local member = ownerOf[frame]
	if member:IsMouseOver() then return end
	hovered[member] = nil
	for _, text in ipairs(textsOf[member]) do HideNow(text) end
end

local function SetUpMember(member, i)
	if textsOf[member] then return end
	textsOf[member], barsOf[member] = {}, {}
	HideBarTexts(member.HealthBarContainer and member.HealthBarContainer.HealthBar or member.HealthBar
		or _G["PartyMemberFrame" .. i .. "HealthBar"], member)
	HideBarTexts(member.ManaBar or _G["PartyMemberFrame" .. i .. "ManaBar"], member)
	for _, frame in ipairs({ member, unpack(barsOf[member]) }) do
		-- A bar only takes the mouse if it has its own hover scripts: hooking one without them could make it start to
		if frame == member or frame:GetScript("OnEnter") then
			ownerOf[frame] = member
			frame:HookScript("OnEnter", OnEnter)
			frame:HookScript("OnLeave", OnLeave)
		end
	end
end

local function SetUpAll()
	for i = 1, 4 do
		local member = PartyFrame and PartyFrame["MemberFrame" .. i] or _G["PartyMemberFrame" .. i] -- the latter: older clients
		if member then SetUpMember(member, i) end
	end
end

ns.RegisterModule({
	key = "hidePartyText",
	name = "Hide Party Text",
	category = "Interface",
	group = "Unit frames",
	description = "Hides the health and power numbers on the party frames, and shows a party member's numbers only while you hover them.",
	OnLogin = function()
		local f = CreateFrame("Frame")
		f:RegisterEvent("GROUP_ROSTER_UPDATE") -- the pooled buttons can be handed out anew
		f:SetScript("OnEvent", SetUpAll)
		SetUpAll()
	end,
})
