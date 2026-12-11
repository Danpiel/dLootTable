-- Loads dLootTable as the game would (the files in the toc's order) over tests/mock.lua and goes
-- through all of it: every tab of the window, every entry of its lists clicked (left and right) and
-- hovered, every dungeon's loot, quests and map, the search, the settings, the slash command, item
-- tooltips, and the panel and section on OpenMap's dungeon maps, with and without EllesmereUI.
-- Any Lua error fails it.
--
--   lua5.1 tests/run.lua [locale] [plain]     (from the addon's folder; "plain": no EllesmereUI)

local locale = arg[1] or "enUS"
local plain = arg[2] == "plain"

dofile("tests/mock.lua")
Mock.locale = locale
if not plain then
	Mock.EllesmereUI()
end
-- OpenMap showing the Deadmines in its own dungeon view (WoW Forever's case: { mapID, name, raid, min, max })
Mock.OpenMap({ 36, "The Deadmines", false, 17, 26 })

local ns = {}
Mock.ns = ns

local files = {}
for line in io.lines("dLootTable.toc") do
	line = line:gsub("\r$", "")
	if line ~= "" and not line:match("^#") then
		files[#files + 1] = (line:gsub("\\", "/"))
	end
end

for _, path in ipairs(files) do
	local chunk, err = loadfile(path)
	if not chunk then
		error("can't load " .. path .. ": " .. tostring(err))
	end
	if not Mock.Call(chunk, "dLootTable", ns) then
		error("error running " .. path .. ":\n" .. Mock.errors[#Mock.errors])
	end
end

local function Check(condition, message)
	if not condition then
		Mock.Error("check failed: " .. message .. "\n" .. debug.traceback())
	end
end

-- Wrap the list widget to find every list made.
local lists = {}
local MakeList = ns.Widgets.List
ns.Widgets.List = function(parent)
	local list = MakeList(parent)
	lists[#lists + 1] = { list = list, parent = parent }
	return list
end

Mock.FireEvent("ADDON_LOADED", "dLootTable")
if Mock.skin then
	Mock.Call(Mock.skin.fn, Mock.skin.S)
end
Mock.FireEvent("PLAYER_LOGIN")
Mock.RunTimers()
Check(ns.db and ns.db.dock == true, "saved settings made")

local fakeRow = Mock.Widget("Button", nil, UIParent)
local clicked, hovered = 0, 0

local function Snapshot(list)
	local copy = {}
	for i, entry in ipairs(list.entries) do
		copy[i] = entry
	end
	return copy
end

-- Every entry of a list: hovered, clicked left and right.
local function Poke(list, buttons)
	for _, entry in ipairs(Snapshot(list)) do
		if entry.onEnter then
			Mock.Call(entry.onEnter, entry, fakeRow)
			hovered = hovered + 1
		end
		-- (as the list's rows do on leave)
		GameTooltip:Hide()
		if entry.onLeave then
			Mock.Call(entry.onLeave, entry, fakeRow)
		end
		if entry.onClick then
			for _, button in ipairs(buttons or { "LeftButton", "RightButton" }) do
				Mock.Call(entry.onClick, entry, button, fakeRow)
				clicked = clicked + 1
			end
		end
	end
end

local function VisibleLists(except)
	local found = {}
	for _, item in ipairs(lists) do
		if item.list ~= except and item.list.scroll:IsVisible() then
			found[#found + 1] = item.list
		end
	end
	return found
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------

local Browser = ns.Browser
Browser:Toggle()
Mock.RunTimers()
Check(Browser:IsShown(), "the window opens")
local frame = Browser.frame

local function NavList()
	for _, item in ipairs(lists) do
		if item.parent == frame.nav then
			return item.list
		end
	end
end

local TABS = { "dungeons", "raids", "professions", "factions", "pvp", "events" }
local pages = 0
for _, tab in ipairs(TABS) do
	Browser:SelectTab(tab)
	Mock.RunTimers()
	local nav = NavList()
	Check(nav ~= nil, "a list of " .. tab)
	Check(nav and #nav.entries > 0, "the list of " .. tab .. " has entries")
	for _, entry in ipairs(Snapshot(nav)) do
		if entry.onClick and entry.kind ~= "header" then
			Browser:SelectTab(tab)
			Mock.Call(entry.onClick, entry, "LeftButton", fakeRow)
			Mock.RunTimers()
			pages = pages + 1
			if frame.instance:IsShown() then
				for _, key in ipairs({ "loot", "quests", "map", "loot" }) do
					frame.instance:SetTab(key)
					for _, list in ipairs(VisibleLists(nav)) do
						Poke(list, { "LeftButton" })
					end
				end
				local inst = frame.instance.inst
				for _, boss in ipairs(inst and inst.bosses or {}) do
					frame.instance:FocusBoss(boss)
				end
				frame.instance:SetTab("quests")
				for _, list in ipairs(VisibleLists(nav)) do
					Poke(list, { "RightButton", "LeftButton" })
				end
			else
				for _, list in ipairs(VisibleLists(nav)) do
					Poke(list)
				end
			end
		end
	end
end
Check(pages > 50, "pages opened: " .. pages)

-- quality filter, settings, search
for _ = 1, 5 do
	frame.quality:Click("LeftButton")
	Mock.RunTimers()
end
for _, text in ipairs({ "dead", "Thunderfury", "Мёртвые", "Onyxia", "zzzzzz", "a", "" }) do
	Browser:Search(text)
	Mock.RunTimers()
	for _, list in ipairs(VisibleLists()) do
		Poke(list, { "LeftButton" })
	end
end
Browser:ClearSearch()

-- the look: flat by default with EllesmereUI only, switched both ways (settings and /dlt flat), live
local Skin = ns.Skin
Check(Skin:Flat() == not plain, "flat by default with EllesmereUI only")
frame.settingsButton:Click()
for _, child in ipairs(frame.settings.__children) do
	if child.__kind == "CheckButton" then
		Mock.Run(child, "OnShow")
		for _ = 1, 2 do
			child:SetChecked(not child:GetChecked())
			child:Click()
			Mock.RunTimers()
		end
	end
end
Check(Skin:Flat() == not plain, "the settings' switches back as they were")
for _, flat in ipairs({ true, false, not plain }) do
	Skin:SetFlat(flat)
	Mock.RunTimers()
	Check(Skin:Flat() == flat, "the look switched to " .. tostring(flat))
	local r, g, b = Skin:Accent()
	Check(type(r) == "number" and type(g) == "number" and type(b) == "number", "an accent colour")
end
Mock.Call(SlashCmdList.DLOOTTABLE, "flat")
Mock.Call(SlashCmdList.DLOOTTABLE, "flat")
Check(Skin:Flat() == not plain, "/dlt flat twice: as it was")
frame.settingsButton:Click()

-- scrolling a long list: the wheel, the track, the thumb dragged
local long = ns.Widgets.List(frame.content)
local rows = {}
for i = 1, 200 do
	rows[i] = { text = "Row " .. i, sub = i % 3 == 0 and "under it" or nil }
end
long:SetEntries(rows)
Check(long:Range() > 0, "a list longer than its window")
if long then
	Mock.Run(long.scroll, "OnMouseWheel", -1)
	Check(long.scroll:GetVerticalScroll() > 0, "the wheel scrolls")
	long:ScrollBy(1e6)
	Check(long.scroll:GetVerticalScroll() == long:Range(), "scrolled to the end, no further")
	Check(long.bar:IsShown(), "a scroll bar for a long list")
	long.bar:Click()
	local thumb = long.bar.thumb
	Mock.Run(thumb, "OnMouseDown", "LeftButton")
	Mock.Run(thumb, "OnUpdate", 0.1)
	Mock.Run(thumb, "OnMouseUp", "LeftButton")
	long:ScrollBy(-1e6)
	Check(long.scroll:GetVerticalScroll() == 0, "back at the top")
end

-- items the game loads later
Mock.itemsLoaded = true
Mock.FireEvent("GET_ITEM_INFO_RECEIVED", 3, true)
Mock.FireEvent("QUEST_TURNED_IN", 5)
Mock.RunTimers()

-- open from elsewhere
local deadmines = ns.MatchInstance(36, "The Deadmines", 17, 26)
Check(deadmines and deadmines.map == 36, "the Deadmines found by its map")
Check(ns.MatchInstance(0, "Dire Maul - East", 55, 58) ~= nil, "a wing found by its name")
Browser:Open("dungeons", ns.InstanceKey(deadmines), deadmines.bosses[#deadmines.bosses])
Mock.RunTimers()
Check(frame.instance.inst == deadmines, "Browser:Open shows the dungeon")

-- slash command
for _, command in ipairs({ "help", "dock", "dock", "tooltip", "tooltip", "reset", "vancleef", "" , "" }) do
	Mock.Call(SlashCmdList.DLOOTTABLE, command)
	Mock.RunTimers()
end
Mock.Call(_G.dLootTable_OnAddonCompartmentEnter, nil, fakeRow)
Mock.Call(_G.dLootTable_OnAddonCompartmentLeave)
Mock.Call(_G.dLootTable_Toggle)
Mock.Call(_G.dLootTable_Toggle)
Mock.RunTimers()

------------------------------------------------------------------------
-- Item tooltips
------------------------------------------------------------------------

Browser.frame:Hide()
local item
for _, boss in ipairs(deadmines.bosses) do
	if #boss.loot > 0 then
		item = boss.loot[1]
		break
	end
end
Check(not ns.ownTooltip, "our own tooltips' flag goes with the tooltip")
GameTooltip:SetOwner(UIParent)
GameTooltip:SetItemByID(item)
Check(GameTooltip:NumLines() > 1, "drop sources in the item's tooltip")
-- our own list's tooltip for the item, filled again by the game once the item loads: no sources
local ownEntry = ns.Views.ItemEntry(item, 12.5)
Mock.Call(ownEntry.onEnter, ownEntry, fakeRow)
local ownLines = GameTooltip:NumLines()
GameTooltip:SetItemByID(item)
Check(ns.ownTooltip and GameTooltip:NumLines() == 1, "no sources in our own lists' item tooltips")
GameTooltip:Hide()
Check(not ns.ownTooltip and ownLines > 1, "our own item tooltip, then its flag gone")
Mock.shift = true
GameTooltip:SetItemByID(item)
Mock.shift = false
ns.db.tooltip = false
GameTooltip:SetItemByID(item)
Check(GameTooltip:NumLines() == 1, "no sources with the tooltip setting off")
ns.db.tooltip = true

------------------------------------------------------------------------
-- OpenMap
------------------------------------------------------------------------

local om = Mock.om
Check(om.toggles.browser and om.toggles.dock, "buttons in OpenMap's menu")
Check(om.section ~= nil, "a section on OpenMap's dungeon maps")
Mock.Call(om.toggles.browser.set, true)
Mock.Call(om.toggles.browser.onRightClick)
Mock.Call(om.toggles.browser.onRightClick)
Mock.Call(om.toggles.dock.set, false)
Mock.Call(om.toggles.dock.set, true)
Check(ns.db.dock == true, "the dock switch")

WorldMapFrame:Show()
Mock.RunTimers()
Check(ns.Dock.frame and ns.Dock.frame:IsShown(), "the panel beside OpenMap's dungeon map")
Check(ns.Dock.inst == deadmines, "the panel shows the Deadmines")
for _, list in ipairs(VisibleLists()) do
	Poke(list, { "LeftButton" })
end
ns.Dock.frame.view:SetTab("quests")
ns.Dock.frame.view:SetTab("loot")
ns.Dock.frame.open:Click()
Mock.RunTimers()
Check(Browser:IsShown(), "the panel's button opens the window")

local title, lines
Mock.Call(function()
	title, lines = om.section({ instances = { { name = "The Deadmines", minLevel = 17, maxLevel = 26, raid = false, bosses = {} } } })
end)
Check(title == "dLootTable" and type(lines) == "table" and #lines > 1 and #lines <= 40, "the section's lines")

-- another dungeon, then none
OpenMapDungeonView.inst = { 0, "Blackrock Depths", false, 52, 60 }
Mock.RunTimers()
Check(ns.Dock.inst and ns.Dock.inst.name == "Blackrock Depths", "the panel follows the dungeon")

-- a dungeon of wings: the panel follows the floor shown on OpenMap's map (its arrows go through them all)
local view = OpenMapDungeonView
view.prev = Mock.Widget("Button", nil, view)
view.next = Mock.Widget("Button", nil, view)
ns.Dock.hooked = nil
local function Floors(...)
	local floors = {}
	for i = 1, select("#", ...) do
		floors[i] = select(i, ...)
	end
	return floors
end
local function Wing(inst, floors, source, floor, want)
	view.inst, view.floors, view.source, view.floor = inst, floors, source, floor
	view.next:Click()
	Mock.RunTimers()
	Check(ns.Dock.inst and ns.Dock.inst.name == want, ("%s, floor %d (%s): %s, not %s"):format(inst[2], floor, source, want, ns.Dock.inst and ns.Dock.inst.name or "none"))
end
local sm = { 189, "Scarlet Monastery - Graveyard", false, 30, 38 }
local smFloors = Floors({ name = "Graveyard" }, { name = "Library" }, { name = "Armory" }, { name = "Cathedral" })
Wing(sm, smFloors, "blizzard", 1, "Scarlet Monastery - Graveyard")
Wing(sm, smFloors, "blizzard", 3, "Scarlet Monastery - Armory")
Wing(sm, smFloors, "blizzard", 4, "Scarlet Monastery - Cathedral")
Wing(sm, smFloors, "minimap", 2, "Scarlet Monastery - Library")
local sections = om.sections or 0
Wing(sm, smFloors, "blizzard", 3, "Scarlet Monastery - Armory")
Check((om.sections or 0) == sections + 1, "OpenMap's panel told to fill its section again for another wing")
Wing(sm, smFloors, "blizzard", 3, "Scarlet Monastery - Armory")
Check((om.sections or 0) == sections + 1, "and not again for the same wing")
local dm = { 429, "Dire Maul - East", false, 54, 60 }
local dmFloors = Floors({ name = "Gordok Commons" }, { name = "Capital Gardens" }, { name = "Court of the Highborne" },
	{ name = "Prison of Immol'thar" }, { name = "Warpwood Quarter" }, { name = "The Shrine of Eldretharr" })
Wing(dm, dmFloors, "blizzard", 5, "Dire Maul (East)")
Wing(dm, dmFloors, "blizzard", 1, "Dire Maul (North)")
Wing(dm, dmFloors, "blizzard", 3, "Dire Maul (West)")
local strat = { 329, "Stratholme", false, 58, 60 }
local stratFloors = Floors({ name = "Crusader's Square", wing = "Stratholme - Main Gate" }, { name = "The Gauntlet", wing = "Stratholme - Service Entrance" })
Wing(strat, stratFloors, "blizzard", 2, "Stratholme (Service Gate)")
Wing(strat, stratFloors, "drawn", 1, "Stratholme (Main Gate)")
local brs = { 229, "Lower Blackrock Spire", false, 55, 60 }
local brsFloors = Floors({ wing = "Lower Blackrock Spire" }, { wing = "Lower Blackrock Spire" }, { wing = "Lower Blackrock Spire" },
	{ wing = "Lower Blackrock Spire" }, { wing = "Lower Blackrock Spire" }, { wing = "Lower Blackrock Spire" }, { wing = "Upper Blackrock Spire" })
Wing(brs, brsFloors, "blizzard", 7, "Upper Blackrock Spire")
Wing(brs, brsFloors, "minimap", 2, "Lower Blackrock Spire")
-- closed for one wing: closed for the dungeon's other wings too, until its map goes
Wing(sm, smFloors, "blizzard", 1, "Scarlet Monastery - Graveyard")
for _, child in ipairs(ns.Dock.frame.__children) do
	if child.__template == "UIPanelCloseButton" then
		child:Click()
	end
end
Check(not ns.Dock.frame:IsShown(), "the panel's close button")
view.floor = 2
Mock.RunTimers()
Check(not ns.Dock.frame:IsShown(), "closed for every wing of that dungeon")
ns.Dock.closedFor = nil
view.floors, view.source, view.floor = nil, nil, nil
OpenMapDungeonView.inst = { 0, "Blackrock Depths", false, 52, 60 }
Mock.RunTimers()
OpenMapDungeonView:Hide()
Mock.RunTimers()
Check(not ns.Dock.frame:IsShown(), "the panel goes with the dungeon map")
OpenMapDungeonView:Show()
Mock.RunTimers()
WorldMapFrame:Hide()
Check(not ns.Dock.frame:IsShown(), "the panel goes with the map")

-- the game's own dungeon maps (OpenMap's callback)
Mock.Call(om.callbacks.OpenMap_DungeonMapShown, { mapID = 1, instances = { { name = "Scholomance", minLevel = 58, maxLevel = 60 } } })
Mock.Call(om.callbacks.OpenMap_DungeonMapHidden)

if Mock.looksChanged then
	Mock.Call(Mock.looksChanged)
end
Mock.RunTimers()

------------------------------------------------------------------------

print(("%s%s: %d files, %d lists, %d pages, %d clicks, %d hovers, %d chat lines"):format(
	locale, plain and " (no EllesmereUI)" or " (EllesmereUI)", #files, #lists, pages, clicked, hovered, #Mock.messages))
if Mock.skin then
	local kinds = {}
	for key, n in pairs(Mock.skin.calls) do
		kinds[#kinds + 1] = key .. " " .. n
	end
	table.sort(kinds)
	print("  EllesmereUI skin calls: " .. table.concat(kinds, ", "))
end
if #Mock.errors > 0 then
	local seen, shown = {}, 0
	for _, err in ipairs(Mock.errors) do
		local head = err:match("^[^\n]*")
		if not seen[head] then
			seen[head] = true
			shown = shown + 1
			if shown <= 8 then
				print("ERROR " .. err)
			end
		end
	end
	print(("%d errors (%d different)"):format(#Mock.errors, shown))
	os.exit(1)
end
print("ok")
