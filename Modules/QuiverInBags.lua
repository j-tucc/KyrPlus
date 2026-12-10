-- Quiver In Bags: gives quivers and ammo pouches their own section at the bottom of the combined backpack window,
-- the way Reagent In Bags does for the reagent bag.
--
-- The difference: the reagent bag isn't in the combined window, so Reagent In Bags builds buttons of its own. A
-- quiver already is: Blizzard lays its slots out in the same grid as every other bag. So this module keeps
-- Blizzard's own item buttons and only moves them. Right after Blizzard lays the grid out, the quiver's buttons get
-- a grid of their own on top of the money bar and the rest of the bag is laid out again above it. Search, clicking,
-- cooldowns and the bag-slot hover highlight all stay Blizzard's.
--
-- Works alongside Reagent In Bags: its bottom placement lifts every item button anchored to the money bar, ours
-- included, so the reagent panel ends up under the quiver section. For that our layout hook has to run before
-- Reagent In Bags' (installed at PLAYER_LOGIN), which is why this module starts at ADDON_LOADED.
local _, ns = ...

local TITLE_GAP = 14 -- extra room between the quiver rows and the bag grid, for the title
local FAMILY_ARROWS, FAMILY_BULLETS = 0x1, 0x2 -- bag family bits
local QUIVER_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Quiver) or 11
local SUBCLASS_QUIVER = (Enum and Enum.ItemQuiverSubclass and Enum.ItemQuiverSubclass.Quiver) or 2
local SUBCLASS_POUCH = (Enum and Enum.ItemQuiverSubclass and Enum.ItemQuiverSubclass.Ammopouch) or 3

