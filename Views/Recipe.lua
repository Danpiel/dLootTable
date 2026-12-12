-- A recipe's own page, which the browser opens over the Professions tab's (a recipe clicked there,
-- the recipe icon beside an item): what it makes and what that raises, the reagents with what each
-- costs (Prices.lua: Auctionator, MasterCrafter Forever, vendors) and their sum against what the
-- item fetches, and how the recipe is learnt: the recipe item and where it comes from (vendors,
-- quests, the creatures and chests that drop it, each a waypoint away), a trainer, the skill itself.
-- A reagent that's crafted opens its own recipe's page.

local _, ns = ...
local L = ns.L
local Views = ns.Views

local GREY = { 0.6, 0.6, 0.6 }
local GREEN = { 0.35, 0.9, 0.35 }
local RED = { 1, 0.4, 0.4 }

local ICONS = {
	v = "Interface\\GossipFrame\\VendorGossipIcon",
	q = "Interface\\GossipFrame\\AvailableQuestIcon",
	d = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
	o = "Interface\\Icons\\INV_Box_01",
	w = "Interface\\Icons\\INV_Misc_Bag_10",
	trainer = "Interface\\GossipFrame\\TrainerGossipIcon",
}

local function Header(text, right)
	return { kind = "header", text = text, right = right }
end

local function Note(text)
	return { kind = "text", text = text, font = "GameFontDisable" }
end

local function Money(copper)
	return Views.MoneyText(copper)
end

------------------------------------------------------------------------
-- What it makes
------------------------------------------------------------------------

local function SpellEnter(entry, row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	ns.ownTooltip = true
	if not pcall(GameTooltip.SetSpellByID, GameTooltip, entry.spell) then
		GameTooltip:AddLine(Views.SpellName(entry.spell), 1, 0.82, 0)
	end
	GameTooltip:Show()
end

local function SpellClick(entry)
	local link = GetSpellLink and GetSpellLink(entry.spell)
		or (C_Spell and C_Spell.GetSpellLink and C_Spell.GetSpellLink(entry.spell))
	if link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
		ChatEdit_InsertLink(link)
	end
end

-- An item's cell across the page (not one of a grid's), without the small icon of its other half
-- (that one is this page), the auction house's price at its right.
local function WideItem(id)
	local entry = Views.ItemEntry(id)
	entry.cell, entry.band, entry.second = nil, true, nil
	entry.right = nil
	local price = ns.Prices.Auction(id)
	if price then
		entry.right = Money(price)
	end
	return entry
end

