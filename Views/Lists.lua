-- What the browser's tabs list. Each tab is a provider:
--   label           the tab's name
--   instances       the tab lists dungeons or raids (the browser shows them in an InstanceView)
--   Nav(filter, open)
--                   the entries of the list on the left; each has key (what it opens) and text.
--                   An entry with branch has sub-sections, listed under it when it's the one open.
--   Resolve(key, hint)
--                   (the tabs with sub-sections) the page a key opens: a sub-section's own key, or
--                   for an entry with sub-sections the first of them (the one hint is in: a recipe,
--                   an item), and the entry it's under; nil for a key the tab doesn't have
--   Content(key, filter, state, refresh)
--                   title, info and the entries of what that key opens (the other tabs)
-- state is a table the browser keeps per tab (open quest chains); refresh() redraws.

local _, ns = ...
local L = ns.L
local Widgets = ns.Widgets
local Views = ns.Views

local Providers = {}
ns.Providers = Providers

local GREY = { 0.6, 0.6, 0.6 }

local function InstanceKey(inst)
	return inst.map .. ":" .. inst.name
end
ns.InstanceKey = InstanceKey

function ns.InstanceByKey(key)
	for _, inst in ipairs(ns.Instances) do
		if InstanceKey(inst) == key then
			return inst
		end
	end
end

local function Header(text, right)
	return { kind = "header", text = text, right = right }
end

local function Note(text)
	return { kind = "text", text = text, font = "GameFontDisable" }
end

-- A creature's row: its name and where it is; right-click puts a waypoint on it.
local function NPCEntry(id, extra)
	local ref = "n" .. id
	local name, uiMap, x, y = ns.Place(ref)
	local entry = {
		text = name,
		sub = ns.MapName(uiMap) and ns.PlaceText(ref):gsub("^.- — ", "") or L["Where it is isn't known"],
		icon = "Interface\\Icons\\INV_Misc_Bag_10",
		onEnter = function(_, row)
			GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
			GameTooltip:AddLine(name, 1, 0.82, 0)
			GameTooltip:AddLine(ns.PlaceText(ref), 1, 1, 1, true)
			if uiMap then
				GameTooltip:AddLine(L["Click: waypoint"], 0.5, 0.5, 0.5)
			end
			GameTooltip:Show()
		end,
		onClick = function()
			if uiMap then
				ns.Waypoint(uiMap, x, y, name)
			end
		end,
	}
	if extra then
		for key, value in pairs(extra) do
			entry[key] = value
		end
	end
	return entry
end
ns.Views.NPCEntry = NPCEntry

------------------------------------------------------------------------
-- Dungeons and raids
------------------------------------------------------------------------

-- How a dungeon's levels sit with the player's: "fit" (from its lowest to its highest), "soon" (up to
-- 4 levels short of it), "high" (more), "low" (past it); nil for the world's bosses.
local SOON = 4
local function LevelFit(inst, level)
	if inst.world or not inst.min then
		return nil
	end
	level = level or UnitLevel("player") or 0
	if level < inst.min then
		return level + SOON >= inst.min and "soon" or "high"
	elseif level > inst.max then
		return "low"
	end
	return "fit"
end
ns.InstanceLevelFit = LevelFit

-- (its levels' colour: green for the player's level, orange a few short, red far short, grey past)
local FIT_COLORS = {
	fit = { 0.25, 1, 0.25 },
	soon = { 1, 0.5, 0.25 },
	high = { 1, 0.2, 0.2 },
	low = { 0.5, 0.5, 0.5 },
}
Views.FIT_COLORS = FIT_COLORS

local function LevelText(min, max, world)
	if world then
		return ""
	elseif min == max then
		return tostring(max)
	end
	return min .. "–" .. max
end

