-- Where an item comes from, in its tooltip: the bosses that drop it (with the chance), the
-- profession that makes it, the faction that sells it, the PvP rank, the holiday, a recipe's vendors and
-- quests, the creatures and chests that drop it (LibForeverLoot's drops and the recipes'). Three lines at
-- most; Shift shows them all. Off with
-- /dlt tooltip, or in the window's settings. And the game's own sell price line, hidden with
-- /dlt sellprice.

local _, ns = ...
local L = ns.L
local Views = ns.Views

local SHORT = 3
local LONG = 15
local COLOR = { 0.9, 0.72, 0.36 }

local done = setmetatable({}, { __mode = "k" })   -- tooltip -> the item it got its lines for

-- (the bosses first, the likelier first; then a profession, a faction...; then the creatures and chests
-- that drop it, the likelier first; their count last)
local function Weight(source)
	if source.kind == "boss" then
		return 1000 + math.abs(source.chance or 0)
	elseif source.kind == "drop" then
		return source.chance or 0
	elseif source.kind == "drops" then
		return -1
	end
	return 500
end

local function Line(source)
	local text = Views.SourceText(source)
	if source.kind == "faction" then
		return L["Reputation: %s"]:format(text)
	elseif source.kind == "event" then
		return L["Holiday: %s"]:format(text)
	end
	return text
end

local function AddSources(tooltip, id)
	if not id or (ns.ownTooltip and tooltip == GameTooltip) or not ns.db or not ns.db.tooltip or done[tooltip] == id then
		return
	end
	local list = Views.Sources(id)
	if not list or #list == 0 then
		return
	end
	done[tooltip] = id
	local sorted = {}
	for i, source in ipairs(list) do
		sorted[i] = source
	end
	table.sort(sorted, function(a, b)
		return Weight(a) > Weight(b)
	end)
	local max = IsShiftKeyDown() and LONG or SHORT
	for i = 1, math.min(#sorted, max) do
		tooltip:AddLine(Line(sorted[i]), COLOR[1], COLOR[2], COLOR[3])
	end
	if #sorted > max then
		tooltip:AddLine(L["+%d more (Shift)"]:format(#sorted - max), 0.5, 0.5, 0.5)
	end
	tooltip:Show()
end

-- A line of its own for a starred item, whichever tooltip and with the sources off too.
local starred = setmetatable({}, { __mode = "k" })
local STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:0|t "

local function AddStar(tooltip, id)
	if id and ns.db and ns.db.favorites and ns.db.favorites[id] and starred[tooltip] ~= id then
		starred[tooltip] = id
		tooltip:AddLine(STAR .. L["In your favorites"], COLOR[1], COLOR[2], COLOR[3])
		tooltip:Show()
	end
end

local function AddLines(tooltip, id)
	AddStar(tooltip, id)
	AddSources(tooltip, id)
end

local function ItemID(tooltip, data)
	if type(data) == "table" and type(data.id) == "number" then
		return data.id
	end
	if tooltip.GetItem then
		local _, link = tooltip:GetItem()
		local id = link and link:match("item:(%d+)")
		return id and tonumber(id)
	end
end

local function Wanted(tooltip)
	return tooltip == GameTooltip or tooltip == ItemRefTooltip
end

local function OnCleared(tooltip)
	done[tooltip] = nil
	starred[tooltip] = nil
end

-- (our own lists' item tooltips have their chances already: ns.ownTooltip, while it's up)
local function OnHidden()
	ns.ownTooltip = false
end

-- The game's own "Sell Price:" line, left out of every tooltip while that setting is off (Auctionator
-- and the like show the price anyway). A line's pre-call that returns true takes the line; the game
-- can't take one off again, so it's there from the start and asks the setting each time.
local function HideSellPrice()
	return ns.db and ns.db.sellPrice == false or nil
end

ns.On("Login", function()
	for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip }) do
		if tooltip then
			tooltip:HookScript("OnTooltipCleared", OnCleared)
		end
	end
	GameTooltip:HookScript("OnHide", OnHidden)
	local lines = Enum and Enum.TooltipDataLineType
	if TooltipDataProcessor and TooltipDataProcessor.AddLinePreCall and lines and lines.SellPrice then
		TooltipDataProcessor.AddLinePreCall(lines.SellPrice, HideSellPrice)
	end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if Wanted(tooltip) then
				AddLines(tooltip, ItemID(tooltip, data))
			end
		end)
	else
		for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip }) do
			if tooltip then
				tooltip:HookScript("OnTooltipSetItem", function(self)
					AddLines(self, ItemID(self))
				end)
			end
		end
	end
end)
