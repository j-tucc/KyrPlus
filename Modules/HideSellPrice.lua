-- Hide Sell Price: drops the game's built-in "Sell Price:" line from item tooltips, but only while
-- Auctionator is set to print its own "Vendor" line, so a price never disappears entirely.
local _, ns = ...

-- True when Auctionator's "Show vendor sell prices" option is on.
local function AuctionatorShowsVendor()
	local A = Auctionator
	if not (A and A.Config and A.Config.Get and A.Config.Options) then
		return false
	end
	local ok, on = pcall(A.Config.Get, A.Config.Options.VENDOR_TOOLTIPS)
	return ok and on == true
end

-- Auctionator only writes into GameTooltip, so leave chat-link and comparison tooltips alone; they
-- keep the game's price.
local function ShouldHide(tooltip)
	return tooltip == GameTooltip and AuctionatorShowsVendor()
end

ns.RegisterModule({
	key = "hideSellPrice",
	name = "Hide Sell Price",
	description = "Hides the game's own \"Sell Price\" line on item tooltips while Auctionator shows its Vendor line, so the price isn't listed twice.",
	category = "Items",
	group = "Tooltips",
	requires = "Auctionator",
	requiresTitle = "Auctionator",
	OnLogin = function()
		-- Path 1: data-driven tooltips. Returning true from a line pre-call skips that line entirely
		-- (the same trick Questie uses to hide native quest lines).
		local sellPriceLine = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice
		if sellPriceLine and TooltipDataProcessor and TooltipDataProcessor.AddLinePreCall then
			TooltipDataProcessor.AddLinePreCall(sellPriceLine, function(tooltip)
				if ShouldHide(tooltip) then
					return true
				end
			end)
		end

		-- Path 2: fallback for clients that still draw the price through the money frame. Only
		-- reacts to the "Sell Price:" prefix, so repair costs and quest rewards are untouched.
		if type(SetTooltipMoney) == "function" and type(GameTooltip_ClearMoney) == "function" then
			local prefix = SELL_PRICE or "Sell Price"
			hooksecurefunc("SetTooltipMoney", function(frame, _, _, prefixText)
				if type(prefixText) == "string" and prefixText:find(prefix, 1, true) == 1 and ShouldHide(frame) then
					GameTooltip_ClearMoney(frame)
				end
			end)
		end
	end,
})
