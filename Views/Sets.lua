-- The Sets tab: the item sets WoW Forever has (Data/Sets.lua), a page for each class (the player's
-- opens first) and one for each kind of the sets anyone wears (made by a profession, PvP, dropped,
-- other). A set on its page: its name and how many of its slots the player has a piece for, its
-- tier and spec variants, then its pieces, each with where it comes from; a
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
-- Forever uses a single set ID for the base and all specialised T0.5
-- pieces. Use confirmed item ranges, never a translated name or slot order.
local T = ns.DanpielUI.Text
local roles = {
	base = T("Base", "Базовый", "Basis", "Base"), damage = T("Damage", "Урон", "Schaden", "Dégâts"),
	heal = T("Healing", "Исцеление", "Heilung", "Soins"), tank = T("Protection", "Защита", "Schutz", "Protection"),
	ret = T("Retribution", "Воздаяние", "Vergeltung", "Vindicte"), shadow = T("Shadow", "Тьма", "Schatten", "Ombre"),
	balance = T("Balance", "Баланс", "Gleichgewicht", "Équilibre"), bear = T("Bear", "Медведь", "Bär", "Ours"), cat = T("Cat", "Кошка", "Katze", "Félin"),
	enhance = T("Enhancement", "Совершенствование", "Verstärkung", "Amélioration"), elemental = T("Elemental", "Стихии", "Elementar", "Élémentaire"),
}
local variants = {
	[1667] = { 226772, "balance", "heal", "cat", "bear" },
	[1669] = { 226881, "damage" }, [1671] = { 226929, "damage" },
	[1673] = { 226969, "ret", "heal", "tank" }, [1675] = { 226945, "heal", "shadow" },
	[1676] = { 226825, "damage" }, [1679] = { 227001, "elemental", "heal", "enhance" },
	[1681] = { 226905, "damage" }, [1778] = { 226857, "damage", "tank" },
}
local tierOne = {
	[2098]="damage", [2099]="damage", [2100]="damage", [2101]="damage",
	[2102]="damage", [2103]="tank", [2104]="heal", [2105]="shadow",
	[2106]="ret", [2107]="heal", [2108]="tank",
	[2109]="heal", [2110]="enhance", [2111]="elemental",
	[2112]="heal", [2113]="bear", [2114]="balance", [2115]="cat",
}
function Views.SetTier(id)
	if variants[id] then return "T0.5" end
	if tierOne[id] then return "T1" end
	if id >= 181 and id <= 189 then return "T0" end
end

function Views.SetRole(setID, item)
	local def = variants[setID]
	if not def then return roles[tierOne[setID]] end
	-- Feralheart skips 226800 between the legs and helm.
	if setID == 1667 and item > 226800 then item = item - 1 end
	local group = math.floor((item - def[1]) / 8) + 2
	return roles[group >= 2 and def[group] or "base"]
end

-- Its pieces
------------------------------------------------------------------------

-- (the player's bags and bank, and what they wear)
local function Has(id)
	local GetItemCount = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
	return GetItemCount and (GetItemCount(id, true) or 0) > 0 or false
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
	local own = ns.SetSources and ns.SetSources[id] or nil
	-- (a piece the lists know only as creatures' drops: its own sources say more, vendors and quests too)
	if list and own and Views.OnlyDrops(list) then
		list = nil
	end
	own = not list and own or nil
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
				ns.GoToSource(list[1], function(...)
					ns.Browser:Open(...)
				end)
			else
				OwnWaypoint(own)
			end
		end,
	})
end

-- A set's entries: its header (how many of its slots the player has a piece for), its variants,
-- its pieces (those that pass the quality filter and the search: all of them when its name
-- matches). false when none is shown.
local function SetEntries(entries, set, filter)
	local named = Widgets.Matches(filter, Views.SetName(set.id), set.name)
	local cells = {}
	local slots, have = {}, {}
	for _, id in ipairs(set.items) do
		local slot = Views.ItemSection(id)
		slots[slot] = true
		if Has(id) then
			have[slot] = true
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
	local tier = Views.SetTier(set.id)
	local title = (tier and tier .. "  ·  " or "") .. Views.SetName(set.id)
	if tierOne[set.id] then title = title .. "  /  " .. roles[tierOne[set.id]] end
	entries[#entries + 1] = Header(title, right)
	local def = variants[set.id]
	if def then
		local groups = {}
		for _, cell in ipairs(cells) do
			local role = Views.SetRole(set.id, cell.item)
			groups[role] = groups[role] or {}
			table.insert(groups[role], cell)
		end
		for i = 1, #def do
			local role = roles[i == 1 and "base" or def[i]]
			if groups[role] then
				entries[#entries + 1] = { band = true, text = role, spec = role, height = 24,
					textColor = ns.DanpielUI.accent, right = tostring(#groups[role]) }
				for _, cell in ipairs(groups[role]) do entries[#entries + 1] = cell end
			end
		end
	else
		for _, cell in ipairs(cells) do entries[#entries + 1] = cell end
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
	Content = function(key, filter, state)
		filter = filter or ""
		local class = ClassDef(tonumber(tostring(key):match("^class:(%d+)$")))
		local kind = KindDef(tostring(key):match("^kind:(%a)$"))
		if not (class or kind) then
			return "", "", {}
		end
		-- (the player's side's sets and both sides' first, in the data's order: by level; the
		-- other side's after them, when the settings show the other side's)
		local mine = ns.PlayerSide() or 1
		local first, later = {}, {}
		local tier = class and state and state.part or "all"
		for _, set in ipairs(ns.Sets) do
			if OnPage(set, key) and (tier == "all" or Views.SetTier(set.id) == tier)
				and (not set.side or set.side == mine or ns.db.otherFaction) then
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
		return title, L["%d sets"]:format(#first + #later), entries, class and { tiers = true, selected = tier } or nil
	end,
}
