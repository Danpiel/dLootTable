-- What the views share: an item's cell and tooltip (with the item a recipe makes, and the recipe
-- that makes an item), the groups loot is sorted into, a quest's row, tooltip and chain, and the
-- index of where every item comes from (the search and the item tooltips read it).

local _, ns = ...
local L = ns.L
local Widgets = ns.Widgets

local Views = {}
ns.Views = Views

local GREY = { 0.6, 0.6, 0.6 }

------------------------------------------------------------------------
-- Recipes and what they make
------------------------------------------------------------------------

local GetSpellName = (C_Spell and C_Spell.GetSpellName) or function(id)
	return (GetSpellInfo(id))
end
local GetSpellTexture = (C_Spell and C_Spell.GetSpellTexture) or _G.GetSpellTexture

function Views.SpellName(id)
	return GetSpellName(id) or ("#" .. id)
end

function Views.SpellIcon(id)
	return GetSpellTexture and GetSpellTexture(id) or 134400
end

local teaches, madeBy

local function BuildRecipes()
	teaches, madeBy = {}, {}
	for _, prof in ipairs(ns.Professions) do
		for _, recipe in ipairs(prof.recipes) do
			if recipe.r and not teaches[recipe.r] then
				teaches[recipe.r] = { prof = prof, recipe = recipe }
			end
			if recipe.i then
				local list = madeBy[recipe.i]
				if not list then
					list = {}
					madeBy[recipe.i] = list
				end
				list[#list + 1] = { prof = prof, recipe = recipe }
			end
		end
	end
end

-- The recipe an item teaches: { prof, recipe }, or nil.
function Views.Teaches(id)
	if not teaches then
		BuildRecipes()
	end
	return teaches[id]
end

-- The recipes that make an item: { { prof, recipe }, ... }, or nil.
function Views.MadeBy(id)
	if not madeBy then
		BuildRecipes()
	end
	return madeBy[id]
end

-- The skill a recipe is learnt at, then where it turns yellow, green and grey, in those colours.
function Views.SkillColors(recipe)
	local parts = { ("|cffff8040%d|r"):format(recipe.k or 0) }
	if recipe.y then
		parts[#parts + 1] = ("|cffffff00%d|r"):format(recipe.y)
		local green = recipe.g and math.floor((recipe.y + recipe.g) / 2)
		if green then
			parts[#parts + 1] = ("|cff40c040%d|r"):format(green)
		end
	end
	if recipe.g then
		parts[#parts + 1] = ("|cff808080%d|r"):format(recipe.g)
	end
	return table.concat(parts, " ")
end

-- What a recipe needs, on one line: "6× Bolt of Woolen Cloth, 4× Fine Thread".
function Views.MaterialsText(recipe)
	local parts = {}
	local re = recipe.re or {}
	for i = 1, #re, 2 do
		parts[#parts + 1] = ("%d× %s"):format(re[i + 1], ns.ItemName(re[i]))
	end
	return table.concat(parts, ", ")
end

-- The place a recipe item's source is at, as ns.Place takes it: the vendor or creature ("n123"), the
-- chest ("o456"), the quest's giver; nil for a world drop's count, or a giver that isn't anywhere.
function Views.OriginRef(source)
	local kind = source[1]
	if kind == "v" or kind == "d" then
		return "n" .. source[2]
	elseif kind == "o" then
		return "o" .. source[2]
	elseif kind == "q" then
		local quest = ns.Quests[source[2]]
		local start = quest and quest.s and quest.s[1]
		if start and start:sub(1, 1) ~= "i" then
			return start
		end
	end
	return nil
end

-- A recipe item's source as a line: "Sold by Name — Zone (45, 61)", "Quest: Title", "Dropped by
-- Name — Zone (1.6%)", "In Chest (0.5%)", "Dropped by 580 creatures in all".
function Views.OriginText(source)
	local kind = source[1]
	local chance = ns.ChanceText(source[3])
	chance = chance and (" (" .. chance .. ")") or ""
	if kind == "v" then
		return L["Sold by %s"]:format(ns.PlaceText("n" .. source[2]))
	elseif kind == "q" then
		return L["Quest: %s"]:format(ns.QuestTitle(source[2]))
	elseif kind == "d" then
		return L["Dropped by %s"]:format(ns.PlaceText("n" .. source[2])) .. chance
	elseif kind == "o" then
		return L["In %s"]:format(ns.PlaceText("o" .. source[2])) .. chance
	elseif kind == "w" then
		return L["Dropped by %d creatures in all"]:format(source[2])
	end
	return nil
end

-- What a recipe item's first source is, in a word: "vendor", "quest", "drop", "chest", "world drop";
-- nil when not known.
function Views.OriginKind(item)
	local first = ns.RecipeSources[item] and ns.RecipeSources[item][1]
	local kind = first and first[1]
	if kind == "v" then
		return L["vendor"]
	elseif kind == "q" then
		return L["quest"]
	elseif kind == "o" then
		return L["chest"]
	elseif kind == "d" then
		local list = ns.RecipeSources[item]
		return list[#list][1] == "w" and L["world drop"] or L["drop"]
	end
	return nil
end

-- Where a recipe item comes from, a line each.
function Views.RecipeSourceLines(item)
	local lines = {}
	for _, source in ipairs(ns.RecipeSources[item] or {}) do
		lines[#lines + 1] = Views.OriginText(source)
	end
	return lines
end

-- A recipe in a tooltip: its profession and skill, its materials, and how it's learnt (the recipe
-- item and where it comes from, a trainer, the skill itself).
function Views.AddRecipeLines(tooltip, recipe, prof, noRecipeItem)
	tooltip:AddLine(L["%s: %s"]:format(ns.SkillName(prof), Views.SkillColors(recipe)), 1, 1, 1)
	if recipe.re then
		tooltip:AddLine(L["Reagents:"], 1, 0.82, 0)
		for i = 1, #recipe.re, 2 do
			tooltip:AddLine(("  %d × %s"):format(recipe.re[i + 1], ns.ItemText(recipe.re[i])), 1, 1, 1)
		end
	end
	if recipe.r and not noRecipeItem then
		tooltip:AddLine(L["Recipe: %s"]:format(ns.ItemText(recipe.r)), 1, 1, 1, true)
		local lines = Views.RecipeSourceLines(recipe.r)
		if #lines == 0 and not recipe.t then
			lines[1] = L["Where it comes from isn't known"]
		end
		for _, line in ipairs(lines) do
			tooltip:AddLine("  " .. line, 0.8, 0.8, 0.8, true)
		end
	end
	if recipe.t then
		tooltip:AddLine(L["A trainer teaches it"], 0.8, 0.8, 0.8)
	elseif recipe.a then
		tooltip:AddLine(L["Learnt with the skill"], 0.8, 0.8, 0.8)
	end
end

-- What Alchemy's items and the enchantments raise (the data's st: tools/build_data.py's keys), in
-- the order their groups are listed: { key, the game's name for it (a global), English }.
Views.STATS = {
	{ "str", "SPELL_STAT1_NAME", "Strength" },
	{ "agi", "SPELL_STAT2_NAME", "Agility" },
	{ "sta", "SPELL_STAT3_NAME", "Stamina" },
	{ "int", "SPELL_STAT4_NAME", "Intellect" },
	{ "spi", "SPELL_STAT5_NAME", "Spirit" },
	{ "stats", nil, "All stats" },
	{ "health", nil, "Maximum health" },
	{ "mana", nil, "Maximum mana" },
	{ "hp", nil, "Restores health" },
	{ "mp", nil, "Restores mana" },
	{ "rage", nil, "Rage" },
	{ "hregen", nil, "Health regeneration" },
	{ "mregen", nil, "Mana regeneration" },
	{ "ap", nil, "Attack power" },
	{ "crit", nil, "Critical strike" },
	{ "hit", nil, "Hit" },
	{ "haste", nil, "Haste" },
	{ "weapon", nil, "Weapon damage" },
	{ "sp", nil, "Spell power" },
	{ "sp_fire", nil, "Fire spell power" },
	{ "sp_frost", nil, "Frost spell power" },
	{ "sp_shadow", nil, "Shadow spell power" },
	{ "sp_arcane", nil, "Arcane spell power" },
	{ "sp_nature", nil, "Nature spell power" },
	{ "sp_holy", nil, "Holy spell power" },
	{ "heal", nil, "Healing" },
	{ "armor", "ARMOR", "Armor" },
	{ "defense", nil, "Defense" },
	{ "dodge", nil, "Dodge" },
	{ "parry", nil, "Parry" },
	{ "block", nil, "Block" },
	{ "res", nil, "All resistances" },
	{ "res_fire", nil, "Fire resistance" },
	{ "res_frost", nil, "Frost resistance" },
	{ "res_nature", nil, "Nature resistance" },
	{ "res_shadow", nil, "Shadow resistance" },
	{ "res_arcane", nil, "Arcane resistance" },
	{ "res_holy", nil, "Holy resistance" },
	{ "absorb", nil, "Damage absorption" },
	{ "immune", nil, "Immunity" },
	{ "cure", nil, "Removes effects" },
	{ "damage", nil, "Damage" },
	{ "slay", nil, "Against creature types" },
	{ "proc", nil, "Special effects" },
	{ "threat", nil, "Threat" },
	{ "speed", nil, "Movement speed" },
	{ "water", nil, "In and on water" },
	{ "stealth", nil, "Stealth" },
	{ "detect", nil, "Detection" },
	{ "skill", nil, "Skills" },
}

local statLabel, statOrder
-- A stat's name ("Intellect"; the game's own where it has one), and where its group goes.
function Views.StatLabel(key)
	if not statLabel then
		statLabel, statOrder = {}, {}
		for i, def in ipairs(Views.STATS) do
			local game = def[2] and _G[def[2]]
			statLabel[def[1]] = type(game) == "string" and game ~= "" and game or L[def[3]]
			statOrder[def[1]] = i
		end
	end
	return statLabel[key] or L["Other"], statOrder[key] or (#Views.STATS + 1)
end

-- An item set's name in the player's language (Data/Names, else the data's English one).
function Views.SetName(id)
	local names = ns.Names.set
	return names and names[id] or ns.ItemSets and ns.ItemSets[id] or tostring(id)
end

-- What a recipe's item or enchantment raises, on one line ("Intellect, Spirit"); nil if not known.
function Views.StatsText(recipe)
	if not recipe.st then
		return nil
	end
	local names = {}
	for i, key in ipairs(recipe.st) do
		names[i] = (Views.StatLabel(key))
	end
	return table.concat(names, ", ")
end

-- Copper as gold, silver and copper: the game's coin text, or "1g 20s 5c" without it.
function Views.MoneyText(copper)
	copper = math.floor((copper or 0) + 0.5)
	if GetCoinTextureString then
		return GetCoinTextureString(copper)
	end
	local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local parts = {}
	if gold > 0 then
		parts[#parts + 1] = gold .. "g"
	end
	if silver > 0 then
		parts[#parts + 1] = silver .. "s"
	end
	if rest > 0 or #parts == 0 then
		parts[#parts + 1] = rest .. "c"
	end
	return table.concat(parts, " ")
end

-- The small icon beside an item for its other half: the item a recipe makes (or the enchantment it
-- teaches), the recipe that makes an item (or its profession, for a trainer's recipe). Hovered:
-- that one's tooltip with the recipe; a click opens the recipe in the Professions tab.
local function SecondEnter(entry, button)
	local second = entry.second
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	ns.ownTooltip = true
	if second.item then
		if not pcall(GameTooltip.SetItemByID, GameTooltip, second.item) then
			GameTooltip:AddLine(ns.ItemName(second.item))
		end
	elseif second.spell then
		if not pcall(GameTooltip.SetSpellByID, GameTooltip, second.spell) then
			GameTooltip:AddLine(Views.SpellName(second.spell))
		end
	else
		GameTooltip:AddLine(Views.SpellName(second.recipe.s), 1, 0.82, 0)
	end
	GameTooltip:AddLine(" ")
	Views.AddRecipeLines(GameTooltip, second.recipe, second.prof, second.item == second.recipe.r)
	if second.item == second.recipe.r then
		for _, line in ipairs(Views.RecipeSourceLines(second.item)) do
			GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true)
		end
	end
	GameTooltip:AddLine(L["Click: the recipe's page (reagents, prices, where it's learnt) / Shift-click: link it"], 0.5, 0.5, 0.5, true)
	GameTooltip:Show()
end

local function SecondClick(entry, button)
	local second = entry.second
	if second.item and ns.ItemClick(second.item) then
		return
	end
	if button == "LeftButton" and ns.Browser then
		ns.Browser:Open("professions", second.prof.id, nil, nil, second.recipe)
		ns.Browser:ShowRecipe(second.recipe, second.prof)
	end
end

local function Second(item, recipe, prof)
	local second = { recipe = recipe, prof = prof, onEnter = SecondEnter, onClick = SecondClick }
	if item then
		local _, quality, icon = ns.Item(item)
		second.item, second.icon, second.quality = item, icon, quality
	elseif recipe.i == nil and recipe.s then
		second.spell, second.icon = recipe.s, Views.SpellIcon(recipe.s)
	else
		second.icon = prof.icon
	end
	return second
end

------------------------------------------------------------------------
-- The groups loot is sorted into (as NeedRoll and the game's journal do)
------------------------------------------------------------------------

Views.GROUPS = {
	{ "quest", L["Quest items"] },
	{ "weapon", L["Weapons"] },
	{ "armor", L["Armor"] },
	{ "accessory", L["Accessories"] },
	{ "recipe", L["Recipes"] },
	{ "other", L["Other"] },
}

local ACCESSORY = { INVTYPE_NECK = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true }
local HELD = {
	INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_RELIC = true, INVTYPE_RANGED = true,
	INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true,
}

-- The group an item goes in: "quest", "weapon", "armor", "accessory", "recipe" or "other".
function Views.ItemGroup(id)
	local classID, _, equipLoc = ns.ItemClass(id)
	if classID == 12 then
		return "quest"
	elseif classID == 9 or Views.Teaches(id) then
		return "recipe"
	elseif classID == 2 or HELD[equipLoc] then
		return "weapon"
	elseif ACCESSORY[equipLoc] then
		return "accessory"
	elseif classID == 4 and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then
		return "armor"
	end
	return "other"
end

-- Cells for items, sorted into their groups, each group under its header with how many it has:
-- items = { { id, chance, extra }, ... } in the order they're shown in (the window's grouping's
-- groups when it isn't the default: Views.Regroup).
function Views.GroupedEntries(items, entries)
	entries = entries or {}
	if Views.Grouping() ~= "default" then
		local cells = {}
		for _, item in ipairs(items) do
			cells[#cells + 1] = Views.ItemEntry(item[1], item[2], item[3])
		end
		for _, entry in ipairs(Views.Regroup(cells)) do
			entries[#entries + 1] = entry
		end
		return entries
	end
	local groups = {}
	for _, item in ipairs(items) do
		local group = Views.ItemGroup(item[1])
		groups[group] = groups[group] or {}
		table.insert(groups[group], item)
	end
	for _, def in ipairs(Views.GROUPS) do
		local list = groups[def[1]]
		if list then
			entries[#entries + 1] = { kind = "header", text = def[2], right = tostring(#list) }
			for _, item in ipairs(list) do
				entries[#entries + 1] = Views.ItemEntry(item[1], item[2], item[3])
			end
		end
	end
	return entries
end

------------------------------------------------------------------------
-- How the windows group their lists (the window's Group button, every window the same): "default"
-- (each list's own groups), "level" (the level an item needs, five at a time), "skill" (what it
-- takes: a recipe's skill, 25 points at a time; gear's weapon skill or kind of armour; a recipe
-- item's profession) and "class" (what the player's class can use)
------------------------------------------------------------------------

Views.GROUPINGS = { "default", "level", "skill", "class" }

function Views.Grouping()
	local mode = ns.db and ns.db.groupBy
	for _, known in ipairs(Views.GROUPINGS) do
		if known == mode then
			return mode
		end
	end
	return "default"
end

-- (classes by ID: 1 Warrior, 2 Paladin, 3 Hunter, 4 Rogue, 5 Priest, 7 Shaman, 8 Mage, 9 Warlock,
-- 11 Druid) the weapons each can learn (the weapon's subclass: 0 one-handed axes .. 20 fishing poles)
local WEAPONS = {}
for class, list in pairs({
	[1] = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 14, 15, 16, 18, 20 },
	[2] = { 0, 1, 4, 5, 6, 7, 8, 14, 20 },
	[3] = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 14, 15, 16, 18, 20 },
	[4] = { 2, 3, 4, 7, 13, 14, 15, 16, 18, 20 },
	[5] = { 4, 10, 14, 15, 19, 20 },
	[7] = { 0, 1, 4, 5, 10, 13, 14, 15, 20 },
	[8] = { 7, 10, 14, 15, 19, 20 },
	[9] = { 7, 10, 14, 15, 19, 20 },
	[11] = { 4, 5, 10, 13, 14, 15, 20 },
}) do
	WEAPONS[class] = {}
	for _, sub in ipairs(list) do
		WEAPONS[class][sub] = true
	end
end
-- the best armour each wears (1 cloth, 2 leather, 3 mail, 4 plate), and from level 40 (mail, plate)
local ARMOUR = { [1] = { 3, 4 }, [2] = { 3, 4 }, [3] = { 2, 3 }, [7] = { 2, 3 }, [4] = { 2, 2 }, [11] = { 2, 2 },
	[5] = { 1, 1 }, [8] = { 1, 1 }, [9] = { 1, 1 } }
-- shields, and the relics only one class holds (librams, idols, totems)
local HELD_BY = { [6] = { [1] = true, [2] = true, [7] = true }, [7] = { [2] = true }, [8] = { [11] = true }, [9] = { [7] = true } }
-- (worn by anyone whatever its kind: a cloak is cloth)
local ANY_CLASS = { INVTYPE_CLOAK = true, INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_HOLDABLE = true }

local function Bit(mask, class)
	return math.floor(mask / 2 ^ (class - 1)) % 2 == 1
end

-- How an item sits with the player's class: "for" (theirs: its weapons, its best armour, the rest
-- of what anyone wears, what's only for it and some others), "wear" (armour below its best), "not"
-- (what it can't use) or "other" (not gear).
function Views.ClassFit(id, class, level)
	class = class or select(3, UnitClass("player"))
	level = level or UnitLevel("player") or 1
	local mask = ns.ItemClasses and ns.ItemClasses[id]
	if mask and class and not Bit(mask, class) then
		return "not"
	end
	local classID, sub, equipLoc = ns.ItemClass(id)
	local gear = classID == 2 or (classID == 4 and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE")
	if not gear then
		return mask and "for" or "other"
	elseif not (class and WEAPONS[class]) or ANY_CLASS[equipLoc] then
		return "for"
	elseif classID == 2 then
		return WEAPONS[class][sub] and "for" or "not"
	elseif sub and sub >= 1 and sub <= 4 then
		local best = ARMOUR[class][level >= 40 and 2 or 1]
		return sub == best and "for" or sub < best and "wear" or "not"
	elseif HELD_BY[sub] then
		return HELD_BY[sub][class] and "for" or "not"
	end
	return "for"
end

local CLASS_GROUPS = {
	["for"] = { 1, "For your class" },
	wear = { 2, "Your class can wear it" },
	["not"] = { 3, "Not for your class" },
	other = { 4, "Other" },
}

local CHECK = "  |TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"

-- An entry's group under a grouping: its key, its place among the others (then by label) and its
-- header. A recipe's is what it makes (its skill: its own).
function Views.GroupOf(entry, mode)
	local recipe = entry.recipe
	local id = recipe and recipe.i or (not recipe and entry.item)
	if mode == "level" then
		local level = id and (ns.ItemLevel and ns.ItemLevel[id] or ns.ItemMinLevel(id))
		if not level or level <= 1 then
			return "any", 1000, L["Any level"]
		end
		local from = math.floor((level - 1) / 5) * 5 + 1
		local label = L["Levels %d–%d"]:format(from, from + 4)
		local mine = UnitLevel("player") or 0
		if mine >= from and mine <= from + 4 then
			label = label .. CHECK
		end
		return "level" .. from, from, label
	elseif mode == "skill" then
		if recipe then
			local from = math.floor((recipe.k or 0) / 25) * 25
			return "skill" .. from, from, L["Skill %d–%d"]:format(math.max(1, from), from + 24)
		end
		local taught = id and Views.Teaches(id)
		if taught then
			return "prof" .. taught.prof.id, 300, ns.SkillName(taught.prof)
		end
		local classID, sub, equipLoc = ns.ItemClass(id or 0)
		local subName = id and ns.ItemSubName(id)
		if classID == 2 then
			return "weapon" .. sub, 100 + sub, subName or L["Weapons"]
		elseif classID == 4 and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then
			if sub == 0 or sub == 5 then
				return "accessory", 250, L["Accessories"]
			end
			return "armor" .. sub, 200 + sub, subName or L["Armor"]
		end
		return "other", 900, L["Other"]
	elseif mode == "class" then
		local fit = id and Views.ClassFit(id) or "other"
		local group = CLASS_GROUPS[fit]
		return fit, group[1], L[group[2]]
	end
	return "all", 0, ""
end

-- A list's entries under the window's grouping (mode; the default: as they are): what isn't a cell
-- (a boss's title, vendors and their header, a note) first, as it was; the cells (items, recipes)
-- each once, under their groups' headers, in the order they came; the list's own headers over
-- cells left out. small: the groups' names as small lines, not headers (inside a boss's loot in
-- the narrow panels).
function Views.Regroup(entries, mode, small)
	mode = mode or Views.Grouping()
	if mode == "default" then
		return entries
	end
	local out, groups, keys, seen = {}, {}, {}, {}
	local function IsCell(entry)
		return entry and entry.cell and (entry.kind or "row") == "row"
	end
	for i, entry in ipairs(entries) do
		if IsCell(entry) then
			local id = entry.recipe or entry.item
			if id == nil or not seen[id] then
				if id ~= nil then
					seen[id] = true
				end
				local key, order, label = Views.GroupOf(entry, mode)
				local group = groups[key]
				if not group then
					group = { order = order, label = label }
					groups[key] = group
					keys[#keys + 1] = key
				end
				group[#group + 1] = entry
			end
		elseif entry.kind ~= "header" then
			out[#out + 1] = entry
		else
			-- (a header over what isn't cells stays with it: "Quartermasters" over the vendors)
			local after = entries[i + 1]
			if after and not IsCell(after) and after.kind ~= "header" then
				out[#out + 1] = entry
			end
		end
	end
	if #keys == 0 then
		return entries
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
		if small then
			out[#out + 1] = { kind = "text", text = ("%s  |cff998866%d|r"):format(group.label, #group), font = "GameFontNormalSmall", indent = 1, group = key }
		else
			out[#out + 1] = { kind = "header", text = group.label, right = tostring(#group), group = key }
		end
		for _, entry in ipairs(group) do
			out[#out + 1] = entry
		end
	end
	return out
end

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------

local function ItemEnter(entry, row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	ns.ownTooltip = true   -- (until the tooltip hides: Tooltip.lua)
	local ok = pcall(GameTooltip.SetItemByID, GameTooltip, entry.item)
	if not ok then
		GameTooltip:AddLine(ns.ItemName(entry.item))
	end
	local chance = entry.chance
	if entry.own then
		-- (what the player saw that the data lacks: Drops.lua)
		GameTooltip:AddLine(L["Drop chance %s: from your own loot windows (%d)"]:format(ns.ChanceText(chance) or "?", entry.own), 0.5, 0.8, 1, true)
	elseif chance and chance > 0 then
		if entry.seen and entry.seen > 0 then
			GameTooltip:AddLine(L["Drop chance %s: seen in WoW Forever (%d loot windows)"]:format(ns.ChanceText(chance), entry.seen), 0.5, 0.9, 0.5, true)
		else
			GameTooltip:AddLine(L["Drop chance %s: seen in WoW Forever"]:format(ns.ChanceText(chance)), 0.5, 0.9, 0.5, true)
		end
	elseif chance and chance < 0 then
		GameTooltip:AddLine(L["Drop chance %s: the classic loot table's"]:format(ns.ChanceText(-chance)), 0.7, 0.7, 0.7, true)
	elseif entry.chance == 0 then
		GameTooltip:AddLine(L["Drop chance not known"], 0.7, 0.7, 0.7, true)
	end
	for _, line in ipairs(entry.lines or {}) do
		GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1, true)
	end
	-- (a recipe: what it makes and needs; an item a profession makes: how)
	local taught = Views.Teaches(entry.item)
	if taught then
		local made = taught.recipe.i and ns.ItemText(taught.recipe.i) or Views.SpellName(taught.recipe.s)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L["Creates: %s"]:format(made), 1, 1, 1, true)
		Views.AddRecipeLines(GameTooltip, taught.recipe, taught.prof, true)
	end
	local made = Views.MadeBy(entry.item)
	if made then
		GameTooltip:AddLine(" ")
		for i, how in ipairs(made) do
			if i > 2 then
				break
			end
			Views.AddRecipeLines(GameTooltip, how.recipe, how.prof)
		end
	end
	GameTooltip:AddLine(L["Shift-click: link it / Ctrl-click: try it on"], 0.5, 0.5, 0.5)
	GameTooltip:Show()
	if IsModifiedClick and IsModifiedClick("DRESSUP") and ShowInspectCursor then
		ShowInspectCursor()
	end
end

local function ItemClick(entry, button)
	if ns.ItemClick(entry.item) then
		return
	end
	if entry.onPlainClick then
		entry.onPlainClick(entry, button)
	end
end

local function MinLevelText(level)
	local format = type(_G.ITEM_MIN_LEVEL) == "string" and _G.ITEM_MIN_LEVEL:find("%d", 1, true) and _G.ITEM_MIN_LEVEL or L["Requires level %d"]
	return format:format(level)
end

-- A cell for an item, as AtlasLoot's and NeedRoll's: its icon, name in its quality's colour, its
-- drop chance on the right; under it what kind of item it is ("Leather / Head"), and under that
-- the level it needs, or for a recipe what it creates, or for an item a profession makes, by whom;
-- at the right end the small icon of the other half (the item the recipe creates, the recipe that
-- makes the item). extra.compact: two lines (the narrow panels), the recipe's item on the second.
-- Anything else in extra goes onto the entry (sub2: a third line of the caller's).
function Views.ItemEntry(id, chance, extra)
	local name, quality, icon = ns.Item(id)
	local r, g, b = ns.QualityColor(quality)
	local compact = extra and extra.compact
	-- (the grid: the slot or category as a gold tag beside the chance, the kind under the name;
	-- the OpenMap panel has no room for the tag, so "Leather / Head" goes under the name there)
	local tag, kind
	if compact then
		kind = ns.ItemKind(id)
	else
		tag, kind = ns.ItemSlot(id)
	end
	local entry = {
		item = id,
		chance = chance,
		icon = icon,
		quality = quality,
		text = name,
		textColor = { r, g, b },
		sub = kind,
		tag = tag,
		right = ns.ChanceText(chance),
		rightColor = chance and chance < 0 and GREY or nil,
		cell = true,
		onEnter = ItemEnter,
		onClick = ItemClick,
	}
	local detail
	local taught, made = Views.Teaches(id), Views.MadeBy(id)
	if taught then
		local recipe = taught.recipe
		detail = L["Creates: %s"]:format(recipe.i and ns.ItemText(recipe.i) or Views.SpellName(recipe.s))
		entry.sub = L["%s (%d)"]:format(ns.SkillName(taught.prof), recipe.k or 0)
		-- (a recipe's tag is what it makes: "Hands" for gloves, "Potion"; the profession is under it)
		entry.tag = not compact and recipe.i and (ns.ItemSlot(recipe.i)) or nil
		entry.second = Second(recipe.i, recipe, taught.prof)
	elseif made then
		local how = made[1]
		detail = L["Made by %s (%d)"]:format(ns.SkillName(how.prof), how.recipe.k or 0)
		entry.second = Second(how.recipe.r, how.recipe, how.prof)
	else
		local level = ns.ItemMinLevel(id)
		detail = level and MinLevelText(level)
	end
	if compact then
		if taught then
			entry.sub = detail
		end
	else
		-- (always three lines: the grid's cells all of a height)
		entry.sub2 = detail or ""
	end
	if extra then
		for key, value in pairs(extra) do
			entry[key] = value
		end
	end
	return entry
end

-- Whether an item matches a search over every item, without asking the game for the thousands it
-- hasn't loaded: the data's English name, and the game's own once it has the item.
local IsCached = C_Item and C_Item.IsItemDataCachedByID
function Views.ItemFound(id, filter)
	if (ns.ItemQuality[id] or 1) < (ns.db.minQuality or 0) then
		return false
	end
	if tonumber(filter) == id or Widgets.Matches(filter, ns.ItemNames[id]) then
		return true
	end
	if IsCached and IsCached(id) then
		return Widgets.Matches(filter, (ns.Item(id)))
	end
	return false
end

-- Whether an item passes the quality filter and the search.
function Views.ItemShown(id, filter)
	local name, quality = ns.Item(id)
	if quality < (ns.db.minQuality or 0) or not ns.ItemForMe(id) then
		return false
	end
	return Widgets.Matches(filter, name, ns.ItemNames[id])
end

------------------------------------------------------------------------
-- Quests
------------------------------------------------------------------------

local STATUS = {
	done = "Interface\\RaidFrame\\ReadyCheck-Ready",
	active = "Interface\\GossipFrame\\ActiveQuestIcon",
	ready = "Interface\\GossipFrame\\AvailableQuestIcon",
	low = "Interface\\GossipFrame\\AvailableQuestIcon",
	locked = "Interface\\GossipFrame\\AvailableQuestIcon",
}
local STATE_TEXT = {
	done = "Done",
	active = "In your quest log",
	ready = "You can take it",
	low = "Your level is too low for it",
	locked = "Needs other quests first",
}
local OBJECTIVE = { k = "Kill: %s", i = "Get: %s", o = "Use: %s" }

-- Up to four quests' names, each once (a quest's versions share theirs): those the player's character
-- can do, or all of them where it can do none.
local function Titles(list)
	local mine = {}
	for _, id in ipairs(list) do
		if ns.QuestForMe(id) then
			mine[#mine + 1] = id
		end
	end
	local names, seen = {}, {}
	for _, id in ipairs(#mine > 0 and mine or list) do
		local title = ns.QuestTitle(id)
		if not seen[title] then
			seen[title] = true
			if #names == 4 then
				names[5] = "…"
				break
			end
			names[#names + 1] = title
		end
	end
	return table.concat(names, ", ")
end

-- (single: a click opens no chain: it's in none, or all of its chain shows)
function Views.QuestTooltip(id, owner, single)
	local quest = ns.Quests[id]
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(ns.QuestTitle(id), 1, 0.82, 0, true)
	if not quest then
		GameTooltip:Show()
		return
	end
	local level = (quest.l and quest.l > 0) and quest.l or nil
	if level and quest.m and quest.m > 0 then
		GameTooltip:AddLine(L["Level %d, from level %d"]:format(level, quest.m), 1, 1, 1)
	elseif level then
		GameTooltip:AddLine(L["Level %d"]:format(level), 1, 1, 1)
	end
	local state = ns.QuestState(id)
	GameTooltip:AddLine(L[STATE_TEXT[state]], state == "done" and 0.4 or 0.8, state == "done" and 0.9 or 0.8, state == "done" and 0.4 or 0.8)
	if quest.rep then
		GameTooltip:AddLine(L["Repeatable"], 0.5, 0.8, 1)
	end
	for _, ref in ipairs(quest.s or {}) do
		GameTooltip:AddLine(L["Starts: %s"]:format(ns.PlaceText(ref)), 1, 1, 1, true)
	end
	for _, ref in ipairs(quest.e or {}) do
		GameTooltip:AddLine(L["Ends: %s"]:format(ns.PlaceText(ref)), 1, 1, 1, true)
	end
	if quest.o then
		GameTooltip:AddLine(" ")
		for _, objective in ipairs(quest.o) do
			local kind, target, count = objective:match("^(%a)(%d+)x?(%d*)$")
			target = tonumber(target)
			local format = OBJECTIVE[kind]
			if format and target then
				local name = kind == "k" and ns.NPCName(target) or kind == "i" and ns.ItemText(target) or ns.ObjectName(target)
				local line = L[format]:format(name)
				if count and count ~= "" then
					line = line .. " ×" .. count
				end
				GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true)
			end
		end
	end
	if quest.r or quest.ch then
		GameTooltip:AddLine(" ")
		for _, item in ipairs(quest.r or {}) do
			GameTooltip:AddLine(L["Reward: %s"]:format(ns.ItemText(item)), 1, 1, 1, true)
		end
		if quest.ch then
			local names = {}
			for _, item in ipairs(quest.ch) do
				names[#names + 1] = ns.ItemText(item)
			end
			GameTooltip:AddLine(L["Choose one: %s"]:format(table.concat(names, ", ")), 1, 1, 1, true)
		end
	end
	if quest.p or quest.a or quest.b then
		GameTooltip:AddLine(" ")
		if quest.p then
			GameTooltip:AddLine(L["Needs first: %s"]:format(Titles(quest.p)), 1, 0.5, 0.25, true)
		end
		if quest.a then
			GameTooltip:AddLine(L["Needs one of: %s"]:format(Titles(quest.a)), 1, 0.5, 0.25, true)
		end
		if quest.b then
			GameTooltip:AddLine(L["Led to by: %s"]:format(Titles(quest.b)), 0.7, 0.7, 0.7, true)
		end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(single and L["Right-click: waypoint to who gives it"] or L["Click: its chain / Right-click: waypoint to who gives it"], 0.5, 0.5, 0.5, true)
	GameTooltip:Show()
end

-- The first of a quest's givers (kind "s") or takers ("e") with a place in the open world: its name and
-- the place; nil for none.
local function QuestPlace(id, kind)
	local quest = ns.Quests[id]
	for _, ref in ipairs(quest and quest[kind] or {}) do
		local name, uiMap, x, y = ns.Place(ref)
		if uiMap and x then
			return ref, name, uiMap, x, y
		end
	end
end

-- Where to go for a quest now: who takes it, once it's in the log; else who gives it.
local function QuestGoal(id)
	if ns.QuestActive(id) and QuestPlace(id, "e") then
		return "e", QuestPlace(id, "e")
	end
	return "s", QuestPlace(id, "s")
end

-- Leads to whoever gives the quest.
function Views.QuestWaypoint(id)
	local ref, name, uiMap, x, y = QuestPlace(id, "s")
	if ref then
		return ns.LeadTo(uiMap, x, y, name)
	end
	ns.Print(L["Where this quest starts isn't known (inside a dungeon, or from an item)."])
	return false
end

-- Leads through a quest: Polestar's guide to it, from the first quest still needed before it; without
-- one, to whoever gives the quest, or takes it once it's in the log.
function Views.QuestDirections(id)
	local open, why = ns.PolestarGuide(id)
	if open then
		ns.Print(L["Polestar's guide is open: %s"]:format(ns.QuestTitle(id)))
		return true
	elseif why == "tabs" then
		ns.Print(L["Polestar has six guides open, close one to open another."])
	end
	local _, ref, name, uiMap, x, y = QuestGoal(id)
	if ref then
		return ns.LeadTo(uiMap, x, y, name)
	end
	return Views.QuestWaypoint(id)
end

local INFO_ICON = "Interface\\FriendsFrame\\InformationIcon"
local POLESTAR_ICON = "Interface\\AddOns\\Polestar\\Media\\UI\\logo"
local WAY_ICON, WAY_ATLAS = "Interface\\Minimap\\MinimapArrow", "Waypoint-MapPin-Untracked"

-- The button that leads through a quest (nil for one that's done).
local function WayButton(id)
	if ns.QuestDone(id) then
		return nil
	end
	local guides = ns.PolestarGuides()
	return {
		icon = guides and POLESTAR_ICON or WAY_ICON,
		atlas = not guides and WAY_ATLAS or nil,
		way = id,
		onEnter = function(_, button)
			GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
			GameTooltip:AddLine(L["Show the way"], 1, 0.82, 0)
			GameTooltip:AddLine(ns.QuestTitle(id), 1, 1, 1, true)
			if guides then
				GameTooltip:AddLine(L["Opens Polestar's guide to it in a tab of its own, from the first quest you still need, and its arrow leads you."], 0.8, 0.8, 0.8, true)
			else
				local kind, ref = QuestGoal(id)
				if ref then
					GameTooltip:AddLine((kind == "e" and L["Ends: %s"] or L["Starts: %s"]):format(ns.PlaceText(ref)), 0.8, 0.8, 0.8, true)
				else
					GameTooltip:AddLine(L["Where this quest starts isn't known (inside a dungeon, or from an item)."], 0.8, 0.8, 0.8, true)
				end
			end
			GameTooltip:Show()
		end,
		onClick = function()
			Views.QuestDirections(id)
		end,
	}
end

-- A quest's buttons: the way to it, and where it starts and ends, under its row (open, refresh:
-- QuestEntries').
local function QuestButtons(id, open, refresh)
	local key = "where" .. id
	local buttons = { WayButton(id) }
	buttons[#buttons + 1] = {
		icon = INFO_ICON,
		lit = open[key],
		where = id,
		onEnter = function(_, button)
			GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
			GameTooltip:AddLine(L["Where to get it"], 1, 0.82, 0)
			GameTooltip:AddLine(L["Who gives it and who takes it, and where they are."], 0.8, 0.8, 0.8, true)
			GameTooltip:Show()
		end,
		onClick = function()
			open[key] = not open[key] or nil
			refresh()
		end,
	}
	return buttons
end

-- Where a quest starts and ends, a row each under its own (a click leads there); an item that starts it
-- with where the item is from. rail: in a chain.
local function WhereEntries(id, rail, entries)
	local quest = ns.Quests[id]
	local function Row(text, uiMap, x, y, name)
		entries[#entries + 1] = {
			rail = rail,
			indent = rail and 0 or 1,
			whereOf = id,
			band = true,
			wrap = true,
			wrapRoom = rail and 26 or 0,
			text = text,
			font = "GameFontHighlightSmall",
			textColor = uiMap and { 0.9, 0.9, 0.9 } or { 0.65, 0.65, 0.65 },
			onEnter = uiMap and function(_, row)
				GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
				GameTooltip:AddLine(text, 1, 1, 1, true)
				GameTooltip:AddLine(L["Click: waypoint"], 0.5, 0.5, 0.5)
				GameTooltip:Show()
			end or nil,
			onClick = uiMap and function()
				ns.LeadTo(uiMap, x, y, name)
			end or nil,
		}
	end
	local function Rows(refs, format)
		for _, ref in ipairs(refs or {}) do
			local name, uiMap, x, y, kind, target = ns.Place(ref)
			local placed = uiMap and x
			local text = format:format(ns.PlaceText(ref))
			if not placed and kind ~= "item" then
				text = text .. " — " .. L["the place isn't known (inside a dungeon, perhaps)"]
			end
			Row(text, placed and uiMap or nil, x, y, name)
			if kind == "item" then
				for i, source in ipairs(Views.Sources(target) or {}) do
					if i > 3 then
						break
					end
					Row("    " .. Views.SourceText(source))
				end
			end
		end
	end
	if not (quest and quest.s and #quest.s > 0) then
		Row(L["Where this quest starts isn't known (inside a dungeon, or from an item)."])
	end
	Rows(quest and quest.s, L["Starts: %s"])
	Rows(quest and quest.e, L["Ends: %s"])
end

-- The quests a quest needs or is led to by, those the player's character can do; each once.
local function Before(id)
	local quest = ns.Quests[id]
	local out, seen = {}, {}
	for _, kind in ipairs({ "p", "a", "b" }) do
		for _, pre in ipairs(quest and quest[kind] or {}) do
			if not seen[pre] and ns.Quests[pre] and ns.QuestForMe(pre) then
				seen[pre] = true
				out[#out + 1] = pre
			end
		end
	end
	return out
end

-- Every quest before a quest and every one after it, itself too, into set.
local function Related(id, set)
	local function Walk(q, Next, seen)
		for _, other in ipairs(Next(q)) do
			if not seen[other] and ns.QuestForMe(other) then
				seen[other], set[other] = true, true
				Walk(other, Next, seen)
			end
		end
	end
	set[id] = true
	Walk(id, Before, { [id] = true })
	Walk(id, ns.QuestsAfter, { [id] = true })
	return set
end

local RANK = { done = 1, active = 2, ready = 3, low = 4, locked = 5 }

-- What tells the versions of one quest (each class's or race's own) from different quests: their title
-- and the quests they need.
local function VersionKey(id)
	local quest = ns.Quests[id]
	local parts = { quest.t or "" }
	for _, kind in ipairs({ "p", "a", "b" }) do
		parts[#parts + 1] = table.concat(quest[kind] or {}, ",")
	end
	return table.concat(parts, "|")
end

-- A chain of the quests in set, in steps: a quest's step is one past the last of those it needs, so
-- quests of one step don't wait for each other. own: the list's quests (the dungeon's).
-- Returns { rows = { { id, ids = its versions' IDs, step, own, state, note = "any" (one of several) or
-- "lead" (a lead-in), passed = done, or what it leads to is, after = it needs other quests than all of
-- the step before }, ... }, by step, steps = how many, done = rows passed, next = the row to do now }.
local function MakeChain(set, own)
	local step, walking = {}, {}
	local function Step(id)
		if step[id] then
			return step[id]
		end
		walking[id] = true
		local most = 0
		for _, pre in ipairs(Before(id)) do
			-- (two quests that name each other: the first one met goes last)
			if set[pre] and not walking[pre] then
				most = math.max(most, Step(pre))
			end
		end
		walking[id] = nil
		step[id] = most + 1
		return step[id]
	end
	local ids = {}
	for id in pairs(set) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	for _, id in ipairs(ids) do
		Step(id)
	end

	-- (a quest's versions are one row: the one the player did or has, else the first)
	local chain = { rows = {}, steps = 0, done = 0 }
	local byKey, rowOf = {}, {}
	for _, id in ipairs(ids) do
		local key = step[id] .. "|" .. VersionKey(id)
		local state = ns.QuestState(id)
		local row = byKey[key]
		if not row then
			row = { id = id, ids = {}, step = step[id], state = state }
			byKey[key] = row
			chain.rows[#chain.rows + 1] = row
		elseif RANK[state] < RANK[row.state] then
			row.id, row.state = id, state
		end
		row.ids[#row.ids + 1] = id
		row.own = row.own or own[id] or false
		rowOf[id] = row
		chain.steps = math.max(chain.steps, step[id])
	end
	table.sort(chain.rows, function(a, b)
		if a.step ~= b.step then
			return a.step < b.step
		end
		local la, lb = ns.Quests[a.id].l or 0, ns.Quests[b.id].l or 0
		if la ~= lb then
			return la < lb
		end
		return a.ids[1] < b.ids[1]
	end)

	-- how each row is needed by those after it, and what's behind the player: a quest done, and what
	-- leads to one done or taken (the others of "one of", a lead-in left out)
	local perStep, needs = {}, {}
	for _, row in ipairs(chain.rows) do
		perStep[row.step] = (perStep[row.step] or 0) + 1
	end
	for i = #chain.rows, 1, -1 do
		local row = chain.rows[i]
		row.passed = row.passed or row.state == "done"
		for _, id in ipairs(row.ids) do
			local quest = ns.Quests[id]
			for _, kind in ipairs({ "p", "a", "b" }) do
				local rows, count = {}, 0
				for _, pre in ipairs(quest[kind] or {}) do
					local other = rowOf[pre]
					if other and other ~= row and not rows[other] then
						rows[other] = true
						count = count + 1
					end
				end
				for other in pairs(rows) do
					needs[other] = needs[other] or {}
					needs[other][kind == "p" and "all" or kind == "b" and "lead" or count > 1 and "any" or "all"] = true
					if row.passed or row.state == "active" then
						other.passed = true
					end
				end
			end
		end
	end
	for _, row in ipairs(chain.rows) do
		local need = needs[row] or {}
		row.note = not need.all and (need.any and "any" or need.lead and "lead") or nil
		local count, other = 0, false
		local before = {}
		for _, id in ipairs(row.ids) do
			for _, pre in ipairs(Before(id)) do
				local r = rowOf[pre]
				if not r or r.step ~= row.step - 1 then
					other = true
				elseif not before[r] then
					before[r] = true
					count = count + 1
				end
			end
		end
		row.after = other or count ~= (perStep[row.step - 1] or 0)
		if row.passed then
			chain.done = chain.done + 1
		end
	end
	-- (the quest in the log first, then one to take, then one the player is too low for)
	for _, state in ipairs({ "active", "ready", "low" }) do
		for _, row in ipairs(chain.rows) do
			if not chain.next and not row.passed and row.state == state then
				chain.next = row
			end
		end
	end
	return chain
end

-- The chains a list's quests are in, each once: those of its quests that need, lead to or share a quest
-- are in one, with every quest before and after them. A quest on its own is a chain of one row.
function Views.Chains(ids)
	local own, groups = {}, {}
	for _, id in ipairs(ids) do
		own[id] = true
	end
	for _, id in ipairs(ids) do
		local set = Related(id, {})
		for i = #groups, 1, -1 do
			for q in pairs(groups[i]) do
				if set[q] then
					for other in pairs(groups[i]) do
						set[other] = true
					end
					table.remove(groups, i)
					break
				end
			end
		end
		groups[#groups + 1] = set
	end
	local chains = {}
	for i, set in ipairs(groups) do
		chains[i] = MakeChain(set, own)
	end
	return chains
end

local function QuestColor(id, state)
	if state == "done" then
		return { 0.5, 0.5, 0.5 }
	end
	local quest = ns.Quests[id]
	local level = quest and quest.l or 0
	if level > 0 and GetQuestDifficultyColor then
		local color = GetQuestDifficultyColor(level)
		if color then
			return { color.r, color.g, color.b }
		end
	end
	return { 1, 0.82, 0 }
end

local function GiverText(quest)
	local ref = quest and quest.s and quest.s[1]
	return ref and ns.PlaceText(ref) or nil
end

-- A quest's row; extra goes onto it.
function Views.QuestEntry(id, extra)
	local quest = ns.Quests[id]
	local state = ns.QuestState(id)
	local level = quest and quest.l or 0
	local entry = {
		quest = id,
		status = STATUS[state],
		statusGrey = state == "low" or state == "locked",
		text = (level > 0 and ("[" .. level .. "] ") or "") .. ns.QuestTitle(id),
		textColor = QuestColor(id, state),
		sub = GiverText(quest),
		onEnter = function(e, row)
			Views.QuestTooltip(e.quest, row, e.single)
		end,
	}
	if quest and quest.k == "r" then
		entry.right = L["Raid"]
	elseif quest and quest.rep then
		entry.right = L["Repeatable"]
	end
	if extra then
		for key, value in pairs(extra) do
			entry[key] = value
		end
	end
	return entry
end

local GREEN = { 0.4, 0.9, 0.4 }

-- A chain's name: its first quest and its last.
local function ChainTitle(chain)
	local first, last = ns.QuestTitle(chain.rows[1].id), ns.QuestTitle(chain.rows[#chain.rows].id)
	return first == last and first or (first .. " > " .. last)
end

local function ChainStatus(chain)
	if chain.done == #chain.rows then
		return L["Done"]
	elseif not chain.next then
		return L["Needs other quests first"]
	end
	local id = chain.next.id
	local text = L["Next step: %s"]:format(ns.QuestTitle(id))
	if chain.next.state == "low" then
		text = text .. " (" .. L["Level %d"]:format(ns.Quests[id].m) .. ")"
	end
	return text
end

-- (whole: all its steps show already)
local function ChainTooltip(chain, owner, whole)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(ChainTitle(chain), 1, 0.82, 0, true)
	GameTooltip:AddLine(L["Quests done: %d of %d"]:format(chain.done, #chain.rows), 1, 1, 1)
	GameTooltip:AddLine(ChainStatus(chain), 0.8, 0.8, 0.8, true)
	local giver = chain.next and GiverText(ns.Quests[chain.next.id])
	if giver then
		GameTooltip:AddLine(L["Starts: %s"]:format(giver), 1, 1, 1, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(whole and L["Right-click: waypoint to who gives it"] or L["Click: all its steps / Right-click: waypoint to the next one"], 0.5, 0.5, 0.5, true)
	GameTooltip:Show()
end

-- What a row needs, where that isn't simply the step before.
local function AfterText(row)
	local quest = ns.Quests[row.id]
	if quest.p then
		return L["Needs first: %s"]:format(Titles(quest.p))
	elseif quest.a then
		return L["Needs one of: %s"]:format(Titles(quest.a))
	elseif quest.b then
		return L["Led to by: %s"]:format(Titles(quest.b))
	end
end

-- A chain's rows: its header (first and last quest, the next step, how many are done), then its steps,
-- each with its number on a line down the left; folded, the list's own quests alone, and the steps
-- between them as one row (a chain of the list's quests alone doesn't fold).
local function ChainEntries(chain, unfolded, toggle, entries, open, refresh, compact)
	local whole = true
	for _, row in ipairs(chain.rows) do
		whole = whole and row.own
	end
	unfolded = unfolded or whole
	local folded
	if not whole then
		folded = not unfolded
	end
	entries[#entries + 1] = {
		kind = "header",
		height = 36,
		chain = chain,
		text = ChainTitle(chain),
		sub = ChainStatus(chain),
		right = ("%d/%d"):format(chain.done, #chain.rows),
		rightColor = chain.done == #chain.rows and GREEN or nil,
		folded = folded,
		buttons = chain.next and { WayButton(chain.next.id) } or nil,
		onEnter = function(_, row)
			ChainTooltip(chain, row, whole)
		end,
		onClick = function(_, button)
			if button == "RightButton" then
				if chain.next then
					Views.QuestWaypoint(chain.next.id)
				end
			elseif not whole then
				toggle()
			end
		end,
	}
	local first = #entries + 1
	local from, to
	local function Gap()
		if from then
			entries[#entries + 1] = {
				step = "…",
				stepState = "gap",
				gap = true,
				text = from == to and L["Step %d"]:format(from) or L["Steps %d–%d"]:format(from, to),
				font = "GameFontDisable",
				onClick = toggle,
			}
			from, to = nil, nil
		end
	end
	for _, row in ipairs(chain.rows) do
		if unfolded or row.own then
			Gap()
			local isNext = row == chain.next
			local entry = Views.QuestEntry(row.id, {
				step = tostring(row.step),
				stepState = row.passed and "done" or isNext and "next" or nil,
				band = unfolded and not whole and row.own or nil,
				single = whole or nil,
				versions = row.ids,
				selected = isNext or nil,
				selectKey = row.id,
				sub2 = unfolded and row.after and AfterText(row) or nil,
				buttons = QuestButtons(row.id, open, refresh),
				onClick = function(e, button)
					if button == "RightButton" then
						Views.QuestWaypoint(e.quest)
					elseif not whole then
						toggle()
					end
				end,
			})
			if row.passed then
				entry.textColor = QuestColor(row.id, "done")
			end
			-- (the narrow panels have no room for it: the row is lit, the header names it)
			if isNext then
				entry.right = not compact and L["Next step"] or nil
			elseif row.note then
				entry.right = row.note == "any" and L["one of"] or L["lead-in"]
			end
			entries[#entries + 1] = entry
			if open["where" .. row.id] then
				WhereEntries(row.id, true, entries)
			end
		else
			from, to = from or row.step, row.step
		end
	end
	Gap()
	entries[first].railTop = true
	entries[#entries].railEnd = true
	entries[#entries + 1] = { kind = "space" }
end

-- Rows for a list of quests: those on their own by level, then the chains, each once, by the level of
-- the first of the list's quests in it. A chain shows the list's quests; a click opens all its steps.
-- open: { [questID] = true } for the open chains, "where" .. questID for the quests whose places show (the
-- view keeps it); refresh() redraws the view; compact: a narrow panel.
function Views.QuestEntries(ids, open, filter, refresh, entries, compact)
	entries = entries or {}
	local mine, matches, count = {}, {}, 0
	for _, id in ipairs(ids) do
		if ns.Quests[id] and ns.QuestForMe(id) then
			mine[#mine + 1] = id
			if Widgets.Matches(filter, ns.QuestTitle(id), ns.Quests[id].t) then
				matches[id] = true
				count = count + 1
			end
		end
	end
	local singles, chains = {}, {}
	for _, chain in ipairs(Views.Chains(mine)) do
		local shown = false
		for _, row in ipairs(chain.rows) do
			for _, id in ipairs(row.ids) do
				shown = shown or matches[id]
			end
			if row.own then
				chain.level = math.min(chain.level or math.huge, ns.Quests[row.id].l or 0)
				chain.first = math.min(chain.first or math.huge, row.ids[1])
			end
		end
		if shown then
			local list = #chain.rows > 1 and chains or singles
			list[#list + 1] = chain
		end
	end
	local function ByLevel(a, b)
		if a.level ~= b.level then
			return a.level < b.level
		end
		return a.first < b.first
	end
	table.sort(singles, ByLevel)
	table.sort(chains, ByLevel)
	for _, chain in ipairs(singles) do
		local id = chain.rows[1].id
		entries[#entries + 1] = Views.QuestEntry(id, {
			single = true,
			buttons = QuestButtons(id, open, refresh),
			versions = chain.rows[1].ids,
			onClick = function(e, button)
				if button == "RightButton" then
					Views.QuestWaypoint(e.quest)
				end
			end,
		})
		if open["where" .. id] then
			WhereEntries(id, false, entries)
		end
	end
	if #singles > 0 and #chains > 0 then
		entries[#entries + 1] = { kind = "space" }
	end
	for _, chain in ipairs(chains) do
		-- (open by any of its quests: the one a link or the search opened it at)
		local unfolded = false
		for _, row in ipairs(chain.rows) do
			for _, id in ipairs(row.ids) do
				unfolded = unfolded or open[id] or false
			end
		end
		ChainEntries(chain, unfolded, function()
			for _, row in ipairs(chain.rows) do
				for _, id in ipairs(row.ids) do
					open[id] = nil
				end
			end
			open[chain.first] = not unfolded or nil
			refresh()
		end, entries, open, refresh, compact)
	end
	return entries, count
end

-- Whether a row is a quest's (one of its versions' too).
function Views.IsQuestRow(entry, id)
	for _, version in ipairs(entry.versions or {}) do
		if version == id then
			return true
		end
	end
	return entry.quest == id
end

------------------------------------------------------------------------
-- Where items come from
------------------------------------------------------------------------

local sources

local function Add(id, source)
	local list = sources[id]
	if not list then
		list = {}
		sources[id] = list
	end
	list[#list + 1] = source
end

local function BuildSources()
	sources = {}
	for _, inst in ipairs(ns.Instances) do
		for _, boss in ipairs(inst.bosses) do
			for i = 1, #boss.loot, 2 do
				Add(boss.loot[i], { kind = "boss", inst = inst, boss = boss, chance = boss.loot[i + 1] })
			end
		end
	end
	for _, prof in ipairs(ns.Professions) do
		for _, recipe in ipairs(prof.recipes) do
			if recipe.i then
				Add(recipe.i, { kind = "craft", prof = prof, recipe = recipe })
			end
			if recipe.r then
				Add(recipe.r, { kind = "recipe", prof = prof, recipe = recipe })
			end
		end
	end
	for _, faction in ipairs(ns.Factions) do
		for i = 1, #faction.items, 2 do
			Add(faction.items[i + 1], { kind = "faction", faction = faction, standing = faction.items[i], item = faction.items[i + 1] })
		end
	end
	for rank, items in pairs(ns.PvP.ranks) do
		for _, id in ipairs(items) do
			Add(id, { kind = "rank", rank = rank })
		end
	end
	for _, row in ipairs(ns.PvP.honor) do
		Add(row[1], { kind = "honor", honor = row[2], npc = row[3] ~= 0 and row[3] or nil, side = row[4], mark = row[5], marks = row[6] })
	end
	for _, event in ipairs(ns.Events) do
		for _, id in ipairs(event.items) do
			Add(id, { kind = "event", event = event })
		end
	end
end

-- Where else an item comes from, after the lists' sources (bosses, professions, factions...): what
-- LibForeverLoot says drops it (GetItemDrops: creatures out in the open world and the trash inside,
-- chests, veins, herbs) and, for a recipe item, where the professions' data has it from
-- (ns.RecipeSources): { kind = "vendor", npc }, { kind = "quest", quest }, then { kind = "drop", npc =
-- creature | obj = object, chance, inst = the dungeon a creature is fought in }, the likelier first, then
-- { kind = "drops", count = how many drop it in all } when more than those do. Read for one item when it's
-- asked for (the library keeps them as text), kept once read.
-- Nothing twice: a creature that is one of the item's bosses, or is inside a dungeon whose trash or shared
-- loot has the item, says no more, nor a faction's vendor under the faction's line; a creature or chest
-- both datasets name, or several of one name where no place tells them apart (two kinds of one herb), is
-- one line with the likelier chance; so are the quests of one title (each side's), and the recipes that
-- make the item at one skill have their names. "Teaches Engineering (300)" stands for a recipe item only when
-- nothing else is known: the line under its name says so already.
local withDrops, byLib, all

local function ByLib(instance)
	if not byLib then
		byLib = {}
		for _, inst in ipairs(ns.Instances) do
			if inst.lib then
				byLib[inst.lib] = inst
			end
		end
	end
	return instance and byLib[instance]
end

-- (the creature or object where the views look for names and places: the library's, where the addon's
-- data hasn't it)
local function Learn(lib, npc, obj, fallback)
	if npc and not ns.NPCs[npc] and lib.GetCreature then
		local name, uiMap, x, y = lib:GetCreature(npc)
		name = name or fallback
		if name then
			ns.NPCs[npc] = { name, uiMap, x, y }
		end
	elseif obj and not ns.Objects[obj] and lib.GetObject then
		local name, uiMap, x, y = lib:GetObject(obj)
		name = name or fallback
		if name then
			ns.Objects[obj] = { name, uiMap, x, y }
		end
	end
end

-- The dungeon a creature of the professions' data is fought in, where the library knows it.
local function CreatureInstance(lib, npc)
	local instance
	if lib.GetBossByCreature then
		instance = select(2, lib:GetBossByCreature(npc))
	end
	if not instance and lib.GetCreature then
		instance = select(5, lib:GetCreature(npc))
	end
	return ByLib(instance)
end

local function Likelier(a, b)
	return (a and math.abs(a) or -1) > (b and math.abs(b) or -1)
end

local function Extend(id, list)
	local lib = ns.LootLibrary()
	local out, covered, bosses, vendors, recipe = {}, {}, {}, {}, nil
	for _, source in ipairs(list or {}) do
		local kind = source.kind
		if kind == "recipe" then
			recipe = recipe or source
		else
			out[#out + 1] = source
			if kind == "boss" then
				if source.boss.trash or source.boss.shared then
					covered[source.inst] = true
				end
				for _, npc in ipairs(source.boss.npc or {}) do
					bosses[npc] = true
				end
			elseif kind == "faction" then
				for _, npc in ipairs(source.faction.vendors or {}) do
					vendors[npc] = true
				end
			end
		end
	end
	-- (two recipes of one profession and skill that make it, two transmutes say: their names tell them
	-- apart, and one of a name stays)
	local texts, crafts = {}, {}
	for _, source in ipairs(out) do
		if source.kind == "craft" then
			local text = Views.SourceText(source)
			texts[text] = (texts[text] or 0) + 1
		end
	end
	local i = 1
	while out[i] do
		local source = out[i]
		if source.kind == "craft" and texts[Views.SourceText(source)] > 1 then
			source = { kind = "craft", prof = source.prof, recipe = source.recipe, named = true }
			local text = Views.SourceText(source)
			if crafts[text] then
				table.remove(out, i)
				i = i - 1
			else
				crafts[text], out[i] = true, source
			end
		end
		i = i + 1
	end
	local drops, at, count, quests = {}, {}, nil, {}
	local function Drop(npc, obj, chance, inst)
		if (npc and bosses[npc]) or (inst and covered[inst]) then
			return
		end
		local key = npc and ("n" .. npc) or ("o" .. obj)
		local place = inst and (ns.NPCName(npc) .. " — " .. ns.InstanceName(inst)) or ns.PlaceText(key)
		local row = at[key] or at[place]
		if row then
			if Likelier(chance, row.chance) then
				row.chance = chance
			end
			return
		end
		row = { kind = "drop", npc = npc, obj = obj, chance = chance, inst = inst }
		drops[#drops + 1] = row
		at[key], at[place] = row, row
	end
	if lib and lib.GetItemDrops then
		local found, total = lib:GetItemDrops(id)
		for _, drop in ipairs(found) do
			Learn(lib, drop.creature, drop.object, drop.name)
			Drop(drop.creature, drop.object, drop.chance, ByLib(drop.instance))
		end
		if total > #found then
			count = total
		end
	end
	for _, source in ipairs(ns.RecipeSources[id] or {}) do
		local kind, ref = source[1], source[2]
		if kind == "v" then
			if not vendors[ref] then
				vendors[ref] = true
				out[#out + 1] = { kind = "vendor", npc = ref }
			end
		elseif kind == "q" then
			-- (one quest of a title: the Alliance's and the Horde's give the same recipe; the data's title,
			-- which doesn't wait for the game's cache as the player's language does)
			local title = ns.Quests[ref] and ns.Quests[ref].t or ns.QuestTitle(ref)
			local row = quests[title]
			if row then
				row.quests[#row.quests + 1] = ref
			else
				row = { kind = "quest", quest = ref, quests = { ref } }
				quests[title] = row
				out[#out + 1] = row
			end
		elseif kind == "d" or kind == "o" then
			local npc = kind == "d" and ref or nil
			local obj = kind == "o" and ref or nil
			local chance = source[3] ~= 0 and source[3] or nil
			if lib then
				Learn(lib, npc, obj)
			end
			Drop(npc, obj, chance, npc and lib and CreatureInstance(lib, npc) or nil)
		elseif kind == "w" then
			count = math.max(count or 0, ref)
		end
	end
	local order = {}
	for i, row in ipairs(drops) do
		order[row] = i
	end
	table.sort(drops, function(a, b)
		if Likelier(a.chance, b.chance) or Likelier(b.chance, a.chance) then
			return Likelier(a.chance, b.chance)
		end
		return order[a] < order[b]
	end)
	for _, row in ipairs(drops) do
		out[#out + 1] = row
	end
	if count and count > #drops then
		out[#out + 1] = { kind = "drops", count = count }
	end
	if #out == 0 then
		out[1] = recipe
	end
	return out[1] and out or nil
end

-- (the player's own loot windows add to the bosses' loot, and a newer LibForeverLoot at login makes
-- the bosses again: built again)
ns.On("Drops", function()
	sources, withDrops, all = nil, nil, nil
end)
ns.On("Instances", function()
	sources, withDrops, byLib, all = nil, nil, nil, nil
end)

-- Everything known about where an item comes from, or nil.
function Views.Sources(id)
	if not sources then
		BuildSources()
	end
	withDrops = withDrops or {}
	local list = withDrops[id]
	if list == nil then
		list = Extend(id, sources[id]) or false
		withDrops[id] = list
	end
	return list or nil
end

-- Every item with a source: { [id] = true }.
function Views.AllSources()
	if not sources then
		BuildSources()
	end
	if all then
		return all
	end
	all = {}
	for id in pairs(sources) do
		all[id] = true
	end
	local lib = ns.LootLibrary()
	if lib and lib.IterateDropItems then
		for id in lib:IterateDropItems() do
			all[id] = true
		end
	end
	return all
end

-- Whether a list of sources is only creatures' and chests' drops (the library's).
function Views.OnlyDrops(list)
	for _, source in ipairs(list or {}) do
		if source.kind ~= "drop" and source.kind ~= "drops" then
			return false
		end
	end
	return list ~= nil
end

-- What honor buys a thing for: "9000 honor, 15× Alterac Valley Mark of Honor"; "Bought with honor"
-- when its price isn't known.
function Views.HonorText(honor, mark, marks)
	local parts = {}
	if honor and honor > 0 then
		parts[1] = L["%d honor"]:format(honor)
	end
	if mark and marks and marks > 0 then
		parts[#parts + 1] = ("%d× %s"):format(marks, ns.ItemName(mark))
	end
	return #parts > 0 and table.concat(parts, ", ") or L["Bought with honor"]
end

-- One source as a line of text.
function Views.SourceText(source)
	local kind = source.kind
	if kind == "boss" then
		local text = ("%s — %s"):format(ns.BossName(source.boss), ns.InstanceName(source.inst))
		local chance = ns.ChanceText(source.chance)
		return chance and (text .. " (" .. chance .. ")") or text
	elseif kind == "craft" then
		local text = L["Made by %s (%d)"]:format(ns.SkillName(source.prof), source.recipe.k or 0)
		return source.named and (text .. " — " .. Views.SpellName(source.recipe.s)) or text
	elseif kind == "recipe" then
		return L["Teaches %s (%d)"]:format(ns.SkillName(source.prof), source.recipe.k or 0)
	elseif kind == "faction" then
		return L["%s, %s"]:format(ns.FactionName(source.faction.id, source.faction.name), ns.StandingName(source.standing))
	elseif kind == "rank" then
		return L["PvP rank %d"]:format(source.rank - 4)
	elseif kind == "honor" then
		return Views.HonorText(source.honor, source.mark, source.marks)
	elseif kind == "event" then
		return ns.EventName(source.event)
	elseif kind == "vendor" then
		return L["Sold by %s"]:format(ns.PlaceText("n" .. source.npc))
	elseif kind == "quest" then
		return L["Quest: %s"]:format(ns.QuestTitle(source.quest))
	elseif kind == "drop" then
		local chance = ns.ChanceText(source.chance)
		chance = chance and (" (" .. chance .. ")") or ""
		if source.obj then
			return L["In %s"]:format(ns.PlaceText("o" .. source.obj)) .. chance
		elseif source.inst then
			return L["Dropped by %s"]:format(("%s — %s"):format(ns.NPCName(source.npc), ns.InstanceName(source.inst))) .. chance
		end
		return L["Dropped by %s"]:format(ns.PlaceText("n" .. source.npc)) .. chance
	elseif kind == "drops" then
		return L["Dropped by %d creatures in all"]:format(source.count)
	end
	return "?"
end
