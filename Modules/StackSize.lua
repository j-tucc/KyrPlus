-- Stack Size: a "Stacks to N" line on the tooltip of items that stack, but not to the usual 20: potions (5), elemental
-- materials (10), arrows (200) and so on. Items that don't stack at all (gear, bags, quest items) get no line.
--
-- The line is added in a TooltipDataProcessor post-call on item tooltips, which Blizzard runs just before the tooltip
-- is shown, so the line is laid out with the rest. Forever runs add-on post-calls through its own secure delegate, and
-- AddLine is a plain tooltip method: nothing here touches Blizzard's tables. The item ID can be a secret value in
-- some tooltips; those are left alone.
local _, ns = ...

local NORMAL_STACK = 20
local LINE_COLOR = { 0.4, 0.8, 1 } -- Kyr Plus blue

local function MaxStack(itemID)
	local size = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(itemID)
	if not size then
		local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		size = select(8, GetInfo(itemID))
	end
	return size
end

local function ItemID(tooltip, data)
	local id = data and data.id
	if issecretvalue and issecretvalue(id) then return nil end
	if type(id) ~= "number" and tooltip.GetItem then
		local _, link = tooltip:GetItem()
		local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
		id = link and GetInstant(link)
	end
	return type(id) == "number" and id or nil
end

local function AddStackLine(tooltip, data)
	-- The item tooltip and a linked item's window; comparison tooltips stay as they are
	if (tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip) or tooltip:IsForbidden() then return end
	local itemID = ItemID(tooltip, data)
	local size = itemID and MaxStack(itemID)
	if type(size) == "number" and size > 1 and size ~= NORMAL_STACK then
		tooltip:AddLine(("Stacks to %d"):format(size), LINE_COLOR[1], LINE_COLOR[2], LINE_COLOR[3])
	end
end

ns.RegisterModule({
	key = "stackSize",
	name = "Stack Size",
	description = "Adds a \"Stacks to N\" line to the tooltip of items that stack to something other than the usual 20, such as potions (5) or arrows (200).",
	category = "Items",
	group = "Tooltips",
	OnLogin = function()
		local function OnItem(tooltip, data)
			pcall(AddStackLine, tooltip, data)
		end
		if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
			TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItem)
		else
			GameTooltip:HookScript("OnTooltipSetItem", OnItem)
			ItemRefTooltip:HookScript("OnTooltipSetItem", OnItem)
		end
	end,
})
