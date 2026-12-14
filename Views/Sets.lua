-- The Sets tab: the item sets WoW Forever has (Data/Sets.lua), a page for each class (the player's
-- opens first) and one for each kind of the sets anyone wears (made by a profession, PvP, dropped,
-- other). A set on its page: its name and how many of its slots the player has a piece for, its
-- bonuses (those the pieces they wear give, lit), then its pieces, each with where it comes from; a
-- click opens that (a boss, a recipe, a faction, honor) or puts a waypoint on it (a vendor, a quest's
-- giver, a creature). The player's side's sets and both sides' come first, the other side's after.

local _, ns = ...
local L = ns.L
local Widgets = ns.Widgets
local Views = ns.Views
local Providers = ns.Providers

-- WoW Forever's classes in the game's order: class ID, the game's key for it, its English name.
local CLASSES = {
	{ 1, "WARRIOR", "Warrior" }, { 2, "PALADIN", "Paladin" }, { 3, "HUNTER", "Hunter" },
	{ 4, "ROGUE", "Rogue" }, { 5, "PRIEST", "Priest" }, { 7, "SHAMAN", "Shaman" },
	{ 8, "MAGE", "Mage" }, { 9, "WARLOCK", "Warlock" }, { 11, "DRUID", "Druid" },
}

