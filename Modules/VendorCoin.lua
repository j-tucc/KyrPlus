-- Vendor Coin: a coin on the bag items, and on the items in Auctionator's Selling tab, that aren't worth listing on
-- the auction house. A stack gets the coin when Auctionator has seen the item's price in the last day and selling the
-- stack there would make less than 1 silver more than selling it to a vendor, after the auction house's 5% cut.
-- Green and better items that don't stack (gear, mostly) must also make up what listing them costs. Items Auctionator
-- has no recent price for and items a vendor won't buy get no coin. Neither do items to keep whatever they sell for:
-- profession and class tools, and food and drink for your level. Soulbound items can't be listed at all: they get the
-- coin only when they're equipment your class can never use.
--
-- Soulbound equipment. Each class can only ever learn some armor and weapon types, which Forever's own skill table
-- (SkillLineAbility, its class mask per proficiency) lists; WHO_CAN_USE copies it. So a mage's mail or a warrior's wand
-- gets a coin, but plate on a level 20 warrior doesn't, since warriors learn plate at 40. Forever differs from vanilla
-- here: rogues learn one-handed axes and druids polearms. Items limited to some classes ("Classes: Priest") say so only
-- in their tooltip, which C_TooltipInfo.GetBagItem builds as data without showing anything; that's read once per item.
-- Account-bound items (an alt could use them) and quest items get no coin.
--
-- Listing cost. Green gear sells slowly: Journalator counted 2 of 7 of your green armor listings selling (since
-- 2026-12-04; Auctionator posts 12-hour listings). So the module takes a 1 in 3 chance that a piece sells in any 12
-- hours it's listed. At that chance a 12-hour listing goes up three times on average before it sells, and loses the deposit
-- the two times it expires. Those lost deposits come off what the auction house would pay, and the gain left has to be
-- 1 silver for each trip to post it, not 1 silver in all. Longer listings sell more often per listing
-- (1 - (2/3)^(hours / 12)) but cost a larger deposit; the duration is the one Auctionator posts with.
--
-- The deposit is set by the server, and the game only tells it at an open auction house. So each time one opens, the
-- module asks C_AuctionHouse.CalculateItemDeposit what a listing of the most valuable unstackable weapon or armor in the
-- bags would cost at Auctionator's duration, and saves it as a share of that item's vendor price. Until then it takes 15%
-- of the vendor price per 12 hours, the deposit the faction auction houses charged in the classic expansions.
--
-- Weak suffixes (on unless /vcoin suffixes turns it off). Random-stat gear "of the Boar" and the like almost never
-- sells: no class wants that stat pair, or a sibling suffix gives the same class more. So gear with a weak suffix gets
-- a 1 in 10 chance of selling per 12 hours instead of 1 in 3: about nine lost deposits, and 10 silver of trips to beat.
-- The list rests on both class sense and prices. In 15 days of Auctionator scans on a Forever realm (2026-11-12 to
-- 12-04, about 1,000 items per suffix), each of these listed at or below the median price of the same item's other
-- suffixes, where the wanted ones fetch more (Bear 1.2 times it, Tiger 1.9, Healing 2.2, Shadow Wrath 12). Forever
-- marks a suffix with an item bonus ID, which is read from the item link, so this works in any language.
--
-- Food and drink come in tiers 10 item levels apart (5, 15, 25 ... 65 in Forever's item table), each usable from 10
-- levels below its item level. So food or drink whose item level is at least yours is the tier you eat now, or one
-- you'll grow into. Item level rather than required level, because Forever sells some old food again with no level
-- requirement (Roasted Quail: item level 55, required level 1). From level 55 on, item level 55 food and up is kept:
-- tier 45 food is still what most characters eat at 60.
--
-- Prices come from Auctionator's API (Auctionator.API.v1, by item link so gear of different item levels is told
-- apart). Its price age is in calendar days: 0 when the item was seen today, 1 yesterday. The vendor price is the
-- item's own sell price, or the one Auctionator cached if the item's data hasn't loaded yet.
--
-- Bags: Blizzard fills the item buttons in each container frame's UpdateItems (ContainerFrame.lua), so a hook on it
-- per frame redraws the coins after every bag update. Selling tab: Auctionator's item buttons get their item in
-- AuctionatorGroupsViewItemMixin:SetItemInfo; the buttons are made, with the mixin's methods copied in, when the
-- auction house first opens, so hooking the mixin at login covers them all. The coins are our own textures, kept in a
-- table of ours rather than on Blizzard's buttons, and only our textures are ever changed: Blizzard's bag code is
-- never called, so nothing here can taint.
local _, ns = ...