local function Product(recipe, prof, entries)
	entries[#entries + 1] = Header(L["Creates"])
	if recipe.i then
		entries[#entries + 1] = WideItem(recipe.i)
	else
		local slot = recipe.e and _G[recipe.e]
		entries[#entries + 1] = {
			spell = recipe.s,
			band = true,
			icon = Views.SpellIcon(recipe.s),
			text = Views.SpellName(recipe.s),
			textColor = { 0.4, 0.8, 1 },
			sub = type(slot) == "string" and slot ~= "" and L["An enchantment: %s"]:format(slot) or L["An enchantment"],
			onEnter = SpellEnter,
			onClick = SpellClick,
		}
	end
	local stats = Views.StatsText(recipe)
	if stats then
		entries[#entries + 1] = { text = L["Raises: %s"]:format(stats), font = "GameFontHighlightSmall" }
	end
	if recipe.set then
		entries[#entries + 1] = { text = L["A piece of: %s"]:format(Views.SetName(recipe.set)), font = "GameFontHighlightSmall" }
	end
	entries[#entries + 1] = { text = L["%s: %s"]:format(ns.SkillName(prof), Views.SkillColors(recipe)), font = "GameFontHighlightSmall" }
end

------------------------------------------------------------------------
-- Reagents
------------------------------------------------------------------------

local function ReagentEnter(entry, row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	ns.ownTooltip = true
	if not pcall(GameTooltip.SetItemByID, GameTooltip, entry.item) then
		GameTooltip:AddLine(ns.ItemName(entry.item))
	end
	local prices = ns.Prices.All(entry.item)
	GameTooltip:AddLine(" ")
	if #prices == 0 then
		GameTooltip:AddLine(L["No price known"], 0.7, 0.7, 0.7)
	end
	for _, price in ipairs(prices) do
		local age = price[3] and (price[3] < 1 and L["today"] or L["%d d. ago"]:format(price[3])) or nil
		GameTooltip:AddDoubleLine(price[1] .. (age and (" (" .. age .. ")") or ""), Money(price[2]), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	if entry.made then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L["Made by %s (%d)"]:format(ns.SkillName(entry.made.prof), entry.made.recipe.k or 0), 1, 1, 1)
		GameTooltip:AddLine(L["Click: its recipe / Shift-click: link it"], 0.5, 0.5, 0.5, true)
	else
		GameTooltip:AddLine(L["Shift-click: link it / Ctrl-click: try it on"], 0.5, 0.5, 0.5)
	end
	GameTooltip:Show()
end

local function ReagentClick(entry, button)
	if ns.ItemClick(entry.item) then
		return
	end
	if button == "LeftButton" and entry.made and ns.Browser then
		ns.Browser:ShowRecipe(entry.made.recipe, entry.made.prof)
	end
end

-- The reagents' rows: count × the price of one, where that's from, and what they come to; then
-- their sum, and against it what the item fetches. Returns the sum and the reagents with no price.
local function Reagents(recipe, entries)
	local re = recipe.re or {}
	local rows, total, missing = {}, 0, {}
	for i = 1, #re, 2 do
		local id, count = re[i], re[i + 1]
		local name, quality, icon = ns.Item(id)
		local r, g, b = ns.QualityColor(quality)
		local price, kind, from, age = ns.Prices.Reagent(id)
		local made = Views.MadeBy(id)
		local entry = {
			item = id,
			band = true,
			icon = icon,
			quality = quality,
			text = name,
			textColor = { r, g, b },
			made = made and made[1] or nil,
			tag = made and L["crafted"] or nil,
			onEnter = ReagentEnter,
			onClick = ReagentClick,
		}
		if price then
			entry.sub = L["%d × %s / %s"]:format(count, Money(price), ns.Prices.SourceText(kind, from, age))
			entry.right = Money(price * count)
			total = total + price * count
		else
			entry.sub = L["%d × no price known"]:format(count)
			entry.right = "—"
			entry.rightColor = GREY
			missing[#missing + 1] = name
		end
		rows[#rows + 1] = entry
	end
	entries[#entries + 1] = Header(L["Reagents"], #rows > 0 and (#missing == 0 and Money(total) or (Money(total) .. " +?")) or nil)
	if #rows == 0 then
		entries[#entries + 1] = Note(L["It needs no reagents."])
		return total, missing
	end
	for _, row in ipairs(rows) do
		entries[#entries + 1] = row
	end
	entries[#entries + 1] = {
		text = #missing == 0 and L["The reagents in all"] or L["The reagents with a price"],
		font = "GameFontNormal",
		right = Money(total),
	}
	if recipe.i then
		local sale, from = ns.Prices.Auction(recipe.i)
		if sale then
			entries[#entries + 1] = { text = L["What it fetches (%s)"]:format(from), font = "GameFontNormal", right = Money(sale) }
			if #missing == 0 then
				local gain = sale - total
				entries[#entries + 1] = {
					text = gain >= 0 and L["Profit"] or L["Loss"],
					font = "GameFontNormal",
					right = Money(math.abs(gain)),
					rightColor = gain >= 0 and GREEN or RED,
				}
			end
		end
	end
	if #missing > 0 then
		local addons = ns.Prices.Addons()
		entries[#entries + 1] = Note(L["No price for %s."]:format(table.concat(missing, ", ")) .. " "
			.. (addons and L["%s has no price for them yet: look them up at the auction house with it."]:format(addons)
				or L["Prices come from Auctionator or MasterCrafter Forever: neither is on."]))
	end
	return total, missing
end

------------------------------------------------------------------------
-- How it's learnt
------------------------------------------------------------------------

local function SourceEnter(entry, row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	ns.ownTooltip = true
	GameTooltip:AddLine(entry.text, 1, 0.82, 0, true)
	if entry.place then
		GameTooltip:AddLine(entry.place, 1, 1, 1, true)
	end
	if entry.uiMap then
		GameTooltip:AddLine(L["Click: waypoint"], 0.5, 0.5, 0.5)
	end
	GameTooltip:Show()
end

local function SourceClick(entry)
	if entry.uiMap then
		ns.Waypoint(entry.uiMap, entry.x, entry.y, entry.name)
	end
end

-- A row for where the recipe item comes from: what (sold, a quest's reward, dropped, in a chest)
-- and where, the chance at the right; a click puts a waypoint there.
local function SourceEntry(source)
	local kind = source[1]
	local entry = { band = true, icon = ICONS[kind], onEnter = SourceEnter, onClick = SourceClick }
	local ref = Views.OriginRef(source)
	if ref then
		local name, uiMap, x, y = ns.Place(ref)
		entry.name, entry.uiMap, entry.x, entry.y = name, uiMap, x, y
		entry.place = ns.PlaceText(ref)
	end
	if kind == "v" then
		entry.text = L["Sold by %s"]:format(entry.name)
	elseif kind == "q" then
		entry.text = L["Quest: %s"]:format(ns.QuestTitle(source[2]))
		local quest = ns.Quests[source[2]]
		entry.place = entry.place and L["From %s"]:format(entry.place)
		entry.right = quest and quest.l and quest.l > 0 and L["Level %d"]:format(quest.l) or nil
	elseif kind == "d" then
		entry.text = L["Dropped by %s"]:format(entry.name)
	elseif kind == "o" then
		entry.text = L["In %s"]:format(entry.name)
	elseif kind == "w" then
		entry.text = L["Dropped by %d creatures in all"]:format(source[2])
		entry.place = L["A world drop: the ones above drop it most often"]
	end
	if kind == "d" or kind == "o" then
		entry.right = ns.ChanceText(source[3])
	end
	entry.sub = entry.place or L["Where it is isn't known"]
	return entry
end

local function Learning(recipe, prof, entries)
	entries[#entries + 1] = Header(L["How it's learnt"])
	if recipe.r then
		entries[#entries + 1] = WideItem(recipe.r)
		local sources = ns.RecipeSources[recipe.r]
		for _, source in ipairs(sources or {}) do
			entries[#entries + 1] = SourceEntry(source)
		end
		if not sources and not recipe.t then
			entries[#entries + 1] = Note(L["Where this recipe comes from isn't known: no vendor, quest or loot in WoW Forever's data (EG Link, pfQuest, forever-db) has it."])
		end
	end
	if recipe.t then
		entries[#entries + 1] = {
			band = true,
			icon = ICONS.trainer,
			text = L["A trainer teaches it"],
			sub = L["%s (%d)"]:format(ns.SkillName(prof), recipe.k or 0),
		}
	elseif recipe.a then
		entries[#entries + 1] = {
			band = true,
			icon = prof.icon,
			text = L["Learnt with the skill"],
			sub = L["%s (%d)"]:format(ns.SkillName(prof), recipe.k or 0),
		}
	elseif not recipe.r then
		entries[#entries + 1] = Note(L["How this recipe is learnt isn't known."])
	end
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------

-- title, info and entries of a recipe's page; back = { text, go }: the row that returns to the
-- page under it.
function Views.RecipePage(recipe, prof, back)
	local entries = {}
	if back then
		entries[#entries + 1] = {
			text = "« " .. L["Back: %s"]:format(back.text or ""),
			font = "GameFontNormal",
			onClick = back.go,
		}
	end
	Product(recipe, prof, entries)
	Reagents(recipe, entries)
	Learning(recipe, prof, entries)
	local info = L["%s (%d)"]:format(ns.SkillName(prof), recipe.k or 0)
	local addons = ns.Prices.Addons()
	info = info .. "  /  " .. (addons and L["Prices: %s"]:format(addons) or L["Prices: vendors only (no Auctionator or MasterCrafter)"])
	return Views.SpellName(recipe.s), info, entries
end