-- The kinds of the sets anyone wears, in the list's order: the data's kind, its name, its icon.
local KINDS = {
	{ "c", L["Professions"], "Interface\\Icons\\Trade_BlackSmithing" },
	{ "p", L["PvP"], "Interface\\Icons\\Achievement_BG_KillXEnemies_GeneralsRoom" },
	{ "d", L["Dropped by bosses and creatures"], "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
	{ "o", L["Other"], "Interface\\Icons\\INV_Misc_Bag_10" },
}

local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
local ACTIVE, INACTIVE = { 0.1, 1, 0.1 }, { 0.5, 0.5, 0.5 }

local GetSpellDescription = (C_Spell and C_Spell.GetSpellDescription) or _G.GetSpellDescription

local function Header(text, right)
	return { kind = "header", text = text, right = right }
end

local function Note(text)
	return { kind = "text", text = text, font = "GameFontDisable" }
end

local function Bit(mask, class)
	return math.floor(mask / 2 ^ (class - 1)) % 2 == 1
end

-- A class's name in the player's language.
local function ClassName(def)
	local names = _G.LOCALIZED_CLASS_NAMES_MALE
	local name = type(names) == "table" and names[def[2]]
	if not name and GetClassInfo then
		name = GetClassInfo(def[1])
	end
	return type(name) == "string" and name ~= "" and name or def[3]
end

local function ClassDef(id)
	for _, def in ipairs(CLASSES) do
		if def[1] == id then
			return def
		end
	end
end

local function KindDef(kind)
	for _, def in ipairs(KINDS) do
		if def[1] == kind then
			return def
		end
	end
end

-- Whether a set is on a page: a class's ("class:1"), or a kind's of the sets anyone wears ("kind:c").
local function OnPage(set, key)
	local class = tonumber(tostring(key):match("^class:(%d+)$"))
	if class then
		return set.classes ~= 0 and Bit(set.classes, class)
	end
	local kind = tostring(key):match("^kind:(%a)$")
	return kind ~= nil and set.classes == 0 and set.kind == kind
end

local function Count(key)
	local count = 0
	for _, set in ipairs(ns.Sets) do
		if OnPage(set, key) then
			count = count + 1
		end
	end
	return count
end

-- The page a set is on: the player's class's when it's for it, else its first class's, or its kind's.
function ns.SetHome(set)
	if set.classes == 0 then
		return "kind:" .. set.kind
	end
	local mine = select(3, UnitClass("player"))
	if mine and Bit(set.classes, mine) then
		return "class:" .. mine
	end
	for _, def in ipairs(CLASSES) do
		if Bit(set.classes, def[1]) then
			return "class:" .. def[1]
		end
	end
	return "kind:" .. set.kind
end

-- What a set is for, in a few words: its classes, else its kind.
function ns.SetWhat(set)
	if set.classes == 0 then
		local def = KindDef(set.kind)
		return def and def[2] or L["Other"]
	end
	local names = {}
	for _, def in ipairs(CLASSES) do
		if Bit(set.classes, def[1]) then
			names[#names + 1] = ClassName(def)
		end
	end
	return table.concat(names, ", ")
end

------------------------------------------------------------------------
-- A set's bonuses
------------------------------------------------------------------------

-- (a bonus whose text the game hasn't loaded yet: asked for, the tab drawn again when it comes)
local requested = {}
local spells = CreateFrame("Frame")
pcall(spells.RegisterEvent, spells, "SPELL_DATA_LOAD_RESULT")
pcall(spells.RegisterEvent, spells, "SPELL_TEXT_UPDATE")
spells:SetScript("OnEvent", function(_, _, id)
	if id and requested[id] then
		requested[id] = nil
		ns.SoonRefresh()
	end
end)

local function BonusText(spell)
	local text = GetSpellDescription and GetSpellDescription(spell)
	if type(text) == "string" and text ~= "" then
		return text
	end
	if not requested[spell] then
		requested[spell] = true
		if C_Spell and C_Spell.RequestLoadSpellData then
			pcall(C_Spell.RequestLoadSpellData, spell)
		end
	end
	return Views.SpellName(spell)
end

local function BonusLine(count, text)
	local format = _G.ITEM_SET_BONUS_GRAY
	if type(format) ~= "string" or not format:find("%d", 1, true) then
		format = L["(%d) Set: %s"]
	end
	return format:format(count, text)
end

------------------------------------------------------------------------
-- Its pieces
------------------------------------------------------------------------

-- (the player's bags and bank, and what they wear)
local function Has(id)
	local GetItemCount = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
	return GetItemCount and (GetItemCount(id, true) or 0) > 0 or false
end

local function Worn(id)
	local IsEquippedItem = (C_Item and C_Item.IsEquippedItem) or _G.IsEquippedItem
	return IsEquippedItem and IsEquippedItem(id) and true or false
end

-- A waypoint to where a piece no other list holds comes from (SetSources): its first vendor,
-- quest giver, creature or chest whose place is known.
local function OwnWaypoint(own)
	for _, source in ipairs(own or {}) do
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

local function OwnPlaced(own)
	for _, source in ipairs(own or {}) do
		local ref = Views.OriginRef(source)
		if ref and select(2, ns.Place(ref)) then
			return true
		end
	end
	return false
end

-- A piece's cell: where it comes from under its name (the lists' first source, else its own),
-- all of them in its tooltip; a check at the right end when the player has it.
local function PieceEntry(id)
	local list = Views.Sources(id)
	local own = not list and ns.SetSources and ns.SetSources[id] or nil
	local lines, first = {}, nil
	for _, source in ipairs(list or own or {}) do
		local text = list and Views.SourceText(source) or Views.OriginText(source)
		if text then
			first = first or text
			if #lines >= 8 then
				lines[#lines + 1] = { "…", 0.7, 0.7, 0.7 }
				break
			end
			lines[#lines + 1] = { text, 0.8, 0.8, 0.8 }
		end
	end
	if list then
		lines[#lines + 1] = { L["Click: where it comes from"], 0.5, 0.5, 0.5 }
	elseif OwnPlaced(own) then
		lines[#lines + 1] = { L["Click: waypoint"], 0.5, 0.5, 0.5 }
	end
	return Views.ItemEntry(id, nil, {
		sub2 = first or L["Where it comes from isn't known"],
		right = Has(id) and CHECK or nil,
		lines = lines,
		onPlainClick = function()
			if list then
				ns.Browser:Open(ns.SourceTarget(list[1]))
			else
				OwnWaypoint(own)
			end
		end,
	})
end

-- A set's entries: its header (how many of its slots the player has a piece for), its bonuses,
-- its pieces (those that pass the quality filter and the search: all of them when its name
-- matches). false when none is shown.
local function SetEntries(entries, set, filter)
	local named = Widgets.Matches(filter, Views.SetName(set.id), set.name)
	local cells = {}
	local slots, have, worn = {}, {}, 0
	for _, id in ipairs(set.items) do
		local slot = Views.ItemSection(id)
		slots[slot] = true
		if Has(id) then
			have[slot] = true
		end
		if Worn(id) then
			worn = worn + 1
		end
		if Views.ItemShown(id, named and "" or filter) then
			cells[#cells + 1] = PieceEntry(id)
		end
	end
	if #cells == 0 then
		return false
	end
	local total, owned = 0, 0
	for slot in pairs(slots) do
		total = total + 1
		if have[slot] then
			owned = owned + 1
		end
	end
	local right = owned .. "/" .. total
	if set.side and set.side ~= (ns.PlayerSide() or 1) then
		right = ns.SideName(set.side) .. "  " .. right
	end
	entries[#entries + 1] = Header(Views.SetName(set.id), right)
	local bonus = set.bonus or {}
	for i = 1, #bonus, 2 do
		entries[#entries + 1] = {
			kind = "text",
			text = BonusLine(bonus[i], BonusText(bonus[i + 1])),
			font = "GameFontHighlightSmall",
			textColor = worn >= bonus[i] and ACTIVE or INACTIVE,
		}
	end
	for _, cell in ipairs(cells) do
		entries[#entries + 1] = cell
	end
	return true
end

------------------------------------------------------------------------
-- The tab
------------------------------------------------------------------------

Providers.sets = {
	label = L["Sets"],
	-- (the classes, the player's marked to open first; then the kinds of the sets anyone wears)
	Nav = function(filter)
		local entries = {}
		local mine = select(3, UnitClass("player"))
		local header = false
		for _, def in ipairs(CLASSES) do
			local key = "class:" .. def[1]
			local count = Count(key)
			local name = ClassName(def)
			if count > 0 and Widgets.Matches(filter, name, def[3]) then
				if not header then
					entries[#entries + 1] = Header(L["Classes"])
					header = true
				end
				local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[def[2]]
				entries[#entries + 1] = {
					key = key,
					text = name,
					icon = "Interface\\Icons\\ClassIcon_" .. def[3],
					right = tostring(count),
					fit = def[1] == mine,
					textColor = color and { color.r, color.g, color.b } or nil,
				}
			end
		end
		header = false
		for _, def in ipairs(KINDS) do
			local key = "kind:" .. def[1]
			local count = Count(key)
			if count > 0 and Widgets.Matches(filter, def[2]) then
				if not header then
					entries[#entries + 1] = Header(L["Other sets"])
					header = true
				end
				entries[#entries + 1] = { key = key, text = def[2], icon = def[3], right = tostring(count) }
			end
		end
		return entries
	end,
	Content = function(key, filter)
		filter = filter or ""
		local class = ClassDef(tonumber(tostring(key):match("^class:(%d+)$")))
		local kind = KindDef(tostring(key):match("^kind:(%a)$"))
		if not (class or kind) then
			return "", "", {}
		end
		-- (the player's side's sets and both sides' first, in the data's order: by level; the
		-- other side's after them)
		local mine = ns.PlayerSide() or 1
		local first, later = {}, {}
		for _, set in ipairs(ns.Sets) do
			if OnPage(set, key) then
				local list = (set.side and set.side ~= mine) and later or first
				list[#list + 1] = set
			end
		end
		local entries = {}
		for _, list in ipairs({ first, later }) do
			for _, set in ipairs(list) do
				SetEntries(entries, set, filter)
			end
		end
		if #entries == 0 then
			entries[1] = Note(L["Nothing here matches."])
		end
		local title = class and ClassName(class) or kind[2]
		return title, L["%d sets"]:format(#first + #later), entries
	end,
}
