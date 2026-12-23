-- dLootTable: the addon's state and the helpers every view uses. Settings, events, the slash
-- command and the addon compartment; names in the player's language (the game's own where it has
-- them, Data/Names/<locale>.lua for what it only has in its tables); items and quests the game
-- loads on demand; waypoints.

local addonName, ns = ...
local L = ns.L

ns.name = addonName
ns.Names = ns.Names or {}

local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
ns.version = (GetMetadata and GetMetadata(addonName, "Version")) or "dev"

local DEFAULTS = {
	tab = "dungeons",       -- the browser's tab
	selected = {},          -- per tab: the key of what it shows
	minQuality = 0,         -- items below it are left out of lists
	dock = false,           -- the loot panel beside OpenMap's dungeon maps
	inOpenMap = true,       -- the loot table in OpenMap's dungeon panel, its Loot tab
	minimap = { hide = false, minimapPos = 215 },   -- the button on the minimap's edge (LibDBIcon's keys)
	tooltip = true,         -- drop sources in item tooltips
	favoriteAlert = true,   -- a notice when a starred item is in the loot or rolled for
	sellPrice = true,       -- the game's own "Sell Price:" line in item tooltips (off: hidden)
	otherFaction = false,   -- the other faction's quests, PvP rewards and reputations
	otherClasses = false,   -- quests of other classes
	collapsed = {},         -- loot sections folded: [map:boss] = true / false
	window = nil,           -- the browser's place: { point, x, y }
	dockTab = "loot",
	instanceTab = "loot",
}

local function CopyDefaults(into, from)
	for key, value in pairs(from) do
		if into[key] == nil then
			if type(value) == "table" then
				into[key] = {}
				CopyDefaults(into[key], value)
			else
				into[key] = value
			end
		end
	end
end

------------------------------------------------------------------------
-- Callbacks between the modules: ns.On(event, fn), ns.Fire(event, ...)
------------------------------------------------------------------------

local handlers = {}

function ns.On(event, fn)
	handlers[event] = handlers[event] or {}
	table.insert(handlers[event], fn)
end