-- A name's words.
local function Words(s)
	local t = {}
	for w in s:gmatch("%S+") do
		t[#t + 1] = w
	end
	return t
end

-- A name with its first letter a capital (string.upper only knows the Latin letters).
local CAPITALS = {}
do
	local lower = "абвгдеёжзийклмнопрстуфхцчшщъыьэюя"
	local upper = "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ"
	local letter = "[%z\1-\127\194-\244][\128-\191]*"
	local caps = {}
	for c in upper:gmatch(letter) do
		caps[#caps + 1] = c
	end
	local i = 0
	for c in lower:gmatch(letter) do
		i = i + 1
		CAPITALS[c] = caps[i]
	end
end
local function Capital(s)
	local first, rest = s:match("^([%z\1-\127\194-\244][\128-\191]*)(.*)$")
	if not first then
		return s
	end
	return (CAPITALS[first] or first:upper()) .. rest
end

-- The words all of names share at their start (fromEnd: at their end): how many.
local function SharedWords(lists, fromEnd)
	local n = 0
	while true do
		local word
		for _, w in ipairs(lists) do
			local k = fromEnd and #w - n or n + 1
			if k < 1 or k > #w then
				return n
			end
			if word == nil then
				word = w[k]
			elseif w[k] ~= word then
				return n
			end
		end
		n = n + 1
	end
end

-- (the dashes and brackets around a part of a name; the long dashes as whole letters: a character
-- class takes their bytes one by one, and those are inside the Cyrillic letters too)
local function Trim(s)
	s = s:gsub("^[%s%-:(]+", ""):gsub("[%s%-:)]+$", "")
	s = s:gsub("^–%s*", ""):gsub("^—%s*", ""):gsub("%s*–$", ""):gsub("%s*—$", "")
	return s
end

-- What tells each wing of a dungeon from the others: its name less the words they all share at the
-- start, else at the end, without the dash or brackets ("Graveyard", "East", "Lower"); and the
-- dungeon's own name: the game's for its map, else the words they share.
local function WingNames(map, names)
	local lists = {}
	for i, name in ipairs(names) do
		lists[i] = Words(name)
	end
	local front = SharedWords(lists, false)
	local back = front == 0 and SharedWords(lists, true) or 0
	-- (a common noun the shared end starts with stays with the wing: "Нижняя часть", not "Нижняя")
	local first = back > 1 and lists[1][#lists[1] - back + 1]
	local letter = first and first:match("^[%z\1-\127\194-\244][\128-\191]*")
	if letter and (CAPITALS[letter] or letter:match("^%l$")) then
		back = back - 1
	end
	local wings = {}
	for i, w in ipairs(lists) do
		local part = Trim(table.concat(w, " ", front + 1, #w - back))
		wings[i] = part ~= "" and Capital(part) or names[i]
	end
	local own
	if GetRealZoneText then
		local ok, zone = pcall(GetRealZoneText, map)
		if ok and type(zone) == "string" and zone ~= "" then
			own = zone
			for _, name in ipairs(names) do
				if name == zone then
					own = nil
				end
			end
		end
	end
	if not own then
		local w = lists[1]
		own = Capital(Trim(front > 0 and table.concat(w, " ", 1, front) or table.concat(w, " ", #w - back + 1, #w)))
		if own == "" then
			own = names[1]
		end
	end
	return own, wings
end

local function InstanceEntry(inst, level, text, indent)
	local fit = LevelFit(inst, level)
	return { key = InstanceKey(inst), text = text or ns.InstanceName(inst), inst = inst,
		right = LevelText(inst.min, inst.max, inst.world), level = fit, fit = fit == "fit",
		rightColor = FIT_COLORS[fit], indent = indent, wrap = true, wrapRoom = 56 }
end

-- The dungeons (raids) by their lowest level; the wings of one dungeon (one map: Scarlet Monastery's
-- four, Dire Maul's three, Blackrock Spire's two) together under its name where the first of them
-- comes, each by what tells it from the others. A long name takes two lines.
local function InstanceNav(raids)
	return function(filter)
		local entries = {}
		local level = UnitLevel("player")
		local shown, wingsOf = {}, {}
		for _, inst in ipairs(ns.Instances) do
			if (inst.raid and true or false) == raids and Widgets.Matches(filter, ns.InstanceName(inst), inst.name) then
				shown[#shown + 1] = inst
				local wings = wingsOf[inst.map] or {}
				wingsOf[inst.map] = wings
				wings[#wings + 1] = inst
			end
		end
		local done = {}
		for _, inst in ipairs(shown) do
			local wings = wingsOf[inst.map]
			if #wings > 1 and not inst.world then
				if not done[inst.map] then
					done[inst.map] = true
					local names, low, high = {}, math.huge, 0
					for i, w in ipairs(wings) do
						names[i] = ns.InstanceName(w)
						low, high = math.min(low, w.min or low), math.max(high, w.max or 0)
					end
					local own, short = WingNames(inst.map, names)
					local fit = LevelFit({ min = low, max = high }, level)
					entries[#entries + 1] = { kind = "header", text = own, right = LevelText(low, high),
						rightColor = FIT_COLORS[fit], wing = inst.map }
					for i, w in ipairs(wings) do
						entries[#entries + 1] = InstanceEntry(w, level, short[i], 1)
					end
				end
			else
				entries[#entries + 1] = InstanceEntry(inst, level)
			end
		end
		return entries
	end
end
ns.WingNames = WingNames

Providers.dungeons = { label = L["Dungeons"], instances = true, Nav = InstanceNav(false) }
Providers.raids = { label = L["Raids"], instances = true, Nav = InstanceNav(true) }

------------------------------------------------------------------------
-- Sub-sections: what a profession makes and a faction sells, by slot or category
------------------------------------------------------------------------

-- The slots in the character window's order, the weapons, then the bags: the sub-section's key,
-- its name in English (when the game has none), and the inventory types in it, the first one's
-- name the game's for the sub-section ("Chest" for chests and robes alike).
local SLOTS = {
	{ "head", "Head", "INVTYPE_HEAD" },
	{ "neck", "Neck", "INVTYPE_NECK" },
	{ "shoulder", "Shoulder", "INVTYPE_SHOULDER" },
	{ "back", "Back", "INVTYPE_CLOAK" },
	{ "chest", "Chest", "INVTYPE_CHEST", "INVTYPE_ROBE" },
	{ "shirt", "Shirt", "INVTYPE_BODY" },
	{ "tabard", "Tabard", "INVTYPE_TABARD" },
	{ "wrist", "Wrist", "INVTYPE_WRIST" },
	{ "hands", "Hands", "INVTYPE_HAND" },
	{ "waist", "Waist", "INVTYPE_WAIST" },
	{ "legs", "Legs", "INVTYPE_LEGS" },
	{ "feet", "Feet", "INVTYPE_FEET" },
	{ "finger", "Finger", "INVTYPE_FINGER" },
	{ "trinket", "Trinket", "INVTYPE_TRINKET" },
	-- (enchantments for any weapon; the game's word is WEAPON)
	{ "weapon", "Weapons", "WEAPON" },
	{ "onehand", "One-Hand", "INVTYPE_WEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPONOFFHAND" },
	{ "twohand", "Two-Hand", "INVTYPE_2HWEAPON" },
	{ "offhand", "Off Hand", "INVTYPE_SHIELD", "INVTYPE_HOLDABLE" },
	{ "ranged", "Ranged", "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN" },
	{ "relic", "Relic", "INVTYPE_RELIC" },
	{ "ammo", "Ammo", "INVTYPE_AMMO" },
	{ "bag", "Bag", "INVTYPE_BAG", "INVTYPE_QUIVER" },
}
local SLOT = {}       -- [key] = { order, its SLOTS line }
local SLOT_OF = {}    -- [inventory type] = key
for i, def in ipairs(SLOTS) do
	SLOT[def[1]] = { i, def }
	for j = 3, #def do
		SLOT_OF[def[j]] = SLOT_OF[def[j]] or def[1]
	end
end
SLOT_OF.WEAPON = nil
-- (an enchantment's slot, the data's e: INVTYPE_WEAPON there is any weapon)
local ENCHANT_SLOT = setmetatable({ INVTYPE_WEAPON = "weapon" }, { __index = SLOT_OF })

-- What isn't worn, by its class and subclass ("c7.6": Trade Goods, Leather), after the slots:
-- materials (trade goods, reagents, gems), consumables, the rest (pets, mounts, holiday), recipes.
local CLASS_ORDER = { [7] = 1, [5] = 2, [3] = 3, [0] = 4, [15] = 5, [9] = 6 }
-- (the client's old explosives and devices, with the new ones)
local SAME_AS = { ["7.2"] = "0.0", ["7.3"] = "0.14" }
-- (the game's own "Other"s and junk: all in one Other, last)
local OTHER = { ["0.8"] = true, ["7.0"] = true, ["7.11"] = true, ["15.0"] = true, ["15.4"] = true }
local OTHER_ORDER = 9999

local GetItemSubClassInfo = (C_Item and C_Item.GetItemSubClassInfo) or _G.GetItemSubClassInfo

local function GameText(name, english)
	local text = _G[name]
	if type(text) == "string" and text ~= "" then
		return text
	end
	return L[english]
end

-- The sub-section an item goes in: a slot's key ("chest"), a class's ("c7.6") or "other".
local function ItemSection(id)
	local classID, subClassID, equipLoc = ns.ItemClass(id)
	local slot = equipLoc and SLOT_OF[equipLoc]
	if slot then
		return slot
	elseif classID == 1 or classID == 11 then
		return "bag"
	elseif classID == 6 then
		return "ammo"
	elseif classID and subClassID and CLASS_ORDER[classID] then
		local key = classID .. "." .. subClassID
		key = SAME_AS[key] or key
		if not OTHER[key] then
			return "c" .. key
		end
	end
	return "other"
end
Views.ItemSection = ItemSection

-- A recipe's: what it makes, or the slot the enchantment goes on.
local function RecipeSection(recipe)
	if recipe.i then
		return ItemSection(recipe.i)
	end
	return recipe.e and ENCHANT_SLOT[recipe.e] or "other"
end
Views.RecipeSection = RecipeSection

-- A sub-section: its key, place in the order, name (the game's), and the title of its page.
-- item: one of its items, for the name when the game has none for its class.
local function NewSection(key, item)
	local section = { key = key, count = 0, things = {} }
	local slot = SLOT[key]
	local classID, subClassID = key:match("^c(%d+)%.(%d+)$")
	classID, subClassID = tonumber(classID), tonumber(subClassID)
	if slot then
		section.order = slot[1]
		section.label = GameText(slot[2][3], slot[2][2])
		section.slot = true
	elseif classID then
		section.order = 100 + CLASS_ORDER[classID] * 100 + subClassID
		section.label = GetItemSubClassInfo and GetItemSubClassInfo(classID, subClassID)
		if type(section.label) ~= "string" or section.label == "" then
			-- (the item's subclass, as its tag says it)
			section.label = item and (ns.ItemSlot(item)) or L["Other"]
		end
		section.recipes = classID == 9
	else
		section.order = OTHER_ORDER
		section.label = L["Other"]
	end
	section.title = section.recipes and L["Recipes: %s"]:format(section.label) or section.label
	return section
end

-- Sub-sections of what's listed, in their order: { list = { section, ... }, byKey = { [key] = section } }.
-- Each section's things are what goes in it (what Add put there), in the order they came.
local function Sections()
	return { list = {}, byKey = {} }
end

local function Add(sections, key, icon, item)
	local section = sections.byKey[key]
	if not section then
		section = NewSection(key, item)
		section.icon = icon()
		sections.byKey[key] = section
		sections.list[#sections.list + 1] = section
	end
	section.count = section.count + 1
	return section
end

local function SortSections(sections)
	table.sort(sections.list, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.key < b.key
	end)
	return sections
end

-- "171:c0.1" → 171, "c0.1"; 171 → 171, nil
local function SplitKey(key)
	if type(key) == "number" then
		return key, nil
	end
	local id, sub = tostring(key):match("^(%d+):(.+)$")
	if id then
		return tonumber(id), sub
	end
	return tonumber(key), nil
end

-- Resolve (the providers' list above) for a tab whose entries have sub-sections: ByID(id) the
-- entry's data, SectionsOf(data) its sub-sections, HintSection(hint) the sub-section hint is in.
local function Resolver(ByID, SectionsOf, HintSection)
	return function(key, hint)
		local id, sub = SplitKey(key)
		local owner = id and ByID(id)
		if not owner then
			return nil
		end
		local sections = SectionsOf(owner)
		if #sections.list == 0 then
			return id
		end
		local section = (hint ~= nil and sections.byKey[HintSection(hint)]) or (sub and sections.byKey[sub]) or sections.list[1]
		return id .. ":" .. section.key, id
	end
end

-- The entries of an entry's sub-sections in the list on the left, under it.
local function SectionEntries(entries, id, sections, indent)
	for _, section in ipairs(sections.list) do
		entries[#entries + 1] = {
			key = id .. ":" .. section.key,
			text = section.label,
			icon = section.icon,
			right = tostring(section.count),
			indent = indent,
		}
	end
end

-- What a thing's gold tag says on its sub-section's page: not the sub-section's own name again.
-- kind: armour and weapons a profession makes show their kind instead (Leather, Mail, Daggers):
-- the cell has no other line for it.
local function SectionTag(tag, id, section, kind)
	if not section then
		return tag
	end
	if kind and section.slot and id then
		local classID, subClassID = ns.ItemClass(id)
		if classID == 2 or (classID == 4 and subClassID and subClassID >= 1 and subClassID <= 4) then
			return select(2, ns.ItemSlot(id))
		end
	end
	if tag == section.label then
		return nil
	end
	return tag
end

------------------------------------------------------------------------
-- Professions
------------------------------------------------------------------------

local TIERS = {
	{ 0, L["Apprentice"] }, { 75, L["Journeyman"] }, { 150, L["Expert"] }, { 225, L["Artisan"] }, { 300, L["Master"] },
}

local function TierOf(skill)
	local tier = 1
	for i, t in ipairs(TIERS) do
		if skill >= t[1] then
			tier = i
		end
	end
	return tier
end

-- How a recipe is learnt, in short: "Trainer", "Recipe: Name (vendor)", "With the skill".
local function RecipeSourceText(recipe)
	if recipe.t then
		return L["Trainer"]
	elseif recipe.r then
		local how = Views.OriginKind(recipe.r) or L["source unknown"]
		return L["Recipe: %s"]:format(ns.ItemName(recipe.r)) .. " (" .. how .. ")"
	elseif recipe.a then
		return L["With the skill"]
	end
	return nil
end

local function RecipeEnter(entry, row)
	local recipe = entry.recipe
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	ns.ownTooltip = true   -- (until the tooltip hides: Tooltip.lua)
	if recipe.i then
		pcall(GameTooltip.SetItemByID, GameTooltip, recipe.i)
	else
		pcall(GameTooltip.SetSpellByID, GameTooltip, recipe.s)
	end
	GameTooltip:AddLine(" ")
	Views.AddRecipeLines(GameTooltip, recipe, entry.prof)
	GameTooltip:AddLine(L["Click: reagents, prices and where it's learnt / Shift-click: link it / Right-click: waypoint to its recipe"], 0.5, 0.5, 0.5, true)
	GameTooltip:Show()
end

-- A waypoint to where the recipe item comes from: its first vendor, quest giver, creature or chest
-- whose place is known.
local function VendorWaypoint(recipe)
	for _, source in ipairs(recipe.r and ns.RecipeSources[recipe.r] or {}) do
		local ref = Views.OriginRef(source)
		if ref then
			local name, uiMap, x, y = ns.Place(ref)
			if uiMap then
				ns.Waypoint(uiMap, x, y, name)
				return true
			end
		end
	end
	return false
end
Views.RecipeWaypoint = VendorWaypoint

-- (the recipe item at a recipe's right end: its tooltip with where it comes from)
local function RecipeItemEnter(entry, button)
	local item = entry.recipe.r
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	ns.ownTooltip = true
	if not pcall(GameTooltip.SetItemByID, GameTooltip, item) then
		GameTooltip:AddLine(ns.ItemName(item))
	end
	local lines = Views.RecipeSourceLines(item)
	if #lines > 0 then
		GameTooltip:AddLine(" ")
		for _, line in ipairs(lines) do
			GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true)
		end
	end
	GameTooltip:AddLine(L["Shift-click: link it / Right-click: waypoint to where it comes from"], 0.5, 0.5, 0.5, true)
	GameTooltip:Show()
end

local function RecipeItemClick(entry, button)
	if button == "RightButton" then
		VendorWaypoint(entry.recipe)
		return
	end
	ns.ItemClick(entry.recipe.r)
end

-- A recipe clicked: its own page (reagents, prices, where it's learnt); shift- and ctrl-clicks
-- link it and try it on, a right-click puts a waypoint where its recipe comes from.
local function RecipeClick(entry, button)
	local recipe = entry.recipe
	if button == "RightButton" then
		VendorWaypoint(recipe)
		return
	end
	local item = recipe.i or recipe.r
	if item and ns.ItemClick(item) then
		return
	end
	if ns.Browser then
		ns.Browser:ShowRecipe(recipe, entry.prof)
	end
end

local function ProfessionByID(id)
	for _, prof in ipairs(ns.Professions) do
		if prof.id == id then
			return prof
		end
	end
end

-- A profession's sub-sections: what its recipes make, by slot or category, and first the sets its
-- pieces of gear make up, if any: that one (extra) holds recipes the others hold too (built once).
local professionSections = {}
local function ProfessionSections(prof)
	local sections = professionSections[prof]
	if not sections then
		sections = Sections()
		local pieces = {}
		for _, recipe in ipairs(prof.recipes) do
			local section = Add(sections, RecipeSection(recipe), function()
				return recipe.i and select(3, ns.Item(recipe.i)) or Views.SpellIcon(recipe.s)
			end, recipe.i)
			section.things[#section.things + 1] = recipe
			pieces[#pieces + 1] = recipe.set and recipe or nil
		end
		if #pieces > 0 then
			local section = { key = "sets", order = 0, label = L["Sets"], title = L["Sets"], count = #pieces, things = pieces, extra = true }
			section.icon = select(3, ns.Item(pieces[#pieces].i))
			sections.byKey.sets = section
			sections.list[#sections.list + 1] = section
		end
		professionSections[prof] = SortSections(sections)
	end
	return sections
end
Views.ProfessionSections = ProfessionSections

-- A recipe's cell, as NeedRoll's recipe page in short: what it makes, from what, how it's learnt;
-- the recipe item at its right end. section: the sub-section it's on.
local function RecipeEntry(prof, recipe, section, name, quality)
	local r, g, b = ns.QualityColor(quality)
	local entry = {
		recipe = recipe,
		prof = prof,
		item = recipe.i,
		cell = true,
		icon = recipe.i and select(3, ns.Item(recipe.i)) or Views.SpellIcon(recipe.s),
		quality = quality,
		text = name,
		textColor = { r, g, b },
		-- (what it makes, as Master Crafter sorts it: "Hands", "Potion"; on its sub-section's page
		-- the kind of armour or weapon)
		tag = recipe.i and SectionTag((ns.ItemSlot(recipe.i)), recipe.i, section, true) or nil,
		sub = Views.MaterialsText(recipe),
		sub2 = RecipeSourceText(recipe) or "",
		right = Views.SkillColors(recipe),
		onEnter = RecipeEnter,
		onClick = RecipeClick,
	}
	if recipe.r then
		local _, rq, ricon = ns.Item(recipe.r)
		entry.second = { icon = ricon, quality = rq, onEnter = RecipeItemEnter, onClick = RecipeItemClick }
	end
	return entry
end

-- The recipes a page shows (its filter and the quality filter), each { recipe, name, quality }.
local function ShownRecipes(recipes, filter)
	local shown = {}
	for _, recipe in ipairs(recipes) do
		local name = Views.SpellName(recipe.s)
		local quality = recipe.i and ns.Quality(recipe.i) or 1
		if quality >= (ns.db.minQuality or 0) and Widgets.Matches(filter, name, recipe.i and ns.ItemName(recipe.i), recipe.i and ns.ItemNames[recipe.i]) then
			shown[#shown + 1] = { recipe, name, quality }
		end
	end
	return shown
end

-- The groups a recipe is under on its page: on the Sets page its set; elsewhere a bag's slots, else
-- what it's made to raise (the data's st, its first sm when not all: a piece of gear's biggest stats,
-- a meal's buff; two of them, under both), else Other.
local function RecipeGroups(recipe, section)
	if section and section.key == "sets" then
		return { "set" .. recipe.set }
	elseif recipe.sl then
		return { "slots" .. recipe.sl }
	elseif not recipe.st then
		return { "other" }
	end
	local keys = {}
	for i = 1, recipe.sm or #recipe.st do
		keys[i] = recipe.st[i]
	end
	return keys
end
Views.RecipeGroups = RecipeGroups

-- A group's header and its place among the others: bags by their slots, then the stats in the
-- order of STATS, Other last (sets: their recipes' skill, the page sorts those).
local function GroupLabel(key)
	local set = key:match("^set(%d+)$")
	if set then
		return Views.SetName(tonumber(set)), 0
	end
	local slots = key:match("^slots(%d+)$")
	if slots then
		return L["%d slots"]:format(tonumber(slots)), tonumber(slots) - 1000
	end
	return Views.StatLabel(key)
end
Views.GroupLabel = GroupLabel

-- (a set's pieces from head to feet, then weapons: in the order of their sub-sections)
local function PieceOrder(prof)
	local byKey = ProfessionSections(prof).byKey
	return function(a, b)
		local oa, ob = byKey[RecipeSection(a[1])].order, byKey[RecipeSection(b[1])].order
		if oa ~= ob then
			return oa < ob
		end
		return a[1].s < b[1].s
	end
end

-- The recipes' cells under their groups (RecipeGroups), in skill order within each; the sets by
-- the skill their first piece needs, a set's pieces by slot. False when it would be one group but
-- a set (the page goes by skill instead): a page of reagents, of explosives.
local function GroupEntries(prof, shown, section, entries)
	local groups, keys = {}, {}
	local bySet = section and section.key == "sets"
	for _, s in ipairs(shown) do
		for _, key in ipairs(RecipeGroups(s[1], section)) do
			local group = groups[key]
			if not group then
				local label, order = GroupLabel(key)
				group = { label = label, order = bySet and (s[1].k or 0) or order }
				groups[key] = group
				keys[#keys + 1] = key
			end
			group[#group + 1] = s
		end
	end
	if #keys < (bySet and 1 or 2) then
		return false
	end
	table.sort(keys, function(a, b)
		local ga, gb = groups[a], groups[b]
		if ga.order ~= gb.order then
			return ga.order < gb.order
		end
		return ga.label < gb.label
	end)
	for _, key in ipairs(keys) do
		local group = groups[key]
		if bySet then
			table.sort(group, PieceOrder(prof))
		end
		entries[#entries + 1] = Header(group.label, tostring(#group))
		for _, s in ipairs(group) do
			entries[#entries + 1] = RecipeEntry(prof, s[1], section, s[2], s[3])
		end
	end
	return true
end

-- The recipes' cells under their groups, or (when that's one group) under their skill ranks
-- (Apprentice ... Master). section: the sub-section they're on (their tags then don't say its
-- name). Returns how many recipes.
local function RecipeEntries(prof, recipes, filter, section, entries)
	local shown = ShownRecipes(recipes, filter)
	if GroupEntries(prof, shown, section, entries) then
		return #shown
	end
	local tier
	for _, s in ipairs(shown) do
		local t = TierOf(s[1].k or 0)
		if t ~= tier then
			tier = t
			entries[#entries + 1] = Header(TIERS[t][2], TIERS[t][1] > 0 and (TIERS[t][1] .. "+") or nil)
		end
		entries[#entries + 1] = RecipeEntry(prof, s[1], section, s[2], s[3])
	end
	return #shown
end

-- Armour of more than one kind on a slot's page (Leatherworking's leather and mail, Blacksmithing's
-- mail and plate): each kind down its own column, cloth to plate left to right (Widgets.List lays
-- them out, when the width holds them all). The cells' col and cols.
local ARMOUR = { [1] = true, [2] = true, [3] = true, [4] = true }   -- (cloth, leather, mail, plate)
local function ArmourColumns(entries)
	local kindOf, kinds, seen = {}, {}, {}
	for _, entry in ipairs(entries) do
		if entry.cell and entry.item then
			local class, sub = ns.ItemClass(entry.item)
			if class == 4 and ARMOUR[sub] then
				kindOf[entry] = sub
				if not seen[sub] then
					seen[sub] = true
					kinds[#kinds + 1] = sub
				end
			end
		end
	end
	if #kinds < 2 then
		return 0
	end
	table.sort(kinds)
	local column = {}
	for i, sub in ipairs(kinds) do
		column[sub] = i
	end
	for entry, sub in pairs(kindOf) do
		entry.col, entry.cols = column[sub], #kinds
	end
	return #kinds
end
Views.ArmourColumns = ArmourColumns

Providers.professions = {
	label = L["Professions"],
	-- (a profession, and under it what it makes, a sub-section each: armour by slot, weapons, bags,
	-- materials, potions...)
	Nav = function(filter, open)
		local entries = {}
		for _, prof in ipairs(ns.Professions) do
			if Widgets.Matches(filter, ns.SkillName(prof), prof.name) then
				entries[#entries + 1] = { key = prof.id, branch = true, text = ns.SkillName(prof), icon = prof.icon, right = tostring(#prof.recipes) }
				if open == prof.id then
					SectionEntries(entries, prof.id, ProfessionSections(prof), 2)
				end
			end
		end
		return entries
	end,
	Resolve = Resolver(ProfessionByID, ProfessionSections, function(recipe)
		return type(recipe) == "table" and RecipeSection(recipe) or nil
	end),
	Content = function(key, filter)
		local id, sub = SplitKey(key)
		local prof = id and ProfessionByID(id)
		if not prof then
			return "", "", {}
		end
		local section = sub and ProfessionSections(prof).byKey[sub]
		local entries = {}
		if RecipeEntries(prof, section and section.things or prof.recipes, filter, section, entries) == 0 then
			entries[#entries + 1] = Note(L["Nothing here matches."])
		end
		entries = Views.Regroup(entries)
		-- (a slot's page: its kinds of armour each in a column; not the Sets page, a set all of a kind)
		if section and section.key ~= "sets" then
			ArmourColumns(entries)
		end
		if section then
			return ns.SkillName(prof) .. " — " .. section.title, L["%d of %d recipes"]:format(section.count, #prof.recipes), entries
		end
		return ns.SkillName(prof), L["%d recipes"]:format(#prof.recipes), entries
	end,
}

------------------------------------------------------------------------
-- Factions
------------------------------------------------------------------------

-- The items under the standing each needs; items: { standing, item, ... } (the faction's, or one
-- sub-section's: section, whose name their tags then don't say).
local function StandingEntries(entries, faction, filter, items, section)
	local standing, count = nil, 0
	local mine = ns.Standing(faction.id)
	items = items or faction.items
	for i = 1, #items, 2 do
		local need, id = items[i], items[i + 1]
		if Views.ItemShown(id, filter) then
			if need ~= standing then
				standing = need
				local label = ns.StandingName(need)
				if mine and mine >= need then
					label = label .. "  |TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
				end
				entries[#entries + 1] = Header(label)
			end
			local entry = Views.ItemEntry(id, nil, { iconGrey = mine ~= nil and mine < need })
			entry.tag = SectionTag(entry.tag, id, section)
			entries[#entries + 1] = entry
			count = count + 1
		end
	end
	return count
end

local function FactionByID(id)
	for _, faction in ipairs(ns.Factions) do
		if faction.id == id then
			return faction
		end
	end
end

-- A faction's sub-sections: what it sells, by slot or category (built once); their things are
-- { standing, item, ... } as the faction's items.
local factionSections = {}
local function FactionSections(faction)
	local sections = factionSections[faction]
	if not sections then
		sections = Sections()
		for i = 1, #faction.items, 2 do
			local id = faction.items[i + 1]
			local section = Add(sections, ItemSection(id), function()
				return (select(3, ns.Item(id)))
			end, id)
			section.things[#section.things + 1] = faction.items[i]
			section.things[#section.things + 1] = id
		end
		factionSections[faction] = SortSections(sections)
	end
	return sections
end
Views.FactionSections = FactionSections

Providers.factions = {
	label = L["Factions"],
	-- (the factions under their groups, and under a faction what it sells, a sub-section each)
	Nav = function(filter, open)
		local groups, order = {}, {}
		for _, faction in ipairs(ns.Factions) do
			local name = ns.FactionName(faction.id, faction.name)
			if ns.FactionForMe(faction) and Widgets.Matches(filter, name, faction.name) then
				local group = ns.FactionGroups[faction.parent] and faction.parent or 0
				if not groups[group] then
					groups[group] = {}
					order[#order + 1] = group
				end
				local mine = ns.Standing(faction.id)
				table.insert(groups[group], { key = faction.id, branch = true, faction = faction, text = name, right = mine and ns.StandingName(mine) or nil, indent = 1 })
			end
		end
		table.sort(order, function(a, b)
			if a == 0 or b == 0 then
				return b == 0 and a ~= 0
			end
			return ns.FactionName(a, ns.FactionGroups[a]) < ns.FactionName(b, ns.FactionGroups[b])
		end)
		local entries = {}
		for _, group in ipairs(order) do
			entries[#entries + 1] = Header(group == 0 and L["Other"] or ns.FactionName(group, ns.FactionGroups[group]))
			table.sort(groups[group], function(a, b)
				return a.text < b.text
			end)
			for _, entry in ipairs(groups[group]) do
				entries[#entries + 1] = entry
				if open == entry.key then
					SectionEntries(entries, entry.key, FactionSections(entry.faction), 2)
				end
			end
		end
		return entries
	end,
	Resolve = Resolver(FactionByID, FactionSections, function(item)
		return type(item) == "number" and ItemSection(item) or nil
	end),
	-- (a sub-section's page: who sells it, then its items under the standing each needs)
	Content = function(key, filter)
		local id, sub = SplitKey(key)
		local faction = id and FactionByID(id)
		if not faction then
			return "", "", {}
		end
		local section = sub and FactionSections(faction).byKey[sub]
		local entries = {}
		if #faction.vendors > 0 and filter == "" then
			entries[#entries + 1] = Header(L["Quartermasters"])
			for _, npc in ipairs(faction.vendors) do
				entries[#entries + 1] = NPCEntry(npc)
			end
		end
		if StandingEntries(entries, faction, filter, section and section.things, section) == 0 then
			entries[#entries + 1] = Note(L["Nothing here matches."])
		end
		local mine = ns.Standing(faction.id)
		local info = mine and L["Your standing: %s"]:format(ns.StandingName(mine)) or L["You haven't met this faction yet"]
		local title = ns.FactionName(faction.id, faction.name)
		if section then
			title = title .. " — " .. section.title
			info = L["%d of %d items"]:format(section.count, #faction.items / 2) .. "  /  " .. info
		end
		return title, info, Views.Regroup(entries)
	end,
}

------------------------------------------------------------------------
-- PvP
------------------------------------------------------------------------

local function RankName(rank)
	local title = _G["PVP_RANK_" .. rank .. "_0"]
	local number = L["Rank %d"]:format(rank - 4)
	if type(title) == "string" and title ~= "" then
		return number .. ": " .. title
	end
	return number
end

local function BattlegroundName(bg)
	return (ns.Names.inst and ns.Names.inst[bg.gfa]) or (GetRealZoneText and GetRealZoneText(bg.map) ~= "" and GetRealZoneText(bg.map)) or bg.name
end

Providers.pvp = {
	label = L["PvP"],
	Nav = function(filter)
		local entries = {}
		if Widgets.Matches(filter, L["PvP ranks"]) then
			entries[#entries + 1] = { key = "ranks", text = L["PvP ranks"], icon = "Interface\\PvPRankBadges\\PvPRank06" }
		end
		if #ns.PvP.honor > 0 and Widgets.Matches(filter, L["Bought with honor"]) then
			entries[#entries + 1] = { key = "honor", text = L["Bought with honor"], icon = "Interface\\Icons\\Achievement_BG_KillXEnemies_GeneralsRoom" }
		end
		for _, bg in ipairs(ns.PvP.battlegrounds) do
			local name = BattlegroundName(bg)
			if Widgets.Matches(filter, name, bg.name) then
				entries[#entries + 1] = { key = "bg:" .. bg.map, text = name, right = bg.min .. "–" .. bg.max }
			end
		end
		return entries
	end,
	Content = function(key, filter)
		local entries = {}
		if key == "ranks" then
			local ranks = {}
			for rank in pairs(ns.PvP.ranks) do
				ranks[#ranks + 1] = rank
			end
			table.sort(ranks)
			for _, rank in ipairs(ranks) do
				local header = false
				for _, id in ipairs(ns.PvP.ranks[rank]) do
					if Views.ItemShown(id, filter) then
						if not header then
							entries[#entries + 1] = Header(RankName(rank))
							header = true
						end
						entries[#entries + 1] = Views.ItemEntry(id)
					end
				end
			end
			if #entries == 0 then
				entries[1] = Note(L["Nothing here matches."])
			end
			return L["PvP ranks"], L["Items for an honor rank"], Views.Regroup(entries)
		elseif key == "honor" then
			-- (the player's side's first, what both sides buy with it; then the other side's, which
			-- Views.ItemShown leaves out unless the settings show it)
			local mine = ns.PlayerSide() or 1
			for n, side in ipairs({ mine, 3 - mine }) do
				local header = false
				for _, row in ipairs(ns.PvP.honor) do
					local own = ns.ItemSide(row[1]) or 0
					if (own == side or (own == 0 and n == 1)) and Views.ItemShown(row[1], filter) then
						if not header then
							entries[#entries + 1] = Header(ns.SideName(side))
							header = true
						end
						-- (the honor on the right; the marks it costs too under its kind, where the level
						-- it needs was)
						local lines, extra = {}, {}
						if row[5] and row[6] then
							lines[1] = { Views.HonorText(row[2], row[5], row[6]), 1, 0.82, 0 }
							extra.sub2 = ("%d× %s"):format(row[6], ns.ItemName(row[5]))
						end
						if row[3] and row[3] ~= 0 then
							lines[#lines + 1] = { L["Sold by %s"]:format(ns.PlaceText("n" .. row[3])), 0.8, 0.8, 0.8 }
						end
						extra.right = row[2] > 0 and L["%d honor"]:format(row[2]) or nil
						extra.lines = lines
						entries[#entries + 1] = Views.ItemEntry(row[1], nil, extra)
					end
				end
			end
			if #entries == 0 then
				entries[1] = Note(L["Nothing here matches."])
			end
			return L["Bought with honor"], L["What honor buys, and from whom"], Views.Regroup(entries)
		end
		local map = tonumber(tostring(key):match("^bg:(%d+)$"))
		for _, bg in ipairs(ns.PvP.battlegrounds) do
			if bg.map == map then
				-- (its factions: the Alliance's, the Horde's; the player's side's first)
				local count = 0
				local factions = bg.factions or {}
				if ns.PlayerSide() == 2 then
					factions = { factions[2], factions[1] }
				end
				for _, fid in ipairs(factions) do
					local faction = FactionByID(fid)
					if faction and ns.FactionForMe(faction) then
						entries[#entries + 1] = Header(ns.FactionName(faction.id, faction.name))
						if #faction.vendors > 0 and filter == "" then
							for _, npc in ipairs(faction.vendors) do
								entries[#entries + 1] = NPCEntry(npc, { indent = 1 })
							end
						end
						count = count + StandingEntries(entries, faction, filter)
					end
				end
				if count == 0 then
					entries[#entries + 1] = Note(L["Nothing here matches."])
				end
				local info = L["Levels %d–%d"]:format(bg.min, bg.max) .. "  /  " .. L["%s players"]:format(bg.size)
				return BattlegroundName(bg), info, Views.Regroup(entries)
			end
		end
		return "", "", entries
	end,
}

------------------------------------------------------------------------
-- Holidays
------------------------------------------------------------------------

-- The holidays on today, by ID: the game's calendar's (its day's events of the kind "HOLIDAY", by
-- name: the calendar's are the holidays' own names). The calendar asked for its events once; they
-- arrive later (CALENDAR_UPDATE_EVENT_LIST, Core.lua: the tab drawn again).
local calendarOpened = false
local function ActiveEvents()
	local active = {}
	local calendar, dates = C_Calendar, C_DateAndTime
	if not (calendar and calendar.GetNumDayEvents and calendar.GetDayEvent and dates and dates.GetCurrentCalendarTime) then
		return active
	end
	if not calendarOpened and calendar.OpenCalendar then
		calendarOpened = true
		pcall(calendar.OpenCalendar)
	end
	local ok, now = pcall(dates.GetCurrentCalendarTime)
	if not (ok and now and now.monthDay) then
		return active
	end
	-- (the month the calendar is at, whatever the player turned it to: today's is that far from it)
	local offset = 0
	local shown = calendar.GetMonthInfo and select(2, pcall(calendar.GetMonthInfo, 0))
	if type(shown) == "table" and shown.month and shown.year then
		offset = (now.year - shown.year) * 12 + (now.month - shown.month)
	end
	local byName = {}
	for _, event in ipairs(ns.Events) do
		byName[Widgets.Fold(ns.EventName(event))] = event.id
		byName[Widgets.Fold(event.name)] = event.id
	end
	local got, count = pcall(calendar.GetNumDayEvents, offset, now.monthDay)
	for i = 1, got and count or 0 do
		local fine, info = pcall(calendar.GetDayEvent, offset, now.monthDay, i)
		if fine and type(info) == "table" and info.calendarType == "HOLIDAY" and info.title then
			local id = byName[Widgets.Fold(info.title)]
			if id then
				active[id] = true
			end
		end
	end
	return active
end
ns.ActiveEvents = ActiveEvents

local NOW = { 0.25, 1, 0.25 }

Providers.events = {
	label = L["Holidays"],
	-- (the ones on now first, in green, "on now" beside them)
	Nav = function(filter)
		local entries = {}
		local active = ActiveEvents()
		for _, event in ipairs(ns.Events) do
			local name = ns.EventName(event)
			if Widgets.Matches(filter, name, event.name) then
				local on = active[event.id] or false
				entries[#entries + 1] = {
					key = event.id,
					text = name,
					right = on and L["on now"] or tostring(#event.quests + #event.items),
					rightColor = on and NOW or nil,
					textColor = on and NOW or nil,
					active = on,
				}
			end
		end
		table.sort(entries, function(a, b)
			if a.active ~= b.active then
				return a.active
			end
			return a.text < b.text
		end)
		return entries
	end,
	-- (its quests and its items, each a tab of its own: the one chosen last, else the one it has)
	Content = function(key, filter, state, refresh)
		local event
		for _, e in ipairs(ns.Events) do
			if e.id == key then
				event = e
			end
		end
		if not event then
			return "", "", {}
		end
		state.open = state.open or {}
		local part = state.part == "items" and "items" or "quests"
		if part == "quests" and #event.quests == 0 and #event.items > 0 then
			part = "items"
		elseif part == "items" and #event.items == 0 and #event.quests > 0 then
			part = "quests"
		end
		local entries = {}
		if part == "quests" then
			local _, count = Views.QuestEntries(event.quests, state.open, filter, refresh, entries)
			if count == 0 then
				entries[#entries + 1] = Note(#event.quests == 0 and L["No quests known for it."] or L["No quests here for your character."])
			end
		else
			-- (each deck under a header of its own, whatever the window's grouping: the deck and what
			-- its quest gives for it, then its cards from the Ace to the Eight; the rest of the items
			-- after them, in their groups)
			local inDeck = {}
			for _, deck in ipairs(event.decks or {}) do
				local cells = {}
				local function Add(id, extra)
					inDeck[id] = true
					if Views.ItemShown(id, filter) then
						cells[#cells + 1] = Views.ItemEntry(id, nil, extra)
					end
				end
				local rewards = {}
				for _, id in ipairs(deck.rewards or {}) do
					rewards[#rewards + 1] = ns.ItemText(id)
				end
				Add(deck.item, #rewards > 0 and { sub2 = L["Turn it in for: %s"]:format(table.concat(rewards, ", ")) } or nil)
				for _, id in ipairs(deck.rewards or {}) do
					Add(id)
				end
				local name, _, icon = ns.Item(deck.item)
				for _, id in ipairs(deck.cards) do
					Add(id, { sub2 = L["Goes into: %s"]:format(ns.ItemText(deck.item)) })
				end
				if #cells > 0 then
					entries[#entries + 1] = { kind = "header", text = name, icon = icon, right = tostring(#cells), deck = deck.item }
					for _, cell in ipairs(cells) do
						entries[#entries + 1] = cell
					end
				end
			end
			local rest = {}
			for _, id in ipairs(event.items) do
				if not inDeck[id] and Views.ItemShown(id, filter) then
					rest[#rest + 1] = { id }
				end
			end
			Views.GroupedEntries(rest, entries)
			if #entries == 0 then
				entries[1] = Note(#event.items == 0 and L["No items known for it."] or L["Nothing here matches."])
			end
		end
		local info = L["%d quests, %d items"]:format(#event.quests, #event.items)
		if ActiveEvents()[event.id] then
			info = "|cff40ff40" .. L["On now"] .. "|r  /  " .. info
		end
		return ns.EventName(event), info, entries, {
			selected = part,
			labels = {
				quests = L["Quests (%d)"]:format(#event.quests),
				items = L["Items (%d)"]:format(#event.items),
			},
		}
	end,
}

------------------------------------------------------------------------
-- The search over everything
------------------------------------------------------------------------

local MAX = 150

-- Where a source lives in the browser: tab, key, and the boss to open (or the recipe, the item:
-- Browser:Open, which opens the sub-section they're in).
function ns.SourceTarget(source)
	local kind = source.kind
	if kind == "boss" then
		return source.inst.raid and "raids" or "dungeons", InstanceKey(source.inst), source.boss
	elseif kind == "craft" or kind == "recipe" then
		return "professions", source.prof.id, nil, nil, source.recipe
	elseif kind == "faction" then
		return "factions", source.faction.id, nil, nil, nil, source.item
	elseif kind == "rank" then
		return "pvp", "ranks"
	elseif kind == "honor" then
		return "pvp", "honor"
	elseif kind == "event" then
		return "events", source.event.id
	elseif kind == "drop" and source.inst then
		return source.inst.raid and "raids" or "dungeons", InstanceKey(source.inst)
	end
end

-- The place a source is at, as ns.Place takes it: a creature or chest out in the open world, a vendor, a
-- quest's giver; nil for the rest (a creature inside a dungeon: the dungeon's tab).
local function SourceRef(source)
	local kind = source.kind
	if kind == "drop" and not source.inst then
		return source.npc and ("n" .. source.npc) or ("o" .. source.obj)
	elseif kind == "vendor" then
		return "n" .. source.npc
	elseif kind == "quest" then
		-- (the giver of the player's side, of the quests of one title)
		local quest = source.quest
		for _, q in ipairs(source.quests or {}) do
			if ns.QuestForMe(q) then
				quest = q
				break
			end
		end
		return Views.OriginRef({ "q", quest })
	end
end

-- A waypoint to a creature or chest out in the open world that drops an item, or the vendor or quest
-- giver of a recipe, where the data knows its place: true when one was set.
function ns.SourceWaypoint(source)
	local ref = SourceRef(source)
	if not ref then
		return false
	end
	local name, uiMap, x, y = ns.Place(ref)
	if uiMap and x then
		ns.Waypoint(uiMap, x, y, name)
		return true
	end
	return false
end

-- Goes where a source is: its tab (go(tab, key, ...)), or a waypoint to a creature or chest out in the
-- open world; nothing for a source that is neither.
function ns.GoToSource(source, go)
	if ns.SourceWaypoint(source) then
		return
	end
	local target = { ns.SourceTarget(source) }
	if target[1] then
		go(unpack(target, 1, 6))
	end
end

-- Where a quest is listed: a dungeon's tab or a holiday's.
local questHome
local function QuestHome(id)
	if not questHome then
		questHome = {}
		for _, inst in ipairs(ns.Instances) do
			for _, q in ipairs(inst.quests or {}) do
				questHome[q] = questHome[q] or { inst.raid and "raids" or "dungeons", InstanceKey(inst), ns.InstanceName(inst) }
			end
		end
		for _, event in ipairs(ns.Events) do
			for _, q in ipairs(event.quests) do
				questHome[q] = questHome[q] or { "events", event.id, ns.EventName(event) }
			end
		end
	end
	return questHome[id]
end

-- The search's results: items, bosses, dungeons and quests whose names have the text in them.
-- go(tab, key, boss) opens one.
function ns.SearchEntries(filter, go)
	local entries = {}
	-- dungeons and bosses
	local places = {}
	for _, inst in ipairs(ns.Instances) do
		if Widgets.Matches(filter, ns.InstanceName(inst), inst.name) then
			places[#places + 1] = {
				text = ns.InstanceName(inst),
				sub = inst.raid and L["Raid"] or L["Dungeon"],
				icon = "Interface\\Icons\\INV_Misc_Map_01",
				onClick = function()
					go(inst.raid and "raids" or "dungeons", InstanceKey(inst))
				end,
			}
		end
		for _, boss in ipairs(inst.bosses) do
			if not boss.trash and not boss.shared and Widgets.Matches(filter, ns.BossName(boss), ns.BossAliases(boss)) then
				places[#places + 1] = {
					text = ns.BossName(boss),
					sub = ns.InstanceName(inst),
					icon = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
					onClick = function()
						go(inst.raid and "raids" or "dungeons", InstanceKey(inst), boss)
					end,
				}
			end
		end
	end
	if #places > 0 then
		entries[#entries + 1] = Header(L["Dungeons and bosses"], tostring(#places))
		for i = 1, math.min(#places, 40) do
			entries[#entries + 1] = places[i]
		end
	end
	-- item sets (their page opened at them: Views/Sets.lua)
	local sets = {}
	for _, set in ipairs(ns.Sets or {}) do
		if #sets < 40 and Widgets.Matches(filter, Views.SetName(set.id), set.name) then
			sets[#sets + 1] = set
		end
	end
	if #sets > 0 then
		entries[#entries + 1] = Header(L["Sets"], tostring(#sets))
		for _, set in ipairs(sets) do
			local _, _, icon = ns.Item(set.items[1])
			entries[#entries + 1] = {
				text = Views.SetName(set.id),
				sub = ns.SetWhat(set),
				icon = icon,
				onClick = function()
					go("sets", ns.SetHome(set), nil, nil, nil, set.items[1])
				end,
			}
		end
	end
	-- items
	-- (all the matches, the best first, then the first MAX: by the data's quality and name, so the
	-- game isn't asked for every match)
	local items = {}
	for id in pairs(Views.AllSources()) do
		if Views.ItemFound(id, filter) then
			items[#items + 1] = id
		end
	end
	table.sort(items, function(a, b)
		local qa, qb = ns.ItemQuality[a] or 1, ns.ItemQuality[b] or 1
		if qa ~= qb then
			return qa > qb
		end
		local na, nb = ns.ItemNames[a] or "", ns.ItemNames[b] or ""
		if na ~= nb then
			return na < nb
		end
		return a < b
	end)
	local found = #items
	for i = #items, MAX + 1, -1 do
		items[i] = nil
	end
	if #items > 0 then
		entries[#entries + 1] = Header(L["Items"], found > MAX and (MAX .. "+") or tostring(found))
		for _, id in ipairs(items) do
			local list = Views.Sources(id)
			local lines = {}
			for i, source in ipairs(list) do
				if i > 8 then
					lines[#lines + 1] = { "…", 0.7, 0.7, 0.7 }
					break
				end
				lines[#lines + 1] = { Views.SourceText(source), 0.8, 0.8, 0.8 }
			end
			local entry = Views.ItemEntry(id, nil, {
				sub2 = Views.SourceText(list[1]),
				right = #list > 1 and ("+" .. (#list - 1)) or nil,
				lines = lines,
				onPlainClick = function()
					ns.GoToSource(list[1], go)
				end,
			})
			entries[#entries + 1] = entry
		end
	end
	-- enchantments and the other recipes that make no item (the items above have the rest)
	local spells = {}
	for _, prof in ipairs(ns.Professions) do
		for _, recipe in ipairs(prof.recipes) do
			if not recipe.i and #spells < 60 and Widgets.Matches(filter, Views.SpellName(recipe.s)) then
				spells[#spells + 1] = { prof = prof, recipe = recipe }
			end
		end
	end
	if #spells > 0 then
		entries[#entries + 1] = Header(L["Recipes"], tostring(#spells))
		for _, spell in ipairs(spells) do
			local recipe, prof = spell.recipe, spell.prof
			entries[#entries + 1] = {
				cell = true,
				recipe = recipe,
				icon = Views.SpellIcon(recipe.s),
				text = Views.SpellName(recipe.s),
				sub = Views.MaterialsText(recipe),
				sub2 = L["%s (%d)"]:format(ns.SkillName(prof), recipe.k or 0),
				onEnter = function(_, row)
					GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
					if not pcall(GameTooltip.SetSpellByID, GameTooltip, recipe.s) then
						GameTooltip:AddLine(Views.SpellName(recipe.s), 1, 0.82, 0)
					end
					GameTooltip:AddLine(" ")
					Views.AddRecipeLines(GameTooltip, recipe, prof)
					GameTooltip:Show()
				end,
				onClick = function()
					go("professions", prof.id, nil, nil, recipe)
				end,
			}
		end
	end
	-- quests
	-- (the data's English title, and the game's own where it already has the quest: it isn't asked
	-- for every quest)
	local GetTitle = C_QuestLog and C_QuestLog.GetTitleForQuestID
	local quests = {}
	for id, quest in pairs(ns.Quests) do
		if QuestHome(id) and ns.QuestForMe(id)
			and (Widgets.Matches(filter, quest.t) or (GetTitle and Widgets.Matches(filter, GetTitle(id)))) then
			quests[#quests + 1] = id
		end
	end
	table.sort(quests, function(a, b)
		local la, lb = ns.Quests[a].l or 0, ns.Quests[b].l or 0
		if la ~= lb then
			return la < lb
		end
		return a < b
	end)
	for i = #quests, 61, -1 do
		quests[i] = nil
	end
	if #quests > 0 then
		entries[#entries + 1] = Header(L["Quests"], tostring(#quests))
		for _, id in ipairs(quests) do
			local home = QuestHome(id)
			entries[#entries + 1] = Views.QuestEntry(id, {
				sub = home[3],
				onClick = function(_, button)
					if button == "RightButton" then
						Views.QuestWaypoint(id)
					else
						go(home[1], home[2], nil, id)
					end
				end,
			})
		end
	end
	if #entries == 0 then
		entries[1] = Note(L["Nothing found. Item names the game hasn't loaded yet are searched in English."])
	end
	return entries
end

ns.GREY = GREY