local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetItemClassInfo = (C_Item and C_Item.GetItemClassInfo) or GetItemClassInfo
local GetItemSubClassInfo = (C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo

local combined -- ContainerFrameCombinedBags
local title -- "Quiver" label above the quiver rows

local function IsGamepadUI()
	return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
end

-- Quiver subclass of the bag equipped in bag slot bagID, or nil if it isn't a quiver or ammo pouch.
local function AmmoSubclass(bagID)
	local invID = C_Container.ContainerIDToInventoryID(bagID)
	local itemID = invID and GetInventoryItemID("player", invID)
	if itemID then
		local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(itemID)
		if classID == QUIVER_CLASS then return subclassID end
	end
	-- Fall back to the bag family (what the bag accepts).
	local _, family = C_Container.GetContainerNumFreeSlots(bagID)
	if family and bit.band(family, FAMILY_BULLETS) ~= 0 then return SUBCLASS_POUCH end
	if family and bit.band(family, FAMILY_ARROWS) ~= 0 then return SUBCLASS_QUIVER end
end

-- The equipped ammo bags: a set of bag IDs, their total slots, and their subclass (false if they differ). None in
-- gamepad mode, which lays the window out differently.
local function AmmoBags()
	local bags, slots, subclass = {}, 0, nil
	if IsGamepadUI() then return bags, 0 end
	for bagID = 1, NUM_BAG_FRAMES or 4 do
		local kind = AmmoSubclass(bagID)
		local size = kind and C_Container.GetContainerNumSlots(bagID) or 0
		if size > 0 then
			bags[bagID] = true
			slots = slots + size
			if subclass == nil then
				subclass = kind
			elseif subclass ~= kind then
				subclass = false
			end
		end
	end
	return bags, slots, subclass
end

local function TitleText(subclass)
	local text = subclass and GetItemSubClassInfo and GetItemSubClassInfo(QUIVER_CLASS, subclass)
	text = text or (GetItemClassInfo and GetItemClassInfo(QUIVER_CLASS))
	return (text and text ~= "") and text or "Quiver"
end

local function ButtonSize()
	local first = combined.Items and combined.Items[1]
	return first and first:GetHeight() or 37
end

-- How much taller the window has to be than Blizzard makes it: the quiver starts its own rows, and the title needs
-- a strip of its own.
local function ExtraHeight(quiverSlots)
	if quiverSlots == 0 then return 0 end
	local columns = combined:GetColumns()
	local total = combined:GetBagSize()
	local rows = math.ceil((total - quiverSlots) / columns) + math.ceil(quiverSlots / columns)
	local rowStep = ButtonSize() + (combined:GetAnchorLayout().paddingY or 5)
	return math.max(0, rows - math.ceil(total / columns)) * rowStep + TITLE_GAP
end

-- Blizzard's sort (ContainerFrame.lua, UpdateItemSort): highest bag, then highest slot first, so slot 1 of the
-- backpack ends up top left.
local function SortItems(a, b)
	local bagA, bagB = a:GetBagID(), b:GetBagID()
	if bagA ~= bagB then return bagA > bagB end
	return a:GetID() > b:GetID()
end

-- Without the account security extension the extra backpack slots go last.
local function SortItemsByExtendedState(a, b)
	local extendedA, extendedB = a:IsExtended(), b:IsExtended()
	if extendedA ~= extendedB then return not extendedA end
	return SortItems(a, b)
end

-- Runs after Blizzard's UpdateFrameSize.
local function OnUpdateFrameSize()
	local _, quiverSlots = AmmoBags()
	local extra = ExtraHeight(quiverSlots)
	-- From Blizzard's own number, not GetHeight(): Reagent In Bags may already have added its height, and it adds
	-- it again on top of ours.
	if extra > 0 then combined:SetHeight(combined:CalculateHeight() + extra) end
end

-- Runs after Blizzard's UpdateItemLayout.
local function OnUpdateItemLayout()
	local bags, quiverSlots, subclass = AmmoBags()
	local main, quiver = {}, {}
	if quiverSlots > 0 then
		for _, button in combined:EnumerateValidItems() do
			if button then
				local list = bags[button:GetBagID()] and quiver or main
				list[#list + 1] = button
			end
		end
	end
	if #quiver == 0 or #main == 0 then
		title:Hide() -- Blizzard's layout stands
		return
	end

	local secured = not IsAccountSecured or IsAccountSecured()
	table.sort(main, (secured or not main[1].IsExtended) and SortItems or SortItemsByExtendedState)
	table.sort(quiver, SortItems)

	local layout = combined:GetAnchorLayout()
	local columns = layout.stride
	local size = quiver[1]:GetHeight()
	local quiverRows = math.ceil(#quiver / columns)
	local point, relativeTo, relativePoint, x, y = combined:GetInitialItemAnchor():Get()

	-- The quiver takes Blizzard's spot on the money bar, the rest goes above it.
	AnchorUtil.GridLayout(quiver, AnchorUtil.CreateAnchor(point, relativeTo, relativePoint, x, y), layout)
	local mainY = y + quiverRows * (size + layout.paddingY) + TITLE_GAP
	AnchorUtil.GridLayout(main, AnchorUtil.CreateAnchor(point, relativeTo, relativePoint, x, mainY), layout)

	-- Label at the grid's left edge, just above the quiver rows. Anchored to a quiver button so it moves with them
	-- (Reagent In Bags lifts them).
	local topRight = quiver[(quiverRows - 1) * columns + 1] -- right end of the top quiver row
	local gridWidth = columns * quiver[1]:GetWidth() + (columns - 1) * layout.paddingX
	title:ClearAllPoints()
	title:SetPoint("BOTTOMLEFT", topRight, "TOPRIGHT", 2 - gridWidth, 3)
	title:SetText(TitleText(subclass))
	title:Show()
end

local function Install()
	combined = _G.ContainerFrameCombinedBags
	if not (combined and combined.UpdateItemLayout and combined.UpdateFrameSize and combined.GetInitialItemAnchor) then
		return false
	end
	title = combined:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	title:Hide()
	hooksecurefunc(combined, "UpdateFrameSize", OnUpdateFrameSize)
	hooksecurefunc(combined, "UpdateItemLayout", OnUpdateItemLayout)
	return true
end

local function Status()
	local bags, slots = AmmoBags()
	local found = {}
	for bagID = 1, NUM_BAG_FRAMES or 4 do
		if bags[bagID] then
			found[#found + 1] = ("bag %d (%s, %d slots)"):format(
				bagID, C_Container.GetBagName(bagID) or "?", C_Container.GetContainerNumSlots(bagID) or 0)
		end
	end
	local status = combined and "" or " Combined bag window not found, nothing to do."
	if IsGamepadUI() then status = " Off in gamepad mode." end
	ns.Print(("Quiver In Bags: %s.%s"):format(
		slots > 0 and table.concat(found, ", ") or "no quiver or ammo pouch equipped", status))
end

ns.RegisterModule({
	key = "quiverInBags",
	name = "Quiver In Bags",
	description = "Gives your quiver or ammo pouch its own labelled section at the bottom of the combined backpack, instead of mixing its slots into the bag grid. Works alongside Reagent In Bags.",
	category = "Items",
	group = "Bags",
	commands = "/qbag shows which bag counts as your quiver.",
	OnLoad = function()
		SLASH_KYRPLUS_QUIVERINBAGS1 = "/qbag"
		SlashCmdList.KYRPLUS_QUIVERINBAGS = Status
		if not Install() then
			local loader = CreateFrame("Frame")
			loader:RegisterEvent("PLAYER_LOGIN")
			loader:SetScript("OnEvent", function(self)
				self:UnregisterAllEvents()
				Install()
			end)
		end
	end,
})