function ns.Fire(event, ...)
	for _, fn in ipairs(handlers[event] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok then
			geterrorhandler()(err)
		end
	end
end

-- "Changed" once, a moment after a burst of item and quest data arriving.
local refreshPending = false
function ns.SoonRefresh()
	if refreshPending then
		return
	end
	refreshPending = true
	C_Timer.After(0.25, function()
		refreshPending = false
		ns.Fire("Changed")
	end)
end

------------------------------------------------------------------------
-- Names in the player's language
------------------------------------------------------------------------

local function Localized(kind, id)
	local names = ns.Names[kind]
	return names and id and names[id]
end

local wingCount
local function WingsOf(map)
	if not wingCount then
		wingCount = {}
		for _, inst in ipairs(ns.Instances) do
			wingCount[inst.map] = (wingCount[inst.map] or 0) + 1
		end
	end
	return wingCount[map] or 0
end

ns.On("Instances", function()
	wingCount = nil
end)

function ns.InstanceName(inst)
	if inst.world then
		return L["World Bosses"]
	end
	local name = Localized("inst", inst.gfa and inst.gfa[1])
	if name then
		return name
	end
	if WingsOf(inst.map) == 1 and GetLocale():sub(1, 2) ~= "en" and GetRealZoneText then
		local zone = GetRealZoneText(inst.map)
		if zone and zone ~= "" then
			return zone
		end
	end
	return inst.name
end

function ns.BossName(boss)
	if boss.trash then
		return L["Trash mobs"]
	elseif boss.shared then
		return L["Shared loot"]
	end
	-- (the library's first: a few raid bosses go by the name players call them, not the game's own, which
	-- Data/Names has)
	local lib = boss.enc and ns.LootLibrary and ns.LootLibrary()
	local names = lib and lib.names and lib.names.encounter
	local name = names and names[boss.enc] or Localized("boss", boss.enc)
	if name then
		return name
	end
	-- (a boss without an encounter, or one whose name the data has only in another language, a
	-- hotfix's: its creature's name, as the game gives it)
	if boss.npc and (not boss.enc or boss.lang and boss.lang ~= GetLocale()) then
		return ns.NPCName(boss.npc[1], boss.name)
	end
	return L[boss.name]
end

-- the names a boss is looked for by besides its own: English, and the game's own where it goes by another
-- (Anara Chillwind is the game's Priestess of the Eclipse), English and in the player's language
function ns.BossAliases(boss)
	return boss.name, boss.gameName, not boss.trash and not boss.shared and Localized("boss", boss.enc) or nil
end

-- a boss's place in a map's places (Data/Maps.lua), which are by the game's names
function ns.BossPlace(places, boss)
	return places and places[boss.gameName or boss.name]
end

function ns.EventName(event)
	return Localized("event", event.id) or event.name
end

function ns.SkillName(prof)
	return Localized("skill", prof.id) or prof.name
end

-- (the client's own name in the game's language, as LibForeverFactions has it; else the game's)
function ns.FactionName(id, english)
	local lib = LibStub and LibStub("LibForeverFactions-1.0", true)
	local names = lib and lib.names and lib.names.faction
	local name = names and id and names[id]
	if name then
		return name
	end
	if C_Reputation and C_Reputation.GetFactionDataByID then
		local ok, data = pcall(C_Reputation.GetFactionDataByID, id)
		if ok and type(data) == "table" and data.name and data.name ~= "" then
			return data.name
		end
	elseif GetFactionInfoByID then
		local name2 = GetFactionInfoByID(id)
		if name2 and name2 ~= "" then
			return name2
		end
	end
	return english or ("#" .. tostring(id))
end

-- The player's standing with a faction (1 Hated .. 8 Exalted), or nil before meeting it.
function ns.Standing(id)
	if C_Reputation and C_Reputation.GetFactionDataByID then
		local ok, data = pcall(C_Reputation.GetFactionDataByID, id)
		if ok and type(data) == "table" and data.reaction then
			return data.reaction
		end
	elseif GetFactionInfoByID then
		local _, _, standing = GetFactionInfoByID(id)
		return standing
	end
end

function ns.StandingName(standing)
	return _G["FACTION_STANDING_LABEL" .. tostring(standing)] or tostring(standing)
end

-- In an instance or a fight the game hands some values over as secrets (a tooltip's text, a unit's
-- GUID): type() still says "string", but an addon may only show them, never compare, parse or keep
-- them. True for one of those.
function ns.Secret(value)
	return issecretvalue ~= nil and issecretvalue(value) == true
end

-- A creature's name: the game's own when it has seen the creature (its tooltip), else the data's
-- English one.
local npcNames = {}
local CreatureLink = "unit:Creature-0-0-0-0-%d-0000000000"

function ns.NPCName(id, fallback)
	if not id then
		return fallback or "?"
	end
	local name = npcNames[id]
	if name then
		return name
	end
	-- (in English the data's names will do, where it has the creature)
	if (GetLocale():sub(1, 2) ~= "en" or not ns.NPCs[id]) and C_TooltipInfo and C_TooltipInfo.GetHyperlink then
		local ok, data = pcall(C_TooltipInfo.GetHyperlink, CreatureLink:format(id))
		local line = ok and type(data) == "table" and data.lines and data.lines[1]
		local text = line and line.leftText
		-- (a secret name goes unread: the data's stands in, and the tooltip is asked again next time)
		if type(text) == "string" and not ns.Secret(text) and text ~= "" then
			npcNames[id] = text
			return text
		end
	end
	local npc = ns.NPCs[id]
	return (npc and npc[1]) or fallback or ("#" .. id)
end

function ns.ObjectName(id)
	local object = ns.Objects[id]
	return object and object[1] or ("#" .. id)
end

function ns.MapName(uiMap)
	local info = uiMap and C_Map.GetMapInfo(uiMap)
	return info and info.name
end

-- Where a quest giver or ender is: "n123" (a creature), "o456" (an object), "i789" (an item):
-- its name, the map and the place, and what kind it is.
function ns.Place(ref)
	local kind, id = ref:sub(1, 1), tonumber(ref:sub(2))
	if kind == "i" then
		return ns.ItemName(id), nil, nil, nil, "item", id
	end
	local record = (kind == "o" and ns.Objects or ns.NPCs)[id]
	local name = kind == "o" and ns.ObjectName(id) or ns.NPCName(id)
	if record and record[2] then
		return name, record[2], record[3], record[4], kind == "o" and "object" or "npc", id
	end
	return name, nil, nil, nil, kind == "o" and "object" or "npc", id
end

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------

local Item = C_Item or {}
local GetItemInfo = Item.GetItemInfo or _G.GetItemInfo
local GetItemInfoInstant = Item.GetItemInfoInstant or _G.GetItemInfoInstant
local GetItemIconByID = Item.GetItemIconByID or _G.GetItemIconByID
local RequestLoadItem = Item.RequestLoadItemDataByID

local requested = {}
-- (the names' warm-up below: false, an item it has still to ask for; true, asked)
local warming, warmed = {}, false

local function Request(id)
	if RequestLoadItem and not requested[id] then
		requested[id] = true
		pcall(RequestLoadItem, id)
		if warming[id] == false then
			warming[id] = true   -- (asked now: the warm-up leaves it)
		end
	end
end

-- name, quality, icon, link: the game's when it has the item, else the data's (and the game asked).
function ns.Item(id)
	local name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
	if name then
		return name, quality or ns.ItemQuality[id] or 1, icon or (GetItemIconByID and GetItemIconByID(id)) or 134400, link
	end
	Request(id)
	icon = GetItemIconByID and GetItemIconByID(id) or nil
	return ns.ItemNames[id] or ("item:" .. id), ns.ItemQuality[id] or 1, icon or 134400, nil
end

function ns.ItemName(id)
	return (ns.Item(id))
end

-- Every item the data lists asked of the game in the background, a few dozen a moment, so the
-- search finds them by their names in the player's language (it knows only the English ones of
-- items the game hasn't sent); "ItemNames" a moment after a batch of them arrived. Once a session,
-- on the first search.
local IsCached = Item.IsItemDataCachedByID
local namesPending = false

local function NamesArrived()
	if namesPending then
		return
	end
	namesPending = true
	C_Timer.After(0.5, function()
		namesPending = false
		ns.Fire("ItemNames")
	end)
end

function ns.WarmItemNames()
	if warmed or not RequestLoadItem then
		return
	end
	warmed = true
	local ids = {}
	for id in pairs(ns.ItemQuality) do
		if not (IsCached and IsCached(id)) then
			ids[#ids + 1] = id
			warming[id] = false
		end
	end
	table.sort(ids)
	local at = 0
	local ticker
	ticker = C_Timer.NewTicker(0.05, function()
		for _ = 1, 40 do
			at = at + 1
			local id = ids[at]
			if not id then
				ticker:Cancel()
				return
			end
			if warming[id] == false then
				warming[id] = true
				pcall(RequestLoadItem, id)
			end
		end
	end)
end

function ns.Quality(id)
	local _, _, quality = GetItemInfo(id)
	return quality or ns.ItemQuality[id] or 1
end

function ns.QualityColor(quality)
	local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	if color then
		return color.r, color.g, color.b, color.hex
	end
	return 1, 1, 1, "|cffffffff"
end

-- The item's name in its quality's colour.
function ns.ItemText(id)
	local name, quality = ns.Item(id)
	local _, _, _, hex = ns.QualityColor(quality)
	return (hex or "|cffffffff") .. name .. "|r"
end

-- The item's class, subclass and slot (INVTYPE_HEAD), from the client's own tables: nil when the
-- client doesn't know it.
function ns.ItemClass(id)
	if not GetItemInfoInstant then
		return nil
	end
	local _, _, _, equipLoc, _, classID, subClassID = GetItemInfoInstant(id)
	return classID, subClassID, equipLoc
end

-- The name of its subclass, as the game gives it ("Daggers", "Leather").
function ns.ItemSubName(id)
	if not GetItemInfoInstant then
		return nil
	end
	local _, _, subType = GetItemInfoInstant(id)
	return subType ~= "" and subType or nil
end

-- The level the item needs, when the game has it and it's above 1.
function ns.ItemMinLevel(id)
	local _, _, _, _, level = GetItemInfo(id)
	return level and level > 1 and level or nil
end

local HANDS = { INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_2HWEAPON = true }

-- "Leather / Head" / "Daggers / Main Hand" / "Recipe / Tailoring" / "Quest": what kind of item it
-- is, from the client's own tables.
function ns.ItemKind(id)
	if not GetItemInfoInstant then
		return nil
	end
	local _, itemType, subType, equipLoc, _, classID = GetItemInfoInstant(id)
	local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
	local hasSub = subType and subType ~= "" and subType ~= itemType
	if slot and hasSub and classID == 2 then
		return HANDS[equipLoc] and (subType .. " / " .. slot) or subType
	elseif slot and hasSub and subType ~= _G.MISCELLANEOUS then
		return subType .. " / " .. slot
	elseif slot then
		return slot
	end
	if hasSub and classID == 9 then
		return itemType .. " / " .. subType
	elseif hasSub then
		return subType
	end
	return itemType
end

-- What the item is, in two parts for the loot grid: its tag, the slot it's worn in ("Head",
-- "Main Hand") or, when it isn't worn, its category as the professions sort them ("Potion",
-- "Cloth", a recipe's "Tailoring"); and its kind under its name ("Leather", "Daggers", "Consumable").
-- nil, nil when the client doesn't know the item.
function ns.ItemSlot(id)
	if not GetItemInfoInstant then
		return nil, nil
	end
	local _, itemType, subType, equipLoc, _, classID = GetItemInfoInstant(id)
	local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
	if slot == "" then
		slot = nil
	end
	local hasSub = subType and subType ~= "" and subType ~= itemType
	if slot then
		if hasSub and subType ~= _G.MISCELLANEOUS and subType ~= slot then
			return slot, subType
		end
		return slot, itemType
	end
	if hasSub then
		return subType, itemType
	end
	return nil, itemType
end

-- Chance as players see it: "12%", "~12%" for the classic table's figure, nil when not known.
function ns.ChanceText(chance)
	if not chance or chance == 0 then
		return nil
	end
	local value = math.abs(chance)
	local text
	if value >= 10 then
		text = ("%d%%"):format(math.floor(value + 0.5))
	elseif value >= 1 then
		text = ("%.1f%%"):format(value)
	else
		text = ("%.2f%%"):format(value)
	end
	return chance < 0 and ("~" .. text) or text
end

-- Shift-click links, ctrl-click tries it on: as the game's own item buttons. True when the click
-- was one of those.
function ns.ItemClick(id)
	local _, _, _, link = ns.Item(id)
	if link then
		if HandleModifiedItemClick and HandleModifiedItemClick(link) then
			return true
		end
		if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
			return ChatEdit_InsertLink(link)
		end
		return false
	end
	-- not loaded yet (ns.Item asked the game for it): trying it on works with the bare item string;
	-- a chat link needs the game's own, so that click waits for the next one
	if IsModifiedClick and IsModifiedClick("DRESSUP") and DressUpItemLink then
		DressUpItemLink("item:" .. id)
		return true
	end
	return IsModifiedClick and IsModifiedClick("CHATLINK") or false
end

------------------------------------------------------------------------
-- Quests
------------------------------------------------------------------------

local QuestLog = C_QuestLog or {}
local questRequested = {}

function ns.QuestTitle(id)
	local title = QuestLog.GetTitleForQuestID and QuestLog.GetTitleForQuestID(id)
	if title and title ~= "" then
		return title
	end
	if QuestLog.RequestLoadQuestByID and not questRequested[id] then
		questRequested[id] = true
		pcall(QuestLog.RequestLoadQuestByID, id)
	end
	local quest = ns.Quests[id]
	return quest and quest.t or ("#" .. id)
end

function ns.QuestDone(id)
	return QuestLog.IsQuestFlaggedCompleted and QuestLog.IsQuestFlaggedCompleted(id) or false
end

function ns.QuestActive(id)
	if QuestLog.GetLogIndexForQuestID then
		return QuestLog.GetLogIndexForQuestID(id) ~= nil
	end
	return QuestLog.IsOnQuest and QuestLog.IsOnQuest(id) or false
end

-- "done", "active", "ready" (can be taken now), "low" (level too low) or "locked" (quests first).
function ns.QuestState(id)
	if ns.QuestDone(id) then
		return "done"
	elseif ns.QuestActive(id) then
		return "active"
	end
	local quest = ns.Quests[id]
	if quest then
		for _, pre in ipairs(quest.p or {}) do
			if not ns.QuestDone(pre) then
				return "locked"
			end
		end
		if quest.a then
			local any = false
			for _, pre in ipairs(quest.a) do
				if ns.QuestDone(pre) then
					any = true
					break
				end
			end
			if not any then
				return "locked"
			end
		end
		if quest.m and quest.m > UnitLevel("player") then
			return "low"
		end
	end
	return "ready"
end

local SIDE = { Alliance = 1, Horde = 2 }

-- The player's side: 1 the Alliance, 2 the Horde (nil before the game says).
function ns.PlayerSide()
	return SIDE[UnitFactionGroup("player") or ""]
end

-- A side's name in the player's language: 1 the Alliance, 2 the Horde.
function ns.SideName(side)
	local name = side == 1 and _G.FACTION_ALLIANCE or _G.FACTION_HORDE
	return type(name) == "string" and name ~= "" and name or (side == 1 and "Alliance" or "Horde")
end

-- The side an item is for, 1 the Alliance, 2 the Horde; nil for both sides' and for the items that have
-- no side: what PvP gives as LibForeverLoot marks it (GetItemSide), else as the addon's own data does
-- (what honor buys).
local honorSides
function ns.ItemSide(id)
	local lib = ns.LootLibrary and ns.LootLibrary()
	if lib and lib.GetPvPItem then
		local pvp = lib:GetPvPItem(id)
		if pvp then
			return SIDE[pvp.side or ""]
		end
	end
	if not honorSides then
		honorSides = {}
		for _, row in ipairs(ns.PvP and ns.PvP.honor or {}) do
			if row[4] and row[4] ~= 0 then
				honorSides[row[1]] = row[4]
			end
		end
	end
	return honorSides[id]
end

-- Whether the player's side can get an item (the settings can show the other side's too).
function ns.ItemForMe(id)
	if ns.db.otherFaction then
		return true
	end
	local side, mine = ns.ItemSide(id), ns.PlayerSide()
	return not (side and mine and side ~= mine)
end

-- Whether the player's side can earn a faction's reputation (LibForeverFactions' side: the Alliance's
-- cities are the Horde's enemies), or the settings show the other side's too.
function ns.FactionForMe(faction)
	if ns.db.otherFaction or not faction or not faction.side then
		return true
	end
	local mine = ns.PlayerSide()
	return not mine or faction.side == mine
end

-- Whether the player's character can do it: their side and class (the settings can show the rest).
function ns.QuestForMe(id)
	local quest = ns.Quests[id]
	if not quest then
		return false
	end
	if quest.f and not ns.db.otherFaction then
		local side = ns.PlayerSide()
		if side and side ~= quest.f then
			return false
		end
	end
	if quest.c and quest.c ~= 0 and not ns.db.otherClasses then
		local _, _, classID = UnitClass("player")
		if classID and bit.band(quest.c, bit.lshift(1, classID - 1)) == 0 then
			return false
		end
	end
	return true
end

-- The quests that follow each quest (whose quests-first include it), built once.
local following
function ns.QuestsAfter(id)
	if not following then
		following = {}
		for qid, quest in pairs(ns.Quests) do
			for _, list in ipairs({ quest.p or {}, quest.a or {}, quest.b or {} }) do
				for _, pre in ipairs(list) do
					following[pre] = following[pre] or {}
					table.insert(following[pre], qid)
				end
			end
		end
		for _, list in pairs(following) do
			table.sort(list)
		end
	end
	return following[id] or {}
end

------------------------------------------------------------------------
-- Waypoints
------------------------------------------------------------------------

function ns.Waypoint(uiMap, x, y, title)
	if not (uiMap and x and y) then
		return false
	end
	local tomtom = _G.TomTom
	if tomtom and tomtom.AddWaypoint then
		local ok = pcall(tomtom.AddWaypoint, tomtom, uiMap, x, y, { title = title, from = "dLootTable" })
		if ok then
			return true
		end
	end
	if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(uiMap) then
		ns.Print(L["The game can't put a waypoint on that map."])
		return false
	end
	if UiMapPoint and C_Map.SetUserWaypoint then
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMap, x, y))
		if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
			C_SuperTrack.SetSuperTrackedUserWaypoint(true)
		end
		ns.Print(L["Waypoint: %s, %s (%.1f, %.1f)"]:format(title or "?", ns.MapName(uiMap) or "?", x * 100, y * 100))
		return true
	end
	return false
end

-- Polestar (the leveling guides' addon), where the player has it and hasn't hidden it or cut it down to
-- its lite mode; read when it's asked for: it may load after us.
function ns.Polestar()
	local polestar = _G.Polestar
	if type(polestar) ~= "table" then
		return nil
	end
	for _, off in ipairs({ "Hidden", "LiteMode" }) do
		if type(polestar[off]) == "function" then
			local ok, is = pcall(polestar[off])
			if not ok or is then
				return nil
			end
		end
	end
	return polestar
end

-- Whether Polestar can make a guide to a quest (its Lookup, which the player can turn off).
function ns.PolestarGuides()
	local polestar = ns.Polestar()
	if not (polestar and type(polestar.Lookup) == "table" and type(polestar.Lookup.Guide) == "function") then
		return false
	end
	local ok, on = pcall(polestar.Get, "lookup.enabled")
	return ok and on and true or false
end

-- Opens Polestar's guide to a quest in a tab of its own (the player's leveling guide keeps its): one
-- of its own guides that has the quest, else one it makes, from the first quest still needed before
-- it; its arrow leads there. As its "Start quest guide" in the quest log's menu does. True when it's
-- open, else false and why ("tabs": it has no room for another).
function ns.PolestarGuide(quest)
	if not ns.PolestarGuides() then
		return false
	end
	local polestar = ns.Polestar()
	local ok, guide, why = pcall(polestar.Lookup.Guide, "quest", quest)
	if not (ok and guide) then
		return false, ok and why or nil
	end
	-- (its guide window, where the player closed it)
	pcall(polestar.Set, "ui.shown", true)
	return true
end

-- Leads to a place: Polestar's arrow and route, else a waypoint (TomTom's or the game's).
function ns.LeadTo(uiMap, x, y, title)
	local polestar = ns.Polestar()
	local nav = polestar and type(polestar.Nav) == "table" and polestar.Nav.API
	if uiMap and x and y and type(nav) == "table" and nav.version == 1 and type(nav.Navigate) == "function" then
		local ok, set = pcall(nav.Navigate, "dLootTable", uiMap, x, y, title)
		if ok and set then
			ns.Print(L["Waypoint: %s, %s (%.1f, %.1f)"]:format(title or "?", ns.MapName(uiMap) or "?", x * 100, y * 100))
			return true
		end
	end
	return ns.Waypoint(uiMap, x, y, title)
end

-- A place as a line of text: "Name — Zone (45.2, 61.0)".
function ns.PlaceText(ref)
	local name, uiMap, x, y, kind = ns.Place(ref)
	if kind == "item" then
		return L["Item: %s"]:format(name)
	end
	local zone = ns.MapName(uiMap)
	if zone and x then
		return ("%s — %s (%.0f, %.0f)"):format(name, zone, x * 100, y * 100)
	elseif zone then
		return ("%s — %s"):format(name, zone)
	end
	return name
end

------------------------------------------------------------------------
-- Messages, slash command, addon compartment
------------------------------------------------------------------------

function ns.Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cffe6b85cdLootTable|r: " .. tostring(text))
end

function ns.Toggle(tab, key)
	if ns.Browser then
		ns.Browser:Toggle(tab, key)
	end
end

-- (the key binding, Bindings.xml)
_G.BINDING_HEADER_DLOOTTABLE = "dLootTable"
_G.BINDING_NAME_DLOOTTABLE_TOGGLE = L["Open or close dLootTable"]
function _G.dLootTable_Toggle()
	ns.Toggle()
end

function _G.dLootTable_OnAddonCompartmentClick()
	ns.Toggle()
end

function _G.dLootTable_OnAddonCompartmentEnter(_, button)
	GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
	GameTooltip:AddLine("dLootTable", 1, 0.82, 0)
	GameTooltip:AddLine(L["Dungeon loot, quests and chains, professions, factions, PvP and holidays."], 1, 1, 1, true)
	GameTooltip:AddLine(L["Click: open or close"], 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

function _G.dLootTable_OnAddonCompartmentLeave()
	GameTooltip:Hide()
end

local function SetFlag(key, label, value)
	if value == nil then
		ns.db[key] = not ns.db[key]
	else
		ns.db[key] = value
	end
	ns.Print(("%s: %s"):format(label, ns.db[key] and L["on"] or L["off"]))
	ns.Fire("Settings")
	ns.Fire("Changed")
end
ns.SetFlag = SetFlag

SLASH_DLOOTTABLE1 = "/dlt"
SLASH_DLOOTTABLE2 = "/dloottable"
SlashCmdList.DLOOTTABLE = function(message)
	local command = strtrim((message or ""):lower())
	if command == "dock" then
		SetFlag("dock", L["Loot beside OpenMap's dungeon maps"])
	elseif command == "openmap" then
		SetFlag("inOpenMap", L["Loot table in OpenMap's Loot tab"])
	elseif command == "minimap" then
		ns.SetMinimapButton(ns.db.minimap.hide)
	elseif command == "tooltip" then
		SetFlag("tooltip", L["Drop sources in item tooltips"])
	elseif command == "sellprice" then
		SetFlag("sellPrice", L["The game's sell price line in item tooltips"])
	elseif command:match("^group") then
		-- (the windows' grouping: one named, else the next)
		local mode = command:match("^group%s+(%a+)$")
		local known = false
		for _, m in ipairs(ns.Views.GROUPINGS) do
			known = known or m == mode
		end
		if known then
			ns.db.groupBy = mode
			ns.Fire("Changed")
		elseif ns.Browser and ns.Browser.StepGrouping then
			ns.Browser:StepGrouping(1)
		end
		ns.Print(("%s: %s"):format(L["Grouping"], ns.Views.Grouping()))
	elseif command == "flat" then
		ns.Skin:SetFlat(not ns.Skin:Flat())
		ns.Print(("%s: %s"):format(L["Flat look (EllesmereUI's colours when it's installed)"], ns.Skin:Flat() and L["on"] or L["off"]))
	elseif command == "reset" then
		ns.db.window = nil
		ns.Fire("ResetWindow")
		ns.Print(L["The window is back in the middle of the screen."])
	elseif command == "help" or command == "?" then
		ns.Print("/dlt — " .. L["open or close"])
		ns.Print("/dlt openmap — " .. L["Loot table in OpenMap's Loot tab"])
		ns.Print("/dlt dock — " .. L["Loot beside OpenMap's dungeon maps"])
		ns.Print("/dlt minimap — " .. L["Button on the minimap"])
		ns.Print("/dlt tooltip — " .. L["Drop sources in item tooltips"])
		ns.Print("/dlt sellprice — " .. L["The game's sell price line in item tooltips"])
		ns.Print("/dlt flat — " .. L["Flat look (EllesmereUI's colours when it's installed)"])
		ns.Print("/dlt group [default | level | skill | class] — " .. L["how every window's lists are grouped"])
		ns.Print("/dlt reset — " .. L["put the window back in the middle"])
	elseif command ~= "" then
		-- anything else: search for it
		ns.Toggle(nil, nil)
		if ns.Browser and ns.Browser.Search then
			ns.Browser:Search(message)
		end
	else
		ns.Toggle()
	end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("QUEST_DATA_LOAD_RESULT")
events:RegisterEvent("QUEST_TURNED_IN")
events:RegisterEvent("QUEST_ACCEPTED")
events:RegisterEvent("QUEST_REMOVED")
events:RegisterEvent("UPDATE_FACTION")
events:RegisterEvent("PLAYER_LEVEL_UP")
-- (the calendar's holidays arrived: the one on now marked in the Holidays tab)
pcall(events.RegisterEvent, events, "CALENDAR_UPDATE_EVENT_LIST")
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == addonName then
			dLootTableDB = type(dLootTableDB) == "table" and dLootTableDB or {}
			CopyDefaults(dLootTableDB, DEFAULTS)
			if (dLootTableDB.settingsVersion or 1) < 2 then
				-- (1.1: the loot table moved into OpenMap's own panel, its Loot tab; the panel beside
				-- the map, on by default before, is off unless switched on again)
				dLootTableDB.dock = false
				dLootTableDB.settingsVersion = 2
			end
			if dLootTableDB.settingsVersion < 3 then
				-- (1.1: the loot in a grid beside the bosses; a window kept narrower than that grid
				-- needs made as wide as the new one opens)
				local window = dLootTableDB.window
				if type(window) == "table" and window.w and window.w < (ns.BROWSER_WIDTH or 1000) then
					window.w = ns.BROWSER_WIDTH or 1000
				end
				dLootTableDB.settingsVersion = 3
			end
			ns.db = dLootTableDB
			ns.Fire("Loaded")
		end
	elseif event == "PLAYER_LOGIN" then
		ns.Fire("Login")
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		if arg1 and requested[arg1] then
			ns.SoonRefresh()
		end
		if arg1 and warming[arg1] then
			warming[arg1] = nil
			NamesArrived()
		end
	elseif event == "QUEST_DATA_LOAD_RESULT" then
		if arg1 and questRequested[arg1] then
			ns.SoonRefresh()
		end
	else
		ns.SoonRefresh()
	end
end)
