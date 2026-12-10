-- Short Status Text: with the game's Status Text set to Numeric, the unit frames' health and power bars show only the
-- current value ("1,024") instead of current / max ("1,024 / 1,024"), party members' included.
--
-- The game writes a bar's text in UpdateTextStringWithValues(bar, textString, value, min, max): a method on each bar
-- in the newer unit frame code, a global TextStatusBar_UpdateTextStringWithValues in the older. Both are post-hooked
-- to write the current value over it. Smooth Animated Bars copies the game's texts onto its bars, so it follows.
local _, ns = ...

local issecret = issecretvalue or function() return false end

-- True when the bar's unit is dead, a ghost or offline: the frame says so in its own text ("Dead"), and a number
-- would be drawn over it. Asked of the unit, as the value may be secret and cannot be compared with 0.
local function Down(bar)
	local unit = type(bar) == "table" and bar.unit
	if type(unit) ~= "string" or issecret(unit) then return false end
	local ok, dead = pcall(UnitIsDeadOrGhost, unit)
	if ok and not issecret(dead) and dead then return true end
	local okC, connected = pcall(UnitIsConnected, unit)
	return okC and not issecret(connected) and connected == false
end

local function Shorten(bar, textString, value, _, valueMax)
	if type(textString) ~= "table" or not textString.SetText or value == nil then return end
	if GetCVar("statusTextDisplay") ~= "NUMERIC" then return end
	-- (hidden texts too: Hide Party Text shows a party member's on hover without the game writing them again)
	-- A max of 1 is the game's stand-in until a member's stats arrive ("1 / 1")
	local placeholder = type(valueMax) == "number" and not issecret(valueMax) and valueMax <= 1
	if placeholder or Down(bar) then
		textString:SetText("")
		return
	end
	if issecret(value) then
		-- Not readable: hand it to the text as it is
		pcall(textString.SetText, textString, value)
		return
	end
	-- Leave texts that are not "cur / max", such as "Dead"
	local ok, text = pcall(textString.GetText, textString)
	if ok and type(text) == "string" and not issecret(text) and not text:find("/", 1, true) then return end
	textString:SetText(BreakUpLargeNumbers and BreakUpLargeNumbers(value) or tostring(value))
end

local hooked = {}

local function HookBar(bar)
	if type(bar) ~= "table" or hooked[bar] or type(bar.UpdateTextStringWithValues) ~= "function" then return end
	hooked[bar] = true
	hooksecurefunc(bar, "UpdateTextStringWithValues", Shorten)
	if bar.UpdateTextString then pcall(bar.UpdateTextString, bar) end -- redraw now
end

local function HookFrame(frame)
	if type(frame) ~= "table" then return end
	HookBar(frame.healthbar or frame.HealthBar)
	HookBar(frame.manabar or frame.ManaBar)
end

ns.RegisterModule({
	key = "shortStatusText",
	name = "Short Status Text",
	category = "Interface",
	group = "Unit frames",
	description = "With Status Text set to Numeric (Options > Interface), health and power bars show only the current value (1,024) instead of current / max (1,024 / 1,024).",
	OnLogin = function()
		if type(TextStatusBar_UpdateTextStringWithValues) == "function" then
			hooksecurefunc("TextStatusBar_UpdateTextStringWithValues", Shorten)
		end
		for _, name in ipairs({ "PlayerFrame", "TargetFrame", "FocusFrame", "TargetFrameToT", "FocusFrameToT", "PetFrame" }) do
			HookFrame(_G[name])
		end
		HookBar(_G.PetFrameHealthBar)
		HookBar(_G.PetFrameManaBar)
		-- Party members (their numbers show only while hovered with Hide Party Text)
		for i = 1, 4 do
			local member = PartyFrame and PartyFrame["MemberFrame" .. i]
			if member then
				HookBar(member.HealthBarContainer and member.HealthBarContainer.HealthBar)
				HookBar(member.ManaBar)
			end
		end
	end,
})