local CALLER = "KyrPlus" -- Auctionator API caller ID
local MAX_AGE_DAYS = 1 -- a price seen today or yesterday counts as recent
local MIN_GAIN = 100 -- copper: listing has to beat the vendor by at least 1 silver
local AH_CUT = 0.05
local COIN_ATLAS = "bags-junkcoin" -- the coin Blizzard puts on grey items at a merchant

local SELL_CHANCE_12H = 1 / 3 -- chance listed green gear sells in any 12 hours it's up
local WEAK_SELL_CHANCE_12H = 1 / 10 -- the same for gear with a weak suffix
local DEFAULT_DEPOSIT_PER_12H = 0.15 -- deposit as a share of the vendor price per 12 hours, until measured
local DURATION_INDEX = { [12] = 1, [24] = 2, [48] = 3 } -- hours -> C_AuctionHouse duration, as Auctionator maps them

-- Tools a vendor would buy but you need to keep (item IDs checked against Forever's item table). Fishing poles are
-- found by their weapon subclass instead.
local TOOLS = {
	[2901] = true, -- Mining Pick
	[7005] = true, [269716] = true, -- Skinning Knife, Keen Skinning Knife
	[5956] = true, [285279] = true, [285280] = true, [285281] = true, -- Blacksmith Hammer; Cracked, Mithril, Arcanite
	[6219] = true, [10498] = true, [260811] = true, -- Arclight Spanner, Gyromatic Micro-Adjustor, Gnomish Army Knife
	[6218] = true, [6339] = true, [11130] = true, [11145] = true, [16207] = true, -- Runed Copper to Arcanite Rods
	[9149] = true, -- Philosopher's Stone
	[4471] = true, -- Flint and Tinder
	[5060] = true, -- Thieves' Tools
}
-- Weak suffixes by item bonus ID (IDs from Auctionator's Data_Forever/Suffixes.lua), with the price against the same
-- item's other suffixes. Arcane Wrath (1.08), Holy Wrath (1.11) and the three-stat suffixes aren't here: some are paid
-- more for, and the rest sell at the item's usual price.
local WEAK_SUFFIXES = {
	[12689] = true, [12730] = true, -- of Spirit (0.95): Owl gives every spirit user Intellect as well
	[12719] = true, -- of the Whale (0.95): Stamina and Spirit; Eagle's Intellect beats the Spirit for every caster
	[12725] = true, -- of the Boar (0.99): Strength and Spirit; no Strength user wants Spirit over Bear or Tiger
	[12726] = true, -- of the Wolf (1.00): Agility and Spirit; Monkey, Tiger and Falcon all beat it
	[12736] = true, -- of Defense (1.00): only tanks, and only at 60; Champion, Defender and Knight add Stamina
	[12737] = true, -- of Regeneration (0.52)
	[12738] = true, -- of Concentration (0.56)
	[12739] = true, -- of Eluding (0.72)
	[12740] = true, [12741] = true, [12742] = true, [12743] = true, [12744] = true, -- Arcane to Shadow Protection (0.98-0.99)
	[12963] = true, [12986] = true, [12987] = true, [12988] = true, [12989] = true, -- resistances: useless while levelling
	[12760] = true, -- of Nature's Wrath (1.00): balance druids and elemental shamans only; of Magic serves them too
}

local CLASS_CONSUMABLE = Enum and Enum.ItemClass and Enum.ItemClass.Consumable or 0
local CLASS_WEAPON = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
local CLASS_ARMOR = Enum and Enum.ItemClass and Enum.ItemClass.Armor or 4
local SUBCLASS_FOOD = Enum and Enum.ItemConsumableSubclass and Enum.ItemConsumableSubclass.Fooddrink or 5
local SUBCLASS_FISHING_POLE = Enum and Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole or 20
local QUALITY_UNCOMMON = Enum and Enum.ItemQuality and Enum.ItemQuality.Uncommon or 2
local CLASS_WEAPON_OR_ARMOR = { [CLASS_WEAPON] = true, [CLASS_ARMOR] = true }
local BIND_QUEST = 4 -- GetItemInfo's bind type for quest items
local REAGENT_BAG = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or 5

-- Which classes can ever learn each armor and weapon type, by item subclass (from Forever's skill table). true: every
-- class (rings, necks, trinkets, cloaks, cloth, cosmetic). Types not listed (fishing poles, miscellaneous weapons,
-- types no Forever class has) never get a coin.
local function Classes(list)
	local set = {}
	for class in list:gmatch("%a+") do set[class] = true end
	return set
end
local WHO_CAN_USE = {
	[CLASS_ARMOR] = {
		[0] = true, [1] = true, [5] = true, -- miscellaneous, cloth, cosmetic
		[2] = Classes("WARRIOR PALADIN HUNTER ROGUE SHAMAN DRUID"), -- leather
		[3] = Classes("WARRIOR PALADIN HUNTER SHAMAN"), -- mail (hunters and shamans from 40)
		[4] = Classes("WARRIOR PALADIN"), -- plate (from 40)
		[6] = Classes("WARRIOR PALADIN SHAMAN"), -- shields
		[7] = Classes("PALADIN"), [8] = Classes("DRUID"), [9] = Classes("SHAMAN"), -- librams, idols, totems
	},
	[CLASS_WEAPON] = {
		[0] = Classes("WARRIOR PALADIN HUNTER ROGUE SHAMAN"), -- one-handed axes
		[1] = Classes("WARRIOR PALADIN HUNTER SHAMAN"), -- two-handed axes
		[2] = Classes("WARRIOR HUNTER ROGUE"), [3] = Classes("WARRIOR HUNTER ROGUE"), -- bows, guns
		[4] = Classes("WARRIOR PALADIN ROGUE PRIEST SHAMAN DRUID"), -- one-handed maces
		[5] = Classes("WARRIOR PALADIN SHAMAN DRUID"), -- two-handed maces
		[6] = Classes("WARRIOR PALADIN HUNTER DRUID"), -- polearms
		[7] = Classes("WARRIOR PALADIN HUNTER ROGUE MAGE WARLOCK"), -- one-handed swords
		[8] = Classes("WARRIOR PALADIN HUNTER"), -- two-handed swords
		[10] = Classes("WARRIOR HUNTER PRIEST SHAMAN MAGE WARLOCK DRUID"), -- staves
		[13] = Classes("WARRIOR HUNTER ROGUE SHAMAN DRUID"), -- fist weapons
		[15] = Classes("WARRIOR HUNTER ROGUE PRIEST SHAMAN MAGE WARLOCK DRUID"), -- daggers
		[16] = Classes("WARRIOR HUNTER ROGUE"), [18] = Classes("WARRIOR HUNTER ROGUE"), -- thrown, crossbows
		[19] = Classes("PRIEST MAGE WARLOCK"), -- wands
	},
}
local KNOWN_CLASSES = Classes("WARRIOR PALADIN HUNTER ROGUE PRIEST SHAMAN MAGE WARLOCK DRUID")
local NOT_EQUIPPED = { [""] = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true }
local TOP_FOOD_LEVEL = 55 -- item level of tier 45 food and drink (Morning Glory Dew)

local db = {} -- saved: depositRates[hours], a listing's measured deposit as a share of the vendor price
local coins = setmetatable({}, { __mode = "k" }) -- item button -> our coin texture
local bagFrames = {} -- container frames whose UpdateItems is hooked

local function GetInfo(link)
	local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	return fn(link)
end

local function GetInstant(link)
	local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	return fn(link)
end

local function SellPrice(link)
	local price = select(11, GetInfo(link))
	if not price or price <= 0 then
		price = Auctionator.API.v1.GetVendorPriceByItemLink(CALLER, link)
	end
	return price
end

-- Tools, and food or drink for your level (see the top of the file)
local function IsKeeper(link)
	local itemID, _, _, _, _, classID, subclassID = GetInstant(link)
	if TOOLS[itemID] or (classID == CLASS_WEAPON and subclassID == SUBCLASS_FISHING_POLE) then
		return true
	end
	if classID == CLASS_CONSUMABLE and subclassID == SUBCLASS_FOOD then
		local itemLevel = select(4, GetInfo(link))
		-- Item data not loaded yet: keep it rather than guess
		return not itemLevel or itemLevel >= math.min(UnitLevel("player"), TOP_FOOD_LEVEL)
	end
	return false
end

-- The listing length Auctionator posts with, in hours (12, 24 or 48)
local function ListingHours()
	local ok, hours = pcall(function()
		return Auctionator.Config.Get(Auctionator.Config.Options.AUCTION_DURATION)
	end)
	return ok and DURATION_INDEX[hours] and hours or 12
end

-- A listing's deposit as a share of the vendor price, and whether it was measured at an auction house
local function DepositRate(hours)
	local measured = db.depositRates and db.depositRates[hours]
	return measured or DEFAULT_DEPOSIT_PER_12H * hours / 12, measured ~= nil
end

-- Green and better items that don't stack. Unknown until the item's data has loaded.
local function IsSlowSeller(link)
	local _, _, quality, _, _, _, _, maxStack = GetInfo(link)
	return quality ~= nil and quality >= QUALITY_UNCOMMON and maxStack == 1
end

-- Whether the item link carries a weak suffix. Fields after "item:": 13 is the number of bonus IDs, which follow it.
local function HasWeakSuffix(link)
	local itemString = link:match("item:([^|]+)")
	if not itemString then return false end
	local fields, n = {}, 0
	for field in (itemString .. ":"):gmatch("([^:]*):") do
		n = n + 1
		fields[n] = field
	end
	for i = 14, 13 + (tonumber(fields[13]) or 0) do
		if WEAK_SUFFIXES[tonumber(fields[i])] then return true end
	end
	return false
end

local function SuffixRuleOn()
	return db.weakSuffixes ~= false
end

-- What listing a slow seller costs, in copper: the deposits of the listings likely to expire before one sells, and
-- the least gain that's worth that many trips to the auction house (see the top of the file)
local function ListingCost(link, vendor, count)
	local hours = ListingHours()
	local chance12h = SuffixRuleOn() and HasWeakSuffix(link) and WEAK_SELL_CHANCE_12H or SELL_CHANCE_12H
	local sellChance = 1 - (1 - chance12h) ^ (hours / 12)
	local rate = DepositRate(hours)
	local lostDeposits = vendor * count * rate * (1 - sellChance) / sellChance
	return lostDeposits, MIN_GAIN / sellChance
end

local function CheckVendorIsBetter(link, count)
	if IsKeeper(link) then return false end
	local api = Auctionator.API.v1
	local age = api.GetAuctionAgeByItemLink(CALLER, link)
	if not age or age > MAX_AGE_DAYS then return false end
	local ah = api.GetAuctionPriceByItemLink(CALLER, link)
	local vendor = SellPrice(link)
	if not ah or not vendor or vendor <= 0 then return false end
	count = count or 1
	local gain, minGain = count * (ah * (1 - AH_CUT) - vendor), MIN_GAIN
	if IsSlowSeller(link) then
		local lostDeposits, worthTheTrips = ListingCost(link, vendor, count)
		gain, minGain = gain - lostDeposits, worthTheTrips
	end
	return gain < minGain
end

-- Soulbound equipment ------------------------------------------------------------------------------------------------

local function Plain(value)
	if not (issecretvalue and issecretvalue(value)) then return value end
end

-- The class list out of a "Classes: %s" line, in the client's language
local CLASSES_FORMAT = type(ITEM_CLASSES_ALLOWED) == "string" and ITEM_CLASSES_ALLOWED or "Classes: %s"
local CLASSES_BEFORE, CLASSES_AFTER = CLASSES_FORMAT:match("^(.-)%%s(.*)$")
local function ClassList(text)
	if not CLASSES_BEFORE or #text <= #CLASSES_BEFORE + #CLASSES_AFTER then return nil end
	if text:sub(1, #CLASSES_BEFORE) ~= CLASSES_BEFORE or text:sub(#text - #CLASSES_AFTER + 1) ~= CLASSES_AFTER then
		return nil
	end
	return text:sub(#CLASSES_BEFORE + 1, #text - #CLASSES_AFTER)
end

-- Whether your class is in a class list, by the names the client writes. Can't tell: it is.
local function ClassListed(list, classFile)
	local names = {
		LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile],
		LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE[classFile],
		(UnitClass("player")),
	}
	local any = false
	for i = 1, 3 do
		if type(names[i]) == "string" and names[i] ~= "" then
			any = true
			if list:find(names[i], 1, true) then return true end
		end
	end
	return not any
end

-- Item ID -> whether a "Classes:" line leaves your class out. Kept for the session: it's the item's, not the slot's.
local classLocked = {}
local function ClassLocked(itemID, bag, slot, classFile)
	if classLocked[itemID] ~= nil then return classLocked[itemID] end
	if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return false end
	local data = C_TooltipInfo.GetBagItem(bag, slot)
	local lines = data and data.lines
	if type(lines) ~= "table" or #lines == 0 then return false end -- not loaded yet: ask again next time
	local locked = false
	for _, line in ipairs(lines) do
		local text = Plain(line.leftText)
		local list = type(text) == "string" and ClassList(text)
		if list then
			locked = not ClassListed(list, classFile)
			break
		end
	end
	classLocked[itemID] = locked
	return locked
end

local function CheckNeverUsable(link, bag, slot)
	if IsKeeper(link) then return false end
	local _, classFile = UnitClass("player")
	if not KNOWN_CLASSES[classFile] then return false end
	local itemID, _, _, equipLoc, _, classID, subclassID = GetInstant(link)
	local byType = WHO_CAN_USE[classID]
	if not (itemID and byType) or NOT_EQUIPPED[equipLoc or ""] then return false end
	local users = byType[subclassID]
	if users == nil then return false end
	-- Item data not loaded yet (its tooltip could be missing lines): ask again on the next bag update
	local name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = GetInfo(link)
	if not name then return false end
	-- Bound to the account (an alt could wear it) or to a quest
	if C_Item and C_Item.IsItemBindToAccount and C_Item.IsItemBindToAccount(link) then return false end
	if bindType == BIND_QUEST then return false end
	if users ~= true and not users[classFile] then return true end
	return ClassLocked(itemID, bag, slot, classFile)
end

-- Whether soulbound equipment in this bag slot is something your class can never equip
local function NeverUsable(link, bag, slot)
	if type(link) ~= "string" then return false end
	local ok, never = pcall(CheckNeverUsable, link, bag, slot)
	return ok and never == true
end

-- Whether this stack is better sold to a vendor. Auctionator's lookups can fail on odd links (keystones, battle pets):
-- such an item simply gets no coin.
local function VendorIsBetter(link, count)
	if type(link) ~= "string" or not (Auctionator and Auctionator.API and Auctionator.API.v1) then return false end
	local ok, better = pcall(CheckVendorIsBetter, link, count)
	return ok and better == true
end

local function ShowCoin(button, shown, x, y)
	local coin = coins[button]
	if shown and not coin then
		coin = button:CreateTexture(nil, "OVERLAY", nil, 6)
		coin:SetAtlas(COIN_ATLAS, true)
		coin:SetPoint("TOPLEFT", x, y)
		coins[button] = coin
	end
	if coin then coin:SetShown(shown) end
end

-- Bags ---------------------------------------------------------------------------------------------------------------

local function UpdateButton(button, bag, slot)
	local info = C_Container.GetContainerItemInfo(bag, slot)
	local shown = false
	if info and not info.hasNoValue then
		if info.isBound then
			shown = NeverUsable(info.hyperlink, bag, slot)
		else
			shown = VendorIsBetter(info.hyperlink, info.stackCount)
		end
	end
	ShowCoin(button, shown, 1, 0)
end

local function UpdateBagFrame(frame)
	for _, button in frame:EnumerateValidItems() do
		UpdateButton(button, button:GetBagID(), button:GetID())
	end
end

-- Reagent In Bags puts the reagent bag in the combined window with item buttons of its own (ReagentInBagsButton1 and
-- on, for bag 5), filled by its own code. Every fill goes through Blizzard's SetItemButtonCount, so a hook there that
-- looks only at those buttons redraws their coins whenever Reagent In Bags does.
local REAGENT_BUTTON = "ReagentInBagsButton"
local function IsReagentButton(button)
	local name = type(button) == "table" and button.GetName and button:GetName()
	return type(name) == "string" and name:find("^" .. REAGENT_BUTTON .. "%d+$") ~= nil
end

local function UpdateReagentButton(button)
	UpdateButton(button, button.GetBagID and button:GetBagID() or REAGENT_BAG, button:GetID())
end

local function HookBagFrame(frame)
	if frame and not bagFrames[frame] and frame.UpdateItems and frame.EnumerateValidItems then
		bagFrames[frame] = true
		hooksecurefunc(frame, "UpdateItems", UpdateBagFrame)
	end
end

-- Prices Auctionator learned at the auction house, or a new deposit rate: redraw the open bags' coins ourselves
local function RefreshOpenBags()
	for frame in pairs(bagFrames) do
		if frame:IsShown() then UpdateBagFrame(frame) end
	end
	local i = 1
	while _G[REAGENT_BUTTON .. i] do
		local button = _G[REAGENT_BUTTON .. i]
		if button:IsVisible() then UpdateReagentButton(button) end
		i = i + 1
	end
end

-- Deposit -------------------------------------------------------------------------------------------------------------

local function IsReadable(value)
	return not (issecretvalue and issecretvalue(value))
end

-- At the auction house: what a listing of the most valuable unstackable weapon or armor in the bags costs at
-- Auctionator's duration, as a share of its vendor price (the larger the price, the less the house's rounding matters)
local function MeasureDepositRate()
	if not (C_AuctionHouse and C_AuctionHouse.CalculateItemDeposit and ItemLocation) then return end
	local bestVendor, bestBag, bestSlot = 0, nil, nil
	for bag = 0, NUM_BAG_SLOTS or 4 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local link = info and not info.isBound and not info.hasNoValue and info.hyperlink
			if link and CLASS_WEAPON_OR_ARMOR[select(6, GetInstant(link))] then
				local vendor = select(11, GetInfo(link)) or 0
				if vendor > bestVendor and select(8, GetInfo(link)) == 1 then bestVendor, bestBag, bestSlot = vendor, bag, slot end
			end
		end
	end
	if not bestBag or bestVendor < 100 then return end
	local hours = ListingHours()
	local location = ItemLocation:CreateFromBagAndSlot(bestBag, bestSlot)
	local ok, deposit = pcall(C_AuctionHouse.CalculateItemDeposit, location, DURATION_INDEX[hours], 1)
	if ok and IsReadable(deposit) and type(deposit) == "number" and deposit > 0 then
		db.depositRates = db.depositRates or {}
		db.depositRates[hours] = deposit / bestVendor
		RefreshOpenBags()
	end
end

ns.RegisterModule({
	key = "vendorCoin",
	name = "Vendor Coin",
	description = "Puts a coin on items in your bags and in Auctionator's Selling tab that aren't worth listing: by the price Auctionator saw today or yesterday, the auction house would pay less than 1 silver more than a vendor for the stack, after its 5% cut. Green and better gear also has to make up the deposits it's likely to lose to listings that expire, and beat the vendor by 1 silver for each time it's likely to be posted; gear with a weak suffix, such as \"of the Boar\", almost never sells. Soulbound equipment your class can never use (a mage's mail, a warrior's wand) gets one too. Items without a recent price get no coin, nor do profession tools or food and drink for your level. Works with Reagent In Bags.",
	category = "Items",
	group = "Bags",
	requires = "Auctionator",
	requiresTitle = "Auctionator",
	commands = "/vcoin shows the listing length and deposit in use. /vcoin suffixes turns the weak-suffix rule (gear \"of the Boar\" and the like) on or off.",
	OnLogin = function(moduleDB)
		db = moduleDB
		HookBagFrame(ContainerFrameCombinedBags)
		for _, frame in ipairs(ContainerFrameContainer and ContainerFrameContainer.ContainerFrames or {}) do
			HookBagFrame(frame)
		end

		local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		if IsLoaded and IsLoaded("ReagentInBags") and type(SetItemButtonCount) == "function" then
			hooksecurefunc("SetItemButtonCount", function(button)
				if IsReagentButton(button) then UpdateReagentButton(button) end
			end)
		end

		if AuctionatorGroupsViewItemMixin then
			hooksecurefunc(AuctionatorGroupsViewItemMixin, "SetItemInfo", function(button, info)
				ShowCoin(button, info ~= nil and VendorIsBetter(info.itemLink, info.itemCount), 2, -2)
			end)
		end

		SLASH_KYRPLUS_VENDORCOIN1 = "/vcoin"
		SlashCmdList.KYRPLUS_VENDORCOIN = function(msg)
			msg = (msg or ""):match("^%s*(.-)%s*$"):lower()
			if msg == "suffixes" or msg == "suffix" then
				db.weakSuffixes = not SuffixRuleOn()
				RefreshOpenBags()
			end
			local hours = ListingHours()
			local rate, measured = DepositRate(hours)
			ns.Print(("Vendor Coin: weak suffixes %s (/vcoin suffixes). %d-hour listings (Auctionator's), deposit %.1f%% of the vendor price, %s.")
				:format(SuffixRuleOn() and "on" or "off", hours, rate * 100,
					measured and "measured at the auction house" or "assumed until you open the auction house"))
		end

		local events = CreateFrame("Frame")
		events:RegisterEvent("AUCTION_HOUSE_SHOW")
		events:RegisterEvent("AUCTION_HOUSE_CLOSED")
		events:SetScript("OnEvent", function(_, event)
			if event == "AUCTION_HOUSE_SHOW" then
				MeasureDepositRate()
			else
				RefreshOpenBags()
			end
		end)
	end,
})
